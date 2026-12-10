import QtQuick
import Quickshell
import Quickshell.Io
// The shell has different qs.Commons and qs.Ui APIs. Resolve the app kit
// here by path so loading the panel from another shell uses the same types.
import "Commons"
import "Commons" as Commons
import "Ui"
import "Ui/progress.js" as Progress

// GFA Tool standalone window. It opens on the System tab; a module
// button opens that module's own page.
//
// All state and side effects live in bin/gfa-tool; this file only shows
// `gfa-tool status` and runs module actions. Each module's page is a QML
// file under modules/ that receives `status` (its slice of the status JSON)
// and calls `tool.run([...])`. Every module reports `status.enabled` and has
// `enable`/`disable` actions for its list control. Add a module by listing it
// in `modules` below.
Scope {
  id: root
  property string ipcTarget: "gfa-tool"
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
      // Quickshell's QML engine lacks the flat-map array helper, so reduce+concat is used.
      return root.availableTabs().reduce(function(ids, tab) {
        return ids.concat(root.tabModules(tab.id).map(function(module) { return module.id }))
      }, []).join(",")
    }
    function tab(): string { return root.shownTabId() }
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

  readonly property var tabs: [
    { id: "omarchy", title: root.t("Sistema") },
    { id: "windows", title: root.t("VM de Windows") }
  ]
  property string currentTab: "omarchy"

  // Modules appear in this order within their tabs.
  readonly property var modules: [
    { id: "disk-tiles", tab: "omarchy", title: root.t("Discos en mosaicos"), source: "modules/DiskTiles.qml", installable: true },
    { id: "exe-icons", tab: "omarchy", title: root.t("Iconos de .exe"), source: "modules/ExeIcons.qml", installable: true },
    { id: "exe-proton", tab: "omarchy", title: root.t("Abrir .exe con Proton"), source: "modules/ExeProton.qml", installable: true },
    { id: "proton-saves", tab: "omarchy", title: root.t("Copias de Proton"), source: "modules/ProtonSaves.qml" },
    { id: "cleanup", tab: "omarchy", title: root.t("Limpieza"), source: "modules/Cleanup.qml", switchable: false },
    { id: "network-ip", tab: "omarchy", title: root.t("Red por adaptador"), source: "modules/NetworkIp.qml", installable: true },
    { id: "ssh-port", tab: "omarchy", title: root.t("Puerto SSH"), source: "modules/SshPort.qml", switchable: false },
    { id: "plugins", tab: "omarchy", title: root.t("Plugins"), source: "modules/Plugins.qml", switchable: false },
    { id: "web-devices", tab: "omarchy", title: root.t("Periféricos en navegador"), source: "modules/WebDevices.qml", installable: true },
    { id: "windows-vm", tab: "windows", title: root.t("Máquina virtual de Windows"), source: "modules/WindowsVm.qml", switchable: false },
    { id: "windows-disks", tab: "windows", title: root.t("Discos en Windows"), source: "modules/WindowsDisks.qml", installable: true },
    { id: "usb-windows", tab: "windows", title: root.t("Periféricos en Windows"), hint: root.onOmarchy && root.compositor === "hyprland" ? root.t("SUPER + ALT + U: devolver todo a Linux") : "", source: "modules/UsbWindows.qml", installable: true }
  ]

  // Headings over the System tab list. Each lists its modules in the order
  // above; the Windows VM tab has no headings.
  readonly property var sections: [
    { tab: "omarchy", title: root.t("Windows y Proton"), ids: ["disk-tiles", "exe-icons", "exe-proton", "proton-saves"] },
    { tab: "omarchy", title: root.t("Sistema"), ids: ["cleanup", "network-ip", "ssh-port"] },
    { tab: "omarchy", title: root.t("Extensiones"), ids: ["plugins", "web-devices"] }
  ]
  function sectionTitle(moduleId) {
    var section = sections.filter(function(s) { return s.ids.indexOf(moduleId) >= 0 })[0]
    return section ? section.title : ""
  }

  // Row icon (Nerd Font code point) and one-line description per module.
  readonly property var moduleDetails: ({
    "disk-tiles": { icon: 0xF02CA, description: root.t("Muestra los discos como mosaicos en Archivos.") },
    "exe-icons": { icon: 0xF02E9, description: root.t("Archivos muestra el icono propio de cada .exe.") },
    "exe-proton": { icon: 0xF05B3, description: root.t("Abre .exe y .msi con doble clic.") },
    "proton-saves": { icon: 0xF0193, description: root.t("Guarda y recupera partidas y datos.") },
    "cleanup": { icon: 0xF00E2, description: root.t("Libera espacio de cachés y registros.") },
    "network-ip": { icon: 0xF0317, description: root.t("IP y DNS para cada adaptador.") },
    "ssh-port": { icon: 0xF08C0, description: root.t("Activa SSH y abre su puerto.") },
    "plugins": { icon: 0xF0431, description: root.t("Activa o desactiva tus plugins.") },
    "web-devices": { icon: 0xF0553, description: root.t("Dispositivos USB para páginas web.") },
    "windows-vm": { icon: 0xF0379, description: root.t("Crea, arranca y conecta Windows.") },
    "windows-disks": { icon: 0xF02CA, description: root.t("Comparte discos con Windows.") },
    "usb-windows": { icon: 0xF0553, description: root.t("Pasa dispositivos USB a Windows.") }
  })
  readonly property string iconFont: "JetBrainsMono Nerd Font"
  readonly property bool hasIconFont: Qt.fontFamilies().indexOf(iconFont) >= 0
  function moduleIcon(module) {
    var details = moduleDetails[module.id]
    if (hasIconFont && details) return String.fromCodePoint(details.icon)
    return module.title.charAt(0).toUpperCase()
  }

  // Hide unavailable modules and tabs that have no modules to show.
  // The ids string only notifies when it really changes, so status refreshes keep the
  // tab Repeater (and its focused tab) instead of rebuilding it.
  readonly property string visibleTabIds: availableTabs().map(function(tab) { return tab.id }).join(",")
  readonly property var visibleTabs: tabs.filter(function(tab) {
    return root.visibleTabIds.split(",").indexOf(tab.id) >= 0
  })
  readonly property var listModules: tabModules(shownTabId())

  function tabModules(tabId) {
    return modules.filter(function(module) {
      return module.tab === tabId && root.moduleAvailable(module.id)
    })
  }

  function availableTabs() {
    return tabs.filter(function(tab) { return root.tabModules(tab.id).length > 0 })
  }

  function shownTabId() {
    var available = availableTabs()
    if (available.some(function(tab) { return tab.id === currentTab })) return currentTab
    return available.length > 0 ? available[0].id : "omarchy"
  }

  function selectTab(tabId) {
    if (!availableTabs().some(function(tab) { return tab.id === tabId })) return
    currentTab = tabId
    current = null
    cursorIndex = -1
  }

  function cycleTab(delta) {
    var available = availableTabs()
    var shown = shownTabId()
    var index = available.findIndex(function(tab) { return tab.id === shown })
    var next = available[index + delta]
    if (next) selectTab(next.id)
  }

  // Omarchy unless the backend says otherwise.
  readonly property bool onOmarchy: !(status && status.platform && status.platform.omarchy === false)
  readonly property string compositor: (status && status.platform && status.platform.compositor) || ""
  // bin/distro.sh reads it once from os-release; shown beside the title.
  readonly property string distroName: status && status.platform && status.platform.distroName ? status.platform.distroName : ""
  readonly property bool distroUnsupported: !!(status && status.platform && status.platform.distro === "unknown")
  function moduleAvailable(id) {
    return id === "windows-vm" ? moduleStatus(id).available === true : moduleStatus(id).available !== false
  }
  readonly property string toolPath: decodeURIComponent(String(Qt.resolvedUrl("bin/gfa-tool")).replace(/^file:\/\//, ""))
  property var status: ({})
  property var translations: ({})
  readonly property string language: (Quickshell.env("LC_ALL") || Quickshell.env("LC_MESSAGES") || Quickshell.env("LANG") || Qt.locale().name).toLowerCase().split(/[_.-]/)[0] === "es" ? "es" : "en"
  function t(source) {
    var own = Object.prototype.hasOwnProperty
    var catalog = own.call(translations, language) ? translations[language] : null
    return catalog && own.call(catalog, source) && catalog[source] ? catalog[source] : source
  }
  FileView {
    path: root.toolPath.replace(/\/bin\/gfa-tool$/, "/i18n/messages.json")
    onLoaded: { try { root.translations = JSON.parse(text()) } catch (e) { root.translations = ({}) } }
  }
  property string error: ""
  property bool busy: false
  property string feedback: ""
  property var activeAction: []
  property var pendingFeedback: null
  // Progress of the running action (Ui/progress.js): step, percent, start time.
  property var progress: null
  property real progressNow: 0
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
    currentTab = module.tab
    current = module
    cursorIndex = -1
  }

  function moveCursor(delta) {
    if (listModules.length === 0) return
    cursorIndex = cursorIndex < 0 ? 0 : Math.max(0, Math.min(listModules.length - 1, cursorIndex + delta))
  }

  function back() {
    if (current === null) return
    error = ""
    typing = false
    current = null
    cursorIndex = -1
  }

  function resetView() {
    error = ""
    feedback = ""
    current = null
    currentTab = "omarchy"
    cursorIndex = -1
    typing = false
  }

  // Run `gfa-tool <args...>`, then refresh. Actions run one at a time in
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
    return module ? module.title : "GFA Tool"
  }

  function diskTilesMessage() {
    var state = root.moduleStatus("disk-tiles")
    if (!state.enabled) return ""
    if (state.applied !== true) return root.t("La instalación necesita atención. Consulta el error.")
    if (state.ready) return root.t("Vista lista para usar.")
    if (state.restartRequired) return root.t("Instalado. Cierra Archivos y vuelve a abrirlo para cargar la vista.")
    return root.t("Instalado. Abre Archivos para ver Este equipo.")
  }

  // Description of a list row. While its action runs the feedback replaces it,
  // but an empty feedback keeps the description so the row never shrinks.
  function rowHint(module) {
    return (root.busy && root.activeAction[0] === module.id ? root.feedback : "")
      || (module.id === "disk-tiles" ? root.diskTilesMessage() : "")
      || module.hint || (root.moduleDetails[module.id] || {}).description || ""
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
    progressNow = Date.now()
    // The feedback line already says what starts; the strip names the module.
    progress = Progress.start(progressNow, root.actionTitle(next))
    actionProc.command = [toolPath].concat(next)
    actionProc.running = true
  }

  function syncOpenedState() {
    if (opened) refresh()
    else resetView()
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
      if (exitCode !== 0) root.error = rdpStderr.text.trim().replace(/^(?:gfa|omarchy)-tool: /, "")
      root.refresh()
      Qt.callLater(root.quitIfIdle)
    }
  }

  // Steps and percent the action prints as "gfa-progress: <n|-> <step>".
  function progressLine(line) {
    progress = Progress.update(progress, line, root.t)
  }

  Timer {
    interval: 1000
    repeat: true
    running: root.opened && root.busy && root.progress !== null
    triggeredOnStart: true
    onTriggered: root.progressNow = Date.now()
  }

  Process {
    id: actionProc
    stdout: SplitParser {
      onRead: function(data) { root.progressLine(data) }
    }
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
          // Helpers older than v0.0.50 still say omarchy-tool.
          var summary = /(?:^|\n)(?:gfa|omarchy)-tool: ([^\n]+)$/.exec(stderr)
          root.error = summary ? summary[1] : root.t("No se pudo completar la limpieza.")
        } else {
          root.error = stderr.replace(/^(?:gfa|omarchy)-tool: /, "")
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
    // Preferred size for the standard toplevel on any compositor.
    implicitWidth: 560
    implicitHeight: 720
    // Never narrower than the content minimum plus the panel padding.
    minimumSize: Qt.size(Style.spacing.contentMinWidth + 2 * Style.spacing.panelPadding, 0)
    // bin/gfa-tool's Hyprland window rule matches this title.
    title: "GFA Tool"
    color: "transparent"

    BorderSurface {
      anchors.fill: parent
      color: root.contentBackground
      borderSpec: root.windowBorderSpec

      TapHandler {
        acceptedButtons: Qt.BackButton
        onTapped: root.back()
      }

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
          onMoveRequested: function(dx, dy) {
            if (dx !== 0 && root.current === null) root.cycleTab(dx)
            // ↑/↓ from a focused tab hand focus back, so Enter opens the marked module.
            if (dy !== 0 && root.current === null) keyCatcher.forceActiveFocus()
            if (dy !== 0) root.moveCursor(dy)
          }
          onActivateRequested: if (root.current === null && root.listModules.length > 0)
            root.openModule(root.listModules[Math.max(0, Math.min(root.cursorIndex, root.listModules.length - 1))])

          // Long operations: 4 px bar and one line pinned to the foot of the
          // panel, outside the scroll, with no popup and no focus.
          ProgressStrip {
            id: progressStrip
            visible: root.opened && root.busy && root.progress !== null
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            model: root.progress
            now: root.progressNow
            fallbackStep: root.t("Trabajando…")
            foreground: root.contentForeground
            backdrop: root.contentBackground
          }

          Flickable {
            id: scroller
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: progressStrip.visible ? progressStrip.top : parent.bottom
            anchors.bottomMargin: progressStrip.visible ? Style.spacing.sm : 0
            contentWidth: Math.max(width, column.width)
            contentHeight: column.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            // Between the minimum and maximum width, centred in the window.
            Column {
              id: column
              width: Math.max(Style.spacing.contentMinWidth, Math.min(Style.spacing.contentMaxWidth, scroller.width))
              x: Math.max(0, (scroller.width - width) / 2)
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
                text: root.current ? root.current.title : (root.distroName ? "GFA Tool · " + root.distroName : "GFA Tool")
                color: root.contentForeground
                font.pixelSize: Style.font.title
                font.bold: true
                anchors.left: root.current ? backButton.right : parent.left
                anchors.leftMargin: root.current ? Style.spacing.labelGap : 0
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
              }
            }

            PanelSeparator {
              foreground: root.contentForeground
              backdrop: root.contentBackground
            }

            Text {
              id: compositorNotice
              textFormat: Text.PlainText
              visible: root.current === null && root.compositor !== "" && root.compositor !== "hyprland"
              text: root.t("Los atajos y las reglas de ventana de Hyprland están desactivados.")
              color: Commons.Color.readableBlend(root.contentForeground, root.contentBackground, 0.65)
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.Wrap
              width: parent.width
            }

            // Modules that install packages are hidden on an unknown distribution.
            Text {
              textFormat: Text.PlainText
              visible: root.current === null && root.distroUnsupported
              // The backend names why (an ostree system has its own notice).
              text: root.t(root.status && root.status.platform && root.status.platform.distroNotice
                ? root.status.platform.distroNotice
                : "Distribución no compatible. Las funciones que instalan paquetes están desactivadas.")
              color: root.contentForeground
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.Wrap
              width: parent.width
            }

            PanelTabs {
              visible: root.current === null
              model: root.visibleTabs
              currentId: root.shownTabId()
              foreground: root.contentForeground
              backdrop: root.contentBackground
              onSelected: function(id) { root.selectTab(id) }
            }

            // List: one button per module in the selected tab.
            Column {
              visible: root.current === null
              width: parent.width
              spacing: Style.spacing.listGap

              Repeater {
                model: root.listModules

                Column {
                  required property var modelData
                  required property int index
                  readonly property bool on: root.moduleStatus(modelData.id).enabled === true
                  readonly property string section: root.sectionTitle(modelData.id)
                  // A heading starts each group; the list keeps one index per module for the cursor.
                  readonly property bool startsSection: section !== ""
                    && (index === 0 || root.sectionTitle(root.listModules[index - 1].id) !== section)
                  width: parent.width
                  spacing: Style.spacing.listGap

                  PanelSectionHeader {
                    visible: parent.startsSection
                    text: parent.section
                    topPadding: parent.index === 0 ? 0 : Style.spacing.groupGap
                    foreground: root.contentForeground
                    backdrop: root.contentBackground
                  }

                  ModuleButton {
                    width: parent.width
                    title: modelData.title
                    icon: root.moduleIcon(modelData)
                    iconFont: root.hasIconFont ? root.iconFont : ""
                    hint: root.rowHint(modelData)
                    checked: parent.on
                    switchable: modelData.switchable !== false
                    installable: modelData.installable === true
                    actionText: root.busy && root.activeAction[0] === modelData.id
                      ? root.t(root.activeAction[1] === "enable" ? "Instalando…" : "Aplicando…")
                      : root.t(parent.on ? "Desinstalar" : "Instalar")
                    statusText: modelData.installable === true && parent.on ? "● " + root.t("Instalado") : ""
                    hasCursor: root.cursorIndex === parent.index
                    onClicked: root.openModule(modelData)
                    onToggled: if (!root.busy) root.run([modelData.id, parent.on ? "disable" : "enable"])
                  }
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
              active: root.current !== null
              source: active ? Qt.resolvedUrl(root.current.source) : ""
              onLoaded: {
                var id = root.current.id
                item.tool = root
                item.status = Qt.binding(function() { return root.moduleStatus(id) })
              }
            }

            Text {
              textFormat: Text.PlainText
              // Always shown in full: the busy row elides it to one line.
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

  // A module row: icon, title and description, then its state and action.
  // The action runs `<module> enable|disable`; the rest of the row opens its page.
  // Hover changes the fill; keyboard focus (Tab or the arrow cursor) draws a
  // 2 px accent border. Being installed shows as a pill, not as a fill.
  component ModuleButton: BorderSurface {
    id: entry

    property string title: ""
    property string hint: ""
    property string icon: ""
    property string iconFont: ""
    property string statusText: ""
    property bool checked: false
    property bool switchable: true
    property bool installable: false
    property string actionText: ""
    property bool hasCursor: false
    readonly property color fg: root.contentForeground
    readonly property color fillBackdrop: Commons.Color.composite(color, root.contentBackground)
    readonly property color mutedText: Commons.Color.readableBlend(fg, fillBackdrop, 0.65)
    readonly property bool keyboardFocus: activeFocus || hasCursor
    readonly property string themeState: mouse.pressed ? "pressed" : mouse.containsMouse ? "hover-cursor" : "normal"
    readonly property var spec: keyboardFocus ? Border.controlSpec("focus") : Border.controlSpec("normal")

    signal clicked()
    signal toggled()

    activeFocusOnTab: true
    Keys.onReturnPressed: entry.clicked()
    Keys.onEnterPressed: entry.clicked()
    Keys.onSpacePressed: if (!root.busy) entry.switchable ? entry.toggled() : entry.clicked()

    implicitHeight: Math.max(hint !== "" ? Style.spacing.listRowHeight : Style.spacing.listRowHeightSingle,
      Math.max(installable ? installButton.implicitHeight : toggle.implicitHeight, labels.implicitHeight)
      + 2 * Style.spacing.listRowPaddingY)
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

    // Nerd Font glyph when the font is installed, otherwise the title's initial.
    Item {
      id: iconBox
      width: Style.spacing.listIconSize
      height: Style.spacing.listIconSize
      anchors.left: parent.left
      anchors.leftMargin: entry.borderLeft + Style.spacing.rowPaddingX
      anchors.verticalCenter: parent.verticalCenter

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: entry.icon
        color: entry.mutedText
        font.family: entry.iconFont !== "" ? entry.iconFont : Qt.application.font.family
        font.pixelSize: Style.font.heading
        font.bold: entry.iconFont === ""
      }
    }

    Column {
      id: labels
      anchors.left: iconBox.right
      anchors.right: pill.visible ? pill.left
        : entry.installable ? installButton.left : entry.switchable ? toggle.left : chevron.left
      anchors.leftMargin: Style.spacing.controlGap
      anchors.rightMargin: Style.spacing.controlGap
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.spacing.xxs

      Text {
        textFormat: Text.PlainText
        text: entry.title
        color: Style.controlText(entry.themeState, entry.fg, entry.fillBackdrop)
        font.pixelSize: Style.font.subtitle
        font.weight: Font.DemiBold
        elide: Text.ElideRight
        width: parent.width
      }

      Text {
        textFormat: Text.PlainText
        visible: entry.hint !== ""
        text: entry.hint
        color: entry.mutedText
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
        width: parent.width
      }
    }

    // "● Installed": a neutral pill, so state never looks like focus.
    Rectangle {
      id: pill
      visible: entry.statusText !== ""
      width: pillText.implicitWidth + 2 * Style.spacing.pillPaddingX
      height: pillText.implicitHeight + 2 * Style.spacing.pillPaddingY
      color: Commons.Color.alphaColor(entry.fg, 0.10)
      anchors.right: entry.installable ? installButton.left : entry.switchable ? toggle.left : chevron.left
      anchors.rightMargin: Style.spacing.controlGap
      anchors.verticalCenter: parent.verticalCenter

      Text {
        id: pillText
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: entry.statusText
        color: Commons.Color.readableColor(entry.fg, Commons.Color.composite(pill.color, entry.fillBackdrop))
        font.pixelSize: Style.font.bodySmall
      }
    }

    Text {
      id: chevron
      visible: !entry.switchable
      textFormat: Text.PlainText
      text: "›"
      color: entry.mutedText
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
