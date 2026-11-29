import QtQuick
import qs.Commons
import qs.Commons as Commons

Item {
  id: root

  property string label: ""
  property string description: ""
  property bool checked: false
  property color foreground: Commons.Color.foreground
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
      color: root.foreground
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }
    Text {
      width: parent.width
      visible: root.description !== ""
      textFormat: Text.PlainText
      text: root.description
      color: Commons.Color.muted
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
    onToggled: root.clicked()
  }

  MouseArea {
    anchors.left: parent.left
    anchors.right: toggle.left
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }
}
