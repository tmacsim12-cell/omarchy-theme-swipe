pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland

// Full-screen click-through overlay for one monitor. Renders the elastic
// bulge only while a gesture (or its release bounce) targets this screen.
Item {
  id: root
  required property var screen
  required property var controller

  readonly property bool active: root.controller.phase !== "idle"
      && (root.controller.monitorName === "" || root.controller.monitorName === root.screen.name)
      && root.controller.reach > 0.05

  PanelWindow {
    id: win
    screen: root.screen
    visible: root.active
    color: "transparent"
    mask: Region {}
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "omarchy-theme-swipe"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    Image {
      id: wallpaper
      anchors.fill: parent
      visible: false
      source: root.controller.imageUrl
      fillMode: Image.PreserveAspectCrop
      asynchronous: false
      cache: true
      smooth: true
    }

    ShaderEffectSource {
      id: wallpaperSource
      sourceItem: wallpaper
      hideSource: true
      live: true
      recursive: false
    }

    ShaderEffect {
      anchors.fill: parent
      property variant source: wallpaperSource
      property vector2d res: Qt.vector2d(width, height)
      property real reach: root.controller.reach
      property real cursorY: root.controller.cursorY
      property real side: root.controller.side === "right" ? 1 : 0
      property color c1: root.controller.col1
      property color c2: root.controller.col2
      property color c3: root.controller.col3
      fragmentShader: "swipe.frag.qsb"
    }
  }
}
