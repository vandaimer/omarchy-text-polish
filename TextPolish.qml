import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import qs.Ui
import "TextPolishLogic.js" as Logic

Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool opened: false
  property bool busy: false
  property bool processExited: false
  property bool runFinalized: false
  property int processExitCode: -1
  property string processOutput: ""
  property string processError: ""
  property bool processOutputOverflow: false
  property bool processErrorOverflow: false
  property string pendingRunText: ""
  property string pendingCopyText: ""
  property string copyError: ""
  property string clipboardOutput: ""
  property string clipboardError: ""
  property bool clipboardOutputOverflow: false
  property bool clipboardErrorOverflow: false
  property string mode: "fix"
  property string resultText: ""
  property string statusText: "Ready"
  property bool statusError: false
  property bool acceptingSuggestion: false
  property string pendingAcceptText: ""
  property bool reviewExpanded: false
  property string defaultAgent: ""
  property string defaultAgentName: "Default agent"
  property bool agentReady: false
  property string agentOutput: ""
  property string agentError: ""
  property bool agentExited: false
  property int agentExitCode: -1

  readonly property string pluginDir: Quickshell.env("HOME") + "/.config/omarchy/plugins/vandaimer.text-polish"
  readonly property string helperPath: root.pluginDir + "/text-polish"
  readonly property bool hasResult: root.resultText.trim() !== ""
  readonly property var suggestionDiff: Logic.computeDiff(inputEdit.text, root.resultText)
  readonly property string viewState: Logic.viewState(root.resultText, root.reviewExpanded)
  readonly property int maxInputBytes: 16384
  readonly property int maxOutputChars: 65537
  readonly property int maxErrorChars: 16385
  readonly property int runTimeoutMs: 120000

  property color background: Color.menu.background
  property color foreground: Color.menu.text
  property color muted: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.58)
  property color border: Color.menu.border
  property color accent: Color.accent
  property color issue: Qt.rgba(0.82, 0.32, 0.28, 1)
  property color scrim: Color.menu.scrim
  property color softFill: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.045)
  property color softFillHover: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.07)
  property color accentFill: Qt.rgba(accent.r, accent.g, accent.b, 0.12)
  property var cardBorderSpec: Border.surfaceSpec("menu", "border", border, Math.max(1, Style.normalBorderWidth))
  readonly property int cornerRadius: Style.cornerRadius
  property string fontFamily: Style.font.menuFamily
  property int contentMargin: Style.spacing.panelPadding
  property int contentSpacing: Style.spacing.xxl
  property int cardWidth: Math.min(Style.space(root.viewState === "review" ? 900 : 620), panel.width - Style.gapsOut * 2)

  function open(payloadJson) {
    var payload = ({})
    try { payload = JSON.parse(payloadJson || "{}") } catch (e) { payload = ({}) }

    // Never let a missed exit notification leave stale UI state that discards
    // the next explicit input.
    if (root.busy && !fixProc.running) root.recoverStoppedRun()

    root.opened = true
    root.statusError = false
    if (!root.busy) {
      root.resultText = ""
      root.acceptingSuggestion = false
      root.pendingAcceptText = ""
      root.reviewExpanded = false
      root.loadDefaultAgent()
      if (payload.text) {
        root.setInputText(String(payload.text), "Input")
        Qt.callLater(function() { inputEdit.forceActiveFocus() })
      } else {
        root.statusText = "Reading clipboard…"
        root.clipboardOutput = ""
        root.clipboardError = ""
        root.clipboardOutputOverflow = false
        root.clipboardErrorOverflow = false
        if (!clipboardProc.running) clipboardProc.running = true
      }
    }
    Qt.callLater(function() { inputEdit.forceActiveFocus() })
  }

  function close() {
    root.opened = false
  }

  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "vandaimer.text-polish")
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  function modeLabel() {
    return Logic.modeLabel(root.mode)
  }

  function suggestionTitle() {
    return Logic.suggestionTitle(root.mode)
  }

  function suggestionReason() {
    return Logic.suggestionReason(root.mode, root.suggestionDiff.changed)
  }

  function computeDiff(originalValue, suggestionValue) {
    return Logic.computeDiff(originalValue, suggestionValue)
  }

  function compactChange(value, emptyLabel) {
    return Logic.compactChange(value, emptyLabel)
  }

  function escapeHtml(value) {
    return Logic.escapeHtml(value)
  }

  function highlightedOriginal() {
    return Logic.highlightedOriginal(root.suggestionDiff, inputEdit.text)
  }

  function wordCount(value) {
    return Logic.wordCount(value)
  }

  function utf8Prefix(value, byteLimit) {
    return Logic.utf8Prefix(value, byteLimit)
  }

  function utf8ByteLength(value) {
    return Logic.utf8ByteLength(value)
  }

  function writeFramed(process, value) {
    var text = String(value || "")
    process.write(root.utf8ByteLength(text) + "\n" + text)
  }

  function setInputText(value, sourceLabel) {
    var limited = root.utf8Prefix(value, root.maxInputBytes)
    inputEdit.text = limited.text
    if (limited.truncated) {
      root.statusError = true
      root.statusText = sourceLabel + " exceeds the 16 KiB limit"
    }
  }

  function appendLimited(current, chunk, limit) {
    var addition = String(chunk || "") + "\n"
    if (current.length >= limit) return { text: current, overflow: true }
    var remaining = limit - current.length
    return {
      text: current + addition.slice(0, remaining),
      overflow: addition.length > remaining
    }
  }

  function withoutFramingNewline(value) {
    var text = String(value || "")
    return text.endsWith("\n") ? text.slice(0, -1) : text
  }

  function loadDefaultAgent() {
    root.agentReady = false
    root.defaultAgent = ""
    root.defaultAgentName = "Default agent"
    root.agentExited = false
    root.agentExitCode = -1
    root.agentOutput = ""
    root.agentError = ""
    if (!agentProc.running) agentProc.running = true
  }

  function maybeFinishAgent() {
    if (!root.agentExited) return

    var output = root.withoutFramingNewline(root.agentOutput)
    var error = root.withoutFramingNewline(root.agentError)
    if (root.agentExitCode === 0 && output.trim() !== "") {
      var fields = output.trim().split("\t")
      root.defaultAgent = fields[0]
      root.defaultAgentName = fields.length > 1 ? fields[1] : fields[0]
      root.agentOutput = ""
      root.agentError = ""
      root.agentReady = true
      root.statusError = false
      root.statusText = "Ready"
      return
    }

    root.agentReady = false
    root.agentOutput = ""
    root.agentError = ""
    root.statusError = true
    root.statusText = error.trim() || "Set a default Omarchy agent"
  }

  function runFix() {
    if (root.busy || fixProc.running || !root.agentReady || inputEdit.text.trim() === "") return

    root.busy = true
    root.statusError = false
    root.statusText = root.modeLabel() + " with " + root.defaultAgentName + "…"
    root.processExited = false
    root.runFinalized = false
    root.processExitCode = -1
    root.processOutput = ""
    root.processError = ""
    root.processOutputOverflow = false
    root.processErrorOverflow = false
    root.resultText = ""
    root.acceptingSuggestion = false
    root.pendingAcceptText = ""
    root.reviewExpanded = false

    root.pendingRunText = inputEdit.text
    fixProc.command = [root.helperPath, "--run", root.mode, "--no-copy"]
    runTimeout.restart()
    fixProc.running = true
  }

  function recoverStoppedRun() {
    runTimeout.stop()
    runExitFallback.stop()
    root.busy = false
    root.processExited = false
    root.runFinalized = true
    root.processExitCode = -1
    root.processOutput = ""
    root.processError = ""
    root.processOutputOverflow = false
    root.processErrorOverflow = false
    root.pendingRunText = ""
  }

  function maybeFinishRun() {
    if (!root.processExited || root.runFinalized) return

    root.runFinalized = true
    runTimeout.stop()
    runExitFallback.stop()
    root.busy = false
    root.pendingRunText = ""
    var output = root.withoutFramingNewline(root.processOutput)
    var error = root.withoutFramingNewline(root.processError)
    if (root.processOutputOverflow || root.processErrorOverflow) {
      root.processOutput = ""
      root.processError = ""
      root.statusError = true
      root.statusText = "Agent output exceeded the safety limit"
      Qt.callLater(function() { inputEdit.forceActiveFocus() })
      return
    }
    if (root.processExitCode === 0 && output.trim() !== "") {
      root.resultText = output
      root.processOutput = ""
      root.processError = ""
      root.statusError = false
      root.statusText = "Suggestion ready"
      root.reviewExpanded = false
      Qt.callLater(function() { quickAcceptButton.forceActiveFocus() })
      return
    }

    root.statusError = true
    root.statusText = error.trim() || "Could not process the text"
    root.processOutput = ""
    root.processError = ""
    Qt.callLater(function() { inputEdit.forceActiveFocus() })
  }

  function copyResult() {
    if (!root.hasResult || copyProc.running) return
    root.acceptingSuggestion = false
    root.pendingAcceptText = ""
    root.pendingCopyText = root.resultText
    root.copyError = ""
    copyProc.running = true
  }

  function acceptSuggestion() {
    if (!root.hasResult || copyProc.running) return
    root.acceptingSuggestion = true
    root.pendingAcceptText = root.resultText
    root.pendingCopyText = root.resultText
    root.copyError = ""
    root.statusError = false
    root.statusText = "Accepting suggestion…"
    copyProc.running = true
  }

  function dismissSuggestion() {
    if (!root.hasResult || copyProc.running) return
    root.resultText = ""
    root.acceptingSuggestion = false
    root.pendingAcceptText = ""
    root.reviewExpanded = false
    root.statusError = false
    root.statusText = "Suggestion dismissed"
    Qt.callLater(function() { inputEdit.forceActiveFocus() })
  }

  function showReview() {
    if (!root.hasResult) return
    root.reviewExpanded = true
    Qt.callLater(function() { acceptButton.forceActiveFocus() })
  }

  function showQuickFix() {
    if (!root.hasResult) return
    root.reviewExpanded = false
    Qt.callLater(function() { quickAcceptButton.forceActiveFocus() })
  }

  Process {
    id: agentProc
    command: [root.helperPath, "--agent"]
    stdout: SplitParser {
      onRead: function(line) {
        var appended = root.appendLimited(root.agentOutput, line, 1025)
        root.agentOutput = appended.text
      }
    }
    stderr: SplitParser {
      onRead: function(line) {
        var appended = root.appendLimited(root.agentError, line, 1025)
        root.agentError = appended.text
      }
    }
    onExited: function(exitCode) {
      root.agentExitCode = exitCode
      root.agentExited = true
      Qt.callLater(root.maybeFinishAgent)
    }
  }

  Process {
    id: clipboardProc
    command: [root.helperPath, "--clipboard"]
    stdout: SplitParser {
      onRead: function(line) {
        var appended = root.appendLimited(root.clipboardOutput, line, root.maxInputBytes + 1)
        root.clipboardOutput = appended.text
        root.clipboardOutputOverflow = root.clipboardOutputOverflow || appended.overflow
      }
    }
    stderr: SplitParser {
      onRead: function(line) {
        var appended = root.appendLimited(root.clipboardError, line, root.maxErrorChars)
        root.clipboardError = appended.text
        root.clipboardErrorOverflow = root.clipboardErrorOverflow || appended.overflow
      }
    }
    onExited: function(exitCode) {
      Qt.callLater(function() {
        if (!root.busy) {
          var clipboardText = root.withoutFramingNewline(root.clipboardOutput)
          var clipboardError = root.withoutFramingNewline(root.clipboardError)
          if (exitCode === 0 && !root.clipboardOutputOverflow) {
            root.setInputText(clipboardText, "Clipboard")
            if (!root.statusError) root.statusText = "Ready"
          } else {
            root.statusText = root.clipboardErrorOverflow ? "Clipboard error exceeded the safety limit" : (clipboardError.trim() || "Clipboard is empty")
            root.statusError = exitCode !== 0
          }
        }
        root.clipboardOutput = ""
        root.clipboardError = ""
        inputEdit.cursorPosition = inputEdit.length
        inputEdit.forceActiveFocus()
      })
    }
  }

  Process {
    id: fixProc
    command: []
    stdinEnabled: true
    stdout: SplitParser {
      onRead: function(line) {
        var appended = root.appendLimited(root.processOutput, line, root.maxOutputChars)
        root.processOutput = appended.text
        root.processOutputOverflow = root.processOutputOverflow || appended.overflow
        if (appended.overflow && fixProc.running) fixProc.signal(9)
      }
    }
    stderr: SplitParser {
      onRead: function(line) {
        var appended = root.appendLimited(root.processError, line, root.maxErrorChars)
        root.processError = appended.text
        root.processErrorOverflow = root.processErrorOverflow || appended.overflow
        if (appended.overflow && fixProc.running) fixProc.signal(9)
      }
    }
    onStarted: {
      root.writeFramed(fixProc, root.pendingRunText)
      root.pendingRunText = ""
    }
    onExited: function(exitCode) {
      root.processExitCode = exitCode
      root.processExited = true
      Qt.callLater(root.maybeFinishRun)
    }
    onRunningChanged: {
      if (!running && root.busy && !root.processExited)
        runExitFallback.restart()
    }
  }

  Timer {
    id: runExitFallback
    interval: 100
    repeat: false
    onTriggered: {
      if (!root.busy || fixProc.running || root.processExited) return
      if (root.processError.trim() === "")
        root.processError = "Processing stopped unexpectedly\n"
      root.processExitCode = -1
      root.processExited = true
      root.maybeFinishRun()
    }
  }

  Timer {
    id: runTimeout
    interval: root.runTimeoutMs
    repeat: false
    onTriggered: {
      if (!root.busy) return
      root.processError = "Processing timed out after 2 minutes\n"
      root.processExitCode = -1
      root.processExited = true
      root.pendingRunText = ""
      if (fixProc.running) fixProc.signal(9)
      root.maybeFinishRun()
    }
  }

  Process {
    id: copyProc
    command: [root.helperPath, "--copy"]
    stdinEnabled: true
    stderr: SplitParser {
      onRead: function(line) {
        var appended = root.appendLimited(root.copyError, line, root.maxErrorChars)
        root.copyError = appended.text
      }
    }
    onStarted: {
      root.writeFramed(copyProc, root.pendingCopyText)
      root.pendingCopyText = ""
    }
    onExited: function(exitCode) {
      root.statusError = exitCode !== 0
      if (exitCode === 0 && root.acceptingSuggestion) {
        inputEdit.text = root.pendingAcceptText
        inputEdit.cursorPosition = inputEdit.length
        root.resultText = ""
        root.reviewExpanded = false
        root.statusText = "Accepted and copied"
        Qt.callLater(function() { inputEdit.forceActiveFocus() })
      } else {
        root.statusText = exitCode === 0 ? "Copied to clipboard" : (root.withoutFramingNewline(root.copyError).trim() || "Could not copy the text")
      }
      root.acceptingSuggestion = false
      root.pendingAcceptText = ""
      root.copyError = ""
    }
  }

  PanelWindow {
    id: panel
    visible: root.opened
    anchors { top: true; bottom: true; left: true; right: true }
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
        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
      }

      Behavior on height {
        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
      }

      MouseArea { anchors.fill: parent; onClicked: {} }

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

        Row {
          id: header
          width: parent.width
          height: Math.max(brandMark.height, titleLabel.implicitHeight, closeButton.implicitHeight)
          spacing: Style.spacing.md

          Rectangle {
            id: brandMark
            width: Style.space(30)
            height: width
            radius: root.cornerRadius
            color: root.accentFill
            anchors.verticalCenter: parent.verticalCenter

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
            anchors.verticalCenter: parent.verticalCenter
          }

          Item {
            width: Math.max(0, parent.width - brandMark.width - titleLabel.width - agentState.width - escapeHint.width - closeButton.width - parent.spacing * 5)
            height: 1
          }

          Row {
            id: agentState
            spacing: Style.spacing.sm
            anchors.verticalCenter: parent.verticalCenter

            Rectangle {
              width: Style.space(6)
              height: width
              radius: width / 2
              color: root.statusError ? root.issue : (root.agentReady ? root.accent : root.muted)
              anchors.verticalCenter: parent.verticalCenter
            }

            Text {
              text: root.agentReady
                ? root.defaultAgentName + " · " + (root.busy ? "working" : "ready")
                : "Connecting…"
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
            anchors.verticalCenter: parent.verticalCenter
          }

          Button {
            id: closeButton
            iconText: "󰅖"
            tooltipText: "Close"
            foreground: root.muted
            focusable: true
            horizontalPadding: Style.spacing.sm
            verticalPadding: Style.spacing.sm
            anchors.verticalCenter: parent.verticalCenter
            onClicked: root.dismiss()
          }
        }

        Column {
          id: quickContent
          visible: !root.hasResult
          width: parent.width
          spacing: root.contentSpacing

          Item {
            width: parent.width
            height: quickModes.implicitHeight

            Row {
              id: quickModes
              spacing: Style.spacing.xs

              Repeater {
                model: [
                  { value: "fix", label: "Fix" },
                  { value: "improve", label: "Improve" },
                  { value: "shorten", label: "Shorten" },
                  { value: "formal", label: "Formal" }
                ]

                delegate: Button {
                  required property var modelData
                  text: modelData.label
                  selected: root.mode === modelData.value
                  focusable: true
                  foreground: root.foreground
                  background: "transparent"
                  accent: root.accent
                  fontFamily: root.fontFamily
                  fontSize: Style.font.caption
                  horizontalPadding: Style.spacing.lg
                  verticalPadding: Style.spacing.sm
                  onClicked: {
                    root.mode = modelData.value
                    Qt.callLater(function() { inputEdit.forceActiveFocus() })
                  }
                }
              }
            }

            Text {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              text: "Ctrl  ↵"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          Column {
            width: parent.width
            spacing: Style.spacing.md

            Row {
              width: parent.width
              height: Math.max(inputLabel.implicitHeight, inputCount.implicitHeight)

              Text {
                id: inputLabel
                text: "YOUR TEXT"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              Item { width: Math.max(0, parent.width - inputLabel.width - inputCount.width); height: 1 }

              Text {
                id: inputCount
                text: root.wordCount(inputEdit.text) + " words"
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
              borderSpec: inputEdit.activeFocus
                ? Border.controlSpec("focus", root.foreground, root.accent)
                : Border.none()
              radius: root.cornerRadius
              padding: Style.spacing.xxl
              clip: true

              Behavior on color { ColorAnimation { duration: 120 } }
              HoverHandler { id: inputHover }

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
                    if (applyingLimit) return
                    var limited = root.utf8Prefix(text, root.maxInputBytes)
                    if (!limited.truncated) return
                    applyingLimit = true
                    text = limited.text
                    cursorPosition = length
                    applyingLimit = false
                    root.statusError = true
                    root.statusText = "Input exceeds the 16 KiB limit"
                  }

                }
              }
            }
          }

          Row {
            id: quickFooter
            width: parent.width
            height: Math.max(runButton.implicitHeight, quickStatus.implicitHeight)
            spacing: Style.spacing.sm

            Text {
              id: quickStatusIcon
              visible: root.busy || root.statusError || root.statusText !== "Ready"
              text: root.busy ? "󰑓" : (root.statusError ? "󰅙" : "󰄬")
              color: root.statusError ? root.issue : root.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.icon
              anchors.verticalCenter: parent.verticalCenter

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
              width: Math.max(0, parent.width - quickStatusIcon.width - runButton.width - parent.spacing * 2)
              text: root.busy || root.statusError || root.statusText !== "Ready" ? root.statusText : "Ready when you are"
              color: root.statusError ? root.issue : root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
              anchors.verticalCenter: parent.verticalCenter
            }

            Button {
              id: runButton
              text: root.busy ? "Polishing…" : "Polish"
              iconText: root.busy ? "󰑓" : "󰁨"
              iconSpinning: root.busy
              selected: !root.busy && root.agentReady && inputEdit.text.trim() !== ""
              focusable: true
              foreground: root.foreground
              background: "transparent"
              accent: root.accent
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

          Row {
            width: parent.width
            height: Math.max(quickFixLabel.implicitHeight, quickSuggestionCount.implicitHeight)

            Text {
              id: quickFixLabel
              text: "QUICK FIX"
              color: root.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            Item { width: Math.max(0, parent.width - quickFixLabel.width - quickSuggestionCount.width); height: 1 }

            Text {
              id: quickSuggestionCount
              text: root.suggestionDiff.changed ? "1 suggestion" : "Review complete"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          BorderSurface {
            width: parent.width
            height: Style.space(82)
            color: root.softFill
            borderSpec: Border.none()
            radius: root.cornerRadius
            padding: Style.spacing.xxl

            Row {
              x: parent.contentLeftInset
              y: parent.contentTopInset
              width: parent.width - parent.contentLeftInset - parent.contentRightInset
              height: parent.height - parent.contentTopInset - parent.contentBottomInset
              spacing: Style.spacing.lg

              Text {
                width: Math.max(0, (parent.width - quickDiffArrow.width - parent.spacing * 2) / 2)
                text: root.compactChange(root.suggestionDiff.originalChange, root.suggestionDiff.changed ? "Nothing" : "No change")
                color: root.suggestionDiff.changed ? root.issue : root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.strikeout: root.suggestionDiff.changed
                elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                id: quickDiffArrow
                text: "→"
                color: root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.heading
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                width: Math.max(0, (parent.width - quickDiffArrow.width - parent.spacing * 2) / 2)
                text: root.compactChange(root.suggestionDiff.suggestionChange, root.suggestionDiff.changed ? "Nothing" : "Looks good")
                color: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.bold: true
                elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
              }
            }
          }

          Row {
            width: parent.width
            height: Math.max(quickReason.implicitHeight, quickCategory.implicitHeight)
            spacing: Style.spacing.md

            Text {
              id: quickCategory
              text: root.suggestionDiff.changed ? root.suggestionTitle() : "NO CHANGES"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              anchors.verticalCenter: parent.verticalCenter
            }

            Text {
              id: quickReason
              width: Math.max(0, parent.width - quickCategory.width - parent.spacing)
              text: root.suggestionReason()
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          Row {
            width: parent.width
            height: Math.max(quickAcceptButton.implicitHeight, quickCopyButton.implicitHeight, quickDismissButton.implicitHeight, quickReviewButton.implicitHeight)
            spacing: Style.spacing.sm

            Button {
              id: quickAcceptButton
              text: root.suggestionDiff.changed ? "Accept" : "Copy"
              iconText: root.suggestionDiff.changed ? "󰄬" : "󰆏"
              selected: true
              focusable: true
              foreground: root.foreground
              background: "transparent"
              accent: root.accent
              horizontalPadding: Style.spacing.xxl
              verticalPadding: Style.spacing.lg
              enabled: !copyProc.running
              opacity: enabled ? 1 : 0.42
              onClicked: root.acceptSuggestion()
            }

            Button {
              id: quickCopyButton
              text: "Copy"
              iconText: "󰆏"
              focusable: true
              foreground: root.muted
              background: "transparent"
              accent: root.accent
              horizontalPadding: Style.spacing.lg
              verticalPadding: Style.spacing.lg
              enabled: !copyProc.running
              onClicked: root.copyResult()
            }

            Button {
              id: quickDismissButton
              text: "Dismiss"
              focusable: true
              foreground: root.muted
              background: "transparent"
              accent: root.accent
              horizontalPadding: Style.spacing.lg
              verticalPadding: Style.spacing.lg
              enabled: !copyProc.running
              onClicked: root.dismissSuggestion()
            }

            Item {
              width: Math.max(0, parent.width - quickAcceptButton.width - quickCopyButton.width - quickDismissButton.width - quickReviewButton.width - parent.spacing * 4)
              height: 1
            }

            Button {
              id: quickReviewButton
              text: "Review details"
              iconText: "󰅂"
              focusable: true
              foreground: root.muted
              background: "transparent"
              accent: root.accent
              horizontalPadding: Style.spacing.lg
              verticalPadding: Style.spacing.lg
              enabled: !copyProc.running
              onClicked: root.showReview()
            }
          }

          Item {
            width: parent.width
            height: Math.max(quickResultModes.implicitHeight, quickResultHint.implicitHeight)

            Row {
              id: quickResultModes
              spacing: Style.spacing.xs

              Repeater {
                model: [
                  { value: "fix", label: "Fix" },
                  { value: "improve", label: "Improve" },
                  { value: "shorten", label: "Shorten" },
                  { value: "formal", label: "Formal" }
                ]

                delegate: Button {
                  required property var modelData
                  text: modelData.label
                  selected: root.mode === modelData.value
                  focusable: true
                  foreground: root.foreground
                  background: "transparent"
                  accent: root.accent
                  fontFamily: root.fontFamily
                  fontSize: Style.font.caption
                  horizontalPadding: Style.spacing.lg
                  verticalPadding: Style.spacing.sm
                  enabled: !copyProc.running
                  onClicked: {
                    root.mode = modelData.value
                    root.dismissSuggestion()
                  }
                }
              }
            }

            Text {
              id: quickResultHint
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              text: "Enter accept  ·  Ctrl+D dismiss"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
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

            Row {
              width: parent.width
              height: Math.max(originalLabel.implicitHeight, originalCount.implicitHeight)

              Text {
                id: originalLabel
                text: "YOUR TEXT"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              Item { width: Math.max(0, parent.width - originalLabel.width - originalCount.width); height: 1 }

              Text {
                id: originalCount
                text: root.wordCount(inputEdit.text) + " words"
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
                  text: root.highlightedOriginal()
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
                  text: root.suggestionDiff.changed ? root.suggestionTitle() : "NO CHANGES"
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }

                Text {
                  width: parent.width
                  text: root.suggestionReason()
                  color: root.muted
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  wrapMode: Text.Wrap
                }

                BorderSurface {
                  width: parent.width
                  height: Style.space(70)
                  color: root.softFill
                  borderSpec: Border.none()
                  radius: root.cornerRadius
                  padding: Style.spacing.lg

                  Row {
                    x: parent.contentLeftInset
                    y: parent.contentTopInset
                    width: parent.width - parent.contentLeftInset - parent.contentRightInset
                    height: parent.height - parent.contentTopInset - parent.contentBottomInset
                    spacing: Style.spacing.md

                    Text {
                      width: Math.max(0, (parent.width - diffArrow.width - parent.spacing * 2) / 2)
                      text: root.compactChange(root.suggestionDiff.originalChange, root.suggestionDiff.changed ? "Nothing" : "No change")
                      color: root.suggestionDiff.changed ? root.issue : root.muted
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                      font.strikeout: root.suggestionDiff.changed
                      elide: Text.ElideRight
                      anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                      id: diffArrow
                      text: "→"
                      color: root.muted
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.body
                      anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                      width: Math.max(0, (parent.width - diffArrow.width - parent.spacing * 2) / 2)
                      text: root.compactChange(root.suggestionDiff.suggestionChange, root.suggestionDiff.changed ? "Nothing" : "Looks good")
                      color: root.accent
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                      font.bold: true
                      elide: Text.ElideRight
                      anchors.verticalCenter: parent.verticalCenter
                    }
                  }
                }

                Row {
                  width: parent.width
                  height: Math.max(acceptButton.implicitHeight, dismissButton.implicitHeight)
                  spacing: Style.spacing.md

                  Button {
                    id: acceptButton
                    text: root.suggestionDiff.changed ? "Accept" : "Copy"
                    iconText: root.suggestionDiff.changed ? "󰄬" : "󰆏"
                    selected: true
                    focusable: true
                    foreground: root.foreground
                    background: "transparent"
                    accent: root.accent
                    horizontalPadding: Style.spacing.xxl
                    verticalPadding: Style.spacing.lg
                    enabled: !copyProc.running
                    opacity: enabled ? 1 : 0.42
                    onClicked: root.acceptSuggestion()
                  }

                  Button {
                    id: dismissButton
                    text: "Dismiss"
                    focusable: true
                    foreground: root.muted
                    background: "transparent"
                    accent: root.accent
                    horizontalPadding: Style.spacing.lg
                    verticalPadding: Style.spacing.lg
                    enabled: !copyProc.running
                    onClicked: root.dismissSuggestion()
                  }
                }

                Text {
                  text: "Enter accept  ·  Ctrl+D dismiss"
                  color: root.muted
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }
            }
          }
        }

        Item {
          id: reviewFooter
          visible: root.hasResult && root.reviewExpanded
          width: parent.width
          height: visible ? Math.max(reviewModes.implicitHeight, reviewFooterActions.implicitHeight) : 0

          Row {
            id: reviewModes
            spacing: Style.spacing.xs

            Repeater {
              model: [
                { value: "fix", label: "Fix" },
                { value: "improve", label: "Improve" },
                { value: "shorten", label: "Shorten" },
                { value: "formal", label: "Formal" }
              ]

              delegate: Button {
                required property var modelData
                text: modelData.label
                selected: root.mode === modelData.value
                focusable: true
                foreground: root.foreground
                background: "transparent"
                accent: root.accent
                fontFamily: root.fontFamily
                fontSize: Style.font.caption
                horizontalPadding: Style.spacing.lg
                verticalPadding: Style.spacing.sm
                enabled: !copyProc.running
                onClicked: {
                  root.mode = modelData.value
                  root.dismissSuggestion()
                }
              }
            }
          }

          Row {
            id: reviewFooterActions
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.spacing.xs

            Button {
              text: "Quick fix"
              iconText: "󰘎"
              focusable: true
              foreground: root.muted
              background: "transparent"
              accent: root.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.spacing.lg
              verticalPadding: Style.spacing.sm
              enabled: !copyProc.running
              onClicked: root.showQuickFix()
            }

            Button {
              id: copySuggestionButton
              text: "Copy result"
              iconText: "󰆏"
              focusable: true
              foreground: root.muted
              background: "transparent"
              accent: root.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.spacing.lg
              verticalPadding: Style.spacing.sm
              enabled: !copyProc.running
              onClicked: root.copyResult()
            }
          }
        }
        }
      }
    }
  }
}
