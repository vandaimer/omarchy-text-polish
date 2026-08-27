import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Ui
import "TextPolishLogic.js" as Logic

BorderSurface {
  id: root

  required property var diff
  property bool compact: false

  readonly property color foreground: Color.menu.text
  readonly property color muted: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.58)
  readonly property color accent: Color.accent
  readonly property real textSize: compact ? Style.font.bodySmall : Style.font.body

  height: Style.space(compact ? 70 : 82)
  color: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.045)
  borderSpec: Border.none()
  radius: Style.cornerRadius
  padding: compact ? Style.spacing.lg : Style.spacing.xxl

  RowLayout {
    anchors.fill: parent
    anchors.topMargin: root.contentTopInset
    anchors.rightMargin: root.contentRightInset
    anchors.bottomMargin: root.contentBottomInset
    anchors.leftMargin: root.contentLeftInset
    spacing: Style.spacing.md

    Text {
      Layout.fillWidth: true
      text: Logic.displayChange(root.diff.originalChange, root.diff.changed ? "Nothing" : "No change")
      color: root.diff.changed ? Color.urgent : root.muted
      font.family: Style.font.menuFamily
      font.pixelSize: root.textSize
      font.strikeout: root.diff.changed
      elide: Text.ElideRight
      verticalAlignment: Text.AlignVCenter
    }

    Text {
      text: "→"
      color: root.muted
      font.family: Style.font.menuFamily
      font.pixelSize: root.compact ? Style.font.body : Style.font.heading
    }

    Text {
      Layout.fillWidth: true
      text: Logic.displayChange(root.diff.suggestionChange, root.diff.changed ? "Nothing" : "Looks good")
      color: root.accent
      font.family: Style.font.menuFamily
      font.pixelSize: root.textSize
      font.bold: true
      elide: Text.ElideRight
      verticalAlignment: Text.AlignVCenter
    }
  }
}
