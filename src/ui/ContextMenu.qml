import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../models/TaskbarModel.js" as TaskbarModel

// Right-click taskbar context menu (pinning, workspace moves, accent mode,
// minimize/restore, and batch close).
PopupCard {
  id: menu

  required property Item fallbackAnchor
  property var item: null
  property string appName: ""
  property bool hasEntry: false
  property bool canMinimize: true
  property bool canMoveLeft: false
  property bool canMoveRight: false
  property var workspaceSlots: []
  property int activeWorkspaceId: -1
  property color accentColor: Commons.Color.accent
  property string accentMode: "wallpaper"
  property Item targetAnchor: null
  property bool shown: false

  readonly property var currentWindows: item && Array.isArray(item.windows) ? item.windows : []
  readonly property var otherWindows: item && Array.isArray(item.otherWindows) ? item.otherWindows : []
  readonly property bool hasCurrentWindows: currentWindows.length > 0
  readonly property bool singleAllMinimized: hasCurrentWindows && item.activeCount === 0

  signal newWindowRequested()
  signal togglePinRequested()
  signal movePinRequested(int delta)
  signal minimizeOrRestoreRequested()
  signal moveToWorkspaceRequested(int workspaceId)
  signal focusOtherWindowRequested(var win)
  signal accentModeSelected(string mode)
  signal closeAllRequested()
  signal dismissed()

  anchorItem: targetAnchor || fallbackAnchor
  triggerMode: "click"
  borderColor: accentColor
  open: shown && !!item
  padding: Style.spacing.sm
  contentWidth: fittedContentWidth(Math.max(Style.space(190), menuColumn.implicitWidth + padding * 2), Style.space(300))
  contentHeight: fittedContentHeight(menuColumn.implicitHeight)

  onOpenChanged: {
    if (!open && shown) dismissed()
  }

  Column {
    id: menuColumn
    width: parent.width
    spacing: Style.spacing.xxs

    // App title header
    Item {
      width: parent.width
      height: Style.space(22)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.leftMargin: Style.spacing.controlPaddingX
        anchors.right: parent.right
        anchors.rightMargin: Style.spacing.controlPaddingX
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: TaskbarModel.clampPlainText(menu.appName || (menu.item ? menu.item.key : ""), 36)
        color: Util.alpha(Commons.Color.popups.text, 0.65)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.weight: Font.Medium
      }
    }

    MenuRow {
      visible: menu.hasEntry
      text: "New window"
      onTriggered: menu.newWindowRequested()
    }

    MenuRow {
      visible: menu.hasEntry
      text: menu.item && menu.item.pinned ? "Unpin from taskbar" : "Pin to taskbar"
      onTriggered: menu.togglePinRequested()
    }

    MenuRow {
      visible: !!menu.item && menu.item.pinned && menu.canMoveLeft
      text: "Move pin left"
      onTriggered: menu.movePinRequested(-1)
    }

    MenuRow {
      visible: !!menu.item && menu.item.pinned && menu.canMoveRight
      text: "Move pin right"
      onTriggered: menu.movePinRequested(1)
    }

    Rectangle {
      visible: menu.hasCurrentWindows || menu.otherWindows.length > 0
      width: parent.width - Style.spacing.sm * 2
      anchors.horizontalCenter: parent.horizontalCenter
      height: visible ? 1 : 0
      color: Util.alpha(Commons.Color.popups.text, 0.14)
    }

    MenuRow {
      visible: menu.hasCurrentWindows && menu.canMinimize
      text: menu.singleAllMinimized ? "Restore" : "Minimize"
      onTriggered: menu.minimizeOrRestoreRequested()
    }

    // Move active/first window of this app on current workspace to another slot
    Column {
      visible: menu.hasCurrentWindows && menu.workspaceSlots.length > 0
      width: parent.width
      spacing: Style.spacing.xxs

      Text {
        leftPadding: Style.spacing.controlPaddingX
        topPadding: Style.spacing.xxs
        textFormat: Text.PlainText
        text: "Move to workspace"
        color: Util.alpha(Commons.Color.popups.text, 0.6)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }

      Flow {
        width: parent.width - Style.spacing.controlPaddingX * 2
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Style.spacing.xs

        Repeater {
          model: menu.workspaceSlots

          delegate: Rectangle {
            required property var modelData
            readonly property bool isCurrent: modelData.id === menu.activeWorkspaceId

            width: Style.space(24)
            height: Style.space(22)
            radius: Math.max(2, Style.cornerRadius)
            color: isCurrent
              ? Style.selectedFill
              : (wsBtnMouse.containsMouse ? Style.hoverFill : Style.normalFill)
            border.width: 1
            border.color: isCurrent ? menu.accentColor : Util.alpha(Commons.Color.popups.text, 0.18)
            opacity: isCurrent ? 0.55 : 1

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: String(modelData.slot)
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }

            MouseArea {
              id: wsBtnMouse
              anchors.fill: parent
              enabled: !isCurrent
              hoverEnabled: true
              cursorShape: isCurrent ? Qt.ArrowCursor : Qt.PointingHandCursor
              onClicked: menu.moveToWorkspaceRequested(modelData.id)
            }
          }
        }
      }
    }

    // Existing windows of a pinned app running on other workspaces
    Column {
      visible: menu.otherWindows.length > 0
      width: parent.width
      spacing: Style.spacing.xxs

      Text {
        leftPadding: Style.spacing.controlPaddingX
        topPadding: Style.spacing.xs
        textFormat: Text.PlainText
        text: "Other workspaces"
        color: Util.alpha(Commons.Color.popups.text, 0.6)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }

      Repeater {
        model: menu.otherWindows.slice(0, 5)

        delegate: MenuRow {
          required property var modelData
          readonly property string wsPrefix: modelData.minimized
            ? (modelData.minimizedFrom >= 1 ? "WS " + modelData.minimizedFrom + " (min)" : "Minimized")
            : ("WS " + (modelData.workspaceSlot > 0 ? modelData.workspaceSlot : modelData.workspaceId))

          text: wsPrefix + " · " + TaskbarModel.clampPlainText(modelData.title || menu.appName, 26)
          onTriggered: menu.focusOtherWindowRequested(modelData)
        }
      }
    }

    Rectangle {
      visible: menu.hasCurrentWindows
      width: parent.width - Style.spacing.sm * 2
      anchors.horizontalCenter: parent.horizontalCenter
      height: visible ? 1 : 0
      color: Util.alpha(Commons.Color.popups.text, 0.14)
    }

    MenuRow {
      visible: menu.hasCurrentWindows
      destructive: true
      text: menu.currentWindows.length > 1 ? "Close all (" + menu.currentWindows.length + ")" : "Close window"
      onTriggered: menu.closeAllRequested()
    }

    Rectangle {
      width: parent.width - Style.spacing.sm * 2
      anchors.horizontalCenter: parent.horizontalCenter
      height: 1
      color: Util.alpha(Commons.Color.popups.text, 0.14)
    }

    Column {
      width: parent.width
      spacing: Style.spacing.xxs

      Text {
        leftPadding: Style.spacing.controlPaddingX
        topPadding: Style.spacing.xxs
        textFormat: Text.PlainText
        text: "Preview accent"
        color: Util.alpha(Commons.Color.popups.text, 0.6)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }

      Flow {
        width: parent.width - Style.spacing.controlPaddingX * 2
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Style.spacing.xs

        Repeater {
          model: [
            { id: "wallpaper", label: "Wall" },
            { id: "theme", label: "Theme" },
            { id: "neutral", label: "Muted" },
            { id: "custom", label: "Custom" }
          ]

          delegate: Rectangle {
            required property var modelData
            readonly property bool selected: menu.accentMode === modelData.id

            width: Math.max(Style.space(42), modeText.implicitWidth + Style.spacing.sm * 2)
            height: Style.space(22)
            radius: Math.max(2, Style.cornerRadius)
            color: selected
              ? Util.alpha(menu.accentColor, 0.18)
              : (modeMouse.containsMouse ? Style.hoverFill : Style.normalFill)
            border.width: 1
            border.color: selected ? menu.accentColor : Util.alpha(Commons.Color.popups.text, 0.18)

            Text {
              id: modeText
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: modelData.label
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }

            MouseArea {
              id: modeMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: menu.accentModeSelected(modelData.id)
            }
          }
        }
      }
    }
  }

  component MenuRow: Rectangle {
    id: row
    property string text: ""
    property bool destructive: false
    signal triggered()

    width: parent ? parent.width : 0
    height: visible ? Style.spacing.popupRowHeight : 0
    radius: Style.cornerRadius
    color: rowMouse.containsMouse
      ? (row.destructive ? Util.alpha(Commons.Color.urgent, 0.2) : Style.hoverFill)
      : "transparent"

    Text {
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: parent.left
      anchors.leftMargin: Style.spacing.controlPaddingX
      anchors.right: parent.right
      anchors.rightMargin: Style.spacing.controlPaddingX
      textFormat: Text.PlainText
      elide: Text.ElideRight
      text: row.text
      color: row.destructive && rowMouse.containsMouse ? Commons.Color.urgent : Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: row.triggered()
    }
  }
}
