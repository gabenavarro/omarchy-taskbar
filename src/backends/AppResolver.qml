import QtQuick
import Quickshell
import "../models/TaskbarModel.js" as TaskbarModel
import "../models/CompositorAdapter.js" as CompositorAdapter

// Shared desktop entry, icon, and app-launch resolver without any Omarchy
// host-shell dependencies so every compositor adapter works both inside
// omarchy-shell and in standalone Quickshell.
Item {
  id: resolver
  visible: false

  readonly property string omarchyPath: String(Quickshell.env("OMARCHY_PATH") || "").trim()

  readonly property var terminalEntries: {
    var values = DesktopEntries.applications.values || []
    var out = []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      if (!entry) continue
      if (entry.runInTerminal || String(entry.execString || "").indexOf("--app-id=") >= 0) {
        out.push({
          id: entry.id,
          execString: entry.execString,
          command: entry.command,
          runInTerminal: entry.runInTerminal
        })
      }
    }
    return out
  }

  function entryForAppId(appId) {
    if (!appId) return null
    var entry = DesktopEntries.heuristicLookup(appId)
    if (entry) return entry
    var id = TaskbarModel.claimingEntryId(appId, resolver.terminalEntries)
    return id ? DesktopEntries.byId(id) : null
  }

  function entryById(id) {
    var normalized = TaskbarModel.normalizeId(id)
    return normalized ? DesktopEntries.byId(normalized) : null
  }

  function resolveAppInfo(appId) {
    var entry = entryForAppId(appId)
    return {
      key: entry ? TaskbarModel.normalizeId(entry.id) : String(appId || ""),
      hasEntry: !!entry && !entry.noDisplay,
      defaultName: entry && entry.name ? String(entry.name) : String(appId || "")
    }
  }

  function iconForKey(key) {
    var entry = entryById(key)
    var icon = entry && entry.icon ? String(entry.icon) : String(key || "")
    if (!icon) return Quickshell.iconPath("application-x-executable", true)
    if (icon.indexOf("file://") === 0 || icon.indexOf("image://") === 0) return icon
    if (icon.charAt(0) === "/") return CompositorAdapter.fileUrl(icon)
    var themed = Quickshell.iconPath(icon, true)
    if (themed && themed.length > 0) return themed
    return Quickshell.iconPath("application-x-executable", true)
  }

  function nameForKey(key) {
    var entry = entryById(key)
    if (entry && entry.name) return String(entry.name)
    return String(key || "")
  }

  function launchEntry(entry) {
    if (!entry || !entry.id) return
    if (omarchyPath !== "") {
      if (entry.runInTerminal) {
        var cmd = (entry.command || []).filter(function(word) {
          return !/^%[a-zA-Z]$/.test(String(word))
        })
        if (cmd.length > 0) {
          Quickshell.execDetached(["omarchy-launch-tui"].concat(cmd))
          return
        }
      }
      Quickshell.execDetached(["uwsm-app", "--", "gtk-launch", String(entry.id) + ".desktop"])
      return
    }

    if (typeof entry.execute === "function") {
      entry.execute()
      return
    }
    Quickshell.execDetached(["gtk-launch", String(entry.id) + ".desktop"])
  }
}
