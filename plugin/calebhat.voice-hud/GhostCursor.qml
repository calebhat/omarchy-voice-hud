import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

PanelWindow {
  id: win

  required property var hudService

  WlrLayershell.namespace: "calebhat-voice-hud-ghost"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  exclusionMode: ExclusionMode.Ignore
  color: "transparent"

  // 100% click-through: never blocks or steals real pointer or keyboard input.
  mask: Region {}

  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }

  readonly property var hyprMonitor: win.screen ? Hyprland.monitorFor(win.screen) : null
  readonly property bool isPrimaryDisplay: {
    var focused = Hyprland.focusedMonitor
    if (focused && hyprMonitor) return focused.id === hyprMonitor.id
    var screens = Quickshell.screens
    return screens && screens.length > 0 && screens[0] === win.screen
  }

  readonly property var ghost: hudService ? hudService.ghostCursor : null
  readonly property bool ghostEnabled: !!(hudService && hudService.ghostCursorEnabled)
  readonly property bool hideForFs: !!(hudService && hudService.activeWorkspaceFullscreen)
  property bool activeShown: false
  property real gx: 400
  property real gy: 300
  property real gw: 0
  property real gh: 0
  property string gLabel: "Agent"
  property string gSublabel: ""
  property string gAction: "click"
  property string gColor: ""
  property int lastSeq: -1

  readonly property bool isHighlight: gAction === "highlight" && gw > 8 && gh > 8
  readonly property color ghostColor: {
    if (gColor.length > 0) return gColor
    if (gAction === "highlight") return "#22F0A8"
    if (gAction === "drag") return "#F59E0B"
    return "#38E8FF"
  }
  onGhostColorChanged: if (pointerCanvas) pointerCanvas.requestPaint()

  readonly property real screenOx: win.screen ? Number(win.screen.x || 0) : 0
  readonly property real screenOy: win.screen ? Number(win.screen.y || 0) : 0
  readonly property real screenW: win.screen ? Number(win.screen.width || 1920) : 1920
  readonly property real screenH: win.screen ? Number(win.screen.height || 1080) : 1080

  visible: isPrimaryDisplay && ghostEnabled && !hideForFs && (activeShown || ghostRoot.opacity > 0.01 || highlightRoot.opacity > 0.01)

  Timer {
    id: fadeTimer
    interval: 2800
    repeat: false
    onTriggered: win.activeShown = false
  }

  Connections {
    target: hudService
    function onGhostCursorChanged() {
      var g = hudService ? hudService.ghostCursor : null
      if (!g || !g.visible) {
        win.activeShown = false
        return
      }
      var seq = Number(g.seq || 0)
      if (seq === win.lastSeq) return
      win.lastSeq = seq
      win.gx = Number(g.x || 0) - win.screenOx
      win.gy = Number(g.y || 0) - win.screenOy
      win.gw = Number(g.w || 0)
      win.gh = Number(g.h || 0)
      win.gAction = String(g.action || "click")
      win.gLabel = String(g.label || ("Agent · " + win.gAction))
      win.gSublabel = String(g.sublabel || "")
      var toneHint = String(g.color || (g.tone === "dry" || g.tone === "amber" || g.tone === "warning" ? "#F59E0B" : ""))
      if (!toneHint && (win.gLabel.indexOf("(DRY)") >= 0 || win.gSublabel.indexOf("Bypassed:") === 0)) {
        toneHint = "#F59E0B"
      }
      win.gColor = toneHint
      fadeTimer.interval = Math.max(1200, Math.min(9000, Number(g.durationMs || (win.isHighlight ? 4400 : 2800))))
      win.activeShown = true
      fadeTimer.restart()
      if (win.isHighlight) {
        highlightPulse.restart()
      } else {
        pointerCanvas.requestPaint()
        rippleAnim.restart()
      }
    }
  }

  // Spotlight highlight box (for region / UI control / window callouts)
  Item {
    id: highlightRoot
    x: win.gx
    y: win.gy
    width: Math.max(24, win.gw)
    height: Math.max(24, win.gh)
    visible: win.isHighlight && (win.activeShown || opacity > 0.01)
    opacity: (win.activeShown && win.isHighlight) ? 0.96 : 0.0
    scale: (win.activeShown && win.isHighlight) ? 1.0 : 0.97

    Behavior on x { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
    Behavior on y { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
    Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
    Behavior on height { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
    Behavior on opacity { NumberAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

    Rectangle {
      id: pulseFrame
      anchors.fill: parent
      anchors.margins: -5
      radius: 10
      color: "transparent"
      border.width: 2.5
      border.color: win.ghostColor
      opacity: 0.0

      SequentialAnimation {
        id: highlightPulse
        loops: 2
        NumberAnimation { target: pulseFrame; property: "opacity"; from: 0.9; to: 0.15; duration: 650; easing.type: Easing.InOutQuad }
        NumberAnimation { target: pulseFrame; property: "opacity"; from: 0.15; to: 0.8; duration: 650; easing.type: Easing.InOutQuad }
      }
    }

    Rectangle {
      anchors.fill: parent
      radius: 8
      color: Qt.rgba(win.ghostColor.r, win.ghostColor.g, win.ghostColor.b, 0.10)
      border.width: 2.2
      border.color: Qt.rgba(win.ghostColor.r, win.ghostColor.g, win.ghostColor.b, 0.92)
    }

    // Callout badge clamped cleanly to viewport edges & auto-flipped below
    Rectangle {
      id: hlBadge
      readonly property real maxBadgeW: Math.min(380, Math.max(140, win.screenW - 24))
      readonly property real rawW: Math.max(hlTitleMeasure.implicitWidth, hlSubMeasure.implicitWidth) + 24
      width: Math.min(maxBadgeW, rawW)
      height: hlCol.implicitHeight + 12
      x: Math.max(-win.gx + 8, Math.min(win.screenW - win.gx - width - 8, 0))
      y: {
        var above = -(height + 8)
        if (win.gy + above >= 8) return above
        var below = highlightRoot.height + 8
        if (win.gy + below + height <= win.screenH - 8) return below
        return Math.max(-win.gy + 8, win.screenH - win.gy - height - 8)
      }
      radius: 7
      color: Qt.rgba(Commons.Color.background.r, Commons.Color.background.g, Commons.Color.background.b, 0.94)
      border.width: 1.4
      border.color: Qt.rgba(win.ghostColor.r, win.ghostColor.g, win.ghostColor.b, 0.85)
      clip: true

      Text {
        id: hlTitleMeasure
        visible: false
        textFormat: Text.PlainText
        text: win.gLabel
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
      }

      Text {
        id: hlSubMeasure
        visible: false
        textFormat: Text.PlainText
        text: win.gSublabel
        font.family: Style.font.family
        font.pixelSize: Math.max(9, Style.font.caption - 2)
      }

      Column {
        id: hlCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 11
        anchors.rightMargin: 11
        spacing: 2

        Text {
          id: hlTitle
          width: parent.width
          elide: Text.ElideRight
          textFormat: Text.PlainText
          text: win.gLabel
          color: win.ghostColor
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        Text {
          id: hlSub
          visible: win.gSublabel.length > 0
          width: parent.width
          elide: Text.ElideRight
          maximumLineCount: 2
          wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          text: win.gSublabel
          color: Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Math.max(9, Style.font.caption - 2)
        }
      }
    }
  }

  // Animated point / click / drag ghost pointer + callout tag
  Item {
    id: ghostRoot
    x: win.gx
    y: win.gy
    visible: !win.isHighlight && (win.activeShown || opacity > 0.01)
    opacity: (win.activeShown && !win.isHighlight) ? 0.94 : 0.0

    Behavior on x { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
    Behavior on y { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
    Behavior on opacity { NumberAnimation { duration: Style.duration(260); easing.type: Easing.OutCubic } }

    Rectangle {
      id: ripple
      x: -width / 2
      y: -height / 2
      width: 14
      height: 14
      radius: width / 2
      color: "transparent"
      border.width: 2.2
      border.color: win.ghostColor
      opacity: 0.0

      ParallelAnimation {
        id: rippleAnim
        NumberAnimation { target: ripple; property: "width"; from: 10; to: 58; duration: Style.duration(440); easing.type: Easing.OutCubic }
        NumberAnimation { target: ripple; property: "height"; from: 10; to: 58; duration: Style.duration(440); easing.type: Easing.OutCubic }
        SequentialAnimation {
          NumberAnimation { target: ripple; property: "opacity"; from: 0.95; to: 0.0; duration: Style.duration(440); easing.type: Easing.OutQuad }
        }
      }
    }

    Rectangle {
      x: -14
      y: -14
      width: 28
      height: 28
      radius: 14
      color: Qt.rgba(win.ghostColor.r, win.ghostColor.g, win.ghostColor.b, 0.18)
      border.width: 1
      border.color: Qt.rgba(win.ghostColor.r, win.ghostColor.g, win.ghostColor.b, 0.55)
    }

    Canvas {
      id: pointerCanvas
      x: -2
      y: -2
      width: 28
      height: 28
      property color accent: win.ghostColor
      onAccentChanged: requestPaint()
      onPaint: {
        var ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        ctx.beginPath()
        ctx.moveTo(2, 2)
        ctx.lineTo(2, 21)
        ctx.lineTo(8, 16)
        ctx.lineTo(13, 24)
        ctx.lineTo(16, 22)
        ctx.lineTo(11, 14)
        ctx.lineTo(19, 14)
        ctx.closePath()
        ctx.fillStyle = Qt.rgba(accent.r, accent.g, accent.b, 0.78)
        ctx.fill()
        ctx.lineWidth = 1.6
        ctx.strokeStyle = "rgba(255, 255, 255, 0.94)"
        ctx.stroke()
      }
    }

    Rectangle {
      id: ghostTag
      readonly property real maxTagW: Math.min(320, Math.max(110, win.screenW - 24))
      width: Math.min(maxTagW, tagMeasure.implicitWidth + 16)
      height: tagTxt.implicitHeight + 8
      x: Math.max(-win.gx + 8, Math.min(win.screenW - win.gx - width - 8, 20))
      y: Math.max(-win.gy + 8, Math.min(win.screenH - win.gy - height - 8, 12))
      radius: 6
      color: Qt.rgba(Commons.Color.background.r, Commons.Color.background.g, Commons.Color.background.b, 0.90)
      border.width: 1
      border.color: Qt.rgba(win.ghostColor.r, win.ghostColor.g, win.ghostColor.b, 0.78)
      clip: true

      Text {
        id: tagMeasure
        visible: false
        textFormat: Text.PlainText
        text: win.gLabel
        font.family: Style.font.family
        font.pixelSize: Math.max(9, Style.font.caption - 1)
        font.bold: true
      }

      Text {
        id: tagTxt
        anchors.fill: parent
        anchors.leftMargin: 7
        anchors.rightMargin: 7
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: win.gLabel
        color: win.ghostColor
        font.family: Style.font.family
        font.pixelSize: Math.max(9, Style.font.caption - 1)
        font.bold: true
      }
    }
  }
}
