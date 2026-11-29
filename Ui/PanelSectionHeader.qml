import QtQuick
import qs.Commons
import qs.Commons as Commons

Item {
  id: root

  property string text: ""
  property color foreground: Commons.Color.foreground
  property int topPadding: 0
  readonly property int fontSize: Style.font.caption

  implicitHeight: topPadding + label.implicitHeight

  Text {
    id: label
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.topMargin: root.topPadding
    textFormat: Text.PlainText
    text: root.text
    color: Commons.Color.muted
    font.pixelSize: root.fontSize
    font.bold: true
  }
}
