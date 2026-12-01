import QtQuick
import "../Commons"
import "../Commons" as Commons

Item {
  id: root

  property var borderSpec: Border.controlSpec("normal")
  readonly property var resolvedBorder: Border.normalizeSpec(borderSpec)
  readonly property real borderTop: resolvedBorder.top
  readonly property real borderRight: resolvedBorder.right
  readonly property real borderBottom: resolvedBorder.bottom
  readonly property real borderLeft: resolvedBorder.left

  property color color: Commons.Color.surface
  property real radius: Style.cornerRadius
  readonly property bool diagonalBorder: resolvedBorder.direction === "diagonalDown"
    || resolvedBorder.direction === "diagonalUp"
  property bool gradientReady: false
  property var gradientStops: []
  clip: true

  function rebuildGradient() {
    borderGradient.stops.splice(0, borderGradient.stops.length)
    for (var i = 0; i < gradientStops.length; i++) gradientStops[i].destroy()

    var stops = []
    for (var index = 0; index < resolvedBorder.colors.length; index++) {
      var stop = gradientStopFactory.createObject(borderGradient, {
        position: resolvedBorder.colors.length < 2 ? 0 : index / (resolvedBorder.colors.length - 1),
        color: resolvedBorder.colors[index]
      })
      if (stop !== null) {
        borderGradient.stops.push(stop)
        stops.push(stop)
      }
    }
    gradientStops = stops
  }

  onResolvedBorderChanged: {
    if (gradientReady) rebuildGradient()
  }

  Component.onCompleted: {
    gradientReady = true
    rebuildGradient()
  }

  Component {
    id: gradientStopFactory
    GradientStop {}
  }

  property Gradient borderGradient: Gradient {
    orientation: root.resolvedBorder.direction === "vertical" ? Gradient.Vertical : Gradient.Horizontal
  }

  // Clip one continuous gradient to the edge strips. A full rectangle under
  // the fill would tint the interior and turn a zero-width border into a fill.
  Repeater {
    model: [
      Qt.rect(0, 0, root.width, Math.min(root.borderTop, root.height)),
      Qt.rect(0, Math.max(root.borderTop, root.height - root.borderBottom),
        root.width, root.borderBottom),
      Qt.rect(0, root.borderTop, Math.min(root.borderLeft, root.width),
        root.height - root.borderTop - root.borderBottom),
      Qt.rect(Math.max(root.borderLeft, root.width - root.borderRight),
        root.borderTop, root.borderRight, root.height - root.borderTop - root.borderBottom)
    ]

    Item {
      id: edge
      required property rect modelData
      z: -2
      x: modelData.x
      y: modelData.y
      width: modelData.width
      height: modelData.height
      visible: width > 0 && height > 0
      clip: true

      Rectangle {
        objectName: "outerBorder"
        x: (root.width - width) / 2 - edge.x
        y: (root.height - height) / 2 - edge.y
        width: root.diagonalBorder
          ? Math.sqrt(root.width * root.width + root.height * root.height) : root.width
        height: root.diagonalBorder ? width : root.height
        rotation: root.resolvedBorder.direction === "diagonalDown" ? 45
          : root.resolvedBorder.direction === "diagonalUp" ? -45 : 0
        color: root.resolvedBorder.colors[0]
        gradient: root.resolvedBorder.colors.length > 1 ? root.borderGradient : null
      }
    }
  }

  Rectangle {
    objectName: "innerBorder"
    z: -1
    x: root.borderLeft
    y: root.borderTop
    width: Math.max(0, root.width - root.borderLeft - root.borderRight)
    height: Math.max(0, root.height - root.borderTop - root.borderBottom)
    radius: 0
    color: root.color
  }
}
