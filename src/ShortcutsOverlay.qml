import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

Popup {
    id: popup
    anchors.centerIn: Overlay.overlay
    modal: true
    focus: true
    padding: 24

    required property bool rightToLeft
    required property color borderSubtle
    required property color mutedText

    background: Rectangle {
        color: theme.background
        border.color: popup.borderSubtle
        radius: theme.radius
    }

    ColumnLayout {
        spacing: 10
        LayoutMirroring.enabled: popup.rightToLeft
        LayoutMirroring.childrenInherit: true

        Label {
            text: qsTr("Keyboard shortcuts")
            font.pixelSize: 15
            font.weight: Font.DemiBold
            Layout.bottomMargin: 4
        }

        Repeater {
            model: [
                { keys: "Ctrl+N", action: qsTr("New entry") },
                { keys: "Ctrl+F", action: qsTr("Search entries") },
                { keys: "Ctrl+\\", action: qsTr("Toggle sidebar") },
                { keys: "Alt+Up / Down", action: qsTr("Previous or next entry") },
                { keys: "Ctrl+Shift+S", action: qsTr("Sync now") },
                { keys: "Ctrl+Shift+D", action: qsTr("Delete entry") },
                { keys: "Ctrl+L", action: qsTr("Lock vault") },
                { keys: "Ctrl+,", action: qsTr("Open settings") },
                { keys: "F1 / Ctrl+?", action: qsTr("Show or hide shortcuts") },
                { keys: "Ctrl+Q", action: qsTr("Quit") }
            ]
            delegate: RowLayout {
                required property var modelData
                spacing: 24

                Label {
                    Layout.preferredWidth: 112
                    text: modelData.keys
                    color: theme.accent
                    font.bold: true
                    font.pixelSize: 12
                }

                Label {
                    text: modelData.action
                    font.pixelSize: 13
                }
            }
        }
    }
}
