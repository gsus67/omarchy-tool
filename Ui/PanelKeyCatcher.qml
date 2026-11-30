import QtQuick

FocusScope {
  id: root

  property bool blocked: false
  signal closeRequested()
  signal moveRequested(int dx, int dy)
  signal activateRequested()
  signal tabRequested(int direction)

  focus: true
  Component.onCompleted: forceActiveFocus()
  Keys.onEscapePressed: root.closeRequested()
  Keys.onUpPressed: if (!blocked) root.moveRequested(0, -1)
  Keys.onDownPressed: if (!blocked) root.moveRequested(0, 1)
  Keys.onLeftPressed: if (!blocked) root.moveRequested(-1, 0)
  Keys.onRightPressed: if (!blocked) root.moveRequested(1, 0)
  Keys.onReturnPressed: if (!blocked) root.activateRequested()
  Keys.onEnterPressed: if (!blocked) root.activateRequested()
  Keys.onTabPressed: if (!blocked) root.tabRequested(1)
  Keys.onBacktabPressed: if (!blocked) root.tabRequested(-1)
}
