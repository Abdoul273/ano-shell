import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Coup d'œil (Quick Look) déclenché par la barre Espace, style macOS Liquid Glass
Rectangle {
    id: root
    visible: false
    anchors.fill: parent
    color: Qt.rgba(0, 0, 0, FinderTheme.dark ? 0.50 : 0.28)
    z: 90

    property string filePath: ""
    property var meta: ({})
    property string kind: "other"
    property string textBody: ""

    function openFor(path) {
        if (!path || path.length === 0) return
        filePath = path
        meta = Finder.inspectPath(path)
        kind = Finder.previewKind(path)
        textBody = (kind === "text") ? Finder.readTextPreview(path) : ""
        visible = true
        forceActiveFocus()
    }

    function close() {
        visible = false
    }

    function stepSelection(delta) {
        const curIdx = Finder.model.indexOfPath(filePath)
        if (curIdx < 0) return
        const nextIdx = curIdx + delta
        if (nextIdx >= 0 && nextIdx < Finder.model.count) {
            Finder.model.selectOnly(nextIdx)
            const item = Finder.model.get(nextIdx)
            if (item && item.path) {
                openFor(item.path)
            }
        }
    }

    Keys.onPressed: function(ev) {
        if (ev.key === Qt.Key_Escape || ev.key === Qt.Key_Space) {
            close()
            ev.accepted = true
        } else if (ev.key === Qt.Key_Left || ev.key === Qt.Key_Up) {
            stepSelection(-1)
            ev.accepted = true
        } else if (ev.key === Qt.Key_Right || ev.key === Qt.Key_Down) {
            stepSelection(1)
            ev.accepted = true
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: root.close()
    }

    Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(parent.width - 72, 760)
        height: Math.min(parent.height - 72, 560)
        radius: 16
        color: FinderTheme.panelBg
        border.width: 1
        border.color: FinderTheme.borderRim

        MouseArea { anchors.fill: parent } // bloque la fermeture en cliquant dans la carte

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // Barre supérieure Quick Look
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                color: "transparent"

                Rectangle {
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    height: 1; color: FinderTheme.divider
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 10

                    Rectangle {
                        width: 24; height: 24; radius: 12
                        color: closeQlArea.containsMouse ? FinderTheme.capsuleHover : FinderTheme.capsuleBg
                        Text { anchors.centerIn: parent; text: "×"; font.pixelSize: 15; color: FinderTheme.textPrimary }
                        MouseArea {
                            id: closeQlArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.close()
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: root.meta.name || ""
                        font.family: FinderTheme.fontFamily
                        font.pixelSize: 13.5
                        font.weight: Font.DemiBold
                        color: FinderTheme.textPrimary
                        elide: Text.ElideMiddle
                    }

                    Rectangle {
                        height: 26; width: openQlTxt.implicitWidth + 18; radius: FinderTheme.capsuleRadius
                        color: FinderTheme.accent
                        Text {
                            id: openQlTxt
                            anchors.centerIn: parent
                            text: "Ouvrir"
                            font.family: FinderTheme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: "#FFFFFF"
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const p = root.filePath
                                root.close()
                                Finder.openPath(p)
                            }
                        }
                    }
                }
            }

            // Contenu de l'aperçu
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                // Image haute résolution
                Image {
                    visible: root.kind === "image"
                    anchors.fill: parent
                    anchors.margins: 18
                    source: root.kind === "image" ? ("file://" + root.filePath) : ""
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    smooth: true
                    mipmap: true
                }

                // Aperçu texte / code source
                ScrollView {
                    visible: root.kind === "text"
                    anchors.fill: parent
                    anchors.margins: 14
                    clip: true

                    TextArea {
                        readOnly: true
                        selectByMouse: true
                        text: root.textBody
                        font.family: FinderTheme.monoFamily
                        font.pixelSize: 12
                        color: FinderTheme.textPrimary
                        wrapMode: TextEdit.Wrap
                        background: Rectangle { color: "transparent" }
                    }
                }

                // Repli métadonnées + grande icône (dossiers, PDF, vidéo, archives…)
                ColumnLayout {
                    visible: root.kind !== "image" && root.kind !== "text"
                    anchors.centerIn: parent
                    spacing: 12

                    Image {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 148
                        Layout.preferredHeight: 148
                        source: root.meta.iconSource || ""
                        sourceSize.width: 256
                        sourceSize.height: 256
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: (root.meta.kindText || "") + " — " + (root.meta.sizeText || "")
                        font.family: FinderTheme.fontFamily
                        font.pixelSize: 13
                        color: FinderTheme.textSecondary
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Modifié : " + (root.meta.modifiedText || "—")
                        font.family: FinderTheme.fontFamily
                        font.pixelSize: 12
                        color: FinderTheme.textMuted
                    }
                }
            }

            // Pied Quick Look : navigation ← / →
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                color: "transparent"

                Rectangle {
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                    height: 1; color: FinderTheme.divider
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14

                    Text {
                        text: (root.meta.dimensions && root.meta.dimensions.length > 0)
                            ? (root.meta.sizeText + "  •  " + root.meta.dimensions)
                            : (root.meta.sizeText || "")
                        font.family: FinderTheme.fontFamily
                        font.pixelSize: 11.5
                        color: FinderTheme.textSecondary
                    }

                    Item { Layout.fillWidth: true }

                    Text {
                        text: "← / → naviguer  •  Espace fermer"
                        font.family: FinderTheme.fontFamily
                        font.pixelSize: 11
                        color: FinderTheme.textMuted
                    }
                }
            }
        }
    }
}
