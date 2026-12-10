import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../backends"
import "../models/TaskbarModel.js" as TaskbarModel

// Unified Omarchy bar widget ("apps" strip and "taskview" toggle launcher)
// powered by CompositorBackend.
BarWidget {
  id: root

  readonly property string role: String(setting("role", "apps"))
  readonly property string preferredBackend: String(setting("backend", "auto") || "auto")
  readonly property bool isTaskViewRole: role === "taskview"
  readonly property bool taskViewOpen: isTaskViewRole && root.bar && root.bar.shell
    && typeof root.bar.shell.isPluginOpen === "function"
    ? root.bar.shell.isPluginOpen("gabenavarro.taskbar") === true
    : false
  readonly property int configuredIconSize: Math.max(14, Math.min(28, Number(setting("iconSize", 19)) || 19))
  readonly property int effectiveIconSize: Math.min(configuredIconSize, Math.max(14, barSize - 8))
  readonly property int slotWidth: vertical ? barSize : Math.max(effectiveIconSize + Style.space(12), Style.space(30))
  readonly property int slotHeight: vertical ? Math.max(effectiveIconSize + Style.space(10), Style.space(28)) : barSize
  readonly property int slotSpacing: Style.space(2)
  readonly property int hoverDelayMs: Math.max(60, Number(setting("hoverDelayMs", 240)) || 240)
  readonly property bool showHoverPreviews: setting("showHoverPreviews", true) !== false
  readonly property bool isolateWorkspaces: setting("isolateWorkspaces", true) !== false
  readonly property bool enableAeroPeek: setting("enableAeroPeek", true) !== false

  readonly property string configPath: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/omarchy/taskbar.json"
  readonly property var defaultPinnedIds: [
    "org.gnome.Nautilus",
    "firefox",
    "chromium",
    "com.mitchellh.ghostty",
    "omacalc",
    "omawrite",
    "YouTube"
  ]

  property var pinnedKeys: defaultPinnedIds.slice()
  property string configAccentMode: ""
  property string configCustomAccentColor: ""
  property var configWorkspaceNames: ({})
  property var launches: ({})
  readonly property int launchTimeoutMs: 10000

  readonly property string effectiveAccentMode: {
    var overrideMode = String(setting("accentMode", "") || "").trim()
    if (overrideMode !== "") return TaskbarModel.normalizeAccentMode(overrideMode)
    if (configAccentMode !== "") return TaskbarModel.normalizeAccentMode(configAccentMode)
    return "wallpaper"
  }

  readonly property string effectiveCustomColorHex: {
    var overrideHex = String(setting("customAccentColor", "") || "").trim()
    if (TaskbarModel.isValidHexColor(overrideHex)) return overrideHex
    return TaskbarModel.isValidHexColor(configCustomAccentColor) ? configCustomAccentColor : ""
  }

  WallpaperAccent {
    id: wallpaperAccent
    fallbackColor: Commons.Color.accent
  }

  readonly property color effectiveAccentColor: {
    if (effectiveAccentMode === "neutral") return Commons.Color.foreground
    if (effectiveAccentMode === "theme") return Commons.Color.accent
    if (effectiveAccentMode === "custom") {
      return TaskbarModel.isValidHexColor(effectiveCustomColorHex)
        ? Qt.color(effectiveCustomColorHex)
        : wallpaperAccent.extractedColor
    }
    return wallpaperAccent.extractedColor
  }

  function loadConfig(rawText) {
    var text = String(rawText || "").trim()
    if (!text) {
      root.pinnedKeys = root.defaultPinnedIds.slice()
      root.configAccentMode = ""
      root.configCustomAccentColor = ""
      root.configWorkspaceNames = ({})
      return
    }
    try {
      var parsed = JSON.parse(text)
      if (parsed && typeof parsed === "object") {
        root.pinnedKeys = Array.isArray(parsed.pinned)
          ? TaskbarModel.normalizePinnedIds(parsed.pinned)
          : root.defaultPinnedIds.slice()
        root.configAccentMode = parsed.accentMode
          ? TaskbarModel.normalizeAccentMode(parsed.accentMode)
          : ""
        root.configCustomAccentColor = TaskbarModel.isValidHexColor(parsed.customAccentColor)
          ? String(parsed.customAccentColor).trim()
          : ""
        root.configWorkspaceNames = TaskbarModel.normalizeWorkspaceNames(parsed.workspaceNames)
        return
      }
    } catch (e) {
      console.warn("gabenavarro.taskbar: invalid taskbar.json, using defaults:", e)
    }
    root.pinnedKeys = root.defaultPinnedIds.slice()
    root.configAccentMode = ""
    root.configCustomAccentColor = ""
    root.configWorkspaceNames = ({})
  }

  function saveConfig(nextPins, nextAccentMode, nextCustomHex) {
    var normalized = TaskbarModel.normalizePinnedIds(nextPins)
    var mode = nextAccentMode !== undefined ? nextAccentMode : root.configAccentMode
    var customHex = nextCustomHex !== undefined ? nextCustomHex : root.configCustomAccentColor
    root.pinnedKeys = normalized
    root.configAccentMode = mode
    root.configCustomAccentColor = customHex
    configFile.setText(TaskbarModel.serializeTaskbarConfig(normalized, mode, customHex, root.configWorkspaceNames))
  }

  function savePins(nextPins) {
    saveConfig(nextPins, undefined, undefined)
  }

  function setAccentMode(mode) {
    var normalized = TaskbarModel.normalizeAccentMode(mode)
    if (normalized === "wallpaper") wallpaperAccent.refresh(true)
    saveConfig(root.pinnedKeys, normalized, undefined)
  }

  FileView {
    id: configFile
    path: root.configPath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.loadConfig(text())
    onLoadFailed: root.loadConfig("")
    onFileChanged: reload()
  }

  CompositorBackend {
    id: backend
    screen: root.QsWindow.window ? root.QsWindow.window.screen : null
    captureBaseOpacity: !root.isTaskViewRole
    preferredBackend: root.preferredBackend
  }

  function toggleTaskView() {
    closeHoverPreview(false)
    closeContextMenu()
    if (root.bar) root.bar.hideTooltip(taskViewButton)
    if (root.bar && root.bar.shell && typeof root.bar.shell.toggle === "function") {
      root.bar.shell.toggle("gabenavarro.taskbar", "")
    } else {
      Util.execArgv(["omarchy-shell", "shell", "toggle", "gabenavarro.taskbar"])
    }
  }

  readonly property var installedPinnedKeys: {
    var _rev = (DesktopEntries.applications.values || []).length
    return root.pinnedKeys.filter(function(id) {
      return !!backend.entryById(id)
    })
  }

  readonly property var items: TaskbarModel.buildTaskbarItems(
    installedPinnedKeys,
    backend.rawWindows,
    backend.activeWorkspaceId,
    root.isolateWorkspaces
  )

  readonly property var itemsByKey: {
    var map = {}
    for (var i = 0; i < root.items.length; i++) map[root.items[i].key] = root.items[i]
    return map
  }

  function itemForKey(key) {
    return root.itemsByKey[key] || null
  }

  // Keep slot delegates stable across window open/close updates so hovered
  // slots and anchors do not tear down under the pointer.
  ListModel { id: slotModel }

  onItemsChanged: syncSlotModel()
  onIsTaskViewRoleChanged: syncSlotModel()
  Component.onCompleted: syncSlotModel()

  function syncSlotModel() {
    if (root.isTaskViewRole) {
      if (slotModel.count > 0) slotModel.clear()
      return
    }
    var keys = root.items.map(function(item) { return item.key })
    for (var i = 0; i < keys.length; i++) {
      if (i < slotModel.count && slotModel.get(i).key === keys[i]) continue
      var found = -1
      for (var j = i + 1; j < slotModel.count; j++) {
        if (slotModel.get(j).key === keys[i]) { found = j; break }
      }
      if (found >= 0) slotModel.move(found, i, 1)
      else slotModel.insert(i, { key: keys[i] })
    }
    if (slotModel.count > keys.length) {
      slotModel.remove(keys.length, slotModel.count - keys.length)
    }
    settleLaunches()
  }

  function isLaunching(key) {
    return root.launches[key] !== undefined
  }

  function settleLaunches() {
    var next = {}
    var changed = false
    var now = Date.now()
    for (var key in root.launches) {
      var launch = root.launches[key]
      var item = root.itemsByKey[key]
      var count = item ? item.windows.length : 0
      if (count > launch.windows || now - launch.at > root.launchTimeoutMs) changed = true
      else next[key] = launch
    }
    if (changed) root.launches = next
  }

  Timer {
    interval: 1000
    repeat: true
    running: Object.keys(root.launches).length > 0
    onTriggered: root.settleLaunches()
  }

  function hideTaskViewIfOpen() {
    if (root.bar && root.bar.shell
        && typeof root.bar.shell.isPluginOpen === "function"
        && typeof root.bar.shell.hide === "function"
        && root.bar.shell.isPluginOpen("gabenavarro.taskbar")) {
      root.bar.shell.hide("gabenavarro.taskbar")
    }
  }

  function launchApp(key) {
    var entry = backend.entryById(key)
    if (!entry) return
    var item = itemForKey(key)
    var next = Object.assign({}, root.launches)
    next[key] = { at: Date.now(), windows: item ? item.windows.length : 0 }
    root.launches = next
    backend.launchEntry(entry)
  }

  function activateItem(item, anchorSlot) {
    if (!item) return
    hideTaskViewIfOpen()
    if (item.windows.length === 0) {
      closeHoverPreview(false)
      launchApp(item.key)
      return
    }
    if (item.windows.length === 1) {
      closeHoverPreview(false)
      var onlyWin = item.windows[0]
      if (onlyWin.activated && !onlyWin.minimized) {
        // On floating workspaces (when supported by backend), clicking the focused
        // icon minimizes it; on tiled workspaces, keep focus to avoid unexpected tile reflows.
        if (backend.activeWorkspaceFloating && backend.capabilities.minimize !== false) {
          backend.minimizeWindow(onlyWin, backend.activeWorkspaceId)
        }
        return
      }
      backend.focusWindow(onlyWin, backend.activeWorkspaceId)
      return
    }
    // Multiple windows on this workspace: toggle the live preview dropdown so
    // the user can inspect, Aero-Peek, and pick the exact window.
    if (hoverShown && hoverPinnedByClick && hoverKey === item.key) {
      closeHoverPreview(false)
      return
    }
    closeContextMenu()
    if (root.bar && anchorSlot) root.bar.hideTooltip(anchorSlot)
    hoverOpenTimer.stop()
    hoverCloseTimer.stop()
    wallpaperAccent.refresh(false)
    hoverKey = item.key
    hoverAnchor = anchorSlot || hoverAnchor
    hoverPinnedByClick = true
    hoverShown = true
  }

  // Hover preview & context menu state
  property string hoverKey: ""
  property Item hoverAnchor: null
  property bool hoverShown: false
  property bool hoverPinnedByClick: false

  property string menuKey: ""
  property Item menuAnchor: null
  property bool menuShown: false

  readonly property var hoverItem: hoverKey ? itemForKey(hoverKey) : null
  readonly property var menuItem: menuKey ? itemForKey(menuKey) : null

  onHoverItemChanged: {
    if (hoverShown && (!hoverItem || hoverItem.windows.length === 0)) {
      closeHoverPreview(false)
    }
  }

  onMenuItemChanged: {
    if (menuShown && !menuItem) closeContextMenu()
  }

  function closeHoverPreview(commitPeek) {
    hoverOpenTimer.stop()
    hoverCloseTimer.stop()
    hoverPinnedByClick = false
    hoverShown = false
    hoverKey = ""
    hoverAnchor = null
    backend.endPeek(commitPeek === true)
  }

  function closeContextMenu() {
    menuShown = false
    menuKey = ""
    menuAnchor = null
  }

  function scheduleHoverPreview(key, anchor) {
    if (!root.showHoverPreviews || root.menuShown || root.hoverPinnedByClick) return
    var item = itemForKey(key)
    if (!item || item.windows.length === 0) {
      hoverOpenTimer.stop()
      if (hoverShown) hoverCloseTimer.restart()
      return
    }
    hoverCloseTimer.stop()
    wallpaperAccent.refresh(false)
    hoverKey = key
    hoverAnchor = anchor
    if (hoverShown) {
      // Instant zero-delay switch when moving across running icons.
      hoverOpenTimer.stop()
    } else {
      hoverOpenTimer.restart()
    }
  }

  function scheduleHoverClose() {
    if (root.hoverPinnedByClick) return
    hoverOpenTimer.stop()
    if (hoverShown) hoverCloseTimer.restart()
    else {
      hoverKey = ""
      hoverAnchor = null
    }
  }

  function openContextMenu(key, anchor) {
    hideTaskViewIfOpen()
    closeHoverPreview(false)
    if (root.bar) root.bar.hideTooltip(anchor)
    if (menuShown && menuKey === key) {
      closeContextMenu()
      return
    }
    wallpaperAccent.refresh(false)
    menuKey = key
    menuAnchor = anchor
    menuShown = true
  }

  Timer {
    id: hoverOpenTimer
    interval: root.hoverDelayMs
    repeat: false
    onTriggered: {
      if (!root.menuShown && !root.hoverPinnedByClick && root.hoverItem && root.hoverItem.windows.length > 0 && root.hoverAnchor) {
        if (root.bar) root.bar.hideTooltip(root.hoverAnchor)
        root.hoverShown = true
      }
    }
  }

  Timer {
    id: hoverCloseTimer
    interval: 160
    repeat: false
    onTriggered: {
      if (!root.hoverPinnedByClick && !hoverPreview.hovered) root.closeHoverPreview(false)
    }
  }

  QtObject {
    id: hoverOwner
    function close() { root.closeHoverPreview(false) }
  }

  QtObject {
    id: menuOwner
    function close() { root.closeContextMenu() }
  }

  HoverPreview {
    id: hoverPreview
    bar: root.bar
    owner: hoverOwner
    fallbackAnchor: root
    targetAnchor: root.hoverAnchor
    item: root.hoverItem
    backend: backend
    accentColor: root.effectiveAccentColor
    pinnedByClick: root.hoverPinnedByClick
    shown: root.hoverShown && !root.menuShown
    onHoveredChanged: {
      if (root.hoverPinnedByClick) return
      if (hovered) hoverCloseTimer.stop()
      else if (root.hoverShown) hoverCloseTimer.restart()
    }
    onWindowPeekChanged: function(win) {
      if (!root.enableAeroPeek || backend.capabilities.aeroPeek !== true) return
      if (win) backend.startPeek(win)
      else backend.endPeek(false)
    }
    onWindowSelected: function(win) {
      root.closeHoverPreview(true)
      backend.focusWindow(win, backend.activeWorkspaceId)
    }
    onWindowCloseRequested: function(win) {
      backend.endPeek(false)
      backend.closeWindow(win)
    }
    onDismissed: root.closeHoverPreview(false)
  }

  PeekOverlay {
    targetScreen: root.windowScreen
    monitor: backend.monitor
    peekWindow: (!root.isTaskViewRole && root.enableAeroPeek && backend.capabilities.aeroPeek === true) ? backend.peekWindow : null
    accentColor: root.effectiveAccentColor
    activeWorkspaceId: backend.activeWorkspaceId
  }

  ContextMenu {
    id: contextMenu
    bar: root.bar
    owner: menuOwner
    fallbackAnchor: root
    targetAnchor: root.menuAnchor
    item: root.menuItem
    appName: root.menuItem ? backend.nameForKey(root.menuItem.key) : ""
    hasEntry: !!root.menuItem && !!backend.entryById(root.menuItem.key)
    canMinimize: backend.capabilities.minimize !== false
    canMoveLeft: !!root.menuItem && root.pinnedKeys.indexOf(root.menuItem.key) > 0
    canMoveRight: !!root.menuItem && root.pinnedKeys.indexOf(root.menuItem.key) >= 0
      && root.pinnedKeys.indexOf(root.menuItem.key) < root.pinnedKeys.length - 1
    workspaceSlots: backend.workspaceSlots
    activeWorkspaceId: backend.activeWorkspaceId
    accentColor: root.effectiveAccentColor
    accentMode: root.effectiveAccentMode
    shown: root.menuShown
    onDismissed: root.closeContextMenu()
    onAccentModeSelected: function(mode) {
      root.setAccentMode(mode)
      root.closeContextMenu()
    }
    onNewWindowRequested: {
      var key = root.menuItem ? root.menuItem.key : ""
      root.closeContextMenu()
      if (key) root.launchApp(key)
    }
    onTogglePinRequested: {
      var item = root.menuItem
      root.closeContextMenu()
      if (!item) return
      root.savePins(item.pinned
        ? TaskbarModel.unpinApp(root.pinnedKeys, item.key)
        : TaskbarModel.pinApp(root.pinnedKeys, item.key))
    }
    onMovePinRequested: function(delta) {
      var key = root.menuItem ? root.menuItem.key : ""
      root.closeContextMenu()
      if (key) root.savePins(TaskbarModel.movePin(root.pinnedKeys, key, delta))
    }
    onMinimizeOrRestoreRequested: {
      var item = root.menuItem
      root.closeContextMenu()
      if (!item || item.windows.length === 0) return
      if (item.activeCount === 0) {
        backend.focusWindow(item.windows[0], backend.activeWorkspaceId)
      } else {
        var target = null
        for (var i = 0; i < item.windows.length; i++) {
          if (item.windows[i].activated && !item.windows[i].minimized) { target = item.windows[i]; break }
          if (!target && !item.windows[i].minimized) target = item.windows[i]
        }
        if (target) backend.minimizeWindow(target, backend.activeWorkspaceId)
      }
    }
    onMoveToWorkspaceRequested: function(wsId) {
      var item = root.menuItem
      root.closeContextMenu()
      if (!item || item.windows.length === 0) return
      var target = item.windows[0]
      for (var i = 0; i < item.windows.length; i++) {
        if (item.windows[i].activated) { target = item.windows[i]; break }
      }
      backend.moveWindowToWorkspace(target, wsId, false)
    }
    onFocusOtherWindowRequested: function(win) {
      root.closeContextMenu()
      backend.focusWindow(win, win ? win.workspaceId : backend.activeWorkspaceId)
    }
    onCloseAllRequested: {
      var wins = root.menuItem ? root.menuItem.windows.slice() : []
      root.closeContextMenu()
      for (var i = 0; i < wins.length; i++) backend.closeWindow(wins[i])
    }
  }

  readonly property var windowScreen: root.QsWindow.window ? root.QsWindow.window.screen : null
  readonly property int maxStripWidth: windowScreen
    ? Math.max(Style.space(220), Math.round(windowScreen.width * 0.45))
    : Style.space(640)
  readonly property int maxStripHeight: windowScreen
    ? Math.max(Style.space(220), Math.round(windowScreen.height * 0.45))
    : Style.space(520)

  visible: root.isTaskViewRole ? true : (slotModel.count > 0)
  implicitWidth: root.isTaskViewRole
    ? (vertical ? barSize : Math.max(Style.space(28), barSize))
    : (vertical ? barSize : Math.min(maxStripWidth, stripFlow.implicitWidth))
  implicitHeight: root.isTaskViewRole
    ? (vertical ? Math.max(Style.space(28), barSize) : barSize)
    : (vertical ? Math.min(maxStripHeight, stripFlow.implicitHeight) : barSize)

  Item {
    id: taskViewButton
    visible: root.isTaskViewRole
    anchors.fill: parent

    readonly property bool buttonHovered: taskViewHover.hovered
    readonly property real pressScale: (heldButtons & Qt.LeftButton) ? 0.9 : 1.0
    readonly property color iconTint: (root.taskViewOpen || buttonHovered)
      ? root.effectiveAccentColor
      : (root.bar ? root.bar.barForeground : Commons.Color.foreground)

    // Required Bar.qml clickTarget contract
    property bool interactive: true
    property bool pressable: true
    property bool concealed: false
    property int heldButtons: Qt.NoButton
    property var registeredBar: null
    // Bar.qml only shows a tooltip while its target reports tooltipHovered
    property bool tooltipHovered: false

    function syncClickRegistration() {
      if (registeredBar && registeredBar.unregisterClickTarget) {
        registeredBar.unregisterClickTarget(taskViewButton)
      }
      registeredBar = root.isTaskViewRole ? root.bar : null
      if (registeredBar && registeredBar.registerClickTarget) {
        registeredBar.registerClickTarget(taskViewButton)
      }
    }

    function triggerPress(button) {
      if (!root.isTaskViewRole) return
      if (root.bar) root.bar.hideTooltip(taskViewButton)
      if (button === Qt.LeftButton) {
        root.toggleTaskView()
      }
    }

    onVisibleChanged: {
      if (!visible) {
        tooltipHovered = false
        if (root.bar) root.bar.hideTooltip(taskViewButton)
      }
      syncClickRegistration()
    }
    Component.onCompleted: syncClickRegistration()
    Component.onDestruction: {
      if (root.bar) root.bar.hideTooltip(taskViewButton)
      if (registeredBar && registeredBar.unregisterClickTarget) {
        registeredBar.unregisterClickTarget(taskViewButton)
      }
    }

    Connections {
      target: root
      function onBarChanged() { taskViewButton.syncClickRegistration() }
      function onIsTaskViewRoleChanged() { taskViewButton.syncClickRegistration() }
    }

    Rectangle {
      anchors.fill: parent
      anchors.margins: Style.space(2)
      radius: Math.max(2, Style.cornerRadius)
      color: root.taskViewOpen
        ? Util.alpha(root.effectiveAccentColor, 0.18)
        : (taskViewButton.buttonHovered ? Util.alpha(root.effectiveAccentColor, 0.12) : "transparent")
      Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    }

    // Geometric Windows 10-inspired Task View icon (three desktop panes + timeline stem)
    Item {
      anchors.centerIn: parent
      width: Style.space(16)
      height: Style.space(14)
      scale: taskViewButton.pressScale

      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(140)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }

      Rectangle {
        width: Style.space(8)
        height: Style.space(6)
        x: 0
        y: 0
        radius: 1.5
        color: root.taskViewOpen ? Util.alpha(taskViewButton.iconTint, 0.35) : "transparent"
        border.width: 1.4
        border.color: taskViewButton.iconTint
      }

      Rectangle {
        width: Style.space(5)
        height: Style.space(6)
        x: Style.space(11)
        y: 0
        radius: 1.5
        color: "transparent"
        border.width: 1.4
        border.color: Util.alpha(taskViewButton.iconTint, 0.8)
      }

      Rectangle {
        width: Style.space(11)
        height: Style.space(5)
        x: Style.space(2)
        y: Style.space(9)
        radius: 1.5
        color: "transparent"
        border.width: 1.4
        border.color: Util.alpha(taskViewButton.iconTint, 0.85)
      }
    }

    Rectangle {
      visible: root.taskViewOpen
      anchors.bottom: root.vertical ? undefined : parent.bottom
      anchors.bottomMargin: root.vertical ? 0 : 1
      anchors.horizontalCenter: root.vertical ? undefined : parent.horizontalCenter
      anchors.left: root.vertical ? parent.left : undefined
      anchors.leftMargin: root.vertical ? 1 : 0
      anchors.verticalCenter: root.vertical ? parent.verticalCenter : undefined
      width: root.vertical ? 2 : Math.round(parent.width * 0.6)
      height: root.vertical ? Math.round(parent.height * 0.6) : 2
      radius: 1
      color: root.effectiveAccentColor
    }

    HoverHandler {
      id: taskViewHover
      onHoveredChanged: {
        taskViewButton.tooltipHovered = hovered
        if (!root.bar) return
        if (hovered) root.bar.showTooltip(taskViewButton, TaskbarModel.sanitizeTooltipText("Task View (Super+Tab)"))
        else root.bar.hideTooltip(taskViewButton)
      }
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.NoButton
      cursorShape: Qt.PointingHandCursor
    }
  }

  Flickable {
    id: stripFlick
    visible: !root.isTaskViewRole
    anchors.fill: parent
    contentWidth: stripFlow.implicitWidth
    contentHeight: stripFlow.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    interactive: root.vertical ? (contentHeight > height) : (contentWidth > width)

    WheelHandler {
      acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
      enabled: root.vertical ? (stripFlick.contentHeight > stripFlick.height) : (stripFlick.contentWidth > stripFlick.width)
      onWheel: function(event) {
        var delta = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x
        if (root.vertical) {
          stripFlick.contentY = Util.clamp(stripFlick.contentY - delta * 0.4, 0, Math.max(0, stripFlick.contentHeight - stripFlick.height))
        } else {
          stripFlick.contentX = Util.clamp(stripFlick.contentX - delta * 0.4, 0, Math.max(0, stripFlick.contentWidth - stripFlick.width))
        }
      }
    }

    Flow {
      id: stripFlow
      flow: root.vertical ? Flow.TopToBottom : Flow.LeftToRight
      spacing: root.slotSpacing

      Repeater {
        id: slotRepeater
        model: slotModel

        delegate: TaskbarSlot {}
      }
    }
  }

  component TaskbarSlot: Item {
    id: slot

    required property string key
    required property int index

    readonly property var item: root.itemForKey(key)
    readonly property string appName: backend.nameForKey(key)
    readonly property int winCount: item ? item.windows.length : 0
    readonly property int activeCount: item ? item.activeCount : 0
    readonly property int minimizedCount: item ? item.minimizedCount : 0
    readonly property bool isFocused: !!item && item.focused
    readonly property bool isUrgent: !!item && item.urgent
    readonly property bool isRunning: winCount > 0
    readonly property bool isLaunching: root.isLaunching(key)
    readonly property bool slotHovered: slotHover.hovered

    // Required Bar.qml clickTarget contract so Bar.qml's overlay MouseArea
    // routes left-clicks and tactile press feedback cleanly without losing
    // widget drag-reordering.
    property bool interactive: true
    property bool pressable: true
    property bool concealed: false
    property int heldButtons: Qt.NoButton
    property var registeredBar: null
    property real launchPulse: 1
    // Bar.qml only shows a tooltip while its target reports tooltipHovered
    property bool tooltipHovered: false

    function syncClickRegistration() {
      if (registeredBar && registeredBar.unregisterClickTarget) registeredBar.unregisterClickTarget(slot)
      registeredBar = root.bar
      if (registeredBar && registeredBar.registerClickTarget) registeredBar.registerClickTarget(slot)
    }

    function triggerPress(button) {
      if (root.bar) root.bar.hideTooltip(slot)
      if (button === Qt.LeftButton) {
        root.closeContextMenu()
        root.activateItem(slot.item, slot)
      }
    }

    onVisibleChanged: {
      if (!visible) {
        tooltipHovered = false
        if (root.bar) root.bar.hideTooltip(slot)
      }
    }
    Component.onCompleted: syncClickRegistration()
    Component.onDestruction: {
      if (root.bar) root.bar.hideTooltip(slot)
      if (registeredBar && registeredBar.unregisterClickTarget) registeredBar.unregisterClickTarget(slot)
    }

    Connections {
      target: root
      function onBarChanged() { slot.syncClickRegistration() }
    }

    width: root.slotWidth
    height: root.slotHeight

    readonly property real pressScale: ((slot.heldButtons | slotMouse.pressedButtons) & (Qt.LeftButton | Qt.MiddleButton)) ? 0.9 : 1

    // Subtle Windows 10-inspired tile highlight behind focused/hovered slots
    Rectangle {
      anchors.fill: parent
      anchors.margins: Style.space(2)
      radius: Math.max(2, Style.cornerRadius)
      color: slot.isFocused
        ? Util.alpha(root.effectiveAccentColor, 0.16)
        : (slot.slotHovered ? Util.alpha(root.effectiveAccentColor, 0.10) : "transparent")
      Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    }

    // App icon
    Image {
      id: iconImg
      anchors.centerIn: parent
      anchors.verticalCenterOffset: !root.vertical && slot.isRunning ? -1 : 0
      width: root.effectiveIconSize
      height: root.effectiveIconSize
      sourceSize: Qt.size(root.effectiveIconSize * 2, root.effectiveIconSize * 2)
      source: backend.iconForKey(slot.key)
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      smooth: true
      mipmap: true
      opacity: slot.isLaunching ? slot.launchPulse : (slot.isRunning ? (slot.activeCount === 0 ? 0.65 : 1.0) : 0.78)
      scale: slot.pressScale * (slot.slotHovered && !slot.isFocused ? 1.06 : 1.0)

      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(140)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }
      Behavior on opacity { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
    }

    SequentialAnimation {
      running: slot.isLaunching && !Style.reduceMotion
      loops: Animation.Infinite
      onRunningChanged: if (!running) slot.launchPulse = 1
      NumberAnimation { target: slot; property: "launchPulse"; from: 1; to: 0.45; duration: Style.duration(480); easing.type: Easing.InOutSine }
      NumberAnimation { target: slot; property: "launchPulse"; to: 1; duration: Style.duration(480); easing.type: Easing.InOutSine }
    }

    // Windows 10-style edge indicator bar:
    // - Focused: wide accent bar
    // - Multiple windows: dual/wider segmented bar
    // - Single running unfocused: short centered bar
    // - Minimized only: hollow pill outline
    Item {
      visible: slot.isRunning
      anchors.bottom: root.vertical ? undefined : parent.bottom
      anchors.bottomMargin: root.vertical ? 0 : 1
      anchors.horizontalCenter: root.vertical ? undefined : parent.horizontalCenter
      anchors.left: root.vertical ? parent.left : undefined
      anchors.leftMargin: root.vertical ? 1 : 0
      anchors.verticalCenter: root.vertical ? parent.verticalCenter : undefined
      width: root.vertical ? 2 : (slot.isFocused ? Math.round(parent.width * 0.68) : (slot.winCount > 1 ? Style.space(14) : Style.space(8)))
      height: root.vertical ? (slot.isFocused ? Math.round(parent.height * 0.68) : (slot.winCount > 1 ? Style.space(14) : Style.space(8))) : 2

      Behavior on width { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
      Behavior on height { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }

      Rectangle {
        anchors.fill: parent
        visible: slot.activeCount > 0 && slot.winCount === 1
        radius: 1
        color: slot.isUrgent
          ? Commons.Color.urgent
          : (slot.isFocused ? root.effectiveAccentColor : Util.alpha(root.bar ? root.bar.barForeground : Commons.Color.foreground, 0.7))
      }

      // Multi-window split underline
      Row {
        anchors.centerIn: parent
        visible: !root.vertical && slot.activeCount > 0 && slot.winCount > 1
        spacing: 2

        Rectangle {
          width: Math.max(4, Math.round((parent.parent.width - 2) * 0.65))
          height: 2
          radius: 1
          color: slot.isUrgent ? Commons.Color.urgent : (slot.isFocused ? root.effectiveAccentColor : Util.alpha(root.bar ? root.bar.barForeground : Commons.Color.foreground, 0.8))
        }
        Rectangle {
          width: Math.max(3, Math.round((parent.parent.width - 2) * 0.35))
          height: 2
          radius: 1
          color: Util.alpha(slot.isFocused ? root.effectiveAccentColor : (root.bar ? root.bar.barForeground : Commons.Color.foreground), 0.55)
        }
      }

      Column {
        anchors.centerIn: parent
        visible: root.vertical && slot.activeCount > 0 && slot.winCount > 1
        spacing: 2

        Rectangle {
          width: 2
          height: Math.max(4, Math.round((parent.parent.height - 2) * 0.65))
          radius: 1
          color: slot.isUrgent ? Commons.Color.urgent : (slot.isFocused ? root.effectiveAccentColor : Util.alpha(root.bar ? root.bar.barForeground : Commons.Color.foreground, 0.8))
        }
        Rectangle {
          width: 2
          height: Math.max(3, Math.round((parent.parent.height - 2) * 0.35))
          radius: 1
          color: Util.alpha(slot.isFocused ? root.effectiveAccentColor : (root.bar ? root.bar.barForeground : Commons.Color.foreground), 0.55)
        }
      }

      // Minimized indicator: subtle hollow outline
      Rectangle {
        anchors.fill: parent
        visible: slot.activeCount === 0 && slot.minimizedCount > 0
        radius: 1
        color: "transparent"
        border.width: 1
        border.color: Util.alpha(root.bar ? root.bar.barForeground : Commons.Color.foreground, 0.55)
      }
    }

    HoverHandler {
      id: slotHover
      onHoveredChanged: {
        slot.tooltipHovered = hovered
        if (hovered) {
          if (slot.isRunning && root.showHoverPreviews) {
            root.scheduleHoverPreview(slot.key, slot)
          } else if (root.bar) {
            root.bar.showTooltip(slot, TaskbarModel.sanitizeTooltipText(slot.appName || slot.key))
          }
        } else {
          if (root.bar) root.bar.hideTooltip(slot)
          if (root.hoverKey === slot.key) root.scheduleHoverClose()
        }
      }
    }

    // Right-click (context menu) and middle-click (launch new window).
    // Left-clicks pass through Bar.qml's overlay modulePointer to triggerPress().
    MouseArea {
      id: slotMouse
      anchors.fill: parent
      acceptedButtons: Qt.RightButton | Qt.MiddleButton
      cursorShape: Qt.PointingHandCursor
      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton) {
          root.openContextMenu(slot.key, slot)
        } else if (mouse.button === Qt.MiddleButton) {
          root.hideTaskViewIfOpen()
          root.closeHoverPreview(false)
          root.closeContextMenu()
          root.launchApp(slot.key)
        }
      }
    }
  }
}
