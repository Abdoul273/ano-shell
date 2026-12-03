import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window

ApplicationWindow {
    id: win
    visible: true
    width: 1120
    height: 700
    minimumWidth: 740
    minimumHeight: 460
    title: Finder.currentTitle + " — Finder"
    color: "transparent"
    flags: Qt.Window | Qt.FramelessWindowHint

    // Synchronisation du singleton FinderTheme avec le contrôleur C++
    function syncTheme() {
        FinderTheme.dark = Finder.darkMode
        FinderTheme.tahoe = Finder.tahoeMode
        FinderTheme.accent = Finder.accentColor
    }
    Component.onCompleted: syncTheme()

    property string renamingPath: ""
    property string toastText: ""
    property bool toastError: false

    function triggerNewFolder() {
        const created = Finder.createFolder()
        if (created.length > 0) {
            renamingPath = created
        }
    }

    function triggerNewFile() {
        const created = Finder.createFile()
        if (created.length > 0) {
            renamingPath = created
        }
    }

    function triggerQuickLook(pathOpt) {
        const p = (pathOpt && pathOpt.length > 0) ? pathOpt : Finder.model.primarySelectedPath
        if (p && p.length > 0) {
            quickLook.openFor(p)
        }
    }

    function triggerInspector(pathOpt) {
        const p = (pathOpt && pathOpt.length > 0)
            ? pathOpt
            : (Finder.model.primarySelectedPath.length > 0 ? Finder.model.primarySelectedPath : Finder.currentPath)
        if (p && p.length > 0 && !p.includes("://")) {
            inspector.openFor(p)
        }
    }

    Connections {
        target: Finder
        function onThemeChanged() {
            win.syncTheme()
        }
        function onToastMessage(text, isError) {
            win.toastText = text
            win.toastError = isError
            toastBanner.visible = true
            toastTimer.restart()
        }
    }

    Timer {
        id: toastTimer
        interval: 2400
        onTriggered: toastBanner.visible = false
    }

    // ---- Raccourcis clavier complets façon Finder macOS ----
    Shortcut { sequence: "Ctrl+T"; onActivated: Finder.newTab() }
    Shortcut { sequence: "Ctrl+W"; onActivated: Finder.tabs.length > 1 ? Finder.closeTab(Finder.activeTabIndex) : win.close() }
    Shortcut { sequence: "Ctrl+L"; onActivated: toolbar.openPathEditor() }
    Shortcut { sequence: "Ctrl+F"; onActivated: toolbar.focusSearch() }
    Shortcut { sequence: "Ctrl+I"; onActivated: win.triggerInspector("") }
    Shortcut { sequence: "Ctrl+Shift+N"; onActivated: win.triggerNewFolder() }
    Shortcut { sequence: "Ctrl+Shift+."; onActivated: Finder.model.showHidden = !Finder.model.showHidden }
    Shortcut { sequence: "Ctrl+H"; onActivated: Finder.model.showHidden = !Finder.model.showHidden }
    Shortcut { sequence: "Ctrl+1"; onActivated: Finder.viewMode = "icons" }
    Shortcut { sequence: "Ctrl+2"; onActivated: Finder.viewMode = "list" }
    Shortcut { sequence: "Ctrl+3"; onActivated: Finder.viewMode = "columns" }
    Shortcut { sequence: "Ctrl+A"; onActivated: Finder.model.selectAll() }
    Shortcut { sequence: "Ctrl+C"; onActivated: Finder.copyToClipboard(Finder.model.selectedPaths) }
    Shortcut { sequence: "Ctrl+X"; onActivated: Finder.cutToClipboard(Finder.model.selectedPaths) }
    Shortcut { sequence: "Ctrl+V"; onActivated: Finder.pasteInto() }
    Shortcut { sequence: "Ctrl+D"; onActivated: Finder.duplicatePaths(Finder.model.selectedPaths) }
    Shortcut { sequence: "F2"; onActivated: { if (Finder.model.primarySelectedPath.length > 0) win.renamingPath = Finder.model.primarySelectedPath } }
    Shortcut { sequence: "F5"; onActivated: Finder.refreshAll() }
    Shortcut { sequence: "Ctrl+R"; onActivated: Finder.refreshAll() }
    Shortcut { sequence: "Alt+Left"; onActivated: Finder.goBack() }
    Shortcut { sequence: "Alt+Right"; onActivated: Finder.goForward() }
    Shortcut { sequence: "Alt+Up"; onActivated: Finder.goUp() }
    Shortcut { sequence: "Backspace"; onActivated: Finder.goUp() }
    Shortcut { sequence: "Delete"; onActivated: { if (Finder.model.selectedCount > 0 && !Finder.model.isTrash) Finder.moveToTrash(Finder.model.selectedPaths) } }
    Shortcut {
        sequence: "Space"
        onActivated: {
            if (quickLook.visible) {
                quickLook.close()
            } else if (win.renamingPath.length === 0 && !toolbar.pathEditMode) {
                win.triggerQuickLook("")
            }
        }
    }
    Shortcut {
        sequence: "Return"
        onActivated: {
            if (win.renamingPath.length === 0 && !toolbar.pathEditMode && !quickLook.visible && !inspector.visible) {
                const p = Finder.model.primarySelectedPath
                if (p.length > 0) Finder.openPath(p)
            }
        }
    }

    // ---- Surface principale Liquid Glass ----
    Rectangle {
        id: frame
        anchors.fill: parent
        radius: win.visibility === Window.Maximized ? 0 : FinderTheme.windowRadius
        color: FinderTheme.windowBg
        border.width: win.visibility === Window.Maximized ? 0 : 1
        border.color: FinderTheme.borderRim
        clip: true

        // Reflet supérieur cristal (Tahoe)
        Rectangle {
            visible: FinderTheme.tahoe && win.visibility !== Window.Maximized
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: FinderTheme.windowRadius
            anchors.rightMargin: FinderTheme.windowRadius
            height: 1
            color: FinderTheme.specularTop
            z: 20
        }

        RowLayout {
            anchors.fill: parent
            anchors.margins: FinderTheme.tahoe ? 10 : 0
            spacing: FinderTheme.tahoe ? 10 : 0

            // Barre latérale flottante (Tahoe) ou accolée (Sequoia)
            Sidebar {
                id: sidebar
                windowRef: win
                Layout.fillHeight: true
                Layout.preferredWidth: 232
                onNavigateRequested: function(path) {
                    win.renamingPath = ""
                    Finder.navigate(path)
                }
            }

            // Zone principale : Toolbar + Onglets + Vue courante + Barre de chemin/état
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                Toolbar {
                    id: toolbar
                    windowRef: win
                    Layout.fillWidth: true
                    onRequestNewFolder: win.triggerNewFolder()
                    onRequestInspector: win.triggerInspector("")
                    onRequestQuickLook: win.triggerQuickLook("")
                }

                FinderTabBar {
                    Layout.fillWidth: true
                }

                // Séparateur discret sous la barre d'outils
                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: FinderTheme.divider
                }

                // Contenu : Vue Icônes / Liste / Colonnes
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    IconGridView {
                        anchors.fill: parent
                        visible: Finder.viewMode === "icons"
                        renamingPath: win.renamingPath
                        onRenamingPathChanged: win.renamingPath = renamingPath
                        onOpenContextMenu: function(gx, gy, itemData) {
                            ctxMenu.openAt(gx, gy, itemData, Finder.model.selectedPaths)
                        }
                        onRequestQuickLook: function(p) { win.triggerQuickLook(p) }
                        onFinishRename: function(oldP, newN) { Finder.renamePath(oldP, newN) }
                    }

                    ListViewPane {
                        anchors.fill: parent
                        visible: Finder.viewMode === "list"
                        renamingPath: win.renamingPath
                        onRenamingPathChanged: win.renamingPath = renamingPath
                        onOpenContextMenu: function(gx, gy, itemData) {
                            ctxMenu.openAt(gx, gy, itemData, Finder.model.selectedPaths)
                        }
                        onFinishRename: function(oldP, newN) { Finder.renamePath(oldP, newN) }
                    }

                    ColumnViewPane {
                        anchors.fill: parent
                        visible: Finder.viewMode === "columns"
                        onOpenContextMenu: function(gx, gy, itemData) {
                            ctxMenu.openAt(gx, gy, itemData, itemData ? [itemData.path] : [])
                        }
                        onRequestQuickLook: function(p) { win.triggerQuickLook(p) }
                    }
                }

                PathStatusBar {
                    Layout.fillWidth: true
                }
            }
        }

        // Menu contextuel
        FinderContextMenu {
            id: ctxMenu
            onRequestRename: function(p) { win.renamingPath = p }
            onRequestInspector: function(p) { win.triggerInspector(p) }
            onRequestQuickLook: function(p) { win.triggerQuickLook(p) }
            onRequestNewFolder: win.triggerNewFolder()
            onRequestNewFile: win.triggerNewFile()
        }

        // Quick Look (Espace)
        QuickLookOverlay {
            id: quickLook
        }

        // Panneau Lire les informations (Ctrl+I)
        InspectorDialog {
            id: inspector
        }

        // Toast discret en bas au centre
        Rectangle {
            id: toastBanner
            visible: false
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 64
            height: 32
            width: toastLabel.implicitWidth + 28
            radius: 16
            color: win.toastError ? Qt.rgba(0.75, 0.16, 0.16, 0.94) : FinderTheme.panelBg
            border.width: 1
            border.color: win.toastError ? Qt.rgba(1, 0.5, 0.5, 0.4) : FinderTheme.borderRim
            z: 100

            Text {
                id: toastLabel
                anchors.centerIn: parent
                text: win.toastText
                font.family: FinderTheme.fontFamily
                font.pixelSize: 12
                font.weight: Font.Medium
                color: win.toastError ? "#FFFFFF" : FinderTheme.textPrimary
            }
        }

        // Poignées de redimensionnement Wayland (fenêtre sans bordure)
        MouseArea {
            anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
            width: 5; cursorShape: Qt.SizeHorCursor
            onPressed: win.startSystemResize(Qt.LeftEdge)
        }
        MouseArea {
            anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom
            width: 5; cursorShape: Qt.SizeHorCursor
            onPressed: win.startSystemResize(Qt.RightEdge)
        }
        MouseArea {
            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
            height: 5; cursorShape: Qt.SizeVerCursor
            onPressed: win.startSystemResize(Qt.TopEdge)
        }
        MouseArea {
            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
            height: 5; cursorShape: Qt.SizeVerCursor
            onPressed: win.startSystemResize(Qt.BottomEdge)
        }
        MouseArea {
            anchors.right: parent.right; anchors.bottom: parent.bottom
            width: 12; height: 12; cursorShape: Qt.SizeFDiagCursor
            onPressed: win.startSystemResize(Qt.RightEdge | Qt.BottomEdge)
        }
        MouseArea {
            anchors.left: parent.left; anchors.bottom: parent.bottom
            width: 12; height: 12; cursorShape: Qt.SizeBDiagCursor
            onPressed: win.startSystemResize(Qt.LeftEdge | Qt.BottomEdge)
        }
        MouseArea {
            anchors.right: parent.right; anchors.top: parent.top
            width: 12; height: 12; cursorShape: Qt.SizeBDiagCursor
            onPressed: win.startSystemResize(Qt.RightEdge | Qt.TopEdge)
        }
        MouseArea {
            anchors.left: parent.left; anchors.top: parent.top
            width: 12; height: 12; cursorShape: Qt.SizeFDiagCursor
            onPressed: win.startSystemResize(Qt.LeftEdge | Qt.TopEdge)
        }
    }
}
