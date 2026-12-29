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

    Overlay.modal: Rectangle {
        color: Qt.rgba(0, 0, 0, theme.light ? 0.22 : 0.48)
    }

    background: Rectangle {
        color: theme.background
        border.color: popup.borderSubtle
        border.width: 1.0 / Math.max(1.0, Screen.devicePixelRatio)
        border.pixelAligned: false
        radius: Math.min(6, theme.radius)
    }

    ColumnLayout {
        spacing: 10
        LayoutMirroring.enabled: popup.rightToLeft
        LayoutMirroring.childrenInherit: true

        Label {
            text: qsTr("Keyboard shortcuts")
            font.family: theme.monoFont
            font.pixelSize: theme.textSize
            font.weight: Font.Medium
            Layout.bottomMargin: 6
        }

        Repeater {
            model: [
                { keys: "Ctrl+N", action: qsTr("New entry") },
                { keys: "Ctrl+H", action: qsTr("Home") },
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
                    Layout.preferredWidth: 118
                    text: modelData.keys
                    color: theme.accent
                    font.family: theme.monoFont
                    font.pixelSize: theme.textSize
                }

                Label {
                    text: modelData.action
                    color: popup.mutedText
                    font.family: theme.monoFont
                    font.pixelSize: theme.textSize
                }
            }
        }
    }
}
