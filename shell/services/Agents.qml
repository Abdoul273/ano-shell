pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Agent OS pour la Dynamic Island (Claude Code, Codex, Copilot, OpenCode, Antigravity App & CLI, Gemini, Aider).
// Sonde : ~/.local/bin/ano-agents watch (une ligne JSON à chaque changement).
// Permissions : le hook PermissionRequest de Claude Code (ano-agents hook) attend
// la réponse de l'île ; answer() la lui transmet.
Singleton {
    id: root

    property list<var> list: []
    property list<var> perms: []
    readonly property var perm: perms[0] ?? null

    readonly property int working: list.filter(a => a.status === "working").length
    readonly property int waiting: list.filter(a => a.status === "waiting").length
    readonly property int activeCount: working + waiting
    readonly property bool busy: activeCount > 0
    readonly property var lead: list.find(a => a.status === "waiting") ?? list.find(a => a.status === "working") ?? null
    property real now: Date.now()

    // Filtre & inspecteur de l'onglet Agent OS
    property string filter: "all" // "all" | "active" | kind
    property string expandedId: ""
    property bool launcherOpen: false

    // Page de l'île : actifs + processus CLI vivants + sessions DB finies depuis < 30 min (non masquées)
    property var dismissed: ({}) // id → `since` au moment du nettoyage
    readonly property list<var> shown: list.filter(a => {
        if (a.status !== "idle")
            return true;
        if (dismissed[a.id] === a.since)
            return false;
        return a.alive || (now - a.since < 1800000);
    })
    readonly property list<var> filteredShown: {
        if (filter === "all")
            return shown;
        if (filter === "active")
            return shown.filter(a => a.status !== "idle");
        return shown.filter(a => a.kind === filter);
    }
    readonly property int doneShown: shown.filter(a => a.status === "idle").length

    // Moteurs présents dans la liste affichée (pour la barre de filtres Agent OS)
    readonly property var presentKinds: {
        const seen = {};
        const order = [];
        for (const a of shown) {
            if (!seen[a.kind]) {
                seen[a.kind] = { kind: a.kind, total: 0, active: 0 };
                order.push(seen[a.kind]);
            }
            seen[a.kind].total += 1;
            if (a.status !== "idle")
                seen[a.kind].active += 1;
        }
        return order;
    }

    readonly property int totalSubagents: shown.reduce((acc, a) => acc + (a.subagents ?? 0), 0)
    readonly property int totalFiles: shown.reduce((acc, a) => acc + (a.files ?? 0), 0)
    readonly property int totalTokens: shown.reduce((acc, a) => acc + (a.tokens ?? 0), 0)

    readonly property var launchKinds: ["antigravity", "agy", "claude", "codex", "copilot", "opencode"]

    function setFilter(f: string): void {
        filter = (filter === f && f !== "all") ? "all" : f;
    }

    function toggleExpand(agent: var): void {
        if (!agent?.id)
            return;
        expandedId = expandedId === agent.id ? "" : agent.id;
    }

    function dismiss(agent: var): void {
        const d = Object.assign({}, dismissed);
        d[agent.id] = agent.since;
        dismissed = d;
        if (expandedId === agent.id)
            expandedId = "";
    }

    function clean(): void {
        const d = Object.assign({}, dismissed);
        for (const a of shown)
            if (a.status === "idle")
                d[a.id] = a.since;
        dismissed = d;
        if (expandedId && !shown.some(a => a.id === expandedId && a.status !== "idle"))
            expandedId = "";
    }

    // Un agent qui travaillait vient de finir (pas une demande de permission)
    signal finished(var agent)

    // ── Katana Voice Live (pont temps réel vers `ano-katana-voice serve`) ──
    property bool voiceActive: false
    property string voicePhase: "idle" // "idle"|"connecting"|"listening"|"thinking"|"tool"|"speaking"|"error"
    property bool voiceMicOn: false
    property real voiceInputLevel: 0
    property real voiceOutputLevel: 0
    property string voiceMode: "handsfree" // "handsfree"|"ptt"
    property string voiceName: "Charon" // "Charon"|"Fenrir"|"Kore"|"Aoede"|"Puck"|"Orus"
    property string voiceModel: ""
    property bool voiceConnected: false
    property string voiceError: ""
    property bool voiceScreenContext: false
    property bool voiceOpening: false
    property bool voiceResetting: false
    property var pendingVoiceTexts: []
    property string voicePartialUser: ""
    property string voicePartialAssistant: ""
    property var voiceActiveTools: []
    property var voicePlanSteps: []
    property int voiceHistoryTick: 0
    property var voiceLastSync: null
    property string voiceCwd: ""
    property int voiceTurnId: 0
    readonly property var voiceChoices: ["Charon", "Fenrir", "Kore", "Aoede", "Puck", "Orus"]

    signal voiceHistorySynced(var entry)
    signal voiceOverlayChanged(bool hide)

    function voicePhaseLabel(phase: string): string {
        switch (phase) {
        case "connecting": return I18n.tr("Connexion…");
        case "listening": return I18n.tr("Écoute…");
        case "thinking": return I18n.tr("Réflexion…");
        case "tool": return I18n.tr("Action en cours…");
        case "speaking": return I18n.tr("Katana parle");
        case "error": return I18n.tr("Erreur vocale");
        default: return voiceMicOn ? I18n.tr("Écoute…") : I18n.tr("En veille");
        }
    }

    function voicePhaseColour(phase: string): color {
        switch (phase) {
        case "listening": return "#38bdf8";
        case "thinking": return "#818cf8";
        case "tool": return "#ff9f0a";
        case "speaking": return "#c084fc";
        case "error": return "#ff453a";
        case "connecting": return "#60a5fa";
        default: return "#a78bfa";
        }
    }

    function sendVoiceCommand(payload: var): void {
        if (!voiceProc.running)
            return;
        try {
            voiceProc.write(JSON.stringify(payload) + "\n");
        } catch (e) {}
    }

    function flushPendingVoiceTexts(): void {
        if (!voiceProc.running || !pendingVoiceTexts || pendingVoiceTexts.length === 0)
            return;
        const queued = pendingVoiceTexts.slice();
        pendingVoiceTexts = [];
        for (const txt of queued) {
            if (txt)
                sendVoiceCommand({ text: txt });
        }
    }

    function openVoice(cwd: string): void {
        const nextCwd = cwd !== undefined && cwd !== null ? String(cwd) : voiceCwd;
        voiceCwd = nextCwd;
        voiceOpening = true;
        voiceActive = true;
        voiceError = "";
        voiceIdleStop.stop();
        voiceRestart.stop();
        if (voiceProc.running) {
            if (!voiceConnected)
                voicePhase = "connecting";
            sendVoiceCommand({
                open: true,
                cwd: voiceCwd,
                mode: voiceMode,
                voice: voiceName
            });
            sendVoiceCommand({
                screen_context: voiceScreenContext
            });
            flushPendingVoiceTexts();
        } else {
            voicePhase = "connecting";
            voiceProc.running = true;
        }
    }

    function closeVoice(): void {
        voiceActive = false;
        voiceOpening = false;
        voiceResetting = false;
        pendingVoiceTexts = [];
        voiceRestart.stop();
        voiceLevelDecay.stop();
        voiceMicOn = false;
        voiceInputLevel = 0;
        voiceOutputLevel = 0;
        voicePhase = "idle";
        voiceError = "";
        voicePartialUser = "";
        voicePartialAssistant = "";
        voiceActiveTools = [];
        voicePlanSteps = [];
        if (voiceProc.running) {
            sendVoiceCommand({ close: true });
            voiceIdleStop.restart();
        }
    }

    function toggleVoice(cwd: string): void {
        if (voiceActive)
            closeVoice();
        else
            openVoice(cwd || "");
    }

    function toggleVoiceMic(): void {
        if (!voiceActive) {
            openVoice(voiceCwd);
            return;
        }
        sendVoiceCommand({ mic: "toggle" });
    }

    function setVoiceMic(on: bool): void {
        const wanted = Boolean(on);
        if (!voiceActive) {
            if (wanted)
                openVoice(voiceCwd);
            return;
        }
        sendVoiceCommand({ mic: wanted });
        if (!wanted)
            voiceInputLevel = 0;
    }

    function interruptVoice(): void {
        if (!voiceProc.running)
            return;
        sendVoiceCommand({ interrupt: true });
        voiceOutputLevel = 0;
    }

    function setVoiceMode(mode: string): void {
        const m = mode === "ptt" ? "ptt" : "handsfree";
        voiceMode = m;
        if (voiceProc.running)
            sendVoiceCommand({ mode: m });
    }

    function setVoiceName(name: string): void {
        const n = voiceChoices.includes(name) ? name : "Charon";
        voiceName = n;
        if (voiceProc.running)
            sendVoiceCommand({ voice: n });
    }

    function setVoiceScreenContext(on: bool): void {
        const enabled = Boolean(on);
        voiceScreenContext = enabled;
        if (voiceProc.running)
            sendVoiceCommand({ screen_context: enabled });
    }

    function setVoiceCwd(cwd: string): void {
        const nextCwd = String(cwd || "");
        if (nextCwd === voiceCwd)
            return;
        voiceCwd = nextCwd;
        if (voiceActive && voiceProc.running)
            sendVoiceCommand({ cwd: nextCwd });
    }

    function resetVoice(): void {
        voicePartialUser = "";
        voicePartialAssistant = "";
        voiceActiveTools = [];
        voicePlanSteps = [];
        voiceError = "";
        pendingVoiceTexts = [];
        if (voiceProc.running) {
            voiceResetting = true;
            sendVoiceCommand({ reset: true });
        }
    }

    function sendVoiceText(text: string): void {
        const msg = String(text || "").trim();
        if (!msg)
            return;
        if (!voiceActive)
            openVoice(voiceCwd);
        voicePartialUser = msg;
        voicePartialAssistant = "";
        if (!voiceProc.running || voiceOpening) {
            const nextQ = pendingVoiceTexts.slice();
            nextQ.push(msg);
            pendingVoiceTexts = nextQ;
            return;
        }
        sendVoiceCommand({ text: msg });
    }

    function requestVoiceStatus(): void {
        if (voiceProc.running)
            sendVoiceCommand({ status: true });
    }

    function handleVoiceEvent(line: string): void {
        const raw = String(line || "").trim();
        if (!raw)
            return;
        let msg;
        try {
            msg = JSON.parse(raw);
        } catch (e) {
            return;
        }
        const evType = msg.type || msg.event || "";
        if (evType === "state") {
            if (msg.open !== undefined) {
                if (Boolean(msg.open)) {
                    voiceOpening = false;
                    voiceResetting = false;
                    voiceActive = true;
                    flushPendingVoiceTexts();
                } else if (voiceOpening || voiceResetting) {
                    // État initial `open: false` au démarrage ou transitoire pendant reset : ne pas écraser l'ouverture en cours
                    return;
                } else {
                    voiceActive = false;
                }
            }
            if (msg.phase !== undefined)
                voicePhase = String(msg.phase || "idle");
            if (msg.mic !== undefined)
                voiceMicOn = Boolean(msg.mic);
            if (msg.mode === "handsfree" || msg.mode === "ptt")
                voiceMode = msg.mode;
            if (msg.voice)
                voiceName = String(msg.voice);
            if (msg.model !== undefined)
                voiceModel = String(msg.model || "");
            if (msg.connected !== undefined)
                voiceConnected = Boolean(msg.connected);
            if (msg.error !== undefined)
                voiceError = String(msg.error || "");
            if (msg.screen_context !== undefined)
                voiceScreenContext = Boolean(msg.screen_context);
            if (!voiceMicOn)
                voiceInputLevel = 0;
            if (voicePhase !== "speaking")
                voiceOutputLevel = 0;
        } else if (evType === "level") {
            const inp = Number(msg.input ?? 0);
            const out = Number(msg.output ?? 0);
            voiceInputLevel = isFinite(inp) ? Math.max(0, Math.min(1, inp)) : 0;
            voiceOutputLevel = isFinite(out) ? Math.max(0, Math.min(1, out)) : 0;
            if (voiceInputLevel > 0.005 || voiceOutputLevel > 0.005)
                voiceLevelDecay.restart();
        } else if (evType === "transcript") {
            const role = String(msg.role || "");
            const txt = String(msg.text || "");
            const tid = Number(msg.turn_id ?? voiceTurnId);
            if (role === "user") {
                if (tid !== voiceTurnId) {
                    voiceTurnId = tid;
                    voicePartialAssistant = "";
                    voiceActiveTools = [];
                    voicePlanSteps = [];
                }
                voicePartialUser = txt;
            } else if (role === "assistant") {
                if (tid !== voiceTurnId)
                    voiceTurnId = tid;
                voicePartialAssistant = txt;
            }
        } else if (evType === "tool_start") {
            const cid = String(msg.call_id || `${msg.name || "tool"}_${Date.now()}`);
            const entry = {
                call_id: cid,
                name: String(msg.name || ""),
                label: String(msg.label || msg.name || ""),
                badge: msg.badge && typeof msg.badge === "object" ? msg.badge : ({}),
                status: "running",
                ok: false,
                summary: "",
                ms: 0
            };
            const listNext = voiceActiveTools.filter(t => t.call_id !== cid).slice(-7);
            listNext.push(entry);
            voiceActiveTools = listNext;
            if (voiceActive)
                voicePhase = "tool";
        } else if (evType === "tool_end") {
            const cid = String(msg.call_id || "");
            const tname = String(msg.name || "");
            const listNext = voiceActiveTools.slice();
            let idx = cid ? listNext.findIndex(t => t.call_id === cid) : -1;
            if (idx < 0 && tname) {
                for (let i = listNext.length - 1; i >= 0; i--) {
                    if (listNext[i].name === tname && listNext[i].status === "running") {
                        idx = i;
                        break;
                    }
                }
            }
            const ok = Boolean(msg.ok);
            const summary = String(msg.summary || "");
            const ms = Number(msg.ms ?? 0);
            if (idx >= 0) {
                const updated = Object.assign({}, listNext[idx], {
                    status: ok ? "done" : "error",
                    ok: ok,
                    summary: summary,
                    ms: isFinite(ms) ? ms : 0
                });
                listNext[idx] = updated;
            } else {
                listNext.push({
                    call_id: cid || `${tname}_${Date.now()}`,
                    name: tname,
                    label: tname || I18n.tr("Action"),
                    badge: ({}),
                    status: ok ? "done" : "error",
                    ok: ok,
                    summary: summary,
                    ms: isFinite(ms) ? ms : 0
                });
            }
            voiceActiveTools = listNext.slice(-8);
        } else if (evType === "plan") {
            voicePlanSteps = Array.isArray(msg.steps) ? msg.steps : [];
        } else if (evType === "history_sync") {
            const entry = {
                role: msg.role === "assistant" ? "ai" : "user",
                text: String(msg.text || ""),
                executed: Array.isArray(msg.tools) ? msg.tools : [],
                source: "voice"
            };
            voiceLastSync = entry;
            voiceHistoryTick += 1;
            voiceHistorySynced(entry);
        } else if (evType === "error") {
            voiceError = String(msg.message || I18n.tr("Erreur vocale inconnue"));
            if (!msg.recoverable) {
                voiceOpening = false;
                voiceResetting = false;
                voicePhase = "error";
            }
        } else if (evType === "overlay_hide") {
            voiceOverlayChanged(true);
        } else if (evType === "overlay_show") {
            voiceOverlayChanged(false);
        }
    }

    property var prevStatus: ({})

    function answer(id: string, decision: string): void {
        perms = perms.filter(p => p.id !== id);
        Quickshell.execDetached(["ano-agents", "answer", id, decision]);
    }

    function stop(agent: var): void {
        if (!agent?.canStop || !agent?.pid)
            return;
        Quickshell.execDetached(["ano-agents", "stop", String(agent.pid)]);
    }

    function kill(agent: var): void {
        if (!agent?.canStop || !agent?.pid)
            return;
        Quickshell.execDetached(["ano-agents", "kill", String(agent.pid)]);
    }

    function launch(kind: string): void {
        if (!kind)
            return;
        launcherOpen = false;
        Quickshell.execDetached(["ano-agents", "launch", kind]);
    }

    function dispatch(kind: string, cwd: string, prompt: string): void {
        if (!kind)
            return;
        Quickshell.execDetached(["ano-agents", "dispatch", kind, cwd || "", prompt || ""]);
    }

    function sendMessage(agentId: string, message: string): void {
        if (!agentId || !message.trim())
            return;
        Quickshell.execDetached(["ano-agents", "send", agentId, message.trim()]);
    }

    function openTerminal(cwd: string): void {
        Quickshell.execDetached(["ano-agents", "terminal", cwd || ""]);
    }

    function focus(agent: var): void {
        if (!agent)
            return;
        if (agent.window) {
            Hypr.dispatch(Hypr.usingLua ? `hl.dsp.focus({ window = "address:0x${agent.window}" })` : `focuswindow address:0x${agent.window}`);
            return;
        }
        if (agent.kind === "antigravity") {
            Hypr.dispatch(Hypr.usingLua ? 'hl.dsp.focus({ window = "class:^(?i)antigravity$" })' : "focuswindow class:^(?i)antigravity$");
        }
    }

    function focusPid(pid: var): void {
        if (!pid)
            return;
        const found = list.find(a => a.pid === pid || a.id === String(pid) || a.id === `pid:${pid}`);
        root.focus(found);
    }

    function elapsed(ms: real): string {
        const s = Math.max(0, Math.floor((now - ms) / 1000));
        if (s < 60)
            return `${s} s`;
        const m = Math.floor(s / 60);
        if (m < 60)
            return `${m} min`;
        return `${Math.floor(m / 60)} h ${String(m % 60).padStart(2, "0")}`;
    }

    function fmtTokens(n: int): string {
        if (n <= 0)
            return "";
        if (n >= 1000000)
            return `${(n / 1000000).toFixed(1).replace(".", ",")} M`;
        if (n >= 1000)
            return `${Math.round(n / 1000)} k`;
        return String(n);
    }

    function kindName(kind: string): string {
        switch (kind) {
        case "claude": return "Claude";
        case "codex": return "Codex";
        case "copilot": return "Copilot";
        case "opencode": return "OpenCode";
        case "antigravity": return "Antigravity";
        case "agy": return "AGY CLI";
        case "gemini": return "Gemini";
        case "aider": return "Aider";
        default: return kind ? kind.charAt(0).toUpperCase() + kind.slice(1) : "Agent";
        }
    }

    function kindShort(kind: string): string {
        switch (kind) {
        case "claude": return "CLAUDE";
        case "codex": return "CODEX";
        case "copilot": return "COPILOT";
        case "opencode": return "OPENCODE";
        case "antigravity": return "AGY APP";
        case "agy": return "AGY CLI";
        case "gemini": return "GEMINI";
        case "aider": return "AIDER";
        default: return (kind || "AI").toUpperCase();
        }
    }

    function kindLetter(kind: string): string {
        switch (kind) {
        case "claude": return "C";
        case "codex": return "X";
        case "copilot": return "P";
        case "opencode": return "O";
        case "antigravity": return "✦";
        case "agy": return "A";
        case "gemini": return "G";
        case "aider": return "Ai";
        default: return "✦";
        }
    }

    function kindColour(kind: string): color {
        switch (kind) {
        case "claude": return "#d97757";
        case "codex": return "#38bdf8";
        case "copilot": return "#a78bfa";
        case "opencode": return "#34d399";
        case "antigravity": return "#60a5fa";
        case "agy": return "#818cf8";
        case "gemini": return "#22d3ee";
        case "aider": return "#fbbf24";
        default: return "#60a5fa";
        }
    }

    Process {
        id: proc

        running: Island.agents
        command: ["ano-agents", "watch"]
        stdout: SplitParser {
            onRead: data => {
                let d;
                try {
                    d = JSON.parse(data);
                } catch (e) {
                    return;
                }
                const prev = root.prevStatus;
                const next = {};
                const waitingPids = new Set((d.perms ?? []).map(p => p.agentPid));
                for (const a of d.agents ?? []) {
                    next[a.id] = a.status;
                    if (prev[a.id] === "working" && a.status === "idle" && !waitingPids.has(a.pid))
                        root.finished(a);
                }
                root.prevStatus = next;
                root.list = d.agents ?? [];
                root.perms = d.perms ?? [];
                // Si le filtre courant n'a plus d'agent, revenir à "all"
                if (root.filter !== "all" && root.filter !== "active" && !root.shown.some(a => a.kind === root.filter))
                    root.filter = "all";
            }
        }
        onExited: {
            root.list = [];
            root.perms = [];
            if (Island.agents)
                restart.restart();
        }
    }

    Timer {
        id: restart

        interval: 3000
        onTriggered: proc.running = Qt.binding(() => Island.agents)
    }

    Timer {
        running: root.list.length > 0
        repeat: true
        interval: 1000
        onTriggered: root.now = Date.now()
    }

    // Moteur vocal Katana Live (lancé à la demande, libéré après 5 min d'inactivité)
    Process {
        id: voiceProc

        running: false
        command: ["ano-katana-voice", "serve"]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: data => root.handleVoiceEvent(data)
        }
        onStarted: {
            if (root.voiceActive || root.voiceOpening) {
                root.sendVoiceCommand({
                    open: true,
                    cwd: root.voiceCwd,
                    mode: root.voiceMode,
                    voice: root.voiceName
                });
                root.sendVoiceCommand({
                    screen_context: root.voiceScreenContext
                });
                root.flushPendingVoiceTexts();
            }
        }
        onExited: {
            root.voiceOpening = false;
            root.voiceConnected = false;
            root.voiceMicOn = false;
            root.voiceInputLevel = 0;
            root.voiceOutputLevel = 0;
            if (root.voiceActive) {
                root.voicePhase = "connecting";
                voiceRestart.restart();
            } else {
                root.voiceResetting = false;
                root.pendingVoiceTexts = [];
                root.voicePhase = "idle";
            }
        }
    }

    Timer {
        id: voiceRestart

        interval: 2200
        onTriggered: {
            if (root.voiceActive && !voiceProc.running) {
                root.voiceOpening = true;
                voiceProc.running = true;
            }
        }
    }

    Timer {
        id: voiceIdleStop

        interval: 300000
        onTriggered: {
            if (!root.voiceActive && voiceProc.running)
                voiceProc.running = false;
        }
    }

    Timer {
        id: voiceLevelDecay

        interval: 220
        onTriggered: {
            root.voiceInputLevel = 0;
            root.voiceOutputLevel = 0;
        }
    }
}
