import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Full-page Settings with left sidebar and grouped horizontal setting rows,
// styled in Omaday's calm monospace aesthetic.
Item {
    id: root

    required property color surfaceAlt
    required property color borderSubtle
    required property color mutedText
    required property color faintText

    signal closeRequested()

    property int activeSection: 0
    property string statusMsg: ""
    property bool pathStyleEnabled: true
    property bool autoSyncEnabled: false

    function reloadFields() {
        statusMsg = ""
        endpointInput.text = backend.r2Endpoint
        bucketInput.text = backend.r2Bucket
        regionInput.text = backend.r2Region
        prefixInput.text = backend.r2Prefix
        accessKeyInput.text = backend.r2AccessKeyId
        secretKeyInput.text = ""
        pathStyleEnabled = backend.r2PathStyle
        autoSyncEnabled = backend.r2AutoSync
        encPass1.text = ""
        encPass2.text = ""
        curPass.text = ""
        newPass1.text = ""
        newPass2.text = ""
    }

    onVisibleChanged: {
        if (visible)
            reloadFields()
    }

    component SettingSwitch: Item {
        id: sw
        property bool checked: false
        signal toggled()
        implicitWidth: 36
        implicitHeight: 20

        Rectangle {
            anchors.fill: parent
            radius: 10
            color: sw.checked ? theme.accent : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.16)
            Behavior on color { ColorAnimation { duration: 120 } }

            Rectangle {
                width: 14
                height: 14
                radius: 7
                anchors.verticalCenter: parent.verticalCenter
                x: sw.checked ? parent.width - width - 3 : 3
                color: sw.checked ? theme.accentForeground : theme.foreground
                Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: sw.toggled()
        }
    }

    component QuietButton: Rectangle {
        id: qbtn
        property string label: ""
        property bool danger: false
        property bool enabledState: true
        signal clicked()

        implicitWidth: btnTxt.implicitWidth + 20
        implicitHeight: 28
        radius: Math.min(4, theme.radius)
        color: btnHover.hovered && enabledState
            ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08)
            : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.03)
        border.width: 1.0 / Math.max(1.0, Screen.devicePixelRatio)
        border.pixelAligned: false
        border.color: btnHover.hovered && enabledState
            ? (danger ? theme.colors.red : root.mutedText)
            : root.borderSubtle
        opacity: enabledState ? 1.0 : 0.45

        HoverHandler { id: btnHover }

        Label {
            id: btnTxt
            anchors.centerIn: parent
            text: qbtn.label
            font.family: theme.monoFont
            font.pixelSize: theme.captionSize
            color: qbtn.danger && btnHover.hovered ? theme.colors.red : theme.foreground
        }

        MouseArea {
            anchors.fill: parent
            enabled: qbtn.enabledState
            cursorShape: Qt.PointingHandCursor
            onClicked: qbtn.clicked()
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // Left navigation sidebar.
        Item {
            Layout.preferredWidth: 236
            Layout.fillHeight: true

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                Label {
                    objectName: "settingsBackButton"
                    Layout.leftMargin: 18
                    Layout.topMargin: 18
                    Layout.bottomMargin: 20
                    text: qsTr("← back")
                    font.family: theme.monoFont
                    font.pixelSize: theme.textSize
                    color: backHover.hovered ? theme.foreground : root.mutedText
                    HoverHandler { id: backHover }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.closeRequested()
                    }
                }

                Repeater {
                    model: [
                        qsTr("Vault & encryption"),
                        qsTr("Cloudflare R2"),
                        qsTr("Import"),
                        qsTr("Shortcuts")
                    ]
                    delegate: Rectangle {
                        required property int index
                        required property string modelData
                        readonly property bool selected: root.activeSection === index

                        Layout.fillWidth: true
                        Layout.leftMargin: 10
                        Layout.rightMargin: 10
                        Layout.bottomMargin: 2
                        Layout.preferredHeight: 32
                        radius: Math.min(4, theme.radius)
                        color: selected
                            ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.07 : 0.06)
                            : (navHover.hovered ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.03) : "transparent")

                        HoverHandler { id: navHover }

                        Label {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData
                            font.family: theme.monoFont
                            font.pixelSize: theme.textSize
                            color: selected ? theme.foreground
                                 : navHover.hovered ? theme.foreground : root.mutedText
                            elide: Text.ElideRight
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.activeSection = index
                                root.statusMsg = ""
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                Label {
                    Layout.leftMargin: 18
                    Layout.bottomMargin: 14
                    text: "omaday 0.1.0"
                    font.family: theme.monoFont
                    font.pixelSize: theme.captionSize
                    color: root.faintText
                }
            }
        }

        // Hairline vertical divider.
        Rectangle {
            Layout.preferredWidth: 1
            Layout.fillHeight: true
            color: root.borderSubtle
        }

        // Right scrollable settings page.
        ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

            Item {
                width: parent.width
                implicitHeight: pageCol.implicitHeight + 96

                ColumnLayout {
                    id: pageCol
                    anchors.top: parent.top
                    anchors.topMargin: 44
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width - 72, 600)
                    spacing: 22

                    // =========================================================
                    // Section 0: Vault & encryption
                    // =========================================================
                    ColumnLayout {
                        visible: root.activeSection === 0
                        Layout.fillWidth: true
                        spacing: 16

                        Label {
                            text: qsTr("Vault & encryption")
                            font.family: theme.monoFont
                            font.pixelSize: theme.headingSize
                            font.weight: Font.Medium
                            color: theme.foreground
                        }

                        // Storage card.
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: storageGroup.implicitHeight
                            radius: Math.min(6, theme.radius)
                            color: root.surfaceAlt
                            border.color: root.borderSubtle

                            ColumnLayout {
                                id: storageGroup
                                anchors.left: parent.left
                                anchors.right: parent.right
                                spacing: 0

                                // Vault path row.
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.margins: 16
                                    spacing: 16

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Label {
                                            text: qsTr("Vault folder")
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            text: backend.vaultPath
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.captionSize
                                            color: root.faintText
                                            elide: Text.ElideMiddle
                                        }
                                    }

                                    Label {
                                        text: qsTr("%Ln entries", "", backend.totalEntryCount)
                                        font.family: theme.monoFont
                                        font.pixelSize: theme.captionSize
                                        color: root.mutedText
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 1
                                    color: root.borderSubtle
                                }

                                // Status row.
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.margins: 16
                                    spacing: 16

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Label {
                                            text: qsTr("Encryption")
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            text: backend.encrypted
                                                ? qsTr("Encrypted with Argon2id + XChaCha20-Poly1305. Your passphrase is required every time you open Omaday.")
                                                : qsTr("Unencrypted Markdown files. Encrypting protects entries on disk and in R2, and requires your passphrase every time you open Omaday.")
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.captionSize
                                            color: root.faintText
                                            wrapMode: Text.Wrap
                                        }
                                    }

                                    Label {
                                        text: backend.encrypted ? qsTr("Enabled") : qsTr("Off")
                                        font.family: theme.monoFont
                                        font.pixelSize: theme.captionSize
                                        color: backend.encrypted ? theme.colors.green : root.mutedText
                                    }
                                }
                            }
                        }

                        Label {
                            Layout.topMargin: 4
                            text: qsTr("PASSPHRASE")
                            font.family: theme.monoFont
                            font.pixelSize: 10
                            color: root.faintText
                        }

                        // Passphrase actions card.
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: passGroup.implicitHeight
                            radius: Math.min(6, theme.radius)
                            color: root.surfaceAlt
                            border.color: root.borderSubtle

                            ColumnLayout {
                                id: passGroup
                                anchors.left: parent.left
                                anchors.right: parent.right
                                spacing: 0

                                // Unencrypted -> enable form.
                                ColumnLayout {
                                    visible: !backend.encrypted
                                    Layout.fillWidth: true
                                    spacing: 0

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: 16
                                        spacing: 16

                                        Label {
                                            Layout.preferredWidth: 160
                                            text: qsTr("New passphrase")
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 30
                                            color: theme.background
                                            border.color: encPass1.activeFocus ? root.mutedText : root.borderSubtle
                                            radius: Math.min(4, theme.radius)
                                            TextInput {
                                                id: encPass1
                                                anchors.fill: parent
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 10
                                                verticalAlignment: Text.AlignVCenter
                                                echoMode: TextInput.Password
                                                font.letterSpacing: text.length > 0 ? 2 : 0
                                                color: theme.foreground
                                                font.family: theme.monoFont
                                                font.pixelSize: theme.textSize
                                                clip: true
                                            }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: root.borderSubtle }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: 16
                                        spacing: 16

                                        Label {
                                            Layout.preferredWidth: 160
                                            text: qsTr("Confirm passphrase")
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 30
                                            color: theme.background
                                            border.color: encPass2.activeFocus ? root.mutedText : root.borderSubtle
                                            radius: Math.min(4, theme.radius)
                                            TextInput {
                                                id: encPass2
                                                anchors.fill: parent
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 10
                                                verticalAlignment: Text.AlignVCenter
                                                echoMode: TextInput.Password
                                                font.letterSpacing: text.length > 0 ? 2 : 0
                                                color: theme.foreground
                                                font.family: theme.monoFont
                                                font.pixelSize: theme.textSize
                                                clip: true
                                            }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: root.borderSubtle }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: 16
                                        Item { Layout.fillWidth: true }
                                        QuietButton {
                                            label: qsTr("Encrypt vault")
                                            onClicked: {
                                                if (encPass1.text.length < 4) {
                                                    root.statusMsg = qsTr("Use at least 4 characters.")
                                                    return
                                                }
                                                if (encPass1.text !== encPass2.text) {
                                                    root.statusMsg = qsTr("Passphrases do not match.")
                                                    return
                                                }
                                                if (backend.enableEncryption(encPass1.text)) {
                                                    encPass1.text = ""
                                                    encPass2.text = ""
                                                    root.statusMsg = qsTr("Vault encrypted. Your passphrase will be required next time you open Omaday.")
                                                }
                                            }
                                        }
                                    }
                                }

                                // Encrypted -> change / disable form.
                                ColumnLayout {
                                    visible: backend.encrypted
                                    Layout.fillWidth: true
                                    spacing: 0

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: 16
                                        spacing: 16
                                        Label {
                                            Layout.preferredWidth: 160
                                            text: qsTr("Current passphrase")
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 30
                                            color: theme.background
                                            border.color: curPass.activeFocus ? root.mutedText : root.borderSubtle
                                            radius: Math.min(4, theme.radius)
                                            TextInput {
                                                id: curPass
                                                anchors.fill: parent
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 10
                                                verticalAlignment: Text.AlignVCenter
                                                echoMode: TextInput.Password
                                                font.letterSpacing: text.length > 0 ? 2 : 0
                                                color: theme.foreground
                                                font.family: theme.monoFont
                                                font.pixelSize: theme.textSize
                                                clip: true
                                            }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: root.borderSubtle }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: 16
                                        spacing: 16
                                        Label {
                                            Layout.preferredWidth: 160
                                            text: qsTr("New passphrase")
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 30
                                            color: theme.background
                                            border.color: newPass1.activeFocus ? root.mutedText : root.borderSubtle
                                            radius: Math.min(4, theme.radius)
                                            TextInput {
                                                id: newPass1
                                                anchors.fill: parent
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 10
                                                verticalAlignment: Text.AlignVCenter
                                                echoMode: TextInput.Password
                                                font.letterSpacing: text.length > 0 ? 2 : 0
                                                color: theme.foreground
                                                font.family: theme.monoFont
                                                font.pixelSize: theme.textSize
                                                clip: true
                                            }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: root.borderSubtle }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: 16
                                        spacing: 16
                                        Label {
                                            Layout.preferredWidth: 160
                                            text: qsTr("Confirm new passphrase")
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 30
                                            color: theme.background
                                            border.color: newPass2.activeFocus ? root.mutedText : root.borderSubtle
                                            radius: Math.min(4, theme.radius)
                                            TextInput {
                                                id: newPass2
                                                anchors.fill: parent
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 10
                                                verticalAlignment: Text.AlignVCenter
                                                echoMode: TextInput.Password
                                                font.letterSpacing: text.length > 0 ? 2 : 0
                                                color: theme.foreground
                                                font.family: theme.monoFont
                                                font.pixelSize: theme.textSize
                                                clip: true
                                            }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: root.borderSubtle }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: 16
                                        spacing: 10

                                        QuietButton {
                                            label: qsTr("Disable encryption")
                                            danger: true
                                            onClicked: {
                                                if (backend.disableEncryption(curPass.text)) {
                                                    curPass.text = ""
                                                    root.statusMsg = qsTr("Encryption disabled.")
                                                }
                                            }
                                        }

                                        Item { Layout.fillWidth: true }

                                        QuietButton {
                                            label: qsTr("Change passphrase")
                                            onClicked: {
                                                if (newPass1.text.length < 4) {
                                                    root.statusMsg = qsTr("Use at least 4 characters.")
                                                    return
                                                }
                                                if (newPass1.text !== newPass2.text) {
                                                    root.statusMsg = qsTr("Passphrases do not match.")
                                                    return
                                                }
                                                if (backend.changePassphrase(curPass.text, newPass1.text)) {
                                                    curPass.text = ""
                                                    newPass1.text = ""
                                                    newPass2.text = ""
                                                    root.statusMsg = qsTr("Passphrase updated.")
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // =========================================================
                    // Section 1: Cloudflare R2
                    // =========================================================
                    ColumnLayout {
                        visible: root.activeSection === 1
                        Layout.fillWidth: true
                        spacing: 16

                        Label {
                            text: qsTr("Cloudflare R2")
                            font.family: theme.monoFont
                            font.pixelSize: theme.headingSize
                            font.weight: Font.Medium
                            color: theme.foreground
                        }

                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Sync entries to your own Cloudflare R2 or S3-compatible bucket. Access keys are stored in your OS keyring.")
                            font.family: theme.monoFont
                            font.pixelSize: theme.captionSize
                            color: root.faintText
                            wrapMode: Text.Wrap
                        }

                        // Bucket & credentials card.
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: r2Card.implicitHeight
                            radius: Math.min(6, theme.radius)
                            color: root.surfaceAlt
                            border.color: root.borderSubtle

                            ColumnLayout {
                                id: r2Card
                                anchors.left: parent.left
                                anchors.right: parent.right
                                spacing: 0

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.margins: 16
                                    spacing: 16
                                    Label {
                                        Layout.preferredWidth: 140
                                        text: qsTr("Endpoint URL")
                                        font.family: theme.monoFont
                                        font.pixelSize: theme.textSize
                                        color: theme.foreground
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 30
                                        color: theme.background
                                        border.color: endpointInput.activeFocus ? root.mutedText : root.borderSubtle
                                        radius: Math.min(4, theme.radius)
                                        TextInput {
                                            id: endpointInput
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            verticalAlignment: Text.AlignVCenter
                                            color: theme.foreground
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.textSize
                                            clip: true
                                            Label {
                                                anchors.fill: parent
                                                verticalAlignment: Text.AlignVCenter
                                                text: "https://<account>.r2.cloudflarestorage.com"
                                                color: root.faintText
                                                font: endpointInput.font
                                                visible: endpointInput.text.length === 0
                                            }
                                        }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: root.borderSubtle }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.margins: 16
                                    spacing: 16
                                    Label {
                                        Layout.preferredWidth: 140
                                        text: qsTr("Bucket")
                                        font.family: theme.monoFont
                                        font.pixelSize: theme.textSize
                                        color: theme.foreground
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 30
                                        color: theme.background
                                        border.color: bucketInput.activeFocus ? root.mutedText : root.borderSubtle
                                        radius: Math.min(4, theme.radius)
                                        TextInput {
                                            id: bucketInput
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            verticalAlignment: Text.AlignVCenter
                                            color: theme.foreground
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.textSize
                                            clip: true
                                        }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: root.borderSubtle }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.margins: 16
                                    spacing: 16
                                    Label {
                                        Layout.preferredWidth: 140
                                        text: qsTr("Region & prefix")
                                        font.family: theme.monoFont
                                        font.pixelSize: theme.textSize
                                        color: theme.foreground
                                    }
                                    Rectangle {
                                        Layout.preferredWidth: 110
                                        Layout.preferredHeight: 30
                                        color: theme.background
                                        border.color: regionInput.activeFocus ? root.mutedText : root.borderSubtle
                                        radius: Math.min(4, theme.radius)
                                        TextInput {
                                            id: regionInput
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            verticalAlignment: Text.AlignVCenter
                                            color: theme.foreground
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.textSize
                                            clip: true
                                        }
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 30
                                        color: theme.background
                                        border.color: prefixInput.activeFocus ? root.mutedText : root.borderSubtle
                                        radius: Math.min(4, theme.radius)
                                        TextInput {
                                            id: prefixInput
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            verticalAlignment: Text.AlignVCenter
                                            color: theme.foreground
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.textSize
                                            clip: true
                                        }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: root.borderSubtle }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.margins: 16
                                    spacing: 16
                                    Label {
                                        Layout.preferredWidth: 140
                                        text: qsTr("Access Key ID")
                                        font.family: theme.monoFont
                                        font.pixelSize: theme.textSize
                                        color: theme.foreground
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 30
                                        color: theme.background
                                        border.color: accessKeyInput.activeFocus ? root.mutedText : root.borderSubtle
                                        radius: Math.min(4, theme.radius)
                                        TextInput {
                                            id: accessKeyInput
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            verticalAlignment: Text.AlignVCenter
                                            color: theme.foreground
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.textSize
                                            clip: true
                                        }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: root.borderSubtle }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.margins: 16
                                    spacing: 16
                                    Label {
                                        Layout.preferredWidth: 140
                                        text: qsTr("Secret Access Key")
                                        font.family: theme.monoFont
                                        font.pixelSize: theme.textSize
                                        color: theme.foreground
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 30
                                        color: theme.background
                                        border.color: secretKeyInput.activeFocus ? root.mutedText : root.borderSubtle
                                        radius: Math.min(4, theme.radius)
                                        TextInput {
                                            id: secretKeyInput
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            verticalAlignment: Text.AlignVCenter
                                            echoMode: TextInput.Password
                                                font.letterSpacing: text.length > 0 ? 2 : 0
                                            color: theme.foreground
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.textSize
                                            clip: true
                                            Label {
                                                anchors.fill: parent
                                                verticalAlignment: Text.AlignVCenter
                                                text: backend.r2HasSecretKey
                                                    ? qsTr("saved in keyring — enter to replace")
                                                    : ""
                                                color: root.faintText
                                                font: secretKeyInput.font
                                                visible: secretKeyInput.text.length === 0
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Label {
                            Layout.topMargin: 4
                            text: qsTr("BEHAVIOR")
                            font.family: theme.monoFont
                            font.pixelSize: 10
                            color: root.faintText
                        }

                        // Sync options card.
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: behaviorCard.implicitHeight
                            radius: Math.min(6, theme.radius)
                            color: root.surfaceAlt
                            border.color: root.borderSubtle

                            ColumnLayout {
                                id: behaviorCard
                                anchors.left: parent.left
                                anchors.right: parent.right
                                spacing: 0

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.margins: 16
                                    spacing: 16
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Label {
                                            text: qsTr("Auto-sync on save")
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            text: qsTr("Upload changed entries automatically after you stop typing.")
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.captionSize
                                            color: root.faintText
                                            wrapMode: Text.Wrap
                                        }
                                    }
                                    SettingSwitch {
                                        checked: root.autoSyncEnabled
                                        onToggled: root.autoSyncEnabled = !root.autoSyncEnabled
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: root.borderSubtle }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.margins: 16
                                    spacing: 16
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Label {
                                            text: qsTr("Path-style URLs")
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            text: qsTr("Recommended for Cloudflare R2 and MinIO endpoints.")
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.captionSize
                                            color: root.faintText
                                            wrapMode: Text.Wrap
                                        }
                                    }
                                    SettingSwitch {
                                        checked: root.pathStyleEnabled
                                        onToggled: root.pathStyleEnabled = !root.pathStyleEnabled
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: root.borderSubtle }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.margins: 16
                                    spacing: 10

                                    QuietButton {
                                        visible: backend.r2AccessKeyId !== "" || backend.r2HasSecretKey
                                        label: qsTr("Clear keys")
                                        danger: true
                                        onClicked: {
                                            backend.clearR2Credentials()
                                            accessKeyInput.text = ""
                                            secretKeyInput.text = ""
                                            root.statusMsg = qsTr("Credentials cleared.")
                                        }
                                    }

                                    Item { Layout.fillWidth: true }

                                    QuietButton {
                                        visible: backend.syncConfigured
                                        label: backend.syncing ? qsTr("Syncing…") : qsTr("Sync now")
                                        enabledState: !backend.syncing
                                        onClicked: backend.syncNow()
                                    }

                                    QuietButton {
                                        label: qsTr("Save")
                                        onClicked: {
                                            backend.saveR2Settings(
                                                endpointInput.text,
                                                bucketInput.text,
                                                regionInput.text,
                                                prefixInput.text,
                                                root.pathStyleEnabled,
                                                root.autoSyncEnabled,
                                                accessKeyInput.text,
                                                secretKeyInput.text
                                            )
                                            secretKeyInput.text = ""
                                            root.statusMsg = qsTr("Sync settings saved.")
                                        }
                                    }
                                }
                            }
                        }

                        Label {
                            visible: backend.syncError !== ""
                            Layout.fillWidth: true
                            text: backend.syncError
                            font.family: theme.monoFont
                            font.pixelSize: theme.captionSize
                            color: theme.colors.red
                            wrapMode: Text.Wrap
                        }
                    }

                    // =========================================================
                    // Section 2: Import
                    // =========================================================
                    ColumnLayout {
                        visible: root.activeSection === 2
                        Layout.fillWidth: true
                        spacing: 16

                        Label {
                            text: qsTr("Import")
                            font.family: theme.monoFont
                            font.pixelSize: theme.headingSize
                            font.weight: Font.Medium
                            color: theme.foreground
                        }

                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Bring existing journal entries into your Omaday vault.")
                            font.family: theme.monoFont
                            font.pixelSize: theme.captionSize
                            color: root.faintText
                            wrapMode: Text.Wrap
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: importCard.implicitHeight
                            radius: Math.min(6, theme.radius)
                            color: root.surfaceAlt
                            border.color: root.borderSubtle

                            ColumnLayout {
                                id: importCard
                                anchors.left: parent.left
                                anchors.right: parent.right
                                spacing: 0

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.margins: 16
                                    spacing: 16

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Label {
                                            text: qsTr("Day One")
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            text: qsTr("Import entries, dates, and tags from a Day One JSON or ZIP export. Already-imported entries are skipped.")
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.captionSize
                                            color: root.faintText
                                            wrapMode: Text.Wrap
                                        }
                                    }

                                    QuietButton {
                                        objectName: "importDayOneButton"
                                        label: backend.importing ? qsTr("Importing…") : qsTr("Choose file…")
                                        enabledState: !backend.importing
                                        onClicked: backend.pickDayOneImport()
                                    }
                                }
                            }
                        }

                        Label {
                            visible: backend.importStatus !== ""
                            Layout.fillWidth: true
                            text: backend.importStatus
                            font.family: theme.monoFont
                            font.pixelSize: theme.textSize
                            color: backend.importError ? theme.colors.red : theme.accent
                            wrapMode: Text.Wrap
                        }
                    }

                    // =========================================================
                    // Section 3: Shortcuts
                    // =========================================================
                    ColumnLayout {
                        visible: root.activeSection === 3
                        Layout.fillWidth: true
                        spacing: 16

                        Label {
                            text: qsTr("Keyboard shortcuts")
                            font.family: theme.monoFont
                            font.pixelSize: theme.headingSize
                            font.weight: Font.Medium
                            color: theme.foreground
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: shortcutsCard.implicitHeight
                            radius: Math.min(6, theme.radius)
                            color: root.surfaceAlt
                            border.color: root.borderSubtle

                            ColumnLayout {
                                id: shortcutsCard
                                anchors.left: parent.left
                                anchors.right: parent.right
                                spacing: 0

                                Repeater {
                                    model: [
                                        { keys: "Ctrl+N", action: qsTr("New entry") },
                                        { keys: "Ctrl+\\", action: qsTr("Toggle sidebar") },
                                        { keys: "Alt+Up / Down", action: qsTr("Previous or next entry") },
                                        { keys: "Ctrl+Shift+S", action: qsTr("Sync now") },
                                        { keys: "Ctrl+Shift+D", action: qsTr("Delete entry") },
                                        { keys: "Ctrl+L", action: qsTr("Lock vault") },
                                        { keys: "Ctrl+,", action: qsTr("Open settings") },
                                        { keys: "F1 / Ctrl+?", action: qsTr("Show or hide shortcuts") },
                                        { keys: "Ctrl+Q", action: qsTr("Quit") }
                                    ]
                                    delegate: ColumnLayout {
                                        required property int index
                                        required property var modelData
                                        Layout.fillWidth: true
                                        spacing: 0

                                        Rectangle {
                                            visible: index > 0
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 1
                                            color: root.borderSubtle
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Layout.leftMargin: 16
                                            Layout.rightMargin: 16
                                            Layout.topMargin: 11
                                            Layout.bottomMargin: 11
                                            spacing: 16

                                            Label {
                                                Layout.fillWidth: true
                                                text: modelData.action
                                                font.family: theme.monoFont
                                                font.pixelSize: theme.textSize
                                                color: theme.foreground
                                            }

                                            Label {
                                                text: modelData.keys
                                                font.family: theme.monoFont
                                                font.pixelSize: theme.captionSize
                                                color: root.mutedText
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Label {
                        visible: root.statusMsg !== ""
                        Layout.fillWidth: true
                        text: root.statusMsg
                        font.family: theme.monoFont
                        font.pixelSize: theme.textSize
                        color: theme.accent
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }
}
