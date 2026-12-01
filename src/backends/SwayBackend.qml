import QtQuick
import Quickshell
import Quickshell.I3
import Quickshell.Io
import Quickshell.Wayland
import "../models/CompositorAdapter.js" as CompositorAdapter

// Sway / i3 compositor adapter implementing the CompositorBackend contract
// using Quickshell.I3 for events/dispatch and `<ipcTool> -t get_tree` for
// window and scratchpad geometry.
Item {
  id: root
  visible: false

  property var screen: null
  property bool captureBaseOpacity: false
  property bool reordering: false

  signal reorderFinished(bool ok)

  readonly property string backendName: "sway"
  readonly property var capabilities: CompositorAdapter.defaultCapabilities("sway")
  readonly property string swaySock: String(Quickshell.env("SWAYSOCK") || "").trim()
  readonly property string i3Sock: String(Quickshell.env("I3SOCK") || "").trim()
  readonly property bool hasIpcSocket: swaySock !== "" || i3Sock !== ""
  readonly property string ipcTool: swaySock !== "" ? "swaymsg" : "i3-msg"

  property var rawTree: null
  property var minimizedFromMap: ({})

  AppResolver {
    id: appResolver
  }

  readonly property var i3Monitor: screen ? I3.monitorFor(screen) : I3.focusedMonitor
  readonly property string monitorName: {
    if (i3Monitor && i3Monitor.name) return String(i3Monitor.name)
    return screen ? String(screen.name || "") : ""
  }

  readonly property var parsed: {
    var _appsRev = (DesktopEntries.applications.values || []).length
    var _tlRev = (ToplevelManager.toplevels.values || []).length
    return CompositorAdapter.parseSwayTree(
      rawTree,
      monitorName,
      minimizedFromMap,
      ToplevelManager.toplevels.values,
      function(appId) { return appResolver.resolveAppInfo(appId) }
    )
  }

  readonly property var monitor: {
    var mons = parsed.monitors || []
    for (var i = 0; i < mons.length; i++) {
      if (mons[i].name === monitorName) return mons[i]
    }
    if (i3Monitor) {
      return {
        name: monitorName,
        x: Number(i3Monitor.x) || 0,
        y: Number(i3Monitor.y) || 0,
        width: Number(i3Monitor.width) || 1920,
        height: Number(i3Monitor.height) || 1080,
        scale: Number(i3Monitor.scale) || 1
      }
    }
    if (!screen) return null
    return {
      name: monitorName,
      x: 0,
      y: 0,
      width: Number(screen.width) || 1920,
      height: Number(screen.height) || 1080,
      scale: Number(screen.devicePixelRatio) || 1
    }
  }

  readonly property string focusedMonitorName: {
    var pf = String(parsed.focusedMonitorName || "")
    if (pf !== "") return pf
    return I3.focusedMonitor ? String(I3.focusedMonitor.name || "") : monitorName
  }

  readonly property int slotsPerMonitor: 100
  readonly property int block: 0
  readonly property int activeWorkspaceId: parsed.activeWorkspaceId !== undefined ? parsed.activeWorkspaceId : -1
  readonly property var activeWorkspace: {
    var list = parsed.workspaces || []
    for (var i = 0; i < list.length; i++) {
      if (list[i].id === activeWorkspaceId) return list[i]
    }
    return null
  }
  readonly property var modes: ({})
  readonly property bool activeWorkspaceFloating: false
  readonly property bool activeWorkspaceHasFullscreen: {
    if (!(activeWorkspaceId >= 1)) return false
    var list = parsed.windows || []
    for (var i = 0; i < list.length; i++) {
      if (!list[i].minimized && list[i].workspaceId === activeWorkspaceId && list[i].fullscreen) return true
    }
    return false
  }
  readonly property var rawWindows: parsed.windows || []
  readonly property var rawWorkspaces: parsed.workspaces || []
  readonly property var workspaceSlots: {
    var ids = [1, 2, 3, 4, 5]
    var list = root.rawWorkspaces || []
    for (var i = 0; i < list.length; i++) {
      if (list[i].id >= 1 && ids.indexOf(list[i].id) === -1) ids.push(list[i].id)
    }
    ids.sort(function(a, b) { return a - b })
    return ids.map(function(id) { return { id: id, slot: id } })
  }
  readonly property var peekWindow: null
  readonly property var terminalEntries: appResolver.terminalEntries

  function entryForAppId(appId) { return appResolver.entryForAppId(appId) }
  function entryById(id) { return appResolver.entryById(id) }
  function iconForKey(key) { return appResolver.iconForKey(key) }
  function nameForKey(key) { return appResolver.nameForKey(key) }
  function launchEntry(entry) { appResolver.launchEntry(entry) }

  function readMode(workspaceId, force) {}
  function ensureModesForWorkspaces(ids) {}
  function startPeek(win) {}
  function endPeek(commitSelection) {}
  function reorderWorkspaces(pairs, fromWsId, toSlotIndex) { return false }

  function refreshAll() {
    if (!hasIpcSocket) return
    I3.refreshMonitors()
    I3.refreshWorkspaces()
    scheduleRefresh()
  }

  function scheduleRefresh() {
    if (!hasIpcSocket) return
    treeTimer.restart()
  }

  function workspaceRefParams(workspaceId) {
    var id = Math.floor(Number(workspaceId) || 0)
    if (id < 1) return {}
    var map = root.parsed.wsRefById || {}
    var meta = map[id]
    if (meta && meta.num >= 1) return { workspaceNum: meta.num, workspaceName: meta.name }
    if (meta && meta.name) return { workspaceName: meta.name }
    return { workspaceNum: id }
  }

  function focusWorkspace(workspaceId) {
    var cmd = CompositorAdapter.buildSwayDispatch("focusWorkspace", workspaceRefParams(workspaceId))
    if (cmd !== "") {
      I3.dispatch(cmd)
      scheduleRefresh()
    }
  }

  function focusWindow(win, targetWorkspaceId) {
    if (!win) return
    var cmd = CompositorAdapter.buildSwayDispatch("focusWindow", {
      conId: win.conId,
      minimized: win.minimized === true
    })
    if (cmd !== "") {
      if (win.minimized === true && win.conId) {
        var nextMap = Object.assign({}, root.minimizedFromMap)
        delete nextMap[String(win.conId)]
        root.minimizedFromMap = nextMap
      }
      I3.dispatch(cmd)
      scheduleRefresh()
      return
    }
    if (win.wayland && typeof win.wayland.activate === "function") win.wayland.activate()
  }

  function minimizeWindow(win, workspaceId) {
    if (!win || !win.conId) return
    var fromWs = workspaceId >= 1 ? workspaceId : (win.workspaceId >= 1 ? win.workspaceId : root.activeWorkspaceId)
    if (fromWs >= 1) {
      var nextMap = Object.assign({}, root.minimizedFromMap)
      nextMap[String(win.conId)] = fromWs
      root.minimizedFromMap = nextMap
    }
    var cmd = CompositorAdapter.buildSwayDispatch("minimizeWindow", { conId: win.conId })
    if (cmd !== "") {
      I3.dispatch(cmd)
      scheduleRefresh()
    }
  }

  function moveWindowToWorkspace(win, targetWorkspaceId, follow) {
    if (!win) return
    var p = Object.assign({ conId: win.conId, follow: follow === true }, workspaceRefParams(targetWorkspaceId))
    var cmd = CompositorAdapter.buildSwayDispatch("moveWindowToWorkspace", p)
    if (cmd !== "") {
      I3.dispatch(cmd)
      scheduleRefresh()
    }
  }

  function closeWindow(win) {
    if (!win) return
    if (win.wayland && typeof win.wayland.close === "function") {
      win.wayland.close()
      scheduleRefresh()
      return
    }
    var cmd = CompositorAdapter.buildSwayDispatch("closeWindow", { conId: win.conId })
    if (cmd !== "") {
      I3.dispatch(cmd)
      scheduleRefresh()
    }
  }

  Timer {
    id: treeTimer
    interval: 40
    repeat: false
    onTriggered: {
      if (root.hasIpcSocket && !treeProc.running) treeProc.running = true
    }
  }

  Process {
    id: treeProc
    command: [root.ipcTool, "-t", "get_tree"]
    stdout: StdioCollector {
      onStreamFinished: {
        var raw = String(text || "").trim()
        if (!raw) return
        try {
          root.rawTree = JSON.parse(raw)
        } catch (e) {
          console.warn("gabenavarro.taskbar SwayBackend get_tree parse failed:", e)
        }
      }
    }
  }

  I3IpcListener {
    subscriptions: ["window", "workspace", "output"]
    onIpcEvent: root.scheduleRefresh()
  }

  Component.onCompleted: refreshAll()
}
