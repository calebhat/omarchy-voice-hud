# Omarchy Voice HUD

A floating Wayland voice assistant HUD, audio-reactive animated orb, pluggable action deck, and click-through **Ghost Cursor** overlay for [Omarchy](https://omarchy.org) / Quickshell + Hyprland — backed by a zero-dependency Python 3.10+ HTTP + SSE reference daemon.

Plug in **Claude Code**, **Gemini CLI**, **Codex**, **Ollama**, or any local CLI script without locking into a single AI vendor.

## Features

- **Floating Draggable Corner Orb & Expandable HUD (`VoiceOverlay.qml`)**: Click-through Wayland layer-shell overlay (`WlrLayer.Overlay`) with a tight input mask so clicks pass straight through everywhere outside the orb and panel. Remembers your preferred drag coordinates across restarts and fades cleanly during fullscreen sessions.
- **Audio-Reactive Kinetic Core (`VoiceCoreCanvas.qml` / `VoiceCoreWindow.qml`)**: Procedural 2D Canvas kinetic iris & gear mechanism that responds in real time to microphone levels and agent state (`idle`, `listening`, `transcribing`, `thinking`, `speaking`, `error`). Optional ultrawide Zen Focus siderail docking.
- **Click-Through Ghost Cursor (`GhostCursor.qml`)**: A 100% click-through Wayland layer-shell overlay (`mask: Region {}`) that renders an animated pointer ring + callout tag or spotlight highlight box anywhere on screen while an AI agent works — without ever stealing your real mouse or keyboard focus.
- **JSON-Driven Custom Controls Deck (`ControlsDeck.qml`)**: Built-in Push-to-Talk, Hands-Free VAD, Mute, Stop/Cancel, Mode Switcher, and Ghost Cursor toggle, plus dynamically loaded custom action buttons from the daemon so you can wire any IDE, DAW, browser, or desktop automation workflow.
- **Pure-Stdlib Python Reference Daemon (`daemon/voice_hud_daemon.py`)**: Lightweight `asyncio` HTTP/1.1 + Server-Sent Events server with zero third-party runtime dependencies.

## Architecture

```
┌─────────────────────────────────────────────────────────────────────────┐
│  Omarchy / Quickshell Plugin (plugin/calebhat.voice-hud)                │
│  ├─ BarWidget.qml        Top bar mic pill (start/stop & expand HUD)     │
│  ├─ Service.qml          HTTP + SSE client, Hyprland IPC, state prefs   │
│  ├─ VoiceOverlay.qml     Draggable orb + expandable chat & cards panel  │
│  ├─ VoiceCoreWindow.qml  Optional Zen Focus siderail kinetic core       │
│  ├─ ControlsDeck.qml     Voice controls + JSON-driven custom actions    │
│  └─ GhostCursor.qml      100% click-through pointer & spotlight overlay │
└───────────────────────────────▲───────────────────────┬─────────────────┘
                                │ SSE /api/events       │ POST /api/*
┌───────────────────────────────┴───────────────────────▼─────────────────┐
│  voice-hud-daemon (127.0.0.1:58520, pure Python stdlib asyncio)         │
│  ├─ Agent Runner (--agent-cmd): Claude Code / Gemini / Codex / Ollama   │
│  ├─ Audio Hooks (optional): parecord + --stt-cmd | edge-tts + mpv       │
│  └─ Ghost Cursor & Custom Action Dispatcher                             │
└─────────────────────────────────────────────────────────────────────────┘
```

## Quick Start

### 1. Install the Omarchy Plugin

```bash
./scripts/install-plugin.sh
omarchy plugin enable calebhat.voice-hud
```

To point the plugin at a non-default daemon URL, export `VOICE_HUD_URL` (defaults to `http://127.0.0.1:58520`) or set `daemonUrl` in your plugin settings.

### 2. Install & Run the Reference Daemon

```bash
pip install --user -e .
voice-hud-daemon --agent-cmd 'claude -p {prompt}'
```

You can also run it directly from source with zero installation:

```bash
python3 daemon/voice_hud_daemon.py --agent-cmd 'ollama run llama3.2'
```

### 3. Optional `systemd` User Service

```bash
mkdir -p ~/.config/systemd/user
cp systemd/voice-hud-daemon.service.example ~/.config/systemd/user/voice-hud-daemon.service
# Edit VOICE_HUD_AGENT_CMD inside the service file to pick your agent
systemctl --user daemon-reload
systemctl --user enable --now voice-hud-daemon.service
```

## Plugging In Any CLI Agent

The `--agent-cmd` flag executes your command directly via `exec` (never `shell=True`).

- If `{prompt}` appears in the template, `{prompt}`, `{mode}`, and `{model}` are substituted directly into the command arguments.
- If `{prompt}` is omitted, the prompt is piped to `stdin` and `VOICE_HUD_PROMPT`, `VOICE_HUD_MODE`, and `VOICE_HUD_MODEL` are exported as environment variables.

| Backend | Example `--agent-cmd` |
| --- | --- |
| **Claude Code** | `voice-hud-daemon --agent-cmd 'claude -p {prompt}'` |
| **Gemini CLI** | `voice-hud-daemon --agent-cmd 'gemini -p {prompt}'` |
| **OpenAI Codex** | `voice-hud-daemon --agent-cmd 'codex exec {prompt}'` |
| **Ollama (local)** | `voice-hud-daemon --agent-cmd 'ollama run llama3.2'` |
| **Custom script** | `voice-hud-daemon --agent-cmd 'python3 my_agent.py --mode {mode} {prompt}'` |

If your agent prints a JSON object like `{"response": "...", "cards": [{"title": "...", "body": "...", "actions": [{"id": "...", "label": "Run"}]}]}`, the HUD automatically renders interactive cards beneath the reply.

## Hyprland Keybind Examples

Add global shortcuts to your Hyprland config (`~/.config/hypr/bindings.conf`):

```ini
# Toggle Push-to-Talk
bind = SUPER, V, exec, omarchy-shell -q calebhat.voice-hud pttToggle

# Expand / collapse floating Voice HUD panel
bind = SUPER SHIFT, V, exec, omarchy-shell -q calebhat.voice-hud toggleExpanded

# Interrupt speaking or running agent turn
bind = SUPER CTRL, V, exec, omarchy-shell -q calebhat.voice-hud stopAll

# Toggle Hands-Free VAD mode
bind = SUPER ALT, V, exec, omarchy-shell -q calebhat.voice-hud toggleHandsFree
```

## Ghost Cursor Overlay

Any local script, MCP tool, or desktop agent can drive the click-through Ghost Cursor via `POST /api/ghost-cursor`:

```bash
# Animated pointer click + ripple + callout tag
curl -s -X POST http://127.0.0.1:58520/api/ghost-cursor \
  -H 'Content-Type: application/json' \
  -d '{"x": 640, "y": 380, "action": "click", "label": "Running tests"}'

# Pulsing spotlight highlight box over a UI region
curl -s -X POST http://127.0.0.1:58520/api/ghost-cursor \
  -H 'Content-Type: application/json' \
  -d '{"x": 220, "y": 140, "w": 420, "h": 180, "action": "highlight", "label": "Diff Review", "sublabel": "Inspecting changes in editor", "durationMs": 4000}'
```

Because `GhostCursor.qml` sets `mask: Region {}` and `WlrKeyboardFocus.None`, it never intercepts mouse clicks or steals focus.

## Custom Controls Deck (`--actions-file`)

Pass `--actions-file ~/.config/omarchy-voice-hud/actions.json` to populate custom buttons inside `ControlsDeck.qml`:

```json
{
  "actions": [
    {
      "id": "review-diff",
      "label": "Review Diff",
      "icon": "⚡",
      "accent": "#38D39F",
      "description": "Ask your agent to summarize git diff",
      "prompt": "Summarize the current git diff and flag any edge cases."
    },
    {
      "id": "run-tests",
      "label": "Run Tests",
      "icon": "✓",
      "accent": "#58C4DC",
      "description": "Run local test suite directly",
      "command": ["pytest", "-q"]
    }
  ]
}
```

## HTTP + SSE Protocol

| Endpoint | Method | Description |
| --- | --- | --- |
| `/api/health` | `GET` | Lightweight liveness probe (`{"ok": true, "status": "idle", "mode": "..."}`) |
| `/api/status` | `GET` | Full HUD state snapshot (status, mode, models, voices, mic level, ghost cursor, custom actions, history) |
| `/api/events` | `GET` | Server-Sent Events (`text/event-stream`) emitting `data: <snapshot>` on every state change |
| `/api/prompt` | `POST` | Submit `{"text": "...", "mode": "assistant", "wait": false}` to the configured `--agent-cmd` |
| `/api/ghost-cursor` | `POST` | Show pointer (`click`/`drag`) or spotlight (`highlight`) callout at `(x, y, w, h)` |
| `/api/ghost-cursor/toggle` | `POST` | Enable/disable the Ghost Cursor overlay (`{"enabled": true}`) |
| `/api/ptt/toggle` | `POST` | Toggle Push-to-Talk recording (`/api/ptt/start`, `/api/ptt/stop` also available) |
| `/api/handsfree` | `POST` | Enable/disable continuous VAD listening (`{"enabled": true}`) |
| `/api/mute` | `POST` | Mute/unmute TTS playback (`{"muted": true}`) |
| `/api/stop` | `POST` | Interrupt active recording, running agent process, and TTS playback |
| `/api/mode` | `POST` | Switch or cycle active mode (`{"mode": "code"}`) |
| `/api/action` | `POST` | Dispatch a custom ControlsDeck action (`{"id": "...", "payload": {}}`) |
| `/api/reset` | `POST` | Clear conversation history for the current mode |

## Development & Testing

```bash
pytest -v
omarchy plugin validate plugin/calebhat.voice-hud
```

## License

MIT License — Copyright (c) 2026 calebhat.

---

## Part of the NOVA Open-Source Suite

This repository is part of the modular [**NOVA Open-Source Suite**](https://github.com/calebhat/nova-suite) — [browse all `nova-suite` repositories on GitHub](https://github.com/calebhat?tab=repositories&q=topic:nova-suite).
