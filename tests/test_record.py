"""Tests ciblés du système d'enregistrement d'écran (ano_shell.record)."""

from __future__ import annotations

import subprocess
from argparse import Namespace
from pathlib import Path
from unittest import mock

import pytest
from ano_shell import main as cli_main
from ano_shell import record as rec


def test_cli_record_flags() -> None:
    parser = cli_main.build_parser()
    for argv in (
        ["record", "-s", "-m", "-c", "--start"],
        ["record", "-r", "800x600+10+20", "--start"],
        ["record", "--stop"],
        ["record", "-p"],
        ["record", "--status"],
    ):
        ns = parser.parse_args(argv)
        assert ns.command == "record"


def test_filter_extra_args_audio_only_flags() -> None:
    extra = ["-k", "h264", "-ac", "aac", "-ab", "192", "-fm", "cfr"]
    assert rec._filter_extra_args(extra, has_audio=True) == extra
    assert rec._filter_extra_args(extra, has_audio=False) == ["-k", "h264", "-fm", "cfr"]


def test_pick_region_rounds_to_even_and_handles_cancel() -> None:
    region, rect = rec._pick_region("801x503+10+20") or ("", (0, 0, 0, 0))
    assert region == "800x502+10+20"
    assert rect == (10, 20, 800, 502)

    with mock.patch("shutil.which", return_value="/usr/bin/slurp"), mock.patch(
        "subprocess.check_output", side_effect=subprocess.CalledProcessError(1, "slurp")
    ) as mock_out:
        assert rec._pick_region("slurp") is None
        assert mock_out.call_args.kwargs.get("stdin") is subprocess.DEVNULL


def test_record_lifecycle_start_pause_stop_and_restart(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    rec_dir = tmp_path / "ENREGISTREMENTS ECRAN"
    state_dir = tmp_path / "state"
    monkeypatch.setattr(rec, "recordings_dir", rec_dir)
    monkeypatch.setattr(rec, "recording_state_path", state_dir / "state.json")
    monkeypatch.setattr(rec, "recording_lock_path", state_dir / "record.lock")
    monkeypatch.setattr(rec, "recording_log_path", state_dir / "gsr.log")
    monkeypatch.setattr(rec, "recording_notif_path", state_dir / "notifid.txt")
    monkeypatch.setattr(rec, "recording_path", state_dir / "recording.mp4")

    active_pids: list[int] = []
    launched_cmds: list[list[str]] = []
    copied: list[Path] = []
    notified_saved: list[Path] = []
    sent_signals: list[tuple[int, int]] = []
    next_pid = 40000

    class FakeProc:
        def __init__(self, cmd: list[str], **_kwargs: object) -> None:
            nonlocal next_pid
            next_pid += 1
            self.pid = next_pid
            self.returncode = None
            launched_cmds.append(cmd)
            out_idx = cmd.index("-o") + 1
            Path(cmd[out_idx]).write_bytes(b"fake-mp4-data")
            active_pids.append(self.pid)

        def wait(self, _timeout: float | None = None) -> int:
            raise subprocess.TimeoutExpired(cmd="gpu-screen-recorder", timeout=0.8)

    def fake_kill(pid: int, sig: int) -> None:
        sent_signals.append((pid, sig))
        if sig == rec.signal.SIGINT and pid in active_pids:
            active_pids.remove(pid)

    monkeypatch.setattr(rec.shutil, "which", lambda name: f"/usr/bin/{name}")
    monkeypatch.setattr(rec, "message", lambda _cmd: [{"name": "eDP-1", "focused": True, "refreshRate": 60.0}])
    monkeypatch.setattr(rec, "get_config", lambda: {"record": {"extraArgs": ["-k", "h264", "-ac", "aac", "-ab", "192"]}})
    monkeypatch.setattr(rec.subprocess, "Popen", FakeProc)
    monkeypatch.setattr(rec, "_recorder_pids", lambda: list(active_pids))
    monkeypatch.setattr(rec, "_is_recorder_pid", lambda pid: pid in active_pids)
    monkeypatch.setattr(rec.os, "kill", fake_kill)
    monkeypatch.setattr(rec, "notify", lambda *_args: "42")
    monkeypatch.setattr(rec, "close_notification", lambda _nid: None)
    monkeypatch.setattr(rec, "_copy_video_uri", lambda p: copied.append(p))
    monkeypatch.setattr(rec, "_spawn_saved_notifier", lambda p: notified_saved.append(p))

    # 1er enregistrement : son + micro + copie presse-papiers
    start_args = Namespace(region=None, sound=True, mic=True, pause=False, clipboard=True, start=True, stop=False, status=False, notify_saved="")
    assert rec.run_record(start_args) == 0
    assert "-a" in launched_cmds[0]
    assert "default_output|default_input" in launched_cmds[0]
    st1 = rec._load_state()
    assert st1["running"] is True
    assert st1["paused"] is False
    assert st1["clipboard"] is True
    assert st1["started_at"] > 0

    # Pause puis reprise
    pause_args = Namespace(region=None, sound=False, mic=False, pause=True, clipboard=False, start=False, stop=False, status=False, notify_saved="")
    assert rec.run_record(pause_args) == 0
    st_paused = rec._load_state()
    assert st_paused["paused"] is True
    assert st_paused["paused_at"] > 0

    assert rec.run_record(pause_args) == 0
    st_resumed = rec._load_state()
    assert st_resumed["paused"] is False
    assert st_resumed["paused_at"] == 0.0

    # Arrêt : copie presse-papiers respectée même sans -c passé au stop, état remis à zéro
    stop_args = Namespace(region=None, sound=False, mic=False, pause=False, clipboard=False, start=False, stop=True, status=False, notify_saved="")
    assert rec.run_record(stop_args) == 0
    st_stopped = rec._load_state()
    assert st_stopped["running"] is False
    assert st_stopped["paused"] is False
    assert st_stopped["started_at"] == 0.0
    assert len(copied) == 1
    assert copied[0].exists()
    assert len(notified_saved) == 1

    # 2e enregistrement immédiat sans audio : filtre -ac/-ab et nouveau fichier distinct
    start2_args = Namespace(region=None, sound=False, mic=False, pause=False, clipboard=False, start=True, stop=False, status=False, notify_saved="")
    assert rec.run_record(start2_args) == 0
    assert "-ac" not in launched_cmds[1]
    assert "-ab" not in launched_cmds[1]
    st2 = rec._load_state()
    assert st2["running"] is True
    assert st2["final_path"] != str(copied[0])

    assert rec.run_record(stop_args) == 0
    assert len(list(rec_dir.glob("recording_*.mp4"))) == 2
