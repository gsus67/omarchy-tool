import QtQuick
import qs.Commons
import qs.Commons as Commons

FocusScope {
  id: root

  property alias text: input.text
  property string placeholderText: ""
  property bool password: false
  property color foreground: Commons.Color.foreground
  readonly property string themeState: activeFocus ? "focus" : (fieldMouse.containsMouse ? "hover-cursor" : "normal")
  signal accepted()

  implicitWidth: 220
  implicitHeight: Math.max(Style.spacing.controlHeight, Style.font.bodySmall + 2 * Style.spacing.inputPaddingY)

  BorderSurface {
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
    color: Commons.Color.muted
    font.pixelSize: Style.font.bodySmall
    elide: Text.ElideRight
  }

  TextInput {
    id: input
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: Style.spacing.controlPaddingX
    anchors.rightMargin: Style.spacing.controlPaddingX
    anchors.verticalCenter: parent.verticalCenter
    focus: true
    color: Style.controlText(root.themeState, root.foreground)
    selectionColor: Commons.Color.selection
    echoMode: root.password ? TextInput.Password : TextInput.Normal
    inputMethodHints: root.password ? Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText : Qt.ImhNone
    selectedTextColor: Commons.Color.controlSelectedText
    font.pixelSize: Style.font.bodySmall
    clip: true
    Keys.onReturnPressed: root.accepted()
    Keys.onEnterPressed: root.accepted()
  }

  MouseArea {
    id: fieldMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.IBeamCursor
    onClicked: root.forceActiveFocus()
  }
}
