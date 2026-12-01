import QtQuick
import Quickshell
import Quickshell.Io
// The shell has different qs.Commons and qs.Ui APIs. Resolve the app kit
// here by path so loading the panel from another shell uses the same types.
import "Commons"
import "Commons" as Commons
import "Ui"

// Omarchy Tool standalone window. It opens on a list with one button per
// module; a button opens that module's own page.
//
// All state and side effects live in bin/omarchy-tool; this file only shows
// `omarchy-tool status` and runs module actions. Each module's page is a QML
// file under modules/ that receives `status` (its slice of the status JSON)
// and calls `tool.run([...])`. Every module reports `status.enabled` and has
// `enable`/`disable` actions for its list control. Add a module by listing it
// in `modules` below.
Scope {
  id: root
  property string ipcTarget: "omarchy-tool"
  readonly property bool opened: panelWindow.visible
  property color barForeground: Commons.Color.foreground
  property color windowBackground: Commons.Color.background
  readonly property color contentBackground: Commons.Color.composite(windowBackground, Commons.Color.background)
  readonly property color contentForeground: Commons.Color.readableColor(barForeground, contentBackground)
  property var windowBorderSpec: Border.popupSpec()

  property bool closeWhenIdle: false
  function open() {
    closeWhenIdle = false
    panelWindow.visible = true
  }
  function close() {
    closeWhenIdle = true
    panelWindow.visible = false
    Qt.callLater(root.quitIfIdle)
  }
  function quitIfIdle() {
    if (closeWhenIdle && !busy && !rdpRunning && queue.length === 0) Qt.quit()
  }
  function toggle() { opened ? close() : open() }

  IpcHandler {
    target: root.ipcTarget

    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function language(): string { return root.language }
    function operation(): string {
      return JSON.stringify({ busy: root.busy, message: root.feedback, error: root.error,
        diskTiles: root.moduleStatus("disk-tiles") })
    }
    function list(): string {
      return root.listModules.map(function(m) { return m.id }).join(",")
    }
    function setEnabled(id: string, enabled: bool): bool {
      var module = root.modules.filter(function(m) { return m.id === id && m.switchable !== false })[0]
      if (!module || root.busy || !root.moduleAvailable(id)) return false
      root.run([id, enabled ? "enable" : "disable"])
      return true
    }
    function page(id: string): void {
      if (!root.moduleAvailable(id)) return
      for (var i = 0; i < root.modules.length; i++) {
        if (root.modules[i].id === id) {
          root.open()
          root.openModule(root.modules[i])
          return
        }
      }
    }
  }

  // Listed in this order, under a header per group; keep a group's modules
  // next to each other.
  readonly property var modules: [
    { id: "windows-vm", group: "Windows", title: root.t("Máquina virtual de Windows"), source: "modules/WindowsVm.qml", switchable: false },
    { id: "windows-disks", group: "Windows", title: root.t("Discos en Windows"), source: "modules/WindowsDisks.qml", installable: true },
    { id: "usb-windows", group: "Windows", title: root.t("Periféricos en Windows"), hint: root.onOmarchy ? root.t("SUPER + ALT + U: devolver todo a Linux") : "", source: "modules/UsbWindows.qml", installable: true },
    { id: "web-devices", group: root.t("Navegador"), title: root.t("Periféricos en navegador"), source: "modules/WebDevices.qml", installable: true },
    { id: "extras", group: root.onOmarchy ? "Omarchy" : root.t("Sistema"), title: root.t("Extras"), switchable: false },
    { id: "disk-tiles", parent: "extras", title: root.t("Discos en mosaicos"), source: "modules/DiskTiles.qml", installable: true },
    { id: "exe-icons", parent: "extras", title: root.t("Iconos de .exe"), source: "modules/ExeIcons.qml", installable: true },
    { id: "exe-proton", parent: "extras", title: root.t("Abrir .exe con Proton"), source: "modules/ExeProton.qml", installable: true },
    { id: "proton-saves", parent: "extras", title: root.t("Copias de Proton"), source: "modules/ProtonSaves.qml" },
    { id: "cleanup", parent: "extras", title: root.t("Limpieza"), source: "modules/Cleanup.qml", switchable: false },
    { id: "network-ip", parent: "extras", title: root.t("Red por adaptador"), source: "modules/NetworkIp.qml", installable: true },
    { id: "plugins", group: "Omarchy", title: root.t("Plugins"), source: "modules/Plugins.qml", switchable: false }
  ]

  // Both levels use the same list delegate and ModuleButton below.
  // A module the backend reports as unavailable on this system is left out;
  // a status without `available` (older backend) shows everything.
  readonly property var listModules: modules.filter(function(module) {
    return (current === null ? !module.parent : current.id === "extras" && module.parent === "extras")
      && root.moduleAvailable(module.id)
  })
  // Omarchy unless the backend says otherwise.
  readonly property bool onOmarchy: !(status && status.platform && status.platform.omarchy === false)
  function moduleAvailable(id) {
    return id === "windows-vm" ? moduleStatus(id).available === true : moduleStatus(id).available !== false
  }
  readonly property string toolPath: decodeURIComponent(String(Qt.resolvedUrl("bin/omarchy-tool")).replace(/^file:\/\//, ""))
  property var status: ({})
  property var translations: ({})
  readonly property string language: (Quickshell.env("LC_ALL") || Quickshell.env("LC_MESSAGES") || Quickshell.env("LANG") || Qt.locale().name).toLowerCase().split(/[_.-]/)[0] === "es" ? "es" : "en"
  function t(source) {
    var catalog = translations[language] || ({})
    return catalog[source] || source
  }
  FileView {
    path: root.toolPath.replace(/\/bin\/omarchy-tool$/, "/i18n/messages.json")
    onLoaded: { try { root.translations = JSON.parse(text()) } catch (e) { root.translations = ({}) } }
  }
  property string error: ""
  property bool busy: false
  property string feedback: ""
  property var activeAction: []
  property var pendingFeedback: null
  property bool refreshPending: false
  property var queue: []
  property var current: null
  // Keyboard cursor on the list (-1: none until an arrow key is pressed).
  property int cursorIndex: -1
  // Modules set this while a text field has focus so typed keys reach it.
  property bool typing: false

  function moduleStatus(id) {
    var mods = status && status.modules ? status.modules : null
    return mods && mods[id] ? mods[id] : ({})
  }

  function openModule(module) {
    error = ""
    feedback = ""
    current = module
    cursorIndex = -1
  }

  function moveCursor(delta) {
    if (listModules.length === 0) return
    cursorIndex = cursorIndex < 0 ? 0 : Math.max(0, Math.min(listModules.length - 1, cursorIndex + delta))
  }

  function back() {
    error = ""
    typing = false
    current = current && current.parent ? modules.filter(function(module) { return module.id === "extras" })[0] : null
    cursorIndex = -1
  }

  // Run `omarchy-tool <args...>`, then refresh. Actions run one at a time in
  // order so quick clicks can't race each other on the config file.
  function run(args) {
    queue = queue.concat([args])
    pump()
  }

  readonly property bool rdpRunning: rdpProc.running
  function launchWindows() {
    if (rdpRunning) return
    error = ""
    rdpProc.command = [toolPath, "windows-vm", "launch"]
    rdpProc.running = true
  }

  function runRdp(user, password) {
    if (rdpRunning) return
    error = ""
    var args = [toolPath, "windows-vm", "rdp", user]
    if (password !== "") args.push("--stdin")
    rdpProc.password = password
    rdpProc.command = args
    rdpProc.running = true
  }

  function refresh() {
    if (statusProc.running) refreshPending = true
    else statusProc.running = true
  }

  function isSwitch(args) {
    return args.length > 1 && ["enable", "disable", "on", "off"].indexOf(args[1]) !== -1
  }

  function actionTitle(args) {
    var module = root.modules.filter(function(m) { return m.id === args[0] })[0]
    return module ? module.title : "Omarchy Tool"
  }

  function diskTilesMessage() {
    var state = root.moduleStatus("disk-tiles")
    if (!state.enabled) return ""
    if (state.applied !== true) return root.t("La instalación necesita atención. Consulta el error.")
    if (state.ready) return root.t("Vista lista para usar.")
    if (state.restartRequired) return root.t("Instalado. Cierra Archivos y vuelve a abrirlo para cargar la vista.")
    return root.t("Instalado. Abre Archivos para ver Este equipo.")
  }

  function completeFeedback(readable) {
    if (root.pendingFeedback === null) return
    var done = root.pendingFeedback
    var title = root.actionTitle(done.args)
    var state = root.moduleStatus(done.args[0])
    if (done.exitCode !== 0 || !readable || state.applied === false || state.error) {
      root.feedback = root.t("No se pudo completar %1.").replace("%1", title)
      if (root.error === "") root.error = root.t("Consulta el estado antes de volver a intentarlo.")
    } else if (done.args[0] === "plugins") {
      root.feedback = root.t("Estado del plugin actualizado.")
    } else if (done.args[0] === "proton-saves") {
      root.feedback = root.t(done.args[1] === "disable" || done.args[1] === "off" ? "Copia automática desactivada." : "Copia automática activada.")
    } else if (done.args[1] === "disable" || done.args[1] === "off") {
      root.feedback = root.t("%1 desactivado. Limpieza terminada.").replace("%1", title)
    } else if (done.args[0] === "disk-tiles") {
      root.feedback = root.diskTilesMessage()
    } else if (done.args[0] === "exe-proton") {
      root.feedback = root.t("Proton activado. Si necesita descargar GE-Proton, recibirás otro aviso cuando esté listo.")
    } else {
      root.feedback = root.t("%1 activado. Cambio aplicado.").replace("%1", title)
    }
    root.pendingFeedback = null
    root.busy = false
    Qt.callLater(root.pump)
  }

  function pump() {
    if (actionProc.running || pendingFeedback !== null) return
    if (queue.length === 0) {
      quitIfIdle()
      return
    }
    var next = queue[0]
    queue = queue.slice(1)
    busy = true
    activeAction = next
    if (next[0] === "proton-saves") {
      feedback = root.t(next[1] === "disable" ? "Copia automática desactivada." : "Copia automática activada.")
    } else if (root.isSwitch(next)) {
      feedback = root.t(next[1] === "disable" || next[1] === "off"
        ? "Desactivando %1 y retirando sus cambios…" : "Preparando y activando %1…").replace("%1", root.actionTitle(next))
    }
    actionProc.command = [toolPath].concat(next)
    actionProc.running = true
  }

  function syncOpenedState() {
    if (opened) refresh()
    else { current = null; back() }
  }
  onOpenedChanged: syncOpenedState()

  Component.onCompleted: syncOpenedState()

  Process {
    id: statusProc
    command: [root.toolPath, "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          root.status = JSON.parse(text)
          if (!root.refreshPending) root.completeFeedback(true)
        } catch (e) {
          root.error = root.t("No se pudo leer el estado del plugin")
          if (!root.refreshPending) root.completeFeedback(false)
        }
      }
    }
    onExited: {
      if (root.refreshPending) {
        root.refreshPending = false
        Qt.callLater(function() { statusProc.running = true })
      }
    }
  }

  Timer {
    interval: 2000
    repeat: true
    running: root.opened && (root.moduleStatus("disk-tiles").enabled === true
      || root.moduleStatus("usb-windows").vmInstalled === true)
    onTriggered: if (!root.busy && !statusProc.running) root.refresh()
  }

  Process {
    id: rdpProc
    property string password: ""
    stdinEnabled: true
    onStarted: {
      if (password !== "") write(password + "\n")
      password = ""
    }
    stderr: StdioCollector {
      id: rdpStderr
      waitForEnd: true
    }
    onExited: function(exitCode) {
      password = ""
      if (exitCode !== 0) root.error = rdpStderr.text.trim().replace(/^omarchy-tool: /, "")
      root.refresh()
      Qt.callLater(root.quitIfIdle)
    }
  }

  Process {
    id: actionProc
    stderr: StdioCollector {
      id: actionStderr
      waitForEnd: true
    }
    onRunningChanged: if (running) root.error = ""
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        var stderr = actionStderr.text.trim()
        if (root.activeAction[0] === "cleanup") {
          // The CLI prints command diagnostics before its translated summary.
          var summary = /(?:^|\n)omarchy-tool: ([^\n]+)$/.exec(stderr)
          root.error = summary ? summary[1] : root.t("No se pudo completar la limpieza.")
        } else {
          root.error = stderr.replace(/^omarchy-tool: /, "")
        }
      }
      if (root.isSwitch(root.activeAction)) {
        root.pendingFeedback = { args: root.activeAction.slice(), exitCode: exitCode }
      } else root.busy = false
      root.refresh()
      Qt.callLater(root.pump)
    }
  }

  FloatingWindow {
    id: panelWindow
    visible: true
    onClosed: root.close()
    implicitWidth: 520
    implicitHeight: 720
    title: "Omarchy Tool"
    color: "transparent"

    BorderSurface {
      anchors.fill: parent
      color: root.contentBackground
      borderSpec: root.windowBorderSpec

      KeyboardPanel {
        id: panel
        anchors.fill: parent
        owner: root
        open: root.opened
        focusTarget: keyCatcher

        PanelKeyCatcher {
          id: keyCatcher
          anchors.fill: parent
          anchors.margins: Style.spacing.panelPadding
          blocked: root.typing
          // Esc steps back to the list first, then closes.
          onCloseRequested: root.current ? root.back() : root.close()
          onMoveRequested: function(dx, dy) { root.moveCursor(dy !== 0 ? dy : dx) }
          onActivateRequested: if (root.listModules.length > 0) root.openModule(root.listModules[Math.max(0, root.cursorIndex)])

          Flickable {
            anchors.fill: parent
            contentHeight: column.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
              id: column
              width: parent.width
              spacing: Style.spacing.sm

            Item {
              width: parent.width
              implicitHeight: Math.max(backButton.implicitHeight, title.implicitHeight)

              Button {
                id: backButton
                visible: root.current !== null
                iconText: "←"
                foreground: root.contentForeground
                backdrop: root.contentBackground
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                onClicked: root.back()
              }

              Text {
                id: title
                textFormat: Text.PlainText
                text: root.current ? root.current.title : "Omarchy Tool"
                color: root.contentForeground
                font.pixelSize: Style.font.title
                font.bold: true
                anchors.left: root.current ? backButton.right : parent.left
                anchors.leftMargin: root.current ? Style.spacing.labelGap : 0
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            PanelSeparator {
              foreground: root.contentForeground
              backdrop: root.contentBackground
            }

            // List: one button per module, a header where a group starts.
            Repeater {
              model: root.listModules

              Column {
                required property var modelData
                required property int index
                readonly property bool on: root.moduleStatus(modelData.id).enabled === true
                readonly property bool groupStart: !root.current && (index === 0 || root.listModules[index - 1].group !== modelData.group)
                width: column.width
                spacing: Style.spacing.md

                PanelSectionHeader {
                  visible: parent.groupStart
                  text: String(modelData.group || "").toUpperCase()
                  foreground: root.contentForeground
                  backdrop: root.contentBackground
                  topPadding: parent.index === 0 ? Math.ceil(fontSize * 0.15) : Style.spacing.lg
                }

                ModuleButton {
                  width: parent.width
                  title: modelData.title
                  hint: root.busy && root.activeAction[0] === modelData.id ? root.feedback
                    : modelData.id === "disk-tiles" ? root.diskTilesMessage() : modelData.hint || ""
                  checked: parent.on
                  switchable: modelData.switchable !== false
                  installable: modelData.installable === true
                  actionText: root.busy && root.activeAction[0] === modelData.id
                    ? root.t(root.activeAction[1] === "enable" ? "Instalando…" : "Aplicando…")
                    : root.t(parent.on ? "Desinstalar" : "Instalar")
                  hasCursor: root.cursorIndex === parent.index
                  onClicked: root.openModule(modelData)
                  onToggled: if (!root.busy) root.run([modelData.id, parent.on ? "disable" : "enable"])
                }
              }
            }

            // Page: the open module.
            Loader {
              width: parent.width
              // A Loader keeps the size of the page it last held; hidden, the
              // Column leaves no gap, so the list shrinks back after a page.
              visible: active
              height: active && item ? item.implicitHeight : 0
              active: root.current !== null && root.current.id !== "extras"
              source: active ? Qt.resolvedUrl(root.current.source) : ""
              onLoaded: {
                var id = root.current.id
                item.tool = root
                item.status = Qt.binding(function() { return root.moduleStatus(id) })
              }
            }

            Text {
              textFormat: Text.PlainText
              visible: root.feedback !== ""
              text: root.feedback
              color: root.contentForeground
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.Wrap
              width: parent.width
            }

            Text {
              textFormat: Text.PlainText
              visible: root.error !== ""
              text: root.error
              color: Commons.Color.readableAccent(Commons.Color.urgent, root.contentBackground)
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.Wrap
              width: parent.width
            }
            }
          }
        }
      }
    }
  }

  // The action runs `<module> enable|disable`; the rest of the row opens its page.
  component ModuleButton: BorderSurface {
    id: entry

    property string title: ""
    property string hint: ""
    property bool checked: false
    property bool switchable: true
    property bool installable: false
    property string actionText: ""
    property bool hasCursor: false
    readonly property color fg: root.contentForeground
    readonly property color fillBackdrop: Commons.Color.composite(color, root.contentBackground)
    readonly property bool hot: hasCursor || mouse.containsMouse
    readonly property string themeState: mouse.pressed ? "pressed" : activeFocus ? "focus"
      : hot ? "hover-cursor" : checked ? "selected" : "normal"
    readonly property var spec: Border.controlSpec(themeState)

    signal clicked()
    signal toggled()

    activeFocusOnTab: true
    Keys.onReturnPressed: entry.clicked()
    Keys.onEnterPressed: entry.clicked()
    Keys.onSpacePressed: if (!root.busy) entry.switchable ? entry.toggled() : entry.clicked()

    implicitHeight: Math.max(Style.spacing.popupRowHeight,
      Math.max(installable ? installButton.implicitHeight : toggle.implicitHeight, labels.implicitHeight)
      + 2 * Style.spacing.controlPaddingY)
    radius: Style.cornerRadius
    color: Style.controlFill(themeState)
    borderSpec: spec

    Behavior on color { ColorAnimation { duration: 100 } }

    MouseArea {
      id: mouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: entry.clicked()
    }

    Column {
      id: labels
      anchors.left: parent.left
      anchors.right: entry.installable ? installButton.left : entry.switchable ? toggle.left : chevron.left
      anchors.leftMargin: entry.borderLeft + Style.spacing.rowPaddingX
      anchors.rightMargin: Style.spacing.controlGap
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.spacing.xs

      Text {
        textFormat: Text.PlainText
        text: entry.title
        color: Style.controlText(entry.themeState, entry.fg, entry.fillBackdrop)
        font.pixelSize: Style.font.subtitle
        font.bold: true
        elide: Text.ElideRight
        width: parent.width
      }

      Text {
        textFormat: Text.PlainText
        visible: entry.hint !== ""
        text: entry.hint
        color: Commons.Color.readableBlend(entry.fg, entry.fillBackdrop, 0.65)
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
        width: parent.width
      }
    }

    Text {
      id: chevron
      visible: !entry.switchable
      textFormat: Text.PlainText
      text: "›"
      color: Commons.Color.readableBlend(entry.fg, entry.fillBackdrop, 0.65)
      font.pixelSize: Style.font.subtitle
      anchors.right: parent.right
      anchors.rightMargin: entry.borderRight + Style.spacing.rowPaddingX
      anchors.verticalCenter: parent.verticalCenter
    }

    ToggleSwitch {
      id: toggle
      visible: entry.switchable && !entry.installable
      checked: entry.checked
      busy: root.busy
      cursorRing: false
      foreground: entry.fg
      backdrop: entry.fillBackdrop
      anchors.right: parent.right
      anchors.rightMargin: entry.borderRight + Style.spacing.rowPaddingX
      anchors.verticalCenter: parent.verticalCenter
      onToggled: entry.toggled()
    }

    Button {
      id: installButton
      visible: entry.installable
      enabled: !root.busy
      bordered: true
      foreground: entry.fg
      backdrop: entry.fillBackdrop
      text: entry.actionText
      anchors.right: parent.right
      anchors.rightMargin: entry.borderRight + Style.spacing.rowPaddingX
      anchors.verticalCenter: parent.verticalCenter
      onClicked: entry.toggled()
    }
  }
}
