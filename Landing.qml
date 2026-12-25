import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// Shows where a window will land while it is dragged.
// grid.lua sends the place, as "mg.window-grid <screen> <x> <y> <width> <height>"
// in that screen's own coordinates, or "mg.window-grid hide".
Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool shown: false
  property var place: ({ screen: "", x: 0, y: 0, width: 0, height: 0 })

  function read(text) {
    var words = text.split(" ")
    if (words[0] !== "mg.window-grid") return
    var numbers = words.slice(2).map(Number)
    if (numbers.length !== 4 || !numbers.every(isFinite)) {
      root.shown = false
      return
    }
    // From one place to the next it glides. The first one is just there.
    glide.enabled = root.shown && root.place.screen === words[1]
    root.place = { screen: words[1], x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3] }
    root.shown = true
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event && String(event.name) === "custom") root.read(String(event.data))
    }
  }

  QtObject {
    id: glide
    property bool enabled: false
  }

  PanelWindow {
    id: panel
    screen: Quickshell.screens.find(function(screen) { return screen.name === root.place.screen }) || null
    visible: root.shown || mark.opacity > 0
    color: "transparent"
    anchors { top: true; left: true; bottom: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    // Clicks and drags go through to the windows.
    mask: Region {}
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "mg-window-grid-landing"

    Rectangle {
      id: mark
      x: root.place.x
      y: root.place.y
      width: root.place.width
      height: root.place.height
      radius: Style.cornerRadius
      color: Util.alpha(Commons.Color.accent, 0.18)
      border.width: Math.max(1, Style.space(2))
      border.color: Commons.Color.accent
      opacity: root.shown ? 1 : 0

      Behavior on opacity { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
      Behavior on x { enabled: glide.enabled; NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
      Behavior on y { enabled: glide.enabled; NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
      Behavior on width { enabled: glide.enabled; NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
      Behavior on height { enabled: glide.enabled; NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
    }
  }
}
