// Pure cross-compositor detection, capability, IPC normalization, and command
// builder helpers. Shared directly by QML (`.import "CompositorAdapter.js"`)
// and Node unit tests.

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

function fileUrl(path) {
  var raw = String(path || "").trim()
  if (!raw) return ""
  if (raw.indexOf("file://") === 0 || raw.indexOf("image://") === 0) return raw
  if (raw.charAt(0) === "/") return "file://" + encodeURI(raw)
  return encodeURI(raw)
}

function toHexAddress(value) {
  if (value === undefined || value === null) return ""
  if (typeof value === "number") {
    if (!isFinite(value) || value < 0 || Math.floor(value) !== value) return ""
    return "0x" + value.toString(16).toLowerCase()
  }
  var s = String(value).trim()
  if (!s) return ""
  if (/^[0-9]+$/.test(s)) {
    var num = parseInt(s, 10)
    return isFinite(num) && num >= 0 ? ("0x" + num.toString(16).toLowerCase()) : ""
  }
  if (s.indexOf("0x") === 0 || s.indexOf("0X") === 0) {
    var hex = s.slice(2)
    return /^[0-9a-fA-F]+$/.test(hex) ? ("0x" + hex.toLowerCase()) : ""
  }
  if (/^[0-9a-fA-F]+$/.test(s)) {
    return "0x" + s.toLowerCase()
  }
  return ""
}

function normalizeBackendName(value) {
  var s = String(value === undefined || value === null ? "" : value).trim().toLowerCase()
  if (s === "hyprland" || s === "niri") return s
  if (s === "sway" || s === "i3") return "sway"
  if (s === "wayland" || s === "generic") return "wayland"
  return "auto"
}

function detectCompositor(env, preferred) {
  var pref = normalizeBackendName(preferred)
  if (pref !== "auto") return pref

  var e = env && typeof env === "object" ? env : {}
  var envOverride = normalizeBackendName(e.OMARCHY_TASKBAR_BACKEND)
  if (envOverride !== "auto") return envOverride

  if (String(e.HYPRLAND_INSTANCE_SIGNATURE || "").trim() !== "") return "hyprland"
  if (String(e.NIRI_SOCKET || "").trim() !== "") return "niri"
  if (String(e.SWAYSOCK || "").trim() !== "" || String(e.I3SOCK || "").trim() !== "") return "sway"
  return "wayland"
}

function backendQmlFile(backendName) {
  var norm = normalizeBackendName(backendName)
  if (norm === "hyprland") return "HyprlandBackend.qml"
  if (norm === "niri") return "NiriBackend.qml"
  if (norm === "sway") return "SwayBackend.qml"
  return "WaylandBackend.qml"
}

function defaultCapabilities(backendName) {
  var norm = normalizeBackendName(backendName)
  if (norm === "hyprland") {
    return {
      workspaces: true,
      multiMonitorBlocks: true,
      workspaceReorder: true,
      workspaceModes: true,
      minimize: true,
      aeroPeek: true,
      windowGeometry: true,
      moveToWorkspace: true
    }
  }
  if (norm === "niri") {
    return {
      workspaces: true,
      multiMonitorBlocks: false,
      workspaceReorder: true,
      workspaceModes: true,
      minimize: false,
      aeroPeek: false,
      windowGeometry: true,
      moveToWorkspace: true
    }
  }
  if (norm === "sway") {
    return {
      workspaces: true,
      multiMonitorBlocks: false,
      workspaceReorder: false,
      workspaceModes: false,
      minimize: true,
      aeroPeek: false,
      windowGeometry: true,
      moveToWorkspace: true
    }
  }
  return {
    workspaces: false,
    multiMonitorBlocks: false,
    workspaceReorder: false,
    workspaceModes: false,
    minimize: true,
    aeroPeek: false,
    windowGeometry: false,
    moveToWorkspace: false
  }
}

function matchWaylandToplevels(windows, toplevels) {
  var winList = toArray(windows)
  var tlList = toArray(toplevels)
  var result = new Array(winList.length)
  for (var init = 0; init < result.length; init++) result[init] = null

  var pool = []
  for (var i = 0; i < tlList.length; i++) {
    var tl = tlList[i]
    if (!tl || tl.parent) continue
    var appId = String(tl.appId || "").trim()
    if (!appId) continue
    pool.push({
      tl: tl,
      appLower: appId.toLowerCase(),
      title: String(tl.title || ""),
      activated: Boolean(tl.activated),
      used: false
    })
  }
  if (winList.length === 0 || pool.length === 0) return result

  // Pass 1: exact appId (case-insensitive) + title + activated state
  for (var w1 = 0; w1 < winList.length; w1++) {
    var win1 = winList[w1]
    if (!win1) continue
    var app1 = String(win1.appId || "").trim().toLowerCase()
    if (!app1) continue
    var title1 = String(win1.title || "")
    var act1 = Boolean(win1.activated)
    for (var p1 = 0; p1 < pool.length; p1++) {
      if (!pool[p1].used && pool[p1].appLower === app1 && pool[p1].title === title1 && pool[p1].activated === act1) {
        pool[p1].used = true
        result[w1] = pool[p1].tl
        break
      }
    }
  }

  // Pass 2: exact appId + title
  for (var w2 = 0; w2 < winList.length; w2++) {
    if (result[w2]) continue
    var win2 = winList[w2]
    if (!win2) continue
    var app2 = String(win2.appId || "").trim().toLowerCase()
    if (!app2) continue
    var title2 = String(win2.title || "")
    for (var p2 = 0; p2 < pool.length; p2++) {
      if (!pool[p2].used && pool[p2].appLower === app2 && pool[p2].title === title2) {
        pool[p2].used = true
        result[w2] = pool[p2].tl
        break
      }
    }
  }

  // Pass 3: appId FIFO
  for (var w3 = 0; w3 < winList.length; w3++) {
    if (result[w3]) continue
    var win3 = winList[w3]
    if (!win3) continue
    var app3 = String(win3.appId || "").trim().toLowerCase()
    if (!app3) continue
    for (var p3 = 0; p3 < pool.length; p3++) {
      if (!pool[p3].used && pool[p3].appLower === app3) {
        pool[p3].used = true
        result[w3] = pool[p3].tl
        break
      }
    }
  }

  return result
}

// ------------------------------------------------------------------------ Niri

function createNiriState() {
  return {
    workspaces: [],
    windows: [],
    focusedOutput: ""
  }
}

function reduceNiriEvent(state, eventObj) {
  var base = state && typeof state === "object" ? state : createNiriState()
  var nextWorkspaces = toArray(base.workspaces).slice()
  var nextWindows = toArray(base.windows).slice()
  var nextFocusedOutput = String(base.focusedOutput || "")

  if (!eventObj || typeof eventObj !== "object") {
    return { workspaces: nextWorkspaces, windows: nextWindows, focusedOutput: nextFocusedOutput }
  }

  if (eventObj.WorkspacesChanged && Array.isArray(eventObj.WorkspacesChanged.workspaces)) {
    nextWorkspaces = eventObj.WorkspacesChanged.workspaces.slice()
    for (var i = 0; i < nextWorkspaces.length; i++) {
      if (nextWorkspaces[i] && nextWorkspaces[i].is_focused && nextWorkspaces[i].output) {
        nextFocusedOutput = String(nextWorkspaces[i].output)
      }
    }
  } else if (eventObj.WorkspaceActivated) {
    var actEv = eventObj.WorkspaceActivated
    var targetId = Number(actEv.id)
    var targetOut = ""
    for (var a = 0; a < nextWorkspaces.length; a++) {
      if (nextWorkspaces[a] && Number(nextWorkspaces[a].id) === targetId) {
        targetOut = String(nextWorkspaces[a].output || "")
        break
      }
    }
    if (actEv.focused && targetOut) nextFocusedOutput = targetOut
    nextWorkspaces = nextWorkspaces.map(function(ws) {
      if (!ws) return ws
      var clone = Object.assign({}, ws)
      if (String(clone.output || "") === targetOut) {
        clone.is_active = Number(clone.id) === targetId
      }
      if (actEv.focused) {
        clone.is_focused = Number(clone.id) === targetId
      }
      return clone
    })
  } else if (eventObj.WorkspaceActiveWindowChanged) {
    var awEv = eventObj.WorkspaceActiveWindowChanged
    var wsIdAw = Number(awEv.workspace_id)
    nextWorkspaces = nextWorkspaces.map(function(ws) {
      if (!ws || Number(ws.id) !== wsIdAw) return ws
      var clone = Object.assign({}, ws)
      clone.active_window_id = awEv.active_window_id !== undefined ? awEv.active_window_id : null
      return clone
    })
  } else if (eventObj.WindowsChanged && Array.isArray(eventObj.WindowsChanged.windows)) {
    nextWindows = eventObj.WindowsChanged.windows.slice()
  } else if (eventObj.WindowOpenedOrChanged && eventObj.WindowOpenedOrChanged.window) {
    var openedWin = eventObj.WindowOpenedOrChanged.window
    var openId = Number(openedWin.id)
    var replaced = false
    nextWindows = nextWindows.map(function(win) {
      if (!win) return win
      if (Number(win.id) === openId) {
        replaced = true
        return openedWin
      }
      if (openedWin.is_focused && win.is_focused) {
        var unfocused = Object.assign({}, win)
        unfocused.is_focused = false
        return unfocused
      }
      return win
    })
    if (!replaced) nextWindows.push(openedWin)
  } else if (eventObj.WindowClosed) {
    var closedId = Number(eventObj.WindowClosed.id)
    nextWindows = nextWindows.filter(function(win) {
      return win && Number(win.id) !== closedId
    })
  } else if (eventObj.WindowFocusChanged) {
    var focusId = eventObj.WindowFocusChanged.id
    nextWindows = nextWindows.map(function(win) {
      if (!win) return win
      var clone = Object.assign({}, win)
      clone.is_focused = focusId !== null && focusId !== undefined && Number(win.id) === Number(focusId)
      return clone
    })
  }

  return {
    workspaces: nextWorkspaces,
    windows: nextWindows,
    focusedOutput: nextFocusedOutput
  }
}

function normalizeNiriData(niriWorkspaces, niriWindows, monitorName, toplevels, appResolverFn) {
  var rawWsList = toArray(niriWorkspaces)
  var rawWinList = toArray(niriWindows)
  var mon = String(monitorName || "")
  var slotsPerMonitor = 100

  var outputsSet = {}
  for (var o = 0; o < rawWsList.length; o++) {
    var wsOut = rawWsList[o] && rawWsList[o].output ? String(rawWsList[o].output) : "default"
    outputsSet[wsOut] = true
  }
  var outputs = Object.keys(outputsSet).sort()
  var blockByOutput = {}
  for (var ob = 0; ob < outputs.length; ob++) blockByOutput[outputs[ob]] = ob

  var workspaces = []
  var wsByNativeId = {}
  var nativeWsBySynthId = {}
  var modes = {}
  var activeWorkspaceId = -1
  var block = mon && blockByOutput[mon] !== undefined ? blockByOutput[mon] : 0

  for (var i = 0; i < rawWsList.length; i++) {
    var nws = rawWsList[i]
    if (!nws) continue
    var outName = String(nws.output || "default")
    var outBlk = blockByOutput[outName] !== undefined ? blockByOutput[outName] : 0
    var idx = Math.max(1, Math.floor(Number(nws.idx) || (i + 1)))
    var synthId = outBlk * slotsPerMonitor + idx
    var active = Boolean(nws.is_active)
    var wsName = String(nws.name || idx)

    if (mon && outName === mon && active) activeWorkspaceId = synthId
    else if (!mon && Boolean(nws.is_focused)) activeWorkspaceId = synthId

    var entry = {
      id: synthId,
      slot: idx,
      nativeId: Number(nws.id),
      idx: idx,
      name: wsName,
      monitorName: outName,
      active: active,
      focused: Boolean(nws.is_focused)
    }
    workspaces.push(entry)
    wsByNativeId[String(nws.id)] = entry
    nativeWsBySynthId[synthId] = entry
    modes[synthId] = "scrolling"
  }

  workspaces.sort(function(a, b) { return a.id - b.id })
  if (activeWorkspaceId < 1 && mon) {
    for (var fw = 0; fw < workspaces.length; fw++) {
      if (workspaces[fw].monitorName === mon) {
        activeWorkspaceId = workspaces[fw].id
        break
      }
    }
  }

  var preWindows = []
  for (var j = 0; j < rawWinList.length; j++) {
    var nw = rawWinList[j]
    if (!nw) continue
    var addr = toHexAddress(nw.id)
    if (!addr) continue
    var wsMeta = nw.workspace_id !== null && nw.workspace_id !== undefined
      ? wsByNativeId[String(nw.workspace_id)]
      : null
    var appId = String(nw.app_id || "")
    var resolved = typeof appResolverFn === "function" ? appResolverFn(appId) : null
    var key = resolved && resolved.key ? String(resolved.key) : appId
    var hasEntry = Boolean(resolved && resolved.hasEntry)
    var title = String(nw.title || (resolved && resolved.defaultName) || appId || "")
    var layout = nw.layout && typeof nw.layout === "object" ? nw.layout : {}
    var pos = toArray(layout.tile_pos_in_workspace_view)
    var tileSize = toArray(layout.tile_size)
    var winSize = toArray(layout.window_size)
    var w = (Number(tileSize[0]) > 0 ? Number(tileSize[0]) : Number(winSize[0])) || 0
    var h = (Number(tileSize[1]) > 0 ? Number(tileSize[1]) : Number(winSize[1])) || 0

    preWindows.push({
      key: key,
      hasEntry: hasEntry,
      appId: appId,
      title: title,
      address: addr,
      nativeId: Number(nw.id),
      workspaceId: wsMeta ? wsMeta.id : -1,
      workspaceName: wsMeta ? wsMeta.name : "",
      workspaceSlot: wsMeta ? wsMeta.slot : -1,
      minimized: false,
      minimizedFrom: -1,
      activated: Boolean(nw.is_focused),
      urgent: Boolean(nw.is_urgent),
      isFloating: Boolean(nw.is_floating),
      fullscreen: false,
      hasFloatingTag: false,
      hasTransparentTag: false,
      x: Number(pos[0]) || 0,
      y: Number(pos[1]) || 0,
      width: w,
      height: h,
      monitorId: -1,
      focusHistoryID: nw.is_focused ? 0 : (j + 1),
      tags: [],
      wayland: null
    })
  }

  var matched = matchWaylandToplevels(preWindows, toplevels)
  for (var m = 0; m < preWindows.length; m++) {
    preWindows[m].wayland = matched[m] || null
  }

  return {
    slotsPerMonitor: slotsPerMonitor,
    block: block,
    activeWorkspaceId: activeWorkspaceId,
    workspaces: workspaces,
    windows: preWindows,
    modes: modes,
    nativeWsBySynthId: nativeWsBySynthId
  }
}

function positiveIntOrZero(value) {
  var n = Number(value)
  return isFinite(n) && Math.floor(n) === n && n >= 1 ? n : 0
}

function buildNiriActionArgs(action, params) {
  var p = params && typeof params === "object" ? params : {}
  if (action === "focusWindow") {
    var fWinId = positiveIntOrZero(p.windowId)
    return fWinId ? ["niri", "msg", "action", "focus-window", "--id", String(fWinId)] : []
  }
  if (action === "closeWindow") {
    var cWinId = positiveIntOrZero(p.windowId)
    return cWinId ? ["niri", "msg", "action", "close-window", "--id", String(cWinId)] : []
  }
  if (action === "focusWorkspace") {
    var wsRef = positiveIntOrZero(p.workspaceIndex)
    return wsRef ? ["niri", "msg", "action", "focus-workspace", String(wsRef)] : []
  }
  if (action === "moveWindowToWorkspace") {
    var mWinId = positiveIntOrZero(p.windowId)
    var mTarget = positiveIntOrZero(p.targetIndex)
    if (!mWinId || !mTarget) return []
    return [
      "niri", "msg", "action", "move-window-to-workspace",
      "--window-id", String(mWinId),
      "--focus", p.follow === true ? "true" : "false",
      String(mTarget)
    ]
  }
  if (action === "reorderWorkspace") {
    var fromIdx = positiveIntOrZero(p.fromIndex)
    var toIdx = positiveIntOrZero(p.toIndex)
    if (!fromIdx || !toIdx) return []
    return [
      "niri", "msg", "action", "move-workspace-to-index",
      "--reference", String(fromIdx),
      String(toIdx)
    ]
  }
  return []
}

// ------------------------------------------------------------------ Sway / i3

function sanitizeSwayQuotedName(name) {
  var s = String(name === undefined || name === null ? "" : name).trim()
  if (!s) return ""
  if (/[\u0000-\u001f\u007f"\\;]/.test(s)) return ""
  return s
}

function collectSwayWorkspaceNums(node, state) {
  if (!node || typeof node !== "object") return
  if (node.type === "workspace" && String(node.name || "") !== "__i3_scratch") {
    var n = Number(node.num)
    if (isFinite(n) && Math.floor(n) === n && n >= 1 && n > state.maxNum) {
      state.maxNum = n
    }
  }
  var children = toArray(node.nodes).concat(toArray(node.floating_nodes))
  for (var i = 0; i < children.length; i++) collectSwayWorkspaceNums(children[i], state)
}

function isSwayViewNode(node) {
  if (!node || typeof node !== "object") return false
  if (node.type !== "con" && node.type !== "floating_con") return false
  if (node.app_id !== undefined && node.app_id !== null && String(node.app_id) !== "") return true
  if (node.window_properties && typeof node.window_properties === "object") return true
  var childCount = toArray(node.nodes).length + toArray(node.floating_nodes).length
  return childCount === 0 && Number(node.pid) > 0
}

function collectSwayViews(node, ctx, outWindows) {
  if (!node || typeof node !== "object") return
  if (isSwayViewNode(node)) {
    var conId = positiveIntOrZero(node.id)
    var addr = toHexAddress(conId)
    if (conId && addr) {
      var wp = node.window_properties && typeof node.window_properties === "object"
        ? node.window_properties
        : {}
      var appId = String(node.app_id || wp["class"] || wp.instance || "")
      var resolved = typeof ctx.appResolverFn === "function" ? ctx.appResolverFn(appId) : null
      var key = resolved && resolved.key ? String(resolved.key) : appId
      var hasEntry = Boolean(resolved && resolved.hasEntry)
      var rawTitle = String(node.name || wp.title || (resolved && resolved.defaultName) || appId || "")
      var rect = node.rect && typeof node.rect === "object" ? node.rect : {}
      var isMin = ctx.isScratchpad === true
      var minFrom = isMin
        ? (positiveIntOrZero(ctx.minimizedFromMap[String(conId)]) || positiveIntOrZero(ctx.minimizedFromMap[conId]) || ctx.activeWorkspaceId)
        : -1

      outWindows.push({
        key: key,
        hasEntry: hasEntry,
        appId: appId,
        title: rawTitle,
        address: addr,
        conId: conId,
        workspaceId: isMin ? -1 : ctx.workspaceId,
        workspaceName: isMin ? "__i3_scratch" : ctx.workspaceName,
        workspaceSlot: isMin ? -1 : ctx.workspaceSlot,
        minimized: isMin,
        minimizedFrom: minFrom >= 1 ? minFrom : -1,
        activated: Boolean(node.focused),
        urgent: Boolean(node.urgent),
        isFloating: ctx.inFloating || node.type === "floating_con",
        fullscreen: Number(node.fullscreen_mode || 0) > 0,
        hasFloatingTag: false,
        hasTransparentTag: false,
        x: Number(rect.x) || 0,
        y: Number(rect.y) || 0,
        width: Number(rect.width) || 0,
        height: Number(rect.height) || 0,
        monitorId: -1,
        focusHistoryID: node.focused ? 0 : (outWindows.length + 1),
        tags: [],
        wayland: null
      })
    }
    return
  }

  var tiled = toArray(node.nodes)
  for (var i = 0; i < tiled.length; i++) collectSwayViews(tiled[i], ctx, outWindows)

  var floating = toArray(node.floating_nodes)
  if (floating.length > 0) {
    var fctx = Object.assign({}, ctx, { inFloating: true })
    for (var j = 0; j < floating.length; j++) collectSwayViews(floating[j], fctx, outWindows)
  }
}

function swayContainerHasFocus(node) {
  if (!node || typeof node !== "object") return false
  if (node.focused === true) return true
  var children = toArray(node.nodes).concat(toArray(node.floating_nodes))
  for (var i = 0; i < children.length; i++) {
    if (swayContainerHasFocus(children[i])) return true
  }
  return false
}

function parseSwayTree(treeObj, monitorName, minimizedFromMap, toplevels, appResolverFn) {
  var targetMon = String(monitorName || "")
  var minMap = minimizedFromMap && typeof minimizedFromMap === "object" ? minimizedFromMap : {}
  var rootNodes = treeObj && typeof treeObj === "object" ? toArray(treeObj.nodes) : []

  var numState = { maxNum: 0 }
  collectSwayWorkspaceNums(treeObj, numState)
  var nextNamedId = Math.max(100, numState.maxNum + 1)

  var monitors = []
  var workspaces = []
  var wsRefById = {}
  var preWindows = []
  var scratchNodes = []
  var activeWorkspaceId = -1
  var focusedMonitorName = ""

  for (var o = 0; o < rootNodes.length; o++) {
    var outNode = rootNodes[o]
    if (!outNode || outNode.type !== "output") continue
    var outName = String(outNode.name || "")
    var rect = outNode.rect && typeof outNode.rect === "object" ? outNode.rect : {}

    if (outName === "__i3") {
      var i3Children = toArray(outNode.nodes)
      for (var s = 0; s < i3Children.length; s++) {
        if (i3Children[s] && i3Children[s].name === "__i3_scratch") {
          scratchNodes = toArray(i3Children[s].floating_nodes)
        }
      }
      continue
    }

    var outFocused = Boolean(outNode.focused) || swayContainerHasFocus(outNode)
    if (outFocused) focusedMonitorName = outName

    monitors.push({
      name: outName,
      x: Number(rect.x) || 0,
      y: Number(rect.y) || 0,
      width: Number(rect.width) || 0,
      height: Number(rect.height) || 0,
      scale: Number(outNode.scale) || 1,
      focused: outFocused
    })

    var wsNodes = toArray(outNode.nodes)
    for (var w = 0; w < wsNodes.length; w++) {
      var ws = wsNodes[w]
      if (!ws || ws.type !== "workspace") continue
      var wsNum = Number(ws.num)
      var wsName = String(ws.name || "")
      var wsId = isFinite(wsNum) && Math.floor(wsNum) === wsNum && wsNum >= 1 ? wsNum : nextNamedId++
      var isActiveOnOut = Boolean(ws.visible) ||
        (outNode.current_workspace !== undefined && String(outNode.current_workspace) === wsName) ||
        Boolean(ws.focused) ||
        swayContainerHasFocus(ws)

      if ((targetMon && outName === targetMon && isActiveOnOut) || (!targetMon && Boolean(ws.focused))) {
        activeWorkspaceId = wsId
      }

      var ref = ""
      if (isFinite(wsNum) && Math.floor(wsNum) === wsNum && wsNum >= 1) {
        ref = "number " + wsNum
      } else {
        var safeName = sanitizeSwayQuotedName(wsName)
        if (safeName) ref = "\"" + safeName + "\""
      }

      workspaces.push({
        id: wsId,
        slot: wsNum >= 1 ? wsNum : wsId,
        num: isFinite(wsNum) ? wsNum : -1,
        name: wsName || String(wsId),
        monitorName: outName,
        active: isActiveOnOut
      })
      wsRefById[wsId] = {
        num: isFinite(wsNum) ? wsNum : -1,
        name: wsName,
        ref: ref
      }

      collectSwayViews(ws, {
        isScratchpad: false,
        inFloating: false,
        workspaceId: wsId,
        workspaceName: wsName,
        workspaceSlot: wsNum >= 1 ? wsNum : wsId,
        activeWorkspaceId: activeWorkspaceId,
        minimizedFromMap: minMap,
        appResolverFn: appResolverFn
      }, preWindows)
    }
  }

  if (activeWorkspaceId < 1 && targetMon) {
    for (var fw = 0; fw < workspaces.length; fw++) {
      if (workspaces[fw].monitorName === targetMon) {
        activeWorkspaceId = workspaces[fw].id
        break
      }
    }
  }

  for (var sc = 0; sc < scratchNodes.length; sc++) {
    collectSwayViews(scratchNodes[sc], {
      isScratchpad: true,
      inFloating: true,
      workspaceId: -1,
      workspaceName: "__i3_scratch",
      workspaceSlot: -1,
      activeWorkspaceId: activeWorkspaceId,
      minimizedFromMap: minMap,
      appResolverFn: appResolverFn
    }, preWindows)
  }

  workspaces.sort(function(a, b) { return a.id - b.id })

  var matched = matchWaylandToplevels(preWindows, toplevels)
  for (var m = 0; m < preWindows.length; m++) {
    preWindows[m].wayland = matched[m] || null
  }

  return {
    activeWorkspaceId: activeWorkspaceId,
    focusedMonitorName: focusedMonitorName,
    monitors: monitors,
    workspaces: workspaces,
    windows: preWindows,
    wsRefById: wsRefById
  }
}

function buildSwayDispatch(action, params) {
  var p = params && typeof params === "object" ? params : {}
  if (action === "focusWindow") {
    var fId = positiveIntOrZero(p.conId)
    if (!fId) return ""
    return p.minimized === true
      ? ("[con_id=" + fId + "] scratchpad show; [con_id=" + fId + "] focus")
      : ("[con_id=" + fId + "] focus")
  }
  if (action === "minimizeWindow") {
    var mId = positiveIntOrZero(p.conId)
    return mId ? ("[con_id=" + mId + "] move scratchpad") : ""
  }
  if (action === "closeWindow") {
    var cId = positiveIntOrZero(p.conId)
    return cId ? ("[con_id=" + cId + "] kill") : ""
  }
  if (action === "focusWorkspace") {
    var wsNum = positiveIntOrZero(p.workspaceNum)
    if (wsNum) return "workspace number " + wsNum
    var safeWs = sanitizeSwayQuotedName(p.workspaceName)
    return safeWs ? ("workspace \"" + safeWs + "\"") : ""
  }
  if (action === "moveWindowToWorkspace") {
    var mvId = positiveIntOrZero(p.conId)
    if (!mvId) return ""
    var targetRef = ""
    var targetNum = positiveIntOrZero(p.workspaceNum)
    if (targetNum) {
      targetRef = "number " + targetNum
    } else {
      var safeTarget = sanitizeSwayQuotedName(p.workspaceName)
      if (safeTarget) targetRef = "\"" + safeTarget + "\""
    }
    if (!targetRef) return ""
    var cmd = "[con_id=" + mvId + "] move container to workspace " + targetRef
    if (p.follow === true) cmd += "; workspace " + targetRef
    return cmd
  }
  return ""
}

if (typeof module !== "undefined") {
  module.exports = {
    toArray: toArray,
    fileUrl: fileUrl,
    toHexAddress: toHexAddress,
    normalizeBackendName: normalizeBackendName,
    detectCompositor: detectCompositor,
    backendQmlFile: backendQmlFile,
    defaultCapabilities: defaultCapabilities,
    matchWaylandToplevels: matchWaylandToplevels,
    createNiriState: createNiriState,
    reduceNiriEvent: reduceNiriEvent,
    normalizeNiriData: normalizeNiriData,
    buildNiriActionArgs: buildNiriActionArgs,
    parseSwayTree: parseSwayTree,
    buildSwayDispatch: buildSwayDispatch
  }
}
