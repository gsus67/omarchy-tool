import QtQuick
import Quickshell
import qs.Commons as Commons

ShellRoot {
  ToolPanel {
    barForeground: Commons.Color.foreground
    windowBackground: Commons.Color.background
    windowBorderSpec: Commons.Border.popupSpec()
  }
}
