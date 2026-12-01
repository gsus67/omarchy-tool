import QtQuick
import "../Commons"
import "../Commons" as Commons

Item {
  id: root

  property string label: ""
  property string description: ""
  property bool checked: false
  property color foreground: Commons.Color.foreground
  property color backdrop: Commons.Color.background
  signal clicked()

  implicitHeight: Math.max(48, labels.implicitHeight + 12)

  Column {
    id: labels
    anchors.left: parent.left
    anchors.right: toggle.left
    anchors.rightMargin: 10
    anchors.verticalCenter: parent.verticalCenter
    spacing: 3

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: root.label
      color: Commons.Color.readableColor(root.foreground, root.backdrop)
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }
    Text {
      width: parent.width
      visible: root.description !== ""
      textFormat: Text.PlainText
      text: root.description
      color: Commons.Color.readableBlend(root.foreground, root.backdrop, 0.65)
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }
  }

  ToggleSwitch {
    id: toggle
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    checked: root.checked
    foreground: root.foreground
    backdrop: root.backdrop
    cursorRing: labelMouse.containsMouse
    onToggled: root.clicked()
  }

  MouseArea {
    id: labelMouse
    anchors.left: parent.left
    anchors.right: toggle.left
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    cursorShape: Qt.PointingHandCursor
    hoverEnabled: true
    onClicked: root.clicked()
  }
}
