pragma Singleton
import QtQuick
import "." as Commons

QtObject {
  id: root

  readonly property real fontBase: Math.max(1, Commons.Color.fontBaseSize)
  readonly property real spacingFactor: Commons.Color.spacingScale
    * (Commons.Color.shellBoolean("spacing.scale-with-font", true) ? fontBase / 12 : 1)

  readonly property QtObject font: QtObject {
    readonly property int caption: root.fontSize("caption", 10 / 12)
    readonly property int bodySmall: root.fontSize("body-small", 11 / 12)
    readonly property int body: root.fontSize("body", 1)
    readonly property int subtitle: root.fontSize("subtitle", 13 / 12)
    readonly property int title: root.fontSize("title", 14 / 12)
    readonly property int heading: root.fontSize("heading", 16 / 12)
  }

  readonly property QtObject spacing: QtObject {
    readonly property int xxs: root.spacingSize("xxs", 2)
    readonly property int xs: root.spacingSize("xs", 3)
    readonly property int sm: root.spacingSize("sm", 4)
    readonly property int md: root.spacingSize("md", 6)
    readonly property int lg: root.spacingSize("lg", 8)
    readonly property int xl: root.spacingSize("xl", 10)
    readonly property int xxl: root.spacingSize("xxl", 12)
    readonly property int xxxl: root.spacingSize("xxxl", 14)
    readonly property int huge: root.spacingSize("huge", 18)
    readonly property int controlGap: root.spacingSize("control-gap", 8)
    readonly property int controlPaddingX: root.spacingSize("control-padding-x", 10)
    readonly property int controlPaddingY: root.spacingSize("control-padding-y", 6)
    readonly property int inputPaddingY: root.spacingSize("input-padding-y", 7)
    readonly property int controlHeight: root.spacingSize("control-height", 28)
    readonly property int popupRowHeight: root.spacingSize("popup-row-height", 28)
    // Module list rows: two lines (title and description) or one.
    readonly property int listRowHeight: root.spacingSize("list-row-height", 52)
    readonly property int listRowHeightSingle: root.spacingSize("list-row-height-single", 44)
    readonly property int listRowPaddingY: root.spacingSize("list-row-padding-y", 6)
    readonly property int listIconSize: root.spacingSize("list-icon-size", 28)
    readonly property int listGap: root.spacingSize("list-gap", 4)
    readonly property int groupGap: root.spacingSize("group-gap", 10)
    readonly property int pillPaddingX: root.spacingSize("pill-padding-x", 6)
    readonly property int pillPaddingY: root.spacingSize("pill-padding-y", 2)
    readonly property int tabHeight: root.spacingSize("tab-height", 32)
    readonly property int tabMinWidth: root.spacingSize("tab-min-width", 96)
    // The window content keeps a readable width and stays centred.
    readonly property int contentMaxWidth: root.spacingSize("content-max-width", 600)
    readonly property int contentMinWidth: root.spacingSize("content-min-width", 440)
    readonly property int rowGap: root.spacingSize("row-gap", 8)
    readonly property int rowPaddingX: root.spacingSize("row-padding-x", 12)
    readonly property int labelGap: root.spacingSize("label-gap", 4)
    readonly property int panelGap: root.spacingSize("panel-gap", 14)
    readonly property int panelPadding: root.spacingSize("panel-padding", 18)
    readonly property int popupPadding: root.spacingSize("popup-padding", 14)
  }

  readonly property int cornerRadius: 0

  function fontSize(name, ratio) {
    return Math.max(1, Math.round(Commons.Color.shellNumber("font." + name, fontBase * ratio, 1)))
  }

  function spacingSize(name, fallback) {
    var key = "spacing." + name
    if (Commons.Color.shellValues[key] !== undefined)
      return Math.max(0, Math.round(Commons.Color.shellNumber(key, fallback, 0)))
    return Math.max(0, Math.round(fallback * spacingFactor))
  }

  function space(value) {
    return Math.max(1, Math.round(value * spacingFactor))
  }

  function controlFill(state) {
    if (state === "pressed") return Commons.Color.controlPressedFill
    if (state === "selected") return Commons.Color.controlSelectedFill
    if (state === "focus") return Commons.Color.controlFocusFill
    if (state === "hover-cursor") return Commons.Color.controlHoverFill
    return Commons.Color.controlNormalFill
  }

  function controlText(state, foreground, backdrop) {
    if (state === "disabled") return Commons.Color.readableBlend(foreground, backdrop, 0.6)

    var preferred = foreground
    if (state === "normal") preferred = Commons.Color.controlNormalText
    else if (state === "selected") preferred = Commons.Color.controlSelectedText
    else if (state === "focus") preferred = Commons.Color.controlFocusText
    else if (state === "hover-cursor") preferred = Commons.Color.controlHoverText
    else if (state === "pressed") preferred = Commons.Color.controlPressedText
    return Commons.Color.readableColor(preferred, backdrop, foreground)
  }
}
