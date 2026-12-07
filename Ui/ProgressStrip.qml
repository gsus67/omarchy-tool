import QtQuick
import "../Commons"
import "../Commons" as Commons
import "progress.js" as Progress

// Compact progress for a long operation (#39): a 4 px bar and one line of
// text (step · percent · elapsed). With no percent the bar is indeterminate.
// It takes no focus and no clicks, so the keyboard and the back button keep
// working while it shows.
Item {
  id: strip

  property var model: null
  property real now: 0
  property string fallbackStep: ""
  property color foreground: Commons.Color.foreground
  property color backdrop: Commons.Color.background
  readonly property bool indeterminate: Progress.indeterminate(model)
  readonly property string text: Progress.label(model, now, fallbackStep)

  width: parent ? parent.width : implicitWidth
  implicitHeight: track.height + Style.spacing.xs + line.implicitHeight
  activeFocusOnTab: false
  Accessible.role: Accessible.ProgressBar
  Accessible.name: text

  Rectangle {
    id: track
    width: parent.width
    height: 4
    color: Commons.Color.mixColors(strip.foreground, strip.backdrop, 0.2)
    clip: true
    // A running animation keeps its old from/to; start over at the new width.
    onWidthChanged: if (sweepAnimation.running) sweepAnimation.restart()

    Rectangle {
      id: fill
      height: parent.height
      color: Commons.Color.readableAccent(Commons.Color.accent, strip.backdrop)
      width: strip.indeterminate ? parent.width / 4 : parent.width * Progress.fraction(strip.model)
      x: strip.indeterminate ? sweep.offset : 0
      Behavior on width { enabled: !strip.indeterminate; NumberAnimation { duration: 200 } }
    }

    QtObject {
      id: sweep
      property real offset: -fill.width
    }

    NumberAnimation {
      id: sweepAnimation
      target: sweep
      property: "offset"
      from: -fill.width
      to: track.width
      duration: 1400
      loops: Animation.Infinite
      running: strip.visible && strip.indeterminate
    }
  }

  Text {
    id: line
    anchors.top: track.bottom
    anchors.topMargin: Style.spacing.xs
    width: parent.width
    textFormat: Text.PlainText
    text: strip.text
    color: Commons.Color.readableBlend(strip.foreground, strip.backdrop, 0.65)
    font.pixelSize: Style.font.bodySmall
    elide: Text.ElideRight
    maximumLineCount: 1
  }
}
