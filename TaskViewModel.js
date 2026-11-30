// Pure workspace/window layout and navigation helpers for Task View.
// Shared directly by QML (`.import "TaskViewModel.js"`) and Node unit tests.

function toArray(value) {
  if (!value) return []
  if (Array.isArray(value)) return value
  if (typeof value.length === "number" && value.length >= 0) {
    var out = []
    for (var i = 0; i < value.length; i++) out.push(value[i])
    return out
  }
  return []
}

function normalizeSlots(slotsPerMonitor) {
  var n = Math.floor(Number(slotsPerMonitor))
  return isFinite(n) && n >= 1 ? n : 10
}

function blockOf(id, slotsPerMonitor) {
  var num = Math.floor(Number(id))
  var slots = normalizeSlots(slotsPerMonitor)
  return isFinite(num) && num >= 1 ? Math.floor((num - 1) / slots) : 0
}

function slotOf(id, slotsPerMonitor) {
  var num = Math.floor(Number(id))
  var slots = normalizeSlots(slotsPerMonitor)
  return isFinite(num) && num >= 1 ? ((num - 1) % slots) + 1 : 0
}

function windowsForWorkspace(allWindows, workspaceId) {
  var wsId = Math.floor(Number(workspaceId))
  if (!isFinite(wsId) || wsId < 1) return []
  var list = toArray(allWindows)
  var matches = []
  for (var i = 0; i < list.length; i++) {
    var win = list[i]
    if (!win || !win.address) continue
    var onWorkspace = win.minimized === true
      ? Number(win.minimizedFrom) === wsId
      : Number(win.workspaceId) === wsId
    if (onWorkspace) matches.push(win)
  }

  matches.sort(function(a, b) {
    var actA = a.activated ? 0 : 1
    var actB = b.activated ? 0 : 1
    if (actA !== actB) return actA - actB

    var minA = a.minimized ? 1 : 0
    var minB = b.minimized ? 1 : 0
    if (minA !== minB) return minA - minB

    var histA = isFinite(Number(a.focusHistoryID)) ? Number(a.focusHistoryID) : 9999
    var histB = isFinite(Number(b.focusHistoryID)) ? Number(b.focusHistoryID) : 9999
    if (histA !== histB) return histA - histB

    var addrA = String(a.address || "")
    var addrB = String(b.address || "")
    if (addrA < addrB) return -1
    if (addrA > addrB) return 1
    return 0
  })

  return matches
}

function buildMonitorWorkspaces(allWorkspaces, allWindows, block, slotsPerMonitor, monitorName, activeWorkspaceId) {
  var slots = normalizeSlots(slotsPerMonitor)
  var blk = Math.max(0, Math.floor(Number(block) || 0))
  var activeId = Math.floor(Number(activeWorkspaceId) || -1)
  var mon = String(monitorName || "")
  var workspaces = toArray(allWorkspaces)
  var windows = toArray(allWindows)

  var windowsByWs = {}
  for (var i = 0; i < windows.length; i++) {
    var win = windows[i]
    if (!win || !win.address) continue
    var targetId = win.minimized === true ? Math.floor(Number(win.minimizedFrom)) : Math.floor(Number(win.workspaceId))
    if (!isFinite(targetId) || targetId < 1) continue
    if (!windowsByWs[targetId]) windowsByWs[targetId] = true
  }

  var wsMonitorMap = {}
  for (var m = 0; m < workspaces.length; m++) {
    var mws = workspaces[m]
    if (!mws) continue
    var mwsId = Math.floor(Number(mws.id))
    if (isFinite(mwsId) && mwsId >= 1 && mws.monitorName) {
      wsMonitorMap[mwsId] = String(mws.monitorName)
    }
  }

  var candidateSet = {}
  for (var j = 0; j < workspaces.length; j++) {
    var ws = workspaces[j]
    if (!ws) continue
    var wsId = Math.floor(Number(ws.id))
    if (!isFinite(wsId) || wsId < 1) continue
    var wsMon = String(ws.monitorName || "")
    var isOwnBlock = blockOf(wsId, slots) === blk && (!wsMon || !mon || wsMon === mon)
    var isGuestOnMonitor = blockOf(wsId, slots) !== blk && mon !== "" && wsMon === mon
    if (isOwnBlock || isGuestOnMonitor) candidateSet[wsId] = true
  }

  for (var idStr in windowsByWs) {
    var occupiedId = parseInt(idStr, 10)
    var assignedMon = wsMonitorMap[occupiedId] || ""
    if (blockOf(occupiedId, slots) === blk && (!assignedMon || !mon || assignedMon === mon)) {
      candidateSet[occupiedId] = true
    }
  }

  if (activeId >= 1) {
    var activeIsOwn = blockOf(activeId, slots) === blk
    var activeIsKnown = false
    for (var k = 0; k < workspaces.length; k++) {
      if (workspaces[k] && Number(workspaces[k].id) === activeId && String(workspaces[k].monitorName || "") === mon) {
        activeIsKnown = true
        break
      }
    }
    if (activeIsOwn || activeIsKnown) candidateSet[activeId] = true
  }

  var ownEntries = []
  var guestEntries = []
  for (var candKey in candidateSet) {
    var id = parseInt(candKey, 10)
    var wins = windowsForWorkspace(windows, id)
    var isActive = id === activeId
    if (wins.length === 0 && !isActive) continue
    var isGuest = blockOf(id, slots) !== blk
    var slot = slotOf(id, slots)
    var card = {
      id: id,
      slot: slot,
      label: String(slot),
      isGuest: isGuest,
      active: isActive,
      windowCount: wins.length,
      windows: wins
    }
    if (isGuest) guestEntries.push(card)
    else ownEntries.push(card)
  }

  ownEntries.sort(function(a, b) { return a.id - b.id })
  guestEntries.sort(function(a, b) { return a.id - b.id })
  var result = ownEntries.concat(guestEntries)

  if (result.length === 0) {
    var fallbackId = blk * slots + 1
    result.push({
      id: fallbackId,
      slot: 1,
      label: "1",
      isGuest: false,
      active: true,
      windowCount: 0,
      windows: []
    })
  }

  return result
}

function nextFreeWorkspaceId(allWorkspaces, allWindows, block, slotsPerMonitor, activeWorkspaceId) {
  var slots = normalizeSlots(slotsPerMonitor)
  var blk = Math.max(0, Math.floor(Number(block) || 0))
  var base = blk * slots
  var activeId = Math.floor(Number(activeWorkspaceId) || -1)
  var windows = toArray(allWindows)

  for (var s = 1; s <= slots; s++) {
    var candidateId = base + s
    if (candidateId === activeId) continue
    if (windowsForWorkspace(windows, candidateId).length === 0) return candidateId
  }
  return -1
}

function computeGridLayout(count, availWidth, availHeight, gap) {
  var n = Math.floor(Number(count) || 0)
  if (n <= 0) return { columns: 1, rows: 1, cellWidth: 0, cellHeight: 0 }

  var width = Math.max(1, Number(availWidth) || 0)
  var height = Math.max(1, Number(availHeight) || 0)
  var spacing = Math.max(0, Number(gap) || 0)

  var maxColumns = Math.min(n, 6)
  var targetAspect = 1.55
  var maxCardWidth = Math.max(1, Math.min(width * 0.62, 620))
  var maxCardHeight = Math.max(1, Math.min(height * 0.68, 440))
  var minCardWidth = Math.min(180, width)
  var minCardHeight = Math.min(130, height)

  var best = null
  var bestArea = -1

  for (var cols = 1; cols <= maxColumns; cols++) {
    var rows = Math.ceil(n / cols)
    var slotW = (width - spacing * (cols - 1)) / cols
    var slotH = (height - spacing * (rows - 1)) / rows
    if (slotW <= 0 || slotH <= 0) continue

    var cardW = Math.min(slotW, maxCardWidth)
    var cardH = Math.min(slotH, maxCardHeight)
    if (cardW / cardH > targetAspect) {
      cardW = cardH * targetAspect
    } else {
      cardH = cardW / targetAspect
    }

    cardW = Math.max(minCardWidth, Math.min(slotW, Math.min(maxCardWidth, cardW)))
    cardH = Math.max(minCardHeight, Math.min(slotH, Math.min(maxCardHeight, cardH)))

    var area = cardW * cardH
    if (area > bestArea) {
      bestArea = area
      best = {
        columns: cols,
        rows: rows,
        cellWidth: Math.floor(cardW),
        cellHeight: Math.floor(cardH)
      }
    }
  }

  return best || {
    columns: 1,
    rows: n,
    cellWidth: Math.floor(maxCardWidth),
    cellHeight: Math.floor(Math.min(maxCardHeight, height / n))
  }
}

function fitPreviewSize(winWidth, winHeight, maxWidth, maxHeight) {
  var boxW = Math.max(1, Number(maxWidth) || 0)
  var boxH = Math.max(1, Number(maxHeight) || 0)
  var srcW = Number(winWidth) || 0
  var srcH = Number(winHeight) || 0
  if (srcW <= 0 || srcH <= 0) {
    srcW = 16
    srcH = 10
  }
  var scale = Math.min(boxW / srcW, boxH / srcH)
  return {
    width: Math.max(1, Math.round(srcW * scale)),
    height: Math.max(1, Math.round(srcH * scale))
  }
}

function moveGridSelection(currentIndex, count, columns, direction) {
  var total = Math.floor(Number(count) || 0)
  if (total <= 0) return -1
  var cols = Math.max(1, Math.floor(Number(columns) || 1))
  var cur = Math.max(0, Math.min(total - 1, Math.floor(Number(currentIndex) || 0)))
  var dir = String(direction || "").toLowerCase()

  if (dir === "left") return cur > 0 ? cur - 1 : 0
  if (dir === "right") return cur < total - 1 ? cur + 1 : total - 1
  if (dir === "up") return cur - cols >= 0 ? cur - cols : cur
  if (dir === "down") {
    var row = Math.floor(cur / cols)
    var lastRow = Math.floor((total - 1) / cols)
    if (row >= lastRow) return cur
    return Math.min(total - 1, cur + cols)
  }
  return cur
}

function stepWorkspaceIndex(currentIndex, count, delta) {
  var total = Math.floor(Number(count) || 0)
  if (total <= 0) return -1
  var cur = Math.floor(Number(currentIndex) || 0)
  if (cur < 0 || cur >= total) cur = 0
  var step = Math.trunc(Number(delta) || 0)
  return ((cur + step) % total + total) % total
}

function hitTestDropTarget(pointerX, pointerY, targetRects) {
  var x = Number(pointerX)
  var y = Number(pointerY)
  if (!isFinite(x) || !isFinite(y)) return null
  var rects = toArray(targetRects)
  for (var i = 0; i < rects.length; i++) {
    var r = rects[i]
    if (!r) continue
    var rx = Number(r.x)
    var ry = Number(r.y)
    var rw = Number(r.width)
    var rh = Number(r.height)
    if (!(rw > 0 && rh > 0)) continue
    if (x >= rx && x <= rx + rw && y >= ry && y <= ry + rh) {
      return { id: r.id, kind: r.kind }
    }
  }
  return null
}

function computeWorkspaceCardWidth(monitorWidth, monitorHeight, stageHeight, paddingX, minCardWidth, maxCardWidth) {
  var monW = Number(monitorWidth) || 0
  var monH = Number(monitorHeight) || 0
  var stageH = Math.max(1, Number(stageHeight) || 66)
  var padX = Math.max(0, Number(paddingX) || 0)
  var minW = Math.max(1, Number(minCardWidth) || 168)
  var maxW = Math.max(minW, Number(maxCardWidth) || 220)
  var rawAspect = (monW > 0 && monH > 0) ? (monW / monH) : (16 / 10)
  var aspect = Math.max(1.55, Math.min(2.65, rawAspect))
  return Math.round(Math.max(minW, Math.min(maxW, stageH * aspect + padX)))
}

function buildMiniDesktopWindows(windows, monitorRect, stageWidth, stageHeight, maxLiveCount) {
  var stageW = Number(stageWidth) || 0
  var stageH = Number(stageHeight) || 0
  if (stageW <= 0 || stageH <= 0) return []

  var list = toArray(windows)
  var visible = []
  for (var i = 0; i < list.length; i++) {
    var win = list[i]
    if (!win || !win.address || win.minimized === true) continue
    visible.push(win)
  }
  if (visible.length === 0) return []

  // Sort bottom-to-top painting order: topmost window ends up last.
  visible.sort(function(a, b) {
    var actA = a.activated ? 1 : 0
    var actB = b.activated ? 1 : 0
    if (actA !== actB) return actA - actB

    var histA = isFinite(Number(a.focusHistoryID)) ? Number(a.focusHistoryID) : 9999
    var histB = isFinite(Number(b.focusHistoryID)) ? Number(b.focusHistoryID) : 9999
    if (histA !== histB) return histB - histA

    var areaA = Math.max(0, Number(a.width) || 0) * Math.max(0, Number(a.height) || 0)
    var areaB = Math.max(0, Number(b.width) || 0) * Math.max(0, Number(b.height) || 0)
    if (areaA !== areaB) return areaB - areaA

    var addrA = String(a.address || "")
    var addrB = String(b.address || "")
    if (addrA < addrB) return -1
    if (addrA > addrB) return 1
    return 0
  })

  var rect = monitorRect && typeof monitorRect === "object" ? monitorRect : {}
  var monX = Number(rect.x) || 0
  var monY = Number(rect.y) || 0
  var monW = Number(rect.width) > 0 ? Number(rect.width) : 1920
  var monH = Number(rect.height) > 0 ? Number(rect.height) : 1080
  var cap = maxLiveCount === undefined ? 8 : Math.max(0, Math.floor(Number(maxLiveCount) || 0))
  var minW = Math.min(10, stageW)
  var minH = Math.min(8, stageH)
  var liveStart = Math.max(0, visible.length - cap)

  var out = []
  for (var j = 0; j < visible.length; j++) {
    var item = visible[j]
    var winW = Number(item.width) || 0
    var winH = Number(item.height) || 0
    var winX = Number(item.x) || 0
    var winY = Number(item.y) || 0

    var x, y, w, h
    if (winW > 0 && winH > 0) {
      var relX = ((winX - monX) / monW) * stageW
      var relY = ((winY - monY) / monH) * stageH
      var relR = ((winX - monX + winW) / monW) * stageW
      var relB = ((winY - monY + winH) / monH) * stageH

      x = Math.max(0, Math.min(stageW - minW, Math.round(relX)))
      y = Math.max(0, Math.min(stageH - minH, Math.round(relY)))
      var clampedR = Math.min(stageW, Math.max(x + minW, Math.round(relR)))
      var clampedB = Math.min(stageH, Math.max(y + minH, Math.round(relB)))
      w = Math.max(minW, Math.min(stageW - x, clampedR - x))
      h = Math.max(minH, Math.min(stageH - y, clampedB - y))
    } else {
      w = Math.max(minW, Math.round(stageW * 0.56))
      h = Math.max(minH, Math.round(stageH * 0.64))
      x = Math.max(0, Math.round((stageW - w) / 2))
      y = Math.max(0, Math.round((stageH - h) / 2))
    }

    out.push({
      win: item,
      x: x,
      y: y,
      width: w,
      height: h,
      activated: Boolean(item.activated),
      useLiveCapture: j >= liveStart
    })
  }
  return out
}

function computeOverlayInsets(barPosition, barThickness, barVisible, hasFullscreen) {
  var thickness = Math.round(Number(barThickness) || 0)
  if (!barVisible || hasFullscreen === true || !(thickness > 0)) {
    return { top: 0, bottom: 0, left: 0, right: 0 }
  }
  var pos = String(barPosition || "top").toLowerCase()
  return {
    top: pos === "top" ? thickness : 0,
    bottom: pos === "bottom" ? thickness : 0,
    left: pos === "left" ? thickness : 0,
    right: pos === "right" ? thickness : 0
  }
}

if (typeof module !== "undefined") {
  module.exports = {
    blockOf: blockOf,
    slotOf: slotOf,
    windowsForWorkspace: windowsForWorkspace,
    buildMonitorWorkspaces: buildMonitorWorkspaces,
    nextFreeWorkspaceId: nextFreeWorkspaceId,
    computeGridLayout: computeGridLayout,
    fitPreviewSize: fitPreviewSize,
    moveGridSelection: moveGridSelection,
    stepWorkspaceIndex: stepWorkspaceIndex,
    hitTestDropTarget: hitTestDropTarget,
    computeWorkspaceCardWidth: computeWorkspaceCardWidth,
    buildMiniDesktopWindows: buildMiniDesktopWindows,
    computeOverlayInsets: computeOverlayInsets
  }
}
