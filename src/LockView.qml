import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

Item {
    id: root

    required property color surfaceAlt
    required property color borderSubtle
    required property color mutedText

    onVisibleChanged: {
        if (visible) {
            passphraseField.text = ""
            passphraseField.forceActiveFocus()
        }
    }

    ColumnLayout {
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 340)
        spacing: 16

        Label {
            Layout.alignment: Qt.AlignHCenter
            text: "Omaday"
            font.pixelSize: 26
            font.weight: Font.DemiBold
            color: theme.foreground
        }

        Label {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: qsTr("Enter your passphrase to unlock your journal.")
            font.pixelSize: 13
            color: root.mutedText
            wrapMode: Text.Wrap
        }

        TextField {
            id: passphraseField
            objectName: "unlockPassphraseField"
            Layout.fillWidth: true
            echoMode: TextInput.Password
            placeholderText: qsTr("Passphrase")
            Material.roundedScale: theme.radius
            onAccepted: unlockBtn.clicked()
        }

        Button {
            id: unlockBtn
            objectName: "unlockButton"
            Layout.fillWidth: true
            text: qsTr("Unlock")
            highlighted: true
            Material.roundedScale: theme.radius
            onClicked: {
                if (backend.unlockVault(passphraseField.text))
                    passphraseField.text = ""
            }

            contentItem: Label {
                text: unlockBtn.text
                font: unlockBtn.font
                color: theme.accentForeground
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
        }
    }
}
