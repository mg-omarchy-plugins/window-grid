import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Picks the size of the grid and the space between windows. grid.lua, in
// Hyprland, does the rest and keeps the settings.
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property int maxColumns: 40
  readonly property int maxRows: 40
  readonly property int maxPadding: 60

  property bool opened: false
  property bool enabledNow: false
  // Whether Hyprland has the grid at all.
  property bool missing: false
  property int columns: 3
  property int rows: 2
  property int padding: 10

  readonly property color foreground: Commons.Color.menu.text

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function open(payloadJson) {
    settings.reload()
    settings.waitForJob()
    root.read(settings.text())
    probe.running = true
    root.opened = true
    Qt.callLater(function() { keys.forceActiveFocus() })
  }
  function close() { root.opened = false }
  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function") root.shell.hide((root.manifest && root.manifest.id) || "mg.window-grid")
  }

  function read(text) {
    var found = {}
    String(text || "").split("\n").forEach(function(line) {
      var match = line.match(/^\s*([a-z]+)\s*=\s*(\w+)\s*$/)
      if (match) found[match[1]] = match[2]
    })
    function number(key, low, high, fallback) {
      var value = parseInt(found[key], 10)
      return isNaN(value) ? fallback : Util.clamp(value, low, high)
    }
    root.enabledNow = found.enabled === "true"
    root.columns = number("columns", 1, root.maxColumns, 3)
    root.rows = number("rows", 1, root.maxRows, 2)
    root.padding = number("padding", 0, root.maxPadding, 10)
  }

  function choose(columns, rows) {
    root.columns = Util.clamp(columns, 1, root.maxColumns)
    root.rows = Util.clamp(rows, 1, root.maxRows)
  }
  function pad(by) { root.padding = Util.clamp(root.padding + by, 0, root.maxPadding) }
  function tell(call) { Quickshell.execDetached(["hyprctl", "eval", "mg_window_grid." + call]) }
  function apply() {
    if (!root.missing) root.tell("set(" + root.columns + ", " + root.rows + ", " + root.padding + ")")
    root.dismiss()
  }
  function turnOff() {
    if (!root.missing) root.tell("off()")
    root.dismiss()
  }

  FileView {
    id: settings
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/window-grid.conf"
    printErrors: false
  }

  Process {
    id: probe
    command: ["hyprctl", "eval", "assert(mg_window_grid)"]
    stdout: StdioCollector { onStreamFinished: root.missing = text.trim() !== "ok" }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "mg-window-grid"

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
    }
    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    BorderSurface {
      id: card
      anchors.centerIn: parent
      width: content.width + contentLeftInset + contentRightInset
      height: content.implicitHeight + contentTopInset + contentBottomInset
      radius: Style.cornerRadius
      color: Commons.Color.menu.background
      borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, Math.max(1, Style.space(2)))
      padding: Style.spacing.panelPadding

      MouseArea { anchors.fill: parent }

      Item {
        id: keys
        focus: true
        Keys.onPressed: function(event) {
          var key = Util.readingKey(event)
          event.accepted = true
          if (key === Qt.Key_Escape) root.dismiss()
          else if (key === Qt.Key_Left) root.choose(root.columns - 1, root.rows)
          else if (key === Qt.Key_Right) root.choose(root.columns + 1, root.rows)
          else if (key === Qt.Key_Up) root.choose(root.columns, root.rows - 1)
          else if (key === Qt.Key_Down) root.choose(root.columns, root.rows + 1)
          else if (key === Qt.Key_Return || key === Qt.Key_Enter) root.apply()
          else if (event.text === "+" || event.text === "=") root.pad(2)
          else if (event.text === "-" || event.text === "_") root.pad(-2)
          else if (event.text === "x" || key === Qt.Key_Delete) root.turnOff()
          else event.accepted = false
        }
      }

      Column {
        id: content
        x: card.contentLeftInset
        y: card.contentTopInset
        width: Math.max(Style.space(420), steppers.implicitWidth)
        spacing: Style.space(14)

        // The whole screen in small, split the way it will be.
        Rectangle {
          id: preview
          readonly property real shrink: panel.width > 0 ? width / panel.width : 0.2
          // Always a line to see, also with no padding.
          readonly property real line: Math.max(1, root.padding * shrink)
          readonly property real cellWidth: (width - line) / root.columns
          readonly property real cellHeight: (height - line) / root.rows

          width: parent.width
          height: Math.round(width * (panel.width > 0 ? Util.clamp(panel.height / panel.width, 0.4, 1) : 0.625))
          color: Util.alpha(Commons.Color.accent, 0.3)
          clip: true

          Repeater {
            model: root.columns + 1
            Rectangle {
              required property int index
              x: index * preview.cellWidth
              width: preview.line
              height: preview.height
              color: Commons.Color.menu.background
            }
          }
          Repeater {
            model: root.rows + 1
            Rectangle {
              required property int index
              y: index * preview.cellHeight
              width: preview.width
              height: preview.line
              color: Commons.Color.menu.background
            }
          }
          Rectangle {
            anchors.fill: parent
            color: "transparent"
            border.width: 1
            border.color: Commons.Color.accent
          }
        }

        Row {
          id: steppers
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: Style.space(18)

          Stepper {
            label: strings.t("columns")
            value: root.columns
            onStep: function(by) { root.choose(root.columns + by, root.rows) }
          }
          Stepper {
            label: strings.t("rows")
            value: root.rows
            onStep: function(by) { root.choose(root.columns, root.rows + by) }
          }
          Stepper {
            label: strings.t("padding")
            value: root.padding
            onStep: function(by) { root.pad(by * 2) }
          }
        }

        Item {
          width: parent.width
          height: Math.max(hint.implicitHeight, apply.height)

          Text {
            id: hint
            anchors.left: parent.left
            anchors.right: root.enabledNow ? off.left : apply.left
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            text: strings.t(root.missing ? "missing" : "hint")
            color: root.missing ? Commons.Color.urgent : root.foreground
            opacity: root.missing ? 1 : 0.4
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.caption
          }
          Button {
            id: off
            anchors.right: apply.left
            anchors.rightMargin: Style.space(4)
            anchors.verticalCenter: parent.verticalCenter
            visible: root.enabledNow
            enabled: root.enabledNow && !root.missing
            text: strings.t("off")
            fontSize: Style.font.bodySmall
            foreground: root.foreground
            verticalPadding: Style.space(4)
            onClicked: root.turnOff()
          }
          Button {
            id: apply
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            enabled: !root.missing
            text: strings.t("apply")
            fontSize: Style.font.bodySmall
            foreground: root.foreground
            verticalPadding: Style.space(4)
            onClicked: root.apply()
          }
        }
      }
    }
  }
}
