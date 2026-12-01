import QtQuick
import Quickshell
import "../Commons"
import "../Commons" as Commons
import "../Ui"

// Module: usb-windows page, laid out like the other pages (Discos en
// Windows): a short note, a section header, standard Toggle rows, buttons.
// The install action lives on the panel's list; here each connected USB device
// has its own switch: on means "in Windows".
Column {
  id: root

  property var tool: null
  property var status: ({})
  function t(source) { return tool ? tool.t(source) : source }

  readonly property color fg: tool ? tool.contentForeground : Commons.Color.foreground
  readonly property color bg: tool ? tool.contentBackground : Commons.Color.background
  readonly property color errorColor: Commons.Color.readableAccent(Commons.Color.urgent, bg)
  readonly property color muted: Commons.Color.readableBlend(fg, bg, 0.65)
  readonly property bool active: status.enabled === true

  // Connected devices first, then saved ones that are unplugged right now.
  readonly property var rows: {
    var list = []
    var seen = {}
    var candidates = status.candidates || []
    var devices = status.devices || []
    for (var i = 0; i < candidates.length; i++) {
      var c = candidates[i]
      seen[c.id] = true
      list.push({ id: c.id, name: c.name, selected: c.selected === true,
        detail: c.id + (root.status.vmRunning && c.inWindows ? root.t(" · en Windows") : "") })
    }
    for (var j = 0; j < devices.length; j++) {
      if (seen[devices[j].id]) continue
      list.push({ id: devices[j].id, name: devices[j].name, selected: true, detail: devices[j].id + root.t(" · no conectado") })
    }
    return list
  }

  width: parent ? parent.width : implicitWidth
  spacing: Style.space(8)

  function run(args) {
    if (tool) tool.run(args)
  }

  component Note: Text {
    textFormat: Text.PlainText
    color: root.muted
    font.pixelSize: Style.font.bodySmall
    wrapMode: Text.Wrap
    width: root.width
  }

  component Header: Text {
    textFormat: Text.PlainText
    color: root.muted
    font.pixelSize: Style.font.caption
    font.bold: true
    topPadding: Style.space(4)
  }

  Note {
    text: root.tool && !root.tool.onOmarchy
      ? root.t("Enciende un dispositivo y pasa a Windows; apágalo y vuelve a Linux.")
      : root.status.vmInstalled === false
        ? root.t("Instala Windows desde el menú de Omarchy para usar esto.")
        : root.t("Enciende un dispositivo y pasa a Windows; apágalo y vuelve a Linux. Devolver todo: SUPER + ALT + U.")
  }

  Note {
    visible: root.active && root.status.vmRunning === true && root.status.liveReady !== true
    text: root.t("Cierra y abre Windows una vez para poder pasarle dispositivos.")
    color: root.errorColor
  }

  Header {
    text: root.t("Dispositivos (") + (root.status.devices ? root.status.devices.length : 0) + root.t(" de ") + (root.status.max || 4) + ")"
  }

  Note {
    visible: root.rows.length === 0
    text: root.t("No hay dispositivos USB conectados.")
  }

  Repeater {
    model: root.rows

    Toggle {
      required property var modelData
      width: root.width
      label: modelData.name
      description: modelData.detail
      checked: modelData.selected
      foreground: root.fg
      backdrop: root.bg
      onClicked: root.run(["usb-windows", modelData.selected ? "remove" : "add", modelData.id])
    }
  }

  Note {
    text: root.t("No pases el teclado o ratón que usas, ni el Bluetooth.")
    color: root.errorColor
  }

  // The passed mouse's cursor only shows on Windows' own screen.
  Header {
    visible: root.active
    text: root.t("Ver el cursor")
  }

  Note {
    visible: root.active
    text: root.status.rdpOpen
      ? root.t("Cierra la ventana de Windows y ábrelo en su propia pantalla.")
      : root.t("Abre Windows en su propia pantalla, donde se ve el cursor del ratón pasado.")
  }

  Row {
    visible: root.active
    spacing: Style.space(8)

    Button {
      text: root.t("Abrir con mi ratón")
      bordered: true
      foreground: root.fg
      backdrop: root.bg
      enabled: !root.status.rdpOpen
      onClicked: if (root.tool) {
        Quickshell.execDetached([root.tool.toolPath, "usb-windows", "console-open"])
        root.tool.close()
      }
    }

    Button {
      visible: root.status.vmRunning === true && !root.status.rdpOpen
      text: root.t("Apagar Windows")
      bordered: true
      foreground: root.fg
      backdrop: root.bg
      onClicked: root.run(["usb-windows", "console-close"])
    }
  }
}
