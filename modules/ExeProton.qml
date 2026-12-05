import QtQuick
import "../Commons"
import "../Commons" as Commons
import "../Ui"

// Module: exe-proton. The switch lives in the System tab.
Column {
  id: root

  property var tool: null
  property var status: ({})
  function t(source) { return tool ? tool.t(source) : source }

  readonly property color fg: tool ? tool.contentForeground : Commons.Color.foreground
  readonly property color bg: tool ? tool.contentBackground : Commons.Color.background
  readonly property color muted: Commons.Color.readableBlend(fg, bg, 0.65)
  width: parent ? parent.width : implicitWidth
  spacing: Style.space(8)

  Text {
    textFormat: Text.PlainText
    text: root.t("Abre programas de Windows (.exe/.msi) con doble clic para ejecutarlos con GE-Proton.")
    color: root.muted
    font.pixelSize: Style.font.bodySmall
    wrapMode: Text.Wrap
    width: parent.width
  }
}
