import QtQuick
import "../Commons"
import "../Commons" as Commons

Item {
  id: root

  property string text: ""
  property color foreground: Commons.Color.foreground
  property color backdrop: Commons.Color.background
  property int topPadding: 0
  readonly property int fontSize: Style.font.caption

  width: parent ? parent.width : implicitWidth
  implicitHeight: topPadding + label.implicitHeight

  Text {
    id: label
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.topMargin: root.topPadding
    textFormat: Text.PlainText
    text: root.text
    color: Commons.Color.readableBlend(root.foreground, root.backdrop, 0.65)
    font.pixelSize: root.fontSize
    font.bold: true
    elide: Text.ElideRight
  }
}
