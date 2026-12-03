import QtQuick
import QtQuick.Layouts

Rectangle {
    id: root
    visible: Finder.tabs.length > 1
    implicitHeight: visible ? 30 : 0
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
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        spacing: 4

        Repeater {
            model: Finder.tabs

            delegate: Rectangle {
                id: tabItem
                required property var modelData
                required property int index
                readonly property bool active: index === Finder.activeTabIndex

                Layout.fillWidth: true
                Layout.preferredHeight: 24
                Layout.alignment: Qt.AlignVCenter
                radius: 7
                color: active ? FinderTheme.capsuleBg
                     : (tabArea.containsMouse ? FinderTheme.rowHover : "transparent")
                border.width: active ? 1 : 0
                border.color: FinderTheme.borderRim

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 6
                    spacing: 4

                    Text {
                        text: tabItem.modelData.title
                        font.family: FinderTheme.fontFamily
                        font.pixelSize: 12
                        font.weight: tabItem.active ? Font.DemiBold : Font.Normal
                        color: tabItem.active ? FinderTheme.textPrimary : FinderTheme.textSecondary
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                        Layout.fillWidth: true
                    }

                    Text {
                        visible: Finder.tabs.length > 1 && (tabArea.containsMouse || tabItem.active)
                        text: "×"
                        font.pixelSize: 13
                        color: FinderTheme.textSecondary
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Finder.closeTab(tabItem.index)
                        }
                    }
                }

                MouseArea {
                    id: tabArea
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: function(mouse) {
                        if (mouse.button === Qt.MiddleButton) {
                            Finder.closeTab(tabItem.index)
                        } else {
                            Finder.switchTab(tabItem.index)
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.preferredWidth: 24
            Layout.preferredHeight: 24
            Layout.alignment: Qt.AlignVCenter
            radius: 7
            color: addTabArea.containsMouse ? FinderTheme.capsuleHover : "transparent"

            Text {
                anchors.centerIn: parent
                text: "+"
                font.pixelSize: 15
                color: FinderTheme.textSecondary
            }

            MouseArea {
                id: addTabArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Finder.newTab()
            }
        }
    }
}
