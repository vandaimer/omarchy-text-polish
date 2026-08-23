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
  property bool stdoutFinished: false
  property bool stderrFinished: false
  property int processExitCode: -1
  property string processOutput: ""
  property string processError: ""
  property string mode: "fix"
  property string statusText: "Ready"
  property bool statusError: false
  property string defaultAgent: ""
  property string defaultAgentName: "Default agent"
  property bool agentReady: false
  property string agentOutput: ""
  property string agentError: ""
  property bool agentExited: false
  property bool agentStdoutFinished: false
  property bool agentStderrFinished: false
  property int agentExitCode: -1

  readonly property string pluginDir: Quickshell.env("HOME") + "/.config/omarchy/plugins/vandaimer.text-polish"
  readonly property string helperPath: root.pluginDir + "/text-polish"
  readonly property bool hasResult: resultEdit.text.trim() !== ""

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

    root.opened = true
    root.statusError = false
    if (!root.busy) {
      resultEdit.text = ""
      root.loadDefaultAgent()
      if (payload.text) {
        inputEdit.text = String(payload.text)
        Qt.callLater(function() { inputEdit.forceActiveFocus() })
      } else {
        root.statusText = "Reading clipboard…"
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

  function loadDefaultAgent() {
    root.agentReady = false
    root.defaultAgent = ""
    root.defaultAgentName = "Default agent"
    root.agentExited = false
    root.agentStdoutFinished = false
    root.agentStderrFinished = false
    root.agentExitCode = -1
    root.agentOutput = ""
    root.agentError = ""
    if (!agentProc.running) agentProc.running = true
  }

  function maybeFinishAgent() {
    if (!root.agentExited || !root.agentStdoutFinished || !root.agentStderrFinished) return

    if (root.agentExitCode === 0 && root.agentOutput.trim() !== "") {
      var fields = root.agentOutput.trim().split("\t")
      root.defaultAgent = fields[0]
      root.defaultAgentName = fields.length > 1 ? fields[1] : fields[0]
      root.agentReady = true
      root.statusError = false
      root.statusText = "Ready"
      return
    }

    root.agentReady = false
    root.statusError = true
    root.statusText = root.agentError.trim() || "Set a default Omarchy agent"
  }

  function runFix() {
    if (root.busy || !root.agentReady || inputEdit.text.trim() === "") return

    root.busy = true
    root.statusError = false
    root.statusText = root.modeLabel() + " with " + root.defaultAgentName + "…"
    root.processExited = false
    root.stdoutFinished = false
    root.stderrFinished = false
    root.processExitCode = -1
    root.processOutput = ""
    root.processError = ""
    resultEdit.text = ""

    fixProc.command = [root.helperPath, "--run", root.mode, inputEdit.text]
    fixProc.running = true
  }

  function maybeFinishRun() {
    if (!root.processExited || !root.stdoutFinished || !root.stderrFinished) return

    root.busy = false
    if (root.processExitCode === 0 && root.processOutput.trim() !== "") {
      resultEdit.text = root.processOutput
      resultEdit.cursorPosition = 0
      root.statusError = false
      root.statusText = "Copied to clipboard"
      Qt.callLater(function() { resultEdit.forceActiveFocus() })
      return
    }

    root.statusError = true
    root.statusText = root.processError.trim() || "Could not process the text"
    Qt.callLater(function() { inputEdit.forceActiveFocus() })
  }

  function copyResult() {
    if (!root.hasResult) return
    Quickshell.execDetached(["wl-copy", resultEdit.text])
    root.statusError = false
    root.statusText = "Copied to clipboard"
  }

  Process {
    id: agentProc
    command: [root.helperPath, "--agent"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.agentOutput = String(text || "")
        root.agentStdoutFinished = true
        root.maybeFinishAgent()
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.agentError = String(text || "")
        root.agentStderrFinished = true
        root.maybeFinishAgent()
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
    command: ["wl-paste", "--no-newline", "--type", "text"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (!root.busy) inputEdit.text = String(text || "")
      }
    }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(exitCode) {
      if (!root.busy && exitCode !== 0) {
        root.statusText = "Clipboard is empty"
        root.statusError = false
      }
      Qt.callLater(function() {
        inputEdit.cursorPosition = inputEdit.length
        inputEdit.forceActiveFocus()
      })
    }
  }

  Process {
    id: fixProc
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.processOutput = String(text || "")
        root.stdoutFinished = true
        root.maybeFinishRun()
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.processError = String(text || "")
        root.stderrFinished = true
        root.maybeFinishRun()
      }
    }
    onExited: function(exitCode) {
      root.processExitCode = exitCode
      root.processExited = true
      Qt.callLater(root.maybeFinishRun)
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
