import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

ColumnLayout {
  id: deck

  required property var hudService
  required property var win
  property bool actionsExpanded: false

  readonly property color listenCol: "#38D39F"
  readonly property color amberCol: "#F59E0B"
  readonly property color skyCol: "#58C4DC"
  readonly property color errCol: "#F43F5E"
  readonly property color accentCol: win.activeRingColor

  spacing: 6

  function plainTip(raw) {
    return String(raw || "").replace(/[<>]/g, "").slice(0, 200)
  }

  function resolveAccent(rawHex) {
    var s = String(rawHex || "").trim()
    if (s.length === 7 && s.charAt(0) === "#") return s
    return deck.accentCol
  }

  component ActionTile: Rectangle {
    id: tile
    property string label: ""
    property color accent: win.activeRingColor
    property bool tileActive: false
    property bool tileMuted: false
    property string tip: ""
    property int tileHeight: 26
    property int labelSize: Style.font.caption - 1
    signal triggered(var mouse)

    Layout.fillWidth: true
    height: tileHeight
    radius: 7
    scale: tileMouse.pressed ? 0.975 : 1.0
    color: {
      if (tileMuted) return tileMouse.containsMouse ? Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.13) : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.06)
      var baseA = tileActive ? 0.24 : 0.12
      return Qt.rgba(accent.r, accent.g, accent.b, tileMouse.containsMouse ? Math.min(0.32, baseA + 0.08) : baseA)
    }
    border.width: 1
    border.color: tileMuted
      ? Qt.rgba(win.fg.r, win.fg.g, win.fg.b, tileMouse.containsMouse ? 0.28 : 0.14)
      : Qt.rgba(accent.r, accent.g, accent.b, tileActive ? 0.72 : (tileMouse.containsMouse ? 0.58 : 0.34))

    Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: Style.duration(100); easing.type: Easing.OutCubic } }

    Text {
      anchors.fill: parent
      anchors.leftMargin: 6
      anchors.rightMargin: 6
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: tile.label
      color: tile.tileMuted ? Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.84) : tile.accent
      font.family: Style.font.family
      font.pixelSize: tile.labelSize
      font.bold: !tile.tileMuted || tile.tileActive
    }

    MouseArea {
      id: tileMouse
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: if (tile.tip) win.showTip(tile, deck.plainTip(tile.tip))
      onExited: if (tile.tip) win.hideTip(tile)
      onClicked: function(mouse) { tile.triggered(mouse) }
    }
  }

  // 1. Mode Switcher + Daemon Connection + Ghost Cursor Toggle
  RowLayout {
    Layout.fillWidth: true
    spacing: 5

    Rectangle {
      implicitWidth: modeRow.implicitWidth + 6
      height: 26
      radius: 7
      color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.06)
      border.width: 1
      border.color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.10)

      Row {
        id: modeRow
        anchors.centerIn: parent
        spacing: 2

        Repeater {
          model: hudService ? hudService.availableModes : []

          Rectangle {
            required property var modelData
            readonly property bool selected: !!(hudService && hudService.hudMode === modelData.id)
            width: modeLbl.implicitWidth + 12
            height: 20
            radius: 5
            color: selected
              ? Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.26)
              : "transparent"

            Text {
              id: modeLbl
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: String(modelData.label || modelData.id)
              color: selected ? win.activeRingColor : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.65)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption - 1
              font.bold: selected
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: win.showTip(parent, "Switch mode to " + String(modelData.label || modelData.id))
              onExited: win.hideTip(parent)
              onClicked: if (hudService) hudService.setMode(modelData.id)
            }
          }
        }
      }
    }

    Item { Layout.fillWidth: true }

    // Ghost Cursor Overlay Toggle
    Rectangle {
      readonly property bool on: !!(hudService && hudService.ghostCursorEnabled)
      implicitWidth: ghostLbl.implicitWidth + 12
      height: 26
      radius: 7
      color: on
        ? Qt.rgba(deck.skyCol.r, deck.skyCol.g, deck.skyCol.b, 0.16)
        : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.06)
      border.width: 1
      border.color: on
        ? Qt.rgba(deck.skyCol.r, deck.skyCol.g, deck.skyCol.b, 0.45)
        : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.14)

      Text {
        id: ghostLbl
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: on ? "Ghost On" : "Ghost Off"
        color: on ? deck.skyCol : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.62)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption - 1
        font.bold: on
      }

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: win.showTip(parent, "Toggle click-through Ghost Cursor overlay while agents act on screen")
        onExited: win.hideTip(parent)
        onClicked: if (hudService) hudService.toggleGhostCursor()
      }
    }
  }

  // 2. Primary Voice Controls: Push-to-Talk, Hands-Free VAD, Mute, Stop
  RowLayout {
    Layout.fillWidth: true
    spacing: 4

    ActionTile {
      label: (win.curStatus === "listening") ? "Send" : "Push-to-Talk"
      accent: (win.curStatus === "listening") ? deck.listenCol : win.activeRingColor
      tileActive: win.curStatus === "listening"
      tip: "Start or finish a Push-to-Talk voice turn"
      onTriggered: function() {
        if (hudService) hudService.pttToggle()
      }
    }

    ActionTile {
      label: (hudService && hudService.handsFree) ? "Hands-Free On" : "Hands-Free"
      accent: deck.listenCol
      tileActive: !!(hudService && hudService.handsFree)
      tileMuted: !(hudService && hudService.handsFree)
      tip: "Toggle continuous voice activity detection (VAD)"
      onTriggered: function() {
        if (hudService) hudService.toggleHandsFree()
      }
    }

    ActionTile {
      label: (hudService && hudService.muted) ? "Muted" : "Mute"
      accent: deck.amberCol
      tileActive: !!(hudService && hudService.muted)
      tileMuted: !(hudService && hudService.muted)
      tip: "Mute or unmute spoken TTS replies"
      onTriggered: function() {
        if (hudService) hudService.toggleMute()
      }
    }

    ActionTile {
      label: "Stop"
      accent: deck.errCol
      tileActive: win.isBusy
      tileMuted: !win.isBusy
      tip: "Interrupt active listening, agent execution, or TTS playback"
      onTriggered: function() {
        if (hudService) hudService.stopAll()
      }
    }
  }

  // 3. Pluggable JSON-Driven Custom Action Deck (loaded from daemon /api/status)
  ColumnLayout {
    visible: !!(hudService && hudService.customActions && hudService.customActions.length > 0)
    Layout.fillWidth: true
    spacing: 4

    RowLayout {
      Layout.fillWidth: true
      spacing: 6

      Text {
        textFormat: Text.PlainText
        text: "ACTIONS"
        color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.52)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption - 2
        font.letterSpacing: 1.0
        font.bold: true
      }

      Item { Layout.fillWidth: true }

      Text {
        visible: !!(hudService && hudService.customActions && hudService.customActions.length > 4)
        textFormat: Text.PlainText
        text: deck.actionsExpanded ? "Less \u25B4" : ("All (" + (hudService ? hudService.customActions.length : 0) + ") \u25BE")
        color: win.activeRingColor
        font.family: Style.font.family
        font.pixelSize: Style.font.caption - 2
        font.bold: true

        MouseArea {
          anchors.fill: parent
          anchors.margins: -3
          cursorShape: Qt.PointingHandCursor
          onClicked: deck.actionsExpanded = !deck.actionsExpanded
        }
      }
    }

    GridLayout {
      Layout.fillWidth: true
      columns: 2
      rowSpacing: 4
      columnSpacing: 4

      Repeater {
        model: {
          if (!hudService || !hudService.customActions) return []
          if (deck.actionsExpanded || hudService.customActions.length <= 4) {
            return hudService.customActions
          }
          return hudService.customActions.slice(0, 4)
        }

        ActionTile {
          required property var modelData
          readonly property bool isRunning: !!(hudService && hudService.busyActionId === modelData.id)
          label: (modelData.icon ? (modelData.icon + " ") : "") + String(modelData.label || modelData.id)
          accent: deck.resolveAccent(modelData.accent)
          tileActive: isRunning || Boolean(modelData.active)
          tileMuted: !isRunning && !modelData.active && !modelData.accent
          tip: String(modelData.description || ("Run action: " + modelData.label))
          onTriggered: function() {
            if (hudService) hudService.triggerCustomAction(modelData.id, {})
          }
        }
      }
    }
  }
}
