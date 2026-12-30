import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.Commons as Commons

Item {
  id: service

  property var shell: null
  property var settings: ({})
  property var manifest: null
  property string moduleName: "calebhat.voice-hud"

  readonly property string baseUrl: {
    if (settings && settings.daemonUrl && String(settings.daemonUrl).trim().length > 0) {
      return String(settings.daemonUrl).trim().replace(/\/+$/, "")
    }
    var envUrl = Quickshell.env("VOICE_HUD_URL")
    return (envUrl && envUrl.trim().length > 0) ? envUrl.trim().replace(/\/+$/, "") : "http://127.0.0.1:58520"
  }
  readonly property string systemdService: {
    if (settings && settings.systemdService) return String(settings.systemdService)
    var envSvc = Quickshell.env("VOICE_HUD_SERVICE")
    return (envSvc && envSvc.trim().length > 0) ? envSvc.trim() : "voice-hud-daemon.service"
  }
  readonly property string home: Quickshell.env("HOME")
  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || (home + "/.local/state")
  readonly property string uiStatePath: stateHome + "/omarchy-voice-hud/ui.json"
  readonly property string activeStatePath: stateHome + "/omarchy-voice-hud/active.json"
  readonly property string zenFilePath: stateHome + "/omarchy/zen-focus"

  // Click-to-start lifecycle (off by default unless daemon is already running)
  property bool hudActive: false
  property bool overlayVisible: false
  property bool expanded: false
  property real posX: -1
  property real posY: -1

  // Optional ultrawide Zen Focus siderail docking
  property bool zenActive: false
  property string zenPreset: "editorial"
  property int zenPad: 0
  property int zenPadRight: 0
  property bool zenDockEnabled: true
  property string zenSide: "right" // "right" | "left"
  property bool activeWorkspaceFullscreen: false
  property int activeWorkspaceId: -1

  // Track left Now Playing card height when Zen Focus is active so rails do not overlap
  readonly property var activeMprisPlayer: {
    var list = Mpris.players ? Mpris.players.values : []
    if (!list || list.length === 0) return null
    for (var i = 0; i < list.length; i++) {
      if (list[i] && list[i].isPlaying && String(list[i].trackTitle || "").trim().length > 0) return list[i]
    }
    for (var j = 0; j < list.length; j++) {
      if (list[j] && String(list[j].trackTitle || "").trim().length > 0) return list[j]
    }
    return null
  }
  readonly property bool deskHudHasTrack: Boolean(activeMprisPlayer && String(activeMprisPlayer.trackTitle || "").trim().length > 0)
  readonly property bool deskHudHasArt: {
    if (!deskHudHasTrack || !activeMprisPlayer || !activeMprisPlayer.trackArtUrl) return false
    var u = String(activeMprisPlayer.trackArtUrl).trim()
    return u.indexOf("file://") === 0 || u.indexOf("https://") === 0
  }
  readonly property bool deskHudHasAlbum: Boolean(deskHudHasTrack && activeMprisPlayer && String(activeMprisPlayer.trackAlbum || "").trim().length > 0)
  readonly property bool deskHudLongTitle: Boolean(deskHudHasTrack && activeMprisPlayer && String(activeMprisPlayer.trackTitle || "").trim().length > 22)
  readonly property int leftZenTopY: {
    if (!deskHudHasTrack || !deskHudHasArt) return 444
    return 640 + (deskHudHasAlbum ? 20 : 0) + (deskHudLongTitle ? 24 : 0)
  }

  // Optional visual state preview override ("", "idle", "listening", "thinking", "speaking")
  property string previewState: ""

  // Live daemon state
  property bool daemonConnected: false
  property string hudStatus: "idle"
  property string hudMode: "assistant"
  property string hudModel: "default"
  property string hudVoice: "en-US-AvaNeural"
  property real voiceSpeed: 1.0
  property bool handsFree: false
  property bool muted: false
  property real micLevel: 0.0
  property bool ghostCursorEnabled: true
  property var ghostCursor: null
  property var customActions: []
  property string busyActionId: ""
  property string activeWorkflowLabel: ""
  property var activityState: ({})
  property var attachments: []
  property string lastTranscript: ""
  property string lastReply: ""
  property string lastError: ""
  property var chatHistory: []
  property string _lastHistoryJson: ""

  property var availableModes: [
    { id: "assistant", label: "Assistant" },
    { id: "code", label: "Code" }
  ]
  property var availableModels: [
    { id: "default", label: "Default" }
  ]
  property var availableVoices: [
    { id: "en-US-AvaNeural", label: "Ava (US)" },
    { id: "en-US-AndrewNeural", label: "Andrew (US)" },
    { id: "en-GB-SoniaNeural", label: "Sonia (UK)" },
    { id: "en-GB-RyanNeural", label: "Ryan (UK)" }
  ]
  property var availableSpeeds: [0.75, 0.9, 1.0, 1.15, 1.3, 1.5, 1.75, 2.0]

  readonly property string ssePythonScript: "import sys, urllib.request\nurl = sys.argv[1]\nreq = urllib.request.Request(url, headers={'Accept': 'text/event-stream', 'Cache-Control': 'no-cache'})\nwith urllib.request.urlopen(req, timeout=None) as resp:\n  while True:\n    raw = resp.readline()\n    if not raw:\n      break\n    line = raw.decode('utf-8', errors='replace').strip()\n    if line.startswith('data: '):\n      sys.stdout.write(line[6:] + '\\n')\n      sys.stdout.flush()\n"

  function parseZenFile(raw) {
    var s = String(raw || "").trim()
    if (!s) {
      zenActive = false
      zenPad = 0
      zenPadRight = 0
      return
    }
    var parts = s.split(":")
    var preset = parts[0] || "editorial"
    var pad = parseInt(parts[1] || "0", 10)
    var padR = parts.length >= 3 ? parseInt(parts[2] || "0", 10) : pad
    if (isFinite(pad) && pad > 0) {
      zenPreset = preset
      zenPad = pad
      zenPadRight = (isFinite(padR) && padR > 0) ? padR : pad
      zenActive = true
    } else {
      zenActive = false
      zenPad = 0
      zenPadRight = 0
    }
  }

  function writeActiveFlag(flag) {
    activeFlagProc.command = [
      "python3", "-c",
      "import json,os,sys; p=sys.argv[1]; os.makedirs(os.path.dirname(p), exist_ok=True); tmp=p+'.tmp'; open(tmp,'w').write(json.dumps({'active': sys.argv[2]=='1'})); os.replace(tmp,p)",
      service.activeStatePath,
      flag ? "1" : "0"
    ]
    activeFlagProc.running = true
  }

  function startHud() {
    if (hudActive) {
      overlayVisible = true
      if (!sseProc.running) sseProc.running = true
      fetchState()
      return
    }
    hudActive = true
    overlayVisible = true
    lastError = ""
    writeActiveFlag(true)
    daemonControlProc.command = ["systemctl", "--user", "start", service.systemdService]
    daemonControlProc.running = true
    bootConnectTimer.restart()
  }

  function stopHud() {
    if (daemonConnected) {
      apiPost("/api/stop", {})
    }
    bootConnectTimer.stop()
    reconnectTimer.stop()
    hudActive = false
    overlayVisible = false
    expanded = false
    daemonConnected = false
    hudStatus = "idle"
    handsFree = false
    micLevel = 0.0
    if (sseProc.running) sseProc.running = false
    writeActiveFlag(false)
    daemonControlProc.command = ["systemctl", "--user", "stop", service.systemdService]
    daemonControlProc.running = true
  }

  function toggleHud() {
    if (hudActive) {
      stopHud()
    } else {
      startHud()
    }
  }

  function toggleZenDock() {
    zenDockEnabled = !zenDockEnabled
    saveUiPrefs()
  }

  function flipZenSide() {
    zenSide = (zenSide === "right") ? "left" : "right"
    saveUiPrefs()
  }

  function sanitizeCustomActions(rawList) {
    if (!Array.isArray(rawList)) return []
    var clean = []
    var maxItems = Math.min(24, rawList.length)
    for (var i = 0; i < maxItems; i++) {
      var a = rawList[i]
      if (!a || typeof a !== "object") continue
      var aid = String(a.id || "").trim().slice(0, 64)
      if (!aid) continue
      clean.push({
        id: aid,
        label: String(a.label || aid).slice(0, 36),
        icon: String(a.icon || "").slice(0, 8),
        description: String(a.description || a.tip || "").slice(0, 160),
        accent: String(a.accent || "").slice(0, 16),
        group: String(a.group || "actions").slice(0, 24),
        active: Boolean(a.active)
      })
    }
    return clean
  }

  function applySnapshot(rawJson) {
    if (!rawJson || rawJson.length > 262144) return
    try {
      var d = JSON.parse(rawJson)
      daemonConnected = true
      if (typeof d.status === "string") hudStatus = d.status
      if (typeof d.mode === "string" && d.mode) hudMode = d.mode
      if (typeof d.model === "string" && d.model) hudModel = d.model
      if (typeof d.voice === "string" && d.voice) hudVoice = d.voice
      if (typeof d.voiceSpeed === "number" && isFinite(d.voiceSpeed)) voiceSpeed = d.voiceSpeed
      if (typeof d.handsFree === "boolean") handsFree = d.handsFree
      if (typeof d.muted === "boolean") muted = d.muted
      if (typeof d.level === "number") micLevel = Math.max(0, Math.min(1, d.level))
      if (typeof d.ghostCursorEnabled === "boolean") ghostCursorEnabled = d.ghostCursorEnabled
      if (d.ghostCursor !== undefined) ghostCursor = d.ghostCursor
      if (Array.isArray(d.customActions)) customActions = sanitizeCustomActions(d.customActions)
      if (typeof d.activeWorkflowLabel === "string") activeWorkflowLabel = d.activeWorkflowLabel.slice(0, 80)
      if (d.activity !== undefined) activityState = (d.activity && typeof d.activity === "object") ? d.activity : ({})
      if (Array.isArray(d.attachments)) attachments = d.attachments
      if (typeof d.lastTranscript === "string") lastTranscript = d.lastTranscript
      if (typeof d.lastReply === "string") lastReply = d.lastReply
      if (typeof d.lastError === "string") lastError = d.lastError
      if (Array.isArray(d.history)) {
        var hJson = JSON.stringify(d.history)
        if (hJson !== _lastHistoryJson) {
          _lastHistoryJson = hJson
          chatHistory = d.history
        }
      }
      if (Array.isArray(d.modes) && d.modes.length > 0) availableModes = d.modes
      if (Array.isArray(d.models) && d.models.length > 0) availableModels = d.models
      if (Array.isArray(d.voices) && d.voices.length > 0) availableVoices = d.voices
      if (Array.isArray(d.speeds) && d.speeds.length > 0) availableSpeeds = d.speeds
    } catch (e) {
      console.warn("[voice-hud] applySnapshot error:", e)
    }
  }

  function fetchState() {
    if (!hudActive) return
    var xhr = new XMLHttpRequest()
    xhr.open("GET", service.baseUrl + "/api/status")
    xhr.onreadystatechange = function() {
      if (xhr.readyState === XMLHttpRequest.DONE) {
        if (xhr.status === 200 && xhr.responseText) {
          service.applySnapshot(xhr.responseText)
        } else if (xhr.status === 0) {
          service.daemonConnected = false
        }
      }
    }
    xhr.send()
  }

  function apiPost(path, payload, onResult) {
    var xhr = new XMLHttpRequest()
    xhr.open("POST", service.baseUrl + path)
    xhr.setRequestHeader("Content-Type", "application/json")
    xhr.onreadystatechange = function() {
      if (xhr.readyState === XMLHttpRequest.DONE) {
        if (xhr.status === 0) {
          service.daemonConnected = false
          if (typeof onResult === "function") onResult(null, 0)
        } else if (typeof onResult === "function") {
          var parsed = null
          if (xhr.responseText && xhr.responseText.length <= 262144) {
            try { parsed = JSON.parse(xhr.responseText) } catch (e) { parsed = null }
          }
          onResult(parsed, xhr.status)
        }
      }
    }
    xhr.send(payload ? JSON.stringify(payload) : "{}")
  }

  function pttToggle() {
    if (!hudActive) return
    if (!overlayVisible) overlayVisible = true
    apiPost("/api/ptt/toggle", {})
  }

  function pttStart() {
    if (!hudActive) return
    if (!overlayVisible) overlayVisible = true
    apiPost("/api/ptt/start", {})
  }

  function pttStop() {
    if (!hudActive) return
    apiPost("/api/ptt/stop", {})
  }

  function stopAll() {
    if (!hudActive) return
    apiPost("/api/stop", {})
  }

  function toggleHandsFree() {
    if (!hudActive) return
    apiPost("/api/handsfree", { enabled: !handsFree })
  }

  function toggleMute() {
    if (!hudActive) return
    apiPost("/api/mute", { muted: !muted })
  }

  function toggleGhostCursor() {
    if (!hudActive) return
    ghostCursorEnabled = !ghostCursorEnabled
    apiPost("/api/ghost-cursor/toggle", { enabled: ghostCursorEnabled })
  }

  function triggerCustomAction(actionId, payload) {
    if (!hudActive) return
    var aid = String(actionId || "").trim()
    if (!aid) return
    busyActionId = aid
    apiPost("/api/action", { id: aid, payload: payload || ({}) }, function() {
      if (service.busyActionId === aid) service.busyActionId = ""
    })
  }

  function setMode(m) {
    if (!hudActive) return
    var next = String(m || "").trim()
    if (next) apiPost("/api/mode", { mode: next })
  }

  function toggleMode() {
    if (!hudActive || !availableModes || availableModes.length === 0) return
    var idx = 0
    for (var i = 0; i < availableModes.length; i++) {
      if (availableModes[i].id === hudMode) {
        idx = (i + 1) % availableModes.length
        break
      }
    }
    setMode(availableModes[idx].id)
  }

  function setModel(modelId) {
    if (!hudActive) return
    var next = String(modelId || "").trim()
    if (!next) return
    hudModel = next
    apiPost("/api/model", { model: next })
  }

  function cycleModel() {
    if (!hudActive || !availableModels || availableModels.length === 0) return
    var idx = 0
    for (var i = 0; i < availableModels.length; i++) {
      if (availableModels[i].id === hudModel) {
        idx = (i + 1) % availableModels.length
        break
      }
    }
    setModel(availableModels[idx].id)
  }

  function setVoice(voiceId) {
    if (!hudActive) return
    var next = String(voiceId || "").trim()
    if (!next) return
    hudVoice = next
    apiPost("/api/voice", { voice: next })
  }

  function cycleVoice() {
    if (!hudActive || !availableVoices || availableVoices.length === 0) return
    var idx = 0
    for (var i = 0; i < availableVoices.length; i++) {
      if (availableVoices[i].id === hudVoice) {
        idx = (i + 1) % availableVoices.length
        break
      }
    }
    setVoice(availableVoices[idx].id)
  }

  function setVoiceSpeed(rate) {
    if (!hudActive) return
    var v = Number(rate)
    if (!isFinite(v)) return
    v = Math.round(Math.max(0.5, Math.min(2.5, v)) * 100) / 100
    voiceSpeed = v
    apiPost("/api/speed", { speed: v })
  }

  function adjustVoiceSpeed(delta) {
    if (!hudActive) return
    var d = Number(delta)
    if (!isFinite(d)) return
    setVoiceSpeed(voiceSpeed + d)
  }

  function cycleVoiceSpeed() {
    if (!hudActive) return
    var presets = (availableSpeeds && availableSpeeds.length > 0)
      ? availableSpeeds
      : [0.75, 0.9, 1.0, 1.15, 1.3, 1.5, 1.75, 2.0]
    var nextVal = presets[0]
    for (var i = 0; i < presets.length; i++) {
      if (presets[i] > voiceSpeed + 0.005) {
        nextVal = presets[i]
        break
      }
    }
    setVoiceSpeed(nextVal)
  }

  function resetChat() {
    if (!hudActive) return
    apiPost("/api/reset", {})
  }

  function sendPrompt(text) {
    if (!hudActive) return
    var clean = String(text || "").trim()
    if (!clean && (!attachments || attachments.length === 0)) return
    apiPost("/api/prompt", { text: clean, mode: hudMode })
  }

  function captureScreenshot(mode) {
    if (!hudActive) return
    apiPost("/api/screenshot", { mode: mode || "clipboard" })
  }

  function copyText(rawText) {
    var s = String(rawText || "").trim()
    if (!s) return false
    Quickshell.execDetached(["wl-copy", "--", s])
    return true
  }

  function formatConversationText() {
    var list = chatHistory || []
    var parts = []
    for (var i = 0; i < list.length; i++) {
      var m = list[i]
      if (!m) continue
      var role = (m.role === "user") ? "You" : "Agent"
      var body = String(m.text || "").trim()
      if (!body) continue
      parts.push(role + ":\n" + body)
    }
    return parts.join("\n\n")
  }

  function copyConversation() {
    return copyText(formatConversationText())
  }

  function clearAttachment(shotId) {
    if (!hudActive) return
    apiPost("/api/attachments/clear", shotId ? { id: shotId } : {})
  }

  property var _pendingPasteInput: null

  function handleSmartPaste(inputItem) {
    if (!hudActive) return
    _pendingPasteInput = inputItem
    if (clipCheckProc.running) clipCheckProc.running = false
    clipCheckProc.hasImage = false
    clipCheckProc.running = true
  }

  function modeLabel() {
    for (var i = 0; i < availableModes.length; i++) {
      if (availableModes[i].id === hudMode) return availableModes[i].label
    }
    return hudMode
  }

  function modelLabel() {
    for (var i = 0; i < availableModels.length; i++) {
      if (availableModels[i].id === hudModel) return availableModels[i].label
    }
    return hudModel
  }

  function voiceLabel() {
    for (var i = 0; i < availableVoices.length; i++) {
      if (availableVoices[i].id === hudVoice) return availableVoices[i].label
    }
    return hudVoice
  }

  function speedLabel() {
    var v = Math.round(voiceSpeed * 100) / 100
    var s = (Math.abs(Math.round(v * 10) - v * 10) < 0.001) ? v.toFixed(1) : v.toFixed(2)
    return s + "x"
  }

  function toggleExpanded() {
    if (!hudActive) {
      startHud()
      expanded = true
      return
    }
    if (!overlayVisible) overlayVisible = true
    expanded = !expanded
    if (expanded) fetchState()
  }

  function savePosition(nx, ny) {
    posX = Math.round(nx)
    posY = Math.round(ny)
    saveUiPrefs()
  }

  function saveUiPrefs() {
    var payload = JSON.stringify({
      posX: service.posX,
      posY: service.posY,
      zenDockEnabled: service.zenDockEnabled,
      zenSide: service.zenSide
    })
    saveProc.command = [
      "python3", "-c",
      "import os,sys; p=sys.argv[1]; os.makedirs(os.path.dirname(p), exist_ok=True); open(p,'w').write(sys.argv[2])",
      service.uiStatePath,
      payload
    ]
    saveProc.running = true
  }

  FileView {
    path: service.zenFilePath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: service.parseZenFile(text())
    onLoadFailed: service.parseZenFile("")
  }

  function refreshFullscreenState() {
    if (fsCheckProc.running) {
      fsCheckDebounce.restart()
      return
    }
    fsCheckProc._buf = ""
    fsCheckProc.running = true
  }

  Timer {
    id: fsCheckDebounce
    interval: 80
    repeat: false
    onTriggered: service.refreshFullscreenState()
  }

  Process {
    id: fsCheckProc
    property string _buf: ""
    running: true
    command: ["hyprctl", "activeworkspace", "-j"]
    stdout: SplitParser {
      onRead: function(line) {
        fsCheckProc._buf += line + "\n"
      }
    }
    onExited: function(exitCode) {
      if (exitCode === 0 && fsCheckProc._buf.length > 0) {
        try {
          var ws = JSON.parse(fsCheckProc._buf)
          service.activeWorkspaceFullscreen = Boolean(ws && ws.hasfullscreen)
          service.activeWorkspaceId = (ws && ws.id !== undefined) ? Number(ws.id) : -1
        } catch (e) {}
      }
      fsCheckProc._buf = ""
    }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "workspacev2") {
        var parts = String(event.data || "").split(",")
        var wid = parseInt(parts[0], 10)
        if (isFinite(wid) && wid > 0) service.activeWorkspaceId = wid
      }
      if (name === "fullscreen" || name === "workspace" || name === "workspacev2" || name === "focusedmon" || name === "openwindow" || name === "closewindow" || name === "movewindowv2") {
        fsCheckDebounce.restart()
      }
    }
  }

  Process {
    id: loadUiProc
    running: true
    command: [
      "python3", "-c",
      "import os,sys; p=sys.argv[1]; print(open(p).read() if os.path.exists(p) else '{}')",
      service.uiStatePath
    ]
    stdout: SplitParser {
      onRead: function(line) {
        if (!line || line.length > 4096) return
        try {
          var d = JSON.parse(line)
          if (typeof d.posX === "number") service.posX = d.posX
          if (typeof d.posY === "number") service.posY = d.posY
          if (typeof d.zenDockEnabled === "boolean") service.zenDockEnabled = d.zenDockEnabled
          if (d.zenSide === "left" || d.zenSide === "right") service.zenSide = d.zenSide
        } catch (e) {}
      }
    }
  }

  // Probe daemon health on startup (works with systemd OR manually launched daemon)
  Process {
    id: startupProbeProc
    running: true
    command: [
      "python3", "-c",
      "import sys, urllib.request; urllib.request.urlopen(sys.argv[1] + '/api/health', timeout=1.5)",
      service.baseUrl
    ]
    onExited: function(exitCode) {
      if (exitCode === 0) {
        service.hudActive = true
        service.overlayVisible = true
        service.writeActiveFlag(true)
        sseProc.running = true
        service.fetchState()
      } else {
        service.hudActive = false
        service.overlayVisible = false
        service.writeActiveFlag(false)
      }
    }
  }

  Process { id: activeFlagProc; running: false }
  Process { id: daemonControlProc; running: false }
  Process { id: saveProc; running: false }

  Process {
    id: clipCheckProc
    running: false
    property bool hasImage: false
    command: ["wl-paste", "--list-types"]
    stdout: SplitParser {
      onRead: function(line) {
        var t = String(line || "").trim()
        if (t === "image/png" || t === "image/jpeg" || t === "image/webp" || t === "image/bmp") {
          clipCheckProc.hasImage = true
        }
      }
    }
    onExited: function() {
      if (clipCheckProc.hasImage) {
        service.captureScreenshot("clipboard")
      } else if (service._pendingPasteInput) {
        service._pendingPasteInput.paste()
      }
      service._pendingPasteInput = null
    }
  }

  Process {
    id: sseProc
    running: false
    command: ["python3", "-u", "-c", service.ssePythonScript, service.baseUrl + "/api/events"]
    stdout: SplitParser {
      onRead: function(line) {
        if (line && line.charAt(0) === "{") {
          service.applySnapshot(line)
        }
      }
    }
    onExited: function() {
      service.daemonConnected = false
      if (service.hudActive) reconnectTimer.restart()
    }
  }

  Timer {
    id: bootConnectTimer
    interval: 450
    repeat: false
    onTriggered: {
      if (!service.hudActive) return
      if (!sseProc.running) sseProc.running = true
      service.fetchState()
    }
  }

  Timer {
    id: reconnectTimer
    interval: 1500
    repeat: false
    onTriggered: {
      if (service.hudActive && !sseProc.running) sseProc.running = true
    }
  }

  IpcHandler {
    target: "calebhat.voice-hud"

    function startHud(): string {
      service.startHud()
      return "started"
    }

    function stopHud(): string {
      service.stopHud()
      return "stopped"
    }

    function toggleHud(): string {
      service.toggleHud()
      return service.hudActive ? "started" : "stopped"
    }

    function toggleExpanded(): string {
      service.toggleExpanded()
      return service.expanded ? "expanded" : "collapsed"
    }

    function pttToggle(): string {
      service.pttToggle()
      return service.hudStatus
    }

    function pttStart(): string {
      service.pttStart()
      return service.hudStatus
    }

    function pttStop(): string {
      service.pttStop()
      return service.hudStatus
    }

    function stopAll(): string {
      service.stopAll()
      return "idle"
    }

    function toggleHandsFree(): string {
      service.toggleHandsFree()
      return service.handsFree ? "off" : "on"
    }

    function toggleMute(): string {
      service.toggleMute()
      return service.muted ? "unmuted" : "muted"
    }

    function toggleMode(): string {
      service.toggleMode()
      return service.hudMode
    }

    function toggleGhostCursor(): string {
      service.toggleGhostCursor()
      return service.ghostCursorEnabled ? "enabled" : "disabled"
    }

    function triggerAction(actionId: string): string {
      service.triggerCustomAction(actionId, {})
      return String(actionId || "")
    }

    function toggleZenDock(): string {
      service.toggleZenDock()
      return service.zenDockEnabled ? "docked" : "floating"
    }

    function flipZenSide(): string {
      service.flipZenSide()
      return service.zenSide
    }

    function previewStatus(s: string): string {
      service.previewState = String(s || "")
      return service.previewState || "live"
    }

    function status(): string {
      return JSON.stringify({
        active: service.hudActive,
        connected: service.daemonConnected,
        status: service.hudStatus,
        mode: service.hudMode,
        model: service.hudModel,
        voice: service.hudVoice,
        voiceSpeed: service.voiceSpeed,
        handsFree: service.handsFree,
        muted: service.muted,
        ghostCursorEnabled: service.ghostCursorEnabled,
        customActionsCount: service.customActions ? service.customActions.length : 0,
        overlayVisible: service.overlayVisible,
        expanded: service.expanded,
        zenActive: service.zenActive,
        zenDockEnabled: service.zenDockEnabled,
        zenSide: service.zenSide,
        historyLen: service.chatHistory ? service.chatHistory.length : 0
      })
    }
  }

  Variants {
    model: Quickshell.screens

    Item {
      required property var modelData
      VoiceOverlay {
        screen: modelData
        hudService: service
      }
      VoiceCoreWindow {
        screen: modelData
        hudService: service
      }
      GhostCursor {
        screen: modelData
        hudService: service
      }
    }
  }
}
