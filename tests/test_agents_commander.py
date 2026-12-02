"""Tests unitaires rapides pour le Commandant Katana AI (ano-agents / caelestia-agents)."""

from __future__ import annotations

import importlib.machinery
import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
AGENTS_BIN = ROOT / "bin" / ("ano-agents" if (ROOT / "bin" / "ano-agents").is_file() else "caelestia-agents")


def _load_agents():
    loader = importlib.machinery.SourceFileLoader("agents_under_test", str(AGENTS_BIN))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    assert spec is not None
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def _check_gemini_schema(node: dict) -> None:
    assert node.get("type") in {"OBJECT", "STRING", "INTEGER", "NUMBER", "BOOLEAN", "ARRAY"}
    if node["type"] == "OBJECT":
        props = node.get("properties")
        assert isinstance(props, dict) and len(props) > 0, f"OBJECT sans properties : {node}"
        for child in props.values():
            _check_gemini_schema(child)
    elif node["type"] == "ARRAY":
        assert isinstance(node.get("items"), dict), f"ARRAY sans items : {node}"
        _check_gemini_schema(node["items"])


def test_workspace_normalization():
    mod = _load_agents()
    assert mod._norm_ws("2") == "2"
    assert mod._norm_ws("bureau 2") == "2"
    assert mod._norm_ws("deuxième") == "2"
    assert mod._norm_ws("suivant") == "+1"
    assert mod._norm_ws("précédent") == "-1"
    assert mod._norm_ws("special") == "special"


def test_failure_detection():
    mod = _load_agents()
    assert mod._looks_like_failure("Aucune fenêtre ne correspond à '2'.") is True
    assert mod._looks_like_failure("Erreur hypr_orchestrator: introuvable") is True
    assert mod._looks_like_failure("Changement vers le bureau 2 non confirmé.") is True
    assert mod._looks_like_failure("Bureau actif confirmé : 2.") is False
    assert mod._looks_like_failure("Compilation terminée : 0 erreur.") is False


def test_native_tool_declarations_valid_for_gemini():
    mod = _load_agents()
    decls = mod._native_tool_declarations()
    names = {d["name"] for d in decls}
    for required in (
        "hypr_workspace",
        "hypr_windows",
        "shell_control",
        "system_control",
        "pc_screenshot",
        "pc_mouse",
        "pc_keyboard",
        "pc_act",
        "pc_wait",
        "agy_subagent",
        "run_shell",
        "agent_dispatch",
        "agent_set_model",
        "agent_list_models",
        "agent_send",
        "agent_close",
        "agent_detail",
        "memory_save",
        "memory_search",
    ):
        assert required in names, f"Outil natif manquant : {required}"
    send_decl = next(d for d in decls if d["name"] == "agent_send")
    assert "/set model" not in send_decl["description"]
    for d in decls:
        assert d.get("description")
        if "parameters" in d:
            _check_gemini_schema(d["parameters"])


def test_resolve_agy_models_and_efforts():
    mod = _load_agents()
    catalog = mod._AGY_FALLBACK_MODELS

    # Faute courante + effort en français ("hydrogent en effort moyen")
    r1 = mod.resolve_agent_model("agy", "hydrogent", "moyen", agy_models=catalog)
    assert r1["ok"] is True
    assert r1["display"] == "Gemini 4 Hydrogen (Medium)"
    assert r1["slug"] == "gemini-4-hydrogen-medium"
    assert r1["slash_cmd"] == "/model Gemini 4 Hydrogen (Medium)"

    # Tout dans le champ model
    r2 = mod.resolve_agent_model("agy", "hydrogen en effort moyen", "", agy_models=catalog)
    assert r2["ok"] is True and r2["slash_cmd"] == "/model Gemini 4 Hydrogen (Medium)"

    # Changement d'effort depuis un modèle déjà doté d'un effort entre parenthèses
    r3 = mod.resolve_agent_model("agy", "Gemini 4 Neon (High)", "faible", agy_models=catalog)
    assert r3["ok"] is True and r3["display"] == "Gemini 4 Neon (Low)"

    # XHigh vs modèles sans XHigh (Carbon -> High)
    r4 = mod.resolve_agent_model("agy", "neon", "xhigh", agy_models=catalog)
    assert r4["ok"] is True and r4["display"] == "Gemini 4 Neon (XHigh)"
    r5 = mod.resolve_agent_model("agy", "carbon", "max", agy_models=catalog)
    assert r5["ok"] is True and r5["display"] == "Gemini 4 Carbon (High)"

    # Claude Opus / Orchestrator / Flash
    r6 = mod.resolve_agent_model("agy", "opus", "high", agy_models=catalog)
    assert r6["ok"] is True and r6["display"] == "Claude Opus 5.5 (High)"
    r7 = mod.resolve_agent_model("agy", "orchestrator neon", "", agy_models=catalog)
    assert r7["ok"] is True and r7["display"] == "Orchestrator (Neon)"
    r8 = mod.resolve_agent_model("agy", "flash", "low", agy_models=catalog)
    assert r8["ok"] is True and r8["display"] == "Gemini 3.8 Flash (Low)"

    # Modèle inexistant -> échec propre
    bad = mod.resolve_agent_model("agy", "modele-imaginaire-xyz", "medium", agy_models=catalog)
    assert bad["ok"] is False


def test_parse_agy_models_output():
    mod = _load_agents()
    raw = "\r⠋ Fetching available models...\rgemini-4-hydrogen-medium       Gemini 4 Hydrogen (Medium)\ngemini-4-neon-high             Gemini 4 Neon (High)\n"
    parsed = mod._parse_agy_models_output(raw)
    assert parsed == [
        ("gemini-4-hydrogen-medium", "Gemini 4 Hydrogen (Medium)"),
        ("gemini-4-neon-high", "Gemini 4 Neon (High)"),
    ]


def test_other_engines_model_resolution_and_guardrails():
    mod = _load_agents()
    rc = mod.resolve_agent_model("claude", "opus", "moyen")
    assert rc["ok"] is True and rc["slash_cmd"] == "/model opus" and rc["effort"] == "medium"

    rx = mod.resolve_agent_model("codex", "gpt-5.6-terra", "haut")
    assert rx["ok"] is True and rx["slug"] == "gpt-5.6-terra" and rx["effort"] == "high"

    rp = mod.resolve_agent_model("copilot", "gpt-5.6-sol", "high")
    assert rp["ok"] is True and rp["slash_cmd"] == "/model gpt-5.6-sol"

    # Antigravity App (GUI Electron) : honnête (ne prétend pas avoir changé le menu déroulant)
    ag_res = mod.set_agent_model("hydrogen", effort="moyen", kind="antigravity")
    assert ag_res["ok"] is False
    assert "Gemini 4 Hydrogen (Medium)" in ag_res["detail"]


def test_sanitize_schema_handles_empty_objects_and_arrays():
    mod = _load_agents()
    bad_obj = mod._sanitize_schema({"type": "object", "properties": {}, "additionalProperties": True})
    assert bad_obj["type"] == "STRING"
    arr = mod._sanitize_schema({"type": "array"})
    assert arr["type"] == "ARRAY" and arr["items"]["type"] == "STRING"


def test_run_shell_blocks_catastrophic_commands():
    mod = _load_agents()
    ok, msg = mod.tool_run_shell("rm -rf /")
    assert ok is False
    assert "bloquée" in msg.lower()


def test_standalone_memory_roundtrip(tmp_path, monkeypatch):
    mod = _load_agents()
    monkeypatch.setattr(mod, "ANO_DIR", tmp_path / "absent-ano")
    monkeypatch.setattr(mod, "CHAT_HISTORY", tmp_path / "chat.json")
    ok, _ = mod.ano_memory_save("editeur", "Neovim", "preferences")
    assert ok is True
    found = mod.ano_memory_search("Neovim")
    assert "Neovim" in found


def test_models_catalog_structure_and_efforts(monkeypatch):
    mod = _load_agents()
    monkeypatch.setattr(mod, "list_agy_models", lambda force_refresh=False: list(mod._AGY_FALLBACK_MODELS))

    cat = mod.list_models_catalog("agy")
    assert cat["kind"] == "agy"
    assert cat["canApplyLive"] is True
    assert "high" in cat["efforts"]
    neon = next(g for g in cat["groups"] if g["base"] == "Gemini 4 Neon")
    assert "high" in neon["variants"] and "xhigh" in neon["variants"]

    ag_gui = mod.list_models_catalog("antigravity")
    assert ag_gui["canApplyLive"] is False

    cl = mod.list_models_catalog("claude")
    assert [g["slug"] for g in cl["groups"]] == ["opus", "sonnet", "haiku"]


def test_clean_terminal_screen_strips_ansi_and_caps_lines():
    mod = _load_agents()
    raw = "\x1b[32mOK\x1b[0m ligne 1\r\n\x1b]0;titre\x07ligne 2\n\n\n"
    txt, count = mod._clean_terminal_screen(raw, max_lines=50)
    assert txt == "OK ligne 1\nligne 2"
    assert count == 2


def test_git_file_diff_and_untracked_and_traversal_guard(tmp_path):
    import subprocess

    mod = _load_agents()
    subprocess.run(["git", "init", "-q", str(tmp_path)], check=True)
    subprocess.run(["git", "-C", str(tmp_path), "config", "user.email", "test@example.com"], check=True)
    subprocess.run(["git", "-C", str(tmp_path), "config", "user.name", "Test"], check=True)

    f = tmp_path / "demo.py"
    f.write_text("a = 1\nb = 2\n", encoding="utf-8")
    subprocess.run(["git", "-C", str(tmp_path), "add", "demo.py"], check=True)
    subprocess.run(["git", "-C", str(tmp_path), "commit", "-q", "-m", "init"], check=True)

    # Modification suivie + nouveau fichier non suivi
    f.write_text("a = 1\nb = 42\nc = 3\n", encoding="utf-8")
    (tmp_path / "notes.txt").write_text("bonjour\nligne 2\n", encoding="utf-8")

    entries = mod.git_status_entries(str(tmp_path))
    paths = {e["path"] for e in entries}
    assert "demo.py" in paths and "notes.txt" in paths

    d_tracked = mod.git_file_diff(str(tmp_path), "demo.py")
    assert d_tracked["ok"] is True
    assert d_tracked["added"] >= 2 and d_tracked["removed"] >= 1
    assert any(ln["kind"] == "add" and "b = 42" in ln["text"] for ln in d_tracked["lines"])

    d_untracked = mod.git_file_diff(str(tmp_path), "notes.txt")
    assert d_untracked["ok"] is True and d_untracked["untracked"] is True
    assert d_untracked["added"] == 2

    d_escape = mod.git_file_diff(str(tmp_path), "../etc/passwd")
    assert d_escape["ok"] is False


def test_agent_detail_targeted_skips_full_snapshot(tmp_path, monkeypatch):
    mod = _load_agents()

    def _boom(_state):
        raise AssertionError("snapshot() ne doit pas être appelé en mode ciblé")

    monkeypatch.setattr(mod, "snapshot", _boom)
    det = mod.agent_detail("agy:inexistant", kind="agy", cwd=str(tmp_path), pid=0)
    assert det["id"] == "agy:inexistant"
    assert isinstance(det["events"], list) and isinstance(det["gitFiles"], list)


def test_canvas_layout_persistence_and_clamping(tmp_path, monkeypatch):
    mod = _load_agents()
    monkeypatch.setattr(mod, "LAYOUT_FILE", tmp_path / "layout.json")
    assert mod.load_canvas_layout()["zoom"] == 1.0

    ok = mod.save_canvas_layout({"offsets": {"a1": {"dx": 42.5, "dy": -12.3}}, "panX": 18, "panY": -9, "zoom": 9.9})
    assert ok["ok"] is True
    loaded = mod.load_canvas_layout()
    assert loaded["offsets"]["a1"] == {"dx": 42.5, "dy": -12.3}
    assert loaded["panX"] == 18.0 and loaded["panY"] == -9.0
    assert loaded["zoom"] == 1.4


def test_swarm_dispatch_isolated_git_worktrees(tmp_path, monkeypatch):
    import subprocess

    mod = _load_agents()
    repo = tmp_path / "demo_repo"
    repo.mkdir()
    subprocess.run(["git", "init", "-q", str(repo)], check=True)
    subprocess.run(["git", "-C", str(repo), "config", "user.email", "test@example.com"], check=True)
    subprocess.run(["git", "-C", str(repo), "config", "user.name", "Test"], check=True)
    (repo / "README.md").write_text("hello\n", encoding="utf-8")
    subprocess.run(["git", "-C", str(repo), "add", "README.md"], check=True)
    subprocess.run(["git", "-C", str(repo), "commit", "-q", "-m", "init"], check=True)

    monkeypatch.setattr(mod, "HOME", tmp_path)
    calls = []
    monkeypatch.setattr(mod, "dispatch_agent", lambda k, c, p, model="", effort="": calls.append((k, c, p)))

    res = mod.swarm_dispatch(
        str(repo),
        [
            {"kind": "claude", "role": "Implémentation", "prompt": "Fais A"},
            {"kind": "codex", "role": "Revue", "prompt": "Relis A"},
        ],
        isolate_worktree=True,
    )
    assert res["ok"] is True
    assert res["count"] == 2
    assert res["isolated"] == 2
    assert len(calls) == 2
    assert calls[0][1] != calls[1][1]
    assert Path(calls[0][1], "README.md").is_file()
    assert Path(calls[1][1], "README.md").is_file()


def test_commander_stream_emits_done_event_and_badge_meta(capsys):
    import json

    mod = _load_agents()
    meta = mod._extract_badge_meta("agent_send", {"agent_id": "agy:1234", "kind": "agy"})
    assert meta == {"agent_id": "agy:1234", "kind": "agy"}
    assert "CODEX" in mod._friendly_tool_start("agent_dispatch", {"kind": "codex"})

    res = mod.commander("", stream=True)
    assert res["ok"] is False
    out = capsys.readouterr().out.strip().splitlines()
    assert len(out) == 1
    ev = json.loads(out[0])
    assert ev["event"] == "done" and ev["ok"] is False


def test_worktrees_list_remove_and_guard(tmp_path, monkeypatch):
    import subprocess

    mod = _load_agents()
    repo = tmp_path / "repo_wt"
    repo.mkdir()
    subprocess.run(["git", "init", "-q", str(repo)], check=True)
    subprocess.run(["git", "-C", str(repo), "config", "user.email", "test@example.com"], check=True)
    subprocess.run(["git", "-C", str(repo), "config", "user.name", "Test"], check=True)
    (repo / "a.txt").write_text("1\n", encoding="utf-8")
    subprocess.run(["git", "-C", str(repo), "add", "a.txt"], check=True)
    subprocess.run(["git", "-C", str(repo), "commit", "-q", "-m", "init"], check=True)

    monkeypatch.setattr(mod, "HOME", tmp_path)
    created = mod.create_agent_worktree(str(repo), "claude", suffix="t1")
    assert created["ok"] is True

    listed = mod.list_worktrees(str(repo))
    assert len(listed) == 1 and listed[0]["branch"] == created["branch"]

    # Garde-fou : impossible de supprimer hors du cache ~/.cache/ano-shell/worktrees
    refused = mod.remove_worktree(str(repo), str(repo))
    assert refused["ok"] is False

    removed = mod.remove_worktree(str(repo), created["cwd"])
    assert removed["ok"] is True
    assert mod.list_worktrees(str(repo)) == []


def test_broadcast_and_stop_all_working(monkeypatch):
    mod = _load_agents()
    fake_agents = [
        {"id": "agy:1", "kind": "agy", "project": "p", "cwd": "/tmp/p", "alive": True, "surface": "cli", "pid": 99901, "status": "working", "canStop": True},
        {"id": "claude:2", "kind": "claude", "project": "p", "cwd": "/tmp/p", "alive": True, "surface": "cli", "pid": 99902, "status": "idle", "canStop": True},
        {"id": "ag:3", "kind": "antigravity", "project": "p", "cwd": "/tmp/p", "alive": True, "surface": "gui", "pid": 99903, "status": "working", "canStop": False},
    ]
    monkeypatch.setattr(mod, "snapshot", lambda _s: {"agents": fake_agents, "perms": []})

    sent_log = []
    monkeypatch.setattr(mod, "send_to_agent", lambda aid, msg: (sent_log.append((aid, msg)) or {"ok": True, "detail": "ok"}))
    br = mod.broadcast_to_agents("/compact")
    assert br["ok"] is True and br["sent"] == 2 and br["total"] == 2
    assert [x[0] for x in sent_log] == ["agy:1", "claude:2"]

    killed = []
    monkeypatch.setattr(mod.os, "kill", lambda pid, sig: killed.append((pid, sig)))
    st = mod.stop_all_working()
    assert st["ok"] is True and st["stopped"] == 1
    assert killed[0][0] == 99901


def test_computer_use_coords_grid_prune_and_antigravity_guard(tmp_path, monkeypatch):
    import base64
    import io

    from PIL import Image

    mod = _load_agents()

    # Conversion bidirectionnelle 0..1000 <-> pixels logiques (HiDPI + offset moniteur)
    mon = {"name": "eDP-1", "x": 100, "y": 50, "width": 3840, "height": 2160, "scale": 2.0, "logical_w": 1920, "logical_h": 1080}
    px, py = mod._norm_to_px(500, 500, mon)
    assert abs(px - (100 + 960)) <= 1
    assert abs(py - (50 + 540)) <= 1
    nx, ny = mod._px_to_norm(px, py, mon)
    assert abs(nx - 500) <= 1 and abs(ny - 500) <= 1

    # Zone zoom valide / invalide
    assert mod._parse_norm_region("100, 200, 500, 600") == (100.0, 200.0, 500.0, 600.0)
    assert mod._parse_norm_region("100,200,105,205") is None

    # Rendu capture avec grille et zoom (JPEG valide)
    img = Image.new("RGB", (1920, 1080), (24, 28, 40))
    raw_buf = io.BytesIO()
    img.save(raw_buf, format="JPEG")
    b64, size = mod._render_screenshot_b64(raw_buf.getvalue(), grid=True, region=(0.0, 0.0, 500.0, 500.0))
    assert size is not None and size[0] <= 1280
    decoded = base64.b64decode(b64)
    assert decoded[:2] == b"\xff\xd8"

    # Élagage des vieilles captures dans l'historique Gemini
    contents = [
        {"role": "user", "parts": [{"inlineData": {"mimeType": "image/jpeg", "data": "img1"}}]},
        {"role": "user", "parts": [{"inlineData": {"mimeType": "image/jpeg", "data": "img2"}}]},
        {"role": "user", "parts": [{"inlineData": {"mimeType": "image/jpeg", "data": "img3"}}]},
    ]
    mod._prune_old_images(contents, keep=1)
    assert "text" in contents[0]["parts"][0]
    assert "text" in contents[1]["parts"][0]
    assert "inlineData" in contents[2]["parts"][0]

    # Antigravity App : agent_dispatch ne prétend plus avoir envoyé le message, et guide vers pc_screenshot
    focused = []
    monkeypatch.setattr(mod, "_find_hypr_window", lambda t: {"address": "0xabc", "class": "antigravity"})
    monkeypatch.setattr(mod, "_hypr_dispatch", lambda lua="", leg="": (focused.append(leg) or (True, "ok")))
    ok, out, btype, _lbl = mod._execute_commander_call(
        "agent_dispatch",
        {"kind": "antigravity", "cwd": str(tmp_path), "prompt": "salut"},
        {"agents_by_id": {}, "default_cwd": str(tmp_path)},
    )
    assert ok is True and btype == "dispatch"
    assert focused == ["focuswindow address:0xabc"]
    assert "pc_screenshot" in out and "PAS encore" in out

    # Résolution automatique YDOTOOL_SOCKET
    fake_sock = tmp_path / ".ydotool_socket"
    fake_sock.write_text("", encoding="utf-8")
    monkeypatch.setenv("XDG_RUNTIME_DIR", str(tmp_path))
    monkeypatch.delenv("YDOTOOL_SOCKET", raising=False)
    env = mod._input_env()
    assert env.get("YDOTOOL_SOCKET") == str(fake_sock)


def test_pc_act_batch_and_agy_subagent_stream_json(tmp_path, monkeypatch):
    import io
    import json

    mod = _load_agents()

    # 1. Parsing tabulations sur `agy models`
    tab_raw = "gemini-4-neon-high\tGemini 4 Neon (High)\ngemini-4-hydrogen-low\tGemini 4 Hydrogen (Low)\n"
    assert mod._parse_agy_models_output(tab_raw) == [
        ("gemini-4-neon-high", "Gemini 4 Neon (High)"),
        ("gemini-4-hydrogen-low", "Gemini 4 Hydrogen (Low)"),
    ]

    # 2. Profils rapides Computer Use (Gemini 3 Flash minimal + 2.5 Flash-Lite en tête)
    fast_names = [m for m, _ in mod._GEMINI_FAST_PROFILES]
    assert fast_names[0] == "gemini-3-flash-preview"
    assert "gemini-2.5-flash-lite" in fast_names[:2]

    # 3. Séquence batch `pc_act` en 1 appel
    ops = []
    monkeypatch.setattr(mod, "_ensure_desktop_visible", lambda _ctx: None)
    monkeypatch.setattr(mod, "tool_pc_mouse", lambda **kw: (ops.append(("mouse", kw["action"], kw["x"], kw["y"])) or (True, "ok")))
    monkeypatch.setattr(mod, "tool_pc_keyboard", lambda **kw: (ops.append(("kbd", kw["action"], kw["text"], kw["press_enter"])) or (True, "ok")))
    monkeypatch.setattr(mod, "tool_pc_screenshot", lambda **kw: (ops.append(("shot",)) or (True, "capture OK")))

    ok_b, out_b = mod.tool_pc_act(
        steps=[
            {"op": "click", "x": 400, "y": 800},
            {"op": "wait", "ms": 30},
            {"op": "type", "text": "salut", "press_enter": True},
        ],
        capture_after=True,
        ctx_state={},
    )
    assert ok_b is True
    assert "3 étape(s)" in out_b and "capture OK" in out_b
    assert ops == [("mouse", "click", 400, 800), ("kbd", "type", "salut", True), ("shot",)]

    # 4. Sous-agent officiel `agy_subagent` (stream-json NDJSON)
    ndjson_lines = [
        json.dumps({"event": "init", "conversation_id": "conv-abc-123456", "init": {"model": "gemini-4-hydrogen-medium"}}),
        json.dumps({"event": "tool_use", "name": "view_file", "input": {"Path": "bin/ano-agents"}}),
        json.dumps({
            "event": "result",
            "result": {
                "conversation_id": "conv-abc-123456",
                "status": "OK",
                "response": "Audit terminé : tout est propre.",
                "duration_seconds": 6.4,
                "usage": {"total_tokens": 1240},
            },
        }),
    ]

    class _FakeProc:
        returncode = 0

        def __init__(self):
            self.stdout = io.StringIO("\n".join(ndjson_lines) + "\n")
            self.stderr = io.StringIO("")

        def wait(self, timeout=5):
            return 0

        def terminate(self):
            pass

        def kill(self):
            pass

    launched_cmds = []
    monkeypatch.setattr(mod.shutil, "which", lambda n: "/usr/bin/agy" if n == "agy" else None)
    monkeypatch.setattr(mod, "list_agy_models", lambda force_refresh=False: list(mod._AGY_FALLBACK_MODELS))
    monkeypatch.setattr(mod.subprocess, "Popen", lambda cmd, **kw: (launched_cmds.append(cmd) or _FakeProc()))

    emitted = []
    monkeypatch.setattr(mod, "_emit_stream", lambda ev: emitted.append(ev))
    ctx = {"stream": True}
    ok_a, out_a, meta_a = mod.tool_agy_subagent(
        task="Audite le dépôt",
        cwd=str(tmp_path),
        model="hydrogen",
        effort="medium",
        mode="plan",
        ctx_state=ctx,
    )
    assert ok_a is True
    assert "Audit terminé" in out_a
    assert "conv-abc-123456" in out_a
    assert meta_a["conversation_id"] == "conv-abc-123456"
    assert meta_a["agent_id"] == "agy:conv-abc-123"
    assert ctx["last_agy_conv_id"] == "conv-abc-123456"
    assert "--output-format" in launched_cmds[0] and "stream-json" in launched_cmds[0]
    assert "-p" in launched_cmds[0] and "Audite le dépôt" in launched_cmds[0]
    assert any(e.get("event") == "status" for e in emitted)


def test_pc_act_stops_before_blind_second_click_and_hover_captures(monkeypatch):
    import io

    from PIL import Image

    mod = _load_agents()

    # Réticule curseur sur capture sans erreur
    img = Image.new("RGB", (1920, 1080), (20, 24, 34))
    buf = io.BytesIO()
    img.save(buf, format="JPEG")
    b64, size = mod._render_screenshot_b64(buf.getvalue(), grid=True, cursor_norm=(55, 602))
    assert b64 and size and size[0] == 1152

    # Garde-fou anti-actions aveugles : 2 clics distincts + type -> s'arrête après le 1er clic et capture !
    real_mouse = mod.tool_pc_mouse
    events = []
    monkeypatch.setattr(mod, "_ensure_desktop_visible", lambda _ctx: None)
    monkeypatch.setattr(mod, "tool_pc_mouse", lambda **kw: (events.append(("mouse", kw["action"], kw["x"], kw["y"])) or (True, "ok")))
    monkeypatch.setattr(mod, "tool_pc_keyboard", lambda **kw: (events.append(("kbd", kw["text"])) or (True, "ok")))
    monkeypatch.setattr(mod, "tool_pc_screenshot", lambda **kw: (events.append(("shot",)) or (True, "capture OK")))

    ok, out = mod.tool_pc_act(
        steps=[
            {"op": "click", "x": 80, "y": 100},
            {"op": "click", "x": 500, "y": 850},
            {"op": "type", "text": "deo-dub"},
            {"op": "type", "text": "bonjour"},
        ],
        capture_after=True,
        ctx_state={},
    )
    assert ok is True
    assert "Pause de vérification visuelle" in out
    assert events == [("mouse", "click", 80, 100), ("shot",)]

    # Hover dans tool_pc_mouse déclenche wiggle XWayland + capture auto
    hover_ops = []
    monkeypatch.setattr(mod, "tool_pc_mouse", real_mouse)
    monkeypatch.setattr(mod, "_active_monitor", lambda: {"name": "eDP-1", "x": 0, "y": 0, "width": 1920, "height": 1080, "scale": 1.0, "logical_w": 1920, "logical_h": 1080})
    monkeypatch.setattr(mod, "_pc_move_cursor", lambda px, py: (hover_ops.append(("move", px, py)) or (True, "ok")))
    monkeypatch.setattr(mod, "_ydotool_run", lambda args, **kw: (hover_ops.append(("yd", tuple(args))) or (True, "ok")))
    ok_h, out_h = mod.tool_pc_mouse(action="hover", x=55, y=602, ctx_state={})
    assert ok_h is True and "Survol (hover)" in out_h and "capture OK" in out_h
    assert hover_ops[0][0] == "move"
    assert ("yd", ("mousemove", "--", "1", "0")) in hover_ops
