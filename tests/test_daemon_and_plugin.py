"""Validation and integration tests for Omarchy Voice HUD plugin & daemon."""

from __future__ import annotations

import asyncio
import json
import sys
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any

import pytest

from daemon.voice_hud_daemon import (
    VoiceHudDaemon,
    VoiceHudServer,
    clean_hud_reply,
    render_cmd_template,
    sanitize_for_speech,
)

REPO_ROOT = Path(__file__).resolve().parent.parent
PLUGIN_DIR = REPO_ROOT / "plugin" / "calebhat.voice-hud"


def _strip_qml_strings_and_comments(src: str) -> str:
    """Remove JS/QML comments and string literals so delimiter balance checks are accurate."""
    out: list[str] = []
    i = 0
    n = len(src)
    in_single = False
    in_double = False
    in_line_comment = False
    in_block_comment = False

    while i < n:
        ch = src[i]
        nxt = src[i + 1] if i + 1 < n else ""

        if in_line_comment:
            if ch == "\n":
                in_line_comment = False
                out.append(ch)
            i += 1
            continue

        if in_block_comment:
            if ch == "*" and nxt == "/":
                in_block_comment = False
                i += 2
            else:
                i += 1
            continue

        if in_single:
            if ch == "\\" and i + 1 < n:
                i += 2
                continue
            if ch == "'":
                in_single = False
            i += 1
            continue

        if in_double:
            if ch == "\\" and i + 1 < n:
                i += 2
                continue
            if ch == '"':
                in_double = False
            i += 1
            continue

        if ch == "/" and nxt == "/":
            in_line_comment = True
            i += 2
            continue
        if ch == "/" and nxt == "*":
            in_block_comment = True
            i += 2
            continue
        if ch == "'":
            in_single = True
            i += 1
            continue
        if ch == '"':
            in_double = True
            i += 1
            continue

        out.append(ch)
        i += 1

    return "".join(out)


def test_manifest_schema_and_entrypoints() -> None:
    manifest_path = PLUGIN_DIR / "manifest.json"
    assert manifest_path.is_file(), "manifest.json must exist"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))

    assert manifest["schemaVersion"] == 1
    assert manifest["id"] == "calebhat.voice-hud"
    assert manifest["name"] == "Omarchy Voice HUD"
    assert manifest["author"] == "calebhat"
    assert manifest["version"] == "1.0.0"
    assert manifest["kinds"] == ["service", "bar-widget"]

    entrypoints = manifest["entryPoints"]
    assert entrypoints["service"] == "Service.qml"
    assert entrypoints["barWidget"] == "BarWidget.qml"
    assert (PLUGIN_DIR / entrypoints["service"]).is_file()
    assert (PLUGIN_DIR / entrypoints["barWidget"]).is_file()

    for required_file in (
        "VoiceOverlay.qml",
        "VoiceCoreWindow.qml",
        "VoiceCoreCanvas.qml",
        "GhostCursor.qml",
        "ControlsDeck.qml",
        "i18n/en.json",
    ):
        assert (PLUGIN_DIR / required_file).is_file(), f"Missing plugin file: {required_file}"

    i18n_data = json.loads((PLUGIN_DIR / "i18n" / "en.json").read_text(encoding="utf-8"))
    for key in ("barTooltipOff", "barTooltipOn", "title", "placeholder"):
        assert isinstance(i18n_data.get(key), str) and i18n_data[key].strip()


def test_qml_balanced_delimiters_and_clean_references() -> None:
    qml_files = sorted(PLUGIN_DIR.glob("*.qml"))
    assert len(qml_files) == 7

    for path in qml_files:
        raw = path.read_text(encoding="utf-8")
        cleaned = _strip_qml_strings_and_comments(raw)
        stack: list[str] = []
        pairs = {"}": "{", "]": "[", ")": "("}
        for ch in cleaned:
            if ch in "{[(":
                stack.append(ch)
            elif ch in "}])":
                assert stack and stack[-1] == pairs[ch], f"Unbalanced delimiter '{ch}' in {path.name}"
                stack.pop()
        assert not stack, f"Unclosed delimiters {stack} in {path.name}"
        assert "/home/" not in raw, f"Hardcoded /home/ path found in {path.name}"


def test_no_private_paths_in_repo() -> None:
    for path in REPO_ROOT.rglob("*"):
        if ".git" in path.parts or "__pycache__" in path.parts or not path.is_file():
            continue
        if path.resolve() == Path(__file__).resolve():
            continue
        text = path.read_text(encoding="utf-8", errors="ignore")
        assert "/home/" not in text, f"Hardcoded /home/ path found in {path.relative_to(REPO_ROOT)}"


def test_helpers() -> None:
    assert clean_hud_reply("## Title\n- **Item** `code`\n") == "Title\n\u2022 Item code"
    argv, used_prompt = render_cmd_template("echo {mode}:{prompt}", {"mode": "code", "prompt": "hello world"})
    assert used_prompt is True
    assert argv == ["echo", "code:hello world"]


def _http_json(url: str, method: str = "GET", payload: dict[str, Any] | None = None) -> tuple[int, dict[str, Any]]:
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    headers = {"Content-Type": "application/json"} if data is not None else {}
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    with urllib.request.urlopen(req, timeout=5.0) as resp:
        return resp.status, json.loads(resp.read().decode("utf-8"))


async def _read_sse_event(reader: asyncio.StreamReader, timeout: float = 5.0) -> dict[str, Any]:
    while True:
        raw = await asyncio.wait_for(reader.readline(), timeout=timeout)
        assert raw, "SSE stream closed unexpectedly"
        line = raw.decode("utf-8", errors="replace").strip()
        if line.startswith("data: "):
            return json.loads(line[6:])


def test_daemon_http_and_sse_endpoints(tmp_path: Path) -> None:
    async def _run() -> None:
        echo_cmd = f'{sys.executable} -c "import sys; print(\'Echo: \' + sys.argv[1])" {{prompt}}'
        daemon = VoiceHudDaemon(
            agent_cmd=echo_cmd,
            no_tts=True,
            state_dir=tmp_path / "state",
        )
        server = VoiceHudServer(daemon, host="127.0.0.1", port=0)
        await server.start()
        base = server.bound_url
        try:
            # 1. Health & Status
            code, health = await asyncio.to_thread(_http_json, f"{base}/api/health")
            assert code == 200
            assert health["ok"] is True
            assert health["status"] == "idle"

            code, status = await asyncio.to_thread(_http_json, f"{base}/api/status")
            assert code == 200
            assert status["status"] == "idle"
            assert status["ghostCursorEnabled"] is True
            assert isinstance(status["customActions"], list) and len(status["customActions"]) >= 3

            # 2. Open live SSE stream to /api/events
            reader, writer = await asyncio.open_connection("127.0.0.1", server.bound_port)
            try:
                writer.write(
                    b"GET /api/events HTTP/1.1\r\n"
                    b"Host: 127.0.0.1\r\n"
                    b"Accept: text/event-stream\r\n\r\n"
                )
                await writer.drain()

                status_line = (await asyncio.wait_for(reader.readline(), timeout=5.0)).decode("ascii")
                assert "200 OK" in status_line
                sse_headers: dict[str, str] = {}
                while True:
                    hline = (await asyncio.wait_for(reader.readline(), timeout=5.0)).decode("ascii").strip()
                    if not hline:
                        break
                    k, v = hline.split(":", 1)
                    sse_headers[k.strip().lower()] = v.strip().lower()
                assert "text/event-stream" in sse_headers.get("content-type", "")

                # Initial snapshot event
                initial_evt = await _read_sse_event(reader)
                assert initial_evt["status"] == "idle"

                # 3. Trigger /api/ghost-cursor and verify both HTTP response & live SSE broadcast
                code, gc_resp = await asyncio.to_thread(
                    _http_json,
                    f"{base}/api/ghost-cursor",
                    "POST",
                    {
                        "x": 420,
                        "y": 310,
                        "w": 180,
                        "h": 64,
                        "action": "highlight",
                        "label": "Refactor Target",
                        "sublabel": "Highlighting active editor pane",
                    },
                )
                assert code == 200
                assert gc_resp["ok"] is True
                assert gc_resp["seq"] == 1
                assert gc_resp["ghostCursor"]["x"] == 420
                assert gc_resp["ghostCursor"]["label"] == "Refactor Target"

                gc_evt = await _read_sse_event(reader)
                assert gc_evt["ghostCursor"]["seq"] == 1
                assert gc_evt["ghostCursor"]["x"] == 420
                assert gc_evt["ghostCursor"]["action"] == "highlight"

                # 4. Trigger /api/prompt with echo agent command and wait for reply
                code, prompt_resp = await asyncio.to_thread(
                    _http_json,
                    f"{base}/api/prompt",
                    "POST",
                    {"text": "Hello Voice HUD", "wait": True},
                )
                assert code == 200
                assert prompt_resp["ok"] is True
                assert prompt_resp["reply"] == "Echo: Hello Voice HUD"

                # Drain SSE events until we observe the completed reply
                saw_reply = False
                for _ in range(6):
                    evt = await _read_sse_event(reader)
                    if evt.get("lastReply") == "Echo: Hello Voice HUD":
                        saw_reply = True
                        break
                assert saw_reply, "SSE stream did not emit completed prompt reply"

                # 5. Test /api/mute, /api/stop, and /api/action
                code, mute_resp = await asyncio.to_thread(_http_json, f"{base}/api/mute", "POST", {"muted": True})
                assert code == 200
                assert mute_resp["muted"] is True

                code, stop_resp = await asyncio.to_thread(_http_json, f"{base}/api/stop", "POST", {})
                assert code == 200
                assert stop_resp["status"] == "idle"

                code, act_resp = await asyncio.to_thread(
                    _http_json, f"{base}/api/action", "POST", {"id": "ghost-ping"}
                )
                assert code == 200
                assert act_resp["ok"] is True
                assert act_resp["seq"] == 2

                # 6. Verify updated /api/status reflects full state
                code, final_status = await asyncio.to_thread(_http_json, f"{base}/api/status")
                assert code == 200
                assert final_status["muted"] is True
                assert final_status["lastReply"] == "Echo: Hello Voice HUD"
                assert len(final_status["history"]) == 2
            finally:
                writer.close()
                await writer.wait_closed()
        finally:
            await server.close()

    asyncio.run(_run())


def test_qml_copy_paste_and_bar_status_features() -> None:
    plugin_dir = REPO_ROOT / "plugin" / "calebhat.voice-hud"
    svc = (plugin_dir / "Service.qml").read_text(encoding="utf-8")
    ov = (plugin_dir / "VoiceOverlay.qml").read_text(encoding="utf-8")
    bar = (plugin_dir / "BarWidget.qml").read_text(encoding="utf-8")

    assert "function copyText(" in svc
    assert "function copyConversation(" in svc
    assert '"wl-copy"' in svc

    assert "component SelectablePlainText: TextEdit" in ov
    assert "Qt.Key_C" in ov
    assert "selectByMouse: true" in ov
    assert "copyMessageAt(" in ov

    assert "property string hudStatus:" in bar


def test_qml_dropdown_selects_and_polish_guards() -> None:
    plugin_dir = REPO_ROOT / "plugin" / "calebhat.voice-hud"
    svc = (plugin_dir / "Service.qml").read_text(encoding="utf-8")
    ov = (plugin_dir / "VoiceOverlay.qml").read_text(encoding="utf-8")
    deck = (plugin_dir / "ControlsDeck.qml").read_text(encoding="utf-8")
    canvas = (plugin_dir / "VoiceCoreCanvas.qml").read_text(encoding="utf-8")

    # Direct setters + chatHistory fix in Service.qml
    assert "function setModel(" in svc
    assert "function setVoice(" in svc
    assert "var list = chatHistory || []" in svc

    # Apple-style dropdown selects replace click-to-cycle chips in VoiceOverlay.qml
    assert "property string openSelectKind:" in ov
    assert "id: hudSelectPopover" in ov
    assert "toggleSelectMenu(\"model\"" in ov
    assert "toggleSelectMenu(\"voice\"" in ov
    assert "toggleSelectMenu(\"speed\"" in ov
    assert "click to cycle" not in ov.lower()

    # Ghost toggle explicit id binding prevents ReferenceError: on is not defined
    assert "id: ghostToggle" in deck
    assert "ghostToggle.isOn" in deck

    # 60fps active + low-power idle throttling on VoiceCoreCanvas
    assert "interval: core.isFast ? 16 : 66" in canvas
    assert "core.opacity > 0.01" in canvas


def test_stage2_daemon_and_qml_ports(tmp_path: Path) -> None:
    # 1. sanitize_for_speech strips generic [[TAG:...]] / [[FLAG]] directives (even nested JSON) and code blocks
    raw = 'Done. [[CARD:{"title":"Hi","items":[[1,2]]}]] [[DONE]]\n```py\nprint(1)\n```\nAll set.'
    assert sanitize_for_speech(raw) == "Done. All set."
    # Unmatched or non-directive brackets remain untouched
    assert sanitize_for_speech("Check [[notes]] now.") == "Check [[notes]] now."

    # 2. snapshot() handles activity=None safely and update_ghost_cursor passes through color & tone
    daemon = VoiceHudDaemon(no_tts=True, state_dir=tmp_path / "state")
    daemon.activity = None
    snap = daemon.snapshot()
    assert snap["activity"] == {}

    gc_res = daemon.update_ghost_cursor({
        "x": 120,
        "y": 80,
        "w": 200,
        "h": 40,
        "action": "highlight",
        "label": "Bypassed (DRY)",
        "sublabel": "Bypassed: preview only",
        "color": "#F59E0B",
        "tone": "dry",
    })
    assert gc_res["ok"] is True
    assert gc_res["ghostCursor"]["color"] == "#F59E0B"
    assert gc_res["ghostCursor"]["tone"] == "dry"

    # 3. QML Stage 2 guards
    bar = (PLUGIN_DIR / "BarWidget.qml").read_text(encoding="utf-8")
    assert 'previewStatus !== "off"' in bar
    assert "Math.ceil(hudRow.implicitWidth" in bar
    assert "Math.round(Math.max(16" in bar

    ov = (PLUGIN_DIR / "VoiceOverlay.qml").read_text(encoding="utf-8")
    assert 'property string floatTab: "chat"' in ov
    assert "readonly property bool ultraCompact:" in ov
    assert "id: historyScrollThumb" in ov
    assert "id: tipMeasure" in ov
    assert "id: resetBtnTop" in ov

    core_win = (PLUGIN_DIR / "VoiceCoreWindow.qml").read_text(encoding="utf-8")
    assert "availableZenPad" in core_win
    assert "Math.max(240, availableZenPad" in core_win
    assert "id: coreTipMeasure" in core_win

    ghost = (PLUGIN_DIR / "GhostCursor.qml").read_text(encoding="utf-8")
    assert 'property string gColor: ""' in ghost
    assert "pointerCanvas.requestPaint()" in ghost
    assert "id: hlTitleMeasure" in ghost
    assert "id: tagMeasure" in ghost
    assert "win.screenOx" in ghost
    assert 'g.tone === "dry"' in ghost

    deck = (PLUGIN_DIR / "ControlsDeck.qml").read_text(encoding="utf-8")
    assert "columns: win.ultraCompact ? 2 : 4" in deck
    assert "Layout.minimumWidth: 48" in deck

    svc = (PLUGIN_DIR / "Service.qml").read_text(encoding="utf-8")
    assert "property var activityState: ({})" in svc
