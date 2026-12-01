import QtQuick
import "../Commons"
import "../Commons" as Commons
import "../Ui"

Column {
  id: root
  property var tool: null
  property var status: ({})
  readonly property color fg: tool ? tool.contentForeground : Commons.Color.foreground
  readonly property color bg: tool ? tool.contentBackground : Commons.Color.background
  readonly property color errorColor: Commons.Color.readableAccent(Commons.Color.urgent, bg)
  readonly property color muted: Commons.Color.readableBlend(fg, bg, 0.65)
  width: parent ? parent.width : implicitWidth
  spacing: Style.space(8)
  Text {
    textFormat: Text.PlainText
    visible: root.status.enabled === true
    text: root.tool ? root.tool.diskTilesMessage() : ""
    color: root.status.applied === false ? root.errorColor : root.fg
    font.pixelSize: Style.font.bodySmall
    font.bold: true
    wrapMode: Text.Wrap
    width: parent.width
  }
  Text {
    textFormat: Text.PlainText
    text: root.tool ? root.tool.t("Abre Archivos en Este equipo: discos en mosaicos con espacio libre y total. Las carpetas se abren normalmente. Compatible con Nautilus 50 y 51.") : ""
    color: root.muted
    font.pixelSize: Style.font.bodySmall
    wrapMode: Text.Wrap
    width: parent.width
  }
  Text {
    textFormat: Text.PlainText
    text: root.tool ? root.tool.t("Después de activarlo, cierra todas las ventanas de Archivos y vuelve a abrirlo. Al desactivarlo se retiran la vista y el acceso Este equipo.") : ""
    color: root.muted
    font.pixelSize: Style.font.bodySmall
    wrapMode: Text.Wrap
    width: parent.width
  }
}
