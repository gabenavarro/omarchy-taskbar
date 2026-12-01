import QtQuick
import Quickshell
import "../models/CompositorAdapter.js" as CompositorAdapter

// Unified compositor backend facade. Detects the active Wayland compositor
// (or honors preferredBackend / OMARCHY_TASKBAR_BACKEND) and instantiates only
// that backend adapter via Loader.
Item {
  id: root
  visible: false

  property var screen: null
  property bool captureBaseOpacity: true
  property string preferredBackend: "auto"

  signal reorderFinished(bool ok)

  AppResolver {
    id: fallbackResolver
  }

  readonly property string resolvedBackend: CompositorAdapter.detectCompositor({
    OMARCHY_TASKBAR_BACKEND: Quickshell.env("OMARCHY_TASKBAR_BACKEND"),
    HYPRLAND_INSTANCE_SIGNATURE: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE"),
    NIRI_SOCKET: Quickshell.env("NIRI_SOCKET"),
    SWAYSOCK: Quickshell.env("SWAYSOCK"),
    I3SOCK: Quickshell.env("I3SOCK"),
    WAYLAND_DISPLAY: Quickshell.env("WAYLAND_DISPLAY")
  }, preferredBackend)

  readonly property string backendName: loader.item ? loader.item.backendName : resolvedBackend
  readonly property var capabilities: loader.item && loader.item.capabilities
    ? loader.item.capabilities
    : CompositorAdapter.defaultCapabilities(resolvedBackend)

  readonly property bool reordering: loader.item ? Boolean(loader.item.reordering) : false
  readonly property var monitor: loader.item ? loader.item.monitor : null
  readonly property string focusedMonitorName: loader.item ? String(loader.item.focusedMonitorName || "") : ""
  readonly property string monitorName: loader.item ? String(loader.item.monitorName || "") : (screen ? String(screen.name || "") : "")
  readonly property var activeWorkspace: loader.item ? loader.item.activeWorkspace : null
  readonly property int activeWorkspaceId: loader.item ? loader.item.activeWorkspaceId : -1
  readonly property int slotsPerMonitor: loader.item ? loader.item.slotsPerMonitor : 10
  readonly property int block: loader.item ? loader.item.block : 0
  readonly property var modes: loader.item && loader.item.modes ? loader.item.modes : ({})
  readonly property bool activeWorkspaceFloating: loader.item ? Boolean(loader.item.activeWorkspaceFloating) : false
  readonly property bool activeWorkspaceHasFullscreen: loader.item ? Boolean(loader.item.activeWorkspaceHasFullscreen) : false
  readonly property var terminalEntries: loader.item ? loader.item.terminalEntries : fallbackResolver.terminalEntries
  readonly property var rawWindows: loader.item && loader.item.rawWindows ? loader.item.rawWindows : []
  readonly property var rawWorkspaces: loader.item && loader.item.rawWorkspaces ? loader.item.rawWorkspaces : []
  readonly property var workspaceSlots: loader.item && loader.item.workspaceSlots ? loader.item.workspaceSlots : []
  readonly property var peekWindow: loader.item ? loader.item.peekWindow : null

  Loader {
    id: loader
    asynchronous: false
    source: Qt.resolvedUrl(CompositorAdapter.backendQmlFile(root.resolvedBackend))
    onLoaded: {
      if (item) {
        item.screen = Qt.binding(function() { return root.screen })
        item.captureBaseOpacity = Qt.binding(function() { return root.captureBaseOpacity })
      }
    }
  }

  Connections {
    target: loader.item
    ignoreUnknownSignals: true
    function onReorderFinished(ok) {
      root.reorderFinished(ok)
    }
  }

  function entryForAppId(appId) {
    return loader.item ? loader.item.entryForAppId(appId) : fallbackResolver.entryForAppId(appId)
  }

  function entryById(id) {
    return loader.item ? loader.item.entryById(id) : fallbackResolver.entryById(id)
  }

  function iconForKey(key) {
    return loader.item ? loader.item.iconForKey(key) : fallbackResolver.iconForKey(key)
  }

  function nameForKey(key) {
    return loader.item ? loader.item.nameForKey(key) : fallbackResolver.nameForKey(key)
  }

  function launchEntry(entry) {
    if (loader.item) loader.item.launchEntry(entry)
    else fallbackResolver.launchEntry(entry)
  }

  function readMode(workspaceId, force) {
    if (loader.item && typeof loader.item.readMode === "function") loader.item.readMode(workspaceId, force)
  }

  function ensureModesForWorkspaces(ids) {
    if (loader.item && typeof loader.item.ensureModesForWorkspaces === "function") loader.item.ensureModesForWorkspaces(ids)
  }

  function refreshAll() {
    if (loader.item && typeof loader.item.refreshAll === "function") loader.item.refreshAll()
  }

  function focusWorkspace(workspaceId) {
    if (loader.item && typeof loader.item.focusWorkspace === "function") loader.item.focusWorkspace(workspaceId)
  }

  function reorderWorkspaces(pairs, fromWsId, toSlotIndex) {
    if (loader.item && typeof loader.item.reorderWorkspaces === "function") {
      return loader.item.reorderWorkspaces(pairs, fromWsId, toSlotIndex)
    }
    return false
  }

  function focusWindow(win, targetWorkspaceId) {
    if (loader.item && typeof loader.item.focusWindow === "function") loader.item.focusWindow(win, targetWorkspaceId)
  }

  function minimizeWindow(win, workspaceId) {
    if (loader.item && typeof loader.item.minimizeWindow === "function") loader.item.minimizeWindow(win, workspaceId)
  }

  function moveWindowToWorkspace(win, targetWorkspaceId, follow) {
    if (loader.item && typeof loader.item.moveWindowToWorkspace === "function") {
      loader.item.moveWindowToWorkspace(win, targetWorkspaceId, follow)
    }
  }

  function closeWindow(win) {
    if (loader.item && typeof loader.item.closeWindow === "function") loader.item.closeWindow(win)
  }

  function startPeek(win) {
    if (loader.item && typeof loader.item.startPeek === "function") loader.item.startPeek(win)
  }

  function endPeek(commitSelection) {
    if (loader.item && typeof loader.item.endPeek === "function") loader.item.endPeek(commitSelection)
  }
}
