import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Full-page Settings with left sidebar and grouped horizontal setting rows,
// sharing Omaday's standardized 1px HiDPI borders, Lucide icons, and hover pills.
Item {
    id: root

    required property color surfaceAlt
    required property color borderSubtle
    required property color mutedText
    required property color faintText

    signal closeRequested()

    readonly property real onePx: 1.0 / Math.max(1.0, Screen.devicePixelRatio)

    property int activeSection: 0
    property string statusMsg: ""

    function reloadFields() {
        statusMsg = ""
        gitUrlInput.text = ""
        encPass1.text = ""
        encPass2.text = ""
        curPass.text = ""
        newPass1.text = ""
        newPass2.text = ""
    }

    function submitEncrypt() {
        if (encPass1.text.length < 4) {
            statusMsg = qsTr("Use at least 4 characters.")
            return
        }
        if (encPass1.text !== encPass2.text) {
            statusMsg = qsTr("Passphrases do not match.")
            return
        }
        if (backend.enableEncryption(encPass1.text)) {
            encPass1.text = ""
            encPass2.text = ""
            statusMsg = qsTr("Vault encrypted. Your passphrase will be required next time you open Omaday.")
        }
    }

    function submitChangePassphrase() {
        if (newPass1.text.length < 4) {
            statusMsg = qsTr("Use at least 4 characters.")
            return
        }
        if (newPass1.text !== newPass2.text) {
            statusMsg = qsTr("Passphrases do not match.")
            return
        }
        if (backend.changePassphrase(curPass.text, newPass1.text)) {
            curPass.text = ""
            newPass1.text = ""
            newPass2.text = ""
            statusMsg = qsTr("Passphrase updated.")
        }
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
        implicitHeight: 30
        radius: Math.min(4, theme.radius)
        color: btnHover.hovered && enabledState
            ? (danger
                ? Qt.rgba(theme.colors.red.r, theme.colors.red.g, theme.colors.red.b, 0.18)
                : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.09))
            : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.03)
        border.width: root.onePx
        border.pixelAligned: false
        border.color: btnHover.hovered && enabledState
            ? (danger ? theme.colors.red : root.mutedText)
            : root.borderSubtle
        opacity: enabledState ? 1.0 : 0.45
        Behavior on color { ColorAnimation { duration: 100 } }
        Behavior on border.color { ColorAnimation { duration: 100 } }

        HoverHandler { id: btnHover }

        Label {
            id: btnTxt
            anchors.centerIn: parent
            text: qbtn.label
            font.family: theme.monoFont
            font.pixelSize: theme.textSize
            color: qbtn.danger && btnHover.hovered ? theme.colors.red : theme.foreground
        }

        MouseArea {
            anchors.fill: parent
            enabled: qbtn.enabledState
            cursorShape: Qt.PointingHandCursor
            onClicked: qbtn.clicked()
        }
    }

    component SettingField: Rectangle {
        id: fieldBox
        property alias text: fieldInput.text
        property bool password: false
        property string placeholder: ""
        signal accepted()
        function focusInput() { fieldInput.forceActiveFocus() }

        implicitHeight: 30
        color: theme.background
        border.width: root.onePx
        border.pixelAligned: false
        border.color: fieldInput.activeFocus ? root.mutedText : root.borderSubtle
        radius: Math.min(4, theme.radius)
        Behavior on border.color { ColorAnimation { duration: 100 } }

        TextInput {
            id: fieldInput
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            verticalAlignment: Text.AlignVCenter
            echoMode: fieldBox.password ? TextInput.Password : TextInput.Normal
            font.letterSpacing: (fieldBox.password && text.length > 0) ? 2 : 0
            color: theme.foreground
            selectionColor: theme.colors.selection
            selectedTextColor: theme.foreground
            font.family: theme.monoFont
            font.pixelSize: theme.textSize
            clip: true
            onAccepted: fieldBox.accepted()

            Label {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                text: fieldBox.placeholder
                color: root.faintText
                font.family: theme.monoFont
                font.pixelSize: theme.textSize
                visible: fieldInput.text.length === 0 && fieldBox.placeholder !== ""
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // Left navigation sidebar (matches main Sidebar geometry and rhythm).
        Item {
            Layout.preferredWidth: 236
            Layout.fillHeight: true

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                // Standardized hover-pill Back button with Lucide arrow-left.
                Rectangle {
                    objectName: "settingsBackButton"
                    Layout.leftMargin: 12
                    Layout.topMargin: 14
                    Layout.bottomMargin: 18
                    Layout.preferredWidth: backRow.implicitWidth + 16
                    Layout.preferredHeight: 28
                    radius: Math.min(4, theme.radius)
                    color: backHover.hovered
                        ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.09)
                        : "transparent"
                    Behavior on color { ColorAnimation { duration: 100 } }

                    HoverHandler { id: backHover }

                    RowLayout {
                        id: backRow
                        anchors.centerIn: parent
                        spacing: 6

                        ToolButton {
                            Layout.preferredWidth: 13
                            Layout.preferredHeight: 13
                            padding: 0
                            topInset: 0
                            bottomInset: 0
                            leftInset: 0
                            rightInset: 0
                            enabled: false
                            display: AbstractButton.IconOnly
                            background: null
                            icon.source: "qrc:/icons/arrow-left.svg"
                            icon.width: 13
                            icon.height: 13
                            icon.color: backHover.hovered ? theme.foreground : root.mutedText
                        }

                        Label {
                            text: qsTr("Back")
                            font.family: theme.monoFont
                            font.pixelSize: theme.textSize
                            color: backHover.hovered ? theme.foreground : root.mutedText
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.closeRequested()
                    }
                }

                Repeater {
                    model: [
                        qsTr("Vault & encryption"),
                        qsTr("Sync"),
                        qsTr("Import"),
                        qsTr("Shortcuts")
                    ]
                    delegate: Rectangle {
                        required property int index
                        required property string modelData
                        readonly property bool selected: root.activeSection === index

                        Layout.fillWidth: true
                        Layout.leftMargin: 12
                        Layout.rightMargin: 12
                        Layout.bottomMargin: 2
                        Layout.preferredHeight: 32
                        radius: Math.min(6, theme.radius)
                        color: selected
                            ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.08 : 0.07)
                            : (navHover.hovered ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.04) : "transparent")
                        Behavior on color { ColorAnimation { duration: 90 } }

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
                            font.weight: selected ? Font.Medium : Font.Normal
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
                    Layout.leftMargin: 16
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
            id: settingsScroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            Component.onCompleted: {
                if (contentItem && contentItem.boundsBehavior !== undefined)
                    contentItem.boundsBehavior = Flickable.StopAtBounds
            }

            Item {
                width: parent.width
                implicitHeight: pageCol.implicitHeight + 96

                WheelScroll {
                    flickable: settingsScroll.contentItem
                    stepHeight: 32
                }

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

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: storageGroup.implicitHeight
                            radius: Math.min(6, theme.radius)
                            color: root.surfaceAlt
                            border.width: root.onePx
                            border.pixelAligned: false
                            border.color: root.borderSubtle

                            ColumnLayout {
                                id: storageGroup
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

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: root.borderSubtle }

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
                                                : qsTr("Unencrypted Markdown files. Encrypting protects entries on disk and when synced, and requires your passphrase every time you open Omaday.")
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
                            font.pixelSize: theme.captionSize
                            color: root.faintText
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: passGroup.implicitHeight
                            radius: Math.min(6, theme.radius)
                            color: root.surfaceAlt
                            border.width: root.onePx
                            border.pixelAligned: false
                            border.color: root.borderSubtle

                            ColumnLayout {
                                id: passGroup
                                anchors.left: parent.left
                                anchors.right: parent.right
                                spacing: 0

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

                                        SettingField {
                                            id: encPass1
                                            Layout.fillWidth: true
                                            password: true
                                            onAccepted: encPass2.focusInput()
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

                                        SettingField {
                                            id: encPass2
                                            Layout.fillWidth: true
                                            password: true
                                            onAccepted: root.submitEncrypt()
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: root.borderSubtle }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: 16
                                        Item { Layout.fillWidth: true }
                                        QuietButton {
                                            label: qsTr("Encrypt vault")
                                            onClicked: root.submitEncrypt()
                                        }
                                    }
                                }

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
                                        SettingField {
                                            id: curPass
                                            Layout.fillWidth: true
                                            password: true
                                            onAccepted: newPass1.focusInput()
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
                                        SettingField {
                                            id: newPass1
                                            Layout.fillWidth: true
                                            password: true
                                            onAccepted: newPass2.focusInput()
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
                                        SettingField {
                                            id: newPass2
                                            Layout.fillWidth: true
                                            password: true
                                            onAccepted: root.submitChangePassphrase()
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
                                            onClicked: root.submitChangePassphrase()
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // =========================================================
                    // Section 1: Sync (Synced folder + GitHub / Git)
                    // =========================================================
                    ColumnLayout {
                        visible: root.activeSection === 1
                        Layout.fillWidth: true
                        spacing: 16

                        Label {
                            text: qsTr("Sync")
                            font.family: theme.monoFont
                            font.pixelSize: theme.headingSize
                            font.weight: Font.Medium
                            color: theme.foreground
                        }

                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Keep your journal in sync across machines with a synced folder or a private GitHub repository.")
                            font.family: theme.monoFont
                            font.pixelSize: theme.captionSize
                            color: root.faintText
                            wrapMode: Text.Wrap
                        }

                        Label {
                            Layout.topMargin: 4
                            text: qsTr("SYNCED FOLDER")
                            font.family: theme.monoFont
                            font.pixelSize: theme.captionSize
                            color: root.faintText
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: folderCard.implicitHeight
                            radius: Math.min(6, theme.radius)
                            color: root.surfaceAlt
                            border.width: root.onePx
                            border.pixelAligned: false
                            border.color: root.borderSubtle

                            ColumnLayout {
                                id: folderCard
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
                                            text: qsTr("Vault location")
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            text: backend.vaultPath
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.captionSize
                                            color: root.mutedText
                                            elide: Text.ElideMiddle
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            Layout.topMargin: 2
                                            text: qsTr("Point your vault at Dropbox, Syncthing, or Nextcloud — each entry is one file, so your sync client handles the rest.")
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.captionSize
                                            color: root.faintText
                                            wrapMode: Text.Wrap
                                        }
                                    }

                                    RowLayout {
                                        spacing: 8
                                        QuietButton {
                                            visible: backend.isCustomVaultPath
                                            label: qsTr("Reset")
                                            onClicked: backend.resetVaultFolder()
                                        }
                                        QuietButton {
                                            objectName: "chooseVaultFolderButton"
                                            label: qsTr("Choose folder…")
                                            onClicked: backend.pickVaultFolder()
                                        }
                                    }
                                }
                            }
                        }

                        Label {
                            Layout.topMargin: 4
                            text: qsTr("GITHUB")
                            font.family: theme.monoFont
                            font.pixelSize: theme.captionSize
                            color: root.faintText
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: gitCard.implicitHeight
                            radius: Math.min(6, theme.radius)
                            color: root.surfaceAlt
                            border.width: root.onePx
                            border.pixelAligned: false
                            border.color: root.borderSubtle

                            ColumnLayout {
                                id: gitCard
                                anchors.left: parent.left
                                anchors.right: parent.right
                                spacing: 0

                                ColumnLayout {
                                    visible: !backend.gitSyncConfigured
                                    Layout.fillWidth: true
                                    spacing: 0

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: 16
                                        spacing: 16

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label {
                                                text: qsTr("Private GitHub repository")
                                                font.family: theme.monoFont
                                                font.pixelSize: theme.textSize
                                                color: theme.foreground
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: backend.ghAvailable && backend.ghUser !== ""
                                                    ? qsTr("Creates or reuses private %1/omaday-vault via GitHub CLI.").arg(backend.ghUser)
                                                    : qsTr("Creates or reuses a private omaday-vault repo using GitHub CLI (gh).")
                                                font.family: theme.monoFont
                                                font.pixelSize: theme.captionSize
                                                color: root.faintText
                                                wrapMode: Text.Wrap
                                            }
                                        }

                                        QuietButton {
                                            objectName: "connectGitHubButton"
                                            label: backend.connectingGitHub
                                                ? qsTr("Connecting…")
                                                : (backend.ghAvailable && backend.ghUser !== ""
                                                    ? qsTr("Connect @%1").arg(backend.ghUser)
                                                    : qsTr("Connect GitHub"))
                                            enabledState: !backend.connectingGitHub && !backend.syncing
                                            onClicked: backend.connectGitHub()
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: root.borderSubtle }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: 16
                                        spacing: 12

                                        Label {
                                            Layout.preferredWidth: 120
                                            text: qsTr("Git remote URL")
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                        }

                                        SettingField {
                                            id: gitUrlInput
                                            Layout.fillWidth: true
                                            placeholder: "git@github.com:user/omaday-vault.git"
                                            onAccepted: {
                                                if (text.trim() !== "")
                                                    backend.connectGitRemote(text)
                                            }
                                        }

                                        QuietButton {
                                            label: qsTr("Connect")
                                            enabledState: !backend.connectingGitHub && !backend.syncing && gitUrlInput.text.trim() !== ""
                                            onClicked: backend.connectGitRemote(gitUrlInput.text)
                                        }
                                    }
                                }

                                ColumnLayout {
                                    visible: backend.gitSyncConfigured
                                    Layout.fillWidth: true
                                    spacing: 0

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: 16
                                        spacing: 16

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label {
                                                text: qsTr("Connected repository")
                                                font.family: theme.monoFont
                                                font.pixelSize: theme.textSize
                                                color: theme.foreground
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: backend.gitRemoteUrl
                                                font.family: theme.monoFont
                                                font.pixelSize: theme.captionSize
                                                color: root.faintText
                                                elide: Text.ElideMiddle
                                            }
                                        }

                                        RowLayout {
                                            spacing: 8
                                            QuietButton {
                                                label: backend.syncing ? qsTr("Syncing…") : qsTr("Sync now")
                                                enabledState: !backend.syncing
                                                onClicked: backend.syncNow()
                                            }
                                            QuietButton {
                                                label: qsTr("Disconnect")
                                                danger: true
                                                enabledState: !backend.syncing
                                                onClicked: backend.disconnectGitRemote()
                                            }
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
                                                text: qsTr("Auto-sync on save")
                                                font.family: theme.monoFont
                                                font.pixelSize: theme.textSize
                                                color: theme.foreground
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Push changed entries automatically after you stop typing.")
                                                font.family: theme.monoFont
                                                font.pixelSize: theme.captionSize
                                                color: root.faintText
                                                wrapMode: Text.Wrap
                                            }
                                        }

                                        SettingSwitch {
                                            checked: backend.gitAutoSync
                                            onToggled: backend.gitAutoSync = !backend.gitAutoSync
                                        }
                                    }
                                }
                            }
                        }

                        Label {
                            visible: !backend.encrypted
                            Layout.fillWidth: true
                            text: qsTr("Tip: enable encryption in Vault & encryption so only encrypted files leave your device.")
                            font.family: theme.monoFont
                            font.pixelSize: theme.captionSize
                            color: root.faintText
                            wrapMode: Text.Wrap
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
                            border.width: root.onePx
                            border.pixelAligned: false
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
                            border.width: root.onePx
                            border.pixelAligned: false
                            border.color: root.borderSubtle

                            ColumnLayout {
                                id: shortcutsCard
                                anchors.left: parent.left
                                anchors.right: parent.right
                                spacing: 0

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
