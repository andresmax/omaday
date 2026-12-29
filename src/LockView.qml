import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

Item {
    id: root

    required property color surfaceAlt
    required property color borderSubtle
    required property color mutedText
    required property color faintText

    onVisibleChanged: {
        if (visible) {
            passphraseField.text = ""
            passphraseField.forceActiveFocus()
        }
    }

    ColumnLayout {
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 300)
        spacing: 14

        Label {
            Layout.alignment: Qt.AlignHCenter
            text: "omaday"
            font.family: theme.monoFont
            font.pixelSize: theme.headingSize
            color: theme.foreground
        }

        Label {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: qsTr("Enter your passphrase to unlock.")
            font.family: theme.monoFont
            font.pixelSize: theme.textSize
            color: root.mutedText
            wrapMode: Text.Wrap
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            color: "transparent"
            border.color: passphraseField.activeFocus ? root.mutedText : root.borderSubtle
            radius: Math.min(3, theme.radius)

            TextInput {
                id: passphraseField
                objectName: "unlockPassphraseField"
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                verticalAlignment: Text.AlignVCenter
                echoMode: TextInput.Password
                passwordCharacter: "•"
                font.letterSpacing: text.length > 0 ? 3 : 0
                color: theme.foreground
                font.family: theme.monoFont
                font.pixelSize: theme.textSize
                clip: true
                onAccepted: {
                    if (backend.unlockVault(passphraseField.text))
                        passphraseField.text = ""
                }

                Label {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    text: qsTr("Passphrase")
                    color: root.faintText
                    font: passphraseField.font
                    visible: passphraseField.text.length === 0
                }
            }
        }

        Rectangle {
            objectName: "unlockButton"
            Layout.fillWidth: true
            Layout.preferredHeight: 34
            radius: Math.min(3, theme.radius)
            color: unlockHover.hovered ? root.surfaceAlt : "transparent"
            border.width: 1.0 / Math.max(1.0, Screen.devicePixelRatio)
            border.pixelAligned: false
            border.color: unlockHover.hovered ? theme.foreground : root.mutedText

            HoverHandler { id: unlockHover }
            Label {
                anchors.centerIn: parent
                text: qsTr("Unlock")
                font.family: theme.monoFont
                font.pixelSize: theme.textSize
                color: theme.foreground
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (backend.unlockVault(passphraseField.text))
                        passphraseField.text = ""
                }
            }
        }
    }
}
