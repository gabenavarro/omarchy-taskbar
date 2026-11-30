import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// Click-through overlay that draws an accent spotlight frame around the
// hovered preview window on the active monitor during Aero Peek.
PanelWindow {
  id: overlay

  property var targetScreen: null
  property var monitor: null
  property var peekWindow: null
  property color accentColor: Commons.Color.accent
  property int activeWorkspaceId: -1

  readonly property bool active: !!targetScreen
    && !!peekWindow
    && !peekWindow.minimized
    && peekWindow.width > 0
    && peekWindow.height > 0
    && peekWindow.workspaceId === activeWorkspaceId

  readonly property real monitorX: monitor ? Number(monitor.x || 0) : 0
  readonly property real monitorY: monitor ? Number(monitor.y || 0) : 0
  readonly property real targetX: peekWindow ? Math.round(peekWindow.x - monitorX) : 0
  readonly property real targetY: peekWindow ? Math.round(peekWindow.y - monitorY) : 0
  readonly property real targetW: peekWindow ? Math.max(1, Math.round(peekWindow.width)) : 1
  readonly property real targetH: peekWindow ? Math.max(1, Math.round(peekWindow.height)) : 1

  screen: targetScreen
  visible: !!targetScreen && (active || spotlight.opacity > 0)
  color: "transparent"
  WlrLayershell.namespace: "omarchy-taskbar-peek"
  WlrLayershell.layer: WlrLayer.Top
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  exclusionMode: ExclusionMode.Ignore
  mask: Region {}

  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }

  Rectangle {
    id: spotlight
    x: overlay.targetX
    y: overlay.targetY
    width: overlay.targetW
    height: overlay.targetH
    radius: Math.max(4, Style.cornerRadius)
    color: Util.alpha(overlay.accentColor, 0.08)
    border.width: 3
    border.color: overlay.accentColor
    opacity: overlay.active ? 1 : 0

    Behavior on opacity {
      NumberAnimation {
        duration: Style.duration(120)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }
    Behavior on x {
      enabled: spotlight.opacity > 0
      NumberAnimation {
        duration: Style.duration(120)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }
    Behavior on y {
      enabled: spotlight.opacity > 0
      NumberAnimation {
        duration: Style.duration(120)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }
    Behavior on width {
      enabled: spotlight.opacity > 0
      NumberAnimation {
        duration: Style.duration(120)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }
    Behavior on height {
      enabled: spotlight.opacity > 0
      NumberAnimation {
        duration: Style.duration(120)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }

    Rectangle {
      anchors.fill: parent
      anchors.margins: -3
      radius: parent.radius + 3
      color: "transparent"
      border.width: 3
      border.color: Util.alpha(overlay.accentColor, 0.28)
    }
  }
}
