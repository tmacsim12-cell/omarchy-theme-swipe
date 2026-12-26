pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

// Service plugin for the Omarchy theme-swipe daemon.
//
// The daemon writes its pull state to $XDG_RUNTIME_DIR/omarchy-theme-swipe/
// state.json and the palette/wallpaper metadata of the playlist themes to
// themes.json. While a gesture is active this service renders an elastic
// bulge of the candidate theme's wallpaper out of the active screen edge,
// driven by a small spring so it stretches with resistance, follows the
// cursor and bounces back when released. The theme itself is applied by the
// daemon on release.
Item {
  id: root
  property var shell: null
  property var manifest: null

  readonly property string pluginDir: decodeURIComponent(String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "").replace(/\/$/, ""))
  readonly property string runtimeDir: (Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000") + "/omarchy-theme-swipe"
  readonly property string statePath: runtimeDir + "/state.json"
  readonly property string themesPath: runtimeDir + "/themes.json"

  // Live pull/animation state consumed by MonitorSwipe.
  property string phase: "idle" // idle | pull | settle
  property string side: "left"
  property string monitorName: ""
  property real cursorY: 0.5
  property real reach: 0
  property real velocity: 0
  property real targetReach: 14
  property real springK: 420
  property real springC: 24
  property string themeSlug: ""
  property var themes: ({})

  readonly property var themeMeta: root.themeSlug && root.themes[root.themeSlug] ? root.themes[root.themeSlug] : null
  readonly property string imageUrl: {
    var meta = root.themeMeta
    if (meta && typeof meta.image === "string" && meta.image.length > 0) return "file://" + meta.image
    return ""
  }
  readonly property color col1: root.pickColor(["accent"], "#89b4fa")
  readonly property color col2: root.pickColor(["blue", "bright_blue", "cyan", "bright_cyan", "teal"], "#74c7ec")
  readonly property color col3: root.pickColor(["magenta", "bright_magenta", "red", "bright_red"], "#cba6f7")

  function clampNum(v, lo, hi, fallback) {
    var n = Number(v)
    if (!isFinite(n)) return fallback
    return Math.max(lo, Math.min(hi, n))
  }

  function pickColor(keys, fallback) {
    var meta = root.themeMeta
    if (meta && meta.colors) {
      for (var i = 0; i < keys.length; i++) {
        var value = meta.colors[keys[i]]
        if (typeof value === "string" && value.length === 7 && value.charAt(0) === "#") return value
      }
    }
    return fallback
  }

  // ------------------------------------------------------------- file input
  // Synchronous reader + change watcher, following the same pattern as the
  // shell's own WatchedFile: reload the watcher first, then read the path.
  property FileView stateReader: FileView {
    id: stateReader
    path: root.statePath
    printErrors: false
    preload: false
    blockAllReads: true
  }
  property FileView stateWatcher: FileView {
    id: stateWatcher
    path: root.statePath
    watchChanges: true
    printErrors: false
    preload: false
    onFileChanged: {
      stateWatcher.reload()
      root.pollState()
    }
  }
  property FileView themesReader: FileView {
    id: themesReader
    path: root.themesPath
    printErrors: false
    preload: false
    blockAllReads: true
  }
  property FileView themesWatcher: FileView {
    id: themesWatcher
    path: root.themesPath
    watchChanges: true
    printErrors: false
    preload: false
    onFileChanged: {
      themesWatcher.reload()
      root.reloadThemes()
    }
  }

  function reloadThemes() {
    try {
      themesReader.reload()
      var doc = JSON.parse(themesReader.text())
      if (doc && doc.themes && typeof doc.themes === "object") root.themes = doc.themes
    } catch (error) { /* missing metadata is normal before the first gesture */ }
  }

  function pollState() {
    var raw = ""
    try {
      stateReader.reload()
      raw = stateReader.text()
    } catch (error) { return }
    if (!raw) return
    var state = null
    try { state = JSON.parse(raw) } catch (error) { return }
    if (!state || state.v !== 1) return
    if (state.active === true) {
      if (root.phase !== "pull") root.beginPull(state)
      else root.updatePull(state)
    } else if (root.phase === "pull") {
      root.endPull(state)
    }
  }

  // ---------------------------------------------------------- gesture/spring
  function beginPull(state) {
    root.reloadThemes()
    root.phase = "pull"
    root.side = state.side === "right" ? "right" : "left"
    root.monitorName = typeof state.monitor === "string" ? state.monitor : ""
    root.cursorY = root.clampNum(state.y, 0, 1, 0.5)
    var slug = String(state.preview || state.theme || "")
    if (slug) root.themeSlug = slug
    root.springK = 420
    root.springC = 24
    root.velocity = 0
    root.reach = root.clampNum(state.reach, 0, 400, 14)
    root.targetReach = root.reach
  }

  function updatePull(state) {
    root.side = state.side === "right" ? "right" : "left"
    if (typeof state.monitor === "string") root.monitorName = state.monitor
    root.cursorY = root.clampNum(state.y, 0, 1, root.cursorY)
    root.targetReach = root.clampNum(state.reach, 0, 400, root.targetReach)
    var slug = String(state.preview || state.theme || "")
    if (slug && slug !== root.themeSlug) root.themeSlug = slug
  }

  function endPull(state) {
    var released = state.phase === "release"
    root.targetReach = 0
    if (released) {
      // Underdamped: snaps back to the edge and rebounds once or twice.
      root.springK = 300
      root.springC = 10.5
      var slug = String(state.theme || state.preview || root.themeSlug)
      if (slug) root.themeSlug = slug
    } else {
      // Cancelled: retracts smoothly, keeping the candidate preview on the way out.
      root.springK = 340
      root.springC = 36
    }
    root.phase = "settle"
  }

  function stepSpring(dt) {
    var substeps = 2
    var h = dt / substeps
    for (var i = 0; i < substeps; i++) {
      var accel = root.springK * (root.targetReach - root.reach) - root.springC * root.velocity
      root.velocity += accel * h
      root.reach += root.velocity * h
    }
    if (root.reach < -160) root.reach = -160
    if (root.reach > 600) root.reach = 600
  }

  function tick() {
    root.pollState()
    if (root.phase === "pull" || root.phase === "settle") {
      root.stepSpring(1 / 60)
      // Once the spring has settled at the edge (including any bounce), sleep.
      if (root.phase === "settle" && Math.abs(root.reach) < 0.3 && Math.abs(root.velocity) < 2.5) {
        root.reach = 0
        root.velocity = 0
        root.phase = "idle"
      }
    }
  }

  Timer {
    interval: root.phase === "idle" ? 50 : 16
    repeat: true
    running: true
    onTriggered: root.tick()
  }

  Component.onCompleted: {
    root.reloadThemes()
    root.pollState()
  }

  Variants {
    model: Quickshell.screens
    MonitorSwipe {
      required property var modelData
      screen: modelData
      controller: root
    }
  }
}
