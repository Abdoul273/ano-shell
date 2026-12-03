import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: root
    spacing: 0

    // Barre de chemin (fil d'Ariane cliquable façon macOS)
    Rectangle {
        visible: Finder.showPathBar
        Layout.fillWidth: true
        Layout.preferredHeight: 26
        color: "transparent"

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 1
            color: FinderTheme.divider
        }

        Flickable {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            contentWidth: bcRow.implicitWidth
            clip: true

            Row {
                id: bcRow
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                Repeater {
                    model: Finder.breadcrumbs

                    delegate: Row {
                        required property int index
                        required property var modelData
                        spacing: 4
                        anchors.verticalCenter: parent.verticalCenter

                        Text {
                            visible: index > 0
                            text: "›"
                            font.pixelSize: 12
                            color: FinderTheme.textMuted
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Rectangle {
                            height: 20
                            width: segTxt.implicitWidth + 10
                            radius: 5
                            color: segMouse.containsMouse ? FinderTheme.rowHover : "transparent"

                            Text {
                                id: segTxt
                                anchors.centerIn: parent
                                text: modelData.name
                                font.family: FinderTheme.fontFamily
                                font.pixelSize: 11.5
                                font.weight: index === Finder.breadcrumbs.length - 1 ? Font.DemiBold : Font.Normal
                                color: index === Finder.breadcrumbs.length - 1 ? FinderTheme.textPrimary : FinderTheme.textSecondary
                            }

                            MouseArea {
                                id: segMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Finder.navigate(modelData.path)
                            }
                        }
                    }
                }
            }
        }
    }

    // Barre d'état + curseur de taille des icônes
    Rectangle {
        visible: Finder.showStatusBar
        Layout.fillWidth: true
        Layout.preferredHeight: 26
        color: "transparent"

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 1
            color: FinderTheme.divider
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            spacing: 12

            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                font.family: FinderTheme.fontFamily
                font.pixelSize: 11.5
                color: FinderTheme.textSecondary
                text: {
                    const n = Finder.model.count
                    const sel = Finder.model.selectedCount
                    const base = n <= 1 ? (n + " élément") : (n + " éléments")
                    const selPart = sel > 0 ? (" — " + sel + (sel > 1 ? " sélectionnés" : " sélectionné")) : ""
                    const freePart = Finder.freeSpaceText.length > 0 ? (", " + Finder.freeSpaceText) : ""
                    return base + selPart + freePart
                }
            }

            // Curseur taille des icônes en vue Icônes
            RowLayout {
                visible: Finder.viewMode === "icons"
                spacing: 6

                Text { text: "▫"; font.pixelSize: 10; color: FinderTheme.textMuted }

                Slider {
                    id: sizeSlider
                    Layout.preferredWidth: 82
                    from: 56
                    to: 144
                    stepSize: 4
                    value: Finder.iconSize
                    onMoved: Finder.iconSize = Math.round(value)
                }

                Text { text: "▪"; font.pixelSize: 13; color: FinderTheme.textMuted }
            }
        }
    }
}
