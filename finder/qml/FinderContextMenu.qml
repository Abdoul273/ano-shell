import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Menu contextuel Liquid Glass macOS (fichiers, dossiers, tags, couleurs de dossier, corbeille)
Popup {
    id: root
    padding: 6
    modal: false
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    property var itemData: null
    property var selectedPaths: []

    signal requestRename(string path)
    signal requestInspector(string path)
    signal requestQuickLook(string path)
    signal requestNewFolder()
    signal requestNewFile()

    function openAt(gx, gy, item, paths) {
        itemData = item
        selectedPaths = (paths && paths.length > 0) ? paths : (item ? [item.path] : [])
        const maxX = Math.max(8, (parent ? parent.width : 1000) - implicitWidth - 10)
        const maxY = Math.max(8, (parent ? parent.height : 700) - implicitHeight - 10)
        x = Math.min(Math.max(8, gx), maxX)
        y = Math.min(Math.max(8, gy), maxY)
        open()
    }

    readonly property bool hasSelection: selectedPaths.length > 0
    readonly property bool singleDir: itemData !== null && Boolean(itemData.isDir) && selectedPaths.length === 1
    readonly property bool isArchive: itemData !== null && !itemData.isDir
        && (itemData.extension === "zip" || itemData.extension === "tar" || itemData.extension === "gz"
            || itemData.extension === "xz" || itemData.extension === "7z" || itemData.extension === "zst")

    background: Rectangle {
        implicitWidth: 232
        radius: 12
        color: FinderTheme.panelBg
        border.width: 1
        border.color: FinderTheme.borderRim
    }

    component ActionRow: Rectangle {
        property string label: ""
        property string shortcut: ""
        property bool destructive: false
        property bool rowEnabled: true
        signal triggered()

        Layout.fillWidth: true
        Layout.preferredHeight: 27
        radius: 6
        color: rowEnabled && area.containsMouse ? (destructive ? Qt.rgba(1, 0.27, 0.23, 0.22) : FinderTheme.accent) : "transparent"
        opacity: rowEnabled ? 1.0 : 0.4

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            Text {
                text: label
                font.family: FinderTheme.fontFamily
                font.pixelSize: 12.5
                color: destructive ? "#FF453A"
                     : (rowEnabled && area.containsMouse ? "#FFFFFF" : FinderTheme.textPrimary)
                Layout.fillWidth: true
            }
            Text {
                visible: shortcut.length > 0
                text: shortcut
                font.family: FinderTheme.fontFamily
                font.pixelSize: 11
                color: rowEnabled && area.containsMouse ? Qt.rgba(1, 1, 1, 0.8) : FinderTheme.textMuted
            }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            enabled: rowEnabled
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                root.close()
                triggered()
            }
        }
    }

    component Sep: Rectangle {
        Layout.fillWidth: true
        Layout.topMargin: 3
        Layout.bottomMargin: 3
        height: 1
        color: FinderTheme.divider
    }

    contentItem: ColumnLayout {
        spacing: 1

        ActionRow {
            visible: root.hasSelection && !Finder.model.isTrash
            label: root.singleDir ? "Ouvrir le dossier" : "Ouvrir"
            shortcut: "Entrée"
            onTriggered: Finder.openPath(root.selectedPaths[0])
        }

        ActionRow {
            visible: root.singleDir && !Finder.model.isTrash
            label: "Ouvrir dans un nouvel onglet"
            onTriggered: Finder.newTab(root.selectedPaths[0])
        }

        ActionRow {
            visible: root.hasSelection
            label: "Coup d'œil"
            shortcut: "Espace"
            onTriggered: root.requestQuickLook(root.selectedPaths[0])
        }

        ActionRow {
            visible: root.hasSelection
            label: "Lire les informations"
            shortcut: "Ctrl+I"
            onTriggered: root.requestInspector(root.selectedPaths[0])
        }

        // Actions de dossier (clic dans le vide)
        ActionRow {
            visible: !root.hasSelection && !Finder.model.isVirtual
            label: "Nouveau dossier"
            shortcut: "Ctrl+Maj+N"
            onTriggered: root.requestNewFolder()
        }

        ActionRow {
            visible: !root.hasSelection && !Finder.model.isVirtual
            label: "Nouveau fichier"
            onTriggered: root.requestNewFile()
        }

        ActionRow {
            visible: !Finder.model.isVirtual
            label: "Ouvrir dans Kitty"
            onTriggered: Finder.openInTerminal(root.singleDir ? root.selectedPaths[0] : Finder.currentPath)
        }

        Sep { visible: root.hasSelection || Finder.canPaste }

        ActionRow {
            visible: root.hasSelection && !Finder.model.isTrash && root.selectedPaths.length === 1
            label: "Renommer"
            shortcut: "F2"
            onTriggered: root.requestRename(root.selectedPaths[0])
        }

        ActionRow {
            visible: root.hasSelection && !Finder.model.isTrash
            label: "Dupliquer"
            shortcut: "Ctrl+D"
            onTriggered: Finder.duplicatePaths(root.selectedPaths)
        }

        ActionRow {
            visible: root.hasSelection && !Finder.model.isTrash
            label: "Copier"
            shortcut: "Ctrl+C"
            onTriggered: Finder.copyToClipboard(root.selectedPaths)
        }

        ActionRow {
            visible: root.hasSelection && !Finder.model.isTrash
            label: "Couper"
            shortcut: "Ctrl+X"
            onTriggered: Finder.cutToClipboard(root.selectedPaths)
        }

        ActionRow {
            visible: !Finder.model.isVirtual
            label: "Coller"
            shortcut: "Ctrl+V"
            rowEnabled: Finder.canPaste
            onTriggered: Finder.pasteInto(root.singleDir ? root.selectedPaths[0] : Finder.currentPath)
        }

        ActionRow {
            visible: root.hasSelection
            label: "Copier le chemin"
            onTriggered: Finder.copyPathText(root.selectedPaths[0])
        }

        ActionRow {
            visible: root.singleDir && !Finder.model.isTrash
            label: "Ajouter aux favoris"
            onTriggered: Finder.addFavorite(root.selectedPaths[0])
        }

        ActionRow {
            visible: root.hasSelection && !Finder.model.isTrash
            label: "Compresser (.zip)"
            onTriggered: Finder.compressPaths(root.selectedPaths)
        }

        ActionRow {
            visible: root.isArchive && !Finder.model.isTrash
            label: "Extraire ici"
            onTriggered: Finder.extractArchive(root.selectedPaths[0])
        }

        // Rangée des 7 Tags colorés (façon Finder macOS)
        Sep { visible: root.hasSelection && !Finder.model.isTrash }

        Item {
            visible: root.hasSelection && !Finder.model.isTrash
            Layout.fillWidth: true
            Layout.preferredHeight: 34

            Row {
                anchors.centerIn: parent
                spacing: 10
                Repeater {
                    model: Finder.tags
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool active: root.itemData !== null
                            && ((root.itemData.tagMask || 0) & (1 << modelData.index)) !== 0
                        width: 17; height: 17; radius: 8.5
                        color: modelData.color
                        border.width: active ? 2 : 1
                        border.color: active ? "#FFFFFF" : Qt.rgba(0, 0, 0, 0.22)
                        scale: tagHover.containsMouse ? 1.18 : 1.0
                        Behavior on scale { NumberAnimation { duration: 90 } }

                        MouseArea {
                            id: tagHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Finder.toggleTag(root.selectedPaths, modelData.index)
                                root.close()
                            }
                        }
                    }
                }
            }
        }

        // Rangée Couleur du dossier (pour dossiers uniquement)
        Item {
            visible: root.singleDir && !Finder.model.isTrash
            Layout.fillWidth: true
            Layout.preferredHeight: 30

            Row {
                anchors.centerIn: parent
                spacing: 8
                Repeater {
                    model: Finder.folderColors
                    delegate: Rectangle {
                        required property var modelData
                        width: 15; height: 15; radius: 4
                        color: modelData.color
                        border.width: 1
                        border.color: Qt.rgba(0, 0, 0, 0.25)
                        scale: fcHover.containsMouse ? 1.18 : 1.0
                        Behavior on scale { NumberAnimation { duration: 90 } }

                        MouseArea {
                            id: fcHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Finder.setFolderColor(root.selectedPaths, modelData.index)
                                root.close()
                            }
                        }
                    }
                }
            }
        }

        Sep { visible: root.hasSelection }

        ActionRow {
            visible: root.hasSelection && Finder.model.isTrash
            label: "Restaurer"
            onTriggered: Finder.restoreFromTrash(root.selectedPaths)
        }

        ActionRow {
            visible: root.hasSelection && !Finder.model.isTrash
            label: "Placer dans la Corbeille"
            shortcut: "Suppr"
            destructive: true
            onTriggered: Finder.moveToTrash(root.selectedPaths)
        }

        ActionRow {
            visible: root.hasSelection && Finder.model.isTrash
            label: "Supprimer définitivement"
            destructive: true
            onTriggered: Finder.deletePermanently(root.selectedPaths)
        }
    }
}
