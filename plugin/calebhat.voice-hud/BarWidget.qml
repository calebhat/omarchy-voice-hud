import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "calebhat.voice-hud"
  implicitWidth: hudPill.implicitWidth
  implicitHeight: root.barSize

  readonly property string home: Quickshell.env("HOME")
  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || (home + "/.local/state")
  readonly property string activeFilePath: stateHome + "/omarchy-voice-hud/active.json"
  readonly property var barShell: root.bar ? root.bar.shell : null
  readonly property var hudService: root.barShell ? root.barShell.serviceFor("calebhat.voice-hud") : null

  property bool hudFileActive: false
  property string hudStatus: "idle"
  property string previewStatus: ""
  property string previewStep: ""
  property real animPhase: 0.0

  readonly property bool hudRunning: previewStatus.length > 0
    ? (previewStatus !== "off")
    : (hudService ? Boolean(hudService.hudActive) : hudFileActive)
  readonly property string runStatus: {
    if (previewStatus.length > 0) return previewStatus
    if (!hudRunning) return "off"
    if (!hudService) return (hudStatus && hudStatus.length > 0 && hudStatus !== "off") ? hudStatus : "idle"
    var st = String(hudService.previewState || hudService.hudStatus || "idle")
    var act = hudService.activityState
    if (st === "idle" && (hudService.busyActionId.length > 0 || (act && act.active))) {
      return "thinking"
    }
    return st
  }
  readonly property bool isHandsFree: Boolean(hudRunning && hudService && hudService.handsFree)
  readonly property real micLevel: previewStatus === "listening"
    ? 0.72
    : ((hudService && typeof hudService.micLevel === "number") ? Math.max(0.0, Math.min(1.0, hudService.micLevel)) : 0.0)
  readonly property bool isBusy: runStatus === "listening" || runStatus === "transcribing" || runStatus === "thinking" || runStatus === "speaking" || runStatus === "paused"
  readonly property bool expandedPill: isBusy || runStatus === "error"
  readonly property color accentColor: Commons.Color.accent
  readonly property color fgColor: root.bar ? root.bar.barForeground : Commons.Color.bar.text
  readonly property color toneColor: {
    if (runStatus === "listening") return "#38D39F"
    if (runStatus === "thinking" || runStatus === "transcribing" || runStatus === "paused") return "#F59E0B"
    if (runStatus === "speaking") return "#4DE1FF"
    if (runStatus === "error") return "#F43F5E"
    if (hudRunning) return root.accentColor
    return Qt.rgba(root.fgColor.r, root.fgColor.g, root.fgColor.b, 0.60)
  }
  readonly property string compactStep: {
    if (previewStep.length > 0) {
      var m = previewStep.match(/^[0-9]{1,2}(\/[0-9]{1,2})?%?$/)
      return m ? m[0] : ""
    }
    var act = hudService ? hudService.activityState : null
    if (isBusy && act && act.active) {
      var sc = Number(act.stepCount || 0)
      var ts = Number(act.totalSteps || 0)
      if (isFinite(sc) && isFinite(ts) && sc > 0 && ts > 0) {
        return Commons.I18n.formatNumber(sc, 0) + "/" + Commons.I18n.formatNumber(ts, 0)
      }
      var pct = Number(act.pct)
      if (isFinite(pct) && pct >= 0 && pct <= 100) {
        return Commons.I18n.formatNumber(Math.round(pct), 0) + "%"
      }
    }
    return ""
  }

  function sanitizeTooltipText(raw) {
    var s = String(raw || "")
    s = s.replace(/[\u0000-\u001F\u007F]/g, " ")
    s = s.replace(/&/g, "\uFF06").replace(/</g, "\u2039").replace(/>/g, "\u203A")
    s = s.replace(/\s+/g, " ").trim()
    if (s.length > 96) s = s.slice(0, 96)
    return s
  }

  function statusTooltipText() {
    if (!root.hudRunning) return strings.t("barTooltipOff")
    if (root.isBusy || root.runStatus === "error") {
      var key = "status." + root.runStatus
      var detail = strings.t(key)
      var act = hudService ? hudService.activityState : null
      if (act && act.active) {
        var sb = sanitizeTooltipText(act.stepBadge)
        var tt = sanitizeTooltipText(act.title)
        if (sb.length > 0) detail += " \u00B7 " + sb
        if (tt.length > 0) detail += " \u00B7 " + tt
      } else if (root.compactStep.length > 0) {
        detail += " \u00B7 " + root.compactStep
      }
      return strings.t("barTooltipBusy").arg(detail)
    }
    return strings.t("barTooltipOn") + (root.hudStatus && root.hudStatus !== "idle" && root.hudStatus !== "off" ? (" (" + root.hudStatus + ")") : "")
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  FileView {
    id: activeFile
    path: root.activeFilePath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var d = JSON.parse(String(text() || "{}"))
        root.hudFileActive = (d && d.active === true)
        root.hudStatus = (d && typeof d.status === "string" && d.status.length > 0) ? d.status : (root.hudFileActive ? "idle" : "off")
      } catch (e) {
        root.hudFileActive = false
        root.hudStatus = "off"
      }
    }
    onLoadFailed: {
      root.hudFileActive = false
      root.hudStatus = "off"
    }
  }

  Timer {
    id: animTimer
    interval: 33
    repeat: true
    running: root.isBusy && root.runStatus !== "paused" && root.visible && !root.underFullscreen && Style.duration(180) > 0
    onTriggered: root.animPhase = (root.animPhase + 0.12) % (Math.PI * 200)
  }

  Rectangle {
    id: hudPill
    anchors.centerIn: parent
    implicitWidth: Math.max(Style.space(24), root.expandedPill ? Math.ceil(hudRow.implicitWidth + Style.space(10)) : Style.space(24))
    implicitHeight: Math.round(Math.max(16, root.barSize - 6))
    radius: height / 2
    color: (root.hudRunning || root.expandedPill)
      ? Qt.rgba(root.toneColor.r, root.toneColor.g, root.toneColor.b, hudMouse.containsMouse ? 0.28 : 0.18)
      : (hudMouse.containsMouse ? Qt.rgba(root.fgColor.r, root.fgColor.g, root.fgColor.b, 0.12) : "transparent")
    border.width: (root.hudRunning || root.expandedPill) ? 1 : 0
    border.color: Qt.rgba(root.toneColor.r, root.toneColor.g, root.toneColor.b, 0.55)

    Behavior on implicitWidth {
      NumberAnimation { duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }
    Behavior on color { ColorAnimation { duration: Style.duration(150) } }

    Row {
      id: hudRow
      anchors.centerIn: parent
      spacing: 4

      Item {
        width: 13
        height: 13
        anchors.verticalCenter: parent.verticalCenter

        Canvas {
          id: workRing
          anchors.fill: parent
          visible: root.runStatus === "thinking" || root.runStatus === "transcribing"
          antialiasing: true
          onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            var cx = width / 2
            var cy = height / 2
            var rOuter = 5.2
            var rInner = 3.2
            var p = root.animPhase
            ctx.lineCap = "round"
            ctx.lineWidth = 1.4
            ctx.strokeStyle = root.toneColor
            ctx.beginPath()
            ctx.arc(cx, cy, rOuter, p, p + Math.PI * 1.15)
            ctx.stroke()
            ctx.lineWidth = 1.1
            ctx.strokeStyle = root.accentColor
            ctx.beginPath()
            ctx.arc(cx, cy, rInner, -p * 1.35, -p * 1.35 + Math.PI * 0.95)
            ctx.stroke()
            ctx.fillStyle = root.toneColor
            ctx.beginPath()
            ctx.arc(cx, cy, 1.3, 0, Math.PI * 2)
            ctx.fill()
          }
          Connections {
            target: root
            function onAnimPhaseChanged() { if (workRing.visible) workRing.requestPaint() }
            function onRunStatusChanged() { if (workRing.visible) workRing.requestPaint() }
          }
          Component.onCompleted: if (visible) requestPaint()
        }

        Text {
          anchors.centerIn: parent
          visible: !(root.runStatus === "thinking" || root.runStatus === "transcribing")
          textFormat: Text.PlainText
          text: root.runStatus === "paused"
            ? "\u{F03E4}"
            : (root.runStatus === "error"
              ? "\u{F0026}"
              : (root.runStatus === "speaking" ? "\u{F057E}" : "\u{F036C}"))
          color: root.toneColor
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.body
        }
      }

      Row {
        visible: root.isBusy && root.runStatus !== "paused"
        spacing: 1.5
        anchors.verticalCenter: parent.verticalCenter

        Repeater {
          model: 4
          Rectangle {
            required property int index
            readonly property real staticHeights: [5, 9, 7, 4][index]
            readonly property real waveHeight: {
              if (Style.duration(180) === 0) return staticHeights
              var p = root.animPhase
              if (root.runStatus === "listening") {
                var lvl = Math.max(0.22, Math.min(1.0, root.micLevel))
                var w = 0.55 + 0.45 * Math.sin(p * 2.2 + index * 1.15)
                return Math.max(3, Math.min(11, Math.round(3 + lvl * w * 8)))
              }
              if (root.runStatus === "speaking") {
                var sw = 0.5 + 0.5 * Math.sin(p * 1.9 + index * 0.95)
                return Math.max(3, Math.min(11, Math.round(3 + sw * 7.5)))
              }
              var tw = 0.5 + 0.5 * Math.sin(p * 2.4 - index * 0.85)
              return Math.max(3, Math.min(11, Math.round(3 + tw * 6.8)))
            }
            width: 2
            height: waveHeight
            radius: 1
            anchors.verticalCenter: parent.verticalCenter
            color: index % 2 === 0
              ? root.toneColor
              : ((root.runStatus === "thinking" || root.runStatus === "transcribing") ? root.accentColor : "#4DE1FF")
          }
        }
      }

      Text {
        visible: root.compactStep.length > 0
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.compactStep
        color: root.toneColor
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.caption - 1
        font.weight: Font.DemiBold
      }
    }

    Rectangle {
      visible: root.isHandsFree && !root.expandedPill
      width: 5
      height: 5
      radius: 2.5
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.topMargin: 2
      anchors.rightMargin: 2
      color: "#38D39F"
    }

    MouseArea {
      id: hudMouse
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
      cursorShape: Qt.PointingHandCursor
      onClicked: function(mouse) {
        if (!root.bar) return
        if (mouse.button === Qt.RightButton) {
          root.bar.run("omarchy-shell -q calebhat.voice-hud toggleExpanded")
        } else if (mouse.button === Qt.MiddleButton) {
          if (root.isBusy && root.hudService) root.hudService.stopAll()
          else root.bar.run("omarchy-shell -q calebhat.voice-hud toggleExpanded")
        } else {
          root.bar.run("omarchy-shell -q calebhat.voice-hud toggleHud")
        }
      }
      onEntered: {
        if (root.bar && root.bar.showTooltip) {
          root.bar.showTooltip(hudPill, root.statusTooltipText())
        }
      }
      onExited: {
        if (root.bar && root.bar.hideTooltip) {
          root.bar.hideTooltip(hudPill)
        }
      }
    }
  }
}
