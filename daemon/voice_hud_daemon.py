#!/usr/bin/env python3
"""Omarchy Voice HUD — Standalone Local HTTP + SSE Reference Daemon.

Pure Python standard library (3.10+) asyncio server providing:
- Local HTTP/1.1 + Server-Sent Events (SSE) transport on 127.0.0.1:58520
- Pluggable CLI agent runner (--agent-cmd) for Claude Code, Codex, Gemini CLI,
  Ollama, or any custom command
- Optional Push-to-Talk & Hands-Free VAD audio capture via PipeWire (`parecord`)
  + configurable STT (--stt-cmd) and TTS (--tts-cmd or edge-tts + mpv)
- Click-through Ghost Cursor coordinate & highlight broadcast (/api/ghost-cursor)
- JSON-driven custom action buttons dispatched from the HUD ControlsDeck (/api/action)
"""

from __future__ import annotations

import argparse
import array
import asyncio
import contextlib
import json
import math
import os
import re
import shlex
import shutil
import signal
import sys
import tempfile
import time
import urllib.parse
import wave
from pathlib import Path
from typing import Any

DEFAULT_HOST = "127.0.0.1"
DEFAULT_PORT = 58520
MAX_BODY_BYTES = 1024 * 1024  # 1 MiB

SAMPLE_RATE = 16000
FRAME_MS = 30
FRAME_SAMPLES = int(SAMPLE_RATE * FRAME_MS / 1000)  # 480 samples
FRAME_BYTES = FRAME_SAMPLES * 2  # 960 bytes (s16le mono)

DEFAULT_MODES: list[dict[str, str]] = [
    {"id": "assistant", "label": "Assistant"},
    {"id": "code", "label": "Code"},
]

DEFAULT_MODELS: list[dict[str, str]] = [
    {"id": "default", "label": "Default"},
]

DEFAULT_VOICES: list[dict[str, str]] = [
    {"id": "en-US-AvaNeural", "label": "Ava (US)"},
    {"id": "en-US-AndrewNeural", "label": "Andrew (US)"},
    {"id": "en-GB-SoniaNeural", "label": "Sonia (UK)"},
    {"id": "en-GB-RyanNeural", "label": "Ryan (UK)"},
]

DEFAULT_SPEEDS: list[float] = [0.75, 0.9, 1.0, 1.15, 1.3, 1.5, 1.75, 2.0]

DEFAULT_CUSTOM_ACTIONS: list[dict[str, Any]] = [
    {
        "id": "summarize-clipboard",
        "label": "Summarize",
        "icon": "\u2728",
        "accent": "#38D39F",
        "description": "Ask the configured agent to summarize your current task or notes.",
        "prompt": "Give a concise 3-bullet summary of the current task and recommended next step.",
    },
    {
        "id": "quick-plan",
        "label": "Quick Plan",
        "icon": "\u26A1",
        "accent": "#58C4DC",
        "description": "Draft a short step-by-step checklist.",
        "prompt": "Create a crisp 3-step action plan for what we are working on next.",
    },
    {
        "id": "ghost-ping",
        "label": "Test Ghost",
        "icon": "\u25CE",
        "accent": "#A78BFA",
        "description": "Emit a sample click-through Ghost Cursor highlight pulse on screen.",
        "ghostCursor": {
            "x": 360,
            "y": 240,
            "w": 220,
            "h": 88,
            "action": "highlight",
            "label": "Ghost Cursor Ready",
            "sublabel": "Click-through Wayland overlay active",
            "durationMs": 3200,
        },
    },
    {
        "id": "clear-error",
        "label": "Clear Alerts",
        "icon": "\u2713",
        "accent": "#F59E0B",
        "description": "Dismiss any active status banner or error notice.",
        "builtin": "clear_error",
    },
]


def clean_hud_reply(text: str) -> str:
    """Normalize markdown-heavy CLI responses into clean plain text for the HUD."""
    s = str(text or "").strip()
    if not s:
        return ""
    s = re.sub(r"\[([^\]]+)\]\(([^)]+)\)", lambda m: "" if m.group(2).startswith("file://") else m.group(1), s)
    s = re.sub(r"```[a-zA-Z0-9_-]*\n?", "", s)
    s = s.replace("```", "")
    s = re.sub(r"\*\*([^*]+)\*\*", r"\1", s)
    s = re.sub(r"__([^_]+)__", r"\1", s)
    s = re.sub(r"`([^`]+)`", r"\1", s)
    lines: list[str] = []
    for raw in s.splitlines():
        line = re.sub(r"\s+", " ", raw).strip()
        if not line:
            continue
        line = re.sub(r"^#{1,6}\s*", "", line)
        line = re.sub(r"^[-*]\s+", "\u2022 ", line)
        lines.append(line)
    return "\n".join(lines).strip()


def strip_hud_tags(text: str) -> str:
    """Strip inline [[TAG:...]] or [[MARKER]] UI directives using balanced bracket scanning."""
    if "[[" not in text:
        return text
    out: list[str] = []
    i = 0
    n = len(text)
    while i < n:
        start = text.find("[[", i)
        if start == -1:
            out.append(text[i:])
            break
        out.append(text[i:start])
        j = start + 2
        depth = 2
        in_str = False
        escaped = False
        end_pos = -1
        while j < n:
            ch = text[j]
            if in_str:
                if escaped:
                    escaped = False
                elif ch == "\\":
                    escaped = True
                elif ch == '"':
                    in_str = False
            else:
                if ch == '"':
                    in_str = True
                elif ch == "[":
                    depth += 1
                elif ch == "]":
                    depth -= 1
                    if depth == 0:
                        end_pos = j + 1
                        break
            j += 1
        if end_pos == -1:
            out.append(text[start:])
            break
        tag_body = text[start + 2 : end_pos - 2]
        if re.match(r"^[A-Z0-9_]+(?::|\s*$)", tag_body):
            out.append(" ")
        else:
            out.append(text[start:end_pos])
        i = end_pos
    return "".join(out)


def sanitize_for_speech(text: str, max_chars: int = 420) -> str:
    """Prepare a concise spoken summary for TTS engines."""
    s = strip_hud_tags(str(text or ""))
    s = re.sub(r"```[\s\S]*?```", " ", s)
    s = clean_hud_reply(s)
    s = re.sub(r"[\u2022\u21B3\u25B8]", "", s)
    s = re.sub(r"https?://\S+", "", s)
    s = re.sub(r"\s+", " ", s).strip()
    if len(s) > max_chars:
        cut = s[: max_chars - 1]
        last_punct = max(cut.rfind(". "), cut.rfind("! "), cut.rfind("? "))
        if last_punct > max_chars // 2:
            s = cut[: last_punct + 1]
        else:
            s = cut.rsplit(" ", 1)[0].rstrip(".,;:") + "."
    return s


def pcm_rms_level(pcm: bytes) -> float:
    """Compute a normalized 0.0..1.0 microphone level from s16le PCM bytes."""
    if len(pcm) < 2:
        return 0.0
    samples = array.array("h")
    samples.frombytes(pcm[: len(pcm) - (len(pcm) % 2)])
    if not samples:
        return 0.0
    mean_sq = sum(s * s for s in samples) / len(samples)
    rms = math.sqrt(mean_sq) / 32768.0
    return max(0.0, min(1.0, rms * 4.5))


def write_wav(path: Path, pcm: bytes, sample_rate: int = SAMPLE_RATE) -> None:
    """Write mono 16-bit PCM audio to a WAV file."""
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        wf.writeframes(pcm)


def render_cmd_template(template: str, variables: dict[str, str]) -> tuple[list[str], bool]:
    """Tokenize a CLI command template and substitute placeholders without a shell.

    Returns (argv, used_prompt_placeholder).
    """
    tokens = shlex.split(template)
    used_prompt = False
    argv: list[str] = []
    for tok in tokens:
        if "{prompt}" in tok:
            used_prompt = True
        out = tok
        for k, v in variables.items():
            placeholder = "{" + k + "}"
            if placeholder in out:
                out = out.replace(placeholder, v)
        argv.append(out)
    return argv, used_prompt


def load_custom_actions(actions_file: Path | None) -> list[dict[str, Any]]:
    """Load custom action definitions from JSON file or return built-in defaults."""
    if actions_file and actions_file.is_file():
        try:
            raw = json.loads(actions_file.read_text(encoding="utf-8"))
            items = raw.get("actions") if isinstance(raw, dict) else raw
            if isinstance(items, list):
                valid = [a for a in items if isinstance(a, dict) and str(a.get("id") or "").strip()]
                if valid:
                    return valid
        except Exception:
            pass
    return [dict(a) for a in DEFAULT_CUSTOM_ACTIONS]


class VoiceHudDaemon:
    """Core state machine, SSE publisher, agent runner, and optional audio pipeline."""

    def __init__(
        self,
        *,
        agent_cmd: str = "",
        agent_timeout: float = 120.0,
        stt_cmd: str = "",
        tts_cmd: str = "",
        no_tts: bool = False,
        parecord_bin: str = "parecord",
        mpv_bin: str = "mpv",
        actions_file: Path | None = None,
        state_dir: Path | None = None,
        modes: list[dict[str, str]] | None = None,
        models: list[dict[str, str]] | None = None,
    ) -> None:
        self.agent_cmd = agent_cmd.strip()
        self.agent_timeout = max(5.0, float(agent_timeout))
        self.stt_cmd = stt_cmd.strip()
        self.tts_cmd = tts_cmd.strip()
        self.no_tts = bool(no_tts)
        self.parecord_bin = parecord_bin
        self.mpv_bin = mpv_bin

        default_state = Path(os.environ.get("XDG_STATE_HOME", str(Path.home() / ".local/state"))) / "omarchy-voice-hud"
        self.state_dir = state_dir if state_dir is not None else default_state
        self.state_file = self.state_dir / "state.json"

        self.modes = modes if modes else [dict(m) for m in DEFAULT_MODES]
        self.models = models if models else [dict(m) for m in DEFAULT_MODELS]
        self.voices = [dict(v) for v in DEFAULT_VOICES]
        self.speeds = list(DEFAULT_SPEEDS)

        self.status: str = "idle"
        self.mode: str = self.modes[0]["id"]
        self.model: str = self.models[0]["id"]
        self.voice: str = self.voices[0]["id"]
        self.voice_speed: float = 1.0
        self.hands_free: bool = False
        self.muted: bool = False
        self.mic_level: float = 0.0
        self.ghost_cursor_enabled: bool = True
        self.ghost_cursor: dict[str, Any] | None = None
        self._ghost_seq: int = 0
        self.activity: dict[str, Any] | None = None

        self.custom_actions: list[dict[str, Any]] = load_custom_actions(actions_file)
        self.active_workflow_label: str = ""
        self.attachments: list[dict[str, Any]] = []
        self.last_transcript: str = ""
        self.last_reply: str = ""
        self.last_error: str = ""
        self.history: list[dict[str, Any]] = []

        self._subscribers: set[asyncio.Queue[str]] = set()
        self._turn_lock = asyncio.Lock()
        self._active_tasks: set[asyncio.Task[Any]] = set()
        self._agent_proc: asyncio.subprocess.Process | None = None
        self._tts_proc: asyncio.subprocess.Process | None = None
        self._ptt_proc: asyncio.subprocess.Process | None = None
        self._ptt_task: asyncio.Task[Any] | None = None
        self._ptt_stop_event = asyncio.Event()
        self._hf_task: asyncio.Task[Any] | None = None
        self._hf_proc: asyncio.subprocess.Process | None = None

        self._load_persisted()

    def _public_actions(self) -> list[dict[str, Any]]:
        out: list[dict[str, Any]] = []
        for a in self.custom_actions:
            out.append({
                "id": str(a.get("id", "")),
                "label": str(a.get("label") or a.get("id") or ""),
                "icon": str(a.get("icon") or ""),
                "accent": str(a.get("accent") or ""),
                "description": str(a.get("description") or ""),
                "group": str(a.get("group") or "actions"),
                "active": bool(a.get("active", False)),
            })
        return out

    def snapshot(self) -> dict[str, Any]:
        return {
            "status": self.status,
            "mode": self.mode,
            "modes": self.modes,
            "model": self.model,
            "models": self.models,
            "voice": self.voice,
            "voices": self.voices,
            "voiceSpeed": self.voice_speed,
            "speeds": self.speeds,
            "handsFree": self.hands_free,
            "muted": self.muted,
            "level": round(self.mic_level, 4),
            "ghostCursorEnabled": self.ghost_cursor_enabled,
            "ghostCursor": self.ghost_cursor,
            "activity": dict(getattr(self, "activity", None) or {}),
            "customActions": self._public_actions(),
            "activeWorkflowLabel": self.active_workflow_label,
            "attachments": self.attachments,
            "lastTranscript": self.last_transcript,
            "lastReply": self.last_reply,
            "lastError": self.last_error,
            "history": self.history[-30:],
        }

    def _load_persisted(self) -> None:
        if not self.state_file.is_file():
            return
        try:
            data = json.loads(self.state_file.read_text(encoding="utf-8"))
            if not isinstance(data, dict):
                return
            if isinstance(data.get("mode"), str) and any(m["id"] == data["mode"] for m in self.modes):
                self.mode = data["mode"]
            if isinstance(data.get("model"), str) and data["model"]:
                self.model = data["model"]
            if isinstance(data.get("voice"), str) and data["voice"]:
                self.voice = data["voice"]
            if isinstance(data.get("voiceSpeed"), (int, float)):
                self.voice_speed = max(0.5, min(2.5, float(data["voiceSpeed"])))
            if isinstance(data.get("muted"), bool):
                self.muted = data["muted"]
            if isinstance(data.get("ghostCursorEnabled"), bool):
                self.ghost_cursor_enabled = data["ghostCursorEnabled"]
            if isinstance(data.get("history"), list):
                self.history = [h for h in data["history"] if isinstance(h, dict)][-30:]
        except Exception:
            pass

    def _save_persisted(self) -> None:
        try:
            self.state_dir.mkdir(parents=True, exist_ok=True)
            payload = {
                "mode": self.mode,
                "model": self.model,
                "voice": self.voice,
                "voiceSpeed": self.voice_speed,
                "muted": self.muted,
                "ghostCursorEnabled": self.ghost_cursor_enabled,
                "history": self.history[-30:],
            }
            tmp = self.state_file.with_suffix(".json.tmp")
            tmp.write_text(json.dumps(payload, indent=2), encoding="utf-8")
            tmp.replace(self.state_file)
        except Exception:
            pass

    def broadcast(self) -> None:
        payload = json.dumps(self.snapshot(), separators=(",", ":"))
        for q in list(self._subscribers):
            if q.full():
                with contextlib.suppress(asyncio.QueueEmpty):
                    q.get_nowait()
            with contextlib.suppress(asyncio.QueueFull):
                q.put_nowait(payload)

    def _set_status(self, status: str, error: str = "") -> None:
        self.status = status
        if error:
            self.last_error = error
        elif status != "error":
            self.last_error = ""
        self.broadcast()

    def _spawn_task(self, coro: Any) -> asyncio.Task[Any]:
        task = asyncio.create_task(coro)
        self._active_tasks.add(task)
        task.add_done_callback(self._active_tasks.discard)
        return task

    async def _kill_proc(self, proc: asyncio.subprocess.Process | None) -> None:
        if proc is None or proc.returncode is not None:
            return
        with contextlib.suppress(ProcessLookupError):
            proc.terminate()
        try:
            await asyncio.wait_for(proc.wait(), timeout=1.5)
        except asyncio.TimeoutError:
            with contextlib.suppress(ProcessLookupError):
                proc.kill()
            with contextlib.suppress(Exception):
                await proc.wait()

    async def stop_speaking(self) -> None:
        proc = self._tts_proc
        self._tts_proc = None
        await self._kill_proc(proc)

    async def stop_all(self) -> None:
        self._ptt_stop_event.set()
        if self._ptt_task and not self._ptt_task.done():
            self._ptt_task.cancel()
        await self._kill_proc(self._ptt_proc)
        self._ptt_proc = None
        await self._kill_proc(self._agent_proc)
        self._agent_proc = None
        await self.stop_speaking()
        self.mic_level = 0.0
        self.active_workflow_label = ""
        self._set_status("idle")

    async def shutdown(self) -> None:
        await self.set_hands_free(False)
        await self.stop_all()
        for task in list(self._active_tasks):
            task.cancel()
        for q in list(self._subscribers):
            with contextlib.suppress(asyncio.QueueFull):
                q.put_nowait("__SHUTDOWN__")

    async def run_agent(self, prompt: str) -> tuple[str, float]:
        """Run the configured CLI agent command and return (cleaned_reply, duration_s)."""
        started = time.monotonic()
        if not self.agent_cmd:
            elapsed = round(time.monotonic() - started, 2)
            return (
                "No --agent-cmd configured yet. Start the daemon with e.g. "
                "--agent-cmd 'claude -p {prompt}' or --agent-cmd 'ollama run llama3.2'.",
                elapsed,
            )

        variables = {
            "prompt": prompt,
            "mode": self.mode,
            "model": self.model,
        }
        argv, used_prompt = render_cmd_template(self.agent_cmd, variables)
        if not argv:
            raise RuntimeError("Empty --agent-cmd")

        env = os.environ.copy()
        env["VOICE_HUD_PROMPT"] = prompt
        env["VOICE_HUD_MODE"] = self.mode
        env["VOICE_HUD_MODEL"] = self.model

        proc = await asyncio.create_subprocess_exec(
            *argv,
            stdin=asyncio.subprocess.DEVNULL if used_prompt else asyncio.subprocess.PIPE,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
            env=env,
        )
        self._agent_proc = proc
        try:
            stdin_bytes = None if used_prompt else (prompt + "\n").encode("utf-8")
            stdout, stderr = await asyncio.wait_for(proc.communicate(input=stdin_bytes), timeout=self.agent_timeout)
        finally:
            if self._agent_proc is proc:
                self._agent_proc = None

        elapsed = round(time.monotonic() - started, 2)
        out_str = stdout.decode("utf-8", errors="replace").strip()
        err_str = stderr.decode("utf-8", errors="replace").strip()

        if proc.returncode != 0:
            raise RuntimeError(err_str or out_str or f"Agent exited with code {proc.returncode}")

        # Support JSON output conventions (e.g. {"response": "..."} or {"reply": "..."})
        reply_text = out_str
        cards: list[dict[str, Any]] | None = None
        if out_str.startswith("{") and out_str.endswith("}"):
            with contextlib.suppress(json.JSONDecodeError):
                parsed = json.loads(out_str)
                if isinstance(parsed, dict):
                    candidate = parsed.get("response") or parsed.get("reply") or parsed.get("text")
                    if isinstance(candidate, str):
                        reply_text = candidate
                    if isinstance(parsed.get("cards"), list):
                        cards = [c for c in parsed["cards"] if isinstance(c, dict)]

        cleaned = clean_hud_reply(reply_text) or "(No output)"
        if cards is not None:
            self._pending_cards = cards
        return cleaned, elapsed

    async def _speak_text(self, text: str) -> None:
        if self.muted or self.no_tts:
            if self.status == "speaking":
                self._set_status("idle")
            return
        spoken = sanitize_for_speech(text)
        if not spoken:
            if self.status == "speaking":
                self._set_status("idle")
            return

        if self.tts_cmd:
            self._set_status("speaking")
            argv, used_text = render_cmd_template(
                self.tts_cmd,
                {
                    "text": spoken,
                    "voice": self.voice,
                    "speed": f"{self.voice_speed:.2f}",
                },
            )
            try:
                proc = await asyncio.create_subprocess_exec(
                    *argv,
                    stdin=asyncio.subprocess.DEVNULL if used_text else asyncio.subprocess.PIPE,
                    stdout=asyncio.subprocess.DEVNULL,
                    stderr=asyncio.subprocess.DEVNULL,
                )
                self._tts_proc = proc
                if used_text:
                    await proc.wait()
                else:
                    await proc.communicate(input=(spoken + "\n").encode("utf-8"))
            except asyncio.CancelledError:
                await self.stop_speaking()
                raise
            finally:
                self._tts_proc = None
                if self.status == "speaking":
                    self._set_status("idle")
            return

        # Optional built-in edge-tts + mpv hook if both binaries are installed
        edge_bin = shutil.which("edge-tts")
        mpv_path = shutil.which(self.mpv_bin)
        if not edge_bin or not mpv_path:
            return

        self._set_status("speaking")
        tmp_mp3 = Path(tempfile.gettempdir()) / f"voice-hud-tts-{int(time.time() * 1000)}.mp3"
        try:
            synth = await asyncio.create_subprocess_exec(
                edge_bin,
                "--voice",
                self.voice,
                "--text",
                spoken,
                "--write-media",
                str(tmp_mp3),
                stdout=asyncio.subprocess.DEVNULL,
                stderr=asyncio.subprocess.DEVNULL,
            )
            await asyncio.wait_for(synth.wait(), timeout=20.0)
            if synth.returncode != 0 or not tmp_mp3.exists():
                return
            proc = await asyncio.create_subprocess_exec(
                mpv_path,
                "--no-video",
                "--really-quiet",
                "--audio-display=no",
                "--audio-pitch-correction=yes",
                f"--speed={self.voice_speed:.2f}",
                str(tmp_mp3),
                stdout=asyncio.subprocess.DEVNULL,
                stderr=asyncio.subprocess.DEVNULL,
            )
            self._tts_proc = proc
            await proc.wait()
        except asyncio.CancelledError:
            await self.stop_speaking()
            raise
        except Exception as exc:
            self.last_error = f"TTS warning: {exc}"
        finally:
            self._tts_proc = None
            with contextlib.suppress(OSError):
                tmp_mp3.unlink()
            if self.status == "speaking":
                self._set_status("idle")

    async def process_prompt(self, text: str, *, mode: str | None = None) -> dict[str, Any]:
        """Run one full prompt -> agent -> history -> optional TTS turn."""
        if mode and any(m["id"] == mode for m in self.modes):
            self.mode = mode
        clean_prompt = str(text or "").strip()
        if not clean_prompt:
            return {"ok": False, "error": "Empty prompt"}

        await self.stop_speaking()
        self.last_transcript = clean_prompt
        self.history.append({
            "role": "user",
            "text": clean_prompt,
            "mode": self.mode,
            "ts": round(time.time(), 2),
        })
        self.history = self.history[-30:]
        self._save_persisted()
        self._set_status("thinking")

        async with self._turn_lock:
            self._pending_cards: list[dict[str, Any]] = []
            try:
                reply, duration = await self.run_agent(clean_prompt)
            except asyncio.CancelledError:
                self._set_status("idle")
                raise
            except Exception as exc:
                err_msg = f"Agent error: {exc}"
                self._set_status("error", err_msg)
                return {"ok": False, "error": err_msg, "status": self.status}

            self.last_reply = reply
            msg: dict[str, Any] = {
                "role": "assistant",
                "text": reply,
                "mode": self.mode,
                "ts": round(time.time(), 2),
                "duration": duration,
            }
            if self._pending_cards:
                msg["cards"] = self._pending_cards
            self.history.append(msg)
            self.history = self.history[-30:]
            self._save_persisted()
            self._set_status("idle")

        if not self.muted and not self.no_tts:
            self._spawn_task(self._speak_text(reply))

        return {"ok": True, "reply": reply, "duration": duration, "status": self.status}

    async def transcribe_pcm(self, pcm: bytes) -> str:
        if not self.stt_cmd:
            raise RuntimeError("No --stt-cmd configured for speech transcription")
        tmp_wav = Path(tempfile.gettempdir()) / f"voice-hud-rec-{int(time.time() * 1000)}.wav"
        write_wav(tmp_wav, pcm)
        try:
            argv, _ = render_cmd_template(self.stt_cmd, {"wav": str(tmp_wav)})
            proc = await asyncio.create_subprocess_exec(
                *argv,
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.PIPE,
            )
            out, err = await asyncio.wait_for(proc.communicate(), timeout=30.0)
            if proc.returncode != 0:
                raise RuntimeError(err.decode("utf-8", errors="replace").strip() or "STT command failed")
            raw = out.decode("utf-8", errors="replace").strip()
            if raw.startswith("{") and raw.endswith("}"):
                with contextlib.suppress(json.JSONDecodeError):
                    parsed = json.loads(raw)
                    if isinstance(parsed, dict):
                        return str(parsed.get("text") or parsed.get("transcript") or "").strip()
            return raw
        finally:
            with contextlib.suppress(OSError):
                tmp_wav.unlink()

    async def _run_ptt_capture(self) -> None:
        parecord_path = shutil.which(self.parecord_bin)
        if not parecord_path:
            self._set_status("error", "parecord not found — install PipeWire pulse utilities for microphone capture")
            return
        self._ptt_stop_event.clear()
        self._set_status("listening")
        pcm_chunks: list[bytes] = []
        proc = await asyncio.create_subprocess_exec(
            parecord_path,
            "--raw",
            f"--rate={SAMPLE_RATE}",
            "--channels=1",
            "--format=s16le",
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.DEVNULL,
        )
        self._ptt_proc = proc
        last_broadcast = 0.0
        try:
            assert proc.stdout is not None
            while not self._ptt_stop_event.is_set():
                try:
                    chunk = await asyncio.wait_for(proc.stdout.read(FRAME_BYTES), timeout=0.15)
                except asyncio.TimeoutError:
                    continue
                if not chunk:
                    break
                pcm_chunks.append(chunk)
                self.mic_level = pcm_rms_level(chunk)
                now = time.monotonic()
                if now - last_broadcast >= 0.08:
                    last_broadcast = now
                    self.broadcast()
        except asyncio.CancelledError:
            return
        finally:
            await self._kill_proc(proc)
            self._ptt_proc = None
            self.mic_level = 0.0

        pcm = b"".join(pcm_chunks)
        if len(pcm) < SAMPLE_RATE // 4:  # < ~125ms
            self._set_status("idle")
            return

        self._set_status("transcribing")
        try:
            transcript = await self.transcribe_pcm(pcm)
        except Exception as exc:
            self._set_status("error", f"STT error: {exc}")
            return

        if not transcript or len(re.sub(r"[^A-Za-z0-9]", "", transcript)) < 2:
            self._set_status("idle")
            return

        await self.process_prompt(transcript)

    async def ptt_start(self) -> dict[str, Any]:
        if self.status == "listening":
            return {"ok": True, "status": self.status}
        await self.stop_speaking()
        self._ptt_task = self._spawn_task(self._run_ptt_capture())
        return {"ok": True, "status": "listening"}

    async def ptt_stop(self) -> dict[str, Any]:
        self._ptt_stop_event.set()
        return {"ok": True, "status": self.status}

    async def ptt_toggle(self) -> dict[str, Any]:
        if self.status == "listening":
            return await self.ptt_stop()
        if self.status in ("speaking", "thinking", "transcribing"):
            await self.stop_all()
            return {"ok": True, "status": self.status}
        return await self.ptt_start()

    async def _hands_free_loop(self) -> None:
        parecord_path = shutil.which(self.parecord_bin)
        if not parecord_path:
            self.hands_free = False
            self._set_status("error", "parecord not found for Hands-Free VAD")
            return
        proc = await asyncio.create_subprocess_exec(
            parecord_path,
            "--raw",
            f"--rate={SAMPLE_RATE}",
            "--channels=1",
            "--format=s16le",
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.DEVNULL,
        )
        self._hf_proc = proc
        speech_buf: list[bytes] = []
        in_speech = False
        silence_frames = 0
        try:
            assert proc.stdout is not None
            while self.hands_free:
                chunk = await proc.stdout.read(FRAME_BYTES)
                if not chunk:
                    break
                if self.status in ("thinking", "transcribing", "speaking"):
                    continue
                lvl = pcm_rms_level(chunk)
                self.mic_level = lvl
                if lvl > 0.16:
                    if not in_speech:
                        in_speech = True
                        speech_buf.clear()
                        self._set_status("listening")
                    silence_frames = 0
                    speech_buf.append(chunk)
                elif in_speech:
                    speech_buf.append(chunk)
                    silence_frames += 1
                    if silence_frames >= 28:  # ~840ms trailing silence
                        in_speech = False
                        pcm = b"".join(speech_buf)
                        speech_buf.clear()
                        self.mic_level = 0.0
                        self._set_status("transcribing")
                        try:
                            text = await self.transcribe_pcm(pcm)
                            if text and len(re.sub(r"[^A-Za-z0-9]", "", text)) >= 2:
                                await self.process_prompt(text)
                            else:
                                self._set_status("idle")
                        except Exception as exc:
                            self._set_status("error", f"STT error: {exc}")
        except asyncio.CancelledError:
            pass
        finally:
            await self._kill_proc(proc)
            self._hf_proc = None
            self.mic_level = 0.0

    async def set_hands_free(self, enabled: bool) -> dict[str, Any]:
        target = bool(enabled)
        if target == self.hands_free:
            return {"ok": True, "handsFree": self.hands_free}
        self.hands_free = target
        if target:
            self._hf_task = self._spawn_task(self._hands_free_loop())
        else:
            if self._hf_task and not self._hf_task.done():
                self._hf_task.cancel()
            await self._kill_proc(self._hf_proc)
            self._hf_proc = None
        self.broadcast()
        return {"ok": True, "handsFree": self.hands_free}

    def update_ghost_cursor(self, body: dict[str, Any]) -> dict[str, Any]:
        if not self.ghost_cursor_enabled:
            return {"ok": True, "ignored": "disabled", "ghostCursorEnabled": False}
        self._ghost_seq += 1
        action = str(body.get("action") or body.get("kind") or "click")
        cursor_payload: dict[str, Any] = {
            "seq": self._ghost_seq,
            "x": int(body.get("x") or 0),
            "y": int(body.get("y") or 0),
            "w": int(body.get("w") or 0),
            "h": int(body.get("h") or 0),
            "action": action,
            "label": str(body.get("label") or "Agent"),
            "sublabel": str(body.get("sublabel") or ""),
            "durationMs": int(body.get("durationMs") or (4400 if action == "highlight" else 2800)),
            "visible": bool(body.get("visible", True)),
            "ts": round(time.time(), 3),
        }
        color_val = str(body.get("color") or "").strip()
        if color_val:
            cursor_payload["color"] = color_val
        tone_val = str(body.get("tone") or "").strip()
        if tone_val:
            cursor_payload["tone"] = tone_val
        self.ghost_cursor = cursor_payload
        self.broadcast()
        return {"ok": True, "seq": self._ghost_seq, "ghostCursor": self.ghost_cursor}

    async def dispatch_action(self, action_id: str, payload: dict[str, Any] | None = None) -> dict[str, Any]:
        act = next((a for a in self.custom_actions if str(a.get("id")) == action_id), None)
        if act is None:
            return {"ok": False, "error": f"Unknown action: {action_id}"}

        if act.get("builtin") == "clear_error":
            self.last_error = ""
            if self.status == "error":
                self.status = "idle"
            self.broadcast()
            return {"ok": True, "action": action_id}

        if isinstance(act.get("ghostCursor"), dict):
            res = self.update_ghost_cursor(act["ghostCursor"])
            return {"ok": True, "action": action_id, **res}

        if isinstance(act.get("prompt"), str) and act["prompt"].strip():
            prompt_text = act["prompt"].strip()
            if payload and isinstance(payload.get("text"), str) and payload["text"].strip():
                prompt_text = f"{prompt_text}\n{payload['text'].strip()}"
            self._spawn_task(self.process_prompt(prompt_text))
            return {"ok": True, "action": action_id, "queued": True}

        if isinstance(act.get("command"), (list, str)):
            raw_cmd = act["command"]
            argv = [str(x) for x in raw_cmd] if isinstance(raw_cmd, list) else shlex.split(raw_cmd)
            if not argv:
                return {"ok": False, "error": "Empty action command"}
            self.active_workflow_label = str(act.get("label") or action_id)
            self.broadcast()
            try:
                proc = await asyncio.create_subprocess_exec(
                    *argv,
                    stdout=asyncio.subprocess.PIPE,
                    stderr=asyncio.subprocess.PIPE,
                )
                out, err = await asyncio.wait_for(proc.communicate(), timeout=30.0)
                text = clean_hud_reply(out.decode("utf-8", errors="replace") or err.decode("utf-8", errors="replace"))
                if text:
                    self.last_reply = text
                    self.history.append({
                        "role": "assistant",
                        "text": text,
                        "mode": self.mode,
                        "ts": round(time.time(), 2),
                    })
                    self.history = self.history[-30:]
                    self._save_persisted()
                return {"ok": proc.returncode == 0, "action": action_id, "output": text}
            finally:
                self.active_workflow_label = ""
                self.broadcast()

        return {"ok": False, "error": f"Action '{action_id}' has no handler"}


class VoiceHudServer:
    """Pure-stdlib asyncio HTTP/1.1 + SSE server wrapper for VoiceHudDaemon."""

    def __init__(self, daemon: VoiceHudDaemon, host: str = DEFAULT_HOST, port: int = DEFAULT_PORT) -> None:
        self.daemon = daemon
        self.host = host
        self.port = port
        self._server: asyncio.AbstractServer | None = None
        self.bound_port: int = port

    @property
    def bound_url(self) -> str:
        return f"http://{self.host}:{self.bound_port}"

    async def start(self) -> None:
        self._server = await asyncio.start_server(self._handle_client, self.host, self.port)
        sockets = self._server.sockets
        if sockets:
            self.bound_port = int(sockets[0].getsockname()[1])

    async def close(self) -> None:
        await self.daemon.shutdown()
        if self._server is not None:
            self._server.close()
            await self._server.wait_closed()
            self._server = None

    async def _send_json(
        self,
        writer: asyncio.StreamWriter,
        data: dict[str, Any],
        status: int = 200,
        reason: str = "OK",
    ) -> None:
        body = json.dumps(data, separators=(",", ":")).encode("utf-8")
        headers = (
            f"HTTP/1.1 {status} {reason}\r\n"
            "Content-Type: application/json; charset=utf-8\r\n"
            f"Content-Length: {len(body)}\r\n"
            "Access-Control-Allow-Origin: *\r\n"
            "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n"
            "Access-Control-Allow-Headers: Content-Type\r\n"
            "Connection: close\r\n"
            "\r\n"
        ).encode("ascii")
        writer.write(headers + body)
        await writer.drain()

    async def _send_sse(self, writer: asyncio.StreamWriter) -> None:
        headers = (
            "HTTP/1.1 200 OK\r\n"
            "Content-Type: text/event-stream; charset=utf-8\r\n"
            "Cache-Control: no-cache\r\n"
            "Connection: keep-alive\r\n"
            "X-Accel-Buffering: no\r\n"
            "Access-Control-Allow-Origin: *\r\n"
            "\r\n"
        ).encode("ascii")
        writer.write(headers)
        await writer.drain()

        q: asyncio.Queue[str] = asyncio.Queue(maxsize=32)
        self.daemon._subscribers.add(q)
        try:
            initial = json.dumps(self.daemon.snapshot(), separators=(",", ":"))
            writer.write(f"data: {initial}\n\n".encode("utf-8"))
            await writer.drain()
            while True:
                try:
                    payload = await asyncio.wait_for(q.get(), timeout=20.0)
                    if payload == "__SHUTDOWN__":
                        break
                    writer.write(f"data: {payload}\n\n".encode("utf-8"))
                    await writer.drain()
                except asyncio.TimeoutError:
                    writer.write(b": keepalive\n\n")
                    await writer.drain()
        except (ConnectionResetError, BrokenPipeError, asyncio.CancelledError):
            pass
        finally:
            self.daemon._subscribers.discard(q)

    async def _handle_client(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        try:
            req_line_raw = await asyncio.wait_for(reader.readline(), timeout=10.0)
            if not req_line_raw:
                return
            req_line = req_line_raw.decode("iso-8859-1", errors="replace").strip()
            parts = req_line.split(" ")
            if len(parts) < 2:
                await self._send_json(writer, {"ok": False, "error": "Malformed request"}, 400, "Bad Request")
                return
            method = parts[0].upper()
            target = parts[1]
            parsed_url = urllib.parse.urlsplit(target)
            path = parsed_url.path

            headers: dict[str, str] = {}
            while True:
                hline = await asyncio.wait_for(reader.readline(), timeout=10.0)
                if not hline or hline in (b"\r\n", b"\n"):
                    break
                decoded = hline.decode("iso-8859-1", errors="replace").strip()
                if ":" in decoded:
                    k, v = decoded.split(":", 1)
                    headers[k.strip().lower()] = v.strip()

            if method == "OPTIONS":
                resp = (
                    "HTTP/1.1 204 No Content\r\n"
                    "Access-Control-Allow-Origin: *\r\n"
                    "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n"
                    "Access-Control-Allow-Headers: Content-Type\r\n"
                    "Connection: close\r\n\r\n"
                ).encode("ascii")
                writer.write(resp)
                await writer.drain()
                return

            body_dict: dict[str, Any] = {}
            content_len = int(headers.get("content-length") or "0")
            if content_len > MAX_BODY_BYTES:
                await self._send_json(writer, {"ok": False, "error": "Payload too large"}, 413, "Payload Too Large")
                return
            if content_len > 0:
                raw_body = await asyncio.wait_for(reader.readexactly(content_len), timeout=10.0)
                try:
                    decoded_json = json.loads(raw_body.decode("utf-8", errors="replace"))
                    if isinstance(decoded_json, dict):
                        body_dict = decoded_json
                except json.JSONDecodeError:
                    await self._send_json(writer, {"ok": False, "error": "Invalid JSON body"}, 400, "Bad Request")
                    return

            await self._route(method, path, body_dict, writer)
        except (ConnectionResetError, BrokenPipeError, asyncio.IncompleteReadError, asyncio.TimeoutError):
            pass
        except Exception as exc:
            with contextlib.suppress(Exception):
                await self._send_json(writer, {"ok": False, "error": str(exc)}, 500, "Internal Server Error")
        finally:
            writer.close()
            with contextlib.suppress(Exception):
                await writer.wait_closed()

    async def _route(
        self,
        method: str,
        path: str,
        body: dict[str, Any],
        writer: asyncio.StreamWriter,
    ) -> None:
        d = self.daemon

        if method == "GET" and path == "/api/health":
            await self._send_json(writer, {"ok": True, "status": d.status, "mode": d.mode})
            return

        if method == "GET" and path in ("/api/status", "/api/state"):
            await self._send_json(writer, d.snapshot())
            return

        if method == "GET" and path == "/api/events":
            await self._send_sse(writer)
            return

        if method == "POST" and path == "/api/prompt":
            text = str(body.get("text") or "").strip()
            if not text:
                await self._send_json(writer, {"ok": False, "error": "Empty prompt"}, 400, "Bad Request")
                return
            mode = str(body.get("mode") or "").strip() or None
            if body.get("wait"):
                result = await d.process_prompt(text, mode=mode)
                status_code = 200 if result.get("ok") else 500
                await self._send_json(writer, result, status_code, "OK" if status_code == 200 else "Error")
            else:
                d._spawn_task(d.process_prompt(text, mode=mode))
                await self._send_json(writer, {"ok": True, "queued": True, "status": d.status})
            return

        if method == "POST" and path == "/api/ghost-cursor":
            res = d.update_ghost_cursor(body)
            await self._send_json(writer, res)
            return

        if method == "POST" and path == "/api/ghost-cursor/toggle":
            d.ghost_cursor_enabled = bool(body["enabled"]) if "enabled" in body else (not d.ghost_cursor_enabled)
            if not d.ghost_cursor_enabled:
                d.ghost_cursor = None
            d._save_persisted()
            d.broadcast()
            await self._send_json(writer, {"ok": True, "ghostCursorEnabled": d.ghost_cursor_enabled})
            return

        if method == "POST" and path == "/api/stop":
            await d.stop_all()
            await self._send_json(writer, {"ok": True, "status": d.status})
            return

        if method == "POST" and path == "/api/mute":
            d.muted = bool(body["muted"]) if "muted" in body else (not d.muted)
            if d.muted and d.status == "speaking":
                await d.stop_speaking()
                d._set_status("idle")
            d._save_persisted()
            d.broadcast()
            await self._send_json(writer, {"ok": True, "muted": d.muted})
            return

        if method == "POST" and path == "/api/ptt/toggle":
            await self._send_json(writer, await d.ptt_toggle())
            return

        if method == "POST" and path == "/api/ptt/start":
            await self._send_json(writer, await d.ptt_start())
            return

        if method == "POST" and path == "/api/ptt/stop":
            await self._send_json(writer, await d.ptt_stop())
            return

        if method == "POST" and path == "/api/handsfree":
            target = bool(body["enabled"]) if "enabled" in body else (not d.hands_free)
            await self._send_json(writer, await d.set_hands_free(target))
            return

        if method == "POST" and path == "/api/mode":
            mode = str(body.get("mode") or "").strip()
            valid_ids = [m["id"] for m in d.modes]
            if mode in valid_ids:
                d.mode = mode
            elif valid_ids:
                idx = (valid_ids.index(d.mode) + 1) % len(valid_ids) if d.mode in valid_ids else 0
                d.mode = valid_ids[idx]
            d._save_persisted()
            d.broadcast()
            await self._send_json(writer, {"ok": True, "mode": d.mode})
            return

        if method == "POST" and path == "/api/model":
            model = str(body.get("model") or "").strip()
            if model:
                d.model = model
                if not any(m["id"] == model for m in d.models):
                    d.models.append({"id": model, "label": model})
                d._save_persisted()
                d.broadcast()
            await self._send_json(writer, {"ok": True, "model": d.model})
            return

        if method == "POST" and path == "/api/voice":
            voice = str(body.get("voice") or "").strip()
            if voice:
                d.voice = voice
                d._save_persisted()
                d.broadcast()
            await self._send_json(writer, {"ok": True, "voice": d.voice})
            return

        if method == "POST" and path == "/api/speed":
            if body.get("speed") is not None:
                try:
                    d.voice_speed = round(max(0.5, min(2.5, float(body["speed"]))), 2)
                except (TypeError, ValueError):
                    await self._send_json(writer, {"ok": False, "error": "Invalid speed"}, 400, "Bad Request")
                    return
            elif body.get("delta") is not None:
                try:
                    d.voice_speed = round(max(0.5, min(2.5, d.voice_speed + float(body["delta"]))), 2)
                except (TypeError, ValueError):
                    await self._send_json(writer, {"ok": False, "error": "Invalid delta"}, 400, "Bad Request")
                    return
            d._save_persisted()
            d.broadcast()
            await self._send_json(writer, {"ok": True, "voiceSpeed": d.voice_speed})
            return

        if method == "POST" and path == "/api/reset":
            d.history = [h for h in d.history if h.get("mode") != d.mode]
            d.last_transcript = ""
            d.last_reply = ""
            d.last_error = ""
            d._save_persisted()
            d.broadcast()
            await self._send_json(writer, {"ok": True})
            return

        if method == "POST" and path == "/api/action":
            action_id = str(body.get("id") or "").strip()
            if not action_id:
                await self._send_json(writer, {"ok": False, "error": "Missing action id"}, 400, "Bad Request")
                return
            payload = body.get("payload") if isinstance(body.get("payload"), dict) else {}
            res = await d.dispatch_action(action_id, payload)
            code = 200 if res.get("ok") else 404
            await self._send_json(writer, res, code, "OK" if code == 200 else "Not Found")
            return

        await self._send_json(writer, {"ok": False, "error": f"Not found: {path}"}, 404, "Not Found")


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="voice-hud-daemon",
        description="Standalone local HTTP + SSE voice daemon for Omarchy Voice HUD.",
    )
    parser.add_argument("--host", default=os.environ.get("VOICE_HUD_HOST", DEFAULT_HOST))
    parser.add_argument("--port", type=int, default=int(os.environ.get("VOICE_HUD_PORT", str(DEFAULT_PORT))))
    parser.add_argument(
        "--agent-cmd",
        default=os.environ.get("VOICE_HUD_AGENT_CMD", ""),
        help="CLI command to run on prompts (supports {prompt}, {mode}, {model} or stdin).",
    )
    parser.add_argument(
        "--agent-timeout",
        type=float,
        default=float(os.environ.get("VOICE_HUD_AGENT_TIMEOUT", "120")),
        help="Timeout in seconds for agent command execution.",
    )
    parser.add_argument(
        "--stt-cmd",
        default=os.environ.get("VOICE_HUD_STT_CMD", ""),
        help="Optional speech-to-text command template receiving {wav}.",
    )
    parser.add_argument(
        "--tts-cmd",
        default=os.environ.get("VOICE_HUD_TTS_CMD", ""),
        help="Optional text-to-speech command template receiving {text}, {voice}, {speed}.",
    )
    parser.add_argument(
        "--no-tts",
        action="store_true",
        default=os.environ.get("VOICE_HUD_NO_TTS", "").lower() in ("1", "true", "yes"),
        help="Disable spoken TTS playback.",
    )
    parser.add_argument(
        "--actions-file",
        default=os.environ.get("VOICE_HUD_ACTIONS_FILE", ""),
        help="Optional path to a JSON file defining custom HUD ControlsDeck buttons.",
    )
    parser.add_argument(
        "--state-dir",
        default=os.environ.get("VOICE_HUD_STATE_DIR", ""),
        help="Directory for persisted daemon preferences and chat history.",
    )
    return parser


async def run_server(args: argparse.Namespace) -> None:
    actions_path = Path(args.actions_file).expanduser() if args.actions_file else None
    state_dir = Path(args.state_dir).expanduser() if args.state_dir else None
    daemon = VoiceHudDaemon(
        agent_cmd=args.agent_cmd,
        agent_timeout=args.agent_timeout,
        stt_cmd=args.stt_cmd,
        tts_cmd=args.tts_cmd,
        no_tts=args.no_tts,
        actions_file=actions_path,
        state_dir=state_dir,
    )
    server = VoiceHudServer(daemon, host=args.host, port=args.port)
    await server.start()

    stop_event = asyncio.Event()
    loop = asyncio.get_running_loop()
    for sig in (signal.SIGINT, signal.SIGTERM):
        with contextlib.suppress(NotImplementedError):
            loop.add_signal_handler(sig, stop_event.set)

    print(f"[voice-hud-daemon] listening on {server.bound_url}", flush=True)
    try:
        await stop_event.wait()
    finally:
        await server.close()


def main(argv: list[str] | None = None) -> int:
    parser = build_arg_parser()
    args = parser.parse_args(argv)
    try:
        asyncio.run(run_server(args))
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
