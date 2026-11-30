import QtQuick
import Quickshell
import Quickshell.Io

Scope {
  id: root

  readonly property string pluginDir: decodeURIComponent(String(Qt.resolvedUrl("..")).replace(/^file:\/\//, "")).replace(/\/+$/, "")
  readonly property string toolPath: pluginDir + "/bin/omarchy-tool"
  readonly property string dataHome: Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share"
  readonly property string stateDir: Quickshell.env("OMARCHY_TOOL_STATE_DIR") || dataHome + "/omarchy-tool"
  readonly property string uninstallerPath: stateDir + "/uninstall.sh"

  Process {
    id: installer
    command: [root.toolPath, "install"]
    onExited: session.running = true
  }

  Process {
    id: session
    command: [root.toolPath, "session"]
  }

  Process {
    id: updater
    command: [root.toolPath, "self-update"]
  }

  Timer {
    interval: 2 * 60 * 1000
    running: true
    onTriggered: {
      updater.running = true
      updateTimer.start()
    }
  }

  Timer {
    id: updateTimer
    interval: 6 * 60 * 60 * 1000
    repeat: true
    onTriggered: if (!updater.running) updater.running = true
  }

  Component.onCompleted: installer.running = true
  Component.onDestruction: Quickshell.execDetached([
    "bash", "-c", 'sleep 3; [ -f "$1" ] && exec bash "$1" "$2"',
    "omarchy-tool-cleanup", root.uninstallerPath, root.pluginDir
  ])
}
