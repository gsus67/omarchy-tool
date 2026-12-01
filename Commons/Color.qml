pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
  id: root

  readonly property color defaultForeground: "#f2f2f2"
  readonly property color defaultBackground: "#181818"
  readonly property color defaultSurface: "#242424"
  readonly property color defaultAccent: "#7aa2f7"
  readonly property color defaultUrgent: "#f7768e"
  readonly property color defaultBorder: "#555555"

  property color paletteForeground: defaultForeground
  property color paletteBackground: defaultBackground
  property color paletteSurface: defaultSurface
  property color paletteAccent: defaultAccent
  property color paletteUrgent: defaultUrgent
  property color paletteBorder: defaultBorder
  property var shellValues: ({})

  property color foreground: defaultForeground
  property color background: defaultBackground
  property color surface: defaultSurface
  property color accent: defaultAccent
  property color activeBorder: defaultAccent
  property color urgent: defaultUrgent
  property color border: defaultBorder
  readonly property color muted: readableBlend(foreground, background, 0.65)
  property real popupBorderWidth: 0
  property var activeBorderPaint: ({ colors: [defaultAccent], angle: 0, direction: "horizontal" })
  property var popupBorderPaint: ({ colors: [defaultBorder], angle: 0, direction: "horizontal" })

  property color controlNormalText: foreground
  property color controlHoverText: foreground
  property color controlFocusText: foreground
  property color controlSelectedText: foreground
  property color controlPressedText: foreground
  property color controlNormalFill: surface
  property color controlHoverFill: alphaColor(muted, 0.18)
  property color controlFocusFill: alphaColor(accent, 0.28)
  property color controlSelectedFill: alphaColor(accent, 0.28)
  property color controlPressedFill: alphaColor(accent, 0.28)
  property color selectionTint: alphaColor(accent, 0.25)
  property color controlNormalBorder: border
  property color controlHoverBorder: border
  property color controlFocusBorder: accent
  property color controlSelectedBorder: border
  property var controlNormalBorderPaint: ({ colors: [defaultBorder], angle: 0, direction: "horizontal" })
  property var controlHoverBorderPaint: ({ colors: [defaultBorder], angle: 0, direction: "horizontal" })
  property var controlFocusBorderPaint: ({ colors: [defaultAccent], angle: 0, direction: "horizontal" })
  property var controlSelectedBorderPaint: ({ colors: [defaultBorder], angle: 0, direction: "horizontal" })
  property real controlNormalBorderWidth: 1
  property real controlHoverBorderWidth: 2
  property real controlFocusBorderWidth: 2
  property real controlSelectedBorderWidth: 2
  property real fontBaseSize: 12
  property real spacingScale: 1

  readonly property string home: Quickshell.env("HOME")
  readonly property string stateThemePath: home + "/.local/state/omarchy/current/theme"
  readonly property string configThemePath: home + "/.config/omarchy/current/theme"
  readonly property string stateShellPath: home + "/.local/state/omarchy/current/theme/shell.toml"
  readonly property string configShellPath: home + "/.config/omarchy/current/theme/shell.toml"
  property string themePath: stateThemePath
  readonly property string shellPath: themePath === stateThemePath ? stateShellPath : configShellPath
  property bool stateThemeExists: true
  property bool configThemeExists: false
  // Omarchy's own folder. Without it and without either theme folder (plain
  // Arch), no theme will appear, so the retries stop and the defaults stay.
  readonly property string omarchyPath: Quickshell.env("OMARCHY_PATH") || home + "/.local/share/omarchy"
  property bool omarchyPresent: true
  function themeless() { return !omarchyPresent && !stateThemeExists && !configThemeExists }
  function stopRetries() {
    stateRetry.stop()
    shellRetry.stop()
  }
  property bool fallbackCheckPending: false
  property int stateRetryAttempts: 0
  property int shellRetryAttempts: 0
  property bool shellFallbackApplied: false

  function mixColors(top, bottom, opacity) {
    return Qt.rgba(
      bottom.r + (top.r - bottom.r) * opacity,
      bottom.g + (top.g - bottom.g) * opacity,
      bottom.b + (top.b - bottom.b) * opacity,
      1
    )
  }

  function alphaColor(color, opacity) {
    return Qt.rgba(color.r, color.g, color.b, Math.max(0, Math.min(1, opacity)))
  }

  function composite(fill, backdrop) {
    return mixColors(fill, backdrop, fill.a)
  }

  function linearChannel(channel) {
    return channel <= 0.04045
      ? channel / 12.92
      : Math.pow((channel + 0.055) / 1.055, 2.4)
  }

  function luminance(color) {
    return 0.2126 * linearChannel(color.r)
      + 0.7152 * linearChannel(color.g)
      + 0.0722 * linearChannel(color.b)
  }

  function contrastRatio(first, second) {
    var firstLuminance = luminance(first)
    var secondLuminance = luminance(second)
    var lighter = Math.max(firstLuminance, secondLuminance)
    var darker = Math.min(firstLuminance, secondLuminance)
    return (lighter + 0.05) / (darker + 0.05)
  }

  function readableColor(preferred, backdrop, fallback) {
    if (contrastRatio(composite(preferred, backdrop), backdrop) >= 4.5) return preferred
    if (fallback && contrastRatio(composite(fallback, backdrop), backdrop) >= 4.5) return fallback
    var black = Qt.rgba(0, 0, 0, 1)
    var white = Qt.rgba(1, 1, 1, 1)
    return contrastRatio(white, backdrop) >= contrastRatio(black, backdrop) ? white : black
  }

  function readableBlend(top, bottom, initialOpacity) {
    for (var opacity = initialOpacity; opacity <= 1.001; opacity += 0.05) {
      var candidate = mixColors(top, bottom, Math.min(opacity, 1))
      if (contrastRatio(candidate, bottom) >= 4.5) return candidate
    }
    return readableColor(top, bottom)
  }

  function readableAccent(preferred, backdrop) {
    var visibleColor = composite(preferred, backdrop)
    var contrasting = readableColor(visibleColor, backdrop)
    for (var amount = 0; amount < 1; amount += 0.1) {
      var candidate = mixColors(contrasting, visibleColor, amount)
      if (contrastRatio(candidate, backdrop) >= 4.5) return candidate
    }
    return contrasting
  }

  function parseTomlSections(raw) {
    var values = {}
    var section = ""
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim()
      if (line === "" || line[0] === "#" || line[0] === ";") continue
      var sectionMatch = line.match(/^\[([A-Za-z0-9_.-]+)\]$/)
      if (sectionMatch) {
        section = sectionMatch[1]
        continue
      }
      var match = line.match(/^([A-Za-z0-9_-]+)\s*=\s*(.*?)\s*$/)
      if (!match) continue
      var value = stripTomlComment(match[2])
      if ((value[0] === '"' && value[value.length - 1] === '"')
          || (value[0] === "'" && value[value.length - 1] === "'"))
        value = value.slice(1, -1)
      if (section === "") values[match[1]] = value
      else values[section + "." + match[1]] = value
    }
    return values
  }

  function stripTomlComment(value) {
    var text = String(value || "")
    var quote = ""
    var escaped = false
    for (var i = 0; i < text.length; i++) {
      var character = text[i]
      if (quote !== "") {
        if (quote === '"' && character === "\\" && !escaped) {
          escaped = true
          continue
        }
        if (character === quote && !escaped) quote = ""
        escaped = false
        continue
      }
      if (character === '"' || character === "'") {
        quote = character
        continue
      }
      if (i > 0 && /\s/.test(text[i - 1]) && (character === ";" || character === "#")) {
        if (character === "#"
            && /^#[0-9A-Fa-f]{6}(?:[0-9A-Fa-f]{2})?(?=\s|$)/.test(text.slice(i))) {
          continue
        }
        return text.slice(0, i).trim()
      }
    }
    return text.trim()
  }

  function numberValue(value, fallback, minimum, maximum) {
    if (value === undefined || value === null || value === "") return fallback
    var parsed = Number(value)
    if (!isFinite(parsed)) return fallback
    parsed = Math.max(minimum, parsed)
    return maximum === undefined ? parsed : Math.min(maximum, parsed)
  }

  function booleanValue(value, fallback) {
    if (value === undefined || value === null || value === "") return fallback
    var normalized = String(value).trim().toLowerCase()
    if (normalized === "true") return true
    if (normalized === "false") return false
    return fallback
  }

  function shellNumber(key, fallback, minimum) {
    return numberValue(shellValues[key], fallback, minimum)
  }

  function shellBoolean(key, fallback) {
    return booleanValue(shellValues[key], fallback)
  }

  function resolveReference(value, values) {
    var resolved = String(value || "")
    var seen = {}
    while (/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(resolved)
           && values[resolved] !== undefined && !seen[resolved]) {
      seen[resolved] = true
      resolved = String(values[resolved])
    }
    return resolved
  }

  function paintDirection(angle) {
    var normalized = ((angle % 360) + 360) % 360
    if (normalized < 22.5 || normalized >= 337.5
        || (normalized >= 157.5 && normalized < 202.5)) return "horizontal"
    if ((normalized >= 67.5 && normalized < 112.5)
        || (normalized >= 247.5 && normalized < 292.5)) return "vertical"
    return (normalized < 90 || (normalized >= 180 && normalized < 270))
      ? "diagonalDown" : "diagonalUp"
  }

  function colorFromHex(hex, hasAlpha, opacity) {
    var alpha = hasAlpha ? parseInt(hex.slice(6, 8), 16) / 255 : 1
    return Qt.rgba(
      parseInt(hex.slice(0, 2), 16) / 255,
      parseInt(hex.slice(2, 4), 16) / 255,
      parseInt(hex.slice(4, 6), 16) / 255,
      alpha * Math.max(0, Math.min(1, opacity))
    )
  }

  function colorToken(token, opacity) {
    var text = String(token || "").trim()
    var hex = text.match(/^#([0-9A-Fa-f]{6})([0-9A-Fa-f]{2})?$/)
    if (hex) return colorFromHex(hex[1] + (hex[2] || ""), hex[2] !== undefined, opacity)

    hex = text.match(/^0x([0-9A-Fa-f]{2})([0-9A-Fa-f]{6})$/i)
    if (hex) return colorFromHex(hex[2] + hex[1], true, opacity)

    hex = text.match(/^0x([0-9A-Fa-f]{6})$/i)
    if (hex) return colorFromHex(hex[1], false, opacity)

    hex = text.match(/^rgb\(\s*([0-9A-Fa-f]{6})\s*\)$/i)
    if (hex) return colorFromHex(hex[1], false, opacity)

    hex = text.match(/^rgba\(\s*([0-9A-Fa-f]{8})\s*\)$/i)
    if (hex) return colorFromHex(hex[1], true, opacity)

    var css = text.match(/^rgba?\(\s*([0-9.]+)\s*,\s*([0-9.]+)\s*,\s*([0-9.]+)(?:\s*,\s*([0-9.]+))?\s*\)$/i)
    if (!css) return null
    var alpha = css[4] === undefined ? 1 : Number(css[4])
    if (!isFinite(alpha)) return null
    if (alpha > 1) alpha /= 255
    return Qt.rgba(
      Math.max(0, Math.min(255, Number(css[1]))) / 255,
      Math.max(0, Math.min(255, Number(css[2]))) / 255,
      Math.max(0, Math.min(255, Number(css[3]))) / 255,
      Math.max(0, Math.min(1, alpha)) * Math.max(0, Math.min(1, opacity))
    )
  }

  function themePaint(value, fallback, opacity, values) {
    if (value === undefined || value === null || value === "") {
      if (fallback && fallback.colors && fallback.colors.length) return fallback
      return { colors: [fallback], angle: 0, direction: "horizontal" }
    }

    var resolved = resolveReference(value, values || {})
    var matcher = /#[0-9A-Fa-f]{8}\b|#[0-9A-Fa-f]{6}\b|0x[0-9A-Fa-f]{8}\b|0x[0-9A-Fa-f]{6}\b|rgba?\([^)]*\)/gi
    var colors = []
    var match
    while ((match = matcher.exec(resolved)) !== null) {
      var parsed = colorToken(match[0], opacity)
      if (parsed !== null) colors.push(parsed)
    }
    if (colors.length === 0) {
      if (fallback && fallback.colors && fallback.colors.length) return fallback
      colors.push(fallback)
    }
    var angleMatch = resolved.match(/(-?[0-9]+(?:\.[0-9]+)?)deg\b/i)
    var angle = angleMatch ? Number(angleMatch[1]) : 0
    return { colors: colors, angle: angle, direction: paintDirection(angle) }
  }

  function themeColor(value, fallback, opacity, values) {
    return themePaint(value, fallback, opacity, values).colors[0]
  }

  function controlTint(values, state, fallback) {
    var token = resolveReference(values["controls." + state + "-color"], values).trim().toLowerCase()
    if (token === "foreground" || token === "text") return foreground
    if (token === "background") return background
    if (token === "accent") return accent
    if (token === "urgent") return urgent
    if (token === "transparent") return Qt.rgba(0, 0, 0, 0)
    return themeColor(token, fallback, 1, values)
  }

  function controlFill(values, state, tint, fallback, fallbackAlpha) {
    var opacity = numberValue(values["controls." + state + "-fill-alpha"], fallbackAlpha, 0, 1)
    if (values["controls." + state + "-color"] === undefined
        && values["controls." + state + "-fill-alpha"] === undefined) return fallback
    return alphaColor(tint, tint.a * opacity)
  }

  function controlBorderColor(values, state, fallback) {
    var alpha = numberValue(values["controls." + state + "-border-alpha"], 1, 0, 1)
    return themeColor(values["controls." + state + "-border"], fallback, alpha, values)
  }

  function applyTheme() {
    var values = shellValues || {}
    var popupBackgroundAlpha = numberValue(values["popups.background-alpha"], 1, 0, 1)
    var popupBorderAlpha = numberValue(values["popups.border-alpha"], 1, 0, 1)
    activeBorderPaint = themePaint(values["hyprland.active-border"], paletteAccent, 1, values)
    activeBorder = activeBorderPaint.colors[0]
    var popup = themeColor(values["popups.background"], paletteBackground, 1, values)
    // A window has no fixed color behind it. Base contrast on an opaque
    // surface so the wallpaper or another window cannot change readability.
    background = mixColors(popup, paletteBackground, popup.a * popupBackgroundAlpha)
    foreground = readableColor(themeColor(values["popups.text"], paletteForeground, 1, values), background)
    surface = paletteSurface
    accent = paletteAccent
    urgent = paletteUrgent
    popupBorderPaint = themePaint(
      values["popups.border"],
      values["hyprland.active-border"] === undefined ? paletteBorder : activeBorderPaint,
      popupBorderAlpha,
      values
    )
    border = popupBorderPaint.colors[0]
    popupBorderWidth = values["popups.border"] === undefined ? 0 : 1

    // These bindings update from the new foreground/background/accent values
    // before any fill below reads them.
    var currentMuted = muted

    controlNormalText = controlTint(values, "normal", foreground)
    controlHoverText = controlTint(values, "hover-cursor", foreground)
    controlFocusText = controlTint(values, "focus", controlHoverText)
    controlSelectedText = controlTint(values, "selected", foreground)
    controlPressedText = controlTint(values, "pressed", controlHoverText)
    controlNormalFill = controlFill(values, "normal", controlNormalText, surface, 0.04)
    controlHoverFill = controlFill(values, "hover-cursor", controlHoverText, alphaColor(currentMuted, 0.18), 0.08)
    controlFocusFill = controlFill(values, "focus", controlFocusText, controlHoverFill, controlHoverFill.a)
    controlSelectedFill = controlFill(values, "selected", controlSelectedText, alphaColor(accent, 0.28), 0.18)
    controlPressedFill = controlFill(values, "pressed", controlPressedText, alphaColor(accent, 0.22), 0.22)
    selectionTint = controlFill(values, "selection", controlTint(values, "selection", foreground), alphaColor(accent, 0.25), 0.35)
    controlNormalBorder = controlBorderColor(values, "normal", border)
    controlHoverBorder = controlBorderColor(values, "hover-cursor", border)
    controlFocusBorder = controlBorderColor(values, "focus", activeBorder)
    controlSelectedBorder = controlBorderColor(values, "selected", border)
    controlNormalBorderPaint = themePaint(values["controls.normal-border"], controlNormalBorder, numberValue(values["controls.normal-border-alpha"], 1, 0, 1), values)
    controlHoverBorderPaint = themePaint(values["controls.hover-cursor-border"], controlHoverBorder, numberValue(values["controls.hover-cursor-border-alpha"], 1, 0, 1), values)
    controlFocusBorderPaint = themePaint(values["controls.focus-border"], activeBorderPaint, numberValue(values["controls.focus-border-alpha"], 1, 0, 1), values)
    controlSelectedBorderPaint = themePaint(values["controls.selected-border"], controlSelectedBorder, numberValue(values["controls.selected-border-alpha"], 1, 0, 1), values)
    controlNormalBorderWidth = numberValue(values["controls.normal-border-width"], 1, 0)
    controlHoverBorderWidth = numberValue(values["controls.hover-cursor-border-width"], 2, 0)
    controlFocusBorderWidth = numberValue(values["controls.focus-border-width"], 2, 0)
    controlSelectedBorderWidth = numberValue(values["controls.selected-border-width"], 2, 0)
    fontBaseSize = numberValue(values["font.base-size"], 12, 1)
    spacingScale = numberValue(values["spacing.scale"], 1, 0.1)
  }

  function retryStateTheme() {
    if (themeless()) return stopRetries()
    themePath = stateThemePath
    var fastRetry = stateRetryAttempts < 5
    if (fastRetry) stateRetryAttempts += 1
    stateRetry.interval = fastRetry ? 200 : 2000
    stateRetry.restart()
  }

  function retryShellTheme() {
    if (themeless()) return stopRetries()
    var fastRetry = shellRetryAttempts < 5
    if (fastRetry) shellRetryAttempts += 1
    else if (!shellFallbackApplied) {
      shellFallbackApplied = true
      resetShell()
    }
    shellRetry.interval = fastRetry ? 200 : 2000
    shellRetry.restart()
  }

  function resetColors() {
    paletteForeground = defaultForeground
    paletteBackground = defaultBackground
    paletteSurface = defaultSurface
    paletteAccent = defaultAccent
    paletteUrgent = defaultUrgent
    paletteBorder = defaultBorder
    applyTheme()
  }

  function loadColors(raw) {
    stateRetryAttempts = 0
    resetColors()
    var values = parseTomlSections(raw)
    if (values.foreground) paletteForeground = values.foreground
    if (values.background) paletteBackground = values.background
    if (values.lighter_background) paletteSurface = values.lighter_background
    else paletteSurface = mixColors(paletteForeground, paletteBackground, 0.06)
    if (values.accent) paletteAccent = values.accent
    if (values.red) paletteUrgent = values.red
    if (values.dark_foreground) paletteBorder = values.dark_foreground
    applyTheme()
  }

  function resetShell() {
    shellValues = ({})
    applyTheme()
  }

  function loadShell(raw) {
    shellRetryAttempts = 0
    shellFallbackApplied = false
    shellValues = parseTomlSections(raw)
    applyTheme()
  }

  onShellPathChanged: {
    shellRetryAttempts = 0
    shellFallbackApplied = false
    if (!themeless()) shellRetry.restart()
  }

  property Timer stateRetry: Timer {
    id: stateRetry
    interval: 200
    repeat: false
    onTriggered: {
      if (root.themePath !== root.stateThemePath) root.themePath = root.stateThemePath
      else {
        themeFile.reload()
        shellFile.reload()
      }
    }
  }

  property Timer shellRetry: Timer {
    id: shellRetry
    interval: 200
    repeat: false
    onTriggered: shellFile.reload()
  }

  property Process stateDirectoryProbe: Process {
    id: stateDirectoryProbe
    command: ["/usr/bin/test", "-d", root.stateThemePath]
    onExited: (exitCode) => {
      root.stateThemeExists = exitCode === 0
      if (root.fallbackCheckPending) {
        root.fallbackCheckPending = false
        if (!root.stateThemeExists && root.configThemeExists) {
          stateRetry.stop()
          root.themePath = root.configThemePath
        } else {
          root.retryStateTheme()
        }
      } else if (root.stateThemeExists) {
        root.retryStateTheme()
      } else {
        configDirectoryProbe.running = true
      }
    }
  }

  property Process configDirectoryProbe: Process {
    id: configDirectoryProbe
    command: ["/usr/bin/test", "-d", root.configThemePath]
    onExited: (exitCode) => {
      root.configThemeExists = exitCode === 0
      if (!root.stateThemeExists && root.configThemeExists) {
        root.fallbackCheckPending = true
        stateDirectoryProbe.running = true
      } else {
        root.retryStateTheme()
      }
    }
  }

  property Process omarchyProbe: Process {
    id: omarchyProbe
    command: ["/usr/bin/test", "-d", root.omarchyPath]
    running: true
    onExited: (exitCode) => {
      root.omarchyPresent = exitCode === 0
      if (root.themeless()) root.stopRetries()
    }
  }

  property FileView themeFile: FileView {
    path: root.themePath + "/colors.toml"
    watchChanges: true
    printErrors: false
    onLoaded: root.loadColors(text())
    onFileChanged: reload()
    onLoadFailed: {
      if (!root.themeless()) stateRetry.restart()
      if (!stateDirectoryProbe.running && !configDirectoryProbe.running)
        stateDirectoryProbe.running = true
    }
  }

  property FileView shellFile: FileView {
    path: root.shellPath
    watchChanges: true
    printErrors: false
    onLoaded: root.loadShell(text())
    onFileChanged: {
      root.shellRetryAttempts = 0
      reload()
    }
    onLoadFailed: {
      root.retryShellTheme()
    }
  }
}
