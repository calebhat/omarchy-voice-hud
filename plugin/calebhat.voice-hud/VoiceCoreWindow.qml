import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

PanelWindow {
  id: win

  required property var hudService

  WlrLayershell.namespace: "calebhat-voice-hud-core"
  // Sits on WlrLayer.Bottom when Zen-docked so fullscreen games, streams, and windows stay unobstructed.
  WlrLayershell.layer: WlrLayer.Bottom
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  exclusionMode: ExclusionMode.Ignore
  color: "transparent"

  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }

  readonly property int screenW: win.screen ? win.screen.width : 1920
  readonly property int screenH: win.screen ? win.screen.height : 1080
  readonly property int zenEdgeMargin: 18

  readonly property var hyprMonitor: win.screen ? Hyprland.monitorFor(win.screen) : null
  readonly property bool isPrimaryDisplay: {
    var focused = Hyprland.focusedMonitor
    if (focused && hyprMonitor) return focused.id === hyprMonitor.id
    var screens = Quickshell.screens
    return screens && screens.length > 0 && screens[0] === win.screen
  }

  readonly property bool zenDocked: Boolean(
    hudService
    && hudService.overlayVisible
    && isPrimaryDisplay
    && hudService.zenDockEnabled
    && hudService.zenActive
    && hudService.zenPad >= 260
    && screenW >= 2400
  )

  // Visual core sits on the opposite Zen siderail from the text console
  readonly property string coreSide: (hudService && hudService.zenSide === "left") ? "right" : "left"
  readonly property bool hideForFullscreen: Boolean(hudService && hudService.activeWorkspaceFullscreen)
  readonly property int topInset: (Style.bar && Style.bar.sizeHorizontal ? Style.bar.sizeHorizontal : 32) + 12

  visible: zenDocked && (!hideForFullscreen || coreCard.opacity > 0.01)
  mask: Region {
    item: (win.zenDocked && !win.hideForFullscreen) ? coreCard : emptyMask
  }

  Item { id: emptyMask; width: 0; height: 0 }

  readonly property color bg: Commons.Color.background
  readonly property color fg: Commons.Color.foreground
  readonly property color acc: Commons.Color.accent
  readonly property color primaryModeColor: acc
  readonly property color altModeColor: "#58C4DC"
  readonly property color listenColor: "#38D39F"
  readonly property color warnColor: "#F59E0B"
  readonly property color errColor: "#F43F5E"
  readonly property color activeRingColor: stateAccent
  readonly property bool compactCard: railW < 355

  // Inline hover tooltip state (bounded cleanly inside coreCard)
  property var tipTarget: null
  property string tipText: ""
  property bool tipVisible: false
  property real tipAnchorX: 0
  property real tipAnchorY: 0
  property real tipAnchorH: 0

  Timer {
    id: tipDelayTimer
    interval: 300
    repeat: false
    onTriggered: {
      if (win.tipTarget && win.tipText.length > 0) win.tipVisible = true
    }
  }

  function showTip(item, text) {
    if (!item || !text) return
    tipTarget = item
    tipText = text
    var pt = item.mapToItem(coreCard, item.width / 2, 0)
    tipAnchorX = pt.x
    tipAnchorY = pt.y
    tipAnchorH = item.height
    if (!tipVisible) tipDelayTimer.restart()
  }

  function hideTip(item) {
    if (item && tipTarget !== item) return
    tipDelayTimer.stop()
    tipVisible = false
    tipTarget = null
  }

  readonly property string effStatus: hudService ? (hudService.previewState || hudService.hudStatus) : "idle"
  readonly property string curMode: hudService ? hudService.hudMode : "assistant"
  readonly property real effLevel: (hudService && hudService.previewState === "listening")
    ? 0.72
    : (hudService ? hudService.micLevel : 0.0)

  readonly property color stateAccent: {
    if (effStatus === "listening") return "#22f0a8"
    if (effStatus === "thinking" || effStatus === "transcribing") return "#ffb020"
    if (effStatus === "speaking") return "#4de1ff"
    if (effStatus === "error") return "#ff476f"
    return curMode === "assistant" ? "#4cc9ff" : "#38e8ff"
  }

  readonly property string stateLabel: {
    if (effStatus === "listening") return "LISTENING"
    if (effStatus === "transcribing") return "DECODING"
    if (effStatus === "thinking") return "PROCESSING"
    if (effStatus === "speaking") return "SPEAKING"
    if (effStatus === "error") return "FAULT"
    return "STANDBY"
  }

  readonly property string subHint: {
    if (effStatus === "listening") return "Voice intake active · release Push-to-Talk to send"
    if (effStatus === "transcribing") return "Transcribing speech..."
    if (effStatus === "thinking") return "Running agent command · tap core to interrupt"
    if (effStatus === "speaking") return "Voice output active · tap core to interrupt"
    return "Press Push-to-Talk key or tap core to speak"
  }

  readonly property int availableZenPad: (hudService && hudService.zenPad >= 260)
    ? (coreSide === "right" ? (hudService.zenPadRight > 0 ? hudService.zenPadRight : hudService.zenPad) : hudService.zenPad)
    : 360
  readonly property int railW: Math.max(240, availableZenPad - zenEdgeMargin * 2)
  readonly property int railX: (coreSide === "left") ? zenEdgeMargin : (screenW - railW - zenEdgeMargin)
  readonly property int railY: (coreSide === "left") ? (hudService ? hudService.leftZenTopY : 642) : 522
  readonly property int railH: Math.max(260, screenH - railY - 270)

  Rectangle {
    id: coreCard
    x: win.railX
    y: win.railY
    width: win.railW
    height: win.railH
    radius: 14
    color: Qt.rgba(win.bg.r, win.bg.g, win.bg.b, 0.80)
    border.width: (win.effStatus !== "idle") ? 1.6 : 1
    border.color: Qt.rgba(win.stateAccent.r, win.stateAccent.g, win.stateAccent.b, (win.effStatus !== "idle") ? 0.80 : 0.45)
    clip: true
    opacity: win.hideForFullscreen ? 0.0 : 1.0

    // Snap rail geometry immediately on workspace / Zen-dock transitions (no height-expand animation).
    Behavior on opacity { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
    Behavior on border.color { ColorAnimation { duration: Style.duration(200) } }

    ColumnLayout {
      anchors.fill: parent
      anchors.margins: 14
      spacing: 10

      RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Rectangle {
          width: 8
          height: 8
          radius: 4
          color: win.stateAccent
        }

        Text {
          Layout.fillWidth: true
          elide: Text.ElideRight
          textFormat: Text.PlainText
          text: "VOICE HUD · CORE"
          color: win.stateAccent
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1.5
          font.weight: Font.DemiBold
        }

        Rectangle {
          id: flipZenBtn
          width: 26
          height: 24
          radius: 7
          scale: flipMouse.pressed ? 0.94 : 1.0
          color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, flipMouse.containsMouse ? 0.16 : 0.08)
          border.width: 1
          border.color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, flipMouse.containsMouse ? 0.26 : 0.12)
          Behavior on color { ColorAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }
          Behavior on scale { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "\u{F04E1}"
            color: win.fg
            font.family: Style.font.family
            font.pixelSize: 12
          }
          MouseArea {
            id: flipMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: win.showTip(flipZenBtn, "Swap console & core sides")
            onExited: win.hideTip(flipZenBtn)
            onClicked: if (hudService) hudService.flipZenSide()
          }
        }
      }

      Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 150

        VoiceCoreCanvas {
          id: mainCore
          anchors.centerIn: parent
          width: Math.min(parent.width, parent.height)
          height: width
          visualStatus: win.effStatus
          visualMode: win.curMode
          micLevel: win.effLevel
          handsFree: !!(hudService && hudService.handsFree)
          compact: false
          active: win.zenDocked && !win.hideForFullscreen
          accentColor: win.acc
          fgColor: win.fg
          bgColor: win.bg
        }

        MouseArea {
          anchors.fill: mainCore
          cursorShape: Qt.PointingHandCursor
          onClicked: if (hudService) hudService.pttToggle()
        }
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: 7

        RowLayout {
          Layout.fillWidth: true
          spacing: 8

          Rectangle {
            height: 24
            implicitWidth: stateBadgeTxt.implicitWidth + 18
            radius: 12
            color: Qt.rgba(win.stateAccent.r, win.stateAccent.g, win.stateAccent.b, 0.22)
            border.width: 1
            border.color: Qt.rgba(win.stateAccent.r, win.stateAccent.g, win.stateAccent.b, 0.68)
            Behavior on color { ColorAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }

            Text {
              id: stateBadgeTxt
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: win.stateLabel
              color: win.stateAccent
              font.family: Style.font.family
              font.pixelSize: Style.font.caption - 1
              font.letterSpacing: 1.4
              font.bold: true
            }
          }

          Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: (hudService ? hudService.modeLabel().toUpperCase() : "ASSISTANT") + " \u00B7 " + (hudService ? hudService.modelLabel().toUpperCase() : "DEFAULT")
            color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.72)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption - 1
            font.letterSpacing: 0.8
          }
        }

        Rectangle {
          Layout.fillWidth: true
          height: 4
          radius: 2
          color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.12)

          Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: parent.width * Math.max(0.08, Math.min(1.0, mainCore.smoothLevel))
            radius: 2
            color: win.stateAccent
            Behavior on width { NumberAnimation { duration: Style.duration(80); easing.type: Easing.OutCubic } }
          }
        }

        Text {
          Layout.fillWidth: true
          Layout.bottomMargin: 2
          elide: Text.ElideRight
          textFormat: Text.PlainText
          text: win.subHint
          color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.68)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption - 1
        }
      }
    }

    Rectangle {
      id: coreTooltip
      visible: win.tipVisible && win.tipText.length > 0
      z: 99
      readonly property real maxTipW: Math.max(80, coreCard.width - 20)
      width: Math.min(maxTipW, coreTipMeasure.implicitWidth + 16)
      height: coreTipTxt.implicitHeight + 10
      x: Math.max(10, Math.min(coreCard.width - width - 10, win.tipAnchorX - width / 2))
      y: {
        var above = win.tipAnchorY - height - 6
        if (above >= 8) return above
        return Math.min(coreCard.height - height - 8, win.tipAnchorY + win.tipAnchorH + 6)
      }
      radius: 7
      color: Qt.rgba(win.bg.r, win.bg.g, win.bg.b, 0.96)
      border.width: 1
      border.color: Qt.rgba(win.stateAccent.r, win.stateAccent.g, win.stateAccent.b, 0.72)

      Text {
        id: coreTipMeasure
        visible: false
        textFormat: Text.PlainText
        text: win.tipText
        font.family: Style.font.family
        font.pixelSize: Style.font.caption - 1
      }

      Text {
        id: coreTipTxt
        anchors.fill: parent
        anchors.leftMargin: 8
        anchors.rightMargin: 8
        anchors.topMargin: 5
        anchors.bottomMargin: 5
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        text: win.tipText
        color: win.fg
        font.family: Style.font.family
        font.pixelSize: Style.font.caption - 1
      }
    }
  }
}
