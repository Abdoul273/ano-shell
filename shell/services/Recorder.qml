pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils

Singleton {
    id: root

    readonly property alias running: props.running
    readonly property alias paused: props.paused
    readonly property alias elapsed: props.elapsed
    readonly property bool busy: startProc.running || stopProc.running || pauseProc.running
    property string lastSaved: ""
    property real startedAt: 0
    property real pausedAt: 0
    property real pausedTotal: 0

    function start(extraArgs = []): void {
        if (props.running || startProc.running || stopProc.running)
            return;
        const args = extraArgs ? [...extraArgs] : [];
        startProc.command = ["ano-shell", "record", "--start", ...args];
        startProc.running = true;
    }

    function stop(): void {
        if (!props.running || stopProc.running)
            return;
        stopProc.running = true;
    }

    function togglePause(): void {
        if (!props.running || pauseProc.running || stopProc.running)
            return;
        pauseProc.running = true;
    }

    function refresh(): void {
        if (!statusProc.running)
            statusProc.running = true;
    }

    function updateElapsed(): void {
        if (!props.running || root.startedAt <= 0) {
            props.elapsed = 0;
            return;
        }
        const ref = props.paused && root.pausedAt > 0 ? root.pausedAt : (Date.now() / 1000);
        props.elapsed = Math.max(0, Math.floor(ref - root.startedAt - root.pausedTotal));
    }

    function applyState(raw: string): void {
        if (!raw || !raw.trim())
            return;
        try {
            const s = JSON.parse(raw);
            const nowRunning = !!s.running;
            props.running = nowRunning;
            props.paused = nowRunning && !!s.paused;
            root.startedAt = nowRunning ? Number(s.started_at || 0) : 0;
            root.pausedAt = (nowRunning && props.paused) ? Number(s.paused_at || 0) : 0;
            root.pausedTotal = nowRunning ? Number(s.paused_total || 0) : 0;
            root.lastSaved = String(s.last_saved || "");
            if (!nowRunning)
                props.elapsed = 0;
            else
                root.updateElapsed();
        } catch (e) {}
    }

    PersistentProperties {
        id: props

        property bool running: false
        property bool paused: false
        property real elapsed: 0

        reloadableId: "recorder"
    }

    // Source de vérité unique écrite atomiquement par `ano-shell record` (raccourcis, île, centre de contrôle)
    FileView {
        id: stateFile

        path: `${Paths.state}/record/state.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.applyState(text())
    }

    // Réconciliation initiale au démarrage + watchdog léger uniquement quand un enregistrement tourne
    Process {
        id: statusProc

        running: true
        command: ["ano-shell", "record", "--status"]
        stdout: StdioCollector {
            onStreamFinished: root.applyState(text)
        }
    }

    Timer {
        id: watchdogTimer

        interval: 3000
        repeat: true
        running: props.running
        onTriggered: root.refresh()
    }

    Process {
        id: startProc

        onExited: {
            stateFile.reload();
            root.refresh();
        }
    }

    Process {
        id: stopProc

        command: ["ano-shell", "record", "--stop"]
        onExited: {
            stateFile.reload();
            root.refresh();
        }
    }

    Process {
        id: pauseProc

        command: ["ano-shell", "record", "-p"]
        onExited: {
            stateFile.reload();
            root.refresh();
        }
    }

    Connections {
        target: Time // qmllint disable incompatible-type
        enabled: props.running && !props.paused

        function onSecondsChanged(): void {
            root.updateElapsed();
        }
    }
}
