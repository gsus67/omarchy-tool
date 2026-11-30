import QtQuick
import qs.Commons
import qs.Commons as Commons

BorderSurface {
  id: root

  property bool checked: false
  property bool busy: false
  property bool cursorRing: false
  property color foreground: Commons.Color.foreground
  readonly property string themeState: activeFocus ? "focus"
    : ((cursorRing || toggleMouse.containsMouse) ? "hover-cursor" : (checked ? "selected" : "normal"))
  signal toggled(bool checked)

  activeFocusOnTab: true
  implicitWidth: Style.space(42)
  implicitHeight: Style.space(24)
  radius: Style.cornerRadius
  color: Style.controlFill(themeState)
  borderSpec: Border.controlSpec(themeState)
  opacity: busy ? 0.55 : 1
  Keys.onReturnPressed: if (!busy) root.toggled(!root.checked)
  Keys.onEnterPressed: if (!busy) root.toggled(!root.checked)
  Keys.onSpacePressed: if (!busy) root.toggled(!root.checked)

  Behavior on color { ColorAnimation { duration: 100 } }

  Rectangle {
    width: root.height - 2 * Style.spacing.xs
    height: width
    radius: Style.cornerRadius
    anchors.verticalCenter: parent.verticalCenter
    x: root.checked ? root.width - width - Style.spacing.xs : Style.spacing.xs
    color: Style.controlText(root.themeState, root.foreground)
    Behavior on x { NumberAnimation { duration: 100 } }
  }

  MouseArea {
    id: toggleMouse
    anchors.fill: parent
    enabled: !root.busy
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.toggled(!root.checked)
  }
}
