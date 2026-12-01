import QtQuick
import "../Commons"
import "../Commons" as Commons

BorderSurface {
  id: root

  property bool checked: false
  property bool busy: false
  property bool cursorRing: false
  property color foreground: Commons.Color.foreground
  property color backdrop: Commons.Color.background
  readonly property string themeState: !enabled || busy ? "disabled" : toggleMouse.pressed ? "pressed"
    : activeFocus ? "focus" : cursorRing || toggleMouse.containsMouse ? "hover-cursor"
    : checked ? "selected" : "normal"
  readonly property color fillBackdrop: Commons.Color.composite(color, backdrop)
  signal toggled(bool checked)

  activeFocusOnTab: !busy
  implicitWidth: Style.space(42)
  implicitHeight: Style.space(24)
  radius: Style.cornerRadius
  color: Style.controlFill(themeState === "disabled" && checked ? "selected" : themeState)
  borderSpec: Border.controlSpec(themeState)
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
    color: Style.controlText(root.themeState, root.foreground, root.fillBackdrop)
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
