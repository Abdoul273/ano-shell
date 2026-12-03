import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: root

    required property var windowRef
    signal navigateRequested(string path)
    signal dropPathsOn(var paths, string destDir)

    implicitWidth: 232
    color: FinderTheme.sidebarBg
    radius: FinderTheme.sidebarRadius
    border.width: FinderTheme.tahoe ? 1 : 0
    border.color: FinderTheme.borderRim

    // Liseré spéculaire supérieur (effet cristal Tahoe)
    Rectangle {
        visible: FinderTheme.tahoe
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: FinderTheme.sidebarRadius
        anchors.rightMargin: FinderTheme.sidebarRadius
        height: 1
        color: FinderTheme.specularTop
    }

    // Séparateur droit en mode Sequoia
    Rectangle {
        visible: !FinderTheme.tahoe
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        width: 1
        color: FinderTheme.divider
    }

    function glyphForFavorite(iconKey) {
        switch (iconKey) {
        case "clock": return "◷"
        case "desktop": return "▣"
        case "documents": return "▤"
        case "downloads": return "↓"
        case "pictures": return "◫"
        case "music": return "♪"
        case "videos": return "▷"
        case "home": return "⌂"
        case "code": return "‹›"
        default: return "▪"
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 6

        // Zone supérieure avec feux tricolores macOS + déplacement fenêtre
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 28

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

            Row {
                id: trafficLights
                anchors.left: parent.left
                anchors.leftMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                property bool groupHovered: closeBtn.hovered || minBtn.hovered || maxBtn.hovered

                // Fermer (rouge)
                Rectangle {
                    width: 12; height: 12; radius: 6
                    color: "#FF5F57"
                    border.width: 0.5
                    border.color: Qt.rgba(0, 0, 0, 0.25)

                    Text {
                        anchors.centerIn: parent
                        visible: trafficLights.groupHovered
                        text: "×"
                        font.pixelSize: 10
                        font.bold: true
                        color: "#4D0000"
                    }
                    MouseArea {
                        id: closeBtn
                        anchors.fill: parent
                        hoverEnabled: true
                        property bool hovered: containsMouse
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.windowRef.close()
                    }
                }

                // Réduire (jaune)
                Rectangle {
                    width: 12; height: 12; radius: 6
                    color: "#FEBC2E"
                    border.width: 0.5
                    border.color: Qt.rgba(0, 0, 0, 0.22)

                    Text {
                        anchors.centerIn: parent
                        visible: trafficLights.groupHovered
                        text: "−"
                        font.pixelSize: 10
                        font.bold: true
                        color: "#6B4200"
                    }
                    MouseArea {
                        id: minBtn
                        anchors.fill: parent
                        hoverEnabled: true
                        property bool hovered: containsMouse
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.windowRef.showMinimized()
                    }
                }

                // Agrandir / Restaurer (vert)
                Rectangle {
                    width: 12; height: 12; radius: 6
                    color: "#28C840"
                    border.width: 0.5
                    border.color: Qt.rgba(0, 0, 0, 0.22)

                    Text {
                        anchors.centerIn: parent
                        visible: trafficLights.groupHovered
                        text: "+"
                        font.pixelSize: 9
                        font.bold: true
                        color: "#004D0A"
                    }
                    MouseArea {
                        id: maxBtn
                        anchors.fill: parent
                        hoverEnabled: true
                        property bool hovered: containsMouse
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.windowRef.visibility === Window.Maximized) {
                                root.windowRef.showNormal()
                            } else {
                                root.windowRef.showMaximized()
                            }
                        }
                    }
                }
            }
        }

        // Liste défilable : Favoris, Emplacements, Tags
        Flickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentHeight: sideCol.implicitHeight + 12
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ScrollBar.vertical: ScrollBar {
                policy: ScrollBar.AsNeeded
                width: 4
            }

            ColumnLayout {
                id: sideCol
                width: parent.width
                spacing: 2

                // ---- SECTION FAVORIS ----
                Text {
                    text: "Favoris"
                    font.family: FinderTheme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: FinderTheme.textMuted
                    Layout.leftMargin: 8
                    Layout.topMargin: 4
                    Layout.bottomMargin: 2
                }

                Repeater {
                    model: Finder.favorites

                    delegate: Rectangle {
                        id: favRow
                        required property var modelData
                        readonly property bool active: Finder.currentPath === modelData.path
                        Layout.fillWidth: true
                        Layout.preferredHeight: 30
                        radius: FinderTheme.itemRadius
                        color: active ? FinderTheme.selectionFill
                             : (favMouse.containsMouse ? FinderTheme.rowHover : "transparent")

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 9
                            anchors.rightMargin: 8
                            spacing: 9

                            Text {
                                text: root.glyphForFavorite(favRow.modelData.icon)
                                font.pixelSize: 14
                                font.weight: Font.Medium
                                color: favRow.active ? FinderTheme.accent : FinderTheme.accent
                                Layout.preferredWidth: 18
                                horizontalAlignment: Text.AlignHCenter
                            }

                            Text {
                                text: favRow.modelData.name
                                font.family: FinderTheme.fontFamily
                                font.pixelSize: 13
                                font.weight: favRow.active ? Font.DemiBold : Font.Normal
                                color: FinderTheme.textPrimary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Text {
                                visible: favRow.modelData.removable && favMouse.containsMouse
                                text: "×"
                                font.pixelSize: 13
                                color: FinderTheme.textSecondary
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Finder.removeFavorite(favRow.modelData.path)
                                }
                            }
                        }

                        MouseArea {
                            id: favMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.navigateRequested(favRow.modelData.path)
                        }
                    }
                }

                // ---- SECTION EMPLACEMENTS ----
                Text {
                    text: "Emplacements"
                    font.family: FinderTheme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: FinderTheme.textMuted
                    Layout.leftMargin: 8
                    Layout.topMargin: 12
                    Layout.bottomMargin: 2
                }

                Repeater {
                    model: Finder.volumes

                    delegate: Rectangle {
                        id: volRow
                        required property var modelData
                        readonly property bool active: Finder.currentPath === modelData.path
                        Layout.fillWidth: true
                        Layout.preferredHeight: 36
                        radius: FinderTheme.itemRadius
                        color: active ? FinderTheme.selectionFill
                             : (volMouse.containsMouse ? FinderTheme.rowHover : "transparent")

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 9
                            anchors.rightMargin: 8
                            spacing: 9

                            Text {
                                text: volRow.modelData.isRoot ? "⛁" : "⏏"
                                font.pixelSize: 14
                                color: volRow.active ? FinderTheme.accent : FinderTheme.textSecondary
                                Layout.preferredWidth: 18
                                horizontalAlignment: Text.AlignHCenter
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        text: volRow.modelData.name
                                        font.family: FinderTheme.fontFamily
                                        font.pixelSize: 12.5
                                        font.weight: volRow.active ? Font.DemiBold : Font.Normal
                                        color: FinderTheme.textPrimary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                    Text {
                                        text: volRow.modelData.freeText
                                        font.family: FinderTheme.fontFamily
                                        font.pixelSize: 10.5
                                        color: FinderTheme.textMuted
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 3
                                    radius: 1.5
                                    color: FinderTheme.divider
                                    Rectangle {
                                        width: parent.width * Math.max(0.04, Math.min(1.0, volRow.modelData.usedRatio))
                                        height: parent.height
                                        radius: 1.5
                                        color: volRow.modelData.usedRatio > 0.88 ? "#FF453A" : FinderTheme.accent
                                    }
                                }
                            }
                        }

                        MouseArea {
                            id: volMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.navigateRequested(volRow.modelData.path)
                        }
                    }
                }

                // Corbeille XDG
                Rectangle {
                    id: trashRow
                    readonly property bool active: Finder.currentPath === "trash://"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    radius: FinderTheme.itemRadius
                    color: active ? FinderTheme.selectionFill
                         : (trashMouse.containsMouse ? FinderTheme.rowHover : "transparent")

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 9
                        anchors.rightMargin: 8
                        spacing: 9

                        Text {
                            text: "⌫"
                            font.pixelSize: 14
                            color: trashRow.active ? FinderTheme.accent : FinderTheme.textSecondary
                            Layout.preferredWidth: 18
                            horizontalAlignment: Text.AlignHCenter
                        }

                        Text {
                            text: "Corbeille"
                            font.family: FinderTheme.fontFamily
                            font.pixelSize: 13
                            font.weight: trashRow.active ? Font.DemiBold : Font.Normal
                            color: FinderTheme.textPrimary
                            Layout.fillWidth: true
                        }

                        Rectangle {
                            visible: Finder.trashCount > 0
                            radius: 8
                            height: 17
                            width: Math.max(20, trashCntTxt.implicitWidth + 10)
                            color: FinderTheme.capsuleBg
                            Text {
                                id: trashCntTxt
                                anchors.centerIn: parent
                                text: Finder.trashCount
                                font.family: FinderTheme.fontFamily
                                font.pixelSize: 10.5
                                font.weight: Font.DemiBold
                                color: FinderTheme.textSecondary
                            }
                        }
                    }

                    MouseArea {
                        id: trashMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.navigateRequested("trash://")
                    }
                }

                // ---- SECTION TAGS ----
                Text {
                    text: "Tags"
                    font.family: FinderTheme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: FinderTheme.textMuted
                    Layout.leftMargin: 8
                    Layout.topMargin: 12
                    Layout.bottomMargin: 2
                }

                Repeater {
                    model: Finder.tags

                    delegate: Rectangle {
                        id: tagRow
                        required property var modelData
                        readonly property string uri: "tag://" + modelData.index
                        readonly property bool active: Finder.currentPath === uri
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        radius: FinderTheme.itemRadius
                        color: active ? FinderTheme.selectionFill
                             : (tagMouse.containsMouse ? FinderTheme.rowHover : "transparent")

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 11
                            anchors.rightMargin: 8
                            spacing: 10

                            Rectangle {
                                width: 10; height: 10; radius: 5
                                color: tagRow.modelData.color
                                border.width: 0.5
                                border.color: Qt.rgba(0, 0, 0, 0.20)
                            }

                            Text {
                                text: tagRow.modelData.name
                                font.family: FinderTheme.fontFamily
                                font.pixelSize: 12.5
                                font.weight: tagRow.active ? Font.DemiBold : Font.Normal
                                color: FinderTheme.textPrimary
                                Layout.fillWidth: true
                            }
                        }

                        MouseArea {
                            id: tagMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.navigateRequested(tagRow.uri)
                        }
                    }
                }
            }
        }
    }
}
