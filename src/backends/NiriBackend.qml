import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../models/TaskbarModel.js" as TaskbarModel
import "../models/CompositorAdapter.js" as CompositorAdapter

// Niri scrollable-tiling Wayland compositor adapter implementing the
// CompositorBackend contract via `niri msg --json`.
Item {
  id: root
  visible: false

  property var screen: null
  property bool captureBaseOpacity: false
  property bool reordering: false

  signal reorderFinished(bool ok)

  readonly property string backendName: "niri"
  readonly property var capabilities: CompositorAdapter.defaultCapabilities("niri")
  readonly property string socketPath: String(Quickshell.env("NIRI_SOCKET") || "").trim()

  property var niriState: CompositorAdapter.createNiriState()
  property var outputsMap: ({})

  AppResolver {
    id: appResolver
  }

  readonly property string monitorName: screen ? String(screen.name || "") : ""
  readonly property var monitor: {
    if (monitorName !== "" && outputsMap[monitorName]) return outputsMap[monitorName]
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
    var fo = String(niriState && niriState.focusedOutput ? niriState.focusedOutput : "")
    return fo !== "" ? fo : monitorName
  }

  readonly property var normalized: {
    var _appsRev = (DesktopEntries.applications.values || []).length
    var _tlRev = (ToplevelManager.toplevels.values || []).length
    return CompositorAdapter.normalizeNiriData(
      niriState ? niriState.workspaces : [],
      niriState ? niriState.windows : [],
      monitorName,
      ToplevelManager.toplevels.values,
      function(appId) { return appResolver.resolveAppInfo(appId) }
    )
  }

  readonly property int slotsPerMonitor: normalized.slotsPerMonitor || 100
  readonly property int block: normalized.block || 0
  readonly property int activeWorkspaceId: normalized.activeWorkspaceId !== undefined ? normalized.activeWorkspaceId : -1
  readonly property var activeWorkspace: {
    var list = normalized.workspaces || []
    for (var i = 0; i < list.length; i++) {
      if (list[i].id === activeWorkspaceId) return list[i]
    }
    return null
  }
  readonly property var modes: normalized.modes || ({})
  readonly property bool activeWorkspaceFloating: false
  readonly property bool activeWorkspaceHasFullscreen: {
    if (!(activeWorkspaceId >= 1)) return false
    var list = normalized.windows || []
    for (var i = 0; i < list.length; i++) {
      if (!list[i].minimized && list[i].workspaceId === activeWorkspaceId && list[i].fullscreen) return true
    }
    return false
  }
  readonly property var rawWindows: normalized.windows || []
  readonly property var rawWorkspaces: normalized.workspaces || []
  readonly property var workspaceSlots: {
    var mon = root.monitorName
    var out = []
    var list = root.rawWorkspaces
    for (var i = 0; i < list.length; i++) {
      if (!mon || list[i].monitorName === mon) {
        out.push({ id: list[i].id, slot: list[i].slot })
      }
    }
    return out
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

  function workspaceIdxForSynthId(wsId) {
    var num = Math.floor(Number(wsId) || 0)
    if (num < 1) return 0
    var map = root.normalized.nativeWsBySynthId || {}
    if (map[num] && map[num].idx >= 1) return map[num].idx
    return ((num - 1) % root.slotsPerMonitor) + 1
  }

  function refreshAll() {
    if (socketPath === "") return
    if (!outputsProc.running) outputsProc.running = true
    if (!eventStreamProc.running) eventStreamProc.running = true
  }

  function focusWorkspace(workspaceId) {
    var idx = workspaceIdxForSynthId(workspaceId)
    var args = CompositorAdapter.buildNiriActionArgs("focusWorkspace", { workspaceIndex: idx })
    if (args.length > 0) Quickshell.execDetached(args)
  }

  function focusWindow(win, targetWorkspaceId) {
    if (!win) return
    var args = CompositorAdapter.buildNiriActionArgs("focusWindow", { windowId: win.nativeId })
    if (args.length > 0) {
      Quickshell.execDetached(args)
      return
    }
    if (win.wayland && typeof win.wayland.activate === "function") win.wayland.activate()
  }

  function minimizeWindow(win, workspaceId) {}

  function moveWindowToWorkspace(win, targetWorkspaceId, follow) {
    if (!win) return
    var idx = workspaceIdxForSynthId(targetWorkspaceId)
    var args = CompositorAdapter.buildNiriActionArgs("moveWindowToWorkspace", {
      windowId: win.nativeId,
      targetIndex: idx,
      follow: follow === true
    })
    if (args.length > 0) Quickshell.execDetached(args)
  }

  function closeWindow(win) {
    if (!win) return
    if (win.wayland && typeof win.wayland.close === "function") {
      win.wayland.close()
      return
    }
    var args = CompositorAdapter.buildNiriActionArgs("closeWindow", { windowId: win.nativeId })
    if (args.length > 0) Quickshell.execDetached(args)
  }

  function reorderWorkspaces(pairs, fromWsId, toSlotIndex) {
    var fromIdx = workspaceIdxForSynthId(fromWsId)
    if (fromIdx < 1) {
      root.reorderFinished(false)
      return false
    }
    var mon = root.monitorName
    var monWs = []
    var allWs = root.rawWorkspaces || []
    for (var i = 0; i < allWs.length; i++) {
      if (!mon || allWs[i].monitorName === mon) monWs.push(allWs[i])
    }
    var targetIdx = (toSlotIndex >= 0 && toSlotIndex < monWs.length)
      ? monWs[toSlotIndex].idx
      : Math.max(1, Math.floor(Number(toSlotIndex) || 0) + 1)
    var args = CompositorAdapter.buildNiriActionArgs("reorderWorkspace", {
      fromIndex: fromIdx,
      toIndex: targetIdx
    })
    if (args.length === 0) {
      root.reorderFinished(false)
      return false
    }
    root.reordering = true
    Quickshell.execDetached(args)
    reorderDoneTimer.restart()
    return true
  }

  Timer {
    id: reorderDoneTimer
    interval: 120
    repeat: false
    onTriggered: {
      root.reordering = false
      root.refreshAll()
      root.reorderFinished(true)
    }
  }

  Process {
    id: outputsProc
    command: ["niri", "msg", "--json", "outputs"]
    stdout: StdioCollector {
      onStreamFinished: {
        var raw = String(text || "").trim()
        if (!raw) return
        try {
          var parsed = JSON.parse(raw)
          if (!parsed || typeof parsed !== "object") return
          var next = {}
          for (var name in parsed) {
            if (!Object.prototype.hasOwnProperty.call(parsed, name)) continue
            var outObj = parsed[name]
            if (!outObj) continue
            var logical = outObj.logical || {}
            next[name] = {
              name: String(outObj.name || name),
              x: Number(logical.x) || 0,
              y: Number(logical.y) || 0,
              width: Number(logical.width) || 1920,
              height: Number(logical.height) || 1080,
              scale: Number(logical.scale) || 1
            }
          }
          root.outputsMap = next
        } catch (e) {
          console.warn("gabenavarro.taskbar NiriBackend outputs parse failed:", e)
        }
      }
    }
  }

  Timer {
    id: reconnectTimer
    interval: 2000
    repeat: false
    onTriggered: {
      if (root.socketPath !== "" && !eventStreamProc.running) {
        eventStreamProc.running = true
      }
    }
  }

  Process {
    id: eventStreamProc
    command: ["niri", "msg", "--json", "event-stream"]
    running: root.socketPath !== ""
    stdout: SplitParser {
      onRead: function(line) {
        var trimmed = String(line || "").trim()
        if (!trimmed) return
        try {
          var ev = JSON.parse(trimmed)
          root.niriState = CompositorAdapter.reduceNiriEvent(root.niriState, ev)
        } catch (e) {}
      }
    }
    onExited: reconnectTimer.restart()
  }

  Component.onCompleted: refreshAll()
}
