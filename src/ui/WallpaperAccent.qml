import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "../models/TaskbarModel.js" as TaskbarModel

// Extracts a vibrant, legible accent color from the active desktop wallpaper
// (~/.local/state/omarchy/current/background) with theme-accent fallback.
Item {
  id: root
  visible: false

  property color fallbackColor: Commons.Color.accent
  property color extractedColor: fallbackColor
  property string lastResolvedPath: ""
  property double lastCheckMs: 0
  property bool hasExtracted: false

  readonly property string bgLinkPath: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/omarchy/current/background"

  function refresh(force) {
    var now = Date.now()
    if (!force && hasExtracted && (now - lastCheckMs) < 3000) return
    lastCheckMs = now
    if (!readlinkProc.running) readlinkProc.running = true
  }

  function extractFromPath(resolvedPath) {
    var path = String(resolvedPath || "").trim()
    if (!path) {
      extractedColor = fallbackColor
      return
    }
    if (hasExtracted && path === lastResolvedPath) return
    lastResolvedPath = path
    if (extractProc.running) return

    if (Util.isVideoPath(path)) {
      extractProc.command = [
        "bash", "-c",
        "ffmpeg -loglevel error -i \"$1\" -frames:v 1 -f image2pipe -vcodec png - | magick png:- -resize 32x32! -colors 8 -unique-colors txt:-",
        "bash", path
      ]
    } else {
      extractProc.command = ["magick", path, "-resize", "32x32!", "-colors", "8", "-unique-colors", "txt:-"]
    }
    extractProc.running = true
  }

  Process {
    id: readlinkProc
    command: ["readlink", "-f", root.bgLinkPath]
    stdout: StdioCollector {
      onStreamFinished: root.extractFromPath(text)
    }
  }

  Process {
    id: extractProc
    stdout: StdioCollector {
      onStreamFinished: {
        var hex = TaskbarModel.pickWallpaperAccent(text, String(root.fallbackColor))
        if (TaskbarModel.isValidHexColor(hex)) {
          root.extractedColor = Qt.color(hex)
          root.hasExtracted = true
        }
      }
    }
  }

  Connections {
    target: Commons.Color
    function onBackgroundChanged() { root.refresh(true) }
    function onAccentChanged() { root.refresh(true) }
  }

  Component.onCompleted: refresh(true)
}
