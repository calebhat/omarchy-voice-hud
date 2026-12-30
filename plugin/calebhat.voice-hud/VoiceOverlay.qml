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

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  WlrLayershell.namespace: "calebhat-voice-hud"
  WlrLayershell.layer: win.zenDocked ? WlrLayer.Bottom : WlrLayer.Overlay
  WlrLayershell.keyboardFocus: (win.showHere && !win.hideForFullscreen && (win.zenDocked || win.isExpanded))
    ? WlrKeyboardFocus.OnDemand
    : WlrKeyboardFocus.None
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
  readonly property int topInset: (Style.bar && Style.bar.sizeHorizontal ? Style.bar.sizeHorizontal : 32) + 12
  readonly property int margin: 20
  readonly property int zenEdgeMargin: 18

  // Show only on the focused monitor (or first monitor as fallback)
  readonly property var hyprMonitor: win.screen ? Hyprland.monitorFor(win.screen) : null
  readonly property bool isPrimaryDisplay: {
    var focused = Hyprland.focusedMonitor
    if (focused && hyprMonitor) return focused.id === hyprMonitor.id
    var screens = Quickshell.screens
    return screens && screens.length > 0 && screens[0] === win.screen
  }
  readonly property bool showHere: !!(hudService && hudService.overlayVisible && isPrimaryDisplay)

  // Optional ultrawide Zen Focus siderail docking
  readonly property bool zenAvailable: Boolean(
    hudService
    && hudService.zenActive
    && hudService.zenPad >= 260
    && win.screenW >= 2400
  )
  readonly property bool zenDocked: Boolean(
    showHere
    && zenAvailable
    && hudService.zenDockEnabled
  )
  readonly property string zenSide: (hudService && hudService.zenSide === "left") ? "left" : "right"
  readonly property bool hideForFullscreen: Boolean(hudService && hudService.activeWorkspaceFullscreen)

  visible: showHere && (!hideForFullscreen || winSurface.opacity > 0.01)
  mask: Region {
    item: (win.showHere && !win.hideForFullscreen) ? interactiveRoot : emptyMask
  }

  Item {
    id: emptyMask
    width: 0
    height: 0
  }

  // Theme colors
  readonly property color bg: Commons.Color.background
  readonly property color fg: Commons.Color.foreground
  readonly property color acc: Commons.Color.accent
  readonly property color primaryModeColor: acc
  readonly property color altModeColor: "#58C4DC"
  readonly property color listenColor: "#38D39F"
  readonly property color warnColor: "#F59E0B"
  readonly property color errColor: "#F43F5E"

  readonly property string curStatus: hudService ? (hudService.previewState || hudService.hudStatus) : "idle"
  readonly property string curMode: hudService ? hudService.hudMode : "assistant"
  readonly property bool isExpanded: !!(hudService && hudService.expanded)
  readonly property bool showCard: win.zenDocked || win.isExpanded
  readonly property bool isBusy: curStatus === "listening" || curStatus === "transcribing" || curStatus === "thinking" || curStatus === "speaking"

  readonly property color activeRingColor: {
    if (!hudService || !hudService.daemonConnected) return errColor
    if (curStatus === "listening") return listenColor
    if (curStatus === "transcribing" || curStatus === "thinking") return warnColor
    if (curStatus === "speaking") return acc
    if (curStatus === "error") return errColor
    return curMode === "assistant" ? primaryModeColor : altModeColor
  }

  readonly property string statusText: {
    if (!hudService || !hudService.daemonConnected) return "Connecting..."
    if (curStatus === "listening") return "Listening"
    if (curStatus === "transcribing") return "Transcribing..."
    if (curStatus === "thinking") return "Thinking..."
    if (curStatus === "speaking") return "Speaking"
    if (curStatus === "error") return "Error"
    return hudService ? hudService.modeLabel() : "Ready"
  }

  readonly property int orbSize: 66
  readonly property int floatCardW: 392
  readonly property int floatCardH: Math.min(640, Math.max(420, screenH - orbSize - topInset - margin - 14))
  property string floatTab: "chat"

  readonly property int availableZenPad: (hudService && hudService.zenPad >= 260)
    ? (zenSide === "right" ? (hudService.zenPadRight > 0 ? hudService.zenPadRight : hudService.zenPad) : hudService.zenPad)
    : 360
  readonly property int zenRailW: Math.max(240, availableZenPad - zenEdgeMargin * 2)
  readonly property int zenRailX: (zenSide === "left") ? zenEdgeMargin : (screenW - zenRailW - zenEdgeMargin)
  readonly property int zenRailY: (zenSide === "left") ? (hudService ? hudService.leftZenTopY : 640) : 522
  readonly property int zenRailH: Math.max(280, screenH - zenRailY - 270)

  // Persisted or default bottom-right orb coordinates
  property real orbX: screenW - orbSize - margin
  property real orbY: screenH - orbSize - margin
  property bool posInitialized: false

  function syncPosFromService() {
    if (!hudService) return
    if (hudService.posX >= 0 && hudService.posY >= 0) {
      orbX = clampX(hudService.posX)
      orbY = clampY(hudService.posY)
    } else {
      orbX = screenW - orbSize - margin
      orbY = screenH - orbSize - margin
    }
    posInitialized = true
  }

  function clampX(val) {
    return Math.max(margin, Math.min(screenW - orbSize - margin, val))
  }

  function clampY(val) {
    return Math.max(topInset, Math.min(screenH - orbSize - margin, val))
  }

  Component.onCompleted: syncPosFromService()
  onScreenWChanged: if (posInitialized) orbX = clampX(orbX); else syncPosFromService()
  onScreenHChanged: if (posInitialized) orbY = clampY(orbY); else syncPosFromService()

  Connections {
    target: hudService
    function onPosXChanged() {
      if (!orbDragArea.dragActive && !headerDragArea.dragActive && hudService.posX >= 0) {
        win.orbX = win.clampX(hudService.posX)
      }
    }
    function onPosYChanged() {
      if (!orbDragArea.dragActive && !headerDragArea.dragActive && hudService.posY >= 0) {
        win.orbY = win.clampY(hudService.posY)
      }
    }
  }

  readonly property bool openLeft: (orbX + orbSize / 2) > (screenW / 2)
  readonly property bool openUp: (orbY + orbSize / 2) > (screenH / 2)

  readonly property real floatPanelX: {
    var raw = openLeft ? (orbX + orbSize - floatCardW) : orbX
    return Math.max(margin, Math.min(screenW - floatCardW - margin, raw))
  }
  readonly property real floatPanelY: {
    var raw = openUp ? (orbY - floatCardH - 10) : (orbY + orbSize + 10)
    return Math.max(topInset, Math.min(screenH - floatCardH - margin, raw))
  }

  readonly property real activeCardX: win.zenDocked ? win.zenRailX : win.floatPanelX
  readonly property real activeCardY: win.zenDocked ? win.zenRailY : win.floatPanelY
  readonly property int activeCardW: win.zenDocked ? win.zenRailW : win.floatCardW
  readonly property int activeCardH: win.zenDocked ? win.zenRailH : win.floatCardH
  readonly property bool compactCard: activeCardW < 355
  readonly property bool ultraCompact: activeCardW < 340

  // Inline hover tooltip state (bounded cleanly inside hudCard)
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
    var pt = item.mapToItem(hudCard, item.width / 2, 0)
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

  // Apple-style floating select menu state ("", "model", "voice", "speed")
  property string openSelectKind: ""
  property real selectAnchorX: 120
  property real selectAnchorY: 420

  function closeSelectMenu() {
    openSelectKind = ""
  }

  function toggleSelectMenu(kind, anchorItem) {
    if (openSelectKind === kind) {
      openSelectKind = ""
      return
    }
    if (anchorItem) {
      var pt = anchorItem.mapToItem(hudCard, anchorItem.width / 2, 0)
      selectAnchorX = pt.x
      selectAnchorY = pt.y
    }
    openSelectKind = kind
  }

  // Clipboard copy state & helpers (Wayland wl-copy + Qt text selection)
  property int copiedMsgIndex: -1
  property bool copiedAllFlash: false

  Timer {
    id: copiedMsgResetTimer
    interval: 1400
    repeat: false
    onTriggered: win.copiedMsgIndex = -1
  }

  Timer {
    id: copiedAllResetTimer
    interval: 1400
    repeat: false
    onTriggered: win.copiedAllFlash = false
  }

  function copySelection(text) {
    if (!hudService) return false
    return hudService.copyText(text)
  }

  function copyMessageAt(idx, text) {
    if (!hudService) return false
    if (!hudService.copyText(text)) return false
    copiedMsgIndex = idx
    copiedMsgResetTimer.restart()
    return true
  }

  function copyAllConversation() {
    if (!hudService) return false
    if (!hudService.copyConversation()) return false
    copiedAllFlash = true
    copiedAllResetTimer.restart()
    return true
  }

  // Reusable plain-text selectable output block (drag to select + Ctrl+C + Ctrl+A + right-click copy)
  component SelectablePlainText: TextEdit {
    id: selText
    property string fallbackCopyText: ""
    property int bubbleIndex: -1
    readOnly: true
    selectByMouse: true
    persistentSelection: false
    activeFocusOnPress: true
    cursorVisible: false
    textFormat: TextEdit.PlainText
    wrapMode: TextEdit.Wrap
    leftPadding: 0
    rightPadding: 0
    topPadding: 0
    bottomPadding: 0
    selectionColor: Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.36)
    selectedTextColor: win.fg

    Keys.onPressed: function(event) {
      if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_C) {
        var chunk = selText.selectedText.length > 0 ? selText.selectedText : (selText.fallbackCopyText || selText.text)
        if (chunk.length > 0) {
          if (selText.selectedText.length > 0) selText.copy()
          win.copySelection(chunk)
          event.accepted = true
        }
      } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_A) {
        selText.selectAll()
        event.accepted = true
      }
    }

    TapHandler {
      acceptedButtons: Qt.RightButton
      onTapped: {
        var chunk = selText.selectedText.length > 0 ? selText.selectedText : (selText.fallbackCopyText || selText.text)
        if (chunk.length > 0) {
          if (selText.selectedText.length > 0) selText.copy()
          if (selText.bubbleIndex >= 0 && selText.selectedText.length === 0) {
            win.copyMessageAt(selText.bubbleIndex, chunk)
          } else {
            win.copySelection(chunk)
          }
        }
      }
    }
  }

  Item {
    id: winSurface
    anchors.fill: parent
    opacity: win.hideForFullscreen ? 0.0 : 1.0
    Behavior on opacity { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }

    readonly property bool pillVisible: !win.zenDocked && !win.isExpanded && (win.isBusy || orbHover.containsMouse || (hudService && hudService.handsFree))
    readonly property int pillChipWidth: winSurface.pillVisible ? Math.min(136, statusPill.implicitWidth) : 0

    // Tight interactive bounding box for Wayland input mask (100% click-through outside)
    Item {
      id: interactiveRoot
      x: win.zenDocked
        ? win.zenRailX
        : (win.isExpanded
            ? Math.min(win.floatPanelX, win.orbX)
            : Math.max(win.margin, win.openLeft ? (win.orbX - winSurface.pillChipWidth - 8) : win.orbX))
      y: win.zenDocked
        ? win.zenRailY
        : (win.isExpanded ? Math.min(win.floatPanelY, win.orbY) : win.orbY)
      width: win.zenDocked
        ? win.zenRailW
        : (win.isExpanded
            ? (Math.max(win.floatPanelX + win.floatCardW, win.orbX + win.orbSize) - x)
            : (win.orbSize + (winSurface.pillVisible ? (winSurface.pillChipWidth + 8) : 0)))
      height: win.zenDocked
        ? win.zenRailH
        : (win.isExpanded
            ? (Math.max(win.floatPanelY + win.floatCardH, win.orbY + win.orbSize) - y)
            : win.orbSize)
    }

    // Compact status pill beside floating orb
    Rectangle {
      id: statusPill
      visible: winSurface.pillVisible
      x: win.openLeft ? (win.orbX - width - 8) : (win.orbX + win.orbSize + 8)
      y: win.orbY + (win.orbSize - height) / 2
      implicitWidth: pillRow.implicitWidth + 18
      height: 30
      radius: 15
      color: Qt.rgba(win.bg.r, win.bg.g, win.bg.b, 0.90)
      border.width: 1
      border.color: Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.55)

      RowLayout {
        id: pillRow
        anchors.centerIn: parent
        spacing: 6

        Rectangle {
          width: 7
          height: 7
          radius: 4
          color: win.activeRingColor
        }

        Text {
          textFormat: Text.PlainText
          text: win.statusText
          color: win.fg
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        Text {
          visible: !!(hudService && hudService.handsFree)
          textFormat: Text.PlainText
          text: "HF"
          color: win.listenColor
          font.family: Style.font.family
          font.pixelSize: Style.font.caption - 1
          font.bold: true
        }
      }

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: if (hudService) hudService.toggleExpanded()
      }
    }

    // Floating draggable corner orb
    Item {
      id: orbWrapper
      visible: !win.zenDocked
      x: win.orbX
      y: win.orbY
      width: win.orbSize
      height: win.orbSize

      Rectangle {
        id: pulseRing
        anchors.centerIn: parent
        width: win.orbSize + (win.curStatus === "listening" ? (6 + (hudService ? hudService.micLevel * 18 : 0)) : (win.isBusy ? 8 : 0))
        height: width
        radius: width / 2
        color: "transparent"
        border.width: win.isBusy ? 2.5 : 0
        border.color: Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.55)
        opacity: win.isBusy ? 0.9 : 0.0

        Behavior on width {
          NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic }
        }
        Behavior on opacity {
          NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
        }
      }

      Rectangle {
        id: orbBody
        anchors.fill: parent
        radius: width / 2
        color: Qt.rgba(win.bg.r, win.bg.g, win.bg.b, 0.92)
        border.width: win.isBusy ? 2.5 : 1.5
        border.color: orbHover.containsMouse || win.isBusy
          ? win.activeRingColor
          : Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.65)
        scale: orbDragArea.pressed ? 0.95 : 1.0

        Behavior on scale {
          NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
        }
        Behavior on border.color {
          ColorAnimation { duration: Style.duration(180) }
        }

        VoiceCoreCanvas {
          anchors.fill: parent
          anchors.margins: 2
          visualStatus: win.curStatus
          visualMode: win.curMode
          micLevel: (hudService && hudService.previewState === "listening") ? 0.72 : (hudService ? hudService.micLevel : 0.0)
          handsFree: !!(hudService && hudService.handsFree)
          compact: true
          active: win.showHere && !win.zenDocked
          accentColor: win.acc
          fgColor: win.fg
          bgColor: win.bg
        }

        Rectangle {
          visible: !!(hudService && hudService.handsFree)
          width: 10
          height: 10
          radius: 5
          anchors.top: parent.top
          anchors.right: parent.right
          anchors.topMargin: 2
          anchors.rightMargin: 2
          color: win.listenColor
          border.width: 1.5
          border.color: win.bg
        }

        Rectangle {
          visible: !!(hudService && hudService.muted)
          width: 10
          height: 10
          radius: 5
          anchors.bottom: parent.bottom
          anchors.right: parent.right
          anchors.bottomMargin: 2
          anchors.rightMargin: 2
          color: win.warnColor
          border.width: 1.5
          border.color: win.bg
        }

        MouseArea {
          id: orbHover
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.NoButton
        }

        MouseArea {
          id: orbDragArea
          anchors.fill: parent
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          cursorShape: dragActive ? Qt.ClosedHandCursor : Qt.PointingHandCursor

          property bool dragActive: false
          property real pressGlobalX: 0
          property real pressGlobalY: 0
          property real startOrbX: 0
          property real startOrbY: 0

          onPressed: function(mouse) {
            var pt = mapToItem(winSurface, mouse.x, mouse.y)
            pressGlobalX = pt.x
            pressGlobalY = pt.y
            startOrbX = win.orbX
            startOrbY = win.orbY
            dragActive = false
          }

          onPositionChanged: function(mouse) {
            if (!(mouse.buttons & Qt.LeftButton)) return
            var pt = mapToItem(winSurface, mouse.x, mouse.y)
            var dx = pt.x - pressGlobalX
            var dy = pt.y - pressGlobalY
            if (!dragActive && (Math.abs(dx) > 6 || Math.abs(dy) > 6)) {
              dragActive = true
            }
            if (dragActive) {
              win.orbX = win.clampX(startOrbX + dx)
              win.orbY = win.clampY(startOrbY + dy)
            }
          }

          onReleased: function(mouse) {
            if (dragActive) {
              dragActive = false
              if (hudService) hudService.savePosition(win.orbX, win.orbY)
              return
            }
            if (!hudService) return
            if (mouse.button === Qt.RightButton) {
              hudService.toggleExpanded()
            } else {
              hudService.pttToggle()
            }
          }
        }
      }
    }

    // Expandable Floating HUD Card (or Zen Focus Siderail)
    Rectangle {
      id: hudCard
      visible: win.showCard
      x: win.activeCardX
      y: win.activeCardY
      width: win.activeCardW
      height: win.activeCardH
      radius: win.zenDocked ? 14 : 16
      color: Qt.rgba(win.bg.r, win.bg.g, win.bg.b, win.zenDocked ? 0.84 : 0.97)
      border.width: win.isBusy ? 1.8 : 1
      border.color: Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, win.isBusy ? 0.82 : 0.50)
      clip: true

      // Snap card geometry immediately on workspace / Zen-dock transitions (no expand-from-center animation).
      Behavior on border.color {
        ColorAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
      }

      // Subtle top glass specular highlight
      Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 16
        anchors.rightMargin: 16
        anchors.topMargin: 1
        height: 1
        radius: 1
        color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.10)
      }

      // Click-outside dismiss overlay for Apple-style dropdown selects
      MouseArea {
        visible: win.openSelectKind.length > 0
        anchors.fill: parent
        z: 900
        onClicked: win.closeSelectMenu()
      }

      Keys.onEscapePressed: {
        if (win.openSelectKind.length > 0) win.closeSelectMenu()
      }

      ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 8

        // 1. Header Bar
        Rectangle {
          Layout.fillWidth: true
          height: 36
          radius: 10
          color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.06)

          MouseArea {
            id: headerDragArea
            anchors.fill: parent
            enabled: !win.zenDocked
            cursorShape: win.zenDocked ? Qt.ArrowCursor : (dragActive ? Qt.ClosedHandCursor : Qt.OpenHandCursor)
            property bool dragActive: false
            property real pressGlobalX: 0
            property real pressGlobalY: 0
            property real startOrbX: 0
            property real startOrbY: 0

            onPressed: function(mouse) {
              var pt = mapToItem(winSurface, mouse.x, mouse.y)
              pressGlobalX = pt.x
              pressGlobalY = pt.y
              startOrbX = win.orbX
              startOrbY = win.orbY
              dragActive = true
            }
            onPositionChanged: function(mouse) {
              if (!dragActive) return
              var pt = mapToItem(winSurface, mouse.x, mouse.y)
              win.orbX = win.clampX(startOrbX + (pt.x - pressGlobalX))
              win.orbY = win.clampY(startOrbY + (pt.y - pressGlobalY))
            }
            onReleased: function() {
              dragActive = false
              if (hudService) hudService.savePosition(win.orbX, win.orbY)
            }
          }

          RowLayout {
            anchors.fill: parent
            anchors.leftMargin: win.ultraCompact ? 8 : 10
            anchors.rightMargin: 6
            spacing: win.compactCard ? 4 : 5

            VoiceCoreCanvas {
              visible: !win.zenDocked
              width: 26
              height: 26
              visualStatus: win.curStatus
              visualMode: win.curMode
              micLevel: (hudService && hudService.previewState === "listening") ? 0.72 : (hudService ? hudService.micLevel : 0.0)
              compact: true
              // Pause duplicate mini-orb repaint loop while idle to save CPU/GPU; animate smoothly whenever busy.
              active: win.showCard && !win.zenDocked && win.isBusy
              accentColor: win.acc
              fgColor: win.fg
              bgColor: win.bg
            }

            Rectangle {
              visible: win.zenDocked
              width: 8
              height: 8
              radius: 4
              color: win.activeRingColor
            }

            Text {
              maximumLineCount: 1
              wrapMode: Text.NoWrap
              textFormat: Text.PlainText
              text: strings.t("title")
              color: win.fg
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }

            Text {
              Layout.fillWidth: true
              Layout.minimumWidth: 0
              clip: true
              maximumLineCount: 1
              wrapMode: Text.NoWrap
              elide: Text.ElideRight
              textFormat: Text.PlainText
              text: "\u00B7 " + win.statusText
              color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.65)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }

            Rectangle {
              visible: win.zenDocked
              width: 24
              height: 24
              radius: 7
              color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.08)
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "\u{F04E1}"
                color: win.fg
                font.family: Style.font.family
                font.pixelSize: 13
              }
              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: win.showTip(parent, "Swap console & core sides")
                onExited: win.hideTip(parent)
                onClicked: if (hudService) hudService.flipZenSide()
              }
            }

            Rectangle {
              visible: win.zenAvailable
              width: 24
              height: 24
              radius: 7
              color: win.zenDocked
                ? Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.18)
                : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.08)
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: win.zenDocked ? "\u{F05AF}" : "\u{F0246}"
                color: win.zenDocked ? win.activeRingColor : win.fg
                font.family: Style.font.family
                font.pixelSize: 13
              }
              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: win.showTip(parent, win.zenDocked ? "Undock into floating overlay" : "Dock into Zen Focus siderail")
                onExited: win.hideTip(parent)
                onClicked: if (hudService) hudService.toggleZenDock()
              }
            }

            Rectangle {
              id: copyAllBtn
              visible: !!(hudService && hudService.chatHistory && hudService.chatHistory.length > 0)
              width: 24
              height: 24
              radius: 7
              scale: copyAllMa.pressed ? 0.94 : 1.0
              color: win.copiedAllFlash
                ? Qt.rgba(win.listenColor.r, win.listenColor.g, win.listenColor.b, 0.24)
                : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, copyAllMa.containsMouse ? 0.16 : 0.08)
              Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
              Behavior on scale { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: win.copiedAllFlash ? "\u{F012C}" : "\u{F018F}"
                color: win.copiedAllFlash ? win.listenColor : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.82)
                font.family: Style.font.family
                font.pixelSize: 12
              }
              MouseArea {
                id: copyAllMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: win.showTip(copyAllBtn, "Copy full conversation to clipboard")
                onExited: win.hideTip(copyAllBtn)
                onClicked: win.copyAllConversation()
              }
            }

            Rectangle {
              id: voiceReplyToggle
              readonly property bool voiceOn: !(hudService && hudService.muted)
              width: win.ultraCompact ? 26 : 52
              height: 24
              radius: 7
              scale: voiceReplyMa.pressed ? 0.96 : 1.0
              color: voiceOn
                ? Qt.rgba(win.listenColor.r, win.listenColor.g, win.listenColor.b, voiceReplyMa.containsMouse ? 0.24 : 0.16)
                : Qt.rgba(win.warnColor.r, win.warnColor.g, win.warnColor.b, voiceReplyMa.containsMouse ? 0.32 : 0.24)
              border.width: 1
              border.color: voiceOn
                ? Qt.rgba(win.listenColor.r, win.listenColor.g, win.listenColor.b, 0.38)
                : Qt.rgba(win.warnColor.r, win.warnColor.g, win.warnColor.b, 0.52)

              Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
              Behavior on scale { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }

              Row {
                anchors.centerIn: parent
                spacing: win.ultraCompact ? 0 : 4

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: voiceReplyToggle.voiceOn ? "\u{F057E}" : "\u{F0581}"
                  color: voiceReplyToggle.voiceOn ? win.listenColor : win.warnColor
                  font.family: Style.font.family
                  font.pixelSize: 12
                }
                Text {
                  visible: !win.ultraCompact
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: voiceReplyToggle.voiceOn ? "On" : "Off"
                  color: voiceReplyToggle.voiceOn ? win.listenColor : win.warnColor
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption - 1
                  font.bold: true
                }
              }

              MouseArea {
                id: voiceReplyMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: win.showTip(voiceReplyToggle, voiceReplyToggle.voiceOn ? "Voice replies ON — click for text-only" : "Voice replies OFF — click to speak")
                onExited: win.hideTip(voiceReplyToggle)
                onClicked: if (hudService) hudService.toggleMute()
              }
            }

            Rectangle {
              id: stopHudBtn
              width: 24
              height: 24
              radius: 7
              scale: stopHudMa.pressed ? 0.94 : 1.0
              color: Qt.rgba(win.errColor.r, win.errColor.g, win.errColor.b, stopHudMa.containsMouse ? 0.28 : 0.16)
              Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
              Behavior on scale { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "\u{F0425}"
                color: win.errColor
                font.family: Style.font.family
                font.pixelSize: 13
              }
              MouseArea {
                id: stopHudMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: win.showTip(stopHudBtn, "Stop daemon & close overlay")
                onExited: win.hideTip(stopHudBtn)
                onClicked: if (hudService) hudService.stopHud()
              }
            }

            Rectangle {
              id: collapseBtn
              visible: !win.zenDocked
              width: 24
              height: 24
              radius: 7
              scale: collapseMa.pressed ? 0.94 : 1.0
              color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, collapseMa.containsMouse ? 0.16 : 0.08)
              Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
              Behavior on scale { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "\u{F0156}"
                color: win.fg
                font.family: Style.font.family
                font.pixelSize: 13
              }
              MouseArea {
                id: collapseMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: win.showTip(collapseBtn, "Collapse panel to floating orb")
                onExited: win.hideTip(collapseBtn)
                onClicked: {
                  win.closeSelectMenu()
                  if (hudService) hudService.toggleExpanded()
                }
              }
            }
          }
        }

        // 2. Compact Chat | Controls tab strip in Floating Mode (keeps transcript + input always visible)
        Rectangle {
          visible: !win.zenDocked
          Layout.fillWidth: true
          height: 26
          radius: 7
          color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.06)
          border.width: 1
          border.color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.10)

          RowLayout {
            anchors.fill: parent
            anchors.margins: 2
            spacing: 3

            Repeater {
              model: [
                { id: "chat",     label: "Chat" },
                { id: "controls", label: "Controls" }
              ]
              Rectangle {
                id: ftPill
                required property var modelData
                readonly property bool selected: win.floatTab === modelData.id
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 5
                color: selected
                  ? Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.24)
                  : (ftMa.containsMouse ? Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.08) : "transparent")
                border.width: selected ? 1 : 0
                border.color: Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.56)

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: ftPill.modelData.label
                  color: ftPill.selected ? win.activeRingColor : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.70)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption - 1
                  font.bold: ftPill.selected
                }
                MouseArea {
                  id: ftMa
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: win.floatTab = ftPill.modelData.id
                }
              }
            }
          }
        }

        // Pluggable Controls & Custom Action Deck (scrollable in Floating Controls tab)
        Item {
          visible: win.zenDocked || win.floatTab === "controls"
          Layout.fillWidth: true
          Layout.fillHeight: !win.zenDocked
          implicitHeight: win.zenDocked ? floatDeck.implicitHeight : 0

          Flickable {
            id: floatDeckFlick
            anchors.fill: parent
            clip: true
            interactive: !win.zenDocked
            contentWidth: width - (floatDeckThumb.visible ? 5 : 0)
            contentHeight: floatDeck.implicitHeight + 4
            flickableDirection: Flickable.VerticalFlick
            boundsBehavior: Flickable.StopAtBounds

            WheelHandler {
              enabled: !win.zenDocked
              acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
              onWheel: function(event) {
                var dy = event.angleDelta.y !== 0 ? event.angleDelta.y * 0.45 : event.pixelDelta.y
                var maxY = Math.max(0, floatDeckFlick.contentHeight - floatDeckFlick.height)
                floatDeckFlick.contentY = Math.max(0, Math.min(maxY, floatDeckFlick.contentY - dy))
                event.accepted = true
              }
            }

            ControlsDeck {
              id: floatDeck
              width: floatDeckFlick.contentWidth
              hudService: win.hudService
              win: win
            }
          }

          Rectangle {
            id: floatDeckThumb
            readonly property bool overflow: !win.zenDocked && floatDeckFlick.contentHeight > floatDeckFlick.height + 2
            visible: overflow
            anchors.right: parent.right
            width: 3
            radius: 2
            y: overflow
              ? (floatDeckFlick.contentY / Math.max(1, floatDeckFlick.contentHeight - floatDeckFlick.height)) * Math.max(0, floatDeckFlick.height - height)
              : 0
            height: overflow
              ? Math.max(24, (floatDeckFlick.height / Math.max(1, floatDeckFlick.contentHeight)) * floatDeckFlick.height)
              : 0
            color: Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.42)
          }
        }

        // 3. Error Banner
        Rectangle {
          visible: !!(hudService && hudService.lastError && hudService.lastError.length > 0)
          Layout.fillWidth: true
          implicitHeight: errTxt.implicitHeight + 10
          radius: 7
          color: Qt.rgba(win.errColor.r, win.errColor.g, win.errColor.b, 0.18)

          Text {
            id: errTxt
            anchors.fill: parent
            anchors.margins: 5
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: hudService ? hudService.lastError : ""
            color: win.errColor
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }

        // 4. Scrollable Conversation Transcript + Generic Cards
        Rectangle {
          visible: win.zenDocked || win.floatTab === "chat"
          Layout.fillWidth: true
          Layout.fillHeight: true
          Layout.minimumHeight: 120
          radius: 10
          color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.04)
          clip: true

          Flickable {
            id: historyFlick
            anchors.fill: parent
            anchors.margins: 8
            anchors.rightMargin: historyScrollThumb.visible ? 12 : 8
            clip: true
            flickableDirection: Flickable.VerticalFlick
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            contentHeight: historyCol.implicitHeight + 6

            property bool stickToBottom: true

            function scrollToBottom() {
              contentY = Math.max(0, contentHeight - height)
            }

            onContentHeightChanged: {
              if (stickToBottom) Qt.callLater(scrollToBottom)
            }
            onHeightChanged: {
              if (stickToBottom) Qt.callLater(scrollToBottom)
            }
            onVisibleChanged: {
              if (visible && stickToBottom) Qt.callLater(scrollToBottom)
            }
            onMovementEnded: {
              stickToBottom = (contentHeight <= height) || (contentY >= contentHeight - height - 24)
            }

            WheelHandler {
              acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
              onWheel: function(event) {
                var dy = event.angleDelta.y !== 0 ? event.angleDelta.y * 0.45 : event.pixelDelta.y
                var maxY = Math.max(0, historyFlick.contentHeight - historyFlick.height)
                historyFlick.contentY = Math.max(0, Math.min(maxY, historyFlick.contentY - dy))
                historyFlick.stickToBottom = (maxY <= 0) || (historyFlick.contentY >= maxY - 24)
                event.accepted = true
              }
            }

            Connections {
              target: hudService
              function onChatHistoryChanged() {
                historyFlick.stickToBottom = true
                Qt.callLater(historyFlick.scrollToBottom)
              }
            }

            Column {
              id: historyCol
              width: historyFlick.width
              spacing: 7

              Repeater {
                model: hudService ? hudService.chatHistory : []

                Rectangle {
                  id: msgBubble
                  required property var modelData
                  required property int index
                  width: historyCol.width
                  height: msgCol.implicitHeight + 12
                  radius: 8
                  color: modelData.role === "user"
                    ? Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.14)
                    : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.07)

                  ColumnLayout {
                    id: msgCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 6
                    spacing: 3

                    RowLayout {
                      Layout.fillWidth: true
                      spacing: 6

                      Text {
                        textFormat: Text.PlainText
                        Layout.fillWidth: true
                        text: {
                          if (modelData.role === "user") {
                            var tag = "You"
                            if (modelData.attachments && modelData.attachments.length > 0) {
                              tag += " · \u{F0100} " + modelData.attachments.length
                            }
                            return tag
                          }
                          return "Agent" + (modelData.duration ? (" · " + modelData.duration + "s") : "")
                        }
                        color: modelData.role === "user"
                          ? win.activeRingColor
                          : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.55)
                        font.family: Style.font.family
                        font.pixelSize: Style.font.caption
                        font.bold: true
                      }

                      Rectangle {
                        id: copyMsgBtn
                        readonly property bool isCopied: win.copiedMsgIndex === msgBubble.index
                        visible: String(modelData.text || "").trim().length > 0
                        width: 22
                        height: 18
                        radius: 4
                        color: isCopied
                          ? Qt.rgba(win.listenColor.r, win.listenColor.g, win.listenColor.b, 0.22)
                          : (copyMsgHover.containsMouse ? Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.14) : "transparent")

                        Text {
                          anchors.centerIn: parent
                          textFormat: Text.PlainText
                          text: copyMsgBtn.isCopied ? "\u{F012C}" : "\u{F018F}"
                          color: copyMsgBtn.isCopied ? win.listenColor : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.62)
                          font.family: Style.font.family
                          font.pixelSize: Style.font.caption
                        }

                        MouseArea {
                          id: copyMsgHover
                          anchors.fill: parent
                          hoverEnabled: true
                          cursorShape: Qt.PointingHandCursor
                          onEntered: win.showTip(parent, "Copy message to clipboard (or highlight any text + Ctrl+C)")
                          onExited: win.hideTip(parent)
                          onClicked: win.copyMessageAt(msgBubble.index, String(modelData.text || ""))
                        }
                      }
                    }

                    SelectablePlainText {
                      visible: modelData.role === "user"
                      Layout.fillWidth: true
                      bubbleIndex: msgBubble.index
                      fallbackCopyText: String(modelData.text || "")
                      text: String(modelData.text || "")
                      color: win.fg
                      font.family: Style.font.family
                      font.pixelSize: Style.font.bodySmall + 1
                    }

                    ColumnLayout {
                      visible: modelData.role !== "user"
                      Layout.fillWidth: true
                      spacing: 5

                      Repeater {
                        model: {
                          if (modelData.role === "user") return []
                          var raw = String(modelData.text || "")
                          var parts = raw.split("\n")
                          var out = []
                          for (var i = 0; i < parts.length; i++) {
                            var ln = parts[i].trim()
                            if (ln.length > 0) out.push(ln)
                          }
                          return out
                        }

                        Item {
                          id: msgLineItem
                          required property string modelData
                          readonly property bool isBullet: modelData.indexOf("• ") === 0
                          readonly property bool isWhy: modelData.indexOf("↳ ") === 0
                          readonly property bool isTip: modelData.indexOf("▸ ") === 0
                          readonly property string stripped: (isBullet || isWhy || isTip) ? modelData.slice(2).trim() : modelData
                          readonly property int splitIdx: {
                            if (!isBullet) return -1
                            var dash = stripped.indexOf(" — ")
                            if (dash > 0 && dash <= 28) return dash
                            var col = stripped.indexOf(": ")
                            if (col > 0 && col <= 24) return col
                            return -1
                          }
                          readonly property string bulletTitle: splitIdx > 0 ? stripped.slice(0, splitIdx) : ""
                          readonly property string bulletBody: splitIdx > 0 ? stripped.slice(splitIdx + (stripped.indexOf(" — ") === splitIdx ? 3 : 2)).trim() : stripped

                          Layout.fillWidth: true
                          implicitHeight: isTip ? tipChip.implicitHeight : (isBullet ? bulletRow.implicitHeight : plainLine.implicitHeight)

                          RowLayout {
                            id: bulletRow
                            visible: msgLineItem.isBullet
                            anchors.left: parent.left
                            anchors.right: parent.right
                            spacing: 6

                            Text {
                              textFormat: Text.PlainText
                              text: "•"
                              color: win.activeRingColor
                              font.family: Style.font.family
                              font.pixelSize: Style.font.bodySmall + 2
                              font.bold: true
                              Layout.alignment: Qt.AlignTop
                            }

                            ColumnLayout {
                              Layout.fillWidth: true
                              spacing: 2

                              SelectablePlainText {
                                visible: msgLineItem.bulletTitle.length > 0
                                Layout.fillWidth: true
                                bubbleIndex: msgBubble.index
                                fallbackCopyText: msgLineItem.stripped
                                text: msgLineItem.bulletTitle
                                color: win.activeRingColor
                                font.family: Style.font.family
                                font.pixelSize: Style.font.caption + 1
                                font.bold: true
                              }

                              SelectablePlainText {
                                Layout.fillWidth: true
                                bubbleIndex: msgBubble.index
                                fallbackCopyText: msgLineItem.stripped
                                text: msgLineItem.bulletBody
                                color: win.fg
                                font.family: Style.font.family
                                font.pixelSize: Style.font.bodySmall + 1
                              }
                            }
                          }

                          Rectangle {
                            id: tipChip
                            visible: msgLineItem.isTip
                            anchors.left: parent.left
                            anchors.right: parent.right
                            implicitHeight: tipText.implicitHeight + 12
                            radius: 6
                            color: Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.12)
                            border.width: 1
                            border.color: Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.30)

                            SelectablePlainText {
                              id: tipText
                              anchors.fill: parent
                              anchors.margins: 6
                              anchors.leftMargin: 8
                              anchors.rightMargin: 8
                              bubbleIndex: msgBubble.index
                              fallbackCopyText: msgLineItem.stripped
                              text: msgLineItem.stripped
                              color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.94)
                              font.family: Style.font.family
                              font.pixelSize: Style.font.caption + 1
                            }
                          }

                          SelectablePlainText {
                            id: plainLine
                            visible: !msgLineItem.isBullet && !msgLineItem.isTip
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: msgLineItem.isWhy ? 14 : 0
                            bubbleIndex: msgBubble.index
                            fallbackCopyText: msgLineItem.isWhy ? ("Why: " + msgLineItem.stripped) : msgLineItem.modelData
                            text: msgLineItem.isWhy ? ("Why: " + msgLineItem.stripped) : msgLineItem.modelData
                            color: msgLineItem.isWhy ? Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.72) : win.fg
                            font.family: Style.font.family
                            font.pixelSize: msgLineItem.isWhy ? (Style.font.caption + 1) : (Style.font.bodySmall + 1)
                          }
                        }
                      }
                    }

                    // Generic Extensible Action Cards attached to assistant messages
                    ColumnLayout {
                      visible: !!(modelData.cards && modelData.cards.length > 0)
                      Layout.fillWidth: true
                      Layout.topMargin: 4
                      spacing: 5

                      Repeater {
                        model: (modelData.cards && modelData.cards.length > 0) ? modelData.cards : []

                        Rectangle {
                          required property var modelData
                          Layout.fillWidth: true
                          implicitHeight: cardInner.implicitHeight + 12
                          radius: 7
                          color: Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.10)
                          border.width: 1
                          border.color: Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.32)

                          ColumnLayout {
                            id: cardInner
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 6
                            spacing: 3

                            Text {
                              visible: Boolean(modelData.title)
                              Layout.fillWidth: true
                              wrapMode: Text.WordWrap
                              textFormat: Text.PlainText
                              text: String(modelData.title || "")
                              color: win.activeRingColor
                              font.family: Style.font.family
                              font.pixelSize: Style.font.caption + 1
                              font.bold: true
                            }

                            Text {
                              visible: Boolean(modelData.body)
                              Layout.fillWidth: true
                              wrapMode: Text.WordWrap
                              textFormat: Text.PlainText
                              text: String(modelData.body || "")
                              color: win.fg
                              font.family: Style.font.family
                              font.pixelSize: Style.font.caption
                            }

                            Flow {
                              visible: !!(modelData.actions && modelData.actions.length > 0)
                              Layout.fillWidth: true
                              spacing: 4

                              Repeater {
                                model: (modelData.actions && modelData.actions.length > 0) ? modelData.actions : []

                                Rectangle {
                                  id: cardActBtn
                                  required property var modelData
                                  height: 24
                                  width: cardBtnLbl.implicitWidth + 14
                                  radius: 6
                                  scale: cardActMa.pressed ? 0.96 : 1.0
                                  color: Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, cardActMa.containsMouse ? 0.32 : 0.20)
                                  border.width: 1
                                  border.color: Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, cardActMa.containsMouse ? 0.72 : 0.48)
                                  Behavior on color { ColorAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }
                                  Behavior on scale { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }

                                  Text {
                                    id: cardBtnLbl
                                    anchors.centerIn: parent
                                    textFormat: Text.PlainText
                                    text: String(cardActBtn.modelData.label || cardActBtn.modelData.id || "Run")
                                    color: win.fg
                                    font.family: Style.font.family
                                    font.pixelSize: Style.font.caption - 1
                                    font.bold: true
                                  }

                                  MouseArea {
                                    id: cardActMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: if (hudService) hudService.triggerCustomAction(cardActBtn.modelData.id, cardActBtn.modelData.payload || {})
                                  }
                                }
                              }
                            }
                          }
                        }
                      }
                    }
                  }
                }
              }
            }
          }

          // Subtle Vertical Scrollbar Indicator for Transcript
          Rectangle {
            id: historyScrollThumb
            readonly property bool overflow: historyFlick.contentHeight > historyFlick.height + 2
            visible: overflow
            anchors.right: parent.right
            anchors.rightMargin: 4
            width: 3
            radius: 2
            y: overflow
              ? 8 + (historyFlick.contentY / Math.max(1, historyFlick.contentHeight - historyFlick.height)) * Math.max(0, historyFlick.height - height)
              : 8
            height: overflow
              ? Math.max(24, (historyFlick.height / Math.max(1, historyFlick.contentHeight)) * historyFlick.height)
              : 0
            color: Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, historyFlick.moving ? 0.72 : 0.36)
            Behavior on color { ColorAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
          }

          Text {
            visible: !hudService || !hudService.chatHistory || hudService.chatHistory.length === 0
            anchors.centerIn: parent
            width: parent.width - 24
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: "Click Talk or type a prompt below.\nConfigure any CLI agent with --agent-cmd."
            color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.45)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
        }

        // 5. Talk + Apple-style Dropdown Selects (Model / Voice / Speed) + Reset Row (wraps into 2 neat rows below 340px)
        GridLayout {
          Layout.fillWidth: true
          columns: win.ultraCompact ? 3 : 5
          columnSpacing: 4
          rowSpacing: 4

          Rectangle {
            id: talkActionBtn
            Layout.fillWidth: true
            Layout.minimumWidth: 52
            Layout.columnSpan: win.ultraCompact ? 2 : 1
            Layout.preferredHeight: win.ultraCompact ? 30 : 32
            height: win.ultraCompact ? 30 : 32
            clip: true
            radius: 9
            scale: talkMa.pressed ? 0.97 : 1.0
            color: win.isBusy
              ? Qt.rgba(win.errColor.r, win.errColor.g, win.errColor.b, talkMa.containsMouse ? 0.34 : 0.25)
              : Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, talkMa.containsMouse ? 0.34 : 0.25)
            border.width: 1
            border.color: win.isBusy ? win.errColor : win.activeRingColor

            Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }

            Rectangle {
              visible: win.curStatus === "listening"
              anchors.left: parent.left
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              width: parent.width * (hudService ? hudService.micLevel : 0)
              radius: 9
              color: Qt.rgba(win.listenColor.r, win.listenColor.g, win.listenColor.b, 0.35)
              Behavior on width { NumberAnimation { duration: Style.duration(75); easing.type: Easing.OutCubic } }
            }

            Text {
              anchors.centerIn: parent
              width: parent.width - 6
              horizontalAlignment: Text.AlignHCenter
              elide: Text.ElideRight
              textFormat: Text.PlainText
              text: {
                if (win.curStatus === "listening") return "Send"
                if (win.curStatus === "speaking" || win.curStatus === "thinking" || win.curStatus === "transcribing") return "Stop"
                return "Talk"
              }
              color: win.fg
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }

            MouseArea {
              id: talkMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: win.showTip(talkActionBtn, win.curStatus === "listening" ? "Send voice recording" : (win.isBusy ? "Stop current turn" : "Push-to-Talk"))
              onExited: win.hideTip(talkActionBtn)
              onClicked: {
                win.closeSelectMenu()
                if (!hudService) return
                if (win.curStatus === "listening") {
                  hudService.pttToggle()
                } else if (win.isBusy) {
                  hudService.stopAll()
                } else {
                  hudService.pttToggle()
                }
              }
            }
          }

          // In ultraCompact (<340px), Reset sits on Row 1 beside Talk/Stop
          Rectangle {
            id: resetBtnTop
            visible: win.ultraCompact
            Layout.preferredWidth: 32
            Layout.minimumWidth: 30
            Layout.preferredHeight: 30
            height: 30
            radius: 9
            scale: resetTopMa.pressed ? 0.94 : 1.0
            color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, resetTopMa.containsMouse ? 0.15 : 0.08)
            border.width: 1
            border.color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, resetTopMa.containsMouse ? 0.24 : 0.12)
            Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{F0450}"
              color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.82)
              font.family: Style.font.family
              font.pixelSize: 14
            }
            MouseArea {
              id: resetTopMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: win.showTip(resetBtnTop, "Reset conversation for this mode")
              onExited: win.hideTip(resetBtnTop)
              onClicked: {
                win.closeSelectMenu()
                if (hudService) hudService.resetChat()
              }
            }
          }

          // Apple-style Dropdown Select: AI Model
          Rectangle {
            id: modelSelectBtn
            readonly property bool isOpen: win.openSelectKind === "model"
            Layout.fillWidth: win.ultraCompact
            Layout.preferredWidth: win.compactCard ? 80 : 104
            Layout.minimumWidth: 68
            Layout.preferredHeight: win.ultraCompact ? 28 : 32
            height: win.ultraCompact ? 28 : 32
            radius: 9
            scale: modelMa.pressed ? 0.97 : 1.0
            color: isOpen
              ? Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.22)
              : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, modelMa.containsMouse ? 0.14 : 0.08)
            border.width: 1
            border.color: isOpen
              ? Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.72)
              : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, modelMa.containsMouse ? 0.24 : 0.12)

            Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: 8
              anchors.rightMargin: 7
              spacing: 4

              Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: hudService ? hudService.modelLabel() : "Default"
                color: modelSelectBtn.isOpen ? win.activeRingColor : win.fg
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: modelSelectBtn.isOpen
              }
              Text {
                textFormat: Text.PlainText
                text: "\u25BE"
                color: modelSelectBtn.isOpen ? win.activeRingColor : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.72)
                font.family: Style.font.family
                font.pixelSize: 11
                rotation: modelSelectBtn.isOpen ? 180 : 0
                Behavior on rotation { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }
              }
            }
            MouseArea {
              id: modelMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: win.showTip(modelSelectBtn, "Select AI model")
              onExited: win.hideTip(modelSelectBtn)
              onClicked: win.toggleSelectMenu("model", modelSelectBtn)
            }
          }

          // Apple-style Dropdown Select: TTS Voice
          Rectangle {
            id: voiceSelectBtn
            readonly property bool isOpen: win.openSelectKind === "voice"
            Layout.preferredWidth: win.ultraCompact ? 64 : (win.compactCard ? 58 : 68)
            Layout.minimumWidth: 50
            Layout.preferredHeight: win.ultraCompact ? 28 : 32
            height: win.ultraCompact ? 28 : 32
            radius: 9
            scale: voiceMa.pressed ? 0.97 : 1.0
            color: isOpen
              ? Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.22)
              : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, voiceMa.containsMouse ? 0.14 : 0.08)
            border.width: 1
            border.color: isOpen
              ? Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.72)
              : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, voiceMa.containsMouse ? 0.24 : 0.12)

            Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: 8
              anchors.rightMargin: 7
              spacing: 4

              Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: hudService ? hudService.voiceLabel().split(" ")[0] : "Ava"
                color: voiceSelectBtn.isOpen ? win.activeRingColor : win.fg
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: voiceSelectBtn.isOpen
              }
              Text {
                textFormat: Text.PlainText
                text: "\u25BE"
                color: voiceSelectBtn.isOpen ? win.activeRingColor : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.72)
                font.family: Style.font.family
                font.pixelSize: 11
                rotation: voiceSelectBtn.isOpen ? 180 : 0
                Behavior on rotation { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }
              }
            }
            MouseArea {
              id: voiceMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: win.showTip(voiceSelectBtn, "Select TTS voice")
              onExited: win.hideTip(voiceSelectBtn)
              onClicked: win.toggleSelectMenu("voice", voiceSelectBtn)
            }
          }

          // Apple-style Dropdown Select: Voice Speed (keeps scroll ±0.1x & right-click 1.0x)
          Rectangle {
            id: speedChip
            readonly property bool customSpeed: !!(hudService && Math.abs(hudService.voiceSpeed - 1.0) > 0.01)
            readonly property bool isOpen: win.openSelectKind === "speed"
            Layout.preferredWidth: win.ultraCompact ? 56 : (win.compactCard ? 50 : 56)
            Layout.minimumWidth: 46
            Layout.preferredHeight: win.ultraCompact ? 28 : 32
            height: win.ultraCompact ? 28 : 32
            radius: 9
            scale: speedArea.pressed ? 0.97 : 1.0
            color: (customSpeed || isOpen)
              ? Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, isOpen ? 0.26 : 0.20)
              : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, speedArea.containsMouse ? 0.14 : 0.08)
            border.width: 1
            border.color: (isOpen || speedArea.containsMouse || customSpeed)
              ? Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, isOpen ? 0.76 : (speedArea.containsMouse ? 0.65 : 0.42))
              : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.12)

            Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: 7
              anchors.rightMargin: 6
              spacing: 3

              Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: hudService ? hudService.speedLabel() : "1.0x"
                color: (speedChip.customSpeed || speedChip.isOpen) ? win.activeRingColor : win.fg
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: speedChip.customSpeed || speedChip.isOpen
              }
              Text {
                textFormat: Text.PlainText
                text: "\u25BE"
                color: (speedChip.customSpeed || speedChip.isOpen) ? win.activeRingColor : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.72)
                font.family: Style.font.family
                font.pixelSize: 11
                rotation: speedChip.isOpen ? 180 : 0
                Behavior on rotation { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }
              }
            }
            MouseArea {
              id: speedArea
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.LeftButton | Qt.RightButton
              cursorShape: Qt.PointingHandCursor
              onEntered: win.showTip(speedChip, "Select voice speed · scroll: \u00B10.1x · right-click: 1.0x")
              onExited: win.hideTip(speedChip)
              onClicked: function(mouse) {
                if (!hudService) return
                if (mouse.button === Qt.RightButton) {
                  win.closeSelectMenu()
                  hudService.setVoiceSpeed(1.0)
                } else {
                  win.toggleSelectMenu("speed", speedChip)
                }
              }
              onWheel: function(wheel) {
                if (!hudService) return
                var step = wheel.angleDelta.y > 0 ? 0.1 : -0.1
                hudService.adjustVoiceSpeed(step)
                wheel.accepted = true
              }
            }
          }

          Rectangle {
            id: resetBtn
            visible: !win.ultraCompact
            Layout.preferredWidth: win.compactCard ? 28 : 30
            Layout.minimumWidth: 26
            Layout.preferredHeight: 32
            height: 32
            radius: 9
            scale: resetMa.pressed ? 0.94 : 1.0
            color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, resetMa.containsMouse ? 0.15 : 0.08)
            border.width: 1
            border.color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, resetMa.containsMouse ? 0.24 : 0.12)
            Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{F0450}"
              color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.82)
              font.family: Style.font.family
              font.pixelSize: 14
            }
            MouseArea {
              id: resetMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: win.showTip(resetBtn, "Reset conversation for this mode")
              onExited: win.hideTip(resetBtn)
              onClicked: {
                win.closeSelectMenu()
                if (hudService) hudService.resetChat()
              }
            }
          }
        }

        // 6. Prompt Input Row
        Rectangle {
          Layout.fillWidth: true
          height: 36
          radius: 10
          color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.08)
          border.width: 1
          border.color: promptInput.activeFocus ? win.activeRingColor : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.14)
          Behavior on border.color { ColorAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic } }

          RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 6
            spacing: 5

            TextInput {
              id: promptInput
              Layout.fillWidth: true
              color: win.fg
              selectionColor: win.activeRingColor
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              clip: true

              Keys.onReturnPressed: {
                if (hudService && (text.trim().length > 0 || (hudService.attachments && hudService.attachments.length > 0))) {
                  hudService.sendPrompt(text)
                  text = ""
                }
              }

              Keys.onPressed: function(event) {
                if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_V) {
                  if (hudService) {
                    event.accepted = true
                    hudService.handleSmartPaste(promptInput)
                  }
                }
              }

              Text {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                visible: promptInput.text.length === 0
                textFormat: Text.PlainText
                text: strings.t("placeholder")
                color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.40)
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }
            }

            Rectangle {
              id: sendPromptBtn
              width: 26
              height: 26
              radius: 7
              scale: sendPromptMa.pressed ? 0.94 : 1.0
              color: Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, sendPromptMa.containsMouse ? 0.36 : 0.24)
              Behavior on color { ColorAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }
              Behavior on scale { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "\u{F048A}"
                color: win.activeRingColor
                font.family: Style.font.family
                font.pixelSize: 13
              }
              MouseArea {
                id: sendPromptMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: win.showTip(sendPromptBtn, "Send prompt (or press Enter)")
                onExited: win.hideTip(sendPromptBtn)
                onClicked: {
                  if (hudService && (promptInput.text.trim().length > 0 || (hudService.attachments && hudService.attachments.length > 0))) {
                    hudService.sendPrompt(promptInput.text)
                    promptInput.text = ""
                  }
                }
              }
            }
          }
        }
      }

      // Apple-style Floating Popover Menu for Model / Voice / Speed Selection
      Rectangle {
        id: hudSelectPopover
        readonly property bool isOpen: win.openSelectKind.length > 0
        readonly property var selectItems: {
          if (!hudService) return []
          if (win.openSelectKind === "model") {
            return (hudService.availableModels || []).map(function(m) {
              return { id: m.id, label: m.label || m.id, selected: hudService.hudModel === m.id }
            })
          }
          if (win.openSelectKind === "voice") {
            return (hudService.availableVoices || []).map(function(v) {
              return { id: v.id, label: v.label || v.id, selected: hudService.hudVoice === v.id }
            })
          }
          if (win.openSelectKind === "speed") {
            var sp = hudService.availableSpeeds || [0.75, 0.9, 1.0, 1.15, 1.3, 1.5, 1.75, 2.0]
            return sp.map(function(r) {
              var s = (Math.abs(Math.round(r * 10) - r * 10) < 0.001) ? r.toFixed(1) : r.toFixed(2)
              return { id: String(r), numVal: r, label: s + "x" + (Math.abs(r - 1.0) < 0.01 ? " (Normal)" : ""), selected: Math.abs(hudService.voiceSpeed - r) < 0.01 }
            })
          }
          return []
        }
        z: 950
        visible: opacity > 0.01
        opacity: isOpen ? 1.0 : 0.0
        scale: isOpen ? 1.0 : 0.96
        transformOrigin: Item.Bottom
        width: win.openSelectKind === "speed" ? 142 : 186
        height: Math.min(232, selectMenuCol.implicitHeight + 12)
        x: Math.max(10, Math.min(hudCard.width - width - 10, win.selectAnchorX - width / 2))
        y: isOpen ? Math.max(12, win.selectAnchorY - height - 8) : Math.max(12, win.selectAnchorY - height - 2)
        radius: 10
        color: Qt.rgba(win.bg.r, win.bg.g, win.bg.b, 0.98)
        border.width: 1
        border.color: Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.58)
        clip: true

        Behavior on opacity { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }

        Flickable {
          anchors.fill: parent
          anchors.margins: 6
          clip: true
          contentWidth: width
          contentHeight: selectMenuCol.implicitHeight
          boundsBehavior: Flickable.StopAtBounds

          ColumnLayout {
            id: selectMenuCol
            width: parent.width
            spacing: 2

            Repeater {
              model: hudSelectPopover.selectItems

              Rectangle {
                id: selRow
                required property var modelData
                Layout.fillWidth: true
                height: 28
                radius: 6
                color: modelData.selected
                  ? Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.22)
                  : (selRowMa.containsMouse ? Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.11) : "transparent")
                Behavior on color { ColorAnimation { duration: Style.duration(100); easing.type: Easing.OutCubic } }

                RowLayout {
                  anchors.fill: parent
                  anchors.leftMargin: 9
                  anchors.rightMargin: 9
                  spacing: 6

                  Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: String(selRow.modelData.label || "")
                    color: selRow.modelData.selected ? win.activeRingColor : win.fg
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.bold: Boolean(selRow.modelData.selected)
                  }

                  Text {
                    visible: Boolean(selRow.modelData.selected)
                    textFormat: Text.PlainText
                    text: "\u2713"
                    color: win.activeRingColor
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }

                MouseArea {
                  id: selRowMa
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    if (hudService) {
                      if (win.openSelectKind === "model") hudService.setModel(selRow.modelData.id)
                      else if (win.openSelectKind === "voice") hudService.setVoice(selRow.modelData.id)
                      else if (win.openSelectKind === "speed") hudService.setVoiceSpeed(selRow.modelData.numVal)
                    }
                    win.closeSelectMenu()
                  }
                }
              }
            }
          }
        }
      }

      // Inline Floating Tooltip Pill (auto-clamped inside hudCard, no width self-reference loop)
      Rectangle {
        id: hudTooltip
        z: 999
        visible: opacity > 0.01
        opacity: win.tipVisible ? 1.0 : 0.0
        readonly property real maxTipW: Math.max(80, hudCard.width - 16)
        width: Math.min(maxTipW, tipMeasure.implicitWidth + 16)
        height: tipLabel.implicitHeight + 10
        x: Math.max(8, Math.min(hudCard.width - width - 8, win.tipAnchorX - width / 2))
        y: (win.tipAnchorY - height - 6 >= 8)
          ? (win.tipAnchorY - height - 6)
          : Math.min(hudCard.height - height - 8, win.tipAnchorY + win.tipAnchorH + 6)
        radius: 7
        color: Qt.rgba(win.bg.r, win.bg.g, win.bg.b, 0.96)
        border.width: 1
        border.color: Qt.rgba(win.activeRingColor.r, win.activeRingColor.g, win.activeRingColor.b, 0.55)

        Behavior on opacity { NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }

        Text {
          id: tipMeasure
          visible: false
          textFormat: Text.PlainText
          text: win.tipText
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        Text {
          id: tipLabel
          anchors.fill: parent
          anchors.leftMargin: 8
          anchors.rightMargin: 8
          anchors.topMargin: 5
          anchors.bottomMargin: 5
          wrapMode: Text.WordWrap
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: win.tipText
          color: win.fg
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }
    }
  }
}
