import QtQuick
import "../Commons"
import "../Commons" as Commons

Rectangle {
  property color foreground: Commons.Color.foreground
  property color backdrop: Commons.Color.background
  width: parent ? parent.width : implicitWidth
  implicitHeight: 1
  color: Commons.Color.mixColors(foreground, backdrop, 0.25)
}
