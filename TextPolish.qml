import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.Commons
import qs.Ui
import "TextPolishLogic.js" as Logic

Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool opened: false
  property bool busy: false
  property string pendingRunText: ""
  property string pendingCopyText: ""
  property string mode: "fix"
  property string resultText: ""
  property string statusText: "Ready"
  property bool statusError: false
  property bool acceptAfterCopy: false
  property bool reviewExpanded: false
  property string defaultAgentName: "Default agent"
  property bool agentReady: false

  readonly property string pluginDir: Quickshell.env("HOME") + "/.config/omarchy/plugins/vandaimer.text-polish"
  readonly property string helperPath: root.pluginDir + "/text-polish"
  readonly property bool hasResult: root.resultText.trim() !== ""
  readonly property var suggestionDiff: Logic.computeDiff(inputEdit.text, root.resultText)
  readonly property var modes: [
    {
      value: "fix",
      label: "Fix"
    },
    {
      value: "improve",
      label: "Improve"
    },
    {
      value: "shorten",
      label: "Shorten"
    },
    {
      value: "formal",
      label: "Formal"
    }
  ]
  readonly property int maxInputBytes: 16384
  readonly property int maxOutputChars: 65537
  readonly property int maxErrorChars: 16385
  readonly property int runTimeoutMs: 120000

  property color background: Color.menu.background
  property color foreground: Color.menu.text
  property color muted: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.58)
  property color border: Color.menu.border
  property color accent: Color.accent
  property color issue: Color.urgent
  property color scrim: Color.menu.scrim
  property color softFill: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.045)
  property color softFillHover: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.07)
  property color accentFill: Qt.rgba(accent.r, accent.g, accent.b, 0.12)
  property var cardBorderSpec: Border.surfaceSpec("menu", "border", border, Math.max(1, Style.normalBorderWidth))
  readonly property int cornerRadius: Style.cornerRadius
  property string fontFamily: Style.font.menuFamily
  property int contentMargin: Style.spacing.panelPadding
  property int contentSpacing: Style.spacing.xxl
  readonly property int cardWidth: Math.min(Style.space(root.hasResult && root.reviewExpanded ? 900 : 620), panel.width - Style.gapsOut * 2)

  function open(payloadJson) {
    var payload = ({});
    try {
      payload = JSON.parse(payloadJson || "{}");
    } catch (e) {
      payload = ({});
    }

    // Never let a missed exit notification leave stale UI state that discards
    // the next explicit input.
    if (root.busy && !fixProc.running)
      root.recoverStoppedRun();

    root.opened = true;
    root.statusError = false;
    if (!root.busy) {
      root.resetSuggestion();
      root.loadDefaultAgent();
      if (payload.text) {
        root.setInputText(String(payload.text), "Input");
      } else {
        root.statusText = "Reading clipboard…";
        clipboardProc.output = "";
        clipboardProc.error = "";
        clipboardProc.outputOverflow = false;
        clipboardProc.errorOverflow = false;
        if (!clipboardProc.running)
          clipboardProc.running = true;
      }
    }
    Qt.callLater(function () {
      inputEdit.forceActiveFocus();
    });
  }

  function close() {
    root.opened = false;
  }

  function dismiss() {
    root.opened = false;
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "vandaimer.text-polish");
  }

  function toggle() {
    if (root.opened)
      root.dismiss();
    else
      root.open("{}");
  }

  function resetSuggestion() {
    root.resultText = "";
    root.acceptAfterCopy = false;
    root.reviewExpanded = false;
  }

  function writeFramed(process, value) {
    var text = String(value || "");
    process.write(Logic.utf8ByteLength(text) + "\n" + text);
  }

  function setInputText(value, sourceLabel) {
    var limited = Logic.utf8Prefix(value, root.maxInputBytes);
    inputEdit.text = limited.text;
    if (limited.truncated) {
      root.statusError = true;
      root.statusText = sourceLabel + " exceeds the 16 KiB limit";
    }
  }

  function appendLimited(current, chunk, limit) {
    var addition = String(chunk || "") + "\n";
    if (current.length >= limit)
      return {
        text: current,
        overflow: true
      };
    var remaining = limit - current.length;
    return {
      text: current + addition.slice(0, remaining),
      overflow: addition.length > remaining
    };
  }

  function withoutFramingNewline(value) {
    var text = String(value || "");
    return text.endsWith("\n") ? text.slice(0, -1) : text;
  }

  function loadDefaultAgent() {
    root.agentReady = false;
    root.defaultAgentName = "Default agent";
    agentProc.output = "";
    agentProc.error = "";
    if (!agentProc.running)
      agentProc.running = true;
  }

  function finishAgent(exitCode) {
    var output = root.withoutFramingNewline(agentProc.output);
    var error = root.withoutFramingNewline(agentProc.error);
    agentProc.output = "";
    agentProc.error = "";

    if (exitCode === 0 && output.trim() !== "") {
      var fields = output.trim().split("\t");
      root.defaultAgentName = fields.length > 1 ? fields[1] : fields[0];
      root.agentReady = true;
      root.statusError = false;
      root.statusText = "Ready";
      return;
    }

    root.agentReady = false;
    root.statusError = true;
    root.statusText = error.trim() || "Set a default Omarchy agent";
  }

  function runFix() {
    if (root.busy || fixProc.running || !root.agentReady || inputEdit.text.trim() === "")
      return;
    root.busy = true;
    root.statusError = false;
    root.statusText = Logic.modeLabel(root.mode) + " with " + root.defaultAgentName + "…";
    fixProc.exited = false;
    fixProc.finalized = false;
    fixProc.exitCode = -1;
    fixProc.output = "";
    fixProc.error = "";
    fixProc.outputOverflow = false;
    fixProc.errorOverflow = false;
    root.resetSuggestion();

    root.pendingRunText = inputEdit.text;
    fixProc.command = [root.helperPath, "--run", root.mode];
    runTimeout.restart();
    fixProc.running = true;
  }

  function recoverStoppedRun() {
    runTimeout.stop();
    runExitFallback.stop();
    root.busy = false;
    fixProc.exited = false;
    fixProc.finalized = true;
    fixProc.exitCode = -1;
    fixProc.output = "";
    fixProc.error = "";
    fixProc.outputOverflow = false;
    fixProc.errorOverflow = false;
    root.pendingRunText = "";
  }

  function maybeFinishRun() {
    if (!fixProc.exited || fixProc.finalized)
      return;
    fixProc.finalized = true;
    runTimeout.stop();
    runExitFallback.stop();
    root.busy = false;
    root.pendingRunText = "";
    var output = root.withoutFramingNewline(fixProc.output);
    var error = root.withoutFramingNewline(fixProc.error);
    fixProc.output = "";
    fixProc.error = "";

    if (fixProc.outputOverflow || fixProc.errorOverflow) {
      root.statusError = true;
      root.statusText = "Agent output exceeded the safety limit";
      Qt.callLater(function () {
        inputEdit.forceActiveFocus();
      });
      return;
    }
    if (fixProc.exitCode === 0 && output.trim() !== "") {
      root.resultText = output;
      root.statusError = false;
      root.statusText = "Suggestion ready";
      root.reviewExpanded = false;
      Qt.callLater(function () {
        acceptButton.forceActiveFocus();
      });
      return;
    }

    root.statusError = true;
    root.statusText = error.trim() || "Could not process the text";
    Qt.callLater(function () {
      inputEdit.forceActiveFocus();
    });
  }

  function startCopy(acceptResult) {
    if (!root.hasResult || copyProc.running)
      return;
    root.acceptAfterCopy = acceptResult;
    root.pendingCopyText = root.resultText;
    copyProc.error = "";
    if (acceptResult) {
      root.statusError = false;
      root.statusText = "Accepting suggestion…";
    }
    copyProc.running = true;
  }

  function copyResult() {
    root.startCopy(false);
  }

  function acceptSuggestion() {
    root.startCopy(true);
  }

  function dismissSuggestion() {
    if (!root.hasResult || copyProc.running)
      return;
    root.resetSuggestion();
    root.statusError = false;
    root.statusText = "Suggestion dismissed";
    Qt.callLater(function () {
      inputEdit.forceActiveFocus();
    });
  }

  function showReview() {
    if (!root.hasResult)
      return;
    root.reviewExpanded = true;
    Qt.callLater(function () {
      acceptButton.forceActiveFocus();
    });
  }

  function showQuickFix() {
    if (!root.hasResult)
      return;
    root.reviewExpanded = false;
    Qt.callLater(function () {
      acceptButton.forceActiveFocus();
    });
  }

  Process {
    id: agentProc
    property string output: ""
    property string error: ""

    command: [root.helperPath, "--agent"]
    stdout: SplitParser {
      onRead: function (line) {
        var appended = root.appendLimited(agentProc.output, line, 1025);
        agentProc.output = appended.text;
      }
    }
    stderr: SplitParser {
      onRead: function (line) {
        var appended = root.appendLimited(agentProc.error, line, 1025);
        agentProc.error = appended.text;
      }
    }
    onExited: function (exitCode) {
      Qt.callLater(function () {
        root.finishAgent(exitCode);
      });
    }
  }

  Process {
    id: clipboardProc
    property string output: ""
    property string error: ""
    property bool outputOverflow: false
    property bool errorOverflow: false

    command: [root.helperPath, "--clipboard"]
    stdout: SplitParser {
      onRead: function (line) {
        var appended = root.appendLimited(clipboardProc.output, line, root.maxInputBytes + 1);
        clipboardProc.output = appended.text;
        clipboardProc.outputOverflow = clipboardProc.outputOverflow || appended.overflow;
      }
    }
    stderr: SplitParser {
      onRead: function (line) {
        var appended = root.appendLimited(clipboardProc.error, line, root.maxErrorChars);
        clipboardProc.error = appended.text;
        clipboardProc.errorOverflow = clipboardProc.errorOverflow || appended.overflow;
      }
    }
    onExited: function (exitCode) {
      Qt.callLater(function () {
        if (!root.busy) {
          var clipboardText = root.withoutFramingNewline(clipboardProc.output);
          var clipboardError = root.withoutFramingNewline(clipboardProc.error);
          if (exitCode === 0 && !clipboardProc.outputOverflow) {
            root.setInputText(clipboardText, "Clipboard");
            if (!root.statusError)
              root.statusText = "Ready";
          } else {
            root.statusText = clipboardProc.errorOverflow ? "Clipboard error exceeded the safety limit" : (clipboardError.trim() || "Clipboard is empty");
            root.statusError = exitCode !== 0;
          }
        }
        clipboardProc.output = "";
        clipboardProc.error = "";
        inputEdit.cursorPosition = inputEdit.length;
        inputEdit.forceActiveFocus();
      });
    }
  }

  Process {
    id: fixProc
    property bool exited: false
    property bool finalized: false
    property int exitCode: -1
    property string output: ""
    property string error: ""
    property bool outputOverflow: false
    property bool errorOverflow: false

    command: []
    stdinEnabled: true
    stdout: SplitParser {
      onRead: function (line) {
        var appended = root.appendLimited(fixProc.output, line, root.maxOutputChars);
        fixProc.output = appended.text;
        fixProc.outputOverflow = fixProc.outputOverflow || appended.overflow;
        if (appended.overflow && fixProc.running)
          fixProc.signal(9);
      }
    }
    stderr: SplitParser {
      onRead: function (line) {
        var appended = root.appendLimited(fixProc.error, line, root.maxErrorChars);
        fixProc.error = appended.text;
        fixProc.errorOverflow = fixProc.errorOverflow || appended.overflow;
        if (appended.overflow && fixProc.running)
          fixProc.signal(9);
      }
    }
    onStarted: {
      root.writeFramed(fixProc, root.pendingRunText);
      root.pendingRunText = "";
    }
    onExited: function (exitCode) {
      fixProc.exitCode = exitCode;
      fixProc.exited = true;
      Qt.callLater(root.maybeFinishRun);
    }
    onRunningChanged: {
      if (!running && root.busy && !fixProc.exited)
        runExitFallback.restart();
    }
  }

  Timer {
    id: runExitFallback
    interval: 100
    repeat: false
    onTriggered: {
      if (!root.busy || fixProc.running || fixProc.exited)
        return;
      if (fixProc.error.trim() === "")
        fixProc.error = "Processing stopped unexpectedly\n";
      fixProc.exitCode = -1;
      fixProc.exited = true;
      root.maybeFinishRun();
    }
  }

  Timer {
    id: runTimeout
    interval: root.runTimeoutMs
    repeat: false
    onTriggered: {
      if (!root.busy)
        return;
      fixProc.error = "Processing timed out after 2 minutes\n";
      fixProc.exitCode = -1;
      fixProc.exited = true;
      root.pendingRunText = "";
      if (fixProc.running)
        fixProc.signal(9);
      root.maybeFinishRun();
    }
  }

  Process {
    id: copyProc
    property string error: ""

    command: [root.helperPath, "--copy"]
    stdinEnabled: true
    stderr: SplitParser {
      onRead: function (line) {
        var appended = root.appendLimited(copyProc.error, line, root.maxErrorChars);
        copyProc.error = appended.text;
      }
    }
    onStarted: {
      root.writeFramed(copyProc, root.pendingCopyText);
    }
    onExited: function (exitCode) {
      root.statusError = exitCode !== 0;
      if (exitCode === 0 && root.acceptAfterCopy) {
        inputEdit.text = root.pendingCopyText;
        inputEdit.cursorPosition = inputEdit.length;
        root.resetSuggestion();
        root.statusText = "Accepted and copied";
        Qt.callLater(function () {
          inputEdit.forceActiveFocus();
        });
      } else {
        root.statusText = exitCode === 0 ? "Copied to clipboard" : (root.withoutFramingNewline(copyProc.error).trim() || "Could not copy the text");
      }
      root.acceptAfterCopy = false;
      root.pendingCopyText = "";
      copyProc.error = "";
    }
  }

  PanelWindow {
    id: panel
    visible: root.opened
    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }
    color: "transparent"
    WlrLayershell.namespace: "vandaimer-text-polish"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore

    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(root.scrim.r, root.scrim.g, root.scrim.b, root.scrim.a * 0.72)
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    BorderSurface {
      id: card
      width: root.cardWidth
      height: content.implicitHeight + contentTopInset + contentBottomInset
      anchors.centerIn: parent
      color: root.background
      borderSpec: root.cardBorderSpec
      radius: root.cornerRadius
      padding: root.contentMargin

      Behavior on width {
        NumberAnimation {
          duration: 180
          easing.type: Easing.OutCubic
        }
      }

      Behavior on height {
        NumberAnimation {
          duration: 180
          easing.type: Easing.OutCubic
        }
      }

      MouseArea {
        anchors.fill: parent
        onClicked: {}
      }

      TextPolishKeyRouter {
        id: keyRouter
        x: card.contentLeftInset
        y: card.contentTopInset
        width: card.width - card.contentLeftInset - card.contentRightInset
        height: content.implicitHeight
        active: root.opened
        hasResult: root.hasResult
        onCloseRequested: root.dismiss()
        onRunRequested: root.runFix()
        onAcceptRequested: root.acceptSuggestion()
        onDismissRequested: root.dismissSuggestion()

        Column {
          id: content
          width: parent.width
          spacing: root.contentSpacing

          RowLayout {
            id: header
            width: parent.width
            spacing: Style.spacing.md

            Rectangle {
              id: brandMark
              implicitWidth: Style.space(30)
              implicitHeight: implicitWidth
              radius: root.cornerRadius
              color: root.accentFill
              Layout.alignment: Qt.AlignVCenter

              Text {
                anchors.centerIn: parent
                text: "󰚩"
                color: root.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.icon
              }
            }

            Text {
              id: titleLabel
              text: "Text Polish"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.heading
              font.bold: true
              Layout.alignment: Qt.AlignVCenter
            }

            Item {
              Layout.fillWidth: true
            }

            Row {
              id: agentState
              spacing: Style.spacing.sm
              Layout.alignment: Qt.AlignVCenter

              Rectangle {
                width: Style.space(6)
                height: width
                radius: width / 2
                color: root.statusError ? root.issue : (root.agentReady ? root.accent : root.muted)
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                text: root.agentReady ? root.defaultAgentName + " · " + (root.busy ? "working" : "ready") : "Connecting…"
                color: root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }

            Text {
              id: escapeHint
              text: "Esc"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              Layout.alignment: Qt.AlignVCenter
            }

            Button {
              id: closeButton
              iconText: "󰅖"
              tooltipText: "Close"
              foreground: root.muted
              focusable: true
              horizontalPadding: Style.spacing.sm
              verticalPadding: Style.spacing.sm
              Layout.alignment: Qt.AlignVCenter
              onClicked: root.dismiss()
            }
          }

          RowLayout {
            id: modeBar
            width: parent.width

            Row {
              Layout.fillWidth: true
              spacing: Style.spacing.xs

              Repeater {
                model: root.modes

                delegate: Button {
                  required property var modelData
                  text: modelData.label
                  selected: root.mode === modelData.value
                  focusable: true
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  fontSize: Style.font.caption
                  horizontalPadding: Style.spacing.lg
                  verticalPadding: Style.spacing.sm
                  enabled: !copyProc.running
                  onClicked: {
                    if (root.mode === modelData.value)
                      return;
                    root.mode = modelData.value;
                    if (root.hasResult)
                      root.dismissSuggestion();
                    else
                      Qt.callLater(function () {
                        inputEdit.forceActiveFocus();
                      });
                  }
                }
              }
            }

            Text {
              text: root.hasResult ? "Enter accept  ·  Ctrl+D dismiss" : "Ctrl  ↵"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              Layout.alignment: Qt.AlignVCenter
            }
          }

          Column {
            id: quickContent
            visible: !root.hasResult
            width: parent.width
            spacing: root.contentSpacing

            Column {
              width: parent.width
              spacing: Style.spacing.md

              RowLayout {
                width: parent.width

                Text {
                  id: inputLabel
                  text: "YOUR TEXT"
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }

                Item {
                  Layout.fillWidth: true
                }

                Text {
                  id: inputCount
                  text: Logic.wordCount(inputEdit.text) + " words"
                  color: root.muted
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }

              BorderSurface {
                id: inputSurface
                width: parent.width
                height: Style.space(170)
                color: inputEdit.activeFocus ? root.softFillHover : (inputHover.hovered ? root.softFillHover : root.softFill)
                borderSpec: inputEdit.activeFocus ? Border.controlSpec("focus", root.foreground, root.accent) : Border.none()
                radius: root.cornerRadius
                padding: Style.spacing.xxl
                clip: true

                Behavior on color {
                  ColorAnimation {
                    duration: 120
                  }
                }
                HoverHandler {
                  id: inputHover
                }

                Controls.ScrollView {
                  anchors.fill: parent
                  anchors.topMargin: inputSurface.contentTopInset
                  anchors.rightMargin: inputSurface.contentRightInset
                  anchors.bottomMargin: inputSurface.contentBottomInset
                  anchors.leftMargin: inputSurface.contentLeftInset
                  clip: true

                  Controls.TextArea {
                    id: inputEdit
                    readOnly: root.busy
                    color: root.foreground
                    selectionColor: Style.selectionFillFor(root.foreground, root.accent)
                    selectedTextColor: root.foreground
                    placeholderText: "Paste or type something you want to polish…"
                    placeholderTextColor: root.muted
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    wrapMode: TextEdit.Wrap
                    selectByMouse: true
                    background: null
                    padding: 0

                    property bool applyingLimit: false
                    onTextChanged: {
                      if (applyingLimit)
                        return;
                      var limited = Logic.utf8Prefix(text, root.maxInputBytes);
                      if (!limited.truncated)
                        return;
                      applyingLimit = true;
                      text = limited.text;
                      cursorPosition = length;
                      applyingLimit = false;
                      root.statusError = true;
                      root.statusText = "Input exceeds the 16 KiB limit";
                    }
                  }
                }
              }
            }

            RowLayout {
              id: quickFooter
              width: parent.width
              spacing: Style.spacing.sm

              Text {
                id: quickStatusIcon
                visible: root.busy || root.statusError || root.statusText !== "Ready"
                text: root.busy ? "󰑓" : (root.statusError ? "󰅙" : "󰄬")
                color: root.statusError ? root.issue : root.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.icon
                Layout.alignment: Qt.AlignVCenter

                RotationAnimation on rotation {
                  from: 0
                  to: 360
                  duration: 900
                  loops: Animation.Infinite
                  running: root.busy
                }
              }

              Text {
                id: quickStatus
                Layout.fillWidth: true
                text: root.busy || root.statusError || root.statusText !== "Ready" ? root.statusText : "Ready when you are"
                color: root.statusError ? root.issue : root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
                Layout.alignment: Qt.AlignVCenter
              }

              Button {
                id: runButton
                text: root.busy ? "Polishing…" : "Polish"
                iconText: root.busy ? "󰑓" : "󰁨"
                iconSpinning: root.busy
                selected: !root.busy && root.agentReady && inputEdit.text.trim() !== ""
                focusable: true
                foreground: root.foreground
                horizontalPadding: Style.spacing.xxl
                verticalPadding: Style.spacing.lg
                enabled: !root.busy && root.agentReady && inputEdit.text.trim() !== ""
                opacity: enabled ? 1 : 0.42
                onClicked: root.runFix()
              }
            }
          }

          Column {
            id: quickSuggestionContent
            visible: root.hasResult && !root.reviewExpanded
            width: parent.width
            spacing: root.contentSpacing

            RowLayout {
              width: parent.width

              Text {
                text: "QUICK FIX"
                color: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              Item {
                Layout.fillWidth: true
              }

              Text {
                text: root.suggestionDiff.changed ? "1 suggestion" : "Review complete"
                color: root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }

            TextPolishChangePreview {
              width: parent.width
              diff: root.suggestionDiff
            }

            RowLayout {
              width: parent.width
              spacing: Style.spacing.md

              Text {
                text: root.suggestionDiff.changed ? Logic.suggestionTitle(root.mode) : "NO CHANGES"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                Layout.alignment: Qt.AlignVCenter
              }

              Text {
                Layout.fillWidth: true
                text: Logic.suggestionReason(root.mode, root.suggestionDiff.changed)
                color: root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
                Layout.alignment: Qt.AlignVCenter
              }
            }
          }

          Row {
            id: reviewContent
            visible: root.hasResult && root.reviewExpanded
            width: parent.width
            height: visible ? Style.space(330) : 0
            spacing: root.contentSpacing

            Column {
              id: originalColumn
              width: Math.floor((parent.width - reviewDivider.width - parent.spacing * 2) * 0.59)
              height: parent.height
              spacing: Style.spacing.md

              RowLayout {
                width: parent.width

                Text {
                  id: originalLabel
                  text: "YOUR TEXT"
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }

                Item {
                  Layout.fillWidth: true
                }

                Text {
                  id: originalCount
                  text: Logic.wordCount(inputEdit.text) + " words"
                  color: root.muted
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }

              BorderSurface {
                width: parent.width
                height: parent.height - originalLabel.height - parent.spacing
                color: root.softFill
                borderSpec: Border.none()
                radius: root.cornerRadius
                padding: Style.spacing.xxl
                clip: true

                Controls.ScrollView {
                  anchors.fill: parent
                  anchors.margins: Style.spacing.xxl
                  clip: true

                  Controls.TextArea {
                    readOnly: true
                    text: Logic.highlightedOriginal(root.suggestionDiff, inputEdit.text)
                    textFormat: TextEdit.RichText
                    color: root.foreground
                    selectionColor: Style.selectionFillFor(root.foreground, root.accent)
                    selectedTextColor: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    wrapMode: TextEdit.Wrap
                    selectByMouse: true
                    background: null
                    padding: 0
                  }
                }
              }
            }

            Rectangle {
              id: reviewDivider
              width: Math.max(1, Style.normalBorderWidth)
              height: parent.height
              color: root.border
              opacity: 0.7
            }

            Column {
              id: suggestionColumn
              width: Math.max(0, parent.width - originalColumn.width - reviewDivider.width - parent.spacing * 2)
              height: parent.height
              spacing: Style.spacing.md

              Text {
                text: root.suggestionDiff.changed ? "1 SUGGESTION" : "REVIEW COMPLETE"
                color: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              BorderSurface {
                width: parent.width
                height: parent.height - parent.spacing - Style.font.caption
                color: root.accentFill
                borderSpec: Border.none()
                radius: root.cornerRadius
                padding: Style.spacing.xxl

                Column {
                  x: parent.contentLeftInset
                  y: parent.contentTopInset
                  width: parent.width - parent.contentLeftInset - parent.contentRightInset
                  spacing: Style.spacing.lg

                  Text {
                    text: root.suggestionDiff.changed ? Logic.suggestionTitle(root.mode) : "NO CHANGES"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }

                  Text {
                    width: parent.width
                    text: Logic.suggestionReason(root.mode, root.suggestionDiff.changed)
                    color: root.muted
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    wrapMode: Text.Wrap
                  }

                  TextPolishChangePreview {
                    width: parent.width
                    diff: root.suggestionDiff
                    compact: true
                  }
                }
              }
            }
          }

          RowLayout {
            id: resultActions
            visible: root.hasResult
            width: parent.width
            spacing: Style.spacing.sm

            Button {
              id: acceptButton
              text: "Accept"
              iconText: "󰄬"
              selected: true
              focusable: true
              foreground: root.foreground
              horizontalPadding: Style.spacing.xxl
              verticalPadding: Style.spacing.lg
              enabled: !copyProc.running
              opacity: enabled ? 1 : 0.42
              onClicked: root.acceptSuggestion()
            }

            Button {
              text: "Copy"
              iconText: "󰆏"
              focusable: true
              foreground: root.muted
              horizontalPadding: Style.spacing.lg
              verticalPadding: Style.spacing.lg
              enabled: !copyProc.running
              onClicked: root.copyResult()
            }

            Button {
              text: "Dismiss"
              focusable: true
              foreground: root.muted
              horizontalPadding: Style.spacing.lg
              verticalPadding: Style.spacing.lg
              enabled: !copyProc.running
              onClicked: root.dismissSuggestion()
            }

            Item {
              Layout.fillWidth: true
            }

            Button {
              text: root.reviewExpanded ? "Quick fix" : "Review details"
              iconText: root.reviewExpanded ? "󰘎" : "󰅂"
              focusable: true
              foreground: root.muted
              horizontalPadding: Style.spacing.lg
              verticalPadding: Style.spacing.lg
              enabled: !copyProc.running
              onClicked: {
                if (root.reviewExpanded)
                  root.showQuickFix();
                else
                  root.showReview();
              }
            }
          }
        }
      }
    }
  }
}
