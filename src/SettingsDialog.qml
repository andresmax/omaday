import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

Dialog {
    id: dialog
    anchors.centerIn: Overlay.overlay
    modal: true
    focus: true
    title: qsTr("Settings")
    Material.roundedScale: theme.radius

    required property bool rightToLeft
    required property color surfaceAlt
    required property color borderSubtle
    required property color mutedText

    property int activeTab: 0
    property string statusMsg: ""

    background: Rectangle {
        color: theme.background
        border.color: dialog.borderSubtle
        radius: theme.radius
    }

    onOpened: {
        statusMsg = ""
        endpointField.text = backend.r2Endpoint
        bucketField.text = backend.r2Bucket
        regionField.text = backend.r2Region
        prefixField.text = backend.r2Prefix
        accessKeyField.text = backend.r2AccessKeyId
        secretKeyField.text = ""
        pathStyleCheck.checked = backend.r2PathStyle
        autoSyncCheck.checked = backend.r2AutoSync
        encPass1.text = ""
        encPass2.text = ""
        curPass.text = ""
        newPass1.text = ""
        newPass2.text = ""
    }

    ColumnLayout {
        implicitWidth: 460
        spacing: 14
        LayoutMirroring.enabled: dialog.rightToLeft
        LayoutMirroring.childrenInherit: true

        // Tab selector.
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Button {
                id: vaultTabBtn
                text: qsTr("Vault & Encryption")
                flat: dialog.activeTab !== 0
                highlighted: dialog.activeTab === 0
                Material.roundedScale: theme.radius
                onClicked: { dialog.activeTab = 0; dialog.statusMsg = "" }
                contentItem: Label {
                    text: vaultTabBtn.text
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: dialog.activeTab === 0 ? theme.accentForeground : theme.foreground
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }

            Button {
                id: r2TabBtn
                text: qsTr("Cloudflare R2 Sync")
                flat: dialog.activeTab !== 1
                highlighted: dialog.activeTab === 1
                Material.roundedScale: theme.radius
                onClicked: { dialog.activeTab = 1; dialog.statusMsg = "" }
                contentItem: Label {
                    text: r2TabBtn.text
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: dialog.activeTab === 1 ? theme.accentForeground : theme.foreground
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }

            Item { Layout.fillWidth: true }
        }

        StackLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: dialog.activeTab === 0 ? vaultCol.implicitHeight : r2Col.implicitHeight
            currentIndex: dialog.activeTab

            // Page 0: Vault & Encryption.
            Item {
                implicitHeight: vaultCol.implicitHeight

                ColumnLayout {
                    id: vaultCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: 10

                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Vault folder: %1").arg(backend.vaultPath)
                        font.pixelSize: 12
                        color: dialog.mutedText
                        elide: Text.ElideMiddle
                    }

                    Label {
                        Layout.fillWidth: true
                        text: backend.encrypted
                            ? qsTr("Status: Encrypted with password (Argon2id + XChaCha20-Poly1305).")
                            : qsTr("Status: Unencrypted Markdown files.")
                        font.pixelSize: 13
                        wrapMode: Text.Wrap
                    }

                    // Enable encryption form (when unencrypted).
                    ColumnLayout {
                        visible: !backend.encrypted
                        Layout.fillWidth: true
                        spacing: 8

                        TextField {
                            id: encPass1
                            Layout.fillWidth: true
                            echoMode: TextInput.Password
                            placeholderText: qsTr("New passphrase")
                            Material.roundedScale: theme.radius
                        }

                        TextField {
                            id: encPass2
                            Layout.fillWidth: true
                            echoMode: TextInput.Password
                            placeholderText: qsTr("Confirm passphrase")
                            Material.roundedScale: theme.radius
                        }

                        Button {
                            id: enableEncBtn
                            text: qsTr("Encrypt vault")
                            highlighted: true
                            Material.roundedScale: theme.radius
                            onClicked: {
                                if (encPass1.text.length < 4) {
                                    dialog.statusMsg = qsTr("Use at least 4 characters.")
                                    return
                                }
                                if (encPass1.text !== encPass2.text) {
                                    dialog.statusMsg = qsTr("Passphrases do not match.")
                                    return
                                }
                                if (backend.enableEncryption(encPass1.text)) {
                                    encPass1.text = ""
                                    encPass2.text = ""
                                    dialog.statusMsg = qsTr("Vault encrypted.")
                                }
                            }
                            contentItem: Label {
                                text: enableEncBtn.text
                                font: enableEncBtn.font
                                color: theme.accentForeground
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                        }
                    }

                    // Change passphrase / disable encryption form (when encrypted).
                    ColumnLayout {
                        visible: backend.encrypted
                        Layout.fillWidth: true
                        spacing: 8

                        TextField {
                            id: curPass
                            Layout.fillWidth: true
                            echoMode: TextInput.Password
                            placeholderText: qsTr("Current passphrase")
                            Material.roundedScale: theme.radius
                        }

                        TextField {
                            id: newPass1
                            Layout.fillWidth: true
                            echoMode: TextInput.Password
                            placeholderText: qsTr("New passphrase (for change)")
                            Material.roundedScale: theme.radius
                        }

                        TextField {
                            id: newPass2
                            Layout.fillWidth: true
                            echoMode: TextInput.Password
                            placeholderText: qsTr("Confirm new passphrase")
                            Material.roundedScale: theme.radius
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Button {
                                id: changePassBtn
                                text: qsTr("Change passphrase")
                                highlighted: true
                                Material.roundedScale: theme.radius
                                onClicked: {
                                    if (newPass1.text.length < 4) {
                                        dialog.statusMsg = qsTr("Use at least 4 characters.")
                                        return
                                    }
                                    if (newPass1.text !== newPass2.text) {
                                        dialog.statusMsg = qsTr("Passphrases do not match.")
                                        return
                                    }
                                    if (backend.changePassphrase(curPass.text, newPass1.text)) {
                                        curPass.text = ""
                                        newPass1.text = ""
                                        newPass2.text = ""
                                        dialog.statusMsg = qsTr("Passphrase updated.")
                                    }
                                }
                                contentItem: Label {
                                    text: changePassBtn.text
                                    font: changePassBtn.font
                                    color: theme.accentForeground
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }

                            Button {
                                text: qsTr("Disable encryption")
                                flat: true
                                Material.roundedScale: theme.radius
                                onClicked: {
                                    if (backend.disableEncryption(curPass.text)) {
                                        curPass.text = ""
                                        dialog.statusMsg = qsTr("Encryption disabled.")
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Page 1: Cloudflare R2 / S3-compatible sync.
            Item {
                implicitHeight: r2Col.implicitHeight

                ColumnLayout {
                    id: r2Col
                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: 8

                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Sync encrypted or plain entries to your own Cloudflare R2 or S3-compatible bucket. Keys are stored in your OS keyring.")
                        font.pixelSize: 12
                        color: dialog.mutedText
                        wrapMode: Text.Wrap
                    }

                    TextField {
                        id: endpointField
                        Layout.fillWidth: true
                        placeholderText: qsTr("Endpoint URL (https://<account>.r2.cloudflarestorage.com)")
                        Material.roundedScale: theme.radius
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        TextField {
                            id: bucketField
                            Layout.fillWidth: true
                            placeholderText: qsTr("Bucket")
                            Material.roundedScale: theme.radius
                        }

                        TextField {
                            id: regionField
                            Layout.preferredWidth: 100
                            placeholderText: qsTr("Region")
                            Material.roundedScale: theme.radius
                        }

                        TextField {
                            id: prefixField
                            Layout.preferredWidth: 120
                            placeholderText: qsTr("Prefix")
                            Material.roundedScale: theme.radius
                        }
                    }

                    TextField {
                        id: accessKeyField
                        Layout.fillWidth: true
                        placeholderText: qsTr("Access Key ID")
                        Material.roundedScale: theme.radius
                    }

                    TextField {
                        id: secretKeyField
                        Layout.fillWidth: true
                        echoMode: TextInput.Password
                        placeholderText: backend.r2HasSecretKey
                            ? qsTr("Secret Access Key (saved — enter to replace)")
                            : qsTr("Secret Access Key")
                        Material.roundedScale: theme.radius
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        CheckBox {
                            id: pathStyleCheck
                            text: qsTr("Path-style URLs")
                        }

                        CheckBox {
                            id: autoSyncCheck
                            text: qsTr("Auto-sync")
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Button {
                            id: saveR2Btn
                            text: qsTr("Save")
                            highlighted: true
                            Material.roundedScale: theme.radius
                            onClicked: {
                                backend.saveR2Settings(
                                    endpointField.text,
                                    bucketField.text,
                                    regionField.text,
                                    prefixField.text,
                                    pathStyleCheck.checked,
                                    autoSyncCheck.checked,
                                    accessKeyField.text,
                                    secretKeyField.text
                                )
                                secretKeyField.text = ""
                                dialog.statusMsg = qsTr("Sync settings saved.")
                            }
                            contentItem: Label {
                                text: saveR2Btn.text
                                font: saveR2Btn.font
                                color: theme.accentForeground
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                        }

                        Button {
                            text: qsTr("Sync now")
                            flat: true
                            enabled: backend.syncConfigured && !backend.syncing
                            Material.roundedScale: theme.radius
                            onClicked: backend.syncNow()
                        }

                        Item { Layout.fillWidth: true }

                        Button {
                            visible: backend.r2AccessKeyId !== "" || backend.r2HasSecretKey
                            text: qsTr("Clear keys")
                            flat: true
                            Material.roundedScale: theme.radius
                            onClicked: {
                                backend.clearR2Credentials()
                                accessKeyField.text = ""
                                secretKeyField.text = ""
                                dialog.statusMsg = qsTr("Credentials cleared.")
                            }
                        }
                    }
                }
            }
        }

        Label {
            visible: dialog.statusMsg !== ""
            Layout.fillWidth: true
            text: dialog.statusMsg
            font.pixelSize: 12
            color: theme.accent
            wrapMode: Text.Wrap
        }

        RowLayout {
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            Button {
                text: qsTr("Close")
                flat: true
                Material.roundedScale: theme.radius
                onClicked: dialog.close()
            }
        }
    }
}
