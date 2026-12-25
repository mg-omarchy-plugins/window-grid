import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A number with a button on each side. The wheel changes it too.
Row {
  id: root

  property string label
  property int value
  signal step(int by)

  spacing: Style.space(2)

  WheelHandler { onWheel: function(event) { if (event.angleDelta.y !== 0) root.step(event.angleDelta.y > 0 ? 1 : -1) } }

  Text {
    anchors.verticalCenter: parent.verticalCenter
    rightPadding: Style.space(4)
    textFormat: Text.PlainText
    text: root.label
    color: Commons.Color.menu.text
    opacity: 0.6
    font.family: Style.font.menuFamily
    font.pixelSize: Style.font.body
  }
  Button {
    text: "−"
    foreground: Commons.Color.menu.text
    horizontalPadding: Style.space(6)
    verticalPadding: Style.space(3)
    onClicked: root.step(-1)
  }
  Text {
    anchors.verticalCenter: parent.verticalCenter
    width: Style.space(20)
    horizontalAlignment: Text.AlignHCenter
    textFormat: Text.PlainText
    text: Commons.I18n.formatNumber(root.value)
    color: Commons.Color.menu.text
    font.family: Style.font.menuFamily
    font.pixelSize: Style.font.subtitle
  }
  Button {
    text: "+"
    foreground: Commons.Color.menu.text
    horizontalPadding: Style.space(6)
    verticalPadding: Style.space(3)
    onClicked: root.step(1)
  }
}
