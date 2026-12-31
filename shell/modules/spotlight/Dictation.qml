pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.components
import qs.services

// Dictée vocale temps réel (Super + Maj + D) : la goutte descend juste sous l'île
// sans voler le focus clavier. Les mots s'écrivent directement au curseur dans le
// champ actif au fil de la parole (`ano-dictate` : Gemini Live audio natif + repli
// local Vosk). Rappuyer sur le raccourci, cliquer ■ ou faire une longue pause arrête
// proprement ; ⏸ met en pause ; ⌫ efface ce qui vient d'être dicté.
Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    property Item island

    readonly property bool shown: screenState?.dictation ?? false

    // ── Ouverture : le verre part de l'île et descend juste en dessous ──
    property real morph: shown ? 1 : 0
    readonly property real offsetScale: 1 - morph
    property real fromX
    property real fromW: 200
    property real fromBottom: 38
    property real fromR: 19
    readonly property real fromTop: -70
    readonly property real hMorph: Math.min(1, morph)
    readonly property real curX: fromX + (x - fromX) * hMorph
    readonly property real curW: fromW + (width - fromW) * hMorph
    readonly property real curTop: fromTop + (y - fromTop) * morph
    readonly property real curBottom: fromBottom + (y + height - fromBottom) * morph
    readonly property real curR: fromR + (barH / 2 - fromR) * hMorph
    readonly property real reveal: Math.max(0, Math.min(1, (morph - 0.35) / 0.65))

    // ── Couleurs ──
    readonly property color fg: Colours.palette.m3onSurface
    readonly property color fgDim: Qt.alpha(fg, 0.55)
    readonly property color red: "#ff453a"
    readonly property color amber: "#ff9f0a"
    readonly property color green: "#30d158"
    readonly property string glyphFont: "JetBrainsMono Nerd Font"

    // ── État de la dictée temps réel ──
    readonly property real barH: 58
    property string phase: "connexion"
    property string detail: ""
    property string transcript: ""
    property string engine: ""
    property real level: 0
    property real silenceProgress: 0
    property var levels: [0, 0, 0, 0, 0, 0, 0, 0, 0]
    property bool paused
    property bool undoRequested
    property bool closedByBackend
    property bool pendingStart

    function close(): void {
        screenState.dictation = false;
    }

    function undoAndClose(): void {
        undoRequested = true;
        close();
    }

    function togglePause(): void {
        if (!backend.running)
            return;
        paused = !paused;
        backend.send({
            pause: paused
        });
    }

    function begin(): void {
        phase = "connexion";
        detail = "";
        transcript = "";
        engine = "";
        level = 0;
        silenceProgress = 0;
        levels = [0, 0, 0, 0, 0, 0, 0, 0, 0];
        paused = false;
        undoRequested = false;
        closedByBackend = false;
        if (backend.running)
            pendingStart = true; // la session précédente finit sa fermeture
        else
            backend.running = true;
    }

    function previewText(): string {
        if (phase === "erreur")
            return I18n.tr("Dictée indisponible : %1").arg(detail || I18n.tr("erreur inconnue"));
        if (transcript) {
            // Toujours montrer la fin récente de ce qui s'écrit en direct
            return transcript.length > 96 ? "…" + transcript.slice(-95) : transcript;
        }
        if (phase === "pause")
            return I18n.tr("Dictée en pause");
        if (phase === "connexion")
            return I18n.tr("Connexion au flux vocal…");
        return I18n.tr("Parlez, écriture en direct…");
    }

    function receive(line: string): void {
        let msg;
        try {
            msg = JSON.parse(line);
        } catch (e) {
            return;
        }
        if (!shown || pendingStart)
            return;
        if (msg.stage === "level") {
            level = msg.v;
            levels = levels.slice(1).concat([msg.v]);
        } else if (msg.stage === "text") {
            transcript = msg.text ?? "";
            if (msg.engine)
                engine = msg.engine;
            silenceProgress = 0;
        } else if (msg.stage === "engine") {
            engine = msg.engine ?? "";
        } else if (msg.stage === "silence") {
            silenceProgress = Math.max(0, Math.min(1, msg.progress ?? 0));
        } else if (msg.stage === "state") {
            phase = msg.state;
            detail = msg.detail ?? "";
            paused = phase === "pause";
            if (phase === "parole" || phase === "pause")
                silenceProgress = 0;
        } else if (msg.stage === "done") {
            if (phase !== "erreur" || msg.text) {
                closedByBackend = true;
                close();
            }
        }
    }

    visible: morph > 0.001
    implicitWidth: 590
    implicitHeight: Math.max(barH, Math.min(104, textBox.contentHeight + 34))

    Behavior on implicitHeight {
        NumberAnimation {
            duration: 240
            easing.type: Easing.OutCubic
        }
    }

    Behavior on morph {
        NumberAnimation {
            duration: root.shown ? 480 : 300
            easing.type: root.shown ? Easing.OutBack : Easing.InOutCubic
            easing.overshoot: 0.7
        }
    }

    onShownChanged: {
        if (shown) {
            if (island && island.h > 1) {
                fromX = island.x;
                fromW = island.w;
                fromBottom = island.y + island.h;
                fromR = island.radius;
            } else {
                fromX = island ? island.x + island.width / 2 - 100 : x;
                fromW = 200;
                fromBottom = island ? island.y + 38 : 38;
                fromR = 19;
            }
            begin();
            // Important : ne PAS appeler forceActiveFocus() afin que la fenêtre active
            // garde son curseur clavier et reçoive les mots en direct.
        } else if (!closedByBackend && backend.running && !pendingStart) {
            backend.send(undoRequested ? {
                undo: true
            } : {
                stop: true
            });
        }
    }

    Process {
        id: backend

        function send(msg: var): void {
            if (running)
                write(JSON.stringify(msg) + "\n");
        }

        command: [`${Quickshell.env("HOME")}/.local/bin/ano-dictate`]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: data => root.receive(data)
        }
        onExited: {
            if (root.pendingStart) {
                root.pendingStart = false;
                if (root.shown)
                    running = true;
            }
        }
    }

    // Le contenu suit la forme du verre qui descend de l'île
    Item {
        id: clipper

        x: root.curX - root.x
        y: root.curTop - root.y
        width: Math.max(0, root.curW)
        height: Math.max(0, root.curBottom - root.curTop)
        clip: true

        Item {
            id: content

            x: -clipper.x
            y: -clipper.y
            width: root.width
            height: root.height
            opacity: root.reveal
            scale: 0.94 + 0.06 * root.reveal
            transformOrigin: Item.Top

            // ── Pastille micro pulsante ──
            Item {
                id: mic

                x: 12
                y: (root.height - height) / 2
                width: 38
                height: 38

                Rectangle {
                    anchors.centerIn: parent
                    width: 38 * (1 + root.level * 0.55)
                    height: width
                    radius: width / 2
                    color: Qt.alpha(root.red, 0.24)
                    visible: root.phase === "parole" || root.phase === "ecoute"

                    Behavior on width {
                        NumberAnimation {
                            duration: 75
                        }
                    }
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: 32
                    height: 32
                    radius: 16
                    color: root.phase === "erreur"
                        ? Qt.alpha(root.fg, 0.15)
                        : root.phase === "pause"
                            ? root.amber
                            : root.phase === "connexion" || root.phase === "fin"
                                ? Qt.alpha(root.fg, 0.25)
                                : root.red

                    Behavior on color {
                        ColorAnimation {
                            duration: 180
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        text: root.phase === "erreur" ? "󰍭" : root.phase === "pause" ? "󰏤" : "󰍬"
                        font.family: root.glyphFont
                        font.pixelSize: 17
                        color: "white"
                    }
                }
            }

            // ── Badge moteur (LIVE / LOCAL) + texte dicté en direct ──
            Column {
                id: textCol

                anchors.left: mic.right
                anchors.leftMargin: 12
                anchors.right: wave.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Row {
                    spacing: 6
                    visible: root.phase !== "erreur"

                    Rectangle {
                        width: 6
                        height: 6
                        radius: 3
                        anchors.verticalCenter: parent.verticalCenter
                        color: root.phase === "pause"
                            ? root.amber
                            : root.phase === "connexion"
                                ? Qt.alpha(root.fg, 0.4)
                                : root.engine === "vosk-local"
                                    ? root.green
                                    : root.red
                    }

                    Text {
                        text: root.phase === "pause"
                            ? I18n.tr("PAUSE")
                            : root.engine === "vosk-local"
                                ? I18n.tr("DIRECT · LOCAL")
                                : root.engine === "gemini-rest"
                                    ? I18n.tr("REPLI")
                                    : I18n.tr("DIRECT")
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.8
                        color: Qt.alpha(root.fg, 0.58)
                    }
                }

                Text {
                    id: textBox

                    width: parent.width
                    text: root.previewText()
                    color: root.phase === "erreur"
                        ? root.red
                        : root.transcript
                            ? root.fg
                            : Qt.alpha(root.fg, 0.46)
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideLeft
                    font.pixelSize: 15
                    font.weight: root.transcript ? Font.Normal : Font.Light
                }
            }

            // ── Onde audio temps réel ──
            Row {
                id: wave

                anchors.right: controls.left
                anchors.rightMargin: 12
                y: (root.height - height) / 2
                height: 24
                spacing: 2.5

                Repeater {
                    model: root.levels

                    Rectangle {
                        required property real modelData

                        anchors.verticalCenter: parent.verticalCenter
                        width: 2.5
                        height: Math.max(3, 24 * Math.min(1, modelData * 1.7))
                        radius: 1.25
                        color: root.phase === "pause"
                            ? Qt.alpha(root.amber, 0.55)
                            : root.phase === "parole"
                                ? root.red
                                : Qt.alpha(root.fg, 0.35)

                        Behavior on height {
                            NumberAnimation {
                                duration: 75
                            }
                        }
                    }
                }
            }

            // ── Contrôles tactiles (cliquables sans voler le focus clavier) ──
            Row {
                id: controls

                anchors.right: parent.right
                anchors.rightMargin: 12
                y: (root.height - height) / 2
                spacing: 6

                // Pause / Reprendre
                Rectangle {
                    width: 28
                    height: 28
                    radius: 14
                    color: pauseMouse.containsMouse
                        ? Qt.alpha(root.fg, 0.18)
                        : root.paused
                            ? Qt.alpha(root.amber, 0.24)
                            : Qt.alpha(root.fg, 0.08)

                    Text {
                        anchors.centerIn: parent
                        text: root.paused ? "󰐊" : "󰏤"
                        font.family: root.glyphFont
                        font.pixelSize: 14
                        color: root.paused ? root.amber : root.fg
                    }

                    MouseArea {
                        id: pauseMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.togglePause()
                    }
                }

                // Effacer le texte dicté et fermer
                Rectangle {
                    width: 28
                    height: 28
                    radius: 14
                    visible: root.transcript.length > 0
                    color: undoMouse.containsMouse ? Qt.alpha(root.red, 0.28) : Qt.alpha(root.fg, 0.08)

                    Text {
                        anchors.centerIn: parent
                        text: "󰁮"
                        font.family: root.glyphFont
                        font.pixelSize: 14
                        color: undoMouse.containsMouse ? root.red : root.fgDim
                    }

                    MouseArea {
                        id: undoMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.undoAndClose()
                    }
                }

                // Stop (terminer et garder le texte)
                Rectangle {
                    width: 28
                    height: 28
                    radius: 14
                    color: stopMouse.containsMouse ? Qt.alpha(root.red, 0.34) : Qt.alpha(root.fg, 0.10)

                    Text {
                        anchors.centerIn: parent
                        text: "󰓛"
                        font.family: root.glyphFont
                        font.pixelSize: 13
                        color: stopMouse.containsMouse ? root.red : root.fg
                    }

                    MouseArea {
                        id: stopMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.close()
                    }
                }
            }

            // ── Micro-barre de fin de silence (disparaît dès qu'on reparle) ──
            Rectangle {
                anchors.left: parent.left
                anchors.leftMargin: 24
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 3
                height: 2
                radius: 1
                width: Math.max(0, (parent.width - 48) * (1 - root.silenceProgress))
                color: Qt.alpha(root.fg, 0.35)
                visible: root.silenceProgress > 0.01 && root.phase !== "pause" && root.phase !== "erreur"

                Behavior on width {
                    NumberAnimation {
                        duration: 120
                    }
                }
            }
        }
    }
}
