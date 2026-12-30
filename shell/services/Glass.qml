pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

// Réglages du liquid glass de tout le shell : barre, cadre, sidebar, utilitaires, OSD, launcher,
// session, dashboard, menus de la barre et écran de verrouillage.
// Réglable en direct dans Paramètres (Super + I) → Fond d'écran et style → Liquid glass,
// enregistré dans ~/.config/ano-shell/glass.json (modifiable à la main aussi) :
//   shell       : "classic" (verre teinté, le compromis) | "ios" (verre plein) | "off" (opaque)
//   gtk         : "nautilus" | "complet" | "off" (appliqué par ano-shell theme)
//   density     : intensité du verre de 0 (très transparent) à 1 (presque opaque), 0.5 = réglage d'origine
//   performance : "ultra" (puissance maximale, shader haute précision, panneaux préchargés)
//                 | "eco" (fluide & autonomie, même rendu Liquid Glass, shader ~2× plus léger, panneaux à la demande)
//                 | "auto" (s'adapte automatiquement entre secteur et batterie)
// Les notifications restent en verre dans tous les cas.
Singleton {
    id: root

    readonly property bool panels: opts.shell !== "off"
    // Rendu du verre : "ios" = liquid glass façon iOS 26/27 (verre clair, réfraction, franges
    // de couleur, épaisseur) ; "classic" = le verre précédent (teinte + flou + liseré).
    readonly property string style: opts.shell === "ios" ? "ios" : "classic"
    readonly property string shellMode: opts.shell
    readonly property string gtkMode: opts.gtk
    // Profil de performance normalisé (accepte aussi les alias "quality"/"balanced")
    readonly property string perfMode: (opts.performance === "ultra" || opts.performance === "quality")
        ? "ultra"
        : (opts.performance === "eco" || opts.performance === "balanced")
            ? "eco"
            : "auto"
    readonly property bool ultra: perfMode === "ultra"
    readonly property bool fastShader: perfMode === "eco" || (perfMode === "auto" && UPower.onBattery)
    readonly property bool lazyPanels: !ultra
    readonly property bool ecoOnBattery: !ultra
    readonly property bool ios: panels && style === "ios"
    // Verre optique net façon iOS 27 / macOS 27 : réfracte le fond d'écran net partout.
    // Sur les fenêtres ouvertes, la capture live par ScreencopyView (hyprland-toplevel-export-v1)
    // peut provoquer une erreur fatale Wayland « invalid object » lors de l'ouverture/fermeture
    // d'une fenêtre (ex. VirtualBox, scrcpy/ADB) : elle est donc désactivée par défaut
    // (repli natif sur le flou Hyprland sans flash ni crash).
    // Activable à la main via `"windowCapture": true` dans ~/.config/ano-shell/glass.json.
    readonly property bool clear: ios
    readonly property bool clearWindows: clear && opts.windowCapture
    // Le verre montre aussi le fond animé (2ᵉ lecture de la vidéo, sur secteur seulement et hors mode eco).
    readonly property bool clearVideo: clear && perfMode !== "eco"
    // Boutons et interrupteurs façon macOS (reflet, liseré, curseur lentille). false = style d'origine.
    readonly property bool controls: panels
    // Contrôles en verre bombé (shader glasscontrol) au lieu des simples dégradés. false = version d'avant.
    readonly property bool lensControls: controls
    // Opacité maximale du voile quand le fond contraste fortement : reste cristallin façon iOS 27.
    readonly property real thickAlpha: strength(Colours.light ? 0.30 : 0.23)

    // Intensité du verre (curseur des Paramètres) : 0.5 garde les opacités d'origine
    readonly property real density: Math.max(0, Math.min(1, opts.density))

    // Opacité d'origine → opacité selon l'intensité choisie
    function strength(base: real): real {
        if (density <= 0.5)
            return base * (0.35 + 1.3 * density);
        return base + (0.90 - base) * (density - 0.5) * 2;
    }

    // Chaque carte en verre (couleur venant de tile()) devient sa propre pièce de verre
    // bombée (biseau, reflets, liseré), comme les widgets d'iOS 27. Sur batterie (hors ultra),
    // simple liseré léger (0 shader par carte) ; les petits contrôles gardent leur lentille.
    readonly property bool tileLens: lensControls && !(UPower.onBattery && ecoOnBattery)

    function isTile(c: color): bool {
        if (!panels || c.a < 0.02 || c.a > 0.17)
            return false;
        const o = Colours.palette.m3onSurface;
        return Math.abs(c.r - o.r) + Math.abs(c.g - o.g) + Math.abs(c.b - o.b) < 0.03;
    }

    // Fond des cartes à l'intérieur d'un panneau en verre : capsule cristalline transparente
    function tile(original: color): color {
        if (!panels)
            return original;
        const depth = Math.abs(original.hslLightness - Colours.palette.m3surface.hslLightness);
        const alpha = ios
            ? Math.max(0.026, Math.min(0.125, 0.03 + depth * 0.76))
            : Math.max(0.035, Math.min(0.16, 0.04 + depth * 0.9));
        return Qt.alpha(Colours.palette.m3onSurface, alpha);
    }

    function set(key: string, value: var): void {
        if (opts[key] === value)
            return;
        opts[key] = value;
        file.writeAdapter();
        if (key === "gtk")
            Quickshell.execDetached(["ano-shell", "glass", "--gtk", value]);
        else if (key === "density")
            gtkTimer.restart();
    }

    // Le curseur bouge en continu : on ne régénère le style GTK qu'une fois relâché
    Timer {
        id: gtkTimer

        interval: 450
        onTriggered: Quickshell.execDetached(["ano-shell", "theme", "--gtk-only"])
    }

    FileView {
        id: file

        path: `${Quickshell.env("HOME")}/.config/ano-shell/glass.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound)
                writeAdapter();
        }

        JsonAdapter {
            id: opts

            property string shell: "ios"
            property string gtk: "nautilus"
            property real density: 0.5
            property string performance: "auto"
            property bool windowCapture: false
        }
    }
}
