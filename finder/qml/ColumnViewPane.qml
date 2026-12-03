import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Vraie vue Colonnes (Miller) façon Finder macOS avec panneau d'aperçu en dernière colonne
Flickable {
    id: root

    signal openContextMenu(real gx, real gy, var itemData)
    signal requestQuickLook(string path)

    contentWidth: colRow.implicitWidth
    contentHeight: height
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    ScrollBar.horizontal: ScrollBar {
        policy: ScrollBar.AsNeeded
        height: 5
    }

    onContentWidthChanged: {
        if (contentWidth > width) {
            contentX = contentWidth - width
        }
    }

    property var previewMeta: ({})
    Connections {
        target: Finder
        function onColumnsChanged() {
            if (Finder.columnPreviewPath.length > 0) {
                root.previewMeta = Finder.inspectPath(Finder.columnPreviewPath)
            } else {
                root.previewMeta = ({})
            }
        }
    }

    Row {
        id: colRow
        height: root.height

        Repeater {
            model: Finder.columnModels

            delegate: Item {
                id: colPane
                required property int index
                required property var modelData
                width: 235
                height: root.height

                Rectangle {
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    width: 1
                    color: FinderTheme.divider
                }

                ListView {
                    anchors.fill: parent
                    anchors.margins: 6
                    anchors.rightMargin: 7
                    clip: true
                    spacing: 2
                    model: colPane.modelData
                    boundsBehavior: Flickable.StopAtBounds

                    ScrollBar.vertical: ScrollBar {
                        policy: ScrollBar.AsNeeded
                        width: 4
                    }

                    delegate: Rectangle {
                        id: colItem
                        required property int index
                        required property string name
                        required property string path
                        required property string iconSource
                        required property bool isDir
                        required property bool isHidden
                        required property bool selected

                        width: ListView.view.width
                        height: 28
                        radius: 6
                        opacity: isHidden ? 0.56 : 1.0
                        color: selected ? FinderTheme.selectionStrong
                             : (cmArea.containsMouse ? FinderTheme.rowHover : "transparent")

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 7
                            anchors.rightMargin: 7
                            spacing: 7

                            Image {
                                Layout.preferredWidth: 18
                                Layout.preferredHeight: 18
                                source: colItem.iconSource
                                sourceSize.width: 36
                                sourceSize.height: 36
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                smooth: true
                            }

                            Text {
                                text: colItem.name
                                font.family: FinderTheme.fontFamily
                                font.pixelSize: 12.5
                                font.weight: colItem.selected ? Font.Medium : Font.Normal
                                color: colItem.selected ? "#FFFFFF" : FinderTheme.textPrimary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Text {
                                visible: colItem.isDir
                                text: "›"
                                font.pixelSize: 14
                                color: colItem.selected ? Qt.rgba(1, 1, 1, 0.85) : FinderTheme.textMuted
                            }
                        }

                        MouseArea {
                            id: cmArea
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: function(mouse) {
                                Finder.selectInColumn(colPane.index, colItem.path)
                                if (mouse.button === Qt.RightButton) {
                                    const pt = mapToItem(null, mouse.x, mouse.y)
                                    root.openContextMenu(pt.x, pt.y, colPane.modelData.get(colItem.index))
                                }
                            }
                            onDoubleClicked: function(mouse) {
                                if (mouse.button === Qt.LeftButton && !colItem.isDir) {
                                    Finder.openPath(colItem.path)
                                }
                            }
                        }
                    }
                }
            }
        }

        // Colonne d'aperçu macOS quand un fichier est sélectionné
        Item {
            visible: Finder.columnPreviewPath.length > 0
            width: visible ? 280 : 0
            height: root.height

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 18
                spacing: 12

                Image {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 160
                    Layout.preferredHeight: 160
                    source: root.previewMeta.iconSource || ""
                    sourceSize.width: 320
                    sourceSize.height: 320
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    smooth: true
                }

                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: root.previewMeta.name || ""
                    font.family: FinderTheme.fontFamily
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    color: FinderTheme.textPrimary
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 2
                }

                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: (root.previewMeta.kindText || "") + " — " + (root.previewMeta.sizeText || "")
                    font.family: FinderTheme.fontFamily
                    font.pixelSize: 11.5
                    color: FinderTheme.textSecondary
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: FinderTheme.divider
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 10
                    rowSpacing: 6

                    Text { text: "Modifié"; font.pixelSize: 11.5; color: FinderTheme.textMuted }
                    Text { text: root.previewMeta.modifiedText || "—"; font.pixelSize: 11.5; color: FinderTheme.textPrimary; elide: Text.ElideRight; Layout.fillWidth: true }

                    Text { visible: (root.previewMeta.dimensions || "").length > 0; text: "Dimensions"; font.pixelSize: 11.5; color: FinderTheme.textMuted }
                    Text { visible: (root.previewMeta.dimensions || "").length > 0; text: root.previewMeta.dimensions || ""; font.pixelSize: 11.5; color: FinderTheme.textPrimary }

                    Text { text: "Droits"; font.pixelSize: 11.5; color: FinderTheme.textMuted }
                    Text { text: root.previewMeta.permissions || "—"; font.family: FinderTheme.monoFamily; font.pixelSize: 11; color: FinderTheme.textPrimary }
                }

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 6
                    spacing: 8

                    Rectangle {
                        height: 28; width: 92; radius: FinderTheme.capsuleRadius
                        color: FinderTheme.accent
                        Text {
                            anchors.centerIn: parent
                            text: "Ouvrir"
                            font.pixelSize: 12; font.weight: Font.Medium; color: "#FFFFFF"
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Finder.openPath(Finder.columnPreviewPath)
                        }
                    }

                    Rectangle {
                        height: 28; width: 102; radius: FinderTheme.capsuleRadius
                        color: FinderTheme.capsuleBg
                        border.width: 1; border.color: FinderTheme.borderRim
                        Text {
                            anchors.centerIn: parent
                            text: "Coup d'œil"
                            font.pixelSize: 12; font.weight: Font.Medium; color: FinderTheme.textPrimary
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.requestQuickLook(Finder.columnPreviewPath)
                        }
                    }
                }

                Item { Layout.fillHeight: true }
            }
        }
    }
}
