import QtQuick
import Quickshell
import Quickshell.Io
import "Commons" as Commons
import "Ui" as Ui

ShellRoot {
  id: root

  property Item borderProbe: Ui.BorderSurface {
    width: 24
    height: 24
    borderSpec: Commons.Border.popupSpec()
  }

  property Item controlProbe: Ui.Button {
    width: 120
    height: 28
    active: true
    bordered: true
    text: "Selected control"
  }

  // Test the actual scene geometry, including the ancestor clips used to
  // keep a translucent fill from blending with a border underneath it.
  function borderCovers(item, surface, x, y) {
    if (!item.visible || (item.clip && !item.contains(item.mapFromItem(surface, x, y)))) return false
    if (item.objectName === "outerBorder")
      return item.contains(item.mapFromItem(surface, x, y))
    return item.children.some(child => borderCovers(child, surface, x, y))
  }

  function borderGradient(item) {
    if (item.objectName === "outerBorder") return item.gradient
    for (const child of item.children) {
      const gradient = borderGradient(child)
      if (gradient) return gradient
    }
    return null
  }

  function contrastStates() {
    const states = ["normal", "hover-cursor", "pressed", "selected", "focus", "disabled"]
    const palettePairs = [
      { foreground: "#ddf7ff", background: "#0b0c16" },
      { foreground: "#24243a", background: "#fffdf7" }
    ]
    const failures = []
    for (const palette of palettePairs) {
      Commons.Color.loadColors('foreground = "' + palette.foreground + '"\nbackground = "' + palette.background + '"')
      // Deliberately tint every fill with the same color as its text.
      Commons.Color.loadShell("[controls]\n"
        + states.filter(state => state !== "disabled").map(state =>
          state + '-color = "foreground"\n' + state + "-fill-alpha = 0.95\n").join(""))
      for (const state of states) {
        const fill = Commons.Style.controlFill(state)
        const backdrop = Commons.Color.composite(fill, Commons.Color.background)
        const text = Commons.Style.controlText(state, Commons.Color.foreground, backdrop)
        if (Commons.Color.contrastRatio(Commons.Color.composite(text, backdrop), backdrop) < 4.5)
          failures.push(palette.background + " " + state)
      }
    }
    return failures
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
    var renderedGradient = borderGradient(borderProbe)
    var mutedRed = Math.round(Commons.Color.muted.r * 255)
    var selection = Commons.Color.composite(Commons.Color.selectionTint, Commons.Color.background)
    var selectionRed = Math.round(selection.r * 255)
    var selectionGreen = Math.round(selection.g * 255)
    var selectionBlue = Math.round(selection.b * 255)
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
      selectedBorderCoversCenter: borderCovers(controlProbe, controlProbe, 60, 14),
      popupBorderCoversCenter: borderCovers(borderProbe, borderProbe, 12, 12),
      popupBorderCoversEdge: borderCovers(borderProbe, borderProbe, 0.5, 12),
      stateRetryInterval: Commons.Color.stateRetry.interval,
      shellRetryInterval: Commons.Color.shellRetry.interval,
      omarchyPresent: Commons.Color.omarchyPresent
    }))
    console.info("CONTRAST_PROBE=" + JSON.stringify(contrastStates()))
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
