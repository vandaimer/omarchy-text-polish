import QtQuick
import QtQuick.Controls
import QtTest
import "../.." as App

Item {
  width: 480
  height: 240

  App.TextPolishKeyRouter {
    id: router
    anchors.fill: parent
    active: true

    TextInput {
      id: editor
      visible: !router.hasResult
      focus: visible
      width: parent.width
      height: 80
    }

    Button {
      id: resultButton
      visible: router.hasResult
      focus: visible
      text: "Accept"
    }
  }

  SignalSpy { id: closeSpy; target: router; signalName: "closeRequested" }
  SignalSpy { id: runSpy; target: router; signalName: "runRequested" }
  SignalSpy { id: acceptSpy; target: router; signalName: "acceptRequested" }
  SignalSpy { id: dismissSpy; target: router; signalName: "dismissRequested" }

  TestCase {
    name: "TextPolishKeyboard"
    when: windowShown

    function clearSpies() {
      closeSpy.clear()
      runSpy.clear()
      acceptSpy.clear()
      dismissSpy.clear()
    }

    function focusInput() {
      router.hasResult = false
      editor.forceActiveFocus()
      tryCompare(editor, "activeFocus", true)
    }

    function focusResult() {
      router.hasResult = true
      resultButton.forceActiveFocus()
      tryCompare(resultButton, "activeFocus", true)
    }

    function init() {
      router.active = true
      clearSpies()
      focusInput()
      editor.text = ""
    }

    function test_regularTypingReachesEditor() {
      keyClick("x")
      compare(editor.text, "x")
      compare(runSpy.count, 0)
    }

    function test_ctrlReturnRunsFromEditor() {
      keyClick(Qt.Key_Return, Qt.ControlModifier)
      compare(runSpy.count, 1)
    }

    function test_ctrlEnterRunsFromEditor() {
      keyClick(Qt.Key_Enter, Qt.ControlModifier)
      compare(runSpy.count, 1)
    }

    function test_escapeClosesFromEditor() {
      keyClick(Qt.Key_Escape)
      compare(closeSpy.count, 1)
    }

    function test_escapeClosesFromFocusedResultButton() {
      focusResult()
      keyClick(Qt.Key_Escape)
      compare(closeSpy.count, 1)
    }

    function test_enterAcceptsFromResult() {
      focusResult()
      keyClick(Qt.Key_Return)
      compare(acceptSpy.count, 1)
    }

    function test_ctrlDDismissesFromResult() {
      focusResult()
      keyClick(Qt.Key_D, Qt.ControlModifier)
      compare(dismissSpy.count, 1)
    }

    function test_inputShortcutsDoNotAcceptOrDismiss() {
      keyClick(Qt.Key_Return, Qt.ControlModifier)
      keyClick(Qt.Key_D, Qt.ControlModifier)
      compare(runSpy.count, 1)
      compare(acceptSpy.count, 0)
      compare(dismissSpy.count, 0)
    }

    function test_inactiveRouterIgnoresKeys() {
      router.active = false
      keyClick(Qt.Key_Escape)
      keyClick(Qt.Key_Return, Qt.ControlModifier)
      compare(closeSpy.count, 0)
      compare(runSpy.count, 0)
    }
  }
}
