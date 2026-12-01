import QtQuick
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../models/TaskbarModel.js" as TaskbarModel

// Live GPU hover/click preview card strip (zero-copy DMA-BUF ScreencopyView)
// with Aero Peek integration and inline close actions.
PopupCard {
  id: card

  required property Item fallbackAnchor
  property var item: null
  property var backend: null
  property Item targetAnchor: null
  property bool shown: false
  property bool pinnedByClick: false
  property color accentColor: Commons.Color.accent

  property var hoveredTileWin: null
  property bool peekingActive: false

  readonly property var windows: item && Array.isArray(item.windows) ? item.windows : []
  readonly property bool hovered: card.containsMouse
  readonly property int previewCardWidth: Style.space(220)
  readonly property int previewCardHeight: Style.space(152)
  readonly property int previewGap: Style.spacing.sm

  signal windowSelected(var win)
  signal windowCloseRequested(var win)
  signal windowPeekChanged(var win)
  signal dismissed()

  anchorItem: targetAnchor || fallbackAnchor
  triggerMode: pinnedByClick ? "click" : "hover"
  borderColor: accentColor
  open: shown && windows.length > 0
  padding: Style.spacing.sm

  readonly property real desiredWidth: windows.length * previewCardWidth + Math.max(0, windows.length - 1) * previewGap + padding * 2
  contentWidth: fittedContentWidth(desiredWidth)
  contentHeight: fittedContentHeight(previewCardHeight)

  function enterTile(win) {
    if (!card.open || !win) return
    peekExitTimer.stop()
    hoveredTileWin = win
    if (peekingActive) {
      peekDelayTimer.stop()
      windowPeekChanged(win)
    } else {
      peekDelayTimer.restart()
    }
  }

  function leaveTile(win) {
    if (hoveredTileWin && win && hoveredTileWin.address === win.address) {
      hoveredTileWin = null
      peekDelayTimer.stop()
      peekExitTimer.restart()
    }
  }

  onOpenChanged: {
    if (!open) {
      peekDelayTimer.stop()
      peekExitTimer.stop()
      hoveredTileWin = null
      peekingActive = false
      windowPeekChanged(null)
      if (shown) dismissed()
    }
  }

  Flickable {
    id: previewFlick
    anchors.fill: parent
    contentWidth: previewRow.implicitWidth
    contentHeight: previewRow.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    interactive: contentWidth > width

    Timer {
      id: peekDelayTimer
      interval: 80
      repeat: false
      onTriggered: {
        if (card.open && card.hoveredTileWin) {
          card.peekingActive = true
          card.windowPeekChanged(card.hoveredTileWin)
        }
      }
    }

    Timer {
      id: peekExitTimer
      interval: 50
      repeat: false
      onTriggered: {
        if (!card.hoveredTileWin) {
          card.peekingActive = false
          card.windowPeekChanged(null)
        }
      }
    }

    Row {
      id: previewRow
      spacing: card.previewGap

      Repeater {
        model: card.windows

        delegate: Rectangle {
          id: tile
          required property var modelData
          readonly property var win: modelData
          readonly property bool isFocused: !!win && win.activated === true
          readonly property bool isMinimized: !!win && win.minimized === true
          readonly property bool tileHovered: tileMouse.containsMouse || closeMouse.containsMouse

          onTileHoveredChanged: {
            if (tileHovered) card.enterTile(tile.win)
            else card.leaveTile(tile.win)
          }

          width: card.previewCardWidth
          height: card.previewCardHeight
          radius: Style.cornerRadius
          color: tileHovered
            ? Util.alpha(card.accentColor, 0.16)
            : (isFocused ? Util.alpha(card.accentColor, 0.08) : Style.normalFill)
          border.width: tileHovered ? Math.max(2, Style.normalBorderWidth) : (isFocused ? Math.max(1, Style.normalBorderWidth) : 1)
          border.color: tileHovered
            ? card.accentColor
            : (isFocused ? Util.alpha(card.accentColor, 0.72) : Util.alpha(Commons.Color.popups.text, 0.18))

          Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

          MouseArea {
            id: tileMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            cursorShape: Qt.PointingHandCursor
            onClicked: function(mouse) {
              if (!tile.win) return
              peekDelayTimer.stop()
              peekExitTimer.stop()
              card.hoveredTileWin = null
              card.peekingActive = false
              if (mouse.button === Qt.MiddleButton) card.windowCloseRequested(tile.win)
              else card.windowSelected(tile.win)
            }
          }

          Column {
            anchors.fill: parent
            anchors.margins: Style.spacing.xs
            spacing: Style.spacing.xs

            // Card header: icon + plain-text title + close button
            Item {
              width: parent.width
              height: Style.space(22)

              Image {
                id: appIcon
                width: Style.space(14)
                height: Style.space(14)
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                sourceSize: Qt.size(28, 28)
                source: card.backend && card.item ? card.backend.iconForKey(card.item.key) : ""
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
              }

              Text {
                anchors.left: appIcon.right
                anchors.leftMargin: Style.spacing.xs
                anchors.right: closeBtn.left
                anchors.rightMargin: Style.spacing.xxs
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                elide: Text.ElideRight
                text: TaskbarModel.clampPlainText(tile.win ? tile.win.title : "", 80)
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }

              Rectangle {
                id: closeBtn
                width: Style.space(20)
                height: Style.space(20)
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                radius: Math.max(2, Style.cornerRadius)
                color: closeMouse.containsMouse ? Util.alpha(Commons.Color.urgent, 0.24) : "transparent"

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "×"
                  color: closeMouse.containsMouse ? Commons.Color.urgent : Util.alpha(Commons.Color.popups.text, tile.tileHovered ? 0.9 : 0.55)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.subtitle
                }

                MouseArea {
                  id: closeMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  acceptedButtons: Qt.LeftButton
                  cursorShape: Qt.PointingHandCursor
                  onClicked: function(mouse) {
                    mouse.accepted = true
                    if (tile.win) card.windowCloseRequested(tile.win)
                  }
                }
              }
            }

            // Zero-copy DMA-BUF live preview surface with graceful fallback
            Rectangle {
              id: frame
              width: parent.width
              height: parent.height - Style.space(22) - Style.spacing.xs
              radius: Math.max(2, Style.cornerRadius)
              color: Util.alpha(Commons.Color.background, 0.6)
              clip: true

              ScreencopyView {
                id: screencopy
                anchors.centerIn: parent
                captureSource: tile.win && tile.win.wayland ? tile.win.wayland : null
                live: card.open && !tile.isMinimized && !!captureSource
                paintCursor: false
                constraintSize: Qt.size(Math.max(1, frame.width), Math.max(1, frame.height))
                readonly property real srcW: sourceSize.width > 0 ? sourceSize.width : frame.width
                readonly property real srcH: sourceSize.height > 0 ? sourceSize.height : frame.height
                readonly property real fitScale: Math.min(frame.width / srcW, frame.height / srcH)
                width: Math.max(1, Math.round(srcW * fitScale))
                height: Math.max(1, Math.round(srcH * fitScale))
                visible: hasContent && !tile.isMinimized
              }

              Column {
                anchors.centerIn: parent
                spacing: Style.spacing.xs
                visible: !screencopy.hasContent || tile.isMinimized

                Image {
                  anchors.horizontalCenter: parent.horizontalCenter
                  width: Style.space(32)
                  height: Style.space(32)
                  sourceSize: Qt.size(64, 64)
                  source: card.backend && card.item ? card.backend.iconForKey(card.item.key) : ""
                  fillMode: Image.PreserveAspectFit
                  smooth: true
                  mipmap: true
                  opacity: tile.isMinimized ? 0.72 : 0.9
                }

                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  textFormat: Text.PlainText
                  text: tile.isMinimized ? "Minimized" : (card.backend && card.item ? TaskbarModel.clampPlainText(card.backend.nameForKey(card.item.key), 24) : "")
                  color: Util.alpha(Commons.Color.popups.text, 0.7)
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
