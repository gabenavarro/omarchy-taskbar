import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "backends"
import "models/TaskbarModel.js" as TaskbarModel
import "models/TaskViewModel.js" as TaskViewModel
import "models/CompositorAdapter.js" as CompositorAdapter

// Zero-Omarchy standalone Quickshell entry point for Hyprland, Niri, Sway,
// and generic Wayland compositors (`quickshell -p StandaloneShell.qml`).
ShellRoot {
  id: root

  readonly property string xdgConfigHome: String(Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config"))
  readonly property string omarchyConfigPath: xdgConfigHome + "/omarchy/taskbar.json"
  readonly property string standaloneConfigPath: xdgConfigHome + "/omarchy-taskbar/config.json"

  readonly property color barBg: "#e6161922"
  readonly property color popupBg: "#f21d212e"
  readonly property color cardBg: "#eb222736"
  readonly property color borderCol: "#66404a66"
  readonly property color textCol: "#e6ebf5"
  readonly property color mutedTextCol: "#99a6bf"
  readonly property color urgentCol: "#f7768e"
  readonly property color defaultAccentCol: "#5c8cf7"

  readonly property var defaultPinnedIds: [
    "org.gnome.Nautilus",
    "firefox",
    "chromium",
    "com.mitchellh.ghostty"
  ]

  property bool taskViewOpened: false
  property string activeConfigPath: omarchyConfigPath
  property var pinnedKeys: defaultPinnedIds.slice()
  property string configAccentMode: ""
  property string configCustomAccentColor: ""
  property var configWorkspaceNames: ({})
  property string configBackendOverride: ""

  readonly property color effectiveAccent: {
    if (configAccentMode === "custom" && TaskbarModel.isValidHexColor(configCustomAccentColor)) {
      return Qt.color(configCustomAccentColor)
    }
    if (configAccentMode === "neutral") return "#9aa7c0"
    return defaultAccentCol
  }

  function loadConfigText(rawText) {
    var trimmed = String(rawText || "").trim()
    if (!trimmed) return false
    try {
      var parsed = JSON.parse(trimmed)
      if (!parsed || typeof parsed !== "object") return false
      if (Array.isArray(parsed.pinned)) {
        root.pinnedKeys = TaskbarModel.normalizePinnedIds(parsed.pinned)
      }
      if (parsed.accentMode !== undefined) {
        root.configAccentMode = TaskbarModel.normalizeAccentMode(parsed.accentMode)
      }
      if (TaskbarModel.isValidHexColor(parsed.customAccentColor)) {
        root.configCustomAccentColor = String(parsed.customAccentColor).trim()
      }
      if (parsed.workspaceNames && typeof parsed.workspaceNames === "object") {
        root.configWorkspaceNames = TaskbarModel.normalizeWorkspaceNames(parsed.workspaceNames)
      }
      if (parsed.backend !== undefined) {
        root.configBackendOverride = CompositorAdapter.normalizeBackendName(parsed.backend)
      }
      return true
    } catch (e) {
      console.warn("omarchy-taskbar StandaloneShell: invalid config JSON:", e)
      return false
    }
  }

  function saveWorkspaceNames(nextNames) {
    var normalized = TaskbarModel.normalizeWorkspaceNames(nextNames)
    root.configWorkspaceNames = normalized
    var payload = {
      pinned: root.pinnedKeys,
      accentMode: root.configAccentMode || "theme",
      workspaceNames: normalized
    }
    if (root.configCustomAccentColor) payload.customAccentColor = root.configCustomAccentColor
    if (root.configBackendOverride && root.configBackendOverride !== "auto") {
      payload.backend = root.configBackendOverride
    }
    primaryConfigFile.setText(JSON.stringify(payload, null, 2) + "\n")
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

  function toggleTaskView() {
    root.taskViewOpened = !root.taskViewOpened
  }

  FileView {
    id: primaryConfigFile
    path: root.activeConfigPath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: {
      if (!root.loadConfigText(text()) && root.activeConfigPath === root.omarchyConfigPath) {
        fallbackConfigFile.reload()
      }
    }
    onLoadFailed: {
      if (root.activeConfigPath === root.omarchyConfigPath) {
        fallbackConfigFile.reload()
      }
    }
    onFileChanged: reload()
  }

  FileView {
    id: fallbackConfigFile
    path: root.standaloneConfigPath
    watchChanges: true
    printErrors: false
    onLoaded: {
      if (root.loadConfigText(text())) {
        root.activeConfigPath = root.standaloneConfigPath
      }
    }
    onLoadFailed: {}
  }

  IpcHandler {
    target: "taskview"
    function toggle(): void { root.toggleTaskView() }
    function open(): void { root.taskViewOpened = true }
    function close(): void { root.taskViewOpened = false }
  }

  Variants {
    model: Quickshell.screens

    delegate: Item {
      id: screenScope
      required property var modelData

      readonly property string monitorName: modelData ? String(modelData.name || "") : ""
      readonly property real monitorW: modelData ? Number(modelData.width || 1920) : 1920
      readonly property real monitorH: modelData ? Number(modelData.height || 1080) : 1080
      readonly property int barHeight: 30

      CompositorBackend {
        id: backend
        screen: screenScope.modelData
        captureBaseOpacity: false
        preferredBackend: root.configBackendOverride || "auto"
      }

      readonly property var installedPinnedKeys: {
        var _rev = (DesktopEntries.applications.values || []).length
        return root.pinnedKeys.filter(function(id) {
          return !!backend.entryById(id)
        })
      }

      readonly property var items: TaskbarModel.buildTaskbarItems(
        installedPinnedKeys,
        backend.rawWindows,
        backend.activeWorkspaceId,
        backend.capabilities.workspaces === true
      )

      property var hoverItem: null
      property Item hoverAnchor: null
      property bool hoverShown: false

      function openHoverFor(item, anchor) {
        if (!item || !item.windows || item.windows.length === 0) {
          hoverShown = false
          hoverItem = null
          hoverAnchor = null
          return
        }
        hoverItem = item
        hoverAnchor = anchor
        hoverShown = true
        hoverPopup.reposition()
      }

      function closeHover() {
        hoverShown = false
        hoverItem = null
        hoverAnchor = null
      }

      Timer {
        id: hoverCloseTimer
        interval: 160
        repeat: false
        onTriggered: {
          if (!hoverPopupArea.containsMouse) screenScope.closeHover()
        }
      }

      // Slim 30px top taskbar
      PanelWindow {
        id: barWin
        screen: screenScope.modelData
        anchors { top: true; left: true; right: true }
        implicitHeight: screenScope.barHeight
        color: "transparent"
        exclusionMode: ExclusionMode.Auto
        WlrLayershell.namespace: "omarchy-taskbar-standalone"
        WlrLayershell.layer: WlrLayer.Top

        Rectangle {
          anchors.fill: parent
          color: root.barBg
          border.width: 0

          Rectangle {
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            color: root.borderCol
          }

          // Left: Task View toggle button
          Rectangle {
            id: tvBtn
            anchors.left: parent.left
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            height: 22
            width: tvRow.implicitWidth + 14
            radius: 4
            color: (root.taskViewOpened || tvBtnMouse.containsMouse)
              ? Qt.rgba(root.effectiveAccent.r, root.effectiveAccent.g, root.effectiveAccent.b, 0.25)
              : Qt.rgba(1, 1, 1, 0.06)
            border.width: 1
            border.color: root.taskViewOpened ? root.effectiveAccent : root.borderCol

            Row {
              id: tvRow
              anchors.centerIn: parent
              spacing: 5

              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: "⊞"
                color: root.taskViewOpened ? root.effectiveAccent : root.textCol
                font.pixelSize: 12
              }

              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: "Task View"
                color: root.textCol
                font.pixelSize: 11
                font.weight: Font.Medium
              }
            }

            MouseArea {
              id: tvBtnMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                screenScope.closeHover()
                root.toggleTaskView()
              }
            }
          }

          // Center: Pinned & active workspace app slots
          Row {
            anchors.centerIn: parent
            spacing: 4

            Repeater {
              model: screenScope.items

              delegate: Rectangle {
                id: appSlot
                required property var modelData
                readonly property var entry: modelData
                readonly property bool isRunning: entry.windows && entry.windows.length > 0
                readonly property bool isFocused: isRunning && entry.windows.some(function(w) { return w.activated === true })

                width: 30
                height: 24
                radius: 4
                color: (slotMouse.containsMouse || (screenScope.hoverShown && screenScope.hoverItem && screenScope.hoverItem.key === entry.key))
                  ? Qt.rgba(1, 1, 1, 0.14)
                  : (isFocused ? Qt.rgba(root.effectiveAccent.r, root.effectiveAccent.g, root.effectiveAccent.b, 0.22) : "transparent")

                Image {
                  anchors.centerIn: parent
                  width: 18
                  height: 18
                  sourceSize: Qt.size(36, 36)
                  source: backend.iconForKey(entry.key)
                  fillMode: Image.PreserveAspectFit
                  smooth: true
                  mipmap: true
                  opacity: (!isRunning || entry.activeCount > 0) ? 1.0 : 0.65
                }

                // Bottom running indicator pill
                Rectangle {
                  visible: isRunning
                  anchors.bottom: parent.bottom
                  anchors.bottomMargin: 1
                  anchors.horizontalCenter: parent.horizontalCenter
                  height: 2
                  width: isFocused ? 16 : Math.min(12, 6 + entry.windows.length * 2)
                  radius: 1
                  color: isFocused ? root.effectiveAccent : root.mutedTextCol
                }

                MouseArea {
                  id: slotMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                  cursorShape: Qt.PointingHandCursor
                  onEntered: {
                    hoverCloseTimer.stop()
                    if (appSlot.isRunning) screenScope.openHoverFor(appSlot.entry, appSlot)
                  }
                  onExited: {
                    if (screenScope.hoverShown) hoverCloseTimer.restart()
                  }
                  onClicked: function(mouse) {
                    if (mouse.button === Qt.MiddleButton) {
                      var ent = backend.entryById(appSlot.entry.key)
                      if (ent) backend.launchEntry(ent)
                      return
                    }
                    if (!appSlot.isRunning) {
                      var appEnt = backend.entryById(appSlot.entry.key)
                      if (appEnt) backend.launchEntry(appEnt)
                      return
                    }
                    if (appSlot.entry.windows.length === 1) {
                      screenScope.closeHover()
                      var onlyWin = appSlot.entry.windows[0]
                      if (onlyWin.activated && !onlyWin.minimized && backend.activeWorkspaceFloating && backend.capabilities.minimize !== false) {
                        backend.minimizeWindow(onlyWin, backend.activeWorkspaceId)
                      } else {
                        backend.focusWindow(onlyWin, backend.activeWorkspaceId)
                      }
                      return
                    }
                    if (screenScope.hoverShown && screenScope.hoverItem && screenScope.hoverItem.key === appSlot.entry.key) {
                      screenScope.closeHover()
                    } else {
                      screenScope.openHoverFor(appSlot.entry, appSlot)
                    }
                  }
                }
              }
            }
          }

          // Right: Backend badge + active workspace pill
          Row {
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            Rectangle {
              visible: backend.capabilities.workspaces === true && backend.activeWorkspaceId >= 1
              height: 20
              width: wsPillText.implicitWidth + 12
              radius: 4
              color: Qt.rgba(1, 1, 1, 0.08)
              border.width: 1
              border.color: root.borderCol

              Text {
                id: wsPillText
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "WS " + TaskViewModel.slotOf(backend.activeWorkspaceId, backend.slotsPerMonitor)
                color: root.textCol
                font.pixelSize: 11
              }
            }

            Rectangle {
              height: 20
              width: backendPillText.implicitWidth + 12
              radius: 4
              color: Qt.rgba(root.effectiveAccent.r, root.effectiveAccent.g, root.effectiveAccent.b, 0.16)
              border.width: 1
              border.color: Qt.rgba(root.effectiveAccent.r, root.effectiveAccent.g, root.effectiveAccent.b, 0.55)

              Text {
                id: backendPillText
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: backend.backendName
                color: root.textCol
                font.pixelSize: 10
                font.weight: Font.Medium
              }
            }
          }
        }
      }

      // Live GPU Hover Preview PopupWindow
      PopupWindow {
        id: hoverPopup
        visible: screenScope.hoverShown && !!screenScope.hoverItem && screenScope.hoverItem.windows.length > 0 && !!screenScope.hoverAnchor
        color: "transparent"
        implicitWidth: hoverCard.implicitWidth
        implicitHeight: hoverCard.implicitHeight

        anchor {
          window: barWin
          adjustment: PopupAdjustment.Slide
          edges: Edges.Top | Edges.Left
          gravity: Edges.Bottom | Edges.Right
          rect.width: 1
          rect.height: 1

          onAnchoring: {
            var target = screenScope.hoverAnchor
            if (!target) return
            var pos = target.mapToItem(barWin.contentItem, 0, 0)
            hoverPopup.anchor.rect.x = Math.round(pos.x + target.width / 2 - hoverPopup.implicitWidth / 2)
            hoverPopup.anchor.rect.y = screenScope.barHeight + 6
          }
        }

        Rectangle {
          id: hoverCard
          implicitWidth: hoverRow.implicitWidth + 16
          implicitHeight: 162
          radius: 8
          color: root.popupBg
          border.width: 1
          border.color: root.effectiveAccent

          MouseArea {
            id: hoverPopupArea
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            onEntered: hoverCloseTimer.stop()
            onExited: hoverCloseTimer.restart()
          }

          Row {
            id: hoverRow
            anchors.centerIn: parent
            spacing: 8

            Repeater {
              model: screenScope.hoverItem ? screenScope.hoverItem.windows : []

              delegate: Rectangle {
                id: previewCard
                required property var modelData
                readonly property var win: modelData

                width: 210
                height: 146
                radius: 6
                color: previewMouse.containsMouse ? Qt.rgba(root.effectiveAccent.r, root.effectiveAccent.g, root.effectiveAccent.b, 0.16) : root.cardBg
                border.width: win && win.activated ? 2 : 1
                border.color: win && win.activated ? root.effectiveAccent : root.borderCol

                MouseArea {
                  id: previewMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                  cursorShape: Qt.PointingHandCursor
                  onClicked: function(mouse) {
                    if (!previewCard.win) return
                    if (mouse.button === Qt.MiddleButton) {
                      backend.closeWindow(previewCard.win)
                      return
                    }
                    screenScope.closeHover()
                    backend.focusWindow(previewCard.win, backend.activeWorkspaceId)
                  }
                }

                Column {
                  anchors.fill: parent
                  anchors.margins: 6
                  spacing: 6

                  Item {
                    width: parent.width
                    height: 18

                    Text {
                      anchors.left: parent.left
                      anchors.right: closeMiniBtn.left
                      anchors.rightMargin: 4
                      anchors.verticalCenter: parent.verticalCenter
                      elide: Text.ElideRight
                      textFormat: Text.PlainText
                      text: TaskbarModel.clampPlainText(previewCard.win ? previewCard.win.title : "", 28)
                      color: root.textCol
                      font.pixelSize: 11
                    }

                    Rectangle {
                      id: closeMiniBtn
                      width: 16
                      height: 16
                      radius: 3
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      color: closeMiniMouse.containsMouse ? Qt.rgba(root.urgentCol.r, root.urgentCol.g, root.urgentCol.b, 0.25) : "transparent"

                      Text {
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: "×"
                        color: closeMiniMouse.containsMouse ? root.urgentCol : root.mutedTextCol
                        font.pixelSize: 12
                      }

                      MouseArea {
                        id: closeMiniMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                          if (previewCard.win) backend.closeWindow(previewCard.win)
                        }
                      }
                    }
                  }

                  Rectangle {
                    width: parent.width
                    height: parent.height - 24
                    radius: 4
                    clip: true
                    color: "#0e1118"

                    ScreencopyView {
                      anchors.fill: parent
                      captureSource: (hoverPopup.visible && previewCard.win && !previewCard.win.minimized) ? previewCard.win.wayland : null
                      live: true
                      paintCursor: false
                      visible: hasContent
                    }
                  }
                }
              }
            }
          }
        }
      }

      // Standalone Task View Overlay (docked below the 30px taskbar)
      PanelWindow {
        id: taskViewWin
        visible: root.taskViewOpened
        screen: screenScope.modelData
        anchors { top: true; bottom: true; left: true; right: true }
        margins.top: backend.activeWorkspaceHasFullscreen ? 0 : screenScope.barHeight
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "omarchy-taskbar-taskview"
        WlrLayershell.layer: WlrLayer.Overlay
        property bool focusPrimed: false
        readonly property bool isPrimaryInput: backend.focusedMonitorName === "" || backend.focusedMonitorName === screenScope.monitorName
        WlrLayershell.keyboardFocus: !root.taskViewOpened
          ? WlrKeyboardFocus.None
          : (taskViewWin.isPrimaryInput
              ? (taskViewWin.focusPrimed ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive)
              : WlrKeyboardFocus.OnDemand)

        Timer {
          id: tvFocusPrimeTimer
          interval: 75
          repeat: false
          onTriggered: if (root.taskViewOpened) taskViewWin.focusPrimed = true
        }

        function beginFocusPrime() {
          if (root.taskViewOpened && taskViewWin.isPrimaryInput && taskViewWin.backingWindowVisible) {
            tvFocusPrimeTimer.restart()
          }
        }

        onBackingWindowVisibleChanged: beginFocusPrime()

        property int selectedWorkspaceId: -1
        property int selectedWindowIndex: 0

        readonly property var monitorWorkspaces: backend.capabilities.workspaces === true
          ? TaskViewModel.buildMonitorWorkspaces(
              backend.rawWorkspaces,
              backend.rawWindows,
              backend.block,
              backend.slotsPerMonitor,
              backend.monitorName,
              backend.activeWorkspaceId
            )
          : []

        readonly property int effectiveSelectedWorkspaceId: {
          if (backend.capabilities.workspaces !== true) return 1
          for (var i = 0; i < monitorWorkspaces.length; i++) {
            if (monitorWorkspaces[i].id === selectedWorkspaceId) return selectedWorkspaceId
          }
          return backend.activeWorkspaceId >= 1
            ? backend.activeWorkspaceId
            : (monitorWorkspaces.length > 0 ? monitorWorkspaces[0].id : 1)
        }

        readonly property var selectedWindows: backend.capabilities.workspaces === true
          ? TaskViewModel.windowsForWorkspace(backend.rawWindows, effectiveSelectedWorkspaceId)
          : backend.rawWindows

        onVisibleChanged: {
          if (visible) {
            focusPrimed = false
            beginFocusPrime()
            backend.refreshAll()
            selectedWorkspaceId = backend.activeWorkspaceId
            selectedWindowIndex = 0
            Qt.callLater(function() { standaloneKeyCatcher.forceActiveFocus() })
          } else {
            tvFocusPrimeTimer.stop()
            focusPrimed = false
          }
        }

        Rectangle {
          anchors.fill: parent
          color: "#d910131a"

          Item {
            id: standaloneKeyCatcher
            anchors.fill: parent
            focus: true

            MouseArea {
              anchors.fill: parent
              onClicked: root.taskViewOpened = false
            }

            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Escape || (event.key === Qt.Key_Tab && (event.modifiers & Qt.MetaModifier))) {
                root.taskViewOpened = false
                event.accepted = true
                return
              }
              if (event.key === Qt.Key_Tab && backend.capabilities.workspaces === true && taskViewWin.monitorWorkspaces.length > 0) {
                var list = taskViewWin.monitorWorkspaces
                var cur = 0
                for (var i = 0; i < list.length; i++) {
                  if (list[i].id === taskViewWin.effectiveSelectedWorkspaceId) { cur = i; break }
                }
                var nextIdx = TaskViewModel.stepWorkspaceIndex(cur, list.length, (event.modifiers & Qt.ShiftModifier) ? -1 : 1)
                if (nextIdx >= 0) taskViewWin.selectedWorkspaceId = list[nextIdx].id
                taskViewWin.selectedWindowIndex = 0
                event.accepted = true
                return
              }
              var count = taskViewWin.selectedWindows.length
              var cards = standaloneMasonry.masonry.cards
              if (event.key === Qt.Key_Left || event.key === Qt.Key_H) {
                if (count > 0) taskViewWin.selectedWindowIndex = TaskViewModel.moveSpatialSelection(cards, taskViewWin.selectedWindowIndex, "left")
                event.accepted = true
              } else if (event.key === Qt.Key_Right || event.key === Qt.Key_L) {
                if (count > 0) taskViewWin.selectedWindowIndex = TaskViewModel.moveSpatialSelection(cards, taskViewWin.selectedWindowIndex, "right")
                event.accepted = true
              } else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
                if (count > 0) taskViewWin.selectedWindowIndex = TaskViewModel.moveSpatialSelection(cards, taskViewWin.selectedWindowIndex, "up")
                event.accepted = true
              } else if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
                if (count > 0) taskViewWin.selectedWindowIndex = TaskViewModel.moveSpatialSelection(cards, taskViewWin.selectedWindowIndex, "down")
                event.accepted = true
              } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                if (count > 0 && taskViewWin.selectedWindowIndex < count) {
                  var chosen = taskViewWin.selectedWindows[taskViewWin.selectedWindowIndex]
                  root.taskViewOpened = false
                  backend.focusWindow(chosen, taskViewWin.effectiveSelectedWorkspaceId)
                } else if (backend.capabilities.workspaces === true) {
                  root.taskViewOpened = false
                  backend.focusWorkspace(taskViewWin.effectiveSelectedWorkspaceId)
                }
                event.accepted = true
              } else if (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace) {
                if (count > 0 && taskViewWin.selectedWindowIndex < count) {
                  backend.closeWindow(taskViewWin.selectedWindows[taskViewWin.selectedWindowIndex])
                }
                event.accepted = true
              }
            }
          }

          // Workspace Strip (when supported)
          Rectangle {
            id: stripBar
            visible: backend.capabilities.workspaces === true
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: visible ? 86 : 0
            color: "#8c181c26"

            Row {
              anchors.centerIn: parent
              spacing: 10

              Repeater {
                model: taskViewWin.monitorWorkspaces

                delegate: Rectangle {
                  id: wsChip
                  required property var modelData
                  readonly property bool isSel: modelData.id === taskViewWin.effectiveSelectedWorkspaceId

                  width: 148
                  height: 60
                  radius: 6
                  color: isSel ? Qt.rgba(root.effectiveAccent.r, root.effectiveAccent.g, root.effectiveAccent.b, 0.24) : root.cardBg
                  border.width: isSel ? 2 : 1
                  border.color: isSel ? root.effectiveAccent : root.borderCol

                  Column {
                    anchors.centerIn: parent
                    spacing: 4
                    width: parent.width - 16

                    Text {
                      width: parent.width
                      horizontalAlignment: Text.AlignHCenter
                      elide: Text.ElideRight
                      textFormat: Text.PlainText
                      text: TaskViewModel.formatWorkspaceTitle(
                        modelData.slot,
                        root.configWorkspaceNames[String(modelData.id)] || "",
                        modelData.isGuest === true
                      )
                      color: root.textCol
                      font.pixelSize: 12
                      font.weight: isSel ? Font.DemiBold : Font.Normal
                    }

                    Text {
                      width: parent.width
                      horizontalAlignment: Text.AlignHCenter
                      textFormat: Text.PlainText
                      text: modelData.windowCount === 1 ? "1 window" : (modelData.windowCount + " windows")
                      color: root.mutedTextCol
                      font.pixelSize: 10
                    }
                  }

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      if (wsChip.isSel) {
                        root.taskViewOpened = false
                        backend.focusWorkspace(wsChip.modelData.id)
                      } else {
                        taskViewWin.selectedWorkspaceId = wsChip.modelData.id
                        taskViewWin.selectedWindowIndex = 0
                      }
                    }
                  }
                }
              }
            }
          }

          // Masonry Window Stage
          Item {
            id: stageArea
            anchors.top: stripBar.bottom
            anchors.bottom: standaloneHintBar.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: 36

            Item {
              id: standaloneMasonry
              anchors.fill: parent

              readonly property var masonry: root.taskViewOpened
                ? TaskViewModel.computeMasonryLayout(
                    taskViewWin.selectedWindows,
                    Math.max(200, stageArea.width),
                    Math.max(160, stageArea.height),
                    32, 32, 16, 16
                  )
                : ({ cards: [], totalWidth: 0, totalHeight: 0, rowCount: 0 })

              Repeater {
                model: standaloneMasonry.masonry.cards

                delegate: Item {
                  id: sWinCard
                  required property var modelData
                  required property int index
                  readonly property var win: modelData ? modelData.win : null
                  readonly property bool isSel: index === taskViewWin.selectedWindowIndex
                  readonly property bool isHov: sCardMouse.containsMouse || sCloseMouse.containsMouse

                  x: modelData ? modelData.x : 0
                  y: modelData ? modelData.y : 0
                  width: modelData ? modelData.width : 180
                  height: modelData ? modelData.height : 130
                  z: (isHov || isSel) ? 5 : 1

                  Rectangle {
                    anchors.fill: parent
                    radius: 6
                    color: root.cardBg
                    border.width: (isHov || isSel) ? 2 : 1
                    border.color: (isHov || isSel) ? root.effectiveAccent : root.borderCol
                    scale: (isHov || isSel)
                      ? TaskViewModel.computeHoverScale(sWinCard.width, sWinCard.height, 6, 1.015)
                      : 1.0

                    Behavior on scale {
                      NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                    }

                    MouseArea {
                      id: sCardMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                      cursorShape: Qt.PointingHandCursor
                      onEntered: taskViewWin.selectedWindowIndex = sWinCard.index
                      onClicked: function(mouse) {
                        if (!sWinCard.win) return
                        if (mouse.button === Qt.MiddleButton) {
                          backend.closeWindow(sWinCard.win)
                          return
                        }
                        root.taskViewOpened = false
                        backend.focusWindow(sWinCard.win, taskViewWin.effectiveSelectedWorkspaceId)
                      }
                    }

                    Column {
                      anchors.fill: parent
                      anchors.margins: 8
                      spacing: 6

                      Item {
                        width: parent.width
                        height: 24

                        Image {
                          id: sIcon
                          width: 16
                          height: 16
                          anchors.left: parent.left
                          anchors.verticalCenter: parent.verticalCenter
                          sourceSize: Qt.size(32, 32)
                          source: sWinCard.win ? backend.iconForKey(sWinCard.win.key) : ""
                          fillMode: Image.PreserveAspectFit
                        }

                        Text {
                          anchors.left: sIcon.right
                          anchors.leftMargin: 6
                          anchors.right: sCloseBtn.left
                          anchors.rightMargin: 6
                          anchors.verticalCenter: parent.verticalCenter
                          elide: Text.ElideRight
                          textFormat: Text.PlainText
                          text: TaskbarModel.clampPlainText(sWinCard.win ? sWinCard.win.title : "", 80)
                          color: root.textCol
                          font.pixelSize: 12
                        }

                        Rectangle {
                          id: sCloseBtn
                          width: 20
                          height: 20
                          radius: 4
                          anchors.right: parent.right
                          anchors.verticalCenter: parent.verticalCenter
                          color: sCloseMouse.containsMouse ? Qt.rgba(root.urgentCol.r, root.urgentCol.g, root.urgentCol.b, 0.25) : "transparent"

                          Text {
                            anchors.centerIn: parent
                            textFormat: Text.PlainText
                            text: "×"
                            color: sCloseMouse.containsMouse ? root.urgentCol : root.mutedTextCol
                            font.pixelSize: 14
                          }

                          MouseArea {
                            id: sCloseMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                              if (sWinCard.win) backend.closeWindow(sWinCard.win)
                            }
                          }
                        }
                      }

                      Rectangle {
                        width: parent.width
                        height: parent.height - 30
                        radius: 4
                        clip: true
                        color: "#0e1118"

                        ScreencopyView {
                          id: sLiveThumb
                          anchors.fill: parent
                          captureSource: (root.taskViewOpened && sWinCard.win && !sWinCard.win.minimized) ? sWinCard.win.wayland : null
                          live: sWinCard.isSel || sWinCard.isHov
                          constraintSize: Qt.size(1280, 720)
                          paintCursor: false
                          visible: hasContent
                          onCaptureSourceChanged: if (captureSource && !live) captureFrame()
                        }

                        Image {
                          anchors.centerIn: parent
                          width: 48
                          height: 48
                          sourceSize: Qt.size(96, 96)
                          source: sWinCard.win ? backend.iconForKey(sWinCard.win.key) : ""
                          visible: !sLiveThumb.hasContent
                        }
                      }
                    }
                  }
                }
              }
            }
          }

          // Bottom hint bar
          Item {
            id: standaloneHintBar
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: 32

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: backend.capabilities.workspaces === true
                ? "Arrows/hjkl: Select · Tab: Workspaces · Enter: Focus · Del: Close · Esc: Exit"
                : "Arrows/hjkl: Select · Enter: Focus · Del: Close · Esc: Exit"
              color: root.mutedTextCol
              font.pixelSize: 11
            }
          }
        }
      }
    }
  }
}
