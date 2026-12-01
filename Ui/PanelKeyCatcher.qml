import QtQuick

FocusScope {
  id: root

  property bool blocked: false
  signal closeRequested()
  signal moveRequested(int dx, int dy)
  signal activateRequested()

  focus: true
  Component.onCompleted: forceActiveFocus()
  Keys.onEscapePressed: root.closeRequested()
  Keys.onUpPressed: if (!blocked) root.moveRequested(0, -1)
  Keys.onDownPressed: if (!blocked) root.moveRequested(0, 1)
  Keys.onLeftPressed: if (!blocked) root.moveRequested(-1, 0)
  Keys.onRightPressed: if (!blocked) root.moveRequested(1, 0)
  Keys.onReturnPressed: if (!blocked) root.activateRequested()
  Keys.onEnterPressed: if (!blocked) root.activateRequested()
}
