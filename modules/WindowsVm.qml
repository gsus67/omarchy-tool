import QtQuick
import "../Commons"
import "../Commons" as Commons
import "../Ui"

Column {
  id: root
  property var tool: null
  property var status: ({})
  property bool confirmingRemoval: false
  readonly property bool busy: tool ? tool.busy : false
  readonly property string operation: busy && tool.activeAction[0] === "windows-vm" ? tool.activeAction[1] : ""
  readonly property color fg: tool ? tool.contentForeground : Commons.Color.foreground
  readonly property color bg: tool ? tool.contentBackground : Commons.Color.background
  readonly property bool configuring: status.installed !== true && status.conflict !== true
  readonly property bool valid: /^[1-9][0-9]{0,2}$/.test(ram.text)
    && /^[1-9][0-9]{0,2}$/.test(cores.text) && /^[1-9][0-9]{1,3}$/.test(disk.text)
    && Number(ram.text) >= 4 && Number(ram.text) < status.ram
    && Number(cores.text) <= status.cores && Number(disk.text) >= 64
  readonly property int spaceNeeded: status.retained ? 10 : (Number(disk.text) || 0) + 10
  readonly property string rdpBlockReason: rdpUnavailableReason()

  spacing: Style.space(8)
  function t(source) { return tool ? tool.t(source) : source }
  function run(args) { if (tool) tool.run(["windows-vm"].concat(args)) }

  function rdpUnavailableReason() {
    if (status.rdpClient !== true) return t("Instala FreeRDP para usar el escritorio remoto.")
    if (status.running !== true) return t("Inicia Windows para usar Escritorio remoto.")
    if (status.rdpReady !== true) return t("Windows se está iniciando o Escritorio remoto aún no está activado.")
    if (!tool) return t("Escritorio remoto no está disponible.")
    if (busy) return t("Espera a que termine la operación en curso.")
    if (tool.rdpRunning) return t("Ya hay una sesión de Escritorio remoto abierta.")
    if (user.text.trim() === "") return t("Escribe el usuario de Windows.")
    if (credential.text === "" && !status.keyring) return t("Sin llavero disponible, escribe la contraseña para cada conexión.")
    return ""
  }

  Note {
    text: root.status.conflict
      ? root.t("Ya existe una VM de Omarchy o de otra cuenta.")
      : root.t(root.status.summary || "Sin instalar")
  }

  Note {
    visible: root.configuring && !root.status.kvm
    text: root.t("Activa la virtualización en el firmware para habilitar /dev/kvm.")
  }

  Column {
    visible: root.configuring
    width: parent.width
    spacing: root.spacing

    Note { text: root.t("RAM (GiB)") }
    Field { id: ram; text: "4" }
    Note { text: root.t("Núcleos") }
    Field { id: cores; text: "2" }
    Note { text: root.t("Disco (GiB)") }
    Field { id: disk; text: "64" }

    Note {
      text: root.t("En /var/lib/omarchy-tool/windows hay %1 GiB libres. La instalación necesita %2 GiB, incluida la descarga.")
        .replace("%1", root.status.freeGiB || 0).replace("%2", root.spaceNeeded)
    }

    Button {
      text: root.t(root.operation === "install" ? "Instalando…" : "Instalar")
      bordered: true
      foreground: root.fg
      backdrop: root.bg
      enabled: !root.busy && root.status.kvm === true && root.valid && root.status.freeGiB >= root.spaceNeeded
      onClicked: root.run(["install", ram.text, cores.text, disk.text])
    }
  }

  Note {
    visible: root.status.conflict !== true
    text: root.t("En el instalador elige Windows Pro, Education o Enterprise para usar Escritorio remoto. Windows Home carece de servidor RDP.")
  }

  Note {
    visible: root.status.installed === true
    text: root.t("Completa la instalación y crea tu cuenta en la consola local. En Windows activa Escritorio remoto para conectarte con FreeRDP.")
  }

  Note {
    visible: root.status.installed === true
    text: root.t("Abrir Windows usa las credenciales del llavero y apaga la VM al cerrar Escritorio remoto. Conéctate desde este panel para guardarlas.")
  }

  Note {
    visible: root.status.installed === true
    text: root.t("Si el instalador no detecta el disco o la red, carga los controladores VirtIO desde la unidad de instalación auxiliar. Consulta el README para acceder a la carpeta compartida.")
  }

  Flow {
    visible: root.status.installed === true
    width: parent.width
    spacing: root.spacing

    Button {
      text: root.t("Abrir Windows")
      bordered: true
      foreground: root.fg
      backdrop: root.bg
      enabled: !root.busy && root.tool !== null && !root.tool.rdpRunning
      onClicked: root.tool.launchWindows()
    }

    Button {
      text: root.t(root.status.running ? "Abrir consola" : "Iniciar y abrir consola")
      bordered: true
      foreground: root.fg
      backdrop: root.bg
      enabled: !root.busy
      onClicked: root.run(root.status.running ? ["console"] : ["console", "--start"])
    }

    Button {
      visible: root.status.running === true
      text: root.t("Apagar Windows")
      bordered: true
      foreground: root.fg
      backdrop: root.bg
      enabled: !root.busy
      onClicked: root.run(["stop"])
    }

    Button {
      text: root.t(root.operation === "remove" ? "Aplicando…" : "Desinstalar")
      bordered: true
      foreground: root.fg
      backdrop: root.bg
      enabled: !root.busy && !root.confirmingRemoval
      onClicked: root.confirmingRemoval = true
    }
  }

  Button {
    visible: root.configuring && root.status.hasStorage === true && !root.confirmingRemoval
    text: root.t("Borrar el disco conservado")
    bordered: true
    foreground: root.fg
    backdrop: root.bg
    enabled: !root.busy
    onClicked: root.confirmingRemoval = true
  }

  Column {
    visible: root.confirmingRemoval
    width: parent.width
    spacing: root.spacing

    Note { text: root.t("¿Borrar el disco de la VM? Se conservará la carpeta compartida.") }
    Flow {
      width: parent.width
      spacing: root.spacing
      Button {
        visible: root.status.installed === true
        text: root.t("Conservar disco")
        bordered: true
        foreground: root.fg
        backdrop: root.bg
        onClicked: {
          root.confirmingRemoval = false
          root.run(["remove", "--keep-data"])
        }
      }
      Button {
        text: root.t("Borrar disco")
        bordered: true
        foreground: root.fg
        backdrop: root.bg
        onClicked: {
          root.confirmingRemoval = false
          root.run(["remove", "--delete-data"])
        }
      }
      Button {
        text: root.t("Cancelar")
        foreground: root.fg
        backdrop: root.bg
        onClicked: root.confirmingRemoval = false
      }
    }
  }

  Column {
    visible: root.status.installed === true
    width: parent.width
    spacing: root.spacing

    Note {
      visible: text !== ""
      text: root.rdpBlockReason
    }
    Field {
      id: user
      visible: root.status.running === true
      placeholderText: root.t("Usuario de Windows")
    }
    Field {
      id: credential
      visible: root.status.running === true
      placeholderText: root.t("Contraseña de Windows")
      password: true
    }
    Note {
      visible: root.status.running === true && root.status.keyring === true
      text: root.t("El llavero guarda la contraseña. Déjala vacía para usar la guardada.")
    }
    Button {
      text: root.t("Conectar por RDP")
      bordered: true
      foreground: root.fg
      backdrop: root.bg
      enabled: root.rdpBlockReason === ""
      onClicked: {
        var password = credential.text
        credential.text = ""
        root.tool.runRdp(user.text, password)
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
