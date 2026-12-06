import QtQuick
import "../Commons"
import "../Commons" as Commons
import "../Ui"

// Opens and closes SSH: the server and its port in the firewall. Shows what
// the system is doing right now, not what was last asked for.
Column {
  id: root
  property var tool: null
  property var status: ({})
  property bool confirmingOpen: false
  readonly property bool busy: tool ? tool.busy : false
  readonly property string operation: busy && tool.activeAction[0] === "ssh-port" ? tool.activeAction[1] : ""
  readonly property color fg: tool ? tool.contentForeground : Commons.Color.foreground
  readonly property color bg: tool ? tool.contentBackground : Commons.Color.background
  readonly property color muted: Commons.Color.readableBlend(fg, bg, 0.65)
  readonly property bool installed: status.installed === true
  readonly property bool validPort: /^[1-9][0-9]{0,4}$/.test(port.text) && Number(port.text) <= 65535

  spacing: Style.space(8)
  width: parent ? parent.width : implicitWidth
  function t(source) { return tool ? tool.t(source) : source }
  function run(args) { if (tool) tool.run(["ssh-port"].concat(args)) }
  function yesNo(value) { return t(value ? "Sí" : "No") }

  function firewallText() {
    var name = status.firewall || "none"
    if (name === "none") return t("Cortafuegos: ninguno activo")
    if (status.firewallSupported === false) return t("Cortafuegos (%1): no compatible en esta distribución. Tool no puede abrir el puerto; ábrelo a mano.").replace("%1", name)
    if (status.firewallOpen === true) return t("Cortafuegos (%1): el puerto pasa").replace("%1", name)
    if (status.firewallOpen === false) return t("Cortafuegos (%1): el puerto está cerrado").replace("%1", name)
    return t("Cortafuegos (%1): no se puede comprobar sin contraseña").replace("%1", name)
  }

  Note {
    color: root.muted
    text: root.t("Activa el servidor SSH y abre su puerto en el cortafuegos para conectarte a este equipo desde otro. Abrir y cerrar piden tu contraseña. Cerrar solo deshace lo que abrió Tool.")
  }

  Note {
    visible: !root.installed
    text: root.t("Instala el paquete %1 para usar SSH.").replace("%1", root.status.package || "openssh")
  }

  Column {
    visible: root.installed
    width: parent.width
    spacing: Style.space(4)

    Note {
      font.bold: true
      text: root.status.open === true
        ? root.t(root.status.firewall === "none" ? "Abierto en el puerto %1, sin cortafuegos" : "Abierto en el puerto %1").replace("%1", root.status.port)
        : root.status.firewallSupported === false
          ? root.t("Cortafuegos %1 no compatible").replace("%1", root.status.firewall)
          : root.t("Cerrado")
    }
    Note { text: root.t("Servidor SSH activo: %1").replace("%1", root.yesNo(root.status.sshdActive === true)) }
    Note { text: root.t("Escucha en el puerto %1: %2").replace("%1", root.status.port).replace("%2", root.yesNo(root.status.listening === true)) }
    Note { text: root.firewallText() }
    Note {
      visible: root.status.open === true && root.status.byTool !== true
      color: root.muted
      text: root.t("SSH ya estaba abierto fuera de Tool. Tool no lo cierra.")
    }
  }

  Column {
    visible: root.installed && !root.confirmingOpen
    width: parent.width
    spacing: root.spacing

    Note { text: root.t("Puerto TCP") }
    Field {
      id: port
      text: String(root.status.port || 22)
    }
    Note {
      visible: !root.validPort
      text: root.t("Escribe un puerto entre 1 y 65535.")
    }

    Flow {
      width: parent.width
      spacing: root.spacing
      Button {
        text: root.t(root.operation === "open" ? "Abriendo…" : "Abrir")
        bordered: true
        foreground: root.fg
        backdrop: root.bg
        enabled: !root.busy && root.validPort && root.status.firewallSupported !== false
        onClicked: root.confirmingOpen = true
      }
      Button {
        text: root.t(root.operation === "close" ? "Cerrando…" : "Cerrar")
        bordered: true
        foreground: root.fg
        backdrop: root.bg
        enabled: !root.busy && root.status.byTool === true
        onClicked: root.run(["close"])
      }
    }
  }

  Column {
    visible: root.installed && root.confirmingOpen
    width: parent.width
    spacing: root.spacing

    Note {
      text: root.t("¿Abrir SSH en el puerto %1? Cualquier equipo de las redes a las que llegue este equipo podrá intentar conectarse, también desde Internet si el router lo deja pasar. Usa una contraseña fuerte o claves SSH.").replace("%1", port.text)
    }
    Flow {
      width: parent.width
      spacing: root.spacing
      Button {
        text: root.t("Abrir el puerto")
        bordered: true
        foreground: root.fg
        backdrop: root.bg
        enabled: !root.busy && root.validPort
        onClicked: {
          root.confirmingOpen = false
          root.run(["open", port.text])
        }
      }
      Button {
        text: root.t("Cancelar")
        foreground: root.fg
        backdrop: root.bg
        onClicked: root.confirmingOpen = false
      }
    }
  }

  component Note: Text {
    width: parent.width
    color: root.fg
    font.pixelSize: Style.font.bodySmall
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
  }

  component Field: TextField {
    width: Math.min(parent.width, implicitWidth)
    foreground: root.fg
    backdrop: root.bg
    onActiveFocusChanged: if (root.tool) root.tool.typing = activeFocus
    Keys.onEscapePressed: { focus = false; if (root.tool) root.tool.close() }
  }
}
