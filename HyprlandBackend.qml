import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import "TaskbarModel.js" as TaskbarModel

// Hyprland + Omarchy compositor adapter. Keeps compositor-specific IPC,
// workspace block numbering, and layout-mode lookups isolated from UI code so
// additional Wayland backends (Niri, Sway) can implement the same interface.
Item {
  id: root
  visible: false

  property var screen: null
  property bool captureBaseOpacity: true
  property bool reordering: false

  signal reorderFinished(bool ok)

  readonly property string reorderScriptPath: decodeURIComponent(
    String(Qt.resolvedUrl("scripts/reorder-workspaces.sh")).replace(/^file:\/\//, "")
  )

  readonly property var monitor: screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor
  readonly property string monitorName: monitor ? String(monitor.name || "") : ""
  readonly property var activeWorkspace: monitor && monitor.activeWorkspace ? monitor.activeWorkspace : null
  readonly property int activeWorkspaceId: activeWorkspace ? activeWorkspace.id : -1
  readonly property int slotsPerMonitor: 10

  // Connector -> block index from Omarchy's monitor-workspaces state file.
  property var blocks: ({})

  function readBlocks(text) {
    var next = {}
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var fields = lines[i].split("\t")
      if (fields.length >= 3 && fields[1] !== "") {
        var parsed = parseInt(fields[0], 10)
        if (!isNaN(parsed) && parsed >= 0) next[fields[1]] = parsed
      }
    }
    root.blocks = next
  }

  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/monitor-workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.readBlocks(text())
    onLoadFailed: root.readBlocks("")
  }

  function blockOf(id) {
    return id >= 1 ? Math.floor((id - 1) / root.slotsPerMonitor) : 0
  }

  function slotOf(id) {
    return id >= 1 ? ((id - 1) % root.slotsPerMonitor) + 1 : 0
  }

  readonly property int block: {
    var assigned = root.blocks[root.monitorName]
    if (assigned !== undefined) return assigned
    return root.activeWorkspaceId > 0 ? root.blockOf(root.activeWorkspaceId) : 0
  }

  // Workspace mode cache ("dwindle" | "scrolling" | "floating") for active/seen
  // workspaces so left-click focus/minimize matches Omarchy workspace semantics.
  property var modes: ({})
  property var pendingModes: []
  property int modeGeneration: 0
  property int modeProcWorkspace: -1
  property int modeProcGeneration: 0

  readonly property bool activeWorkspaceFloating: {
    if (activeWorkspaceId >= 1 && modes[activeWorkspaceId] === "floating") return true
    var list = rawWindows
    for (var i = 0; i < list.length; i++) {
      if (list[i].workspaceId === activeWorkspaceId && list[i].hasFloatingTag) return true
    }
    return false
  }

  readonly property bool activeWorkspaceHasFullscreen: {
    if (!(activeWorkspaceId >= 1)) return false
    var list = rawWindows
    for (var i = 0; i < list.length; i++) {
      if (!list[i].minimized && list[i].workspaceId === activeWorkspaceId && list[i].fullscreen) return true
    }
    return false
  }

  function readMode(workspaceId, force) {
    if (!(workspaceId >= 1)) return
    if (!force && root.modes[workspaceId] !== undefined) return
    if (root.pendingModes.indexOf(workspaceId) === -1) root.pendingModes.push(workspaceId)
    root.readNextMode()
  }

  function readNextMode() {
    if (modeProc.running || root.pendingModes.length === 0) return
    root.modeProcWorkspace = root.pendingModes.shift()
    root.modeProcGeneration = root.modeGeneration
    modeProc.command = ["omarchy-hyprland-workspace-layout-current", String(root.modeProcWorkspace)]
    modeProc.running = true
  }

  function refreshModes() {
    root.modes = ({})
    root.pendingModes = []
    root.modeGeneration++
    if (root.activeWorkspaceId >= 1) root.readMode(root.activeWorkspaceId, true)
  }

  Process {
    id: modeProc
    stdout: StdioCollector {
      onStreamFinished: {
        var mode = String(text || "").trim()
        if (!mode || root.modeProcGeneration !== root.modeGeneration) return
        var next = Object.assign({}, root.modes)
        next[root.modeProcWorkspace] = mode
        root.modes = next
      }
    }
    onExited: Qt.callLater(root.readNextMode)
  }

  // Watch Omarchy's layout notification stamp so Super+L layout toggles update
  // the cached mode immediately even on empty workspaces.
  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/workspace-layout-notification"
    watchChanges: true
    printErrors: false
    onFileChanged: root.readMode(root.activeWorkspaceId, true)
  }

  onActiveWorkspaceIdChanged: {
    endPeek(false)
    if (activeWorkspaceId >= 1) {
      readMode(activeWorkspaceId, false)
      if (captureBaseOpacity) basePropsTimer.restart()
    }
  }

  Component.onCompleted: refreshModes()
  Component.onDestruction: endPeek(false)

  Timer {
    id: refreshTimer
    interval: 40
    repeat: false
    property bool wantWorkspaces: false
    property bool wantToplevels: false
    onTriggered: {
      if (wantWorkspaces) Hyprland.refreshWorkspaces()
      if (wantToplevels) Hyprland.refreshToplevels()
      wantWorkspaces = false
      wantToplevels = false
    }
  }

  function scheduleRefresh(workspaces, toplevels) {
    if (workspaces) refreshTimer.wantWorkspaces = true
    if (toplevels) refreshTimer.wantToplevels = true
    refreshTimer.restart()
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "configreloaded") {
        root.refreshModes()
        root.scheduleRefresh(true, true)
      } else if (name === "changefloatingmode") {
        root.readMode(root.activeWorkspaceId, true)
        root.scheduleRefresh(false, true)
      } else if (name === "fullscreen" || name === "moveworkspacev2" || name === "changeworkspaceid") {
        root.scheduleRefresh(true, true)
      } else if (name === "openwindow" || name === "closewindow" || name === "movewindowv2" || name === "activewindowv2" || name === "windowtitlev2" || name === "urgent") {
        root.scheduleRefresh(false, true)
      } else if (name === "workspacev2") {
        root.scheduleRefresh(true, true)
      }
    }
  }

  // Entries that can claim a terminal app's window (Omarchy TUI --app-id= or
  // org.omarchy.<cmd>).
  readonly property var terminalEntries: {
    var values = DesktopEntries.applications.values || []
    var out = []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      if (!entry) continue
      if (entry.runInTerminal || String(entry.execString || "").indexOf("--app-id=") >= 0) {
        out.push({
          id: entry.id,
          execString: entry.execString,
          command: entry.command,
          runInTerminal: entry.runInTerminal
        })
      }
    }
    return out
  }

  function entryForAppId(appId) {
    if (!appId) return null
    var entry = DesktopEntries.heuristicLookup(appId)
    if (entry) return entry
    var id = TaskbarModel.claimingEntryId(appId, root.terminalEntries)
    return id ? DesktopEntries.byId(id) : null
  }

  function entryById(id) {
    var normalized = TaskbarModel.normalizeId(id)
    return normalized ? DesktopEntries.byId(normalized) : null
  }

  function iconForKey(key) {
    var entry = entryById(key)
    var icon = entry && entry.icon ? String(entry.icon) : String(key || "")
    if (!icon) return Quickshell.iconPath("application-x-executable", true)
    if (icon.indexOf("file://") === 0 || icon.indexOf("image://") === 0) return icon
    if (icon.charAt(0) === "/") return Util.fileUrl(icon)
    var themed = Quickshell.iconPath(icon, true)
    if (themed && themed.length > 0) return themed
    return Quickshell.iconPath("application-x-executable", true)
  }

  function nameForKey(key) {
    var entry = entryById(key)
    if (entry && entry.name) return String(entry.name)
    return String(key || "")
  }

  function validAddress(address) {
    var value = String(address || "").trim()
    if (!value) return ""
    if (value.indexOf("0x") !== 0) value = "0x" + value
    return /^0x[0-9a-fA-F]+$/.test(value) ? value : ""
  }

  function validWorkspaceId(id) {
    var num = Number(id)
    return isFinite(num) && Math.floor(num) === num && num >= 1 ? num : -1
  }

  function validMonitorName(name) {
    var clean = String(name || "").trim()
    return /^[A-Za-z0-9._-]+$/.test(clean) ? clean : ""
  }

  function toList(value) {
    if (!value) return []
    if (Array.isArray(value)) return value
    if (typeof value.length === "number" && value.length >= 0) {
      var out = []
      for (var i = 0; i < value.length; i++) out.push(value[i])
      return out
    }
    return []
  }

  function dispatch(luaExpr, rawExpr) {
    var expr = Hyprland.usingLua ? luaExpr : rawExpr
    if (expr) Hyprland.dispatch(expr)
  }

  function ensureModesForWorkspaces(ids) {
    var list = toList(ids)
    for (var i = 0; i < list.length; i++) {
      var ws = validWorkspaceId(list[i])
      if (ws >= 1) readMode(ws, false)
    }
  }

  function refreshAll() {
    Hyprland.refreshMonitors()
    Hyprland.refreshWorkspaces()
    Hyprland.refreshToplevels()
  }

  function focusWorkspace(workspaceId) {
    var ws = validWorkspaceId(workspaceId)
    if (ws < 1) return
    var mon = validMonitorName(monitorName)
    if (Hyprland.usingLua && blockOf(ws) === block && mon !== "") {
      Hyprland.dispatch("o.workspaces.focus(" + slotOf(ws) + ", \"" + mon + "\")")
    } else {
      dispatch("hl.dsp.focus({ workspace = \"" + ws + "\" })", "workspace " + ws)
    }
    scheduleRefresh(true, true)
  }

  Process {
    id: reorderProc
    onExited: function(exitCode) {
      root.reordering = false
      root.refreshModes()
      root.refreshAll()
      root.scheduleRefresh(true, true)
      root.reorderFinished(exitCode === 0)
    }
  }

  function reorderWorkspaces(pairs) {
    if (root.reordering || reorderProc.running) return false
    var list = toList(pairs)
    var validPairs = []
    for (var i = 0; i < list.length; i++) {
      var p = String(list[i] || "").trim()
      if (!/^[1-9][0-9]*:[1-9][0-9]*$/.test(p)) return false
      validPairs.push(p)
    }
    if (validPairs.length === 0) return false
    root.reordering = true
    reorderProc.command = [root.reorderScriptPath].concat(validPairs)
    reorderProc.running = true
    return true
  }

  // Normalized list of windows across workspaces.
  readonly property var rawWindows: {
    var _appsRev = (DesktopEntries.applications.values || []).length
    var toplevels = Hyprland.toplevels.values || []
    var out = []
    for (var i = 0; i < toplevels.length; i++) {
      var ht = toplevels[i]
      if (!ht) continue
      var wayland = ht.wayland
      if (!wayland || !wayland.appId || wayland.parent) continue
      var address = validAddress(ht.address)
      if (!address) continue

      var entry = entryForAppId(wayland.appId)
      var ws = ht.workspace
      var wsId = ws ? ws.id : -1
      var wsName = ws ? String(ws.name || "") : ""
      var ipc = ht.lastIpcObject || ({})
      var tags = toList(ipc.tags)
      var minimized = !!ws && TaskbarModel.isMinimizedWorkspace(wsName)
      var minimizedFrom = minimized ? TaskbarModel.minimizedFromWorkspace(tags) : -1
      var hasFloatingTag = tags.indexOf("omarchy-floating-workspace") >= 0
      var hasTransparentTag = tags.indexOf("transparent-window") >= 0 || tags.indexOf("transparent-window*") >= 0
      var title = String(wayland.title || ht.title || (entry ? entry.name : wayland.appId) || "")
      var atRaw = toList(ipc.at)
      var at = atRaw.length >= 2 ? atRaw : [0, 0]
      var sizeRaw = toList(ipc.size)
      var size = sizeRaw.length >= 2 ? sizeRaw : [0, 0]

      out.push({
        key: entry ? TaskbarModel.normalizeId(entry.id) : String(wayland.appId),
        hasEntry: !!entry && !entry.noDisplay,
        appId: String(wayland.appId),
        title: title,
        address: address,
        workspaceId: wsId,
        workspaceName: wsName,
        workspaceSlot: wsId >= 1 ? slotOf(wsId) : -1,
        minimized: minimized,
        minimizedFrom: minimizedFrom,
        activated: Boolean(ht.activated || wayland.activated),
        urgent: Boolean(ht.urgent),
        isFloating: Boolean(ipc.floating),
        fullscreen: Boolean((Number(ipc.fullscreen) & 2) !== 0),
        hasFloatingTag: hasFloatingTag,
        hasTransparentTag: hasTransparentTag,
        x: Number(at[0]) || 0,
        y: Number(at[1]) || 0,
        width: Number(size[0]) || 0,
        height: Number(size[1]) || 0,
        monitorId: ipc.monitor !== undefined ? Number(ipc.monitor) : -1,
        focusHistoryID: ipc.focusHistoryID !== undefined ? Number(ipc.focusHistoryID) : 9999,
        tags: tags,
        wayland: wayland
      })
    }
    return out
  }

  readonly property var rawWorkspaces: {
    var list = Hyprland.workspaces.values || []
    var out = []
    for (var i = 0; i < list.length; i++) {
      var ws = list[i]
      if (!ws || ws.id < 1) continue
      out.push({
        id: ws.id,
        name: String(ws.name || ""),
        monitorName: ws.monitor ? String(ws.monitor.name || "") : "",
        active: ws.id === root.activeWorkspaceId
      })
    }
    return out
  }

  // Workspace targets shown in the right-click "Move to workspace" row.
  readonly property var workspaceSlots: {
    var base = root.block * root.slotsPerMonitor
    var ids = [base + 1, base + 2, base + 3, base + 4, base + 5]
    var workspaces = Hyprland.workspaces.values || []
    for (var i = 0; i < workspaces.length; i++) {
      var ws = workspaces[i]
      if (!ws || ws.id < 1) continue
      if (root.blockOf(ws.id) === root.block && ids.indexOf(ws.id) === -1) {
        ids.push(ws.id)
      }
    }
    ids.sort(function(a, b) { return a - b })
    return ids.map(function(id) {
      return { id: id, slot: root.slotOf(id) }
    })
  }

  // Deferred unset of no_anim after restoring a minimized window so it snaps
  // cleanly onto the workspace without animating from special:minimized.
  property var pendingNoAnimAddresses: []

  Timer {
    id: restoreAnimTimer
    interval: 350
    repeat: false
    onTriggered: {
      var list = root.pendingNoAnimAddresses.slice()
      root.pendingNoAnimAddresses = []
      for (var i = 0; i < list.length; i++) {
        var addr = root.validAddress(list[i])
        if (!addr) continue
        root.dispatch(
          "hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"unset\", window = \"address:" + addr + "\" })",
          "setprop address:" + addr + " no_anim unset"
        )
      }
    }
  }

  function clearMinimizedTags(address, tags) {
    var list = toList(tags)
    for (var i = 0; i < list.length; i++) {
      var tag = String(list[i] || "")
      if (tag.indexOf(TaskbarModel.MINIMIZED_TAG_PREFIX) === 0 && /^omarchy-minimized-from-[0-9]+$/.test(tag)) {
        dispatch(
          "hl.dsp.window.tag({ tag = \"-" + tag + "\", window = \"address:" + address + "\" })",
          "tagwindow -" + tag + " address:" + address
        )
      }
    }
  }

  function focusWindow(win, targetWorkspaceId) {
    if (!win) return
    var addr = validAddress(win.address)
    if (!addr) {
      if (win.wayland && typeof win.wayland.activate === "function") win.wayland.activate()
      return
    }

    if (win.minimized) {
      var ws = validWorkspaceId(targetWorkspaceId > 0 ? targetWorkspaceId : root.activeWorkspaceId)
      if (ws < 1) return
      clearMinimizedTags(addr, win.tags)
      dispatch(
        "hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"1\", window = \"address:" + addr + "\" })",
        "setprop address:" + addr + " no_anim 1"
      )
      dispatch(
        "hl.dsp.window.move({ workspace = \"" + ws + "\", window = \"address:" + addr + "\" })",
        "movetoworkspace " + ws + ",address:" + addr
      )
      if (pendingNoAnimAddresses.indexOf(addr) === -1) pendingNoAnimAddresses.push(addr)
      restoreAnimTimer.restart()
    } else if (win.workspaceId >= 1 && win.workspaceId !== root.activeWorkspaceId && blockOf(win.workspaceId) === block) {
      focusWorkspace(win.workspaceId)
    }

    dispatch(
      "hl.dsp.focus({ window = \"address:" + addr + "\" })",
      "focuswindow address:" + addr
    )
    dispatch(
      "hl.dsp.window.alter_zorder({ mode = \"top\", window = \"address:" + addr + "\" })",
      "alterzorder top,address:" + addr
    )
    scheduleRefresh(true, true)
  }

  function minimizeWindow(win, workspaceId) {
    if (!win) return
    var addr = validAddress(win.address)
    var ws = validWorkspaceId(workspaceId > 0 ? workspaceId : win.workspaceId)
    if (!addr || ws < 1) return

    clearMinimizedTags(addr, win.tags)
    dispatch(
      "hl.dsp.window.tag({ tag = \"+" + TaskbarModel.MINIMIZED_TAG_PREFIX + ws + "\", window = \"address:" + addr + "\" })",
      "tagwindow +" + TaskbarModel.MINIMIZED_TAG_PREFIX + ws + " address:" + addr
    )
    dispatch(
      "hl.dsp.window.move({ workspace = \"" + TaskbarModel.MINIMIZED_WORKSPACE + "\", follow = false, window = \"address:" + addr + "\" })",
      "movetoworkspacesilent " + TaskbarModel.MINIMIZED_WORKSPACE + ",address:" + addr
    )
    dispatch(
      "hl.dsp.focus({ workspace = \"" + ws + "\" })",
      "workspace " + ws
    )
    scheduleRefresh(true, true)
  }

  function moveWindowToWorkspace(win, targetWorkspaceId, follow) {
    if (!win) return
    var addr = validAddress(win.address)
    var ws = validWorkspaceId(targetWorkspaceId)
    if (!addr || ws < 1) return

    if (win.minimized) clearMinimizedTags(addr, win.tags)
    var shouldFollow = follow === true
    dispatch(
      "hl.dsp.window.move({ workspace = \"" + ws + "\", follow = " + (shouldFollow ? "true" : "false") + ", window = \"address:" + addr + "\" })",
      (shouldFollow ? "movetoworkspace " : "movetoworkspacesilent ") + ws + ",address:" + addr
    )
    scheduleRefresh(true, true)
  }

  function closeWindow(win) {
    if (!win) return
    if (win.wayland && typeof win.wayland.close === "function") {
      win.wayland.close()
      scheduleRefresh(false, true)
      return
    }
    var addr = validAddress(win.address)
    if (!addr) return
    dispatch(
      "hl.dsp.window.close({ window = \"address:" + addr + "\" })",
      "closewindow address:" + addr
    )
    scheduleRefresh(false, true)
  }

  function launchEntry(entry) {
    if (!entry || !entry.id) return
    if (entry.runInTerminal) {
      var cmd = (entry.command || []).filter(function(word) {
        return !/^%[a-zA-Z]$/.test(String(word))
      })
      if (cmd.length > 0) {
        Util.execArgv(["omarchy-launch-tui"].concat(cmd))
        return
      }
    }
    Util.execArgv(["uwsm-app", "--", "gtk-launch", String(entry.id) + ".desktop"])
  }

  // ---------------------------------------------------------------- Aero Peek
  // Temporarily dims other windows on the active workspace and raises a hidden
  // floating window when hovering a preview tile, restoring exact opacity props
  // and z-order on exit.
  property var peekWindow: null
  property string peekOriginalFocusAddress: ""
  property var peekTouchedAddresses: []
  property var peekSavedProps: ({})
  property bool peekRaisedFloating: false
  property var cachedBaseProps: ({})
  property var basePropsPendingAddrs: []

  onRawWindowsChanged: {
    if (captureBaseOpacity && !peekWindow) basePropsTimer.restart()
  }

  Timer {
    id: basePropsTimer
    interval: 150
    repeat: false
    onTriggered: root.captureBaseProps()
  }

  Process {
    id: basePropsProc
    stdout: StdioCollector {
      onStreamFinished: {
        if (root.peekWindow) return
        var addrs = root.basePropsPendingAddrs
        var lines = String(text || "").split("\n").filter(function(line) {
          return line.trim() !== ""
        })
        if (lines.length < addrs.length * 4) return
        var next = Object.assign({}, root.cachedBaseProps)
        for (var i = 0; i < addrs.length; i++) {
          var base = i * 4
          var op = lines[base].trim()
          var inOp = lines[base + 1].trim()
          var ovr = lines[base + 2].trim()
          var iovr = lines[base + 3].trim()
          if (op && inOp && (ovr === "true" || ovr === "false") && (iovr === "true" || iovr === "false")) {
            next[addrs[i]] = { op: op, inOp: inOp, ovr: ovr, iovr: iovr }
          }
        }
        root.cachedBaseProps = next
      }
    }
  }

  function defaultBaseProps(win) {
    if (win && win.hasFloatingTag) {
      return { op: "1", inOp: "1", ovr: "true", iovr: "true" }
    }
    if (win && win.hasTransparentTag) {
      return { op: "0.985", inOp: "0.96", ovr: "false", iovr: "false" }
    }
    return { op: "1", inOp: "1", ovr: "false", iovr: "false" }
  }

  function captureBaseProps() {
    if (!captureBaseOpacity || peekWindow || basePropsProc.running) return
    var addrs = []
    var batch = []
    var list = rawWindows
    for (var i = 0; i < list.length; i++) {
      var w = list[i]
      if (!w || w.minimized || w.workspaceId !== activeWorkspaceId) continue
      var addr = validAddress(w.address)
      if (!addr) continue
      addrs.push(addr)
      batch.push("getprop address:" + addr + " opacity")
      batch.push("getprop address:" + addr + " opacity_inactive")
      batch.push("getprop address:" + addr + " opacity_override")
      batch.push("getprop address:" + addr + " opacity_inactive_override")
    }
    if (addrs.length === 0) return
    basePropsPendingAddrs = addrs
    basePropsProc.command = ["hyprctl", "--batch", batch.join(";")]
    basePropsProc.running = true
  }

  function applyWindowOpacityProps(addr, op, inOp, ovr, iovr) {
    var safeAddr = validAddress(addr)
    if (!safeAddr) return
    dispatch(
      "hl.dsp.window.set_prop({ prop = \"opacity\", value = \"" + op + "\", window = \"address:" + safeAddr + "\" })",
      "setprop address:" + safeAddr + " opacity " + op
    )
    dispatch(
      "hl.dsp.window.set_prop({ prop = \"opacity_inactive\", value = \"" + inOp + "\", window = \"address:" + safeAddr + "\" })",
      "setprop address:" + safeAddr + " opacity_inactive " + inOp
    )
    dispatch(
      "hl.dsp.window.set_prop({ prop = \"opacity_override\", value = \"" + ovr + "\", window = \"address:" + safeAddr + "\" })",
      "setprop address:" + safeAddr + " opacity_override " + ovr
    )
    dispatch(
      "hl.dsp.window.set_prop({ prop = \"opacity_inactive_override\", value = \"" + iovr + "\", window = \"address:" + safeAddr + "\" })",
      "setprop address:" + safeAddr + " opacity_inactive_override " + iovr
    )
  }

  function startPeek(win) {
    if (!win || win.minimized || win.workspaceId !== activeWorkspaceId) {
      endPeek(false)
      return
    }
    var targetAddr = validAddress(win.address)
    if (!targetAddr) {
      endPeek(false)
      return
    }
    if (peekWindow && peekWindow.address === targetAddr) return

    var list = rawWindows
    if (!peekWindow) {
      var topAddr = ""
      var bestHistory = 999999
      for (var i = 0; i < list.length; i++) {
        var c = list[i]
        if (!c || c.minimized || c.workspaceId !== activeWorkspaceId) continue
        if (c.activated) { topAddr = c.address; break }
        if (c.focusHistoryID < bestHistory) {
          bestHistory = c.focusHistoryID
          topAddr = c.address
        }
      }
      peekOriginalFocusAddress = topAddr
    }

    peekWindow = win
    var touched = peekTouchedAddresses.slice()
    var saved = Object.assign({}, peekSavedProps)

    for (var j = 0; j < list.length; j++) {
      var w = list[j]
      if (!w || w.minimized || w.workspaceId !== activeWorkspaceId) continue
      var addr = validAddress(w.address)
      if (!addr) continue
      if (!saved[addr]) {
        saved[addr] = cachedBaseProps[addr] || defaultBaseProps(w)
      }
      if (touched.indexOf(addr) === -1) touched.push(addr)
      if (addr === targetAddr) {
        applyWindowOpacityProps(addr, "1", "1", "true", "true")
      } else {
        applyWindowOpacityProps(addr, "0.18", "0.18", "true", "true")
      }
    }

    peekSavedProps = saved
    peekTouchedAddresses = touched

    if (win.isFloating || activeWorkspaceFloating) {
      dispatch(
        "hl.dsp.window.alter_zorder({ mode = \"top\", window = \"address:" + targetAddr + "\" })",
        "alterzorder top,address:" + targetAddr
      )
      peekRaisedFloating = true
    }
  }

  function endPeek(commitSelection) {
    var touched = peekTouchedAddresses
    var saved = peekSavedProps
    var origAddr = peekOriginalFocusAddress
    var lastWin = peekWindow
    var hadRaised = peekRaisedFloating

    if (!lastWin && touched.length === 0) return

    for (var i = 0; i < touched.length; i++) {
      var addr = validAddress(touched[i])
      if (!addr) continue
      var props = saved[addr] || { op: "1", inOp: "1", ovr: "false", iovr: "false" }
      applyWindowOpacityProps(addr, props.op, props.inOp, props.ovr, props.iovr)
    }

    if (!commitSelection && hadRaised && origAddr && (!lastWin || origAddr !== lastWin.address)) {
      var safeOrig = validAddress(origAddr)
      if (safeOrig) {
        dispatch(
          "hl.dsp.window.alter_zorder({ mode = \"top\", window = \"address:" + safeOrig + "\" })",
          "alterzorder top,address:" + safeOrig
        )
      }
    }

    peekWindow = null
    peekTouchedAddresses = []
    peekSavedProps = ({})
    peekOriginalFocusAddress = ""
    peekRaisedFloating = false
  }
}
