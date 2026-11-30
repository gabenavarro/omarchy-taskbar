// Pure state and sanitization helpers for gabenavarro.taskbar.
// Shared directly by QML (`.import "TaskbarModel.js"`) and Node unit tests.

var MINIMIZED_WORKSPACE = "special:minimized"
var MINIMIZED_TAG_PREFIX = "omarchy-minimized-from-"

function normalizeId(value) {
  var id = String(value || "").trim()
  if (id.slice(-8) === ".desktop") id = id.slice(0, -8)
  return id
}

function normalizePinnedIds(source) {
  var list = Array.isArray(source) ? source : []
  var ids = []
  for (var i = 0; i < list.length; i++) {
    var id = normalizeId(list[i])
    if (id && ids.indexOf(id) === -1) ids.push(id)
  }
  return ids
}

function clampPlainText(value, maxLen) {
  var limit = typeof maxLen === "number" && maxLen > 0 ? Math.floor(maxLen) : 120
  var cleaned = String(value === undefined || value === null ? "" : value)
    .replace(/[\u0000-\u001f\u007f]/g, " ")
    .replace(/\s+/g, " ")
    .trim()
  if (cleaned.length <= limit) return cleaned
  return cleaned.slice(0, Math.max(1, limit - 1)).trimEnd() + "\u2026"
}

// Neutralizes markup-shaped input before passing dynamic strings into shared
// Omarchy Text.AutoText sinks such as bar.showTooltip().
function sanitizeTooltipText(value, maxLen) {
  return clampPlainText(value, maxLen)
    .replace(/</g, "\u2039")
    .replace(/>/g, "\u203a")
}

function isMinimizedWorkspace(name) {
  return String(name || "") === MINIMIZED_WORKSPACE
}

function minimizedFromWorkspace(tags) {
  var list = Array.isArray(tags) ? tags : []
  for (var i = 0; i < list.length; i++) {
    var tag = String(list[i] || "")
    if (tag.indexOf(MINIMIZED_TAG_PREFIX) === 0) {
      var raw = tag.slice(MINIMIZED_TAG_PREFIX.length)
      if (/^[0-9]+$/.test(raw)) {
        var id = parseInt(raw, 10)
        if (id >= 1) return id
      }
    }
  }
  return -1
}

function claimingEntryId(appId, entries) {
  var id = String(appId || "")
  if (!id) return ""
  var list = Array.isArray(entries) ? entries : []
  var flag = "--app-id=" + id
  for (var i = 0; i < list.length; i++) {
    var words = String(list[i].execString || "").split(/\s+/)
    if (words.indexOf(flag) >= 0) return normalizeId(list[i].id)
  }
  if (id.indexOf("org.omarchy.") !== 0) return ""
  var command = id.slice("org.omarchy.".length)
  for (var j = 0; j < list.length; j++) {
    var program = String((list[j].command || [])[0] || "")
    var base = program.slice(program.lastIndexOf("/") + 1)
    if (list[j].runInTerminal && base === command) return normalizeId(list[j].id)
  }
  return ""
}

function isTrackableWindow(win) {
  if (!win || !win.key) return false
  if (win.minimized === true) return true
  return win.hasEntry === true && Number(win.workspaceId) >= 1
}

function windowBelongsToWorkspace(win, activeWorkspaceId, isolateWorkspaces) {
  if (!isolateWorkspaces) return true
  if (!(activeWorkspaceId >= 1)) return false
  if (win.minimized === true) {
    if (win.minimizedFrom >= 1) return win.minimizedFrom === activeWorkspaceId
    return true
  }
  return win.workspaceId === activeWorkspaceId
}

function buildTaskbarItems(pinned, allWindows, activeWorkspaceId, isolateWorkspaces) {
  var isolate = isolateWorkspaces !== false
  var items = []
  var byKey = {}

  function ensureItem(key, isPinned) {
    if (!byKey[key]) {
      byKey[key] = {
        key: key,
        pinned: isPinned,
        windows: [],
        otherWindows: [],
        activeCount: 0,
        minimizedCount: 0,
        focused: false,
        urgent: false
      }
      items.push(byKey[key])
    }
    return byKey[key]
  }

  var pinnedList = normalizePinnedIds(pinned)
  for (var i = 0; i < pinnedList.length; i++) {
    ensureItem(pinnedList[i], true)
  }

  var windows = Array.isArray(allWindows) ? allWindows : []
  for (var j = 0; j < windows.length; j++) {
    var win = windows[j]
    if (!isTrackableWindow(win)) continue
    var onCurrent = windowBelongsToWorkspace(win, activeWorkspaceId, isolate)

    if (onCurrent) {
      var currentItem = ensureItem(win.key, false)
      currentItem.windows.push(win)
      if (win.minimized) currentItem.minimizedCount++
      else currentItem.activeCount++
      if (win.activated) currentItem.focused = true
      if (win.urgent) currentItem.urgent = true
    } else if (byKey[win.key]) {
      byKey[win.key].otherWindows.push(win)
    }
  }

  // Keep pinned items even when idle; unpinned items only exist while they
  // have windows on the active workspace (or anywhere when isolation is off).
  return items.filter(function(item) {
    return item.pinned || item.windows.length > 0
  })
}

function pickNextWindow(windows) {
  var list = Array.isArray(windows) ? windows : []
  if (list.length === 0) return -1

  var order = list.map(function(_, index) { return index })
  order.sort(function(a, b) {
    var rankA = list[a].minimized ? 1 : 0
    var rankB = list[b].minimized ? 1 : 0
    return rankA - rankB || a - b
  })

  for (var i = 0; i < order.length; i++) {
    if (list[order[i]].activated) return order[(i + 1) % order.length]
  }
  return order[0]
}

function pinApp(pinned, key) {
  var id = normalizeId(key)
  var list = normalizePinnedIds(pinned)
  if (!id || list.indexOf(id) >= 0) return list
  list.push(id)
  return list
}

function unpinApp(pinned, key) {
  var id = normalizeId(key)
  return normalizePinnedIds(pinned).filter(function(other) { return other !== id })
}

function movePin(pinned, key, delta) {
  var id = normalizeId(key)
  var list = normalizePinnedIds(pinned)
  var index = list.indexOf(id)
  if (index < 0 || !delta) return list
  var target = Math.max(0, Math.min(list.length - 1, index + Math.trunc(delta)))
  if (target === index) return list
  list.splice(index, 1)
  list.splice(target, 0, id)
  return list
}

if (typeof module !== "undefined") {
  module.exports = {
    MINIMIZED_WORKSPACE: MINIMIZED_WORKSPACE,
    MINIMIZED_TAG_PREFIX: MINIMIZED_TAG_PREFIX,
    normalizeId: normalizeId,
    normalizePinnedIds: normalizePinnedIds,
    clampPlainText: clampPlainText,
    sanitizeTooltipText: sanitizeTooltipText,
    isMinimizedWorkspace: isMinimizedWorkspace,
    minimizedFromWorkspace: minimizedFromWorkspace,
    claimingEntryId: claimingEntryId,
    isTrackableWindow: isTrackableWindow,
    windowBelongsToWorkspace: windowBelongsToWorkspace,
    buildTaskbarItems: buildTaskbarItems,
    pickNextWindow: pickNextWindow,
    pinApp: pinApp,
    unpinApp: unpinApp,
    movePin: movePin
  }
}
