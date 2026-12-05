pragma ComponentBehavior: Bound
import QtQuick
import "../Commons"
import "../Commons" as Commons

// Tabs drawn as a segmented switch: one bordered strip, the shown tab filled.
BorderSurface {
  id: root

  property var model: []
  property string currentId: ""
  property color foreground: Commons.Color.foreground
  property color backdrop: Commons.Color.background
  signal selected(string id)

  implicitWidth: tabs.implicitWidth + borderLeft + borderRight
  implicitHeight: Style.spacing.tabHeight
  color: Commons.Color.composite(Commons.Color.controlNormalFill, backdrop)
  borderSpec: Border.controlSpec("normal")

  Row {
    id: tabs
    x: root.borderLeft
    y: root.borderTop
    height: root.height - root.borderTop - root.borderBottom

    Repeater {
      id: entries
      model: root.model

      BorderSurface {
        id: tab
        required property var modelData
        required property int index
        readonly property bool selected: modelData.id === root.currentId
        readonly property string themeState: mouse.pressed ? "pressed" : selected ? "selected"
          : mouse.containsMouse ? "hover-cursor" : "normal"
        readonly property color fillBackdrop: Commons.Color.composite(color, root.color)

        function selectAdjacent(delta) {
          var nextIndex = index + delta
          var next = entries.itemAt(nextIndex)
          if (!next) return
          root.selected(root.model[nextIndex].id)
          next.forceActiveFocus()
        }

        width: Math.max(Style.spacing.tabMinWidth, label.implicitWidth + 2 * Style.spacing.controlPaddingX)
        height: tabs.height
        color: themeState === "normal" ? "transparent" : Style.controlFill(themeState)
        // Keyboard focus: a 2 px accent border; otherwise the strip's border is enough.
        borderSpec: activeFocus ? Border.controlSpec("focus") : Border.noneSpec()

        activeFocusOnTab: true
        Keys.onReturnPressed: root.selected(tab.modelData.id)
        Keys.onEnterPressed: root.selected(tab.modelData.id)
        Keys.onSpacePressed: root.selected(tab.modelData.id)
        Keys.onLeftPressed: tab.selectAdjacent(-1)
        Keys.onRightPressed: tab.selectAdjacent(1)
        Accessible.role: Accessible.PageTab
        Accessible.name: modelData.title
        Accessible.selected: selected
        Accessible.onPressAction: root.selected(tab.modelData.id)

        Text {
          id: label
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: tab.modelData.title
          color: Style.controlText(tab.themeState, root.foreground, tab.fillBackdrop)
          font.pixelSize: Style.font.body
          font.weight: tab.selected ? Font.DemiBold : Font.Normal
        }

        MouseArea {
          id: mouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.selected(tab.modelData.id)
        }
      }
    }
  }
}
