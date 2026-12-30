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

  spacing: 7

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
    property bool showDot: false
    property string tip: ""
    property int tileHeight: 28
    property int labelSize: Style.font.caption - 1
    signal triggered(var mouse)

    Layout.fillWidth: true
    Layout.minimumWidth: 48
    Layout.preferredHeight: tileHeight
    height: tileHeight
    clip: true
    radius: 7
    scale: tileMouse.pressed ? 0.97 : 1.0
    color: {
      if (tileMuted) return tileMouse.containsMouse ? Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.14) : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.065)
      var baseA = tileActive ? 0.25 : 0.13
      return Qt.rgba(accent.r, accent.g, accent.b, tileMouse.containsMouse ? Math.min(0.34, baseA + 0.08) : baseA)
    }
    border.width: 1
    border.color: tileMuted
      ? Qt.rgba(win.fg.r, win.fg.g, win.fg.b, tileMouse.containsMouse ? 0.28 : 0.14)
      : Qt.rgba(accent.r, accent.g, accent.b, tileActive ? 0.76 : (tileMouse.containsMouse ? 0.62 : 0.36))

    Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    Behavior on border.color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: Style.duration(100); easing.type: Easing.OutCubic } }

    Row {
      id: tileRow
      anchors.centerIn: parent
      spacing: 5

      Rectangle {
        visible: tile.showDot
        anchors.verticalCenter: parent.verticalCenter
        width: 6
        height: 6
        radius: 3
        color: tile.tileActive ? tile.accent : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.35)
        Behavior on color { ColorAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, Math.max(20, tile.width - (tile.showDot ? 23 : 12)))
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: tile.label
        color: tile.tileMuted ? Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.88) : tile.accent
        font.family: Style.font.family
        font.pixelSize: tile.labelSize
        font.bold: !tile.tileMuted || tile.tileActive
      }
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

  // 1. Mode Switcher + Ghost Cursor Toggle
  RowLayout {
    Layout.fillWidth: true
    spacing: 6

    Rectangle {
      implicitWidth: modeRow.implicitWidth + 6
      height: 28
      radius: 8
      color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.065)
      border.width: 1
      border.color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.12)

      Row {
        id: modeRow
        anchors.centerIn: parent
        spacing: 2

        Repeater {
          model: hudService ? hudService.availableModes : []

          Rectangle {
            id: modePill
            required property var modelData
            readonly property bool selected: !!(hudService && hudService.hudMode === modelData.id)
            width: modeLbl.implicitWidth + (win.ultraCompact ? 10 : 16)
            height: 22
            radius: 6
            scale: modeMouse.pressed ? 0.96 : 1.0
            color: selected
              ? Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.26)
              : (modeMouse.containsMouse ? Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.08) : "transparent")
            border.width: selected ? 1 : 0
            border.color: Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.45)

            Behavior on color { ColorAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }

            Text {
              id: modeLbl
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: String(modePill.modelData.label || modePill.modelData.id)
              color: modePill.selected ? win.activeRingColor : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.72)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption - 1
              font.bold: modePill.selected
            }

            MouseArea {
              id: modeMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: win.showTip(modePill, "Switch mode to " + String(modePill.modelData.label || modePill.modelData.id))
              onExited: win.hideTip(modePill)
              onClicked: if (hudService) hudService.setMode(modePill.modelData.id)
            }
          }
        }
      }
    }

    Item { Layout.fillWidth: true }

    // Ghost Cursor Overlay Toggle (fixed explicit id so child bindings resolve cleanly)
    Rectangle {
      id: ghostToggle
      readonly property bool isOn: !!(hudService && hudService.ghostCursorEnabled)
      implicitWidth: ghostRow.implicitWidth + (win.ultraCompact ? 10 : 16)
      height: 28
      radius: 8
      scale: ghostMouse.pressed ? 0.96 : 1.0
      color: ghostToggle.isOn
        ? Qt.rgba(deck.skyCol.r, deck.skyCol.g, deck.skyCol.b, ghostMouse.containsMouse ? 0.24 : 0.16)
        : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, ghostMouse.containsMouse ? 0.12 : 0.065)
      border.width: 1
      border.color: ghostToggle.isOn
        ? Qt.rgba(deck.skyCol.r, deck.skyCol.g, deck.skyCol.b, ghostMouse.containsMouse ? 0.68 : 0.48)
        : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.16)

      Behavior on color { ColorAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic } }
      Behavior on border.color { ColorAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic } }
      Behavior on scale { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }

      Row {
        id: ghostRow
        anchors.centerIn: parent
        spacing: 5

        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: 6
          height: 6
          radius: 3
          color: ghostToggle.isOn ? deck.skyCol : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.35)
          Behavior on color { ColorAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: ghostToggle.isOn ? "Ghost On" : "Ghost Off"
          color: ghostToggle.isOn ? deck.skyCol : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.72)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption - 1
          font.bold: ghostToggle.isOn
        }
      }

      MouseArea {
        id: ghostMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: win.showTip(ghostToggle, "Toggle click-through Ghost Cursor overlay while agents act on screen")
        onExited: win.hideTip(ghostToggle)
        onClicked: if (hudService) hudService.toggleGhostCursor()
      }
    }
  }

  // 2. Primary Voice Controls: Push-to-Talk, Hands-Free VAD, Mute, Stop (wraps cleanly 2x2 below 340px)
  GridLayout {
    Layout.fillWidth: true
    columns: win.ultraCompact ? 2 : 4
    columnSpacing: 5
    rowSpacing: 5

    ActionTile {
      Layout.preferredWidth: win.ultraCompact ? 0 : 100
      label: (win.curStatus === "listening") ? "Send" : "Push-to-Talk"
      accent: (win.curStatus === "listening") ? deck.listenCol : win.activeRingColor
      tileActive: win.curStatus === "listening"
      tip: "Start or finish a Push-to-Talk voice turn"
      onTriggered: function() {
        if (hudService) hudService.pttToggle()
      }
    }

    ActionTile {
      Layout.preferredWidth: win.ultraCompact ? 0 : 106
      label: "Hands-Free"
      showDot: true
      accent: deck.listenCol
      tileActive: !!(hudService && hudService.handsFree)
      tileMuted: !(hudService && hudService.handsFree)
      tip: (hudService && hudService.handsFree) ? "Hands-Free VAD is ON — click to disable" : "Enable continuous voice activity detection (VAD)"
      onTriggered: function() {
        if (hudService) hudService.toggleHandsFree()
      }
    }

    ActionTile {
      Layout.preferredWidth: win.ultraCompact ? 0 : 62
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
      Layout.preferredWidth: win.ultraCompact ? 0 : 56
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
    spacing: 5

    RowLayout {
      Layout.fillWidth: true
      spacing: 6

      Text {
        textFormat: Text.PlainText
        text: "ACTIONS"
        color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.58)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption - 2
        font.letterSpacing: 1.1
        font.bold: true
      }

      Item { Layout.fillWidth: true }

      Rectangle {
        visible: !!(hudService && hudService.customActions && hudService.customActions.length > 4)
        implicitWidth: moreRow.implicitWidth + 10
        height: 18
        radius: 5
        color: moreMouse.containsMouse ? Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.16) : "transparent"
        Behavior on color { ColorAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }

        Row {
          id: moreRow
          anchors.centerIn: parent
          spacing: 3
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: deck.actionsExpanded ? "Less" : ("All (" + (hudService ? hudService.customActions.length : 0) + ")")
            color: win.activeRingColor
            font.family: Style.font.family
            font.pixelSize: Style.font.caption - 2
            font.bold: true
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u25BE"
            color: win.activeRingColor
            font.family: Style.font.family
            font.pixelSize: Style.font.caption - 2
            rotation: deck.actionsExpanded ? 180 : 0
            Behavior on rotation { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
          }
        }

        MouseArea {
          id: moreMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: deck.actionsExpanded = !deck.actionsExpanded
        }
      }
    }

    GridLayout {
      Layout.fillWidth: true
      columns: 2
      rowSpacing: 5
      columnSpacing: 5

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
