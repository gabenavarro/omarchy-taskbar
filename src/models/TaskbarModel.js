// Pure state and sanitization helpers for gabenavarro.taskbar.
// Shared directly by QML (`.import "TaskbarModel.js"`) and Node unit tests.

var MINIMIZED_WORKSPACE = "special:minimized"
var MINIMIZED_TAG_PREFIX = "omarchy-minimized-from-"
var ACCENT_MODES = ["wallpaper", "theme", "neutral", "custom"]

function normalizeAccentMode(mode) {
  var value = String(mode || "").trim().toLowerCase()
  return ACCENT_MODES.indexOf(value) >= 0 ? value : "wallpaper"
}

function isValidHexColor(value) {
  return /^#[0-9a-fA-F]{6}$/.test(String(value || "").trim())
}

function parseHexColor(hex) {
  var clean = String(hex || "").trim()
  if (!isValidHexColor(clean)) return null
  return {
    r: parseInt(clean.slice(1, 3), 16),
    g: parseInt(clean.slice(3, 5), 16),
    b: parseInt(clean.slice(5, 7), 16)
  }
}

function rgbToHsl(r, g, b) {
  var rn = r / 255
  var gn = g / 255
  var bn = b / 255
  var max = Math.max(rn, gn, bn)
  var min = Math.min(rn, gn, bn)
  var h = 0
  var s = 0
  var l = (max + min) / 2
  if (max !== min) {
    var d = max - min
    s = l > 0.5 ? d / (2 - max - min) : d / (max + min)
    if (max === rn) h = (gn - bn) / d + (gn < bn ? 6 : 0)
    else if (max === gn) h = (bn - rn) / d + 2
    else h = (rn - gn) / d + 4
    h /= 6
  }
  return { h: h, s: s, l: l }
}

function hslToHex(h, s, l) {
  function hue2rgb(p, q, t) {
    if (t < 0) t += 1
    if (t > 1) t -= 1
    if (t < 1 / 6) return p + (q - p) * 6 * t
    if (t < 1 / 2) return q
    if (t < 2 / 3) return p + (q - p) * (2 / 3 - t) * 6
    return p
  }
  var r, g, b
  if (s === 0) {
    r = g = b = l
  } else {
    var q = l < 0.5 ? l * (1 + s) : l + s - l * s
    var p = 2 * l - q
    r = hue2rgb(p, q, h + 1 / 3)
    g = hue2rgb(p, q, h)
    b = hue2rgb(p, q, h - 1 / 3)
  }
  function hexByte(x) {
    var v = Math.max(0, Math.min(255, Math.round(x * 255))).toString(16)
    return v.length < 2 ? "0" + v : v
  }
  return "#" + hexByte(r) + hexByte(g) + hexByte(b)
}

// Selects the most vibrant, legible accent color from ImageMagick's
// `txt:-` palette output and clamps lightness so borders/highlights stay crisp.
function pickWallpaperAccent(magickText, fallbackHex) {
  var fallback = isValidHexColor(fallbackHex) ? String(fallbackHex).trim().toLowerCase() : "#7aa2f7"
  var matches = String(magickText || "").match(/#[0-9a-fA-F]{6}\b/g)
  if (!matches || matches.length === 0) return fallback

  var seen = {}
  var best = null
  var bestScore = -1
  var fallbackCandidate = null
  var fallbackScore = -1

  for (var i = 0; i < matches.length; i++) {
    var hex = matches[i].toLowerCase()
    if (seen[hex]) continue
    seen[hex] = true
    var rgb = parseHexColor(hex)
    if (!rgb) continue
    var hsl = rgbToHsl(rgb.r, rgb.g, rgb.b)

    // Mildly prefer mid-lightness colors as fallback if the image is grayscale.
    var neutralScore = 1 - Math.abs(hsl.l - 0.55)
    if (neutralScore > fallbackScore) {
      fallbackScore = neutralScore
      fallbackCandidate = hsl
    }

    if (hsl.l < 0.16 || hsl.l > 0.88 || hsl.s < 0.12) continue
    var lWeight = Math.max(0.15, 1 - Math.abs(hsl.l - 0.58) * 1.35)
    var score = hsl.s * lWeight
    if (score > bestScore) {
      bestScore = score
      best = hsl
    }
  }

  var chosen = best || fallbackCandidate
  if (!chosen) return fallback
  var clampedL = Math.max(0.48, Math.min(0.72, chosen.l))
  return hslToHex(chosen.h, chosen.s, clampedL)
}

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
  return cleaned.slice(0, Math.max(1, limit - 1)).replace(/\s+$/, "") + "\u2026"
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

function normalizeWorkspaceNames(source) {
  if (!source || typeof source !== "object" || Array.isArray(source)) return {}
  var numericKeys = []
  for (var key in source) {
    if (!Object.prototype.hasOwnProperty.call(source, key)) continue
    var cleanKey = String(key || "").trim()
    if (!/^[1-9][0-9]*$/.test(cleanKey)) continue
    var cleanVal = clampPlainText(source[key], 24)
    if (cleanVal !== "") numericKeys.push({ key: cleanKey, val: cleanVal })
  }
  numericKeys.sort(function(a, b) { return Number(a.key) - Number(b.key) })
  var out = {}
  for (var i = 0; i < numericKeys.length; i++) {
    out[numericKeys[i].key] = numericKeys[i].val
  }
  return out
}

function serializeTaskbarConfig(pinned, accentMode, customAccentColor, workspaceNames) {
  var payload = {
    pinned: normalizePinnedIds(pinned)
  }
  if (accentMode) {
    payload.accentMode = normalizeAccentMode(accentMode)
  }
  if (isValidHexColor(customAccentColor)) {
    payload.customAccentColor = String(customAccentColor).trim()
  }
  var cleanNames = normalizeWorkspaceNames(workspaceNames)
  if (Object.keys(cleanNames).length > 0) {
    payload.workspaceNames = cleanNames
  }
  return JSON.stringify(payload, null, 2) + "\n"
}

if (typeof module !== "undefined") {
  module.exports = {
    MINIMIZED_WORKSPACE: MINIMIZED_WORKSPACE,
    MINIMIZED_TAG_PREFIX: MINIMIZED_TAG_PREFIX,
    ACCENT_MODES: ACCENT_MODES,
    normalizeAccentMode: normalizeAccentMode,
    isValidHexColor: isValidHexColor,
    parseHexColor: parseHexColor,
    rgbToHsl: rgbToHsl,
    hslToHex: hslToHex,
    pickWallpaperAccent: pickWallpaperAccent,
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
    movePin: movePin,
    normalizeWorkspaceNames: normalizeWorkspaceNames,
    serializeTaskbarConfig: serializeTaskbarConfig
  }
}
