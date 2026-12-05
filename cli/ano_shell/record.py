"""Enregistrement vidéo d'écran via gpu-screen-recorder.

Garantit un cycle de vie sans conflit ni dérive de chronomètre :
- Verrou exclusif (`flock`) sur les transitions démarrage / pause / arrêt.
- État unique écrit atomiquement dans `state.json` (surveillé par `Recorder.qml`).
- Fichier temporaire caché (`.recording_*.tmp.mp4`) dans `recordings_dir` puis renommage
  atomique à l'arrêt : zéro écrasement, zéro capture partielle visible par `drive-sync`.
- Prise en charge complète : plein écran, zone (`slurp`), son système (`-s`), micro (`-m`),
  mixage audio `default_output|default_input`, pause/reprise (`-p`), copie presse-papiers (`-c`).
"""

from __future__ import annotations

import contextlib
import fcntl
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import time
from argparse import Namespace
from collections.abc import Iterator
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

from ano_shell.hypr import message
from ano_shell.i18n import tr
from ano_shell.notify import close_notification, notify
from ano_shell.paths import (
    atomic_dump,
    get_config,
    load_json,
    recording_lock_path,
    recording_log_path,
    recording_notif_path,
    recording_path,
    recording_state_path,
    recordings_dir,
)

RECORDER = "gpu-screen-recorder"
AUDIO_ONLY_FLAGS = {"-ac", "-ab"}


def _default_state() -> dict[str, Any]:
    return {
        "running": False,
        "paused": False,
        "pid": 0,
        "started_at": 0.0,
        "paused_at": 0.0,
        "paused_total": 0.0,
        "tmp_path": "",
        "final_path": "",
        "clipboard": False,
        "sound": False,
        "mic": False,
        "region": False,
        "last_saved": "",
        "last_error": "",
    }


def _load_state() -> dict[str, Any]:
    base = _default_state()
    raw = load_json(recording_state_path, {})
    if isinstance(raw, dict):
        base.update(raw)
    return base


def _save_state(state: dict[str, Any]) -> None:
    atomic_dump(recording_state_path, state)


@contextlib.contextmanager
def _lock() -> Iterator[None]:
    recording_lock_path.parent.mkdir(parents=True, exist_ok=True)
    with recording_lock_path.open("a+", encoding="utf-8") as fh:
        fcntl.flock(fh.fileno(), fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(fh.fileno(), fcntl.LOCK_UN)


def _is_recorder_pid(pid: int) -> bool:
    if pid <= 0:
        return False
    proc = Path(f"/proc/{pid}")
    try:
        stat = (proc / "stat").read_text(encoding="utf-8", errors="ignore")
        state = stat.rsplit(")", 1)[1].split()[0]
        if state == "Z":
            return False
        cmdline = (proc / "cmdline").read_bytes()
    except (OSError, IndexError):
        return False
    if not cmdline:
        return False
    argv0 = cmdline.split(b"\x00", 1)[0].decode("utf-8", "ignore")
    return os.path.basename(argv0) == RECORDER


def _recorder_pids() -> list[int]:
    pids: list[int] = []
    try:
        entries = os.listdir("/proc")
    except OSError:
        return pids
    for entry in entries:
        if entry.isdigit():
            pid = int(entry)
            if _is_recorder_pid(pid):
                pids.append(pid)
    return pids


def _running() -> bool:
    return bool(_recorder_pids())


def _intersects(a: tuple[int, int, int, int], b: tuple[int, int, int, int]) -> bool:
    return a[0] < b[0] + b[2] and a[0] + a[2] > b[0] and a[1] < b[1] + b[3] and a[1] + a[3] > b[1]


def _last_log_line() -> str:
    try:
        lines = [ln.strip() for ln in recording_log_path.read_text(encoding="utf-8", errors="replace").splitlines() if ln.strip()]
        return lines[-1][:180] if lines else ""
    except OSError:
        return ""


def _unique_paths() -> tuple[Path, Path]:
    recordings_dir.mkdir(parents=True, exist_ok=True)
    ts = datetime.now(tz=UTC).astimezone().strftime("%Y%m%d_%H-%M-%S")
    final_path = recordings_dir / f"recording_{ts}.mp4"
    suffix = 1
    while final_path.exists():
        final_path = recordings_dir / f"recording_{ts}_{suffix}.mp4"
        suffix += 1
    tmp_path = recordings_dir / f".{final_path.stem}.tmp.mp4"
    return tmp_path, final_path


def _filter_extra_args(extra: list[Any], *, has_audio: bool) -> list[str]:
    out: list[str] = []
    items = [str(x) for x in extra]
    i = 0
    while i < len(items):
        tok = items[i]
        if not has_audio and tok in AUDIO_ONLY_FLAGS:
            i += 2
            continue
        out.append(tok)
        i += 1
    return out


def _finalize_file(state: dict[str, Any]) -> Path | None:
    """Déplace le fichier temporaire (ou l'ancien recording.mp4) vers sa destination finale."""
    candidates: list[Path] = []
    if state.get("tmp_path"):
        candidates.append(Path(str(state["tmp_path"])))
    if recording_path not in candidates:
        candidates.append(recording_path)

    src = next((p for p in candidates if p.exists()), None)
    if src is None:
        return None
    try:
        if src.stat().st_size <= 0:
            src.unlink(missing_ok=True)
            return None
    except OSError:
        return None

    final_raw = str(state.get("final_path") or "")
    if final_raw:
        final_path = Path(final_raw)
        final_path.parent.mkdir(parents=True, exist_ok=True)
        if final_path.exists():
            _, final_path = _unique_paths()
    else:
        _, final_path = _unique_paths()

    try:
        os.replace(src, final_path)
    except OSError:
        shutil.move(str(src), str(final_path))
    return final_path


def _close_start_notif() -> None:
    try:
        close_notification(recording_notif_path.read_text(encoding="utf-8"))
        recording_notif_path.unlink(missing_ok=True)
    except OSError:
        pass


def _copy_video_uri(path: Path) -> None:
    if not shutil.which("wl-copy"):
        return
    uri = path.resolve().as_uri() + "\n"
    subprocess.run(["wl-copy", "--type", "text/uri-list"], input=uri.encode("utf-8"), check=False)


def _notify_saved(video_path: str) -> int:
    path = Path(video_path)
    if not path.exists():
        return 0
    action = notify(
        f"--action=watch={tr('Regarder', 'Watch')}",
        f"--action=open={tr('Ouvrir', 'Open')}",
        f"--action=delete={tr('Supprimer', 'Delete')}",
        tr("Enregistrement terminé", "Recording finished"),
        tr(f"Sauvegardé dans {path}", f"Saved to {path}"),
    )
    if action == "watch":
        subprocess.Popen(["xdg-open", str(path)], start_new_session=True)
    elif action == "open":
        subprocess.Popen(["xdg-open", str(path.parent)], start_new_session=True)
    elif action == "delete":
        path.unlink(missing_ok=True)
    return 0


def _spawn_saved_notifier(path: Path) -> None:
    subprocess.Popen(
        [sys.executable, "-m", "ano_shell.main", "record", "--notify-saved", str(path)],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )


def _reconcile_locked() -> dict[str, Any]:
    state = _load_state()
    pids = _recorder_pids()
    pid = int(state.get("pid") or 0)
    alive_pid = pid if _is_recorder_pid(pid) else (pids[0] if pids else 0)

    if alive_pid:
        changed = False
        if not state.get("running") or state.get("pid") != alive_pid:
            state["running"] = True
            state["pid"] = alive_pid
            if not state.get("started_at"):
                state["started_at"] = time.time()
            changed = True
        if changed or not recording_state_path.exists():
            _save_state(state)
        return state

    # Plus aucun gpu-screen-recorder actif
    changed = False
    if state.get("running") or state.get("paused") or state.get("pid"):
        saved = _finalize_file(state)
        _close_start_notif()
        state["running"] = False
        state["paused"] = False
        state["pid"] = 0
        state["started_at"] = 0.0
        state["paused_at"] = 0.0
        state["paused_total"] = 0.0
        state["tmp_path"] = ""
        state["final_path"] = ""
        state["clipboard"] = False
        if saved is not None:
            state["last_saved"] = str(saved)
        changed = True
    if changed or not recording_state_path.exists():
        _save_state(state)
    return state


def run_record(args: Namespace) -> int:
    notify_path = getattr(args, "notify_saved", "")
    if notify_path:
        return _notify_saved(notify_path)

    if getattr(args, "status", False):
        with _lock():
            state = _reconcile_locked()
        print(json.dumps(state, ensure_ascii=False))
        return 0

    if args.pause:
        return _toggle_pause()

    if getattr(args, "stop", False):
        return _stop(args)

    if getattr(args, "start", False):
        return _start(args)

    # Mode bascule (raccourcis clavier) : arrête si actif, sinon démarre
    if _running():
        return _stop(args)
    return _start(args)


def _toggle_pause() -> int:
    with _lock():
        state = _reconcile_locked()
        pid = int(state.get("pid") or 0)
        if not state.get("running") or not pid:
            return 1
        try:
            os.kill(pid, signal.SIGUSR2)
        except ProcessLookupError:
            _reconcile_locked()
            return 1
        now = time.time()
        if state.get("paused"):
            paused_at = float(state.get("paused_at") or now)
            state["paused"] = False
            state["paused_total"] = float(state.get("paused_total") or 0.0) + max(0.0, now - paused_at)
            state["paused_at"] = 0.0
        else:
            state["paused"] = True
            state["paused_at"] = now
        _save_state(state)
    return 0


def _pick_region(region_arg: str) -> tuple[str, tuple[int, int, int, int]] | None:
    if region_arg == "slurp":
        if not shutil.which("slurp"):
            notify(
                tr("Échec de l'enregistrement", "Recording failed"),
                tr("slurp est requis pour la sélection de zone.", "slurp is required for region selection."),
            )
            return None
        try:
            region = subprocess.check_output(
                ["slurp", "-f", "%wx%h+%x+%y"],
                stdin=subprocess.DEVNULL,
                text=True,
                stderr=subprocess.DEVNULL,
            ).strip()
        except (OSError, subprocess.CalledProcessError):
            # Sélection annulée à la touche Échap : sortie propre sans erreur
            return None
    else:
        region = region_arg.strip()

    m = re.match(r"^(\d+)x(\d+)\+(-?\d+)\+(-?\d+)$", region)
    if not m:
        raise ValueError(f"Invalid region: {region}")
    w, h, x, y = map(int, m.groups())
    # H.264 yuv420 exige des dimensions paires
    w = max(2, w - (w % 2))
    h = max(2, h - (h % 2))
    return f"{w}x{h}+{x}+{y}", (x, y, w, h)


def _start(args: Namespace) -> int:
    if not shutil.which(RECORDER):
        notify(
            tr("Échec de l'enregistrement", "Recording failed"),
            tr(f"{RECORDER} est introuvable.", f"{RECORDER} not found."),
        )
        return 1

    # Sélection de zone avant le verrou pour ne pas bloquer l'état pendant slurp
    picked_region: tuple[str, tuple[int, int, int, int]] | None = None
    if args.region:
        picked_region = _pick_region(args.region)
        if picked_region is None:
            return 0

    with _lock():
        state = _reconcile_locked()
        if state.get("running"):
            return 0

        rec_args = ["-w"]
        monitors = message("monitors") or []
        if picked_region is not None:
            region_str, rect = picked_region
            max_rr = 60
            for mon in monitors:
                if _intersects((mon["x"], mon["y"], mon["width"], mon["height"]), rect):
                    max_rr = max(max_rr, round(mon["refreshRate"]))
            rec_args += ["region", "-region", region_str, "-f", str(max_rr)]
        else:
            focused = next((m for m in monitors if m.get("focused")), None)
            if focused and focused.get("name"):
                rr = max(30, round(focused.get("refreshRate") or 60))
                rec_args += [str(focused["name"]), "-f", str(rr)]
            else:
                rec_args += ["screen", "-f", "60"]

        sound = bool(args.sound)
        mic = bool(getattr(args, "mic", False))
        if sound and mic:
            rec_args += ["-a", "default_output|default_input"]
        elif sound:
            rec_args += ["-a", "default_output"]
        elif mic:
            rec_args += ["-a", "default_input"]

        cfg = get_config()
        extra = cfg.get("record", {}).get("extraArgs", [])
        if isinstance(extra, list):
            rec_args += _filter_extra_args(extra, has_audio=(sound or mic))

        tmp_path, final_path = _unique_paths()
        recording_log_path.parent.mkdir(parents=True, exist_ok=True)
        with recording_log_path.open("wb") as log_fh:
            proc = subprocess.Popen(
                [RECORDER, *rec_args, "-o", str(tmp_path)],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=log_fh,
                start_new_session=True,
            )

        try:
            rc = proc.wait(0.8)
        except subprocess.TimeoutExpired:
            rc = None

        if rc is not None:
            tmp_path.unlink(missing_ok=True)
            detail = _last_log_line()
            state["running"] = False
            state["paused"] = False
            state["pid"] = 0
            state["last_error"] = detail or f"exit {rc}"
            _save_state(state)
            msg = (
                tr(f"{RECORDER} s'est arrêté (code {rc}) : {detail}", f"{RECORDER} exited with code {rc}: {detail}")
                if detail
                else tr(f"{RECORDER} s'est arrêté (code {rc}).", f"{RECORDER} exited with code {rc}.")
            )
            notify(tr("Échec de l'enregistrement", "Recording failed"), msg)
            return rc if rc != 0 else 1

        now = time.time()
        new_state = _default_state()
        new_state.update(
            {
                "running": True,
                "paused": False,
                "pid": proc.pid,
                "started_at": now,
                "paused_at": 0.0,
                "paused_total": 0.0,
                "tmp_path": str(tmp_path),
                "final_path": str(final_path),
                "clipboard": bool(args.clipboard),
                "sound": sound,
                "mic": mic,
                "region": bool(args.region),
                "last_saved": state.get("last_saved", ""),
                "last_error": "",
            }
        )
        _save_state(new_state)

        notif_id = notify(
            "-p",
            tr("Enregistrement démarré", "Recording started"),
            tr("Enregistrement en cours...", "Recording in progress..."),
        )
        if notif_id:
            recording_notif_path.parent.mkdir(parents=True, exist_ok=True)
            recording_notif_path.write_text(notif_id, encoding="utf-8")

    return 0


def _stop(args: Namespace) -> int:
    saved_path: Path | None = None
    do_clipboard = False
    had_recording = False
    err_detail = ""

    with _lock():
        state = _load_state()
        pids = _recorder_pids()
        state_pid = int(state.get("pid") or 0)
        if state_pid and _is_recorder_pid(state_pid) and state_pid not in pids:
            pids.insert(0, state_pid)

        had_recording = bool(pids) or bool(state.get("running"))
        do_clipboard = bool(args.clipboard) or bool(state.get("clipboard"))

        for pid in pids:
            with contextlib.suppress(ProcessLookupError):
                os.kill(pid, signal.SIGINT)

        # Attend jusqu'à 15 s que gpu-screen-recorder finalise proprement l'atome moov du MP4
        for _ in range(150):
            if not _running():
                break
            time.sleep(0.1)

        # Sécurité si un processus reste bloqué
        still = _recorder_pids()
        if still:
            for pid in still:
                with contextlib.suppress(ProcessLookupError):
                    os.kill(pid, signal.SIGTERM)
            for _ in range(20):
                if not _running():
                    break
                time.sleep(0.1)

        _close_start_notif()
        saved_path = _finalize_file(state)
        if saved_path is None and had_recording:
            err_detail = _last_log_line()

        new_state = _default_state()
        new_state["last_saved"] = str(saved_path) if saved_path else str(state.get("last_saved") or "")
        new_state["last_error"] = err_detail
        _save_state(new_state)

    # Hors du verrou : copie presse-papiers et notification interactive non bloquante
    if saved_path is not None:
        if do_clipboard:
            _copy_video_uri(saved_path)
        _spawn_saved_notifier(saved_path)
        return 0

    if had_recording:
        notify(
            tr("Échec de l'enregistrement", "Recording failed"),
            err_detail or tr("Aucune vidéo n'a pu être sauvegardée.", "No video could be saved."),
        )
        return 1
    return 0
