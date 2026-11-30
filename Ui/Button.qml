import QtQuick
import qs.Commons
import qs.Commons as Commons

BorderSurface {
  id: root

  property string text: ""
  property string iconText: ""
  property color foreground: Commons.Color.foreground
  property int fontSize: Style.font.bodySmall
  property bool bordered: false
  property bool active: false
  readonly property string themeState: activeFocus ? "focus"
    : (mouse.pressed ? "pressed" : (mouse.containsMouse ? "hover-cursor" : (active ? "selected" : "normal")))
  signal clicked()

  activeFocusOnTab: true
  implicitWidth: label.implicitWidth + 2 * Style.spacing.controlPaddingX
  implicitHeight: Math.max(Style.spacing.controlHeight, label.implicitHeight + 2 * Style.spacing.controlPaddingY)
  radius: Style.cornerRadius
  color: Style.controlFill(themeState)
  borderSpec: bordered || activeFocus ? Border.controlSpec(themeState) : Border.noneSpec()
  opacity: enabled ? 1 : 0.5
  Keys.onReturnPressed: root.clicked()
  Keys.onEnterPressed: root.clicked()
  Keys.onSpacePressed: root.clicked()

  Behavior on color { ColorAnimation { duration: 100 } }

  Text {
    id: label
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: root.iconText !== "" ? root.iconText : root.text
    color: Style.controlText(root.themeState, root.foreground)
    font.pixelSize: root.fontSize
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    enabled: root.enabled
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }
}
