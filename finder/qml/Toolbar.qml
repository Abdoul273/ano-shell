import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root

    required property var windowRef
    property bool pathEditMode: false

    signal requestNewFolder()
    signal requestInspector()
    signal requestQuickLook()

    implicitHeight: 50

    function focusSearch() {
        searchInput.forceActiveFocus()
        searchInput.selectAll()
    }

    function openPathEditor() {
        pathEditMode = true
        pathEditInput.text = Finder.currentPath
        pathEditInput.forceActiveFocus()
        pathEditInput.selectAll()
    }

    // Fond draggable pour déplacer la fenêtre
    MouseArea {
        anchors.fill: parent
        onPressed: root.windowRef.startSystemMove()
        onDoubleClicked: {
            if (root.windowRef.visibility === Window.Maximized) {
                root.windowRef.showNormal()
            } else {
                root.windowRef.showMaximized()
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        spacing: 10

        // Capsule navigation ‹ ›
        Rectangle {
            height: 30
            width: 64
            radius: FinderTheme.capsuleRadius
            color: FinderTheme.capsuleBg
            border.width: 1
            border.color: FinderTheme.borderRim

            Row {
                anchors.fill: parent
                Item {
                    width: 32; height: 30
                    Rectangle {
                        anchors.fill: parent; anchors.margins: 2
                        radius: FinderTheme.capsuleRadius - 2
                        color: backArea.containsMouse && Finder.canGoBack ? FinderTheme.capsuleHover : "transparent"
                    }
                    Text {
                        anchors.centerIn: parent
                        text: "‹"
                        font.pixelSize: 18
                        font.weight: Font.Medium
                        color: Finder.canGoBack ? FinderTheme.textPrimary : FinderTheme.textMuted
                    }
                    MouseArea {
                        id: backArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Finder.canGoBack ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: Finder.goBack()
                    }
                }
                Item {
                    width: 32; height: 30
                    Rectangle {
                        anchors.fill: parent; anchors.margins: 2
                        radius: FinderTheme.capsuleRadius - 2
                        color: fwdArea.containsMouse && Finder.canGoForward ? FinderTheme.capsuleHover : "transparent"
                    }
                    Text {
                        anchors.centerIn: parent
                        text: "›"
                        font.pixelSize: 18
                        font.weight: Font.Medium
                        color: Finder.canGoForward ? FinderTheme.textPrimary : FinderTheme.textMuted
                    }
                    MouseArea {
                        id: fwdArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Finder.canGoForward ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: Finder.goForward()
                    }
                }
            }
        }

        // Titre du dossier ou barre d'édition directe (Ctrl+L)
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 30

            Text {
                visible: !root.pathEditMode
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                text: Finder.currentTitle
                font.family: FinderTheme.fontFamily
                font.pixelSize: 14.5
                font.weight: Font.DemiBold
                color: FinderTheme.textPrimary
                elide: Text.ElideRight

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onDoubleClicked: root.openPathEditor()
                }
            }

            Rectangle {
                visible: root.pathEditMode
                anchors.fill: parent
                radius: FinderTheme.capsuleRadius
                color: FinderTheme.capsuleBg
                border.width: 1.5
                border.color: FinderTheme.accent

                TextInput {
                    id: pathEditInput
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: FinderTheme.monoFamily
                    font.pixelSize: 12
                    color: FinderTheme.textPrimary
                    selectionColor: FinderTheme.accent
                    clip: true
                    onAccepted: {
                        root.pathEditMode = false
                        Finder.navigate(text)
                    }
                    Keys.onEscapePressed: root.pathEditMode = false
                    onActiveFocusChanged: {
                        if (!activeFocus) root.pathEditMode = false
                    }
                }
            }
        }

        // Bouton Vider la Corbeille quand on est dans trash://
        Rectangle {
            visible: Finder.model.isTrash && Finder.model.count > 0
            height: 28
            width: emptyTxt.implicitWidth + 20
            radius: FinderTheme.capsuleRadius
            color: emptyArea.containsMouse ? Qt.rgba(1, 0.27, 0.23, 0.26) : FinderTheme.capsuleBg
            border.width: 1
            border.color: FinderTheme.borderRim

            Text {
                id: emptyTxt
                anchors.centerIn: parent
                text: "Vider"
                font.family: FinderTheme.fontFamily
                font.pixelSize: 12
                font.weight: Font.Medium
                color: "#FF453A"
            }
            MouseArea {
                id: emptyArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Finder.emptyTrash()
            }
        }

        // Capsule sélecteur de vue : Icônes / Liste / Colonnes
        Rectangle {
            height: 30
            width: 96
            radius: FinderTheme.capsuleRadius
            color: FinderTheme.capsuleBg
            border.width: 1
            border.color: FinderTheme.borderRim

            Row {
                anchors.fill: parent
                anchors.margins: 2
                spacing: 1

                Repeater {
                    model: [
                        { key: "icons", glyph: "⊞", tip: "Icônes (Ctrl+1)" },
                        { key: "list", glyph: "☰", tip: "Liste (Ctrl+2)" },
                        { key: "columns", glyph: "⫼", tip: "Colonnes (Ctrl+3)" }
                    ]

                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool active: Finder.viewMode === modelData.key
                        width: 30; height: 26
                        radius: FinderTheme.capsuleRadius - 3
                        color: active ? (FinderTheme.dark ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(0, 0, 0, 0.10))
                             : (vmArea.containsMouse ? FinderTheme.capsuleHover : "transparent")

                        Text {
                            anchors.centerIn: parent
                            text: modelData.glyph
                            font.pixelSize: 13
                            color: active ? FinderTheme.textPrimary : FinderTheme.textSecondary
                        }
                        MouseArea {
                            id: vmArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Finder.viewMode = modelData.key
                        }
                        ToolTip.visible: vmArea.containsMouse
                        ToolTip.delay: 450
                        ToolTip.text: modelData.tip
                    }
                }
            }
        }

        // Capsule actions : Nouveau dossier, Tri, Aperçu, Thème
        Rectangle {
            height: 30
            width: 158
            radius: FinderTheme.capsuleRadius
            color: FinderTheme.capsuleBg
            border.width: 1
            border.color: FinderTheme.borderRim

            Row {
                anchors.fill: parent
                anchors.margins: 2
                spacing: 2

                // Nouveau dossier
                Rectangle {
                    width: 30; height: 26; radius: FinderTheme.capsuleRadius - 3
                    color: nfArea.containsMouse ? FinderTheme.capsuleHover : "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: "+"
                        font.pixelSize: 16
                        font.weight: Font.Medium
                        color: FinderTheme.textPrimary
                    }
                    MouseArea {
                        id: nfArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.requestNewFolder()
                    }
                    ToolTip.visible: nfArea.containsMouse
                    ToolTip.delay: 450
                    ToolTip.text: "Nouveau dossier (Ctrl+Maj+N)"
                }

                // Menu Tri
                Rectangle {
                    width: 30; height: 26; radius: FinderTheme.capsuleRadius - 3
                    color: sortArea.containsMouse ? FinderTheme.capsuleHover : "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: Finder.model.sortAsc ? "⇅" : "⇵"
                        font.pixelSize: 13
                        color: FinderTheme.textPrimary
                    }
                    MouseArea {
                        id: sortArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sortMenu.popup(0, height + 4)
                    }
                    ToolTip.visible: sortArea.containsMouse
                    ToolTip.delay: 450
                    ToolTip.text: "Trier et afficher"

                    Menu {
                        id: sortMenu
                        MenuItem {
                            text: (Finder.model.sortBy === "name" ? "✓ " : "   ") + "Nom"
                            onTriggered: { Finder.model.sortBy = "name" }
                        }
                        MenuItem {
                            text: (Finder.model.sortBy === "date" ? "✓ " : "   ") + "Date de modification"
                            onTriggered: { Finder.model.sortBy = "date" }
                        }
                        MenuItem {
                            text: (Finder.model.sortBy === "size" ? "✓ " : "   ") + "Taille"
                            onTriggered: { Finder.model.sortBy = "size" }
                        }
                        MenuItem {
                            text: (Finder.model.sortBy === "kind" ? "✓ " : "   ") + "Type"
                            onTriggered: { Finder.model.sortBy = "kind" }
                        }
                        MenuSeparator {}
                        MenuItem {
                            text: Finder.model.sortAsc ? "Ordre décroissant" : "Ordre croissant"
                            onTriggered: { Finder.model.sortAsc = !Finder.model.sortAsc }
                        }
                        MenuItem {
                            text: (Finder.model.foldersFirst ? "✓ " : "   ") + "Dossiers en premier"
                            onTriggered: { Finder.model.foldersFirst = !Finder.model.foldersFirst }
                        }
                        MenuItem {
                            text: (Finder.model.showHidden ? "✓ " : "   ") + "Fichiers cachés"
                            onTriggered: { Finder.model.showHidden = !Finder.model.showHidden }
                        }
                    }
                }

                // Panneau d'infos rapide
                Rectangle {
                    width: 30; height: 26; radius: FinderTheme.capsuleRadius - 3
                    color: infoArea.containsMouse ? FinderTheme.capsuleHover : "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: "ⓘ"
                        font.pixelSize: 13
                        color: FinderTheme.textPrimary
                    }
                    MouseArea {
                        id: infoArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.requestInspector()
                    }
                    ToolTip.visible: infoArea.containsMouse
                    ToolTip.delay: 450
                    ToolTip.text: "Lire les informations (Ctrl+I)"
                }

                // Bascule Liquid Glass Tahoe / Sequoia
                Rectangle {
                    width: 30; height: 26; radius: FinderTheme.capsuleRadius - 3
                    color: glassArea.containsMouse ? FinderTheme.capsuleHover : "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: Finder.tahoeMode ? "◈" : "◇"
                        font.pixelSize: 13
                        color: Finder.tahoeMode ? FinderTheme.accent : FinderTheme.textSecondary
                    }
                    MouseArea {
                        id: glassArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Finder.tahoeMode = !Finder.tahoeMode
                    }
                    ToolTip.visible: glassArea.containsMouse
                    ToolTip.delay: 450
                    ToolTip.text: Finder.tahoeMode ? "Style Liquid Glass (Tahoe) — cliquer pour Sequoia" : "Style Sequoia — cliquer pour Liquid Glass (Tahoe)"
                }

                // Bascule Sombre / Clair
                Rectangle {
                    width: 30; height: 26; radius: FinderTheme.capsuleRadius - 3
                    color: darkArea.containsMouse ? FinderTheme.capsuleHover : "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: Finder.darkMode ? "☾" : "☀"
                        font.pixelSize: 13
                        color: FinderTheme.textPrimary
                    }
                    MouseArea {
                        id: darkArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Finder.darkMode = !Finder.darkMode
                    }
                    ToolTip.visible: darkArea.containsMouse
                    ToolTip.delay: 450
                    ToolTip.text: Finder.darkMode ? "Passer en thème clair" : "Passer en thème sombre"
                }
            }
        }

        // Champ de recherche capsule
        Rectangle {
            Layout.preferredWidth: searchInput.activeFocus || searchInput.text.length > 0 ? 220 : 168
            Layout.preferredHeight: 30
            radius: FinderTheme.capsuleRadius
            color: FinderTheme.capsuleBg
            border.width: searchInput.activeFocus ? 1.5 : 1
            border.color: searchInput.activeFocus ? FinderTheme.accent : FinderTheme.borderRim

            Behavior on Layout.preferredWidth {
                NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                spacing: 6

                Text {
                    text: Finder.searching ? "◌" : "⌕"
                    font.pixelSize: 14
                    color: FinderTheme.textMuted
                }

                TextInput {
                    id: searchInput
                    Layout.fillWidth: true
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: FinderTheme.fontFamily
                    font.pixelSize: 12.5
                    color: FinderTheme.textPrimary
                    selectionColor: FinderTheme.accent
                    clip: true

                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        text: "Rechercher"
                        font.family: FinderTheme.fontFamily
                        font.pixelSize: 12.5
                        color: FinderTheme.textMuted
                        visible: searchInput.text.length === 0 && !searchInput.activeFocus
                    }

                    onTextChanged: searchDebounce.restart()
                    onAccepted: {
                        searchDebounce.stop()
                        Finder.startDeepSearch(text)
                    }
                    Keys.onEscapePressed: {
                        text = ""
                        Finder.cancelDeepSearch()
                        focus = false
                    }
                }

                Text {
                    visible: searchInput.text.length > 0
                    text: "×"
                    font.pixelSize: 14
                    color: FinderTheme.textSecondary
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            searchInput.text = ""
                            Finder.cancelDeepSearch()
                        }
                    }
                }
            }

            Timer {
                id: searchDebounce
                interval: 220
                onTriggered: Finder.startDeepSearch(searchInput.text)
            }
        }
    }
}
