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

    var fsA = a.fullscreen ? 1 : 0
    var fsB = b.fullscreen ? 1 : 0
    if (fsA !== fsB) return fsA - fsB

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

function partitionAspectRows(weights, numRows) {
  var n = weights.length
  if (numRows <= 1 || n <= 1) {
    var single = []
    for (var s = 0; s < n; s++) single.push(s)
    return n > 0 ? [single] : []
  }
  if (numRows >= n) {
    var each = []
    for (var k = 0; k < n; k++) each.push([k])
    return each
  }

  var prefix = [0]
  for (var i = 0; i < n; i++) prefix.push(prefix[i] + weights[i])

  // DP minimizing the maximum row weight across `numRows` non-empty partitions.
  var inf = 1e12
  var dp = []
  var split = []
  for (var r = 0; r <= numRows; r++) {
    dp.push(new Array(n + 1).fill(inf))
    split.push(new Array(n + 1).fill(0))
  }
  for (var end = 1; end <= n; end++) dp[1][end] = prefix[end]

  for (var rows = 2; rows <= numRows; rows++) {
    for (var j = rows; j <= n; j++) {
      for (var prev = rows - 1; prev < j; prev++) {
        var rowWeight = prefix[j] - prefix[prev]
        var worst = Math.max(dp[rows - 1][prev], rowWeight)
        if (worst < dp[rows][j]) {
          dp[rows][j] = worst
          split[rows][j] = prev
        }
      }
    }
  }

  var out = new Array(numRows)
  var cursor = n
  for (var rowIdx = numRows; rowIdx >= 1; rowIdx--) {
    var startIdx = rowIdx === 1 ? 0 : split[rowIdx][cursor]
    var slice = []
    for (var idx = startIdx; idx < cursor; idx++) slice.push(idx)
    out[rowIdx - 1] = slice
    cursor = startIdx
  }
  return out
}

function computeMasonryLayout(windows, availWidth, availHeight, gap, headerHeight, padX, padY) {
  var list = toArray(windows)
  var n = list.length
  if (n === 0) return { cards: [], totalWidth: 0, totalHeight: 0, rowCount: 0 }

  var availW = Math.max(160, Number(availWidth) || 0)
  var availH = Math.max(140, Number(availHeight) || 0)
  var spacing = Math.max(0, Number(gap) || 0)
  var chromeX = Math.max(0, headerHeight === undefined ? 16 : (Number(padX) || 0))
  var chromeY = Math.max(0, Number(headerHeight) || 32) + Math.max(0, Number(padY) || 16)

  var aspects = []
  var weights = []
  for (var i = 0; i < n; i++) {
    var win = list[i] || {}
    var w = Number(win.width) || 0
    var h = Number(win.height) || 0
    var rawAspect = (w > 0 && h > 0) ? (w / h) : 1.6
    var clamped = Math.max(0.45, Math.min(3.8, rawAspect))
    aspects.push(clamped)
    weights.push(clamped + 0.1)
  }

  var maxRows = Math.min(n, 4)
  var bestCandidate = null
  var bestScore = -1

  for (var numRows = 1; numRows <= maxRows; numRows++) {
    var rows = partitionAspectRows(weights, numRows)
    var rowCount = rows.length
    var maxHFromHeight = (availH - spacing * (rowCount - 1) - rowCount * chromeY) / rowCount
    if (rowCount === 1) {
      maxHFromHeight = Math.min(maxHFromHeight, Math.max(64, availH * 0.78 - chromeY))
    }

    var maxHFromWidth = maxHFromHeight
    for (var r = 0; r < rowCount; r++) {
      var row = rows[r]
      var aspSum = 0
      for (var c = 0; c < row.length; c++) aspSum += aspects[row[c]]
      var rowAvailW = availW - spacing * (row.length - 1) - row.length * chromeX
      var candidateH = rowAvailW > 0 && aspSum > 0 ? (rowAvailW / aspSum) : 48
      if (candidateH < maxHFromWidth) maxHFromWidth = candidateH
    }

    var previewH = Math.max(48, Math.floor(Math.min(maxHFromHeight, maxHFromWidth)))
    var totalArea = 0
    for (var idx = 0; idx < n; idx++) {
      var pw = Math.max(64, Math.round(previewH * aspects[idx]))
      totalArea += pw * previewH
    }

    if (!bestCandidate || totalArea > bestScore * 1.015) {
      bestScore = totalArea
      bestCandidate = { rows: rows, previewH: previewH }
    }
  }

  var chosenRows = bestCandidate.rows
  var chosenPreviewH = bestCandidate.previewH
  var rowHeight = Math.min(availH, chosenPreviewH + chromeY)
  var totalHeight = chosenRows.length * rowHeight + spacing * (chosenRows.length - 1)
  var startY = Math.max(0, Math.round((availH - totalHeight) / 2))

  var cards = []
  var maxRowWidth = 0

  for (var rIdx = 0; rIdx < chosenRows.length; rIdx++) {
    var rowIndices = chosenRows[rIdx]
    var rowCards = []
    var rowWidth = 0
    for (var cIdx = 0; cIdx < rowIndices.length; cIdx++) {
      var winIdx = rowIndices[cIdx]
      var previewW = Math.max(64, Math.round(chosenPreviewH * aspects[winIdx]))
      var cardW = Math.min(availW, previewW + chromeX)
      var finalPreviewW = Math.max(1, cardW - chromeX)
      rowCards.push({
        winIdx: winIdx,
        cardW: cardW,
        previewW: finalPreviewW
      })
      rowWidth += cardW
    }
    rowWidth += spacing * (rowIndices.length - 1)

    // Scale row proportionally if rounding pushed total width past availW
    if (rowWidth > availW && rowIndices.length > 0) {
      var excess = rowWidth - availW
      for (var shrinkIdx = 0; shrinkIdx < rowCards.length && excess > 0; shrinkIdx++) {
        var take = Math.min(excess, Math.max(0, rowCards[shrinkIdx].cardW - 64))
        rowCards[shrinkIdx].cardW -= take
        rowCards[shrinkIdx].previewW = Math.max(1, rowCards[shrinkIdx].cardW - chromeX)
        excess -= take
      }
      rowWidth = 0
      for (var rw = 0; rw < rowCards.length; rw++) rowWidth += rowCards[rw].cardW
      rowWidth += spacing * (rowIndices.length - 1)
    }

    if (rowWidth > maxRowWidth) maxRowWidth = rowWidth
    var cursorX = Math.max(0, Math.round((availW - rowWidth) / 2))
    var rowY = startY + rIdx * (rowHeight + spacing)

    for (var col = 0; col < rowCards.length; col++) {
      var meta = rowCards[col]
      cards.push({
        win: list[meta.winIdx],
        index: meta.winIdx,
        row: rIdx,
        col: col,
        x: cursorX,
        y: rowY,
        width: meta.cardW,
        height: rowHeight,
        previewWidth: meta.previewW,
        previewHeight: Math.max(1, rowHeight - chromeY)
      })
      cursorX += meta.cardW + spacing
    }
  }

  return {
    cards: cards,
    totalWidth: maxRowWidth,
    totalHeight: totalHeight,
    rowCount: chosenRows.length
  }
}

function moveSpatialSelection(cards, currentIndex, direction) {
  var list = toArray(cards)
  var total = list.length
  if (total <= 0) return -1
  var cur = Math.max(0, Math.min(total - 1, Math.floor(Number(currentIndex) || 0)))
  var dir = String(direction || "").toLowerCase()

  if (dir === "left") return cur > 0 ? cur - 1 : 0
  if (dir === "right") return cur < total - 1 ? cur + 1 : total - 1
  if (dir !== "up" && dir !== "down") return cur

  var currentCard = list[cur]
  if (!currentCard) return cur
  var targetRow = Number(currentCard.row) + (dir === "up" ? -1 : 1)
  var curCenterX = Number(currentCard.x) + Number(currentCard.width) / 2

  var bestIndex = cur
  var bestDist = 1e12
  for (var i = 0; i < total; i++) {
    var candidate = list[i]
    if (!candidate || Number(candidate.row) !== targetRow) continue
    var candCenterX = Number(candidate.x) + Number(candidate.width) / 2
    var dist = Math.abs(candCenterX - curCenterX)
    if (dist < bestDist) {
      bestDist = dist
      bestIndex = i
    }
  }
  return bestIndex
}

function computeHoverScale(cardWidth, cardHeight, maxOverhangPx, maxScale) {
  var w = Number(cardWidth) || 0
  var h = Number(cardHeight) || 0
  var maxDim = Math.max(w, h)
  var cap = maxScale === undefined ? 1.015 : Math.max(1.0, Number(maxScale) || 1.0)
  if (!(maxDim > 0) || cap <= 1.0) return 1.0
  var overhang = maxOverhangPx === undefined ? 6 : Math.max(0, Number(maxOverhangPx) || 0)
  if (overhang <= 0) return 1.0
  return Math.min(cap, 1.0 + (2.0 * overhang) / maxDim)
}

function cleanInlineLabel(value, maxLen) {
  var limit = typeof maxLen === "number" && maxLen > 0 ? Math.floor(maxLen) : 24
  var cleaned = String(value === undefined || value === null ? "" : value)
    .replace(/[\u0000-\u001f\u007f]/g, " ")
    .replace(/\s+/g, " ")
    .trim()
  if (cleaned.length <= limit) return cleaned
  return cleaned.slice(0, Math.max(1, limit - 1)).replace(/\s+$/, "") + "\u2026"
}

function formatWorkspaceTitle(slot, customName, isGuest) {
  var slotLabel = String(slot)
  var name = cleanInlineLabel(customName, 24)
  if (name !== "") {
    return slotLabel + " \u00b7 " + name + (isGuest ? " (ext)" : "")
  }
  return isGuest ? ("Workspace " + slotLabel + " (ext)") : ("Workspace " + slotLabel)
}

function computeWorkspaceReorderPlan(orderedIds, fromIndex, toIndex) {
  var raw = toArray(orderedIds)
  var ids = []
  for (var i = 0; i < raw.length; i++) {
    var num = Math.floor(Number(raw[i]))
    if (isFinite(num) && num >= 1 && ids.indexOf(num) === -1) ids.push(num)
  }
  var len = ids.length
  if (len < 2) return { changed: false, newOrder: ids.slice(), mapping: {}, pairs: [] }

  var from = Math.max(0, Math.min(len - 1, Math.floor(Number(fromIndex))))
  var to = Math.max(0, Math.min(len - 1, Math.floor(Number(toIndex))))
  if (!isFinite(from) || !isFinite(to) || from === to) {
    return { changed: false, newOrder: ids.slice(), mapping: {}, pairs: [] }
  }

  var targetSlots = ids.slice().sort(function(a, b) { return a - b })
  var movedOrder = ids.slice()
  var dragged = movedOrder.splice(from, 1)[0]
  movedOrder.splice(to, 0, dragged)

  var mapping = {}
  var pairs = []
  for (var j = 0; j < len; j++) {
    var oldId = movedOrder[j]
    var newId = targetSlots[j]
    mapping[oldId] = newId
    if (oldId !== newId) {
      pairs.push(oldId + ":" + newId)
    }
  }

  return {
    changed: pairs.length > 0,
    newOrder: targetSlots,
    mapping: mapping,
    pairs: pairs
  }
}

function hitTestWorkspaceReorderIndex(pointerX, cardRects, fromIndex) {
  var rects = toArray(cardRects)
  if (rects.length === 0) return null
  var x = Number(pointerX)
  if (!isFinite(x)) return null

  var from = Math.max(0, Math.min(rects.length - 1, Math.floor(Number(fromIndex) || 0)))
  var targetIndex = 0

  if (x <= Number(rects[0].x) + Number(rects[0].width) / 2) {
    targetIndex = 0
  } else if (x >= Number(rects[rects.length - 1].x) + Number(rects[rects.length - 1].width) / 2) {
    targetIndex = rects.length - 1
  } else {
    var bestDist = 1e12
    for (var i = 0; i < rects.length; i++) {
      var mid = Number(rects[i].x) + Number(rects[i].width) / 2
      var dist = Math.abs(x - mid)
      if (dist < bestDist) {
        bestDist = dist
        targetIndex = i
      }
    }
  }

  var targetRect = rects[targetIndex]
  var indicatorX
  if (targetIndex > from) {
    indicatorX = Number(targetRect.x) + Number(targetRect.width) + 4
  } else if (targetIndex < from) {
    indicatorX = Number(targetRect.x) - 4
  } else {
    indicatorX = Number(targetRect.x) + Number(targetRect.width) / 2
  }

  return {
    targetIndex: targetIndex,
    indicatorX: Math.round(indicatorX)
  }
}

function remapWorkspaceNames(workspaceNames, mapping) {
  var next = {}
  var source = workspaceNames && typeof workspaceNames === "object" ? workspaceNames : {}
  var map = mapping && typeof mapping === "object" ? mapping : {}

  for (var key in source) {
    if (!Object.prototype.hasOwnProperty.call(source, key)) continue
    var cleanKey = String(key || "").trim()
    if (!/^[1-9][0-9]*$/.test(cleanKey)) continue
    var cleanVal = cleanInlineLabel(source[key], 24)
    if (cleanVal === "") continue
    var destKey = map[cleanKey] !== undefined ? String(map[cleanKey]) : cleanKey
    if (/^[1-9][0-9]*$/.test(destKey)) {
      next[destKey] = cleanVal
    }
  }
  return next
}

function safeSnapshotFilename(address) {
  var value = String(address || "").trim()
  if (value && value.indexOf("0x") !== 0) value = "0x" + value
  if (!/^0x[0-9a-fA-F]+$/.test(value)) return ""
  return value.toLowerCase() + ".jpg"
}

function pruneSnapshotCache(cacheMap, liveAddresses, maxEntries) {
  var source = cacheMap && typeof cacheMap === "object" ? cacheMap : {}
  var liveList = toArray(liveAddresses)
  var liveSet = {}
  for (var i = 0; i < liveList.length; i++) {
    var addr = String(liveList[i] || "").trim().toLowerCase()
    if (addr) liveSet[addr] = true
  }

  var limit = maxEntries === undefined ? 24 : Math.max(0, Math.floor(Number(maxEntries) || 0))
  var alive = []
  var removed = []

  for (var key in source) {
    if (!Object.prototype.hasOwnProperty.call(source, key)) continue
    var normKey = String(key || "").trim().toLowerCase()
    var entry = source[key]
    if (!entry) continue
    if (!liveSet[normKey]) {
      if (entry.filename) removed.push(entry.filename)
      continue
    }
    alive.push({
      key: key,
      entry: entry,
      capturedAt: Number(entry.capturedAt) || 0
    })
  }

  alive.sort(function(a, b) { return a.capturedAt - b.capturedAt })
  while (alive.length > limit) {
    var evicted = alive.shift()
    if (evicted && evicted.entry && evicted.entry.filename) {
      removed.push(evicted.entry.filename)
    }
  }

  var kept = {}
  for (var j = 0; j < alive.length; j++) {
    kept[alive[j].key] = alive[j].entry
  }

  return { kept: kept, removed: removed }
}

if (typeof module !== "undefined") {
  module.exports = {
    toArray: toArray,
    blockOf: blockOf,
    slotOf: slotOf,
    windowsForWorkspace: windowsForWorkspace,
    buildMonitorWorkspaces: buildMonitorWorkspaces,
    nextFreeWorkspaceId: nextFreeWorkspaceId,
    computeGridLayout: computeGridLayout,
    computeMasonryLayout: computeMasonryLayout,
    fitPreviewSize: fitPreviewSize,
    moveGridSelection: moveGridSelection,
    moveSpatialSelection: moveSpatialSelection,
    computeHoverScale: computeHoverScale,
    stepWorkspaceIndex: stepWorkspaceIndex,
    hitTestDropTarget: hitTestDropTarget,
    computeWorkspaceCardWidth: computeWorkspaceCardWidth,
    buildMiniDesktopWindows: buildMiniDesktopWindows,
    computeOverlayInsets: computeOverlayInsets,
    formatWorkspaceTitle: formatWorkspaceTitle,
    computeWorkspaceReorderPlan: computeWorkspaceReorderPlan,
    hitTestWorkspaceReorderIndex: hitTestWorkspaceReorderIndex,
    remapWorkspaceNames: remapWorkspaceNames,
    safeSnapshotFilename: safeSnapshotFilename,
    pruneSnapshotCache: pruneSnapshotCache
  }
}
