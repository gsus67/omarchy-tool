import QtQuick
import "../Commons"
import "../Commons" as Commons
import "../Ui"

// Module: exe-icons. The switch lives on the panel's module list.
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
    text: root.t("Archivos (Nautilus) muestra el icono propio de cada programa de Windows en los archivos .exe.")
    color: root.muted
    font.pixelSize: Style.font.bodySmall
    wrapMode: Text.Wrap
    width: parent.width
  }
}
