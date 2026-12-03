import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: root
    spacing: 0

    property string renamingPath: ""
    signal openContextMenu(real gx, real gy, var itemData)
    signal finishRename(string oldPath, string newName)

    function tagColor(idx) {
        const list = Finder.tags
        return (idx >= 0 && idx < list.length) ? list[idx].color : "#0A84FF"
    }

    function toggleSort(columnKey) {
        if (Finder.model.sortBy === columnKey) {
            Finder.model.sortAsc = !Finder.model.sortAsc
        } else {
            Finder.model.sortBy = columnKey
            Finder.model.sortAsc = true
        }
    }

    // En-tête des colonnes macOS
    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 28
        color: "transparent"

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: FinderTheme.divider
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            spacing: 12

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: parent.height
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Nom" + (Finder.model.sortBy === "name" ? (Finder.model.sortAsc ? " ▴" : " ▾") : "")
                    font.family: FinderTheme.fontFamily
                    font.pixelSize: 11.5
                    font.weight: Font.DemiBold
                    color: Finder.model.sortBy === "name" ? FinderTheme.textPrimary : FinderTheme.textSecondary
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleSort("name")
                }
            }

            Item {
                Layout.preferredWidth: 160
                Layout.preferredHeight: parent.height
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Date de modification" + (Finder.model.sortBy === "date" ? (Finder.model.sortAsc ? " ▴" : " ▾") : "")
                    font.family: FinderTheme.fontFamily
                    font.pixelSize: 11.5
                    font.weight: Font.DemiBold
                    color: Finder.model.sortBy === "date" ? FinderTheme.textPrimary : FinderTheme.textSecondary
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleSort("date")
                }
            }

            Item {
                Layout.preferredWidth: 90
                Layout.preferredHeight: parent.height
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: parent.right
                    text: "Taille" + (Finder.model.sortBy === "size" ? (Finder.model.sortAsc ? " ▴" : " ▾") : "")
                    font.family: FinderTheme.fontFamily
                    font.pixelSize: 11.5
                    font.weight: Font.DemiBold
                    color: Finder.model.sortBy === "size" ? FinderTheme.textPrimary : FinderTheme.textSecondary
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleSort("size")
                }
            }

            Item {
                Layout.preferredWidth: 135
                Layout.preferredHeight: parent.height
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Type" + (Finder.model.sortBy === "kind" ? (Finder.model.sortAsc ? " ▴" : " ▾") : "")
                    font.family: FinderTheme.fontFamily
                    font.pixelSize: 11.5
                    font.weight: Font.DemiBold
                    color: Finder.model.sortBy === "kind" ? FinderTheme.textPrimary : FinderTheme.textSecondary
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleSort("kind")
                }
            }
        }
    }

    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: function(mouse) {
                Finder.model.clearSelection()
                root.renamingPath = ""
                if (mouse.button === Qt.RightButton) {
                    const pt = mapToItem(null, mouse.x, mouse.y)
                    root.openContextMenu(pt.x, pt.y, null)
                }
            }
        }

        ListView {
            id: listView
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            anchors.topMargin: 4
            anchors.bottomMargin: 4
            clip: true
            model: Finder.model
            boundsBehavior: Flickable.StopAtBounds
            spacing: 1

            ScrollBar.vertical: ScrollBar {
                policy: ScrollBar.AsNeeded
                width: 5
            }

            delegate: Rectangle {
                id: rowItem
                required property int index
                required property string name
                required property string path
                required property string iconSource
                required property string modifiedText
                required property string sizeText
                required property string kindText
                required property int tagMask
                required property bool isDir
                required property bool isHidden
                required property bool selected

                readonly property bool isRenaming: root.renamingPath === path

                width: listView.width
                height: 30
                radius: 6
                opacity: isHidden ? 0.56 : 1.0
                color: selected ? FinderTheme.selectionStrong
                     : (rowMouse.containsMouse ? FinderTheme.rowHover
                        : (index % 2 === 1 ? FinderTheme.rowStripe : "transparent"))

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Image {
                            Layout.preferredWidth: 20
                            Layout.preferredHeight: 20
                            source: rowItem.iconSource
                            sourceSize.width: 40
                            sourceSize.height: 40
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            smooth: true
                        }

                        Text {
                            visible: !rowItem.isRenaming
                            text: rowItem.name
                            font.family: FinderTheme.fontFamily
                            font.pixelSize: 13
                            font.weight: rowItem.selected ? Font.Medium : Font.Normal
                            color: rowItem.selected ? "#FFFFFF" : FinderTheme.textPrimary
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Rectangle {
                            visible: rowItem.isRenaming
                            Layout.fillWidth: true
                            Layout.preferredHeight: 22
                            radius: 4
                            color: FinderTheme.panelBg
                            border.width: 1.5
                            border.color: FinderTheme.accent

                            TextInput {
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                verticalAlignment: TextInput.AlignVCenter
                                font.family: FinderTheme.fontFamily
                                font.pixelSize: 12.5
                                color: FinderTheme.textPrimary
                                selectionColor: FinderTheme.accent
                                clip: true
                                text: rowItem.name
                                onVisibleChanged: {
                                    if (visible) {
                                        text = rowItem.name
                                        forceActiveFocus()
                                        const dot = rowItem.isDir ? -1 : rowItem.name.lastIndexOf(".")
                                        if (dot > 0) select(0, dot)
                                        else selectAll()
                                    }
                                }
                                onAccepted: {
                                    const v = text
                                    root.renamingPath = ""
                                    root.finishRename(rowItem.path, v)
                                }
                                Keys.onEscapePressed: root.renamingPath = ""
                                onActiveFocusChanged: {
                                    if (!activeFocus && rowItem.isRenaming) root.renamingPath = ""
                                }
                            }
                        }

                        Row {
                            visible: rowItem.tagMask !== 0 && !rowItem.isRenaming
                            spacing: 3
                            Repeater {
                                model: 7
                                delegate: Rectangle {
                                    required property int index
                                    visible: (rowItem.tagMask & (1 << index)) !== 0
                                    width: 7; height: 7; radius: 3.5
                                    color: root.tagColor(index)
                                }
                            }
                        }
                    }

                    Text {
                        Layout.preferredWidth: 160
                        text: rowItem.modifiedText
                        font.family: FinderTheme.fontFamily
                        font.pixelSize: 12
                        color: rowItem.selected ? Qt.rgba(1, 1, 1, 0.88) : FinderTheme.textSecondary
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.preferredWidth: 90
                        horizontalAlignment: Text.AlignRight
                        text: rowItem.sizeText
                        font.family: FinderTheme.fontFamily
                        font.pixelSize: 12
                        color: rowItem.selected ? Qt.rgba(1, 1, 1, 0.88) : FinderTheme.textSecondary
                    }

                    Text {
                        Layout.preferredWidth: 135
                        text: rowItem.kindText
                        font.family: FinderTheme.fontFamily
                        font.pixelSize: 12
                        color: rowItem.selected ? Qt.rgba(1, 1, 1, 0.88) : FinderTheme.textSecondary
                        elide: Text.ElideRight
                    }
                }

                MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    enabled: !rowItem.isRenaming
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: function(mouse) {
                        root.renamingPath = ""
                        if (mouse.button === Qt.RightButton) {
                            if (!rowItem.selected) Finder.model.selectOnly(rowItem.index)
                            const pt = mapToItem(null, mouse.x, mouse.y)
                            root.openContextMenu(pt.x, pt.y, Finder.model.get(rowItem.index))
                            return
                        }
                        if (mouse.modifiers & Qt.ControlModifier) {
                            Finder.model.toggleSelect(rowItem.index)
                        } else if (mouse.modifiers & Qt.ShiftModifier) {
                            Finder.model.selectRangeTo(rowItem.index)
                        } else {
                            Finder.model.selectOnly(rowItem.index)
                        }
                    }
                    onDoubleClicked: function(mouse) {
                        if (mouse.button === Qt.LeftButton) {
                            Finder.openPath(rowItem.path)
                        }
                    }
                }
            }
        }

        Text {
            visible: Finder.model.count === 0
            anchors.centerIn: parent
            text: Finder.model.isTrash ? "La Corbeille est vide" : "Ce dossier est vide"
            font.family: FinderTheme.fontFamily
            font.pixelSize: 15
            color: FinderTheme.textSecondary
        }
    }
}
