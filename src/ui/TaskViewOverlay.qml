import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../backends"
import "../models/TaskbarModel.js" as TaskbarModel
import "../models/TaskViewModel.js" as TaskViewModel

// Fullscreen per-monitor Task View overlay ("overlay" entry point for
// gabenavarro.taskbar). Summoned via the bar Task View button or Super+Tab.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property bool opened: false

  signal refreshRequested()

  readonly property string configPath: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/omarchy/taskbar.json"
  property var configPinnedKeys: []
  property string configAccentMode: ""
  property string configCustomAccentColor: ""
  property var configWorkspaceNames: ({})

  // Featherweight tmpfs snapshot cache ($XDG_RUNTIME_DIR/omarchy-taskbar-cache)
  readonly property string snapshotCacheDir: {
    var rt = String(Quickshell.env("XDG_RUNTIME_DIR") || "").trim()
    return rt !== "" ? (rt + "/omarchy-taskbar-cache") : ""
  }
  property bool cacheDirReady: false
  property var snapshotMeta: ({})
  property int snapshotRevision: 0

  readonly property string effectiveAccentMode: {
    if (configAccentMode !== "") return TaskbarModel.normalizeAccentMode(configAccentMode)
    return "wallpaper"
  }

  readonly property color effectiveAccentColor: {
    if (effectiveAccentMode === "neutral") return Commons.Color.foreground
    if (effectiveAccentMode === "theme") return Commons.Color.accent
    if (effectiveAccentMode === "custom") {
      return TaskbarModel.isValidHexColor(configCustomAccentColor)
        ? Qt.color(configCustomAccentColor)
        : wallpaperAccent.extractedColor
    }
    return wallpaperAccent.extractedColor
  }

  WallpaperAccent {
    id: wallpaperAccent
    fallbackColor: Commons.Color.accent
  }

  readonly property url wallpaperThumbUrl: wallpaperAccent.lastResolvedPath && !Util.isVideoPath(wallpaperAccent.lastResolvedPath)
    ? Util.fileUrl(wallpaperAccent.lastResolvedPath)
    : ""

  function loadConfig(rawText) {
    var text = String(rawText || "").trim()
    if (!text) {
      root.configPinnedKeys = []
      root.configAccentMode = ""
      root.configCustomAccentColor = ""
      root.configWorkspaceNames = ({})
      return
    }
    try {
      var parsed = JSON.parse(text)
      if (parsed && typeof parsed === "object") {
        root.configPinnedKeys = Array.isArray(parsed.pinned)
          ? TaskbarModel.normalizePinnedIds(parsed.pinned)
          : []
        root.configAccentMode = parsed.accentMode
          ? TaskbarModel.normalizeAccentMode(parsed.accentMode)
          : ""
        root.configCustomAccentColor = TaskbarModel.isValidHexColor(parsed.customAccentColor)
          ? String(parsed.customAccentColor).trim()
          : ""
        root.configWorkspaceNames = TaskbarModel.normalizeWorkspaceNames(parsed.workspaceNames)
        return
      }
    } catch (e) {
      console.warn("gabenavarro.taskbar TaskViewOverlay: invalid taskbar.json:", e)
    }
    root.configPinnedKeys = []
    root.configAccentMode = ""
    root.configCustomAccentColor = ""
    root.configWorkspaceNames = ({})
  }

  function saveWorkspaceNames(nextNames) {
    var normalized = TaskbarModel.normalizeWorkspaceNames(nextNames)
    root.configWorkspaceNames = normalized
    configFile.setText(TaskbarModel.serializeTaskbarConfig(
      root.configPinnedKeys,
      root.configAccentMode,
      root.configCustomAccentColor,
      normalized
    ))
  }

  function setWorkspaceName(wsId, name) {
    var key = String(Math.floor(Number(wsId) || 0))
    if (!/^[1-9][0-9]*$/.test(key)) return
    var next = Object.assign({}, root.configWorkspaceNames)
    var cleaned = TaskbarModel.clampPlainText(name, 24)
    if (cleaned === "") delete next[key]
    else next[key] = cleaned
    saveWorkspaceNames(next)
  }

  function remapWorkspaceNamesAfterReorder(mapping) {
    if (!mapping || typeof mapping !== "object") return
    var next = TaskViewModel.remapWorkspaceNames(root.configWorkspaceNames, mapping)
    if (JSON.stringify(next) !== JSON.stringify(root.configWorkspaceNames)) {
      saveWorkspaceNames(next)
    }
  }

  function workspaceDisplayTitle(ws) {
    if (!ws) return ""
    var custom = root.configWorkspaceNames[String(ws.id)] || ""
    return TaskViewModel.formatWorkspaceTitle(ws.slot, custom, ws.isGuest === true)
  }

  function workspaceSlotTitle(wsId, slotsPerMonitor) {
    var slot = TaskViewModel.slotOf(wsId, slotsPerMonitor)
    var custom = root.configWorkspaceNames[String(wsId)] || ""
    return TaskViewModel.formatWorkspaceTitle(slot, custom, false)
  }

  function cachedSnapshotUrl(address) {
    if (!root.snapshotCacheDir) return ""
    var filename = TaskViewModel.safeSnapshotFilename(address)
    if (!filename) return ""
    var key = String(address || "").trim().toLowerCase()
    var entry = root.snapshotMeta[key]
    if (!entry || !entry.filename) return ""
    return Util.fileUrl(root.snapshotCacheDir + "/" + entry.filename) + "?v=" + entry.rev
  }

  function recordSnapshotFromItem(item, address) {
    if (!root.opened || !root.snapshotCacheDir || !root.cacheDirReady || !item) return
    if (item.width < 16 || item.height < 16) return
    var filename = TaskViewModel.safeSnapshotFilename(address)
    if (!filename) return
    var key = String(address || "").trim().toLowerCase()
    var now = Date.now()
    var existing = root.snapshotMeta[key]
    if (existing && (now - Number(existing.capturedAt || 0)) < 15000) return

    var fullPath = root.snapshotCacheDir + "/" + filename
    item.grabToImage(function(result) {
      if (!result) return
      if (!result.saveToFile(fullPath)) return
      var next = Object.assign({}, root.snapshotMeta)
      root.snapshotRevision += 1
      next[key] = {
        filename: filename,
        capturedAt: Date.now(),
        rev: root.snapshotRevision
      }
      root.snapshotMeta = next
    }, Qt.size(480, 270))
  }

  function pruneSnapshots(windows) {
    if (!root.snapshotCacheDir || !root.cacheDirReady) return
    var liveAddrs = []
    var list = TaskViewModel.toArray(windows)
    for (var i = 0; i < list.length; i++) {
      if (list[i] && list[i].address) liveAddrs.push(list[i].address)
    }
    var res = TaskViewModel.pruneSnapshotCache(root.snapshotMeta, liveAddrs, 24)
    if (res.removed.length > 0) {
      root.snapshotMeta = res.kept
      var rmPaths = res.removed.map(function(fname) {
        return root.snapshotCacheDir + "/" + fname
      })
      Util.execArgv(["rm", "-f"].concat(rmPaths))
    }
  }

  FileView {
    id: configFile
    path: root.configPath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.loadConfig(text())
    onLoadFailed: root.loadConfig("")
    onFileChanged: reload()
  }

  function open(payloadJson) {
    if (root.snapshotCacheDir && !root.cacheDirReady) {
      Util.execArgv(["mkdir", "-p", root.snapshotCacheDir])
      root.cacheDirReady = true
    }
    wallpaperAccent.refresh(false)
    configFile.reload()
    root.refreshRequested()
    root.opened = true
  }

  function close() {
    if (!root.opened) return
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function") {
      root.shell.hide("gabenavarro.taskbar")
    }
  }

  function toggle(payloadJson) {
    if (root.opened) root.close()
    else root.open(payloadJson || "{}")
  }

  Variants {
    model: Quickshell.screens

    delegate: PanelWindow {
      id: surface

      required property var modelData

      readonly property string monitorName: modelData ? String(modelData.name || "") : ""
      readonly property var targetMonitor: backend.monitor
      readonly property real monitorX: targetMonitor ? Number(targetMonitor.x || 0) : 0
      readonly property real monitorY: targetMonitor ? Number(targetMonitor.y || 0) : 0
      readonly property real monitorW: modelData ? Number(modelData.width || 1920) : 1920
      readonly property real monitorH: modelData ? Number(modelData.height || 1080) : 1080

      readonly property bool barVisible: !(root.shell && root.shell.bar && root.shell.bar.barHidden)
      readonly property string barPos: (root.shell && root.shell.bar && root.shell.bar.position)
        ? String(root.shell.bar.position)
        : "top"
      readonly property int barThickness: {
        if (root.shell && root.shell.bar && typeof root.shell.bar.barSizeFor === "function") {
          var sz = Number(root.shell.bar.barSizeFor(monitorName))
          if (sz > 0) return sz
        }
        return Style.bar.sizeHorizontal
      }
      readonly property var overlayInsets: TaskViewModel.computeOverlayInsets(
        barPos, barThickness, barVisible, backend.activeWorkspaceHasFullscreen
      )
      readonly property int expectedWidth: modelData
        ? Math.max(1, modelData.width - overlayInsets.left - overlayInsets.right)
        : 0
      readonly property int expectedHeight: modelData
        ? Math.max(1, modelData.height - overlayInsets.top - overlayInsets.bottom)
        : 0

      readonly property bool activeMatchesAnyScreen: {
        var focused = backend.focusedMonitorName
        if (!focused) return false
        var screens = Quickshell.screens
        for (var i = 0; i < screens.length; i++) {
          if (String(screens[i].name || "") === focused) return true
        }
        return false
      }

      readonly property bool isPrimaryInput: activeMatchesAnyScreen
        ? (monitorName === backend.focusedMonitorName)
        : (Quickshell.screens.length > 0 && Quickshell.screens[0] === modelData)

      readonly property bool contentReady: root.opened && backingWindowVisible && !!modelData
        && width === expectedWidth && height === expectedHeight
        && !!targetMonitor && (!(Number(targetMonitor.scale) > 0) || Math.round(devicePixelRatio * 120) === Math.round(targetMonitor.scale * 120))
      property bool contentRevealed: false
      property bool focusPrimed: false

      Timer {
        id: focusPrimeTimer
        interval: 75
        repeat: false
        onTriggered: if (root.opened) surface.focusPrimed = true
      }

      function beginFocusPrime() {
        if (root.opened && surface.isPrimaryInput && surface.backingWindowVisible) {
          focusPrimeTimer.restart()
        }
      }

      onBackingWindowVisibleChanged: beginFocusPrime()

      onContentReadyChanged: {
        contentRevealed = false
        if (contentReady) {
          Qt.callLater(function() {
            if (surface.contentReady) surface.contentRevealed = true
          })
        }
      }

      onDevicePixelRatioChanged: if (root.opened) backend.refreshAll()

      visible: root.opened && !!modelData && !!targetMonitor
      screen: modelData
      anchors { top: true; left: true; bottom: true; right: true }
      margins {
        top: surface.overlayInsets.top
        bottom: surface.overlayInsets.bottom
        left: surface.overlayInsets.left
        right: surface.overlayInsets.right
      }
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "omarchy-taskbar-taskview"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: !root.opened
        ? WlrKeyboardFocus.None
        : (isPrimaryInput
            ? (focusPrimed ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive)
            : WlrKeyboardFocus.OnDemand)

      CompositorBackend {
        id: backend
        screen: surface.modelData
        captureBaseOpacity: false
      }

      property int selectedWorkspaceId: -1
      property int selectedWindowIndex: 0
      property int pendingHoverWorkspaceId: -1

      // Drag-and-drop state (window card -> workspace card / + New)
      property bool dragActive: false
      property var dragWin: null
      property real dragX: 0
      property real dragY: 0
      property var hoveredDropTarget: null

      // Workspace drag-to-reorder & inline rename state
      property bool wsDragActive: false
      property int wsDragId: -1
      property string wsDragLabel: ""
      property int wsDragFromIndex: -1
      property int wsDragTargetIndex: -1
      property real wsDragX: 0
      property real wsDragY: 0
      property real wsDragIndicatorX: -1
      property int renamingWorkspaceId: -1
      property string renameDraft: ""

      readonly property var monitorWorkspaces: TaskViewModel.buildMonitorWorkspaces(
        backend.rawWorkspaces,
        backend.rawWindows,
        backend.block,
        backend.slotsPerMonitor,
        backend.monitorName,
        backend.activeWorkspaceId
      )

      readonly property var ownBlockWorkspaces: {
        var out = []
        for (var i = 0; i < monitorWorkspaces.length; i++) {
          if (monitorWorkspaces[i] && !monitorWorkspaces[i].isGuest) out.push(monitorWorkspaces[i])
        }
        return out
      }

      readonly property int effectiveSelectedWorkspaceId: {
        var list = monitorWorkspaces
        for (var i = 0; i < list.length; i++) {
          if (list[i].id === selectedWorkspaceId) return selectedWorkspaceId
        }
        if (backend.activeWorkspaceId >= 1) {
          for (var j = 0; j < list.length; j++) {
            if (list[j].id === backend.activeWorkspaceId) return backend.activeWorkspaceId
          }
        }
        return list.length > 0 ? list[0].id : -1
      }

      readonly property int nextFreeWsId: TaskViewModel.nextFreeWorkspaceId(
        backend.rawWorkspaces,
        backend.rawWindows,
        backend.block,
        backend.slotsPerMonitor,
        backend.activeWorkspaceId
      )

      readonly property var selectedWindows: TaskViewModel.windowsForWorkspace(
        backend.rawWindows,
        effectiveSelectedWorkspaceId
      )

      onSelectedWindowsChanged: {
        if (selectedWindows.length === 0) {
          selectedWindowIndex = 0
        } else if (selectedWindowIndex >= selectedWindows.length) {
          selectedWindowIndex = selectedWindows.length - 1
        } else if (selectedWindowIndex < 0) {
          selectedWindowIndex = 0
        }
      }

      function clearDrag() {
        dragActive = false
        dragWin = null
        hoveredDropTarget = null
      }

      function clearWsDrag() {
        wsDragActive = false
        wsDragId = -1
        wsDragLabel = ""
        wsDragFromIndex = -1
        wsDragTargetIndex = -1
        wsDragIndicatorX = -1
      }

      function startRename(wsId) {
        if (!(wsId >= 1)) return
        clearDrag()
        clearWsDrag()
        selectedWorkspaceId = wsId
        renameDraft = root.configWorkspaceNames[String(wsId)] || ""
        renamingWorkspaceId = wsId
      }

      function commitRename() {
        if (!(renamingWorkspaceId >= 1)) return
        var id = renamingWorkspaceId
        var draft = renameDraft
        renamingWorkspaceId = -1
        root.setWorkspaceName(id, draft)
        if (root.opened && surface.isPrimaryInput) {
          Qt.callLater(function() { keyCatcher.forceActiveFocus() })
        }
      }

      function cancelRename() {
        if (!(renamingWorkspaceId >= 1)) return
        renamingWorkspaceId = -1
        if (root.opened && surface.isPrimaryInput) {
          Qt.callLater(function() { keyCatcher.forceActiveFocus() })
        }
      }

      function ownBlockIndexOf(wsId) {
        for (var i = 0; i < ownBlockWorkspaces.length; i++) {
          if (ownBlockWorkspaces[i].id === wsId) return i
        }
        return -1
      }

      function updateWorkspaceDrag(px) {
        var rects = []
        for (var i = 0; i < wsRepeater.count; i++) {
          var item = wsRepeater.itemAt(i)
          if (!item || !item.visible || item.wsData.isGuest) continue
          var pos = item.mapToItem(overlayContent, 0, 0)
          rects.push({
            index: rects.length,
            id: item.wsData.id,
            x: pos.x,
            width: item.width
          })
        }
        var hit = TaskViewModel.hitTestWorkspaceReorderIndex(px, rects, wsDragFromIndex)
        if (hit) {
          wsDragTargetIndex = hit.targetIndex
          wsDragIndicatorX = hit.indicatorX
        } else {
          wsDragTargetIndex = wsDragFromIndex
          wsDragIndicatorX = -1
        }
      }

      function performWorkspaceReorder(fromIdx, toIdx) {
        if (backend.capabilities.workspaceReorder !== true || backend.reordering) return
        var ownIds = ownBlockWorkspaces.map(function(ws) { return ws.id })
        var plan = TaskViewModel.computeWorkspaceReorderPlan(ownIds, fromIdx, toIdx)
        if (!plan.changed) return
        root.remapWorkspaceNamesAfterReorder(plan.mapping)
        if (plan.mapping[selectedWorkspaceId] !== undefined) {
          selectedWorkspaceId = plan.mapping[selectedWorkspaceId]
        }
        backend.reorderWorkspaces(plan.pairs, ownIds[fromIdx], toIdx)
      }

      function modeGlyph(mode) {
        if (mode === "scrolling") return "󰝥"
        if (mode === "floating") return "󰔶"
        return "󱓻"
      }

      function selectWorkspace(wsId) {
        selectedWorkspaceId = wsId
        selectedWindowIndex = 0
        backend.readMode(wsId, false)
      }

      function stepWorkspace(delta) {
        var list = monitorWorkspaces
        if (list.length === 0) return
        var cur = -1
        for (var i = 0; i < list.length; i++) {
          if (list[i].id === effectiveSelectedWorkspaceId) { cur = i; break }
        }
        var nextIdx = TaskViewModel.stepWorkspaceIndex(cur, list.length, delta)
        if (nextIdx >= 0 && nextIdx < list.length) {
          selectWorkspace(list[nextIdx].id)
        }
      }

      function updateDragTarget(px, py) {
        var rects = []
        for (var i = 0; i < wsRepeater.count; i++) {
          var item = wsRepeater.itemAt(i)
          if (!item || !item.visible) continue
          var pos = item.mapToItem(overlayContent, 0, 0)
          rects.push({
            id: item.wsData.id,
            kind: "workspace",
            x: pos.x,
            y: pos.y,
            width: item.width,
            height: item.height
          })
        }
        if (newWorkspaceCard.visible && surface.nextFreeWsId >= 1) {
          var npos = newWorkspaceCard.mapToItem(overlayContent, 0, 0)
          rects.push({
            id: surface.nextFreeWsId,
            kind: "new",
            x: npos.x,
            y: npos.y,
            width: newWorkspaceCard.width,
            height: newWorkspaceCard.height
          })
        }
        hoveredDropTarget = TaskViewModel.hitTestDropTarget(px, py, rects)
      }

      function focusWindowAndClose(win) {
        if (!win) return
        var fallbackWs = surface.effectiveSelectedWorkspaceId >= 1
          ? surface.effectiveSelectedWorkspaceId
          : backend.activeWorkspaceId
        var targetWs = win.minimized
          ? (win.minimizedFrom >= 1 ? win.minimizedFrom : fallbackWs)
          : (win.workspaceId >= 1 ? win.workspaceId : fallbackWs)
        root.close()
        backend.focusWindow(win, targetWs)
      }

      function jumpToWorkspaceAndClose(wsId) {
        if (!(wsId >= 1)) return
        root.close()
        backend.focusWorkspace(wsId)
      }

      Connections {
        target: root
        function onRefreshRequested() {
          backend.refreshAll()
        }
        function onOpenedChanged() {
          if (root.opened) {
            surface.focusPrimed = false
            surface.beginFocusPrime()
            surface.clearDrag()
            surface.clearWsDrag()
            surface.renamingWorkspaceId = -1
            surface.selectedWorkspaceId = backend.activeWorkspaceId
            surface.selectedWindowIndex = 0
            var ids = surface.monitorWorkspaces.map(function(ws) { return ws.id })
            backend.ensureModesForWorkspaces(ids)
            root.pruneSnapshots(backend.rawWindows)
            if (surface.isPrimaryInput) {
              Qt.callLater(function() { keyCatcher.forceActiveFocus() })
            }
          } else {
            focusPrimeTimer.stop()
            surface.focusPrimed = false
            wsHoverTimer.stop()
            surface.clearDrag()
            surface.clearWsDrag()
            surface.renamingWorkspaceId = -1
          }
        }
      }

      Connections {
        target: surface
        function onIsPrimaryInputChanged() {
          if (root.opened && surface.isPrimaryInput) {
            if (!surface.focusPrimed) surface.beginFocusPrime()
            Qt.callLater(function() { keyCatcher.forceActiveFocus() })
          }
        }
      }

      Connections {
        target: backend
        function onActiveWorkspaceIdChanged() {
          if (root.opened && backend.activeWorkspaceId >= 1) {
            surface.selectedWorkspaceId = backend.activeWorkspaceId
            surface.selectedWindowIndex = 0
          }
        }
      }

      Item {
        id: overlayContent
        anchors.fill: parent
        opacity: surface.contentRevealed ? 1 : 0

        Behavior on opacity {
          NumberAnimation {
            duration: Style.duration(150)
            easing.type: Easing.OutCubic
          }
        }

        // Blurred wallpaper + dark translucent scrim backdrop
        Rectangle {
          anchors.fill: parent
          color: Commons.Color.background

          BackgroundMedia {
            id: bgMedia
            anchors.fill: parent
            path: wallpaperAccent.lastResolvedPath && !Util.isVideoPath(wallpaperAccent.lastResolvedPath)
              ? wallpaperAccent.lastResolvedPath
              : ""
            cached: true
            constrainDecode: true
            decodeSize: Qt.size(Math.max(1, surface.width), Math.max(1, surface.height))
          }

          MultiEffect {
            anchors.fill: bgMedia
            source: bgMedia
            autoPaddingEnabled: false
            blurEnabled: bgMedia.ready
            blur: 1.0
            blurMax: 64
            blurMultiplier: 1.0
            contrast: -0.06
          }

          Rectangle {
            anchors.fill: parent
            color: Util.alpha(Commons.Color.background, 0.72)
          }
        }

        // Clicking empty backdrop dismisses Task View
        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          onClicked: {
            if (surface.renamingWorkspaceId >= 1) surface.commitRename()
            else root.close()
          }
        }

        Timer {
          id: wsHoverTimer
          interval: 120
          repeat: false
          onTriggered: {
            if (!surface.dragActive && !surface.wsDragActive && surface.renamingWorkspaceId === -1 && surface.pendingHoverWorkspaceId >= 1) {
              surface.selectWorkspace(surface.pendingHoverWorkspaceId)
            }
          }
        }

        Item {
          id: keyCatcher
          anchors.fill: parent
          focus: true

          Keys.priority: Keys.BeforeItem
          Keys.onPressed: function(event) {
            if (!root.opened) return
            if (surface.renamingWorkspaceId >= 1) return

            if (event.key === Qt.Key_Escape) {
              if (surface.wsDragActive) surface.clearWsDrag()
              else if (surface.dragActive) surface.clearDrag()
              else root.close()
              event.accepted = true
              return
            }

            if (event.key === Qt.Key_F2) {
              if (surface.effectiveSelectedWorkspaceId >= 1) {
                surface.startRename(surface.effectiveSelectedWorkspaceId)
              }
              event.accepted = true
              return
            }

            if (event.key === Qt.Key_Tab && (event.modifiers & Qt.MetaModifier)) {
              root.close()
              event.accepted = true
              return
            }

            if ((event.modifiers & Qt.ControlModifier) && (event.modifiers & Qt.ShiftModifier)
                && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) {
              if (backend.capabilities.workspaceReorder === true) {
                var ownIdx = surface.ownBlockIndexOf(surface.effectiveSelectedWorkspaceId)
                var delta = event.key === Qt.Key_Left ? -1 : 1
                if (ownIdx >= 0 && ownIdx + delta >= 0 && ownIdx + delta < surface.ownBlockWorkspaces.length) {
                  surface.performWorkspaceReorder(ownIdx, ownIdx + delta)
                }
              }
              event.accepted = true
              return
            }

            if (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
              surface.stepWorkspace(-1)
              event.accepted = true
              return
            }

            if (event.key === Qt.Key_Tab) {
              surface.stepWorkspace(1)
              event.accepted = true
              return
            }

            var winCount = surface.selectedWindows.length
            var cards = masonryContainer.masonry.cards

            if (event.key === Qt.Key_Left || event.key === Qt.Key_H) {
              if (winCount > 0) surface.selectedWindowIndex = TaskViewModel.moveSpatialSelection(cards, surface.selectedWindowIndex, "left")
              event.accepted = true
              return
            }
            if (event.key === Qt.Key_Right || event.key === Qt.Key_L) {
              if (winCount > 0) surface.selectedWindowIndex = TaskViewModel.moveSpatialSelection(cards, surface.selectedWindowIndex, "right")
              event.accepted = true
              return
            }
            if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
              if (winCount > 0) surface.selectedWindowIndex = TaskViewModel.moveSpatialSelection(cards, surface.selectedWindowIndex, "up")
              event.accepted = true
              return
            }
            if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
              if (winCount > 0) surface.selectedWindowIndex = TaskViewModel.moveSpatialSelection(cards, surface.selectedWindowIndex, "down")
              event.accepted = true
              return
            }

            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
              if (winCount > 0 && surface.selectedWindowIndex >= 0 && surface.selectedWindowIndex < winCount) {
                surface.focusWindowAndClose(surface.selectedWindows[surface.selectedWindowIndex])
              } else {
                surface.jumpToWorkspaceAndClose(surface.effectiveSelectedWorkspaceId)
              }
              event.accepted = true
              return
            }

            if (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace) {
              if (winCount > 0 && surface.selectedWindowIndex >= 0 && surface.selectedWindowIndex < winCount) {
                backend.closeWindow(surface.selectedWindows[surface.selectedWindowIndex])
              }
              event.accepted = true
              return
            }

            if ((event.key === Qt.Key_N || event.key === Qt.Key_Plus) && backend.capabilities.workspaces === true) {
              if (surface.nextFreeWsId >= 1) {
                surface.jumpToWorkspaceAndClose(surface.nextFreeWsId)
              }
              event.accepted = true
              return
            }

            if (backend.capabilities.workspaces === true && event.key >= Qt.Key_0 && event.key <= Qt.Key_9 && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier))) {
              var slot = event.key === Qt.Key_0 ? 10 : (event.key - Qt.Key_0)
              var targetId = backend.block * backend.slotsPerMonitor + slot
              var existsInStrip = false
              for (var i = 0; i < surface.monitorWorkspaces.length; i++) {
                if (surface.monitorWorkspaces[i].id === targetId) { existsInStrip = true; break }
              }
              if (existsInStrip && surface.effectiveSelectedWorkspaceId !== targetId) {
                surface.selectWorkspace(targetId)
              } else {
                surface.jumpToWorkspaceAndClose(targetId)
              }
              event.accepted = true
            }
          }

          // Top bar: occupied + active workspaces strip + "+ New" + Close button (docked directly below taskbar)
          Rectangle {
            id: topStripBar
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: Style.space(134)
            color: Util.alpha(Commons.Color.popups.background, 0.56)

            Rectangle {
              anchors.top: parent.top
              anchors.left: parent.left
              anchors.right: parent.right
              height: 1
              color: Util.alpha(Commons.Color.popups.border, 0.45)
            }

            Rectangle {
              anchors.bottom: parent.bottom
              anchors.left: parent.left
              anchors.right: parent.right
              height: 1
              color: Util.alpha(Commons.Color.popups.border, 0.45)
            }

            // Swallow clicks on top strip header bar itself without closing
            MouseArea {
              anchors.fill: parent
              acceptedButtons: Qt.LeftButton | Qt.RightButton
              onClicked: function(mouse) { mouse.accepted = true }
            }

            Flickable {
              id: wsStripFlick
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              anchors.left: parent.left
              anchors.right: overlayCloseBtn.left
              anchors.leftMargin: Style.space(28)
              anchors.rightMargin: Style.space(16)
              contentWidth: wsStripRow.implicitWidth
              contentHeight: height
              clip: true
              boundsBehavior: Flickable.StopAtBounds
              interactive: contentWidth > width

              WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                enabled: wsStripFlick.contentWidth > wsStripFlick.width
                onWheel: function(event) {
                  var delta = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x
                  wsStripFlick.contentX = Util.clamp(
                    wsStripFlick.contentX - delta * 0.45,
                    0,
                    Math.max(0, wsStripFlick.contentWidth - wsStripFlick.width)
                  )
                }
              }

              Row {
                id: wsStripRow
                x: wsStripRow.implicitWidth < wsStripFlick.width
                  ? Math.round((wsStripFlick.width - wsStripRow.implicitWidth) / 2)
                  : 0
                y: Math.round((wsStripFlick.height - height) / 2)
                spacing: Style.space(12)

                Repeater {
                  id: wsRepeater
                  model: surface.monitorWorkspaces

                  delegate: Item {
                    id: wsCardDelegate
                    required property var modelData
                    required property int index

                    readonly property var wsData: modelData
                    readonly property bool isSelected: wsData.id === surface.effectiveSelectedWorkspaceId
                    readonly property bool isActiveWs: wsData.active === true
                    readonly property bool isDropHovered: surface.dragActive
                      && surface.hoveredDropTarget
                      && surface.hoveredDropTarget.kind === "workspace"
                      && surface.hoveredDropTarget.id === wsData.id
                    readonly property bool isHovered: wsCardMouse.containsMouse || isDropHovered
                    readonly property string wsMode: backend.modes[wsData.id] || "dwindle"
                    readonly property var wsWindows: TaskViewModel.windowsForWorkspace(backend.rawWindows, wsData.id)
                    readonly property int visibleWindowCount: {
                      var count = 0
                      for (var i = 0; i < wsWindows.length; i++) {
                        if (wsWindows[i] && wsWindows[i].minimized !== true) count++
                      }
                      return count
                    }

                    width: TaskViewModel.computeWorkspaceCardWidth(
                      surface.monitorW,
                      surface.monitorH,
                      Style.space(66),
                      Style.space(16),
                      Style.space(168),
                      Style.space(220)
                    )
                    height: Style.space(102)

                    Rectangle {
                      id: wsCardBg
                      anchors.fill: parent
                      radius: Math.max(4, Style.cornerRadius)
                      color: isDropHovered
                        ? Util.alpha(root.effectiveAccentColor, 0.28)
                        : (isSelected
                          ? Util.alpha(Commons.Color.popups.background, 0.94)
                          : Util.alpha(Commons.Color.popups.background, isHovered ? 0.86 : 0.68))
                      border.width: (isDropHovered || isSelected || surface.renamingWorkspaceId === wsCardDelegate.wsData.id) ? 2 : 1
                      border.color: (isDropHovered || isSelected || surface.renamingWorkspaceId === wsCardDelegate.wsData.id)
                        ? root.effectiveAccentColor
                        : Util.alpha(Commons.Color.popups.border, isHovered ? 0.9 : 0.55)
                      scale: isDropHovered ? 1.04 : 1.0
                      opacity: (surface.wsDragActive && surface.wsDragId === wsCardDelegate.wsData.id) ? 0.35 : 1.0

                      Behavior on scale {
                        NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
                      }
                      Behavior on border.color {
                        ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
                      }

                      Column {
                        anchors.fill: parent
                        anchors.margins: Style.space(8)
                        spacing: Style.space(6)

                        Item {
                          id: wsHeaderItem
                          width: parent.width
                          height: Style.space(18)

                          // Inline rename field when active
                          Rectangle {
                            anchors.left: parent.left
                            anchors.right: badgesRow.left
                            anchors.rightMargin: Style.space(6)
                            anchors.verticalCenter: parent.verticalCenter
                            height: Style.space(20)
                            radius: Math.max(3, Style.cornerRadius - 1)
                            visible: surface.renamingWorkspaceId === wsCardDelegate.wsData.id
                            color: Util.alpha(Commons.Color.background, 0.92)
                            border.width: 1
                            border.color: root.effectiveAccentColor

                            TextInput {
                              id: renameInput
                              anchors.fill: parent
                              anchors.leftMargin: Style.space(5)
                              anchors.rightMargin: Style.space(5)
                              verticalAlignment: TextInput.AlignVCenter
                              color: Commons.Color.popups.text
                              selectionColor: Util.alpha(root.effectiveAccentColor, 0.45)
                              selectedTextColor: Commons.Color.popups.text
                              font.family: Style.font.family
                              font.pixelSize: Style.font.caption
                              maximumLength: 24
                              selectByMouse: true
                              clip: true
                              text: surface.renamingWorkspaceId === wsCardDelegate.wsData.id ? surface.renameDraft : ""
                              onTextEdited: surface.renameDraft = text
                              Keys.onReturnPressed: surface.commitRename()
                              Keys.onEnterPressed: surface.commitRename()
                              Keys.onEscapePressed: surface.cancelRename()
                              onVisibleChanged: {
                                if (visible) {
                                  text = surface.renameDraft
                                  Qt.callLater(function() {
                                    renameInput.forceActiveFocus()
                                    renameInput.selectAll()
                                  })
                                }
                              }
                            }
                          }

                          Item {
                            anchors.left: parent.left
                            anchors.right: badgesRow.left
                            anchors.rightMargin: Style.space(6)
                            anchors.verticalCenter: parent.verticalCenter
                            height: parent.height
                            visible: surface.renamingWorkspaceId !== wsCardDelegate.wsData.id

                            Rectangle {
                              id: activeDot
                              width: Style.space(6)
                              height: Style.space(6)
                              radius: width / 2
                              anchors.left: parent.left
                              anchors.verticalCenter: parent.verticalCenter
                              visible: wsCardDelegate.isActiveWs
                              color: root.effectiveAccentColor
                            }

                            Text {
                              anchors.left: activeDot.visible ? activeDot.right : parent.left
                              anchors.leftMargin: activeDot.visible ? Style.space(5) : 0
                              anchors.right: parent.right
                              anchors.verticalCenter: parent.verticalCenter
                              textFormat: Text.PlainText
                              elide: Text.ElideRight
                              text: root.workspaceDisplayTitle(wsCardDelegate.wsData)
                              color: isSelected ? Commons.Color.popups.text : Util.alpha(Commons.Color.popups.text, 0.88)
                              font.family: Style.font.family
                              font.pixelSize: Style.font.caption
                              font.weight: isSelected ? Font.DemiBold : Font.Medium
                            }
                          }

                          Row {
                            id: badgesRow
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Style.space(5)

                            Text {
                              visible: backend.capabilities.workspaceModes === true
                              anchors.verticalCenter: parent.verticalCenter
                              textFormat: Text.PlainText
                              text: surface.modeGlyph(wsCardDelegate.wsMode)
                              color: Util.alpha(Commons.Color.popups.text, 0.62)
                              font.family: Style.font.family
                              font.pixelSize: Style.font.caption
                            }

                            Rectangle {
                              height: Style.space(16)
                              width: Math.max(Style.space(18), countText.implicitWidth + Style.space(8))
                              radius: height / 2
                              anchors.verticalCenter: parent.verticalCenter
                              color: isSelected
                                ? Util.alpha(root.effectiveAccentColor, 0.25)
                                : Util.alpha(Commons.Color.popups.text, 0.12)

                              Text {
                                id: countText
                                anchors.centerIn: parent
                                textFormat: Text.PlainText
                                text: String(wsCardDelegate.wsData.windowCount)
                                color: Commons.Color.popups.text
                                font.family: Style.font.family
                                font.pixelSize: Math.max(9, Style.font.caption - 1)
                              }
                            }
                          }
                        }

                        // Miniature desktop preview: scaled wallpaper + positioned one-shot window thumbnails
                        Rectangle {
                          id: miniDesktopStage
                          width: parent.width
                          height: parent.height - Style.space(24)
                          radius: Math.max(2, Style.cornerRadius - 1)
                          color: Util.alpha(Commons.Color.background, 0.65)
                          clip: true

                          Image {
                            anchors.fill: parent
                            visible: root.wallpaperThumbUrl !== ""
                            source: root.wallpaperThumbUrl
                            sourceSize: Qt.size(280, 160)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                            smooth: true
                            opacity: 0.9
                          }

                          Rectangle {
                            anchors.fill: parent
                            color: Util.alpha(Commons.Color.background, 0.28)
                          }

                          Repeater {
                            model: root.opened ? TaskViewModel.buildMiniDesktopWindows(
                              wsCardDelegate.wsWindows,
                              {
                                x: surface.monitorX,
                                y: surface.monitorY,
                                width: surface.monitorW,
                                height: surface.monitorH
                              },
                              miniDesktopStage.width,
                              miniDesktopStage.height,
                              8
                            ) : []

                            delegate: Rectangle {
                              id: miniWinItem
                              required property var modelData

                              x: modelData.x
                              y: modelData.y
                              width: modelData.width
                              height: modelData.height
                              radius: 2
                              clip: true
                              color: Util.alpha(Commons.Color.popups.background, 0.92)
                              border.width: 1
                              border.color: Util.alpha(Commons.Color.popups.text, modelData.activated ? 0.36 : 0.18)

                              ScreencopyView {
                                id: miniCapture
                                anchors.fill: parent
                                captureSource: (root.opened && surface.contentRevealed && miniWinItem.modelData.useLiveCapture && miniWinItem.modelData.win && miniWinItem.modelData.win.wayland)
                                  ? miniWinItem.modelData.win.wayland
                                  : null
                                live: false
                                paintCursor: false
                                constraintSize: Qt.size(Math.max(16, Math.round(miniWinItem.width)), Math.max(16, Math.round(miniWinItem.height)))
                                visible: hasContent

                                function requestOneShot() {
                                  if (!captureSource || !root.opened) return
                                  captureFrame()
                                  if (!hasContent && !retryCaptureTimer.running) {
                                    retryCaptureTimer.restart()
                                  }
                                }

                                onCaptureSourceChanged: {
                                  if (captureSource) Qt.callLater(requestOneShot)
                                }
                                Component.onCompleted: {
                                  if (captureSource) Qt.callLater(requestOneShot)
                                }
                              }

                              Timer {
                                id: retryCaptureTimer
                                interval: 150
                                repeat: false
                                onTriggered: {
                                  if (!miniCapture.hasContent && miniCapture.captureSource && root.opened && surface.contentRevealed) {
                                    miniCapture.captureFrame()
                                  }
                                }
                              }

                              // Mini-chrome + icon fallback when frame isn't captured yet or window is buried past cap
                              Item {
                                anchors.fill: parent
                                visible: !miniCapture.hasContent

                                Rectangle {
                                  anchors.top: parent.top
                                  anchors.left: parent.left
                                  anchors.right: parent.right
                                  height: Math.min(4, Math.max(2, Math.round(parent.height * 0.14)))
                                  color: miniWinItem.modelData.activated
                                    ? Util.alpha(root.effectiveAccentColor, 0.65)
                                    : Util.alpha(Commons.Color.popups.text, 0.14)
                                }

                                Image {
                                  anchors.centerIn: parent
                                  width: Math.min(Style.space(16), Math.max(8, Math.min(parent.width, parent.height) - 6))
                                  height: width
                                  sourceSize: Qt.size(32, 32)
                                  source: miniWinItem.modelData.win ? backend.iconForKey(miniWinItem.modelData.win.key) : ""
                                  fillMode: Image.PreserveAspectFit
                                  smooth: true
                                  mipmap: true
                                  visible: parent.width >= 14 && parent.height >= 12
                                  opacity: 0.85
                                }
                              }
                            }
                          }

                          Rectangle {
                            anchors.centerIn: parent
                            visible: wsCardDelegate.wsData.windowCount === 0 || wsCardDelegate.visibleWindowCount === 0
                            height: Style.space(18)
                            width: Math.min(parent.width - Style.space(8), emptyPillText.implicitWidth + Style.space(12))
                            radius: height / 2
                            color: Util.alpha(Commons.Color.background, 0.68)

                            Text {
                              id: emptyPillText
                              anchors.centerIn: parent
                              width: parent.width - Style.space(8)
                              horizontalAlignment: Text.AlignHCenter
                              elide: Text.ElideRight
                              textFormat: Text.PlainText
                              text: wsCardDelegate.wsData.windowCount === 0
                                ? "Empty"
                                : (wsCardDelegate.wsData.windowCount + " minimized")
                              color: Util.alpha(Commons.Color.popups.text, 0.78)
                              font.family: Style.font.family
                              font.pixelSize: Math.max(9, Style.font.caption - 2)
                            }
                          }
                        }
                      }
                    }

                    MouseArea {
                      id: wsCardMouse
                      anchors.fill: parent
                      enabled: surface.renamingWorkspaceId !== wsCardDelegate.wsData.id
                      hoverEnabled: true
                      acceptedButtons: Qt.LeftButton | Qt.RightButton
                      preventStealing: true
                      cursorShape: surface.wsDragActive ? Qt.ClosedHandCursor : Qt.PointingHandCursor

                      property real pressX: 0
                      property real pressY: 0
                      property bool didWsDrag: false

                      onEntered: {
                        if (!surface.dragActive && !surface.wsDragActive && surface.renamingWorkspaceId === -1) {
                          surface.pendingHoverWorkspaceId = wsCardDelegate.wsData.id
                          wsHoverTimer.restart()
                        }
                      }
                      onExited: {
                        if (surface.pendingHoverWorkspaceId === wsCardDelegate.wsData.id) {
                          wsHoverTimer.stop()
                          surface.pendingHoverWorkspaceId = -1
                        }
                      }
                      onPressed: function(mouse) {
                        if (surface.renamingWorkspaceId >= 1 && surface.renamingWorkspaceId !== wsCardDelegate.wsData.id) {
                          surface.commitRename()
                        }
                        if (mouse.button === Qt.RightButton) {
                          wsHoverTimer.stop()
                          surface.startRename(wsCardDelegate.wsData.id)
                          return
                        }
                        if (mouse.button === Qt.LeftButton) {
                          var mapped = mapToItem(overlayContent, mouse.x, mouse.y)
                          pressX = mapped.x
                          pressY = mapped.y
                          didWsDrag = false
                        }
                      }
                      onPositionChanged: function(mouse) {
                        if (!(mouse.buttons & Qt.LeftButton)) return
                        if (backend.capabilities.workspaceReorder !== true || wsCardDelegate.wsData.isGuest || surface.ownBlockWorkspaces.length < 2 || surface.renamingWorkspaceId >= 1) return
                        var mapped = mapToItem(overlayContent, mouse.x, mouse.y)
                        var dist = Math.hypot(mapped.x - pressX, mapped.y - pressY)
                        if (didWsDrag || dist > 10) {
                          didWsDrag = true
                          wsHoverTimer.stop()
                          surface.wsDragActive = true
                          surface.wsDragId = wsCardDelegate.wsData.id
                          surface.wsDragLabel = root.workspaceDisplayTitle(wsCardDelegate.wsData)
                          surface.wsDragFromIndex = surface.ownBlockIndexOf(wsCardDelegate.wsData.id)
                          surface.wsDragX = mapped.x
                          surface.wsDragY = mapped.y
                          surface.updateWorkspaceDrag(mapped.x)
                        }
                      }
                      onReleased: function(mouse) {
                        if (mouse.button !== Qt.LeftButton) return
                        if (didWsDrag && surface.wsDragActive) {
                          var mapped = mapToItem(overlayContent, mouse.x, mouse.y)
                          surface.updateWorkspaceDrag(mapped.x)
                          var fromIdx = surface.wsDragFromIndex
                          var toIdx = surface.wsDragTargetIndex
                          surface.clearWsDrag()
                          didWsDrag = false
                          surface.performWorkspaceReorder(fromIdx, toIdx)
                          Qt.callLater(function() { keyCatcher.forceActiveFocus() })
                          return
                        }
                        didWsDrag = false
                        wsHoverTimer.stop()
                        if (mouse.y <= Style.space(28)) {
                          surface.selectWorkspace(wsCardDelegate.wsData.id)
                        } else {
                          surface.jumpToWorkspaceAndClose(wsCardDelegate.wsData.id)
                        }
                      }
                      onDoubleClicked: function(mouse) {
                        if (mouse.button === Qt.LeftButton && mouse.y <= Style.space(28) && !didWsDrag) {
                          wsHoverTimer.stop()
                          surface.startRename(wsCardDelegate.wsData.id)
                        }
                      }
                      onCanceled: {
                        if (didWsDrag) {
                          didWsDrag = false
                          surface.clearWsDrag()
                        }
                      }
                    }
                  }
                }

                // "+ New" workspace card & drop target
                Item {
                  id: newWorkspaceCard
                  visible: backend.capabilities.workspaces === true && surface.nextFreeWsId >= 1
                  width: Style.space(112)
                  height: Style.space(102)

                  readonly property bool isDropHovered: surface.dragActive
                    && surface.hoveredDropTarget
                    && surface.hoveredDropTarget.kind === "new"
                  readonly property bool isHovered: newCardMouse.containsMouse || isDropHovered

                  Rectangle {
                    anchors.fill: parent
                    radius: Math.max(4, Style.cornerRadius)
                    color: newWorkspaceCard.isDropHovered
                      ? Util.alpha(root.effectiveAccentColor, 0.28)
                      : Util.alpha(Commons.Color.popups.background, newWorkspaceCard.isHovered ? 0.85 : 0.45)
                    border.width: newWorkspaceCard.isDropHovered ? 2 : 1
                    border.color: newWorkspaceCard.isDropHovered
                      ? root.effectiveAccentColor
                      : (newWorkspaceCard.isHovered
                        ? Util.alpha(root.effectiveAccentColor, 0.78)
                        : Util.alpha(Commons.Color.popups.border, 0.45))
                    scale: newWorkspaceCard.isDropHovered ? 1.04 : 1.0

                    Behavior on scale {
                      NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
                    }

                    Column {
                      anchors.centerIn: parent
                      spacing: Style.space(4)

                      Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        textFormat: Text.PlainText
                        text: "+"
                        color: newWorkspaceCard.isHovered ? root.effectiveAccentColor : Commons.Color.popups.text
                        font.family: Style.font.family
                        font.pixelSize: Math.round(Style.font.heading * 1.35)
                        font.weight: Font.Medium
                      }

                      Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        textFormat: Text.PlainText
                        text: surface.nextFreeWsId >= 1
                          ? ("New (#" + TaskViewModel.slotOf(surface.nextFreeWsId, backend.slotsPerMonitor) + ")")
                          : "New"
                        color: Util.alpha(Commons.Color.popups.text, newWorkspaceCard.isHovered ? 0.95 : 0.72)
                        font.family: Style.font.family
                        font.pixelSize: Style.font.caption
                      }
                    }
                  }

                  MouseArea {
                    id: newCardMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      if (surface.nextFreeWsId >= 1) {
                        surface.jumpToWorkspaceAndClose(surface.nextFreeWsId)
                      }
                    }
                  }
                }
              }
            }

            // Close overlay button in top-right corner
            Rectangle {
              id: overlayCloseBtn
              width: Style.space(32)
              height: Style.space(32)
              anchors.right: parent.right
              anchors.rightMargin: Style.space(20)
              anchors.verticalCenter: parent.verticalCenter
              radius: Math.max(4, Style.cornerRadius)
              color: overlayCloseMouse.containsMouse
                ? Util.alpha(Commons.Color.urgent, 0.22)
                : Util.alpha(Commons.Color.popups.background, 0.55)
              border.width: 1
              border.color: overlayCloseMouse.containsMouse
                ? Commons.Color.urgent
                : Util.alpha(Commons.Color.popups.border, 0.45)

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "×"
                color: overlayCloseMouse.containsMouse ? Commons.Color.urgent : Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.heading
              }

              MouseArea {
                id: overlayCloseMouse
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton
                cursorShape: Qt.PointingHandCursor
                onClicked: root.close()
              }
            }
          }

          // Main Window Grid Stage
          Item {
            id: gridArea
            anchors.top: topStripBar.bottom
            anchors.bottom: hintBar.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: Style.space(28)
            anchors.bottomMargin: Style.space(20)
            anchors.leftMargin: Style.space(48)
            anchors.rightMargin: Style.space(48)

            // Empty workspace state
            Rectangle {
              id: emptyStateCard
              visible: surface.selectedWindows.length === 0
              anchors.centerIn: parent
              width: Math.min(gridArea.width, Style.space(340))
              height: Style.space(144)
              radius: Math.max(6, Style.cornerRadius)
              color: Util.alpha(Commons.Color.popups.background, 0.78)
              border.width: 1
              border.color: Util.alpha(Commons.Color.popups.border, 0.55)

              Column {
                anchors.centerIn: parent
                spacing: Style.space(12)

                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  textFormat: Text.PlainText
                  text: surface.effectiveSelectedWorkspaceId >= 1
                    ? (root.workspaceSlotTitle(surface.effectiveSelectedWorkspaceId, backend.slotsPerMonitor) + " is empty")
                    : "Workspace is empty"
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.subtitle
                  font.weight: Font.Medium
                }

                Rectangle {
                  anchors.horizontalCenter: parent.horizontalCenter
                  width: switchBtnText.implicitWidth + Style.space(24)
                  height: Style.space(32)
                  radius: Math.max(4, Style.cornerRadius)
                  color: switchBtnMouse.containsMouse
                    ? Util.alpha(root.effectiveAccentColor, 0.28)
                    : Util.alpha(root.effectiveAccentColor, 0.16)
                  border.width: 1
                  border.color: root.effectiveAccentColor

                  Text {
                    id: switchBtnText
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: surface.effectiveSelectedWorkspaceId >= 1
                      ? ("Switch to " + root.workspaceSlotTitle(surface.effectiveSelectedWorkspaceId, backend.slotsPerMonitor))
                      : "Switch Workspace"
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.weight: Font.Medium
                  }

                  MouseArea {
                    id: switchBtnMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: surface.jumpToWorkspaceAndClose(surface.effectiveSelectedWorkspaceId)
                  }
                }
              }
            }

            // Dynamic aspect-ratio justified masonry window stage
            Item {
              id: masonryContainer
              visible: surface.selectedWindows.length > 0
              anchors.fill: parent

              readonly property var masonry: root.opened
                ? TaskViewModel.computeMasonryLayout(
                    surface.selectedWindows,
                    Math.max(200, gridArea.width),
                    Math.max(160, gridArea.height),
                    Style.space(32),
                    Style.space(32),
                    Style.space(16),
                    Style.space(16)
                  )
                : ({ cards: [], totalWidth: 0, totalHeight: 0, rowCount: 0 })

              Repeater {
                id: windowRepeater
                model: masonryContainer.masonry.cards

                delegate: Item {
                  id: winCard
                  required property var modelData
                  required property int index

                  readonly property var win: modelData ? modelData.win : null
                  readonly property bool isBeingDragged: surface.dragActive
                    && surface.dragWin
                    && win
                    && surface.dragWin.address === win.address
                  readonly property bool isSelected: index === surface.selectedWindowIndex
                  readonly property bool isHovered: winCardMouse.containsMouse || closeWinMouse.containsMouse
                  readonly property bool isMinimized: !!win && win.minimized === true

                  x: modelData ? modelData.x : 0
                  y: modelData ? modelData.y : 0
                  width: modelData ? modelData.width : 180
                  height: modelData ? modelData.height : 130
                  z: (isHovered || isSelected) ? 5 : 1

                    Rectangle {
                      id: cardFrame
                      anchors.fill: parent
                      radius: Math.max(4, Style.cornerRadius)
                      color: (isHovered || isSelected)
                        ? Util.alpha(Commons.Color.popups.background, 0.96)
                        : Util.alpha(Commons.Color.popups.background, 0.84)
                      border.width: (isHovered || isSelected) ? 2 : 1
                      border.color: (isHovered || isSelected)
                        ? root.effectiveAccentColor
                        : Util.alpha(Commons.Color.popups.border, 0.6)
                      scale: (!isBeingDragged && (isHovered || isSelected))
                        ? TaskViewModel.computeHoverScale(winCard.width, winCard.height, Style.space(6), 1.015)
                        : 1.0
                      opacity: isBeingDragged ? 0.35 : 1.0

                      Behavior on scale {
                        NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
                      }
                      Behavior on border.color {
                        ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
                      }

                      MouseArea {
                        id: winCardMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                        preventStealing: true
                        cursorShape: surface.dragActive ? Qt.ClosedHandCursor : Qt.PointingHandCursor

                        property real pressX: 0
                        property real pressY: 0
                        property bool didDrag: false

                        onEntered: {
                          if (!surface.dragActive) surface.selectedWindowIndex = winCard.index
                        }
                        onPressed: function(mouse) {
                          if (!winCard.win) return
                          surface.selectedWindowIndex = winCard.index
                          if (mouse.button === Qt.LeftButton) {
                            var mapped = mapToItem(overlayContent, mouse.x, mouse.y)
                            pressX = mapped.x
                            pressY = mapped.y
                            didDrag = false
                          }
                        }
                        onPositionChanged: function(mouse) {
                          if (backend.capabilities.moveToWorkspace !== true) return
                          if (!(mouse.buttons & Qt.LeftButton) || !winCard.win) return
                          var mapped = mapToItem(overlayContent, mouse.x, mouse.y)
                          var dist = Math.hypot(mapped.x - pressX, mapped.y - pressY)
                          if (didDrag || dist > 10) {
                            didDrag = true
                            surface.dragActive = true
                            surface.dragWin = winCard.win
                            surface.dragX = mapped.x
                            surface.dragY = mapped.y
                            surface.updateDragTarget(mapped.x, mapped.y)
                          }
                        }
                        onReleased: function(mouse) {
                          if (mouse.button === Qt.MiddleButton) {
                            if (winCard.win) backend.closeWindow(winCard.win)
                            return
                          }
                          if (mouse.button !== Qt.LeftButton) return
                          if (didDrag && surface.dragActive && surface.dragWin) {
                            var mapped = mapToItem(overlayContent, mouse.x, mouse.y)
                            surface.updateDragTarget(mapped.x, mapped.y)
                            var drop = surface.hoveredDropTarget
                            var draggedWin = surface.dragWin
                            surface.clearDrag()
                            if (drop && drop.id >= 1) {
                              backend.moveWindowToWorkspace(draggedWin, drop.id, false)
                            }
                            Qt.callLater(function() { keyCatcher.forceActiveFocus() })
                            return
                          }
                          didDrag = false
                          if (winCard.win) surface.focusWindowAndClose(winCard.win)
                        }
                        onCanceled: {
                          if (didDrag) {
                            didDrag = false
                            surface.clearDrag()
                          }
                        }
                      }

                      Column {
                        anchors.fill: parent
                        anchors.margins: Style.space(8)
                        spacing: Style.space(6)

                        // Window card header (icon, plain-text title, close button)
                        Item {
                          width: parent.width
                          height: Style.space(26)

                          Image {
                            id: cardIcon
                            width: Style.space(16)
                            height: Style.space(16)
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            sourceSize: Qt.size(32, 32)
                            source: winCard.win ? backend.iconForKey(winCard.win.key) : ""
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            mipmap: true
                          }

                          Text {
                            id: cardTitle
                            anchors.left: cardIcon.right
                            anchors.leftMargin: Style.space(6)
                            anchors.right: minimizedBadge.visible ? minimizedBadge.left : closeWinBtn.left
                            anchors.rightMargin: Style.space(6)
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            text: TaskbarModel.clampPlainText(winCard.win ? winCard.win.title : "", 80)
                            color: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.caption
                            font.weight: winCard.win && winCard.win.activated ? Font.DemiBold : Font.Normal
                          }

                          Rectangle {
                            id: minimizedBadge
                            visible: winCard.isMinimized
                            anchors.right: closeWinBtn.left
                            anchors.rightMargin: Style.space(6)
                            anchors.verticalCenter: parent.verticalCenter
                            height: Style.space(18)
                            width: minBadgeText.implicitWidth + Style.space(10)
                            radius: Math.max(2, Style.cornerRadius)
                            color: Util.alpha(Commons.Color.popups.text, 0.14)

                            Text {
                              id: minBadgeText
                              anchors.centerIn: parent
                              textFormat: Text.PlainText
                              text: "Minimized"
                              color: Util.alpha(Commons.Color.popups.text, 0.8)
                              font.family: Style.font.family
                              font.pixelSize: Math.max(9, Style.font.caption - 2)
                            }
                          }

                          Rectangle {
                            id: closeWinBtn
                            z: 4
                            width: Style.space(22)
                            height: Style.space(22)
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            radius: Math.max(3, Style.cornerRadius)
                            opacity: (winCard.isHovered || winCard.isSelected) ? 1.0 : 0.45
                            color: closeWinMouse.containsMouse ? Util.alpha(Commons.Color.urgent, 0.26) : "transparent"

                            Text {
                              anchors.centerIn: parent
                              textFormat: Text.PlainText
                              text: "×"
                              color: closeWinMouse.containsMouse ? Commons.Color.urgent : Commons.Color.popups.text
                              font.family: Style.font.family
                              font.pixelSize: Style.font.subtitle
                            }

                            MouseArea {
                              id: closeWinMouse
                              anchors.fill: parent
                              hoverEnabled: true
                              acceptedButtons: Qt.LeftButton
                              cursorShape: Qt.PointingHandCursor
                              onClicked: function(mouse) {
                                mouse.accepted = true
                                if (winCard.win) backend.closeWindow(winCard.win)
                              }
                            }
                          }
                        }

                        // Preview stage: 1 live GPU stream (hovered/selected) + one-shot captures for others
                        Rectangle {
                          id: previewStage
                          width: parent.width
                          height: Math.max(40, parent.height - Style.space(26) - Style.space(6))
                          radius: Math.max(3, Style.cornerRadius)
                          color: Util.alpha(Commons.Color.background, 0.65)
                          clip: true

                          ScreencopyView {
                            id: screencopy
                            anchors.centerIn: parent
                            captureSource: (root.opened && surface.contentRevealed && !winCard.isMinimized && winCard.win && winCard.win.wayland)
                              ? winCard.win.wayland
                              : null
                            live: root.opened && surface.contentRevealed && !winCard.isMinimized && !!captureSource && (winCard.isHovered || winCard.isSelected)
                            paintCursor: false
                            constraintSize: Qt.size(
                              Math.min(1280, Math.max(32, Math.round(previewStage.width))),
                              Math.min(720, Math.max(32, Math.round(previewStage.height)))
                            )
                            readonly property var fitted: TaskViewModel.fitPreviewSize(
                              sourceSize.width > 0 ? sourceSize.width : (winCard.win ? winCard.win.width : 0),
                              sourceSize.height > 0 ? sourceSize.height : (winCard.win ? winCard.win.height : 0),
                              previewStage.width,
                              previewStage.height
                            )
                            width: fitted.width
                            height: fitted.height
                            visible: hasContent && !winCard.isMinimized

                            function requestOneShot() {
                              if (!captureSource || !root.opened || live) return
                              captureFrame()
                              if (!hasContent && !mainRetryCaptureTimer.running) {
                                mainRetryCaptureTimer.restart()
                              }
                            }

                            onCaptureSourceChanged: {
                              if (captureSource && !live) Qt.callLater(requestOneShot)
                            }
                            onLiveChanged: {
                              if (!live && captureSource && !hasContent) Qt.callLater(requestOneShot)
                            }
                            onHasContentChanged: {
                              if (hasContent && !winCard.isMinimized) snapshotCaptureTimer.restart()
                            }
                            Component.onCompleted: {
                              if (captureSource && !live) Qt.callLater(requestOneShot)
                            }
                          }

                          Timer {
                            id: snapshotCaptureTimer
                            interval: 250
                            repeat: false
                            onTriggered: {
                              if (screencopy.hasContent && !winCard.isMinimized && winCard.win) {
                                root.recordSnapshotFromItem(screencopy, winCard.win.address)
                              }
                            }
                          }

                          Timer {
                            id: mainRetryCaptureTimer
                            interval: 150
                            repeat: false
                            onTriggered: {
                              if (!screencopy.hasContent && !screencopy.live && screencopy.captureSource && root.opened && surface.contentRevealed) {
                                screencopy.captureFrame()
                              }
                            }
                          }

                          // Cached tmpfs snapshot for minimized or off-workspace windows
                          Image {
                            id: cachedSnapshotImg
                            anchors.centerIn: parent
                            readonly property var fitted: TaskViewModel.fitPreviewSize(
                              winCard.win ? winCard.win.width : 0,
                              winCard.win ? winCard.win.height : 0,
                              previewStage.width,
                              previewStage.height
                            )
                            width: fitted.width
                            height: fitted.height
                            source: winCard.win ? root.cachedSnapshotUrl(winCard.win.address) : ""
                            fillMode: Image.PreserveAspectFit
                            cache: false
                            asynchronous: true
                            smooth: true
                            mipmap: true
                            opacity: winCard.isMinimized ? 0.62 : 0.92
                            visible: (!screencopy.hasContent || winCard.isMinimized) && status === Image.Ready
                          }

                          Rectangle {
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.margins: Style.space(8)
                            height: Style.space(18)
                            width: cachedMinText.implicitWidth + Style.space(10)
                            radius: Math.max(2, Style.cornerRadius)
                            color: Util.alpha(Commons.Color.background, 0.78)
                            visible: winCard.isMinimized && cachedSnapshotImg.visible

                            Text {
                              id: cachedMinText
                              anchors.centerIn: parent
                              textFormat: Text.PlainText
                              text: "Minimized"
                              color: Util.alpha(Commons.Color.popups.text, 0.85)
                              font.family: Style.font.family
                              font.pixelSize: Math.max(9, Style.font.caption - 2)
                            }
                          }

                          Column {
                            anchors.centerIn: parent
                            spacing: Style.space(8)
                            width: parent.width - Style.space(24)
                            visible: (!screencopy.hasContent || winCard.isMinimized) && !cachedSnapshotImg.visible

                            Image {
                              anchors.horizontalCenter: parent.horizontalCenter
                              width: Style.space(48)
                              height: Style.space(48)
                              sourceSize: Qt.size(96, 96)
                              source: winCard.win ? backend.iconForKey(winCard.win.key) : ""
                              fillMode: Image.PreserveAspectFit
                              smooth: true
                              mipmap: true
                              opacity: winCard.isMinimized ? 0.65 : 0.92
                            }

                            Text {
                              width: parent.width
                              horizontalAlignment: Text.AlignHCenter
                              elide: Text.ElideRight
                              textFormat: Text.PlainText
                              text: winCard.win ? backend.nameForKey(winCard.win.key) : ""
                              color: Commons.Color.popups.text
                              font.family: Style.font.family
                              font.pixelSize: Style.font.body
                              font.weight: Font.Medium
                            }

                            Text {
                              width: parent.width
                              horizontalAlignment: Text.AlignHCenter
                              elide: Text.ElideRight
                              textFormat: Text.PlainText
                              text: winCard.isMinimized
                                ? "Minimized"
                                : root.workspaceSlotTitle(surface.effectiveSelectedWorkspaceId, backend.slotsPerMonitor)
                              color: Util.alpha(Commons.Color.popups.text, 0.58)
                              font.family: Style.font.family
                              font.pixelSize: Style.font.caption
                            }
                          }
                        }
                      }
                    }
                }
              }
            }
          }

          // Vertical accent insertion bar during workspace drag-to-reorder
          Rectangle {
            id: wsReorderBar
            z: 90
            visible: surface.wsDragActive && surface.wsDragIndicatorX >= 0
            x: Math.round(surface.wsDragIndicatorX - width / 2)
            y: topStripBar.y + Style.space(14)
            width: 3
            height: topStripBar.height - Style.space(28)
            radius: 1.5
            color: root.effectiveAccentColor
          }

          // Floating workspace reorder ghost
          Rectangle {
            id: wsDragGhost
            z: 100
            visible: surface.wsDragActive && surface.wsDragId >= 1
            x: Math.round(surface.wsDragX - width / 2)
            y: Math.round(surface.wsDragY - height / 2)
            width: Math.min(Style.space(240), Math.max(Style.space(150), wsGhostLabel.implicitWidth + Style.space(24)))
            height: wsGhostLabel.implicitHeight + Style.space(14)
            radius: Math.max(4, Style.cornerRadius)
            color: Util.alpha(Commons.Color.popups.background, 0.96)
            border.width: 2
            border.color: root.effectiveAccentColor

            Text {
              id: wsGhostLabel
              anchors.centerIn: parent
              width: parent.width - Style.space(16)
              horizontalAlignment: Text.AlignHCenter
              elide: Text.ElideRight
              textFormat: Text.PlainText
              text: {
                var dest = surface.wsDragTargetIndex >= 0 && surface.wsDragTargetIndex < surface.ownBlockWorkspaces.length
                  ? surface.ownBlockWorkspaces[surface.wsDragTargetIndex].slot
                  : ""
                return dest !== ""
                  ? ("Move " + surface.wsDragLabel + " → Slot " + dest)
                  : surface.wsDragLabel
              }
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.weight: Font.Medium
            }
          }

          // Bottom keyboard shortcut hint bar
          Item {
            id: hintBar
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: Style.space(34)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: {
                if (backend.capabilities.workspaces !== true) {
                  return "Arrows/hjkl: Select · Enter: Focus · Del: Close · Esc: Exit"
                }
                if (backend.capabilities.workspaceReorder === true) {
                  return "Arrows/hjkl: Select · Tab: Workspaces · Drag: Move/Reorder · F2/Dbl-Click: Rename · Enter: Focus · Del: Close · Esc: Exit"
                }
                return "Arrows/hjkl: Select · Tab: Workspaces · Drag: Move Window · F2/Dbl-Click: Rename · Enter: Focus · Del: Close · Esc: Exit"
              }
              color: Util.alpha(Commons.Color.popups.text, 0.62)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }

          // Floating drag ghost following cursor during window drag-and-drop
          Rectangle {
            id: dragGhost
            z: 100
            visible: surface.dragActive && !!surface.dragWin
            x: Math.round(surface.dragX - width / 2)
            y: Math.round(surface.dragY - height / 2)
            width: Math.min(Style.space(280), Math.max(Style.space(180), ghostContent.implicitWidth + Style.space(24)))
            height: ghostContent.implicitHeight + Style.space(16)
            radius: Math.max(5, Style.cornerRadius)
            color: Util.alpha(Commons.Color.popups.background, 0.96)
            border.width: 2
            border.color: surface.hoveredDropTarget ? root.effectiveAccentColor : Commons.Color.popups.border

            Column {
              id: ghostContent
              anchors.centerIn: parent
              spacing: Style.space(4)
              width: parent.width - Style.space(20)

              Row {
                width: parent.width
                spacing: Style.space(8)

                Image {
                  width: Style.space(16)
                  height: Style.space(16)
                  anchors.verticalCenter: parent.verticalCenter
                  sourceSize: Qt.size(32, 32)
                  source: surface.dragWin ? backend.iconForKey(surface.dragWin.key) : ""
                  fillMode: Image.PreserveAspectFit
                  smooth: true
                  mipmap: true
                }

                Text {
                  width: parent.width - Style.space(24)
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  text: TaskbarModel.clampPlainText(surface.dragWin ? surface.dragWin.title : "", 50)
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.weight: Font.Medium
                }
              }

              Text {
                width: parent.width
                textFormat: Text.PlainText
                elide: Text.ElideRight
                text: {
                  if (!surface.hoveredDropTarget) return "Drag to a workspace above"
                  var slotNum = TaskViewModel.slotOf(surface.hoveredDropTarget.id, backend.slotsPerMonitor)
                  return surface.hoveredDropTarget.kind === "new"
                    ? ("Move to New Workspace " + slotNum)
                    : ("Move to " + root.workspaceSlotTitle(surface.hoveredDropTarget.id, backend.slotsPerMonitor))
                }
                color: surface.hoveredDropTarget ? root.effectiveAccentColor : Util.alpha(Commons.Color.popups.text, 0.68)
                font.family: Style.font.family
                font.pixelSize: Math.max(10, Style.font.caption - 1)
                font.weight: surface.hoveredDropTarget ? Font.DemiBold : Font.Normal
              }
            }
          }
        }
      }
    }
  }
}
