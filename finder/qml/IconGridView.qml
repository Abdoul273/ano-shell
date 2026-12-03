import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root

    property string renamingPath: ""
    signal openContextMenu(real gx, real gy, var itemData)
    signal requestQuickLook(string path)
    signal finishRename(string oldPath, string newName)

    readonly property int iconPx: Finder.iconSize
    readonly property int cellW: Math.max(96, iconPx + 34)
    readonly property int cellH: Math.max(106, iconPx + 48)

    function tagColor(idx) {
        const list = Finder.tags
        return (idx >= 0 && idx < list.length) ? list[idx].color : "#0A84FF"
    }

    // Clic dans le vide : désélectionne ou ouvre le menu contextuel du dossier courant
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) {
                Finder.model.clearSelection()
                const pt = mapToItem(null, mouse.x, mouse.y)
                root.openContextMenu(pt.x, pt.y, null)
            } else {
                Finder.model.clearSelection()
                root.renamingPath = ""
            }
        }
    }

    GridView {
        id: grid
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        anchors.topMargin: 8
        anchors.bottomMargin: 8
        clip: true
        model: Finder.model
        cellWidth: root.cellW
        cellHeight: root.cellH
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 420

        ScrollBar.vertical: ScrollBar {
            policy: ScrollBar.AsNeeded
            width: 5
        }

        delegate: Item {
            id: tile
            required property int index
            required property string name
            required property string path
            required property string iconSource
            required property int tagMask
            required property bool isDir
            required property bool isImage
            required property bool isHidden
            required property bool selected

            width: grid.cellWidth
            height: grid.cellHeight
            opacity: isHidden ? 0.56 : 1.0

            readonly property bool isRenaming: root.renamingPath === path

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 4
                spacing: 5

                // Cadre icône / miniature
                Item {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: root.iconPx + 10
                    Layout.preferredHeight: root.iconPx + 6

                    Rectangle {
                        anchors.fill: parent
                        radius: 10
                        color: tile.selected
                            ? (FinderTheme.dark ? Qt.rgba(1, 1, 1, 0.13) : Qt.rgba(0, 0, 0, 0.08))
                            : (tileMouse.containsMouse ? FinderTheme.rowHover : "transparent")
                        border.width: tile.selected ? 1 : 0
                        border.color: tile.selected ? FinderTheme.borderRim : "transparent"
                    }

                    Image {
                        id: thumbImg
                        anchors.centerIn: parent
                        width: tile.isImage ? root.iconPx - 4 : root.iconPx - 2
                        height: tile.isImage ? root.iconPx - 4 : root.iconPx - 2
                        source: tile.iconSource
                        sourceSize.width: Math.max(96, root.iconPx * 2)
                        sourceSize.height: Math.max(96, root.iconPx * 2)
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        smooth: true
                        mipmap: true
                    }

                    // Fin liseré photo sur les miniatures d'images (façon macOS)
                    Rectangle {
                        visible: tile.isImage && thumbImg.status === Image.Ready
                        anchors.centerIn: thumbImg
                        width: thumbImg.paintedWidth + 2
                        height: thumbImg.paintedHeight + 2
                        radius: 4
                        color: "transparent"
                        border.width: 1
                        border.color: FinderTheme.dark ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(0, 0, 0, 0.14)
                    }
                }

                // Libellé + pastilles de tags ou champ renommage inline
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34

                    Rectangle {
                        visible: !tile.isRenaming
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        width: Math.min(parent.width - 2, labelRow.implicitWidth + 10)
                        height: Math.min(parent.height, labelRow.implicitHeight + 4)
                        radius: 5
                        color: tile.selected ? FinderTheme.selectionStrong : "transparent"

                        RowLayout {
                            id: labelRow
                            anchors.centerIn: parent
                            spacing: 3
                            width: Math.min(tile.width - 14, implicitWidth)

                            Row {
                                visible: tile.tagMask !== 0
                                spacing: 2
                                Layout.alignment: Qt.AlignVCenter
                                Repeater {
                                    model: 7
                                    delegate: Rectangle {
                                        required property int index
                                        visible: (tile.tagMask & (1 << index)) !== 0
                                        width: 6; height: 6; radius: 3
                                        color: root.tagColor(index)
                                    }
                                }
                            }

                            Text {
                                text: tile.name
                                font.family: FinderTheme.fontFamily
                                font.pixelSize: 12
                                font.weight: tile.selected ? Font.Medium : Font.Normal
                                color: tile.selected ? "#FFFFFF" : FinderTheme.textPrimary
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WrapAnywhere
                                maximumLineCount: 2
                                elide: Text.ElideMiddle
                                Layout.maximumWidth: tile.width - 20
                            }
                        }
                    }

                    Rectangle {
                        visible: tile.isRenaming
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        width: parent.width - 4
                        height: 24
                        radius: 5
                        color: FinderTheme.panelBg
                        border.width: 1.5
                        border.color: FinderTheme.accent

                        TextInput {
                            id: renameInput
                            anchors.fill: parent
                            anchors.leftMargin: 5
                            anchors.rightMargin: 5
                            verticalAlignment: TextInput.AlignVCenter
                            horizontalAlignment: TextInput.AlignHCenter
                            font.family: FinderTheme.fontFamily
                            font.pixelSize: 12
                            color: FinderTheme.textPrimary
                            selectionColor: FinderTheme.accent
                            clip: true
                            text: tile.name

                            onVisibleChanged: {
                                if (visible) {
                                    text = tile.name
                                    forceActiveFocus()
                                    const dot = tile.isDir ? -1 : tile.name.lastIndexOf(".")
                                    if (dot > 0) select(0, dot)
                                    else selectAll()
                                }
                            }
                            onAccepted: {
                                const v = text
                                root.renamingPath = ""
                                root.finishRename(tile.path, v)
                            }
                            Keys.onEscapePressed: root.renamingPath = ""
                            onActiveFocusChanged: {
                                if (!activeFocus && tile.isRenaming) {
                                    root.renamingPath = ""
                                }
                            }
                        }
                    }
                }
            }

            MouseArea {
                id: tileMouse
                anchors.fill: parent
                enabled: !tile.isRenaming
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: function(mouse) {
                    root.renamingPath = ""
                    if (mouse.button === Qt.RightButton) {
                        if (!tile.selected) {
                            Finder.model.selectOnly(tile.index)
                        }
                        const pt = mapToItem(null, mouse.x, mouse.y)
                        root.openContextMenu(pt.x, pt.y, Finder.model.get(tile.index))
                        return
                    }
                    if (mouse.modifiers & Qt.ControlModifier) {
                        Finder.model.toggleSelect(tile.index)
                    } else if (mouse.modifiers & Qt.ShiftModifier) {
                        Finder.model.selectRangeTo(tile.index)
                    } else {
                        Finder.model.selectOnly(tile.index)
                    }
                }
                onDoubleClicked: function(mouse) {
                    if (mouse.button === Qt.LeftButton) {
                        Finder.openPath(tile.path)
                    }
                }
            }
        }
    }

    // État vide discret
    ColumnLayout {
        visible: Finder.model.count === 0
        anchors.centerIn: parent
        spacing: 6
        Text {
            Layout.alignment: Qt.AlignHCenter
            text: Finder.searching ? "Recherche en cours…"
                : (Finder.model.isTrash ? "La Corbeille est vide" : "Ce dossier est vide")
            font.family: FinderTheme.fontFamily
            font.pixelSize: 15
            font.weight: Font.Medium
            color: FinderTheme.textSecondary
        }
    }
}
