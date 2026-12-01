import QtQuick
import Quickshell
import Quickshell.Wayland
import "../models/CompositorAdapter.js" as CompositorAdapter

// Generic wlroots / ext-foreign-toplevel-list Wayland adapter implementing the
// CompositorBackend contract without compositor-specific IPC.
Item {
  id: root
  visible: false

  property var screen: null
  property bool captureBaseOpacity: false
  property bool reordering: false

  signal reorderFinished(bool ok)

  readonly property string backendName: "wayland"
  readonly property var capabilities: CompositorAdapter.defaultCapabilities("wayland")

  // Stable numeric ID assignment across ToplevelManager updates (mutated in-place
  // so rawWindows does not trigger binding loops).
  readonly property var idState: ({ nextId: 1, entries: [] })

  AppResolver {
    id: appResolver
  }

  function idForToplevel(tl) {
    var entries = idState.entries
    for (var i = 0; i < entries.length; i++) {
      if (entries[i].tl === tl) return entries[i].id
    }
    var assigned = idState.nextId
    idState.nextId = assigned + 1
    entries.push({ tl: tl, id: assigned })
    return assigned
  }

  function pruneIdTable(liveToplevels) {
    var entries = idState.entries
    for (var i = entries.length - 1; i >= 0; i--) {
      if (liveToplevels.indexOf(entries[i].tl) === -1) {
        entries.splice(i, 1)
      }
    }
  }

  readonly property string monitorName: screen ? String(screen.name || "") : ""
  readonly property var monitor: {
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
  readonly property string focusedMonitorName: monitorName

  readonly property int slotsPerMonitor: 10
  readonly property int block: 0
  readonly property int activeWorkspaceId: 1
  readonly property var activeWorkspace: ({
    id: 1,
    name: "1",
    monitorName: monitorName,
    active: true
  })
  readonly property var modes: ({})
  readonly property bool activeWorkspaceFloating: false
  readonly property bool activeWorkspaceHasFullscreen: {
    var list = rawWindows
    for (var i = 0; i < list.length; i++) {
      if (!list[i].minimized && list[i].fullscreen) return true
    }
    return false
  }

  readonly property var rawWorkspaces: [activeWorkspace]
  readonly property var workspaceSlots: []
  readonly property var peekWindow: null
  readonly property var terminalEntries: appResolver.terminalEntries

  readonly property var rawWindows: {
    var _appsRev = (DesktopEntries.applications.values || []).length
    var toplevels = CompositorAdapter.toArray(ToplevelManager.toplevels.values)
    var out = []

    for (var i = 0; i < toplevels.length; i++) {
      var tl = toplevels[i]
      if (!tl || !tl.appId || tl.parent) continue

      var tlScreens = CompositorAdapter.toArray(tl.screens)
      if (root.screen && tlScreens.length > 0 && tlScreens.indexOf(root.screen) === -1) {
        continue
      }

      var winId = idForToplevel(tl)
      var address = CompositorAdapter.toHexAddress(winId)
      if (!address) continue

      var appId = String(tl.appId)
      var info = appResolver.resolveAppInfo(appId)
      var title = String(tl.title || info.defaultName || appId)

      out.push({
        key: info.key,
        hasEntry: info.hasEntry,
        appId: appId,
        title: title,
        address: address,
        workspaceId: 1,
        workspaceName: "1",
        workspaceSlot: 1,
        minimized: Boolean(tl.minimized),
        minimizedFrom: 1,
        activated: Boolean(tl.activated),
        urgent: false,
        isFloating: false,
        fullscreen: Boolean(tl.fullscreen),
        hasFloatingTag: false,
        hasTransparentTag: false,
        x: 0,
        y: 0,
        width: 0,
        height: 0,
        monitorId: -1,
        focusHistoryID: tl.activated ? 0 : (out.length + 1),
        tags: [],
        wayland: tl
      })
    }
    return out
  }

  Connections {
    target: ToplevelManager.toplevels
    function onValuesChanged() {
      root.pruneIdTable(CompositorAdapter.toArray(ToplevelManager.toplevels.values))
    }
  }

  function entryForAppId(appId) { return appResolver.entryForAppId(appId) }
  function entryById(id) { return appResolver.entryById(id) }
  function iconForKey(key) { return appResolver.iconForKey(key) }
  function nameForKey(key) { return appResolver.nameForKey(key) }
  function launchEntry(entry) { appResolver.launchEntry(entry) }

  function readMode(workspaceId, force) {}
  function ensureModesForWorkspaces(ids) {}
  function refreshAll() {}
  function focusWorkspace(workspaceId) {}
  function moveWindowToWorkspace(win, targetWorkspaceId, follow) {}
  function reorderWorkspaces(pairs, fromWsId, toSlotIndex) { return false }
  function startPeek(win) {}
  function endPeek(commitSelection) {}

  function focusWindow(win, targetWorkspaceId) {
    if (!win || !win.wayland) return
    win.wayland.minimized = false
    if (typeof win.wayland.activate === "function") win.wayland.activate()
  }

  function minimizeWindow(win, workspaceId) {
    if (!win || !win.wayland) return
    win.wayland.minimized = true
  }

  function closeWindow(win) {
    if (!win || !win.wayland) return
    if (typeof win.wayland.close === "function") win.wayland.close()
  }
}
