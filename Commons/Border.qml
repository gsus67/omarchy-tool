pragma Singleton
import QtQuick
import qs.Commons as Commons

QtObject {
  function widths(prefix, fallback) {
    var raw = Commons.Color.shellValues[prefix + "-width"]
    var parts = raw === undefined ? [] : String(raw).trim().split(/\s+/)
    var values = []
    for (var i = 0; i < parts.length && i < 4; i++) {
      var parsed = Number(parts[i])
      if (isFinite(parsed)) values.push(Math.max(0, parsed))
    }

    var top = fallback
    var right = fallback
    var bottom = fallback
    var left = fallback
    if (values.length === 1) top = right = bottom = left = values[0]
    else if (values.length === 2) {
      top = bottom = values[0]
      right = left = values[1]
    } else if (values.length === 3) {
      top = values[0]
      right = left = values[1]
      bottom = values[2]
    } else if (values.length === 4) {
      top = values[0]
      right = values[1]
      bottom = values[2]
      left = values[3]
    }

    top = Commons.Color.shellNumber(prefix + "-width-top", top, 0)
    right = Commons.Color.shellNumber(prefix + "-width-right", right, 0)
    bottom = Commons.Color.shellNumber(prefix + "-width-bottom", bottom, 0)
    left = Commons.Color.shellNumber(prefix + "-width-left", left, 0)
    return { top: top, right: right, bottom: bottom, left: left }
  }

  function normalizeSpec(spec) {
    var source = spec || {}
    var uniform = source.width === undefined ? 0 : Math.max(0, Number(source.width) || 0)
    var color = source.color === undefined ? Commons.Color.border : source.color
    var colors = source.colors && source.colors.length ? source.colors : [color]
    return {
      top: source.top === undefined ? uniform : Math.max(0, Number(source.top) || 0),
      right: source.right === undefined ? uniform : Math.max(0, Number(source.right) || 0),
      bottom: source.bottom === undefined ? uniform : Math.max(0, Number(source.bottom) || 0),
      left: source.left === undefined ? uniform : Math.max(0, Number(source.left) || 0),
      color: color,
      colors: colors,
      angle: source.angle === undefined ? 0 : Number(source.angle) || 0,
      direction: source.direction || "horizontal"
    }
  }

  function noneSpec() {
    return { top: 0, right: 0, bottom: 0, left: 0, color: "transparent", colors: ["transparent"], angle: 0, direction: "horizontal" }
  }

  function popupSpec() {
    var popupWidths = widths("popups.border", Commons.Color.popupBorderWidth)
    return {
      top: popupWidths.top,
      right: popupWidths.right,
      bottom: popupWidths.bottom,
      left: popupWidths.left,
      color: Commons.Color.border,
      colors: Commons.Color.popupBorderPaint.colors,
      angle: Commons.Color.popupBorderPaint.angle,
      direction: Commons.Color.popupBorderPaint.direction
    }
  }

  function controlSpec(state) {
    var tokenState = state === "pressed" ? "hover-cursor" : state
    var fallbackWidth = Commons.Color.controlNormalBorderWidth
    var color = Commons.Color.controlNormalBorder
    var paint = Commons.Color.controlNormalBorderPaint
    if (tokenState === "hover-cursor") {
      fallbackWidth = Commons.Color.controlHoverBorderWidth
      color = Commons.Color.controlHoverBorder
      paint = Commons.Color.controlHoverBorderPaint
    } else if (tokenState === "focus") {
      fallbackWidth = Commons.Color.controlFocusBorderWidth
      color = Commons.Color.controlFocusBorder
      paint = Commons.Color.controlFocusBorderPaint
    } else if (tokenState === "selected") {
      fallbackWidth = Commons.Color.controlSelectedBorderWidth
      color = Commons.Color.controlSelectedBorder
      paint = Commons.Color.controlSelectedBorderPaint
    }
    var controlWidths = widths("controls." + tokenState + "-border", fallbackWidth)
    return {
      top: controlWidths.top,
      right: controlWidths.right,
      bottom: controlWidths.bottom,
      left: controlWidths.left,
      color: color,
      colors: paint.colors,
      angle: paint.angle,
      direction: paint.direction
    }
  }
}
