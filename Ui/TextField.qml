import QtQuick
import "../Commons"
import "../Commons" as Commons

FocusScope {
  id: root

  property alias text: input.text
  property string placeholderText: ""
  property bool password: false
  property color foreground: Commons.Color.foreground
  property color backdrop: Commons.Color.background
  readonly property string themeState: !enabled ? "disabled" : activeFocus ? "focus"
    : fieldHover.hovered ? "hover-cursor" : "normal"
  readonly property color fillBackdrop: Commons.Color.composite(surface.color, backdrop)
  signal accepted()

  implicitWidth: 220
  implicitHeight: Math.max(Style.spacing.controlHeight, Style.font.bodySmall + 2 * Style.spacing.inputPaddingY)

  BorderSurface {
    id: surface
    anchors.fill: parent
    radius: Style.cornerRadius
    color: Style.controlFill(root.themeState)
    borderSpec: Border.controlSpec(root.themeState)

    Behavior on color { ColorAnimation { duration: 100 } }
  }

  Text {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: Style.spacing.controlPaddingX
    anchors.rightMargin: Style.spacing.controlPaddingX
    anchors.verticalCenter: parent.verticalCenter
    visible: input.text === "" && !input.activeFocus
    textFormat: Text.PlainText
    text: root.placeholderText
    color: Commons.Color.readableBlend(root.foreground, root.fillBackdrop, 0.65)
    font.pixelSize: Style.font.bodySmall
    elide: Text.ElideRight
  }

  TextInput {
    id: input
    anchors.fill: parent
    leftPadding: Style.spacing.controlPaddingX
    rightPadding: Style.spacing.controlPaddingX
    verticalAlignment: TextInput.AlignVCenter
    focus: true
    activeFocusOnTab: true
    selectByMouse: true
    color: Style.controlText(root.themeState, root.foreground, root.fillBackdrop)
    selectionColor: Commons.Color.composite(Commons.Color.selectionTint, root.fillBackdrop)
    echoMode: root.password ? TextInput.Password : TextInput.Normal
    inputMethodHints: root.password ? Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText : Qt.ImhNone
    selectedTextColor: Style.controlText("selected", root.foreground, selectionColor)
    font.pixelSize: Style.font.bodySmall
    clip: true
    Keys.onReturnPressed: root.accepted()
    Keys.onEnterPressed: root.accepted()
  }

  HoverHandler {
    id: fieldHover
    cursorShape: Qt.IBeamCursor
  }
}
