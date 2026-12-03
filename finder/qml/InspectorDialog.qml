import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Panneau « Lire les informations » (Ctrl+I) inspiré de WacOS info.cpp
Rectangle {
    id: root
    visible: false
    anchors.fill: parent
    color: Qt.rgba(0, 0, 0, FinderTheme.dark ? 0.45 : 0.22)
    z: 95

    property string targetPath: ""
    property var info: ({})
    property string computedSize: ""
    property int computedItems: -1

    function openFor(path) {
        if (!path || path.length === 0) return
        targetPath = path
        computedSize = ""
        computedItems = -1
        info = Finder.inspectPath(path)
        nameInput.text = info.name || ""
        visible = true
    }

    function close() {
        visible = false
    }

    Connections {
        target: Finder
        function onFolderSizeReady(path, sizeText, itemCount) {
            if (root.visible && path === root.targetPath) {
                root.computedSize = sizeText
                root.computedItems = itemCount
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: root.close()
    }

    Rectangle {
        anchors.centerIn: parent
        width: 390
        height: Math.min(parent.height - 60, infoCol.implicitHeight + 36)
        radius: 16
        color: FinderTheme.panelBg
        border.width: 1
        border.color: FinderTheme.borderRim

        MouseArea { anchors.fill: parent }

        ColumnLayout {
            id: infoCol
            anchors.fill: parent
            anchors.margins: 18
            spacing: 12

            // En-tête
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Image {
                    Layout.preferredWidth: 56
                    Layout.preferredHeight: 56
                    source: root.info.iconSource || ""
                    sourceSize.width: 112
                    sourceSize.height: 112
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        radius: 7
                        color: FinderTheme.capsuleBg
                        border.width: nameInput.activeFocus ? 1.5 : 1
                        border.color: nameInput.activeFocus ? FinderTheme.accent : FinderTheme.borderRim

                        TextInput {
                            id: nameInput
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            verticalAlignment: TextInput.AlignVCenter
                            font.family: FinderTheme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: FinderTheme.textPrimary
                            selectionColor: FinderTheme.accent
                            clip: true
                            onAccepted: {
                                const newPath = Finder.renamePath(root.targetPath, text)
                                if (newPath.length > 0) {
                                    root.openFor(newPath)
                                }
                            }
                        }
                    }

                    Text {
                        text: root.info.kindText || ""
                        font.family: FinderTheme.fontFamily
                        font.pixelSize: 11.5
                        color: FinderTheme.textSecondary
                    }
                }

                Rectangle {
                    width: 24; height: 24; radius: 12
                    Layout.alignment: Qt.AlignTop
                    color: closeInfoArea.containsMouse ? FinderTheme.capsuleHover : FinderTheme.capsuleBg
                    Text { anchors.centerIn: parent; text: "×"; font.pixelSize: 14; color: FinderTheme.textPrimary }
                    MouseArea {
                        id: closeInfoArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.close()
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: FinderTheme.divider }

            // Détails
            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 12
                rowSpacing: 7

                Text { text: "Taille"; font.pixelSize: 12; color: FinderTheme.textMuted }
                Text {
                    text: root.computedSize.length > 0
                        ? (root.computedSize + (root.computedItems >= 0 ? (" (" + root.computedItems + " éléments)") : ""))
                        : (root.info.sizeText || "—")
                    font.pixelSize: 12; color: FinderTheme.textPrimary; Layout.fillWidth: true; elide: Text.ElideRight
                }

                Text { text: "Emplacement"; font.pixelSize: 12; color: FinderTheme.textMuted }
                Text { text: root.info.parent || "—"; font.pixelSize: 11.5; color: FinderTheme.textPrimary; Layout.fillWidth: true; elide: Text.ElideMiddle }

                Text { text: "Modifié"; font.pixelSize: 12; color: FinderTheme.textMuted }
                Text { text: root.info.modifiedText || "—"; font.pixelSize: 12; color: FinderTheme.textPrimary; Layout.fillWidth: true }

                Text { text: "Créé"; font.pixelSize: 12; color: FinderTheme.textMuted }
                Text { text: root.info.createdText || "—"; font.pixelSize: 12; color: FinderTheme.textPrimary; Layout.fillWidth: true }

                Text { visible: (root.info.dimensions || "").length > 0; text: "Dimensions"; font.pixelSize: 12; color: FinderTheme.textMuted }
                Text { visible: (root.info.dimensions || "").length > 0; text: root.info.dimensions || ""; font.pixelSize: 12; color: FinderTheme.textPrimary }

                Text { text: "Type MIME"; font.pixelSize: 12; color: FinderTheme.textMuted }
                Text { text: root.info.mimeType || "—"; font.family: FinderTheme.monoFamily; font.pixelSize: 11; color: FinderTheme.textSecondary; Layout.fillWidth: true; elide: Text.ElideRight }

                Text { text: "Permissions"; font.pixelSize: 12; color: FinderTheme.textMuted }
                Text {
                    text: (root.info.permissions || "—") + "  (" + (root.info.owner || "") + ":" + (root.info.group || "") + ")"
                    font.family: FinderTheme.monoFamily; font.pixelSize: 11; color: FinderTheme.textPrimary; Layout.fillWidth: true
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: FinderTheme.divider }

            // Tags colorés (7 pastilles)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                Text { text: "Tags"; font.pixelSize: 11.5; font.weight: Font.DemiBold; color: FinderTheme.textSecondary }
                Row {
                    spacing: 10
                    Repeater {
                        model: Finder.tags
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool active: ((root.info.tagMask || 0) & (1 << modelData.index)) !== 0
                            width: 22; height: 22; radius: 11
                            color: modelData.color
                            border.width: active ? 2.5 : 1
                            border.color: active ? "#FFFFFF" : Qt.rgba(0, 0, 0, 0.25)

                            Text {
                                visible: active
                                anchors.centerIn: parent
                                text: "✓"
                                font.pixelSize: 11; font.bold: true; color: "#FFFFFF"
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Finder.toggleTag([root.targetPath], modelData.index)
                                    root.info = Finder.inspectPath(root.targetPath)
                                }
                            }
                            ToolTip.visible: false
                        }
                    }
                }
            }

            // Couleur du dossier (pour les dossiers uniquement, comme pastacor.cpp)
            ColumnLayout {
                visible: Boolean(root.info.isDir)
                Layout.fillWidth: true
                spacing: 6
                Text { text: "Couleur du dossier"; font.pixelSize: 11.5; font.weight: Font.DemiBold; color: FinderTheme.textSecondary }
                Row {
                    spacing: 9
                    Repeater {
                        model: Finder.folderColors
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool active: (root.info.folderColor === modelData.index)
                                || (root.info.folderColor < 0 && modelData.index === Finder.defaultFolderColor)
                            width: 22; height: 22; radius: 11
                            color: modelData.color
                            border.width: active ? 2.5 : 1
                            border.color: active ? "#FFFFFF" : Qt.rgba(0, 0, 0, 0.25)

                            Text {
                                visible: active
                                anchors.centerIn: parent
                                text: "✓"
                                font.pixelSize: 11; font.bold: true; color: "#FFFFFF"
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Finder.setFolderColor([root.targetPath], modelData.index)
                                    root.info = Finder.inspectPath(root.targetPath)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
