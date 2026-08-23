import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import qs.Ui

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
  property string statusText: "Ready"
  property bool statusError: false
  property string defaultAgent: ""
  property string defaultAgentName: "Default agent"
  property bool agentReady: false
  property string agentOutput: ""
  property string agentError: ""
  property bool agentExited: false
  property int agentExitCode: -1

  readonly property string pluginDir: Quickshell.env("HOME") + "/.config/omarchy/plugins/vandaimer.text-polish"
  readonly property string helperPath: root.pluginDir + "/text-polish"
  readonly property bool hasResult: resultEdit.text.trim() !== ""
  readonly property int maxInputBytes: 16384
  readonly property int maxOutputChars: 65537
  readonly property int maxErrorChars: 16385
  readonly property int runTimeoutMs: 120000

  property color background: Color.menu.background
  property color foreground: Color.menu.text
  property color muted: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.58)
  property color border: Color.menu.border
  property color accent: Color.accent
  property color scrim: Color.menu.scrim
  property var cardBorderSpec: Border.surfaceSpec("menu", "border", border, Math.max(1, Style.space(2)))
  readonly property int cornerRadius: Style.cornerRadius
  property string fontFamily: Style.font.menuFamily
  property int contentMargin: Style.spacing.panelPadding
  property int contentSpacing: Style.spacing.sm
  property int cardWidth: Math.min(
    Math.max(Style.space(420), modeButtons.implicitWidth + contentMargin * 2 + Style.spacing.xs),
    panel.width - Style.gapsOut * 2)

  function open(payloadJson) {
    var payload = ({})
    try { payload = JSON.parse(payloadJson || "{}") } catch (e) { payload = ({}) }

    // Never let a missed exit notification leave stale UI state that discards
    // the next explicit input.
    if (root.busy && !fixProc.running) root.recoverStoppedRun()

    root.opened = true
    root.statusError = false
    if (!root.busy) {
      resultEdit.text = ""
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
    if (root.mode === "improve") return "Improve"
    if (root.mode === "shorten") return "Shorten"
    if (root.mode === "formal") return "Formalize"
    return "Fix"
  }

  function utf8Prefix(value, byteLimit) {
    var text = String(value || "")
    var bytes = 0
    var index = 0
    while (index < text.length) {
      var codePoint = text.codePointAt(index)
      var units = codePoint > 0xffff ? 2 : 1
      var width = codePoint <= 0x7f ? 1 : (codePoint <= 0x7ff ? 2 : (codePoint <= 0xffff ? 3 : 4))
      if (bytes + width > byteLimit) break
      bytes += width
      index += units
    }
    return { text: text.slice(0, index), truncated: index < text.length }
  }

  function utf8ByteLength(value) {
    var text = String(value || "")
    var bytes = 0
    var index = 0
    while (index < text.length) {
      var codePoint = text.codePointAt(index)
      bytes += codePoint <= 0x7f ? 1 : (codePoint <= 0x7ff ? 2 : (codePoint <= 0xffff ? 3 : 4))
      index += codePoint > 0xffff ? 2 : 1
    }
    return bytes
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
    resultEdit.text = ""

    root.pendingRunText = inputEdit.text
    fixProc.command = [root.helperPath, "--run", root.mode]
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
      resultEdit.text = output
      root.processOutput = ""
      root.processError = ""
      resultEdit.cursorPosition = 0
      root.statusError = false
      root.statusText = "Copied to clipboard"
      Qt.callLater(function() { resultEdit.forceActiveFocus() })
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
    root.pendingCopyText = resultEdit.text
    root.copyError = ""
    copyProc.running = true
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
      root.statusText = exitCode === 0 ? "Copied to clipboard" : (root.withoutFramingNewline(root.copyError).trim() || "Could not copy the text")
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
      color: root.scrim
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

      Behavior on height {
        NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
      }

      MouseArea { anchors.fill: parent; onClicked: {} }

      Column {
        id: content
        x: card.contentLeftInset
        y: card.contentTopInset
        width: card.width - card.contentLeftInset - card.contentRightInset
        spacing: root.contentSpacing

        Row {
          id: header
          width: parent.width
          height: Math.max(titleRow.implicitHeight, agentBadge.height, closeButton.implicitHeight)
          spacing: Style.spacing.sm

          Row {
            id: titleRow
            spacing: Style.spacing.xs
            anchors.verticalCenter: parent.verticalCenter

            Text {
              text: "󰚩"
              color: root.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.icon
              anchors.verticalCenter: parent.verticalCenter
            }

            Text {
              text: "Text Polish"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.heading
              font.bold: true
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          BorderSurface {
            id: agentBadge
            width: agentText.implicitWidth + Style.spacing.md * 2
            height: Style.space(28)
            radius: height / 2
            color: Style.controlFill(false, false, root.foreground, root.accent)
            borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
            anchors.verticalCenter: parent.verticalCenter

            Text {
              id: agentText
              anchors.centerIn: parent
              text: root.agentReady ? "Default: " + root.defaultAgentName : "Reading default…"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          Item {
            width: Math.max(0, parent.width - titleRow.width - agentBadge.width - closeButton.width - parent.spacing * 3)
            height: 1
          }

          Button {
            id: closeButton
            iconText: "󰅖"
            tooltipText: "Close"
            foreground: root.foreground
            focusable: true
            anchors.verticalCenter: parent.verticalCenter
            onClicked: root.dismiss()
          }
        }

        Row {
          id: modeBar
          width: parent.width
          height: modeButtons.implicitHeight
          spacing: 0

          ButtonGroup {
            id: modeButtons
            options: [
              { value: "fix", label: "Fix" },
              { value: "improve", label: "Improve" },
              { value: "shorten", label: "Shorten" },
              { value: "formal", label: "Formalize" }
            ]
            value: root.mode
            foreground: root.foreground
            background: root.background
            accent: root.accent
            fontFamily: root.fontFamily
            onChanged: function(value) {
              root.mode = value
              Qt.callLater(function() { inputEdit.forceActiveFocus() })
            }
          }

        }

        Row {
          id: inputHeader
          width: parent.width
          height: Math.max(inputLabel.implicitHeight, inputCount.implicitHeight)

          Text {
            id: inputLabel
            text: "Text"
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            font.bold: true
          }

          Item { width: parent.width - inputLabel.width - inputCount.width; height: 1 }

          Text {
            id: inputCount
            text: inputEdit.length + " chars"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        BorderSurface {
          id: inputSurface
          width: parent.width
          height: Style.space(120)
          color: Style.controlFill(inputEdit.activeFocus, inputHover.hovered, root.foreground, root.accent)
          borderSpec: Border.controlSpec(inputEdit.activeFocus ? "focus" : (inputHover.hovered ? "hover-cursor" : "normal"), root.foreground, root.accent)
          radius: root.cornerRadius
          padding: Style.spacing.md
          clip: true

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
              color: root.foreground
              selectionColor: Style.selectionFillFor(root.foreground, root.accent)
              selectedTextColor: root.foreground
              placeholderText: "Paste or type your text…"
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

              Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape) {
                  root.dismiss()
                  event.accepted = true
                } else if ((event.modifiers & Qt.ControlModifier)
                           && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                  root.runFix()
                  event.accepted = true
                }
              }
            }
          }
        }

        Column {
          id: resultBlock
          width: parent.width
          visible: root.hasResult
          spacing: Style.spacing.xs

          Row {
            width: parent.width
            height: Math.max(resultLabel.implicitHeight, resultCount.implicitHeight)

            Text {
              id: resultLabel
              text: "Result"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              font.bold: true
            }

            Item { width: parent.width - resultLabel.width - resultCount.width; height: 1 }

            Text {
              id: resultCount
              text: resultEdit.length + " chars"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          BorderSurface {
            id: resultSurface
            width: parent.width
            height: Style.space(135)
            color: Style.controlFill(resultEdit.activeFocus, resultHover.hovered, root.foreground, root.accent)
            borderSpec: Border.controlSpec(resultEdit.activeFocus ? "focus" : (resultHover.hovered ? "hover-cursor" : "normal"), root.foreground, root.accent)
            radius: root.cornerRadius
            padding: Style.spacing.md
            clip: true

            HoverHandler { id: resultHover }

            Controls.ScrollView {
              anchors.fill: parent
              anchors.topMargin: resultSurface.contentTopInset
              anchors.rightMargin: resultSurface.contentRightInset
              anchors.bottomMargin: resultSurface.contentBottomInset
              anchors.leftMargin: resultSurface.contentLeftInset
              clip: true

              Controls.TextArea {
                id: resultEdit
                readOnly: true
                color: root.foreground
                selectionColor: Style.selectionFillFor(root.foreground, root.accent)
                selectedTextColor: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                wrapMode: TextEdit.Wrap
                selectByMouse: true
                background: null
                padding: 0

                Keys.onPressed: function(event) {
                  if (event.key === Qt.Key_Escape) {
                    root.dismiss()
                    event.accepted = true
                  }
                }
              }
            }
          }
        }

        Row {
          id: footer
          width: parent.width
          height: Math.max(runButton.implicitHeight, statusLabel.implicitHeight)
          spacing: Style.spacing.sm

          Text {
            id: statusIcon
            text: root.busy ? "󰑓" : (root.statusError ? "󰅙" : "󰄬")
            color: root.statusError ? Color.error : (root.busy ? root.accent : root.muted)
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
            id: statusLabel
            width: Math.max(0, parent.width - statusIcon.width - (copyButton.visible ? copyButton.width : 0) - runButton.width - parent.spacing * (copyButton.visible ? 3 : 2))
            text: root.statusText
            color: root.statusError ? Color.error : root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
            anchors.verticalCenter: parent.verticalCenter
          }

          Button {
            id: copyButton
            visible: root.hasResult
            text: "Copy"
            iconText: "󰆏"
            bordered: true
            focusable: true
            foreground: root.foreground
            background: root.background
            accent: root.accent
            onClicked: root.copyResult()
          }

          Button {
            id: runButton
            text: root.busy ? "Processing…" : root.modeLabel()
            iconText: root.busy ? "󰑓" : "󰁨"
            iconSpinning: root.busy
            bordered: true
            selected: !root.busy && root.agentReady && inputEdit.text.trim() !== ""
            focusable: true
            foreground: root.foreground
            background: root.background
            accent: root.accent
            enabled: !root.busy && root.agentReady && inputEdit.text.trim() !== ""
            opacity: enabled ? 1 : 0.42
            onClicked: root.runFix()
          }
        }
      }
    }
  }
}
