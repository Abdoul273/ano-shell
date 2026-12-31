"""Tests unitaires rapides pour le moteur vocal Katana Live (bin/ano-katana-voice)."""

from __future__ import annotations

import array
import asyncio
import base64
import importlib.machinery
import importlib.util
import json
import subprocess
import sys
import threading
import time
from pathlib import Path
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[1]
VOICE_BIN = ROOT / "bin" / "ano-katana-voice"


def _load_voice():
    loader = importlib.machinery.SourceFileLoader("katana_voice_under_test", str(VOICE_BIN))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    assert spec is not None
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def _check_live_schema(node: dict) -> None:
    assert node.get("type") in {"OBJECT", "STRING", "INTEGER", "NUMBER", "BOOLEAN", "ARRAY"}
    allowed_keys = {"type", "description", "enum", "properties", "required", "items", "nullable"}
    assert set(node.keys()) <= allowed_keys, f"Clés non supportées : {set(node.keys()) - allowed_keys}"
    if node["type"] == "OBJECT":
        props = node.get("properties")
        assert isinstance(props, dict) and len(props) > 0, f"OBJECT sans properties : {node}"
        if "required" in node:
            for req in node["required"]:
                assert req in props
        for child in props.values():
            _check_live_schema(child)
    elif node["type"] == "ARRAY":
        assert isinstance(node.get("items"), dict)
        _check_live_schema(node["items"])


def _pcm16_bytes(samples: list[int]) -> bytes:
    arr = array.array("h", samples)
    if sys.byteorder != "little":
        arr.byteswap()
    return arr.tobytes()


# ── 1. RMS pur Python 3.14 (sans audioop ni numpy) ───────────────────────────


def test_rms_python314_no_audioop_no_numpy():
    mod = _load_voice()
    src = VOICE_BIN.read_text(encoding="utf-8")
    assert "import audioop" not in src
    assert "import numpy" not in src

    assert mod.pcm16_rms(b"") == 0.0
    assert mod.pcm16_rms(b"\x42") == 0.0
    assert mod.pcm16_rms(b"\x00\x00" * 512) == 0.0

    # Signal carré à mi-échelle (~0.5)
    mid = _pcm16_bytes([16384, -16384] * 256)
    r_mid = mod.pcm16_rms(mid)
    assert 0.49 <= r_mid <= 0.51

    # Longueur impaire tolérée sans erreur
    r_odd = mod.pcm16_rms(mid + b"\x7f")
    assert abs(r_odd - r_mid) < 1e-6

    # Saturation bornée à 1.0
    full = _pcm16_bytes([-32768] * 128)
    assert mod.pcm16_rms(full) == 1.0

    # Noise gate & clamping dans pcm16_level
    assert mod.pcm16_level(b"\x00\x00" * 256) == 0.0
    quiet = _pcm16_bytes([50, -50] * 128)
    assert mod.pcm16_level(quiet) == 0.0
    assert 0.0 < mod.pcm16_level(mid) <= 1.0


# ── 2. Configuration, modèles fallback et voix ───────────────────────────────


def test_load_config_precedence_and_models(tmp_path):
    mod = _load_voice()
    ano_file = tmp_path / "api_keys.json"
    siri_file = tmp_path / "siri.json"
    voice_file = tmp_path / "voice.json"

    ano_file.write_text(
        json.dumps({
            "gemini_live_api_key": "ano-key",
            "live_model": "models/gemini-3.8-live",
            "live_model_fallback": "models/gemini-3.1-flash-live-preview",
            "live_model_emergency": "models/gemini-2.5-flash-native-audio-latest",
            "live_voice": "Fenrir",
            "conversation_language": "fr-FR",
            "user_city": "Conakry",
        }),
        encoding="utf-8",
    )
    siri_file.write_text(json.dumps({"voice": "Kore"}), encoding="utf-8")
    voice_file.write_text(json.dumps({"voice": "aoede", "mode": "ptt", "screen_context": True}), encoding="utf-8")

    cfg = mod.load_config(
        ano_keys_path=ano_file,
        siri_cfg_path=siri_file,
        voice_cfg_path=voice_file,
        env={},
    )
    assert cfg["api_key"] == "ano-key"
    assert cfg["voice"] == "Aoede"
    assert cfg["mode"] == "ptt"
    assert cfg["screen_context"] is True
    assert cfg["models"][0] == "models/gemini-3.8-live"
    assert "models/gemini-2.5-flash-native-audio-latest" in cfg["models"]
    assert len(cfg["models"]) == len(set(cfg["models"]))

    # GEMINI_API_KEY env prioritaire sur les fichiers
    cfg_env = mod.load_config(
        ano_keys_path=ano_file,
        siri_cfg_path=siri_file,
        voice_cfg_path=voice_file,
        env={"GEMINI_API_KEY": "env-key"},
    )
    assert cfg_env["api_key"] == "env-key"

    assert mod.normalize_voice("orus") == "Orus"
    assert mod.normalize_voice("inconnue", default="Charon") == "Charon"
    assert mod.normalize_mode("PTT") == "ptt"
    assert mod.normalize_mode("invalid") == "handsfree"


# ── 3. Persistance de poignée de session (TTL 20 min) ────────────────────────


def test_session_store_roundtrip_expiry_and_corrupt(tmp_path):
    mod = _load_voice()
    path = tmp_path / "cache" / "session.json"
    store = mod.SessionStore(path=path, ttl=1200.0)

    assert store.load(now=1000.0) == (None, 0.0)
    assert store.save("handle-abc-123", now=1000.0) is True
    assert path.is_file()
    assert (path.stat().st_mode & 0o777) == 0o600

    # Valide dans la fenêtre de 20 min
    assert store.load(now=2199.0) == ("handle-abc-123", 1000.0)
    # Expirée au-delà de 20 min
    assert store.load(now=2200.0) == (None, 0.0)

    # Fichier corrompu -> None sans exception
    path.write_text("{corrupt json", encoding="utf-8")
    assert store.load(now=1500.0) == (None, 0.0)

    store.clear()
    assert not path.exists()


# ── 4. Sanitisation des schémas d'outils Live ────────────────────────────────


def test_sanitize_and_prepare_live_declarations():
    mod = _load_voice()
    raw = [
        {
            "name": "demo_tool",
            "description": "Outil de test",
            "parameters": {
                "type": "object",
                "additionalProperties": False,
                "properties": {
                    "empty_obj": {"type": "object", "properties": {}, "description": "Objet libre"},
                    "tags": {"type": "array"},
                    "mode": {"type": "string", "enum": ["a", "b"], "default": "a"},
                },
                "required": ["mode", "inexistant"],
            },
        },
        # Doublon ignoré
        {"name": "demo_tool", "description": "Doublon"},
        # Outil sans paramètres
        {"name": "ping", "description": "Ping rapide"},
    ]
    decls = mod.prepare_live_declarations(raw, blocking=True)
    assert [d["name"] for d in decls] == ["demo_tool", "ping"]
    assert all(d["behavior"] == "BLOCKING" for d in decls)

    params = decls[0]["parameters"]
    _check_live_schema(params)
    assert params["properties"]["empty_obj"]["type"] == "STRING"
    assert params["properties"]["tags"] == {"type": "ARRAY", "items": {"type": "STRING"}}
    assert params["required"] == ["mode"]
    assert "parameters" not in decls[1]


# ── 5. Pont Katana (natif katana-core + repli bin/ano-agents réel) ───────────


def test_agents_bridge_real_and_katana_core_exports():
    mod = _load_voice()

    # A. Chargement réel de bin/ano-agents
    real_bridge = mod.AgentsBridge()
    bundle = real_bridge.get_tool_bundle(cwd=str(ROOT))
    decls = mod.prepare_live_declarations(bundle["declarations"], blocking=False)
    assert len(decls) >= 15
    for d in decls:
        assert d["name"] and d["description"]
        if "parameters" in d:
            _check_live_schema(d["parameters"])

    # B. Contrat exact `katana-core` via module simulé
    saved_turns = []

    class _FakeKatanaCore:
        @staticmethod
        def get_voice_tool_bundle(cwd=""):
            return {
                "declarations": [{"name": "git_inspect", "description": "Inspecte git"}],
                "system_context": f"Repo={cwd}",
            }

        @staticmethod
        def execute_voice_tool(fname, args, ctx_state=None, emit=None):
            if emit:
                emit({"type": "plan", "steps": [{"title": "Git status", "status": "done"}]})
            return {
                "ok": True,
                "result": "main clean",
                "summary": "Git · main clean",
                "image_b64": None,
                "mime": None,
                "ms": 12,
            }

        @staticmethod
        def append_voice_turn(role, text, tools=None):
            saved_turns.append((role, text, list(tools or [])))

        @staticmethod
        def friendly_tool_label(fname, args):
            return f"Label({fname})"

        @staticmethod
        def extract_badge_meta(fname, args):
            return {"kind": "git"}

    bridge = mod.AgentsBridge(module=_FakeKatanaCore())
    assert all(bridge.exports_info().values())
    b = bridge.get_tool_bundle(cwd="/tmp/repo")
    assert b["system_context"] == "Repo=/tmp/repo"
    assert bridge.friendly_label("git_inspect", {}) == "Label(git_inspect)"
    assert bridge.badge_meta("git_inspect", {}) == {"kind": "git"}

    emitted = []
    res = bridge.execute_tool("git_inspect", {"action": "status"}, emit=emitted.append)
    assert res["ok"] is True and res["summary"] == "Git · main clean" and res["ms"] == 12
    assert emitted == [{"type": "plan", "steps": [{"title": "Git status", "status": "done"}]}]

    assert bridge.append_turn("user", "montre git", tools=[]) is True
    assert saved_turns == [("user", "montre git", [])]


# ── 6. Machine d'état, commandes stdin et barge-in ───────────────────────────


def test_state_machine_commands_and_barge_in(tmp_path):
    mod = _load_voice()

    async def _scenario():
        events: list[dict] = []
        closed_sessions = []

        class _DummySession:
            def __init__(self):
                self.sent: list[dict] = []

            async def send_realtime_input(self, **kw):
                self.sent.append(kw)

            async def close(self):
                closed_sessions.append(True)

        class _DummyBridge:
            def __init__(self):
                self.turns = []

            def append_turn(self, role, text, tools=None):
                self.turns.append((role, text, list(tools or [])))
                return True

            def capture_screen_frame(self):
                return b"\xff\xd8\xff", "image/jpeg"

        async def _idle_runner():
            await asyncio.sleep(60)

        store = mod.SessionStore(tmp_path / "session.json")
        store.save("existing-handle")
        bridge = _DummyBridge()
        eng = mod.VoiceEngine(
            cfg={"api_key": "k", "models": list(mod.DEFAULT_MODELS), "voice": "Charon", "mode": "handsfree"},
            bridge=bridge,
            session_store=store,
            player=mod.AudioPlayer(mute=True),
            emit_fn=events.append,
            live_runner=_idle_runner,
        )

        # Status initial (open == False -> idle)
        await eng.handle_command({"status": True})
        assert events[-1] == {
            "type": "state",
            "open": False,
            "phase": "idle",
            "mic": False,
            "mode": "handsfree",
            "voice": "Charon",
            "model": "",
            "connected": False,
            "error": "",
        }
        # Pas de niveau émis au repos
        eng.emit_level(0.5, 0.0)
        assert not any(e["type"] == "level" for e in events)

        # Open en mode handsfree -> micro actif automatiquement
        await eng.handle_command({"open": True, "cwd": str(tmp_path), "mode": "handsfree", "voice": "Fenrir"})
        assert eng.is_open is True and eng.mic is True and eng.voice == "Fenrir" and eng.cwd == str(tmp_path)
        assert eng.phase == "connecting"

        # Simuler session connectée et parole en cours
        sess = _DummySession()
        eng._session = sess
        eng.connected = True
        eng.phase = "speaking"
        eng._assistant_turn_id = 9
        eng._assistant_partial = "Je commence à répondre"
        eng.player.write(_pcm16_bytes([8000, -8000] * 1200))
        assert eng.player.is_speaking is True
        gen_before = eng.player.generation

        # Barge-in immédiat via {"interrupt": true}
        await eng.handle_command({"interrupt": True})
        assert eng.player.generation == gen_before + 1
        assert eng.player.is_speaking is False
        assert eng.phase == "listening"
        assert eng._drop_audio_until_turn_end is True
        assert any(e["type"] == "history_sync" and e["role"] == "assistant" for e in events)

        # Toggle micro off -> envoie audio_stream_end
        await eng.handle_command({"mic": "toggle"})
        assert eng.mic is False
        assert {"audio_stream_end": True} in sess.sent

        # Mode PTT + mic true
        await eng.handle_command({"mode": "ptt"})
        assert eng.mode == "ptt" and eng.mic is False
        await eng.handle_command({"mic": True})
        assert eng.mic is True and eng.phase == "listening"

        # Changement de voix connecté -> force reconnexion rapide
        await eng.handle_command({"voice": "Kore"})
        assert eng.voice == "Kore"
        assert closed_sessions == [True]

        # Envoi texte pendant reconnexion -> mis en file
        eng._session = None
        eng.connected = False
        await eng.handle_command({"text": "Vérifie git status"})
        assert "Vérifie git status" in eng._pending_texts
        assert any(e["type"] == "transcript" and e["role"] == "user" and e["text"] == "Vérifie git status" for e in events)

        # Reset -> oublie la poignée et repart proprement
        await eng.handle_command({"reset": True})
        assert eng.handle is None
        assert not (tmp_path / "session.json").exists()
        assert eng.is_open is True

        # Close -> retour idle complet
        await eng.handle_command({"close": True})
        assert eng.is_open is False and eng.mic is False and eng.phase == "idle" and eng.connected is False
        eng.shutdown()

    asyncio.run(_scenario())


# ── 7. Parallélisation outils non-GUI vs séquentiel GUI + vision Live ────────


def test_parallel_vs_sequential_tools_and_visual_injection(tmp_path):
    mod = _load_voice()

    # Classification et découpage des lots
    assert mod.is_sequential_tool("pc_screenshot") is True
    assert mod.is_sequential_tool("pc_act") is True
    assert mod.is_sequential_tool("hypr_workspace", {"action": "switch"}) is True
    assert mod.is_sequential_tool("hypr_windows", {"action": "list"}) is False
    assert mod.is_sequential_tool("project_search", {"query": "foo"}) is False
    assert mod.is_sequential_tool("git_inspect", {"action": "status"}) is False

    batches = mod.group_tool_batches([
        {"id": "1", "name": "project_search", "args": {}},
        {"id": "2", "name": "git_inspect", "args": {}},
        {"id": "3", "name": "pc_screenshot", "args": {}},
        {"id": "4", "name": "pc_mouse", "args": {}},
        {"id": "5", "name": "read_file_snippet", "args": {}},
    ])
    assert [(par, [c["id"] for c in grp]) for par, grp in batches] == [
        (True, ["1", "2"]),
        (False, ["3"]),
        (False, ["4"]),
        (True, ["5"]),
    ]

    async def _run_tools():
        events: list[dict] = []
        active_lock = threading.Lock()
        active_parallel = 0
        max_parallel = 0
        gui_order: list[str] = []
        sent_media: list[tuple[bytes, str]] = []
        fake_jpeg = b"\xff\xd8\xff\xe0FAKEJPEG"
        fake_b64 = base64.b64encode(fake_jpeg).decode("ascii")

        class _FakeSession:
            async def send_realtime_input(self, **kw):
                blob = kw.get("video") or kw.get("media")
                if blob is not None:
                    sent_media.append((blob.data, blob.mime_type))

        class _FakeBridge:
            def friendly_label(self, fname, args):
                return f"Outil {fname}"

            def badge_meta(self, fname, args):
                return {"tool": fname}

            def execute_tool(self, fname, args, ctx_state=None, emit=None):
                nonlocal active_parallel, max_parallel
                if fname in ("project_search", "git_inspect"):
                    with active_lock:
                        active_parallel += 1
                        max_parallel = max(max_parallel, active_parallel)
                    time.sleep(0.08)
                    with active_lock:
                        active_parallel -= 1
                    return {"ok": True, "result": f"res-{fname}", "summary": f"OK {fname}", "image_b64": None, "mime": None, "ms": 80}
                gui_order.append(f"start:{fname}")
                time.sleep(0.03)
                gui_order.append(f"end:{fname}")
                if fname == "pc_screenshot":
                    return {"ok": True, "result": "capture OK", "summary": "Capture écran", "image_b64": fake_b64, "mime": "image/jpeg", "ms": 30}
                return {"ok": True, "result": "clic OK", "summary": "Souris", "image_b64": None, "mime": None, "ms": 30}

            def restore_overlay(self, ctx_state):
                pass

            def append_turn(self, role, text, tools=None):
                return True

        eng = mod.VoiceEngine(
            cfg={"api_key": "k", "models": list(mod.DEFAULT_MODELS)},
            bridge=_FakeBridge(),
            session_store=mod.SessionStore(tmp_path / "s.json"),
            player=mod.AudioPlayer(mute=True),
            emit_fn=events.append,
        )
        eng.is_open = True
        eng.connected = True

        fcalls = [
            SimpleNamespace(id="c1", name="project_search", args={"query": "katana"}),
            SimpleNamespace(id="c2", name="git_inspect", args={"action": "status"}),
            SimpleNamespace(id="c3", name="pc_screenshot", args={"grid": True}),
            SimpleNamespace(id="c4", name="pc_mouse", args={"action": "click", "x": 500, "y": 500}),
        ]
        resps = await eng._handle_tool_calls(_FakeSession(), fcalls)
        eng.shutdown()

        # Les 2 outils lecture/git ont bien tourné en parallèle
        assert max_parallel == 2
        # Les 2 outils GUI sont restés strictement séquentiels
        assert gui_order == ["start:pc_screenshot", "end:pc_screenshot", "start:pc_mouse", "end:pc_mouse"]
        # Image capturée transmise dans le flux Live
        assert sent_media == [(fake_jpeg, "image/jpeg")]
        # Réponses dans l'ordre exact des appels
        assert [r.id for r in resps] == ["c1", "c2", "c3", "c4"]
        assert resps[2].response.get("visual_frame_sent") is True
        # Événements plan, tool_start et tool_end émis
        plans = [e for e in events if e["type"] == "plan"]
        assert len(plans) >= 2
        assert all(s["status"] == "done" for s in plans[-1]["steps"])
        assert len([e for e in events if e["type"] == "tool_start"]) == 4
        assert len([e for e in events if e["type"] == "tool_end"]) == 4

    asyncio.run(_run_tools())


# ── 8. Boucle receive Live simulée (transcriptions, reprise, goAway) ─────────


def test_receive_loop_streaming_transcripts_resumption_and_goaway(tmp_path):
    mod = _load_voice()

    async def _run_receive():
        events: list[dict] = []
        saved_turns: list[tuple[str, str, list]] = []

        class _FakeBridge:
            def append_turn(self, role, text, tools=None):
                saved_turns.append((role, text, list(tools or [])))
                return True

        messages = [
            SimpleNamespace(
                session_resumption_update=SimpleNamespace(new_handle="resume-xyz"),
                go_away=None,
                tool_call=None,
                server_content=SimpleNamespace(
                    input_transcription=SimpleNamespace(text="Salut "),
                    output_transcription=None,
                    model_turn=None,
                    interrupted=False,
                    turn_complete=False,
                ),
            ),
            SimpleNamespace(
                session_resumption_update=None,
                go_away=None,
                tool_call=None,
                server_content=SimpleNamespace(
                    input_transcription=SimpleNamespace(text="Katana"),
                    output_transcription=None,
                    model_turn=None,
                    interrupted=False,
                    turn_complete=False,
                ),
            ),
            SimpleNamespace(
                session_resumption_update=None,
                go_away=None,
                tool_call=None,
                server_content=SimpleNamespace(
                    input_transcription=None,
                    output_transcription=SimpleNamespace(text="Bonjour ! "),
                    model_turn=None,
                    interrupted=False,
                    turn_complete=False,
                ),
            ),
            SimpleNamespace(
                session_resumption_update=None,
                go_away=None,
                tool_call=None,
                server_content=SimpleNamespace(
                    input_transcription=None,
                    output_transcription=SimpleNamespace(text="Prêt."),
                    model_turn=None,
                    interrupted=False,
                    turn_complete=True,
                ),
            ),
            SimpleNamespace(
                session_resumption_update=None,
                go_away=SimpleNamespace(time_left="10s"),
                tool_call=None,
                server_content=None,
            ),
        ]

        class _FakeSession:
            async def receive(self):
                for m in messages:
                    yield m

        store = mod.SessionStore(tmp_path / "sess.json")
        eng = mod.VoiceEngine(
            cfg={"api_key": "k", "models": list(mod.DEFAULT_MODELS)},
            bridge=_FakeBridge(),
            session_store=store,
            player=mod.AudioPlayer(mute=True),
            emit_fn=events.append,
        )
        eng.is_open = True
        eng.connected = True
        eng.mic = True
        eng.phase = "listening"

        reason = await eng._receive_loop(_FakeSession())
        eng.shutdown()

        assert reason == "goaway"
        assert store.load()[0] == "resume-xyz"
        assert saved_turns == [
            ("user", "Salut Katana", []),
            ("assistant", "Bonjour ! Prêt.", []),
        ]
        finals = [e for e in events if e["type"] == "transcript" and not e["partial"]]
        assert [(f["role"], f["text"]) for f in finals] == [
            ("user", "Salut Katana"),
            ("assistant", "Bonjour ! Prêt."),
        ]
        syncs = [e for e in events if e["type"] == "history_sync"]
        assert [(s["role"], s["text"]) for s in syncs] == [
            ("user", "Salut Katana"),
            ("assistant", "Bonjour ! Prêt."),
        ]

    asyncio.run(_run_receive())


# ── 9. CLI --self-test, --voices, --status ───────────────────────────────────


def test_cli_self_test_voices_and_status():
    r_st = subprocess.run([sys.executable, str(VOICE_BIN), "--self-test"], capture_output=True, text=True, timeout=15, check=False)
    assert r_st.returncode == 0, r_st.stderr or r_st.stdout
    data_st = json.loads(r_st.stdout)
    assert data_st["ok"] is True
    assert data_st["checks"]["rms_python314"]["ok"] is True
    assert data_st["checks"]["agents_bridge"]["ok"] is True
    assert data_st["checks"]["state_machine_barge_in"]["ok"] is True

    r_v = subprocess.run([sys.executable, str(VOICE_BIN), "--voices"], capture_output=True, text=True, timeout=10, check=False)
    assert r_v.returncode == 0
    data_v = json.loads(r_v.stdout)
    names = [v["name"] for v in data_v["voices"]]
    assert names == ["Charon", "Fenrir", "Kore", "Aoede", "Puck", "Orus"]

    r_s = subprocess.run([sys.executable, str(VOICE_BIN), "--status"], capture_output=True, text=True, timeout=10, check=False)
    assert r_s.returncode == 0
    data_s = json.loads(r_s.stdout)
    assert data_s["ok"] is True
    assert data_s["bridge_loaded"] is True
    assert data_s["tool_count"] >= 15


def test_real_bridge_integration_and_serve_stdio(tmp_path, monkeypatch):
    mod = _load_voice()
    bridge = mod.AgentsBridge()
    exports = bridge.exports_info()
    assert all(exports.values()), f"Exports katana-core manquants : {exports}"

    # Exécution réelle d'un outil en lecture seule sur tmp_path
    sample = tmp_path / "hello.txt"
    sample.write_text("ligne 1\nligne 2\nligne 3\n", encoding="utf-8")
    res = bridge.execute_tool(
        "read_file_snippet",
        {"path": str(sample), "start_line": 1, "end_line": 3, "cwd": str(tmp_path)},
        ctx_state={"default_cwd": str(tmp_path), "defer_overlay_restore": True},
    )
    assert res["ok"] is True
    assert "ligne 2" in str(res["result"])
    assert isinstance(res["ms"], int) and res["ms"] >= 0

    # Historique vocal partagé atomique isolé sur tmp_path
    agents_mod = bridge.load()
    chat_file = tmp_path / "agentos-chat.json"
    monkeypatch.setattr(agents_mod, "CHAT_HISTORY", chat_file)
    assert bridge.append_turn("user", "Bonjour vocal", tools=[]) is True
    assert bridge.append_turn("assistant", "Prêt !", tools=[{"name": "read_file_snippet", "ok": True, "label": "Lu"}]) is True
    hist = agents_mod.load_chat_history()
    assert len(hist) == 2
    assert hist[0]["source"] == "voice" and hist[0]["role"] == "user"
    assert hist[1]["source"] == "voice" and hist[1]["role"] == "ai" and len(hist[1]["executed"]) == 1

    # Démon `serve` : flux JSON-lines strict sur stdout sans pollution
    proc = subprocess.run(
        [sys.executable, str(VOICE_BIN), "serve"],
        input='{"status": true}\n{"mode": "ptt"}\n{"close": true}\n',
        capture_output=True,
        text=True,
        timeout=10,
        check=False,
    )
    assert proc.returncode == 0, proc.stderr
    lines = [json.loads(line) for line in proc.stdout.strip().splitlines() if line.strip()]
    assert len(lines) >= 3
    assert all(ev["type"] == "state" for ev in lines)
    assert any(ev["mode"] == "ptt" for ev in lines)
    assert lines[-1]["open"] is False and lines[-1]["phase"] == "idle"


def test_barge_in_via_set_mic_zombie_reap_and_overlay_relay(tmp_path):
    mod = _load_voice()

    # 1. AudioPlayer.interrupt() récolte bien le process tué (anti-zombie)
    called = []

    class _FakeProc:
        def __init__(self):
            self.stdin = SimpleNamespace(close=lambda: called.append("close"))

        def poll(self):
            return None

        def kill(self):
            called.append("kill")

        def wait(self, timeout=None):
            called.append(("wait", timeout))
            return -9

    player = mod.AudioPlayer(mute=True)
    player._proc = _FakeProc()
    player.interrupt()
    assert called == ["close", "kill", ("wait", 0.3)]

    async def _scenario():
        events: list[dict] = []

        class _OverlayBridge:
            def friendly_label(self, fname, args):
                return fname

            def badge_meta(self, fname, args):
                return {}

            def execute_tool(self, fname, args, ctx_state=None, emit=None):
                if emit:
                    emit({"event": "overlay_hide"})
                if isinstance(ctx_state, dict):
                    ctx_state["overlay_hidden"] = True
                return {"ok": True, "result": "ok", "summary": "ok", "image_b64": None, "mime": None, "ms": 5}

            def restore_overlay(self, ctx_state, emit=None):
                if isinstance(ctx_state, dict) and ctx_state.get("overlay_hidden"):
                    if emit:
                        emit({"event": "overlay_show"})
                    ctx_state["overlay_hidden"] = False
                return True

            def append_turn(self, role, text, tools=None):
                return True

        eng = mod.VoiceEngine(
            cfg={"api_key": "k", "models": list(mod.DEFAULT_MODELS), "mode": "ptt"},
            bridge=_OverlayBridge(),
            session_store=mod.SessionStore(tmp_path / "sess.json"),
            player=mod.AudioPlayer(mute=True),
            emit_fn=events.append,
        )
        eng.is_open = True
        eng.connected = True
        eng.mic = False
        eng.phase = "speaking"
        eng._turn_audio_done = False
        eng.player.write(_pcm16_bytes([10000, -10000] * 1200))

        # 2. set_mic(True) en mode PTT coupe la parole ET pose _drop_audio_until_turn_end
        await eng.set_mic(True)
        assert eng.mic is True
        assert eng.player.is_speaking is False
        assert eng._drop_audio_until_turn_end is True
        assert eng.phase == "listening"

        # 3. Relais overlay_hide / overlay_show lors d'un appel pc_*
        await eng._handle_tool_calls(None, [SimpleNamespace(id="ov1", name="pc_screenshot", args={})])
        await asyncio.sleep(0.01)  # laisser call_soon_threadsafe flusher
        eng.shutdown()

        ov_types = [e["type"] for e in events if e.get("type") in ("overlay_hide", "overlay_show")]
        assert ov_types == ["overlay_hide", "overlay_show"]

    asyncio.run(_scenario())


def test_pipewire_raw_flags_and_ano_gpt_live_config(monkeypatch, tmp_path):
    """Garantit `--raw` sur PipeWire (capture + lecture) et la config Live alignée ANO-GPT."""
    mod = _load_voice()

    spawned: list[list[str]] = []

    class _DummyProc:
        stdin = None
        stderr = None

        def poll(self):
            return None

        def kill(self):
            pass

        def wait(self, timeout=None):
            return 0

    def _fake_popen(cmd, **kw):
        spawned.append(list(cmd))
        return _DummyProc()

    monkeypatch.setattr(mod.subprocess, "Popen", _fake_popen)
    player = mod.AudioPlayer(mute=False)
    player._spawn_proc()
    assert spawned and "--playback" in spawned[0] and "--raw" in spawned[0]

    mic_cmds: list[list[str]] = []

    async def _fake_exec(*cmd, **kw):
        mic_cmds.append(list(cmd))
        return _DummyProc()

    monkeypatch.setattr(mod.asyncio, "create_subprocess_exec", _fake_exec)
    eng = mod.VoiceEngine(
        cfg={"api_key": "k", "models": list(mod.DEFAULT_MODELS), "language": "fr-FR"},
        bridge=mod.AgentsBridge(module=SimpleNamespace()),
        session_store=mod.SessionStore(tmp_path / "s.json"),
        player=mod.AudioPlayer(mute=True),
        emit_fn=lambda _: None,
    )
    asyncio.run(eng._start_mic_process())
    assert mic_cmds and "--record" in mic_cmds[0] and "--raw" in mic_cmds[0]

    live_cfg = eng._build_live_config("models/gemini-3.8-live")
    assert live_cfg.response_modalities == ["AUDIO"]
    assert live_cfg.realtime_input_config is not None
    eng.shutdown()


def test_dictate_raw_and_xwayland_insert(monkeypatch):
    """Vérifie le PCM raw et le collage presse-papiers + ydotool sur XWayland / terminaux."""
    dict_path = ROOT / "bin" / "ano-dictate"
    loader = importlib.machinery.SourceFileLoader("ano_dictate_under_test", str(dict_path))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    assert spec is not None
    dmod = importlib.util.module_from_spec(spec)
    loader.exec_module(dmod)

    assert dmod.tidy("Bonjour , test 14:30 https://a.b ?") == "Bonjour, test 14:30 https://a.b ?"
    assert dmod.pcm16_rms_int(b"\x00\x00" * 100) == 0
    assert dmod.pcm16_rms_int(_pcm16_bytes([10000, -10000] * 100)) > 9000

    src = dict_path.read_text(encoding="utf-8")
    assert '"--raw"' in src

    calls: list[tuple[str, bool]] = []
    monkeypatch.setattr(dmod.time, "sleep", lambda _s: None)
    monkeypatch.setattr(dmod, "focus_window", lambda _w: None)
    monkeypatch.setattr(dmod, "active_window_info", lambda: {"address": "0x1", "class": "antigravity", "xwayland": True})
    monkeypatch.setattr(
        dmod,
        "_paste_via_clipboard",
        lambda text, is_terminal, env: calls.append((text, is_terminal)) or True,
    )

    dmod.insert("Salut Katana", {"address": "0x1", "class": "antigravity", "xwayland": True}, "type")
    assert calls == [("Salut Katana", False)]

    calls.clear()
    dmod.insert("echo ok", {"address": "0x2", "class": "kitty", "xwayland": False}, "type")
    assert calls == [("echo ok", True)]


def test_dictate_live_word_buffer_and_vosk_stabilizer():
    """Vérifie le tampon mot-à-mot streaming et la stabilisation locale Vosk."""
    dict_path = ROOT / "bin" / "ano-dictate"
    loader = importlib.machinery.SourceFileLoader("ano_dictate_live_test", str(dict_path))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    assert spec is not None
    dmod = importlib.util.module_from_spec(spec)
    loader.exec_module(dmod)

    buf = dmod.LiveWordBuffer()
    emitted = []
    for frag in [" Bonjo", "ur", ",", " je", " sui", "s en", " train", " de", " te", "ster."]:
        chunk = buf.push(frag)
        if chunk:
            emitted.append(chunk)
    tail = buf.flush()
    if tail:
        emitted.append(tail)

    assert len(emitted) >= 6
    assert "".join(emitted) == "Bonjour, je suis en train de tester."
    assert buf.full_text == "Bonjour, je suis en train de tester."

    stab = dmod.VoskWordStabilizer()
    assert stab.on_partial("bonjour je") == ""
    assert stab.on_partial("bonjour je suis") == "Bonjour je"
    assert stab.on_partial("bonjour je suis en") == " suis"
    assert stab.on_final("bonjour je suis en train") == " en train"


def test_dictate_live_typer_routing(monkeypatch):
    """Vérifie le routage Wayland (wtype) vs XWayland ASCII (ydotool) vs XWayland Unicode (clipboard)."""
    dict_path = ROOT / "bin" / "ano-dictate"
    loader = importlib.machinery.SourceFileLoader("ano_dictate_typer_test", str(dict_path))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    assert spec is not None
    dmod = importlib.util.module_from_spec(spec)
    loader.exec_module(dmod)

    ran = []

    class FakeProc:
        returncode = 0

    def fake_run(cmd, **_kw):
        ran.append(cmd)
        return FakeProc()

    monkeypatch.setattr(dmod.subprocess, "run", fake_run)
    monkeypatch.setattr(dmod.time, "sleep", lambda _s: None)
    monkeypatch.setattr(dmod, "_active_keyboard_is_us", lambda: True)
    monkeypatch.setattr(dmod.shutil, "which", lambda name: f"/usr/bin/{name}")
    monkeypatch.setattr(dmod, "_wl_paste_text", lambda _env: "ancien")
    monkeypatch.setattr(dmod, "_cliphist_latest_id", lambda _env: 100)
    pasted = []
    monkeypatch.setattr(dmod, "_wl_copy_nonblocking", lambda text, _env, wait_s=0: pasted.append(text) or True)
    monkeypatch.setattr(dmod, "_send_paste_shortcut", lambda is_terminal, env: True)

    # 1. Wayland natif -> wtype directement (UTF-8 complet, zéro presse-papiers)
    monkeypatch.setattr(dmod, "active_window_info", lambda: {"address": "0x1", "class": "google-chrome", "xwayland": False})
    typer = dmod.LiveTyper({"address": "0x1", "class": "google-chrome", "xwayland": False}, enabled=True)
    assert typer._type_chunk_sync("dictée ") is True
    assert ran[-1][:3] == ["wtype", "-d", "1"]
    assert not pasted

    # 2. XWayland ASCII pur -> ydotool type (zéro presse-papiers)
    monkeypatch.setattr(dmod, "active_window_info", lambda: {"address": "0x2", "class": "antigravity-app", "xwayland": True})
    typer2 = dmod.LiveTyper({"address": "0x2", "class": "antigravity-app", "xwayland": True}, enabled=True)
    assert typer2._type_chunk_sync("Bonjour ") is True
    assert ran[-1][:2] == ["ydotool", "type"]
    assert not pasted

    # 3. XWayland Unicode -> wl-copy + Ctrl+V sans polluer le presse-papiers
    assert typer2._type_chunk_sync("dictée ") is True
    assert pasted == ["dictée "]
    assert typer2.typed_chars == len("Bonjour ") + len("dictée ")


def test_agentos_qml_voice_scene_no_overlap():
    """Vérifie que les 4 vues AgentOS se masquent quand la scène vocale est ouverte."""
    qml = (ROOT / "shell/modules/spotlight/AgentOS.qml").read_text(encoding="utf-8")
    assert "readonly property bool voiceSceneOpen: Agents.voiceActive && !root.voiceDocked" in qml
    for idx in range(4):
        assert f"visible: !root.voiceSceneOpen && root.viewTab === {idx}" in qml
    assert "if (Agents.voiceActive) {" in qml
    assert "Agents.sendVoiceText(msg);" in qml


def test_voice_bundle_intelligence_and_project_cwd_resolution(monkeypatch, tmp_path):
    """Vérifie le cerveau katana_commander, l'exclusion de file_controller et la résolution floue des projets."""
    agents_path = ROOT / "bin" / "ano-agents"
    loader = importlib.machinery.SourceFileLoader("ano_agents_intel_test", str(agents_path))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    assert spec is not None
    amod = importlib.util.module_from_spec(spec)
    loader.exec_module(amod)

    fake_proj = tmp_path / "ano-shell"
    fake_proj.mkdir()
    monkeypatch.setattr(
        amod,
        "list_projects",
        lambda: [{"name": "ano-shell", "cwd": str(fake_proj), "branch": "main", "source": "git", "active": True}],
    )

    assert amod._resolve_project_cwd("Ano Shell") == str(fake_proj)
    assert amod._resolve_project_cwd("ano-shell") == str(fake_proj)

    bundle = amod.get_voice_tool_bundle(cwd=str(fake_proj))
    names = {d["name"] for d in bundle["declarations"]}
    assert "katana_commander" in names
    assert "agy_subagent" in names
    assert "file_controller" not in names
    assert "AGENT VS FICHIER" in bundle["system_context"]
    assert f"ano-shell={fake_proj}" in bundle["system_context"]

    captured = {}

    def _fake_commander(prompt, default_cwd="", stream=False, emit_cb=None, save_history=True):
        captured["prompt"] = prompt
        captured["cwd"] = default_cwd
        captured["save_history"] = save_history
        return {"ok": True, "reply": "Mission exécutée dans Antigravity.", "executed": [{"ok": True, "label": "GUI OK"}]}

    monkeypatch.setattr(amod, "commander", _fake_commander)
    res = amod.execute_voice_tool("katana_commander", {"instruction": "Ouvre ano-shell dans Antigravity", "cwd": "Ano Shell"})
    assert res["ok"] is True
    assert captured["cwd"] == str(fake_proj)
    assert captured["save_history"] is False
    assert "Mission exécutée" in res["result"]




