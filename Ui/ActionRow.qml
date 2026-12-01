import QtQuick
import "../Commons"
import "../Commons" as Commons

BorderSurface {
  id: root
  property string label: ""
  property string description: ""
  property string actionText: ""
  property bool actionEnabled: true
  property color foreground: Commons.Color.foreground
  property color backdrop: Commons.Color.background
  property bool active: false
  readonly property string themeState: active ? "selected" : "normal"
  readonly property color fillBackdrop: Commons.Color.composite(color, backdrop)
  signal clicked()

  implicitHeight: Math.max(labels.implicitHeight, action.visible ? action.implicitHeight : 0)
    + 2 * Style.spacing.controlPaddingY
  radius: Style.cornerRadius
  color: Style.controlFill(themeState)
  borderSpec: Border.controlSpec(themeState)

  Column {
    id: labels
    anchors.left: parent.left
    anchors.right: action.visible ? action.left : parent.right
    anchors.leftMargin: root.borderLeft + Style.spacing.rowPaddingX
    anchors.rightMargin: Style.spacing.controlGap
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.spacing.xs

    Text {
      width: parent.width
      text: root.label
      textFormat: Text.PlainText
      elide: Text.ElideRight
      color: Style.controlText(root.themeState, root.foreground, root.fillBackdrop)
      font.pixelSize: Style.font.bodySmall
    }

    Text {
      width: parent.width
      visible: text !== ""
      text: root.description
      textFormat: Text.PlainText
      elide: Text.ElideRight
      color: Commons.Color.readableBlend(root.foreground, root.fillBackdrop, 0.65)
      font.pixelSize: Style.font.caption
    }
  }

  Button {
    id: action
    anchors.right: parent.right
    anchors.rightMargin: root.borderRight + Style.spacing.rowPaddingX
    anchors.verticalCenter: parent.verticalCenter
    visible: text !== ""
    enabled: root.actionEnabled
    text: root.actionText
    foreground: root.foreground
    backdrop: root.fillBackdrop
    bordered: true
    onClicked: root.clicked()
  }
}
