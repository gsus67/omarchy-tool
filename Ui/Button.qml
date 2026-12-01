import QtQuick
import "../Commons"
import "../Commons" as Commons

BorderSurface {
  id: root

  property string text: ""
  property string iconText: ""
  property color foreground: Commons.Color.foreground
  property color backdrop: Commons.Color.background
  property int fontSize: Style.font.bodySmall
  property bool bordered: false
  property bool active: false
  readonly property string themeState: !enabled ? "disabled" : mouse.pressed ? "pressed"
    : activeFocus ? "focus" : mouse.containsMouse ? "hover-cursor" : active ? "selected" : "normal"
  readonly property color fillBackdrop: Commons.Color.composite(color, backdrop)
  signal clicked()

  activeFocusOnTab: true
  implicitWidth: label.implicitWidth + 2 * Style.spacing.controlPaddingX
  implicitHeight: Math.max(Style.spacing.controlHeight, label.implicitHeight + 2 * Style.spacing.controlPaddingY)
  radius: Style.cornerRadius
  color: Style.controlFill(!enabled && active ? "selected" : themeState)
  borderSpec: bordered || activeFocus ? Border.controlSpec(themeState) : Border.noneSpec()
  Keys.onReturnPressed: root.clicked()
  Keys.onEnterPressed: root.clicked()
  Keys.onSpacePressed: root.clicked()

  Behavior on color { ColorAnimation { duration: 100 } }

  Text {
    id: label
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: root.iconText !== "" ? root.iconText : root.text
    color: Style.controlText(root.themeState, root.foreground, root.fillBackdrop)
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
