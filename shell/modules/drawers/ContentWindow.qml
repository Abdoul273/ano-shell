pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtMultimedia
import QtQuick.Shapes
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.UPower
import Quickshell.Wayland
import Quickshell.Widgets
import AnoShell.Blobs
import AnoShell.Config
import qs.components
import qs.components.containers
import qs.components.effects
import qs.services
import qs.modules.bar

StyledWindow {
    id: root

    readonly property alias bar: bar
    readonly property alias interactionWrapper: interactions

    readonly property ScreenState screenState: ShellState.forScreen(screen)

    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    readonly property bool hasSpecialWorkspace: (monitor?.lastIpcObject.specialWorkspace?.name.length ?? 0) > 0
    readonly property bool hasFullscreenOnNormalWs: monitor?.activeWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1) ?? false
    readonly property bool hasFullscreen: {
        if (hasSpecialWorkspace) {
            const specialName = monitor?.lastIpcObject.specialWorkspace?.name;
            if (!specialName)
                return false;
            const specialWs = Hypr.workspaces.values.find(ws => ws.name === specialName);
            return specialWs?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1) ?? false;
        }
        return hasFullscreenOnNormalWs;
    }

    property real fsTransitionProg: hasFullscreen ? 1 : 0
    readonly property real sdfBorderOffset: 2 * fsTransitionProg // SDFs joins are not exact, so offset by 2px to ensure nothing shows
    readonly property real borderThickness: contentItem.Config.border.thickness * (1 - fsTransitionProg)
    readonly property real borderRounding: contentItem.Config.border.rounding * (1 - fsTransitionProg)
    readonly property real shadowOpacity: 0.7 * (1 - fsTransitionProg)
    readonly property real borderLayoutThickness: hasFullscreen ? 0 : contentItem.Config.border.thickness

    property color surfaceColour: Colours.tPalette.m3surface

    readonly property int dragMaskPadding: {
        if (focusGrab.active || panels.popouts.isDetached)
            return 0;

        if (monitor?.lastIpcObject.specialWorkspace?.name || monitor?.activeWorkspace?.lastIpcObject.windows > 0)
            return 0;

        const thresholds = [];
        for (const panel of ["dashboard", "launcher", "session", "sidebar"])
            if (contentItem.Config[panel].enabled)
                thresholds.push(contentItem.Config[panel].dragThreshold);
        return Math.max(...thresholds);
    }

    onHasFullscreenChanged: {
        screenState.launcher = false;
        screenState.session = false;
        screenState.dashboard = false;
        panels.popouts.close();
    }

    name: "drawers"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: (fsTransitionProg > 0 && contentItem.Config.general.showOverFullscreen) || (hasSpecialWorkspace && hasFullscreenOnNormalWs) ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.keyboardFocus: screenState.launcher || screenState.session || screenState.notesActive || screenState.controlCenter || screenState.spotlight || screenState.calculator || screenState.dictation || screenState.writing || screenState.translate || screenState.siri || screenState.display || screenState.clipboard || screenState.emoji || screenState.keyhelp || screenState.clock || screenState.settings || screenState.annotate || screenState.earbuds || screenState.agentos ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    mask: hasFullscreen ? emptyRegion : regions

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    Behavior on fsTransitionProg {
        Anim {}
    }

    Behavior on surfaceColour {
        CAnim {}
    }

    Region {
        id: emptyRegion

        x: panels.notifications.x + bar.implicitWidth
        y: panels.notifications.y + root.borderThickness
        width: panels.notifications.width
        height: panels.notifications.height

        Region {
            x: root.width - width
            y: panels.osdWrapper.y + root.borderThickness
            width: panels.osdWrapper.width * (1 - panels.osd.offsetScale) + root.borderThickness
            height: panels.osd.height
        }
    }

    Regions {
        id: regions

        bar: bar
        panels: panels
        win: root
    }

    HyprlandFocusGrab {
        id: focusGrab

        active: {
            const s = root.screenState;
            const conf = root.contentItem.Config;
            if ((s.launcher && conf.launcher.enabled) || (s.session && conf.session.enabled) || (s.sidebar && conf.sidebar.enabled) || s.controlCenter || s.spotlight || s.calculator || s.dictation || s.writing || s.translate || s.display || s.clipboard || s.emoji || s.keyhelp || s.clock || s.settings || s.annotate || s.earbuds || s.agentos)
                return true;
            if (!conf.dashboard.showOnHover && s.dashboard && conf.dashboard.enabled)
                return true;
            if (panels.popouts.currentName.startsWith("traymenu") && (panels.popouts.current as StackView)?.depth > 1)
                return true;
            return false;
        }
        windows: [root]
        onCleared: {
            root.screenState.launcher = false;
            root.screenState.session = false;
            root.screenState.sidebar = false;
            root.screenState.dashboard = false;
            root.screenState.controlCenter = false;
            root.screenState.spotlight = false;
            root.screenState.calculator = false;
            root.screenState.dictation = false;
            root.screenState.writing = false;
            root.screenState.translate = false;
            // Siri reste ouvert quand on passe sur une fenêtre : il se ferme par Échap
            root.screenState.display = false;
            root.screenState.annotate = false;
            root.screenState.earbuds = false;
            root.screenState.agentos = false;
            root.screenState.settings = false;
            root.screenState.clock = false;
            root.screenState.keyhelp = false;
            root.screenState.emoji = false;
            root.screenState.clipboard = false;
            panels.popouts.hasCurrent = false;
            bar.closeTray();
        }
    }

    StyledRect {
        anchors.fill: parent
        opacity: (root.screenState.session && Config.session.enabled) || panels.popouts.detachedMode !== "" ? 0.5 : 0
        color: Colours.palette.m3scrim

        Behavior on opacity {
            Anim {
                type: Anim.SlowEffects
            }
        }
    }

    Item {
        anchors.fill: parent
        opacity: Glass.panels ? 1 : root.surfaceColour.a
        layer.enabled: true
        layer.effect: Glass.panels ? glassBlobEffect : shadowEffect

        BlobGroup {
            id: blobGroup

            color: Glass.panels ? Qt.alpha(root.surfaceColour, 1) : root.surfaceColour
            smoothing: root.contentItem.Config.border.smoothing
        }

        BlobInvertedRect {
            anchors.fill: parent
            anchors.margins: -50 // Make border thicker to smooth out bulge from closed drawers
            group: blobGroup
            radius: root.borderRounding
            borderLeft: bar.implicitWidth - anchors.margins - root.sdfBorderOffset
            borderRight: root.borderThickness - anchors.margins - root.sdfBorderOffset
            // Avec l'île, le bord haut disparaît : elle sort directement du haut de l'écran
            borderTop: (Island.hideTopBorder ? 0 : root.borderThickness) - anchors.margins - root.sdfBorderOffset
            borderBottom: root.borderThickness - anchors.margins - root.sdfBorderOffset
        }

        PanelBg {
            id: dashBg


            panel: panels.dashboard
            deformAmount: 0.1
            visible: panels.dashboard.visible
            // Le verre naît de l'île (même taille, même place) et grandit jusqu'au panneau.
            // Le haut dépasse de l'écran : seuls les coins du bas sont arrondis.
            radius: Math.min(panels.dashboard.fromH / 2, 32) + (Tokens.rounding.extraLarge - Math.min(panels.dashboard.fromH / 2, 32)) * panels.dashboard.morph
            x: panel.x + bar.implicitWidth + (panel.width - panels.dashboard.curW) / 2
            implicitWidth: panels.dashboard.curW
            // Fermé : rangé bien au-dessus de l'écran (sinon il se fond dans l'île au repos et change ses bords)
            y: panels.dashboard.visible ? -radius : -radius - 200
            implicitHeight: panels.dashboard.visible ? Math.max(0, panel.y + root.borderThickness + panels.dashboard.visBottom) + radius : radius
        }

        // Épaules du dashboard (Notes, Tâches…) : il sort du bord de l'écran comme l'île
        Shoulders {
            lx: dashBg.x
            rx: dashBg.x + dashBg.width
            // Même épaules que l'île au départ, puis celles du panneau
            s: panels.dashboard.visible ? Math.min(18, panels.dashboard.fromH * 0.55) + (26 - Math.min(18, panels.dashboard.fromH * 0.55)) * panels.dashboard.morph : 0
        }

        // L'île fait partie de la forme fluide : même verre, même fusion que les panneaux.
        // Le rectangle dépasse au-dessus de l'écran pour que seuls les coins du bas soient arrondis.
        PanelBg {
            id: islandBg

            panel: panels.island
            deformAmount: 0.12
            radius: panels.island.radius
            // Repliée : le rectangle remonte bien au-dessus de l'écran pour que la fusion ne laisse aucune bosse
            y: -radius - Math.max(0, 30 - panels.island.h * 3)
            implicitHeight: panels.island.h + radius
        }

        // Épaules de l'île : deux arrondis concaves qui la font sortir du bord de l'écran
        Shoulders {
            lx: islandBg.x
            rx: islandBg.x + islandBg.width
            s: Math.min(18, panels.island.h * 0.55)
        }

        // Centre de contrôle : même verre, collé au haut de l'écran
        PanelBg {
            id: ccBg

            readonly property var cc: panels.controlCenter
            readonly property real fromR: Math.min((cc.fromBottom + root.borderThickness) / 2, 32)

            panel: panels.controlCenter
            deformAmount: 0.08
            // Le verre part de l'île (même place, même taille) et file vers le coin haut droit
            radius: fromR + (30 - fromR) * cc.morph
            x: cc.curX + bar.implicitWidth
            implicitWidth: cc.curW
            // Fermé : rangé au-dessus de l'écran (sinon il se fondrait dans l'île au repos)
            y: cc.visible ? -radius : -radius - 200
            implicitHeight: cc.visible ? Math.max(0, cc.curBottom + root.borderThickness) + radius : radius
            visible: cc.visible
        }

        Shoulders {
            lx: ccBg.x
            rx: ccBg.x + ccBg.width
            s: panels.controlCenter.visible ? Math.min(18, (panels.controlCenter.fromBottom + root.borderThickness) * 0.55) + (22 - Math.min(18, (panels.controlCenter.fromBottom + root.borderThickness) * 0.55)) * panels.controlCenter.morph : 0
        }

        // Spotlight : même verre que l'île ; il s'en détache comme une goutte
        PanelBg {
            id: spotBg

            readonly property var sp: panels.spotlight

            panel: panels.spotlight
            deformAmount: 0.1
            visible: sp.visible
            radius: sp.curR
            x: sp.curX + bar.implicitWidth
            implicitWidth: sp.curW
            y: sp.visible ? sp.curTop + root.borderThickness : -400
            implicitHeight: sp.visible ? Math.max(0, sp.curBottom - sp.curTop) : 0
        }

        // Calculatrice : même goutte que Spotlight
        PanelBg {
            id: calcBg

            readonly property var cp: panels.calculator

            panel: panels.calculator
            deformAmount: 0.1
            visible: cp.visible
            radius: cp.curR
            x: cp.curX + bar.implicitWidth
            implicitWidth: cp.curW
            y: cp.visible ? cp.curTop + root.borderThickness : -400
            implicitHeight: cp.visible ? Math.max(0, cp.curBottom - cp.curTop) : 0
        }

        // Assistant vocal : même goutte
        PanelBg {
            id: siriBg

            readonly property var dp: panels.siri

            panel: panels.siri
            deformAmount: 0.1
            visible: dp.visible
            radius: dp.curR
            x: dp.curX + bar.implicitWidth
            implicitWidth: dp.curW
            y: dp.visible ? dp.curTop + root.borderThickness : -400
            implicitHeight: dp.visible ? Math.max(0, dp.curBottom - dp.curTop) : 0
        }

        // Outils d'écriture : même goutte
        PanelBg {
            id: writingBg

            readonly property var dp: panels.writing

            panel: panels.writing
            deformAmount: 0.1
            visible: dp.visible
            radius: dp.curR
            x: dp.curX + bar.implicitWidth
            implicitWidth: dp.curW
            y: dp.visible ? dp.curTop + root.borderThickness : -400
            implicitHeight: dp.visible ? Math.max(0, dp.curBottom - dp.curTop) : 0
        }

        // Traduction : même goutte
        PanelBg {
            id: translateBg

            readonly property var dp: panels.translate

            panel: panels.translate
            deformAmount: 0.1
            visible: dp.visible
            radius: dp.curR
            x: dp.curX + bar.implicitWidth
            implicitWidth: dp.curW
            y: dp.visible ? dp.curTop + root.borderThickness : -400
            implicitHeight: dp.visible ? Math.max(0, dp.curBottom - dp.curTop) : 0
        }

        // Dictée : même goutte
        PanelBg {
            id: dictationBg

            readonly property var dp: panels.dictation

            panel: panels.dictation
            deformAmount: 0.1
            visible: dp.visible
            radius: dp.curR
            x: dp.curX + bar.implicitWidth
            implicitWidth: dp.curW
            y: dp.visible ? dp.curTop + root.borderThickness : -400
            implicitHeight: dp.visible ? Math.max(0, dp.curBottom - dp.curTop) : 0
        }

        // Projection : même goutte
        PanelBg {
            id: displayBg

            readonly property var dp: panels.display

            panel: panels.display
            deformAmount: 0.1
            visible: dp.visible
            radius: dp.curR
            x: dp.curX + bar.implicitWidth
            implicitWidth: dp.curW
            y: dp.visible ? dp.curTop + root.borderThickness : -400
            implicitHeight: dp.visible ? Math.max(0, dp.curBottom - dp.curTop) : 0
        }

        // Presse-papiers (Super + V) : même goutte de verre
        PanelBg {
            id: clipboardBg

            readonly property var gp: panels.clipboard

            panel: panels.clipboard
            deformAmount: 0.1
            visible: gp.visible
            radius: gp.curR
            x: gp.curX + bar.implicitWidth
            implicitWidth: gp.curW
            y: gp.visible ? gp.curTop + root.borderThickness : -400
            implicitHeight: gp.visible ? Math.max(0, gp.curBottom - gp.curTop) : 0
        }

        // Emojis (Super + .) : même goutte de verre
        PanelBg {
            id: emojiBg

            readonly property var gp: panels.emoji

            panel: panels.emoji
            deformAmount: 0.1
            visible: gp.visible
            radius: gp.curR
            x: gp.curX + bar.implicitWidth
            implicitWidth: gp.curW
            y: gp.visible ? gp.curTop + root.borderThickness : -400
            implicitHeight: gp.visible ? Math.max(0, gp.curBottom - gp.curTop) : 0
        }

        // Raccourcis (Super + H) : recherche façon Spotlight
        PanelBg {
            id: keyhelpBg

            readonly property var gp: panels.keyhelp

            panel: panels.keyhelp
            deformAmount: 0.1
            visible: gp.visible
            radius: gp.curR
            x: gp.curX + bar.implicitWidth
            implicitWidth: gp.curW
            y: gp.visible ? gp.curTop + root.borderThickness : -400
            implicitHeight: gp.visible ? Math.max(0, gp.curBottom - gp.curTop) : 0
        }

        // Horloge (Super + Maj + O) : même goutte de verre
        PanelBg {
            id: clockBg

            readonly property var gp: panels.clock

            panel: panels.clock
            deformAmount: 0.1
            visible: gp.visible
            radius: gp.curR
            x: gp.curX + bar.implicitWidth
            implicitWidth: gp.curW
            y: gp.visible ? gp.curTop + root.borderThickness : -400
            implicitHeight: gp.visible ? Math.max(0, gp.curBottom - gp.curTop) : 0
        }

        // Paramètres (Super + I) : Nexus dans la goutte de verre
        PanelBg {
            id: settingsBg

            readonly property var gp: panels.settings

            panel: panels.settings
            deformAmount: 0.1
            visible: gp.visible
            radius: gp.curR
            x: gp.curX + bar.implicitWidth
            implicitWidth: gp.curW
            y: gp.visible ? gp.curTop + root.borderThickness : -400
            implicitHeight: gp.visible ? Math.max(0, gp.curBottom - gp.curTop) : 0
        }

        // Annoter une capture : même goutte de verre
        PanelBg {
            id: annotateBg

            readonly property var gp: panels.annotate

            panel: panels.annotate
            deformAmount: 0.1
            visible: gp.visible
            radius: gp.curR
            x: gp.curX + bar.implicitWidth
            implicitWidth: gp.curW
            y: gp.visible ? gp.curTop + root.borderThickness : -400
            implicitHeight: gp.visible ? Math.max(0, gp.curBottom - gp.curTop) : 0
        }

        // Écouteurs 3D (Super + Maj + B) : même goutte de verre façon AirPodsDesktop
        PanelBg {
            id: earbudsBg

            readonly property var gp: panels.earbuds

            panel: panels.earbuds
            deformAmount: 0.1
            visible: gp.visible
            radius: gp.curR
            x: gp.curX + bar.implicitWidth
            implicitWidth: gp.curW
            y: gp.visible ? gp.curTop + root.borderThickness : -400
            implicitHeight: gp.visible ? Math.max(0, gp.curBottom - gp.curTop) : 0
        }

        // Agent OS façon Katana (Super + Maj + A) : goutte de verre réfractive complète
        PanelBg {
            id: agentosBg

            readonly property var gp: panels.agentos

            panel: panels.agentos
            deformAmount: 0.08
            visible: gp.visible
            radius: gp.curR
            x: gp.curX + bar.implicitWidth
            implicitWidth: gp.curW
            y: gp.visible ? gp.curTop + root.borderThickness : -400
            implicitHeight: gp.visible ? Math.max(0, gp.curBottom - gp.curTop) : 0
        }

        // Dock : même verre ; replié, le rectangle descend bien sous l'écran (aucune bosse)
        PanelBg {
            id: dockBg

            panel: panels.dock
            deformAmount: 0.06
            radius: 26
            y: panel.y + root.borderThickness + panel.height - panels.dock.blobHeight + 30 * (1 - panels.dock.reveal)
            implicitHeight: panels.dock.blobHeight + radius
            // Replié : largeur nulle, sinon il creuse le bord bas du cadre
            implicitWidth: panels.dock.reveal > 0.001 ? panel.width : 0
            x: panel.x + bar.implicitWidth + (panels.dock.reveal > 0.001 ? 0 : panel.width / 2)
        }

        PanelBg {
            id: launcherBg


            panel: panels.launcher
            deformAmount: 0.1
        }

        PanelBg {
            id: sessionBg


            panel: panels.sessionWrapper
            deformAmount: 0.2
            x: panels.sessionWrapper.x + panels.session.x + bar.implicitWidth
            implicitWidth: panels.session.width
        }

        PanelBg {
            id: sidebarBg

            panel: panels.sidebar
            deformAmount: 0.03
            implicitHeight: panel.height * (1 / rawDeformMatrix.m22) + 2
            exclude: panels.sidebar.offsetScale > 0.08 ? [] : [utilsBg]
            bottomLeftRadius: Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius
        }

        PanelBg {
            id: osdBg


            panel: panels.osdWrapper
            deformAmount: 0.25
            x: panels.osdWrapper.x + panels.osd.x + bar.implicitWidth
            implicitWidth: panels.osd.width
        }

        // En mode verre, le panneau des notifications fusionne avec le cadre ;
        // sinon chaque carte flotte seule
        PanelBg {
            id: notifsBg

            panel: panels.notifications
            group: Glass.panels ? blobGroup : null
        }

        PanelBg {
            id: utilsBg

            panel: panels.utilities
            deformAmount: panels.sidebar.visible ? 0.1 : 0.15
            exclude: panels.sidebar.offsetScale > 0.08 ? [] : [sidebarBg]
            topLeftRadius: Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius
        }

        PanelBg {
            id: popoutBg


            // Extra width to prevent vertical movement deformation partially detaching panel from bar
            property real extraWidth: panels.popouts.isDetached ? 0 : 0.2

            panel: panels.popoutsWrapper
            deformAmount: panels.popouts.isDetached ? 0.05 : panels.popouts.hasCurrent ? 0.15 : 0.1
            x: panels.popoutsWrapper.x + panels.popouts.x + bar.implicitWidth - panels.popouts.width * extraWidth
            implicitWidth: panels.popouts.width * (1 + extraWidth)

            Behavior on extraWidth {
                Anim {}
            }
        }
    }

    Component {
        id: shadowEffect

        MultiEffect {
            shadowEnabled: true
            blurMax: 15
            shadowColor: Qt.alpha(Colours.palette.m3shadow, Math.max(0, root.shadowOpacity))
        }
    }

    // Scène optique complète lue par le verre « iOS 27 » : fond d'écran + fenêtres Wayland
    // capturées en direct (ScreencopyView par toplevel → aucune boucle infinie avec le shell).
    // Résolution native 1.0× hors mode éco/batterie pour une netteté rasoir iOS 27.
    readonly property list<var> visibleWindows: {
        if (!Glass.ios || !root.monitor)
            return [];
        const seen = new Set();
        const out = [];
        const addList = (arr, isSpecial) => {
            for (const t of (arr ?? [])) {
                if (!t || seen.has(t))
                    continue;
                const ipc = t.lastIpcObject;
                if (ipc && (ipc.hidden || ipc.mapped === false))
                    continue;
                seen.add(t);
                out.push({
                    toplevel: t,
                    special: isSpecial
                });
            }
        };
        addList(root.monitor.activeWorkspace?.toplevels.values, false);
        for (const t of (Hypr.toplevels.values ?? [])) {
            const ipc = t?.lastIpcObject;
            if (ipc?.pinned && t.monitor?.name === root.monitor.name)
                addList([t], false);
        }
        const special = root.monitor.lastIpcObject.specialWorkspace?.name;
        if (special)
            addList(Hypr.workspaces.values.find(ws => ws.name === special)?.toplevels.values, true);
        return out;
    }

    readonly property bool panelOpen: {
        const s = root.screenState;
        return panels.island.h > 46
            || interactions.containsMouse
            || s.controlCenter || s.spotlight || s.calculator || s.dashboard
            || s.launcher || s.session || s.sidebar
            || s.settings || s.clock || s.clipboard || s.emoji || s.keyhelp
            || s.display || s.siri || s.writing || s.translate || s.dictation
            || s.earbuds || s.agentos || s.annotate
            || panels.popouts.hasCurrent
            || panels.notifications.height > 0;
    }
    readonly property bool liveSceneActive: Glass.clearWindows && root.panelOpen && !root.hasFullscreen && !(UPower.onBattery && Glass.ecoOnBattery)

    function captureWindowsOnce(): void {
        if (!Glass.clearWindows)
            return;
        const n = liveWinsRepeater.count;
        for (let i = 0; i < n; i++) {
            const item = liveWinsRepeater.itemAt(i);
            if (item)
                item.grabFrame();
        }
        sceneRefresh.restart();
    }

    onPanelOpenChanged: {
        if (panelOpen)
            captureWindowsOnce();
    }

    Item {
        id: wallpaperSrc

        anchors.fill: parent

        Image {
            id: wallpaperImg

            readonly property real resScale: Glass.fastShader ? 0.75 : 1.0

            anchors.fill: parent
            asynchronous: true
            cache: false
            smooth: true
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(Math.max(1, Math.round(width * resScale)), Math.max(1, Math.round(height * resScale)))
            source: Glass.ios && Wallpapers.current ? `file://${Wallpapers.current}` : ""
        }

        Loader {
            id: wallpaperVid

            readonly property bool ready: status === Loader.Ready && item.playbackState === MediaPlayer.PlayingState && item.hasVideo

            anchors.fill: parent
            active: Glass.clearVideo && Wallpapers.isVideo(Wallpapers.animated) && !UPower.onBattery && !Wallpapers.showPreview

            sourceComponent: Video {
                source: "file://" + Wallpapers.animated
                fillMode: VideoOutput.PreserveAspectCrop
                loops: MediaPlayer.Infinite
                muted: true
                autoPlay: true
            }
        }

        // Fenêtres ouvertes composées par-dessus le fond d'écran uniquement si
        // Glass.windowCapture est activé (désactivé par défaut pour éviter les erreurs
        // fatales Wayland « invalid object » sur hyprland-toplevel-export-v1).
        Repeater {
            id: liveWinsRepeater

            model: Glass.clearWindows ? root.visibleWindows : []

            Item {
                id: winSceneItem

                required property var modelData
                readonly property var toplevel: modelData.toplevel
                readonly property var ipc: toplevel?.lastIpcObject ?? ({})
                readonly property bool ready: winCapture.hasContent && !winCapture.captureStopped && width > 0 && height > 0

                function grabFrame(): void {
                    if (!winCapture.live && !winCapture.captureStopped && winCapture.captureSource && width > 0 && height > 0)
                        winCapture.captureFrame();
                }

                x: (ipc.at?.[0] ?? 0) - (root.monitor?.x ?? 0)
                y: (ipc.at?.[1] ?? 0) - (root.monitor?.y ?? 0)
                width: Math.max(0, ipc.size?.[0] ?? 0)
                height: Math.max(0, ipc.size?.[1] ?? 0)
                z: {
                    const order = Math.max(0, 100 - (ipc.focusHistoryID ?? 50));
                    if (modelData.special)
                        return 600 + order;
                    if (ipc.pinned)
                        return 500 + order;
                    if ((ipc.fullscreen ?? 0) > 0)
                        return 400 + order;
                    if (ipc.floating)
                        return 200 + order;
                    return 10 + order;
                }

                onXChanged: sceneTrigger.restart()
                onYChanged: sceneTrigger.restart()
                onWidthChanged: sceneTrigger.restart()
                onHeightChanged: sceneTrigger.restart()
                onZChanged: sceneRefresh.restart()
                Component.onCompleted: sceneTrigger.restart()
                Component.onDestruction: sceneRefresh.restart()

                Connections {
                    target: winSceneItem.toplevel

                    function onTitleChanged(): void {
                        sceneTrigger.restart();
                    }
                }

                ClippingRectangle {
                    anchors.fill: parent
                    radius: (winSceneItem.ipc.fullscreen ?? 0) > 0 ? 0 : 15
                    color: "transparent"

                    ScreencopyView {
                        id: winCapture

                        property bool captureStopped: false

                        anchors.fill: parent
                        paintCursor: false
                        captureSource: (Glass.clearWindows && winSceneItem.width > 0 && winSceneItem.height > 0) ? (winSceneItem.toplevel?.wayland ?? null) : null // qmllint disable unresolved-type
                        live: root.liveSceneActive && !captureStopped
                        constraintSize.width: Math.max(1, Math.round(winSceneItem.width * wallpaperImg.resScale))
                        constraintSize.height: Math.max(1, Math.round(winSceneItem.height * wallpaperImg.resScale))

                        onCaptureSourceChanged: captureStopped = false
                        onStopped: captureStopped = true
                        onHasContentChanged: {
                            sceneRefresh.restart();
                            maskRefresh.restart();
                        }
                    }
                }
            }
        }
    }

    ShaderEffectSource {
        id: wallpaperTex

        readonly property real resScale: Glass.fastShader ? 0.75 : 1.0

        anchors.fill: parent
        sourceItem: wallpaperSrc
        hideSource: true
        live: false
        visible: false
        smooth: true
        mipmap: true
        textureSize: Qt.size(Math.max(1, Math.round(width * resScale)), Math.max(1, Math.round(height * resScale)))

        Connections {
            target: wallpaperImg

            function onStatusChanged(): void {
                if (wallpaperImg.status === Image.Ready)
                    wallpaperTex.scheduleUpdate();
            }
        }

        // Panneau ouvert / survolé : réfraction temps réel fluide (~24 i/s) des fenêtres sous le verre
        Timer {
            running: root.liveSceneActive && liveWinsRepeater.count > 0
            repeat: true
            interval: 42
            onTriggered: wallpaperTex.scheduleUpdate()
        }

        // Au repos sur secteur : synchronisation douce de l'île et du Dock (0 FPS sur batterie)
        Timer {
            running: Glass.clearWindows && !root.panelOpen && !root.hasFullscreen && !UPower.onBattery && liveWinsRepeater.count > 0
            repeat: true
            interval: 2200
            onTriggered: root.captureWindowsOnce()
        }

        // Fond animé vu à travers le verre : 12 images/s suffisent
        Timer {
            running: wallpaperVid.ready && !root.liveSceneActive
            repeat: true
            interval: 83
            onTriggered: wallpaperTex.scheduleUpdate()
        }

        // Retour à l'image fixe (débranché) : la texture ne doit pas garder la dernière image vidéo
        Connections {
            target: wallpaperVid

            function onReadyChanged(): void {
                wallpaperTex.scheduleUpdate();
            }
        }
    }

    // Déclenche une capture ponctuelle après mouvement/changement de fenêtre (0 % CPU continu)
    Timer {
        id: sceneTrigger

        interval: 90
        onTriggered: root.captureWindowsOnce()
    }

    Timer {
        id: sceneRefresh

        interval: 60
        onTriggered: {
            if (Glass.ios)
                wallpaperTex.scheduleUpdate();
        }
    }

    // Masque bi-canal des fenêtres :
    // - canal R = présence d'une fenêtre (micro-polissage optique de lecture au centre, bord 100 % net)
    // - canal G = fenêtre non encore capturée (repli sur le flou Hyprland sans flash du fond d'écran)
    Item {
        id: windowMask

        anchors.fill: parent
        visible: false

        Repeater {
            model: root.visibleWindows

            Rectangle {
                required property var modelData
                required property int index
                readonly property var ipc: modelData.toplevel?.lastIpcObject ?? ({})
                readonly property Item sceneItem: liveWinsRepeater.count > index ? liveWinsRepeater.itemAt(index) : null
                readonly property bool captured: Glass.clearWindows && (sceneItem?.ready ?? false)

                x: (ipc.at?.[0] ?? 0) - (root.monitor?.x ?? 0)
                y: (ipc.at?.[1] ?? 0) - (root.monitor?.y ?? 0)
                width: Math.max(0, ipc.size?.[0] ?? 0)
                height: Math.max(0, ipc.size?.[1] ?? 0)
                radius: (ipc.fullscreen ?? 0) > 0 ? 0 : 15
                color: Qt.rgba(1, captured ? 0 : 1, 0, 1)

                onXChanged: maskRefresh.restart()
                onYChanged: maskRefresh.restart()
                onWidthChanged: maskRefresh.restart()
                onHeightChanged: maskRefresh.restart()
                onCapturedChanged: maskRefresh.restart()
                Component.onCompleted: maskRefresh.restart()
                Component.onDestruction: maskRefresh.restart()
            }
        }
    }

    ShaderEffectSource {
        id: windowMaskTex

        anchors.fill: parent
        sourceItem: windowMask
        hideSource: true
        live: false
        visible: false
        smooth: true
        mipmap: true
        textureSize: Qt.size(Math.max(1, Math.round(width / 4)), Math.max(1, Math.round(height / 4)))

        Component.onCompleted: maskRefresh.restart()
    }

    // Rafraîchit le masque des fenêtres uniquement sur changement Hyprland (0 FPS au repos)
    Timer {
        id: maskRefresh

        interval: 55
        onTriggered: {
            if (Glass.ios)
                windowMaskTex.scheduleUpdate();
        }
    }

    Connections {
        target: Hypr

        function onFocusedWorkspaceChanged(): void {
            maskRefresh.restart();
            if (Glass.clearWindows)
                sceneTrigger.restart();
        }

        function onActiveWsIdChanged(): void {
            maskRefresh.restart();
            if (Glass.clearWindows)
                sceneTrigger.restart();
        }

        function onActiveToplevelChanged(): void {
            if (Glass.clearWindows)
                sceneTrigger.restart();
        }
    }

    Connections {
        target: Hypr.toplevels

        function onValuesChanged(): void {
            maskRefresh.restart();
            if (Glass.clearWindows)
                sceneTrigger.restart();
        }
    }

    Connections {
        target: root.monitor

        function onActiveWorkspaceChanged(): void {
            maskRefresh.restart();
            if (Glass.clearWindows)
                sceneTrigger.restart();
        }
    }

    // Cadre, barre, sidebar et utilitaires en liquid glass
    Component {
        id: glassBlobEffect

        ShaderEffect {
            // Uniformes du style iOS (ignorés par le shader classique)
            readonly property vector4d zone: Qt.vector4d(bar.implicitWidth, Island.hideTopBorder ? 0 : root.borderThickness, root.borderThickness, root.borderThickness)
            readonly property real refraction: (wallpaperImg.status === Image.Ready || liveWinsRepeater.count > 0) ? 1 : 0
            readonly property real thickAlpha: Glass.thickAlpha
            readonly property real unknownBg: 0
            readonly property real clearGlass: Glass.clear ? 1 : 0
            readonly property real clearVeil: Glass.strength(Colours.light ? 0.20 : 0.15)
            readonly property var wallpaper: wallpaperTex
            readonly property var windows: windowMaskTex

            readonly property vector2d texel: Qt.vector2d(1 / Math.max(1, width), 1 / Math.max(1, height))
            readonly property vector3d tint: Qt.vector3d(root.surfaceColour.r, root.surfaceColour.g, root.surfaceColour.b)
            readonly property real tintAlpha: Glass.strength(Glass.ios ? (Colours.light ? 0.20 : 0.14) : Colours.light ? 0.48 : 0.38)
            readonly property real light: Colours.light ? 1.22 : 1.05
            // Ombre portée maintenue sous ignore_alpha (0.10) pour éviter tout halo de flou Hyprland ;
            // coupée sur batterie (hors ultra) → sortie shader en 1 lecture sur 90 %+ de l'écran.
            readonly property real shadowStrength: (UPower.onBattery && Glass.ecoOnBattery) ? 0 : 0.095 * Math.max(0, root.shadowOpacity) / 0.7
            readonly property point mouse: interactions.containsMouse
                ? Qt.point(interactions.mouseX / Math.max(1, width), interactions.mouseY / Math.max(1, height))
                : Qt.point(0.5, 0.0)
            property real hover: interactions.containsMouse ? 1 : 0

            Behavior on hover {
                NumberAnimation {
                    duration: 350
                    easing.type: Easing.OutCubic
                }
            }

            fragmentShader: Qt.resolvedUrl(Quickshell.shellPath(Glass.ios ? (Glass.fastShader ? "assets/shaders/liquidios-fast.frag.qsb" : "assets/shaders/liquidios.frag.qsb") : "assets/shaders/glassblob.frag.qsb"))
        }
    }

    Interactions {
        id: interactions

        screen: root.screen
        popouts: panels.popouts
        screenState: root.screenState
        panels: panels
        bar: bar
        borderThickness: root.borderLayoutThickness
        fullscreen: root.hasFullscreen

        Panels {
            id: panels

            screen: root.screen
            screenState: root.screenState
            bar: bar
            borderThickness: root.borderThickness

            utilities.horizontalStretch: (sidebarBg.rawDeformMatrix.m11 - 1) / 2 + 1
            utilities.deformMatrix: utilsBg.rawDeformMatrix

            dashboard.transform: Matrix4x4 {
                matrix: dashBg.deformMatrix
            }
            island.fullscreen: root.hasFullscreen
            dock.fullscreen: root.hasFullscreen
            controlCenter.transform: Matrix4x4 {
                matrix: ccBg.deformMatrix
            }
            clipboard.transform: Matrix4x4 {
                matrix: clipboardBg.deformMatrix
            }
            emoji.transform: Matrix4x4 {
                matrix: emojiBg.deformMatrix
            }
            keyhelp.transform: Matrix4x4 {
                matrix: keyhelpBg.deformMatrix
            }
            clock.transform: Matrix4x4 {
                matrix: clockBg.deformMatrix
            }
            settings.transform: Matrix4x4 {
                matrix: settingsBg.deformMatrix
            }
            annotate.transform: Matrix4x4 {
                matrix: annotateBg.deformMatrix
            }
            earbuds.transform: Matrix4x4 {
                matrix: earbudsBg.deformMatrix
            }
            agentos.transform: Matrix4x4 {
                matrix: agentosBg.deformMatrix
            }
            display.transform: Matrix4x4 {
                matrix: displayBg.deformMatrix
            }
            siri.transform: Matrix4x4 {
                matrix: siriBg.deformMatrix
            }
            writing.transform: Matrix4x4 {
                matrix: writingBg.deformMatrix
            }
            translate.transform: Matrix4x4 {
                matrix: translateBg.deformMatrix
            }
            dictation.transform: Matrix4x4 {
                matrix: dictationBg.deformMatrix
            }
            calculator.transform: Matrix4x4 {
                matrix: calcBg.deformMatrix
            }
            spotlight.transform: Matrix4x4 {
                matrix: spotBg.deformMatrix
            }
            island.transform: Matrix4x4 {
                matrix: islandBg.deformMatrix
            }
            launcher.transform: Matrix4x4 {
                matrix: launcherBg.deformMatrix
            }
            session.transform: Matrix4x4 {
                matrix: sessionBg.deformMatrix
            }
            sidebar.transform: Matrix4x4 {
                matrix: sidebarBg.deformMatrix
            }
            notifications.transform: Matrix4x4 {
                matrix: Glass.panels ? notifsBg.deformMatrix : Qt.matrix4x4()
            }
            osd.transform: Matrix4x4 {
                matrix: osdBg.deformMatrix
            }
            utilities.transform: Matrix4x4 {
                matrix: utilsBg.deformMatrix
            }
            popouts.transform: Matrix4x4 {
                matrix: popoutBg.deformMatrix
            }
        }

        BarWrapper {
            id: bar

            anchors.top: parent.top
            anchors.bottom: parent.bottom

            screen: root.screen
            screenState: root.screenState
            popouts: panels.popouts

            fullscreen: root.hasFullscreen
        }
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "rootWindow"
        component: root
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "interactionWrapper"
        component: interactions
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "bar"
        component: bar
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "panels"
        component: panels
    }

    // Deux arrondis concaves en haut d'un panneau collé au bord de l'écran (île, dashboard, centre de contrôle)
    component Shoulders: Shape {
        id: shoulders

        required property real s
        required property real lx
        required property real rx

        anchors.fill: parent
        visible: Island.hideTopBorder && s > 0.5
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: blobGroup.color
            strokeColor: "transparent"
            startX: shoulders.lx - shoulders.s
            startY: -1
            PathLine {
                x: shoulders.lx + 1
                y: -1
            }
            PathLine {
                x: shoulders.lx + 1
                y: shoulders.s
            }
            PathArc {
                x: shoulders.lx - shoulders.s
                y: 0
                radiusX: shoulders.s
                radiusY: shoulders.s
                direction: PathArc.Counterclockwise
            }
        }

        ShapePath {
            fillColor: blobGroup.color
            strokeColor: "transparent"
            startX: shoulders.rx + shoulders.s
            startY: -1
            PathLine {
                x: shoulders.rx - 1
                y: -1
            }
            PathLine {
                x: shoulders.rx - 1
                y: shoulders.s
            }
            PathArc {
                x: shoulders.rx + shoulders.s
                y: 0
                radiusX: shoulders.s
                radiusY: shoulders.s
            }
        }
    }

    component PanelBg: BlobRect {
        required property Item panel
        property real deformAmount: 0.15

        group: blobGroup
        x: panel.x + bar.implicitWidth
        y: panel.y + root.borderThickness
        implicitWidth: panel.width
        implicitHeight: panel.height
        radius: Tokens.rounding.extraLarge
        deformScale: (deformAmount * Config.appearance.deformScale) / 10000
    }
}
