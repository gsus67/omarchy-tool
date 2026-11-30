import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import qs.Ui as Ui

ShellRoot {
  id: root

  property Item borderProbe: Ui.BorderSurface {
    width: 24
    height: 24
    borderSpec: Commons.Border.popupSpec()
  }

  function reportTheme() {
    var popup = Commons.Border.popupSpec()
    borderProbe.borderSpec = popup
    var normal = Commons.Border.controlSpec("normal")
    var hover = Commons.Border.controlSpec("hover-cursor")
    var selected = Commons.Border.controlSpec("selected")
    var alpha = Commons.Color.themeColor("#abcdef40", "#000000", 1, {})
    var argb = Commons.Color.themeColor("0x80123456", "#000000", 1, {})
    var rgbHex = Commons.Color.themeColor("0x123456", "#000000", 1, {})
    var renderedGradient = null
    for (var childIndex = 0; childIndex < borderProbe.children.length; childIndex++) {
      if (borderProbe.children[childIndex].objectName === "outerBorder")
        renderedGradient = borderProbe.children[childIndex].gradient
    }
    var mutedRed = Math.round(Commons.Color.muted.r * 255)
    var selectionRed = Math.round(Commons.Color.selection.r * 255)
    var selectionGreen = Math.round(Commons.Color.selection.g * 255)
    var selectionBlue = Math.round(Commons.Color.selection.b * 255)
    var hoverFillRed = Math.round(Commons.Color.controlHoverFill.r * 255)
    var hoverFillAlpha = Math.round(Commons.Color.controlHoverFill.a * 255)
    var gradientCommentTrimmed = Commons.Color.shellValues["hyprland.active-border"]
      === "#11223340 #44556680 #778899c0 45deg"
    var quotedHash = Commons.Color.shellValues["hyprland.note"]

    for (var i = 0; i < 6; i++) {
      Commons.Color.retryStateTheme()
      Commons.Color.retryShellTheme()
    }
    Commons.Color.stateRetry.stop()
    Commons.Color.shellRetry.stop()

    console.info("THEME_PROBE=" + JSON.stringify({
      popupStops: popup.colors.length,
      renderedPopupStops: renderedGradient && renderedGradient.stops ? renderedGradient.stops.length : 0,
      renderedMiddleRed: renderedGradient && renderedGradient.stops.length > 1
        ? Math.round(renderedGradient.stops[1].color.r * 255) : -1,
      popupAngle: popup.angle,
      gradientCommentTrimmed: gradientCommentTrimmed,
      quotedHash: quotedHash,
      popupFirstAlpha: Math.round(popup.colors[0].a * 255),
      popupMiddleRed: popup.colors.length > 1 ? Math.round(popup.colors[1].r * 255) : -1,
      popupLastAlpha: Math.round(popup.colors[popup.colors.length - 1].a * 255),
      normalRed: Math.round(normal.colors[0].r * 255),
      hoverBlue: Math.round(hover.colors[0].b * 255),
      hoverAlpha: Math.round(hover.colors[0].a * 255),
      selectedAlpha: Math.round(selected.colors[0].a * 100),
      hexAlpha: Math.round(alpha.a * 255),
      argbAlpha: Math.round(argb.a * 255),
      argbRed: Math.round(argb.r * 255),
      rgbHexAlpha: Math.round(rgbHex.a * 255),
      rgbHexBlue: Math.round(rgbHex.b * 255),
      mutedRed: mutedRed,
      selectionRed: selectionRed,
      selectionGreen: selectionGreen,
      selectionBlue: selectionBlue,
      hoverFillRed: hoverFillRed,
      hoverFillAlpha: hoverFillAlpha,
      stateRetryInterval: Commons.Color.stateRetry.interval,
      shellRetryInterval: Commons.Color.shellRetry.interval,
      omarchyPresent: Commons.Color.omarchyPresent
    }))
    Qt.quit()
  }

  readonly property string fixture: Quickshell.env("OMARCHY_TOOL_THEME_FIXTURE") || ""

  // Without a fixture: let the theme lookup settle on its own, then say
  // whether it is still retrying.
  Timer {
    interval: 2500
    running: root.fixture === ""
    onTriggered: {
      console.info("THEME_PROBE=" + JSON.stringify({
        omarchyPresent: Commons.Color.omarchyPresent,
        stateRetryRunning: Commons.Color.stateRetry.running,
        shellRetryRunning: Commons.Color.shellRetry.running
      }))
      Qt.quit()
    }
  }

  FileView {
    path: root.fixture
    printErrors: false

    onLoaded: {
      Commons.Color.loadShell(text())
      root.reportTheme()
    }

    onLoadFailed: {
      if (root.fixture === "") return
      console.error("THEME_PROBE_LOAD_FAILED")
      Qt.exit(2)
    }
  }
}
