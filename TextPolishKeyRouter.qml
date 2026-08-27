import QtQuick

Item {
  id: root

  property bool active: true
  property bool hasResult: false

  signal closeRequested()
  signal runRequested()
  signal acceptRequested()
  signal dismissRequested()

  focus: root.active
  Keys.priority: Keys.BeforeItem
  Keys.onPressed: function(event) {
    if (!root.active) return

    if (event.key === Qt.Key_Escape) {
      root.closeRequested()
      event.accepted = true
      return
    }

    if (!root.hasResult
        && (event.modifiers & Qt.ControlModifier)
        && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
      root.runRequested()
      event.accepted = true
      return
    }

    if (root.hasResult
        && !(event.modifiers & Qt.ControlModifier)
        && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
      root.acceptRequested()
      event.accepted = true
      return
    }

    if (root.hasResult
        && (event.modifiers & Qt.ControlModifier)
        && event.key === Qt.Key_D) {
      root.dismissRequested()
      event.accepted = true
    }
  }
}
