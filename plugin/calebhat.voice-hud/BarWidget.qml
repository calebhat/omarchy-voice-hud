import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "calebhat.voice-hud"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string home: Quickshell.env("HOME")
  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || (home + "/.local/state")
  readonly property string activeFilePath: stateHome + "/omarchy-voice-hud/active.json"

  property bool hudRunning: false
  property string hudStatus: "idle"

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
        var d = JSON.parse(text())
        root.hudRunning = (d && d.active === true)
        root.hudStatus = (d && typeof d.status === "string" && d.status.length > 0) ? d.status : (root.hudRunning ? "idle" : "off")
      } catch (e) {
        root.hudRunning = false
        root.hudStatus = "off"
      }
    }
    onLoadFailed: {
      root.hudRunning = false
      root.hudStatus = "off"
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\u{F036C}"
    active: root.hudRunning
    tooltipText: root.hudRunning
      ? (strings.t("barTooltipOn") + (root.hudStatus && root.hudStatus !== "idle" && root.hudStatus !== "off" ? (" (" + root.hudStatus + ")") : ""))
      : strings.t("barTooltipOff")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.bar.run("omarchy-shell -q calebhat.voice-hud toggleExpanded")
      } else {
        root.bar.run("omarchy-shell -q calebhat.voice-hud toggleHud")
      }
    }
  }
}
