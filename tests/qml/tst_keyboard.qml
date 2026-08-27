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

  SignalSpy {
    id: closeSpy
    target: router
    signalName: "closeRequested"
  }
  SignalSpy {
    id: runSpy
    target: router
    signalName: "runRequested"
  }
  SignalSpy {
    id: acceptSpy
    target: router
    signalName: "acceptRequested"
  }
  SignalSpy {
    id: dismissSpy
    target: router
    signalName: "dismissRequested"
  }

  TestCase {
    name: "TextPolishKeyboard"
    when: windowShown

    function clearSpies() {
      closeSpy.clear();
      runSpy.clear();
      acceptSpy.clear();
      dismissSpy.clear();
    }

    function focusInput() {
      router.hasResult = false;
      editor.forceActiveFocus();
      tryCompare(editor, "activeFocus", true);
    }

    function focusResult() {
      router.hasResult = true;
      resultButton.forceActiveFocus();
      tryCompare(resultButton, "activeFocus", true);
    }

    function init() {
      router.active = true;
      clearSpies();
      focusInput();
      editor.text = "";
    }

    function test_regularTypingReachesEditor() {
      keyClick("x");
      compare(editor.text, "x");
      compare(runSpy.count, 0);
    }

    function shortcut(tag, result, key, modifiers, signal) {
      return {
        tag: tag,
        result: result,
        key: key,
        modifiers: modifiers,
        signal: signal
      };
    }

    function test_shortcuts_data() {
      return [
        shortcut("Ctrl+Return runs", false, Qt.Key_Return, Qt.ControlModifier, "run"),
        shortcut("Ctrl+Enter runs", false, Qt.Key_Enter, Qt.ControlModifier, "run"),
        shortcut("Esc closes editor", false, Qt.Key_Escape, Qt.NoModifier, "close"),
        shortcut("Esc closes result", true, Qt.Key_Escape, Qt.NoModifier, "close"),
        shortcut("Enter accepts", true, Qt.Key_Return, Qt.NoModifier, "accept"),
        shortcut("Ctrl+D dismisses", true, Qt.Key_D, Qt.ControlModifier, "dismiss"),
        shortcut("Ctrl+D is ignored in editor", false, Qt.Key_D, Qt.ControlModifier, "")
      ];
    }

    function test_shortcuts(data) {
      if (data.result)
        focusResult();
      else
        focusInput();

      keyClick(data.key, data.modifiers);
      compare(closeSpy.count, data.signal === "close" ? 1 : 0);
      compare(runSpy.count, data.signal === "run" ? 1 : 0);
      compare(acceptSpy.count, data.signal === "accept" ? 1 : 0);
      compare(dismissSpy.count, data.signal === "dismiss" ? 1 : 0);
    }

    function test_inactiveRouterIgnoresKeys() {
      router.active = false;
      keyClick(Qt.Key_Escape);
      keyClick(Qt.Key_Return, Qt.ControlModifier);
      compare(closeSpy.count, 0);
      compare(runSpy.count, 0);
    }
  }
}
