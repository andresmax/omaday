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

    readonly property real onePx: 1.0 / Math.max(1.0, Screen.devicePixelRatio)
    property bool invalidPassphrase: false

    function focusPassphrase() {
        if (backend.locked)
            Qt.callLater(function() { passphraseField.forceActiveFocus() })
    }

    function submitUnlock() {
        if (backend.unlockVault(passphraseField.text)) {
            invalidPassphrase = false
            passphraseField.text = ""
        } else {
            invalidPassphrase = true
            shakeAnim.restart()
            passphraseField.selectAll()
            passphraseField.forceActiveFocus()
        }
    }

    Component.onCompleted: focusPassphrase()

    onVisibleChanged: {
        if (visible) {
            invalidPassphrase = false
            passphraseField.text = ""
            focusPassphrase()
        }
    }

    Connections {
        target: root.Window.window
        function onActiveChanged() {
            if (root.Window.window && root.Window.window.active && backend.locked)
                root.focusPassphrase()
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
            id: passBox
            objectName: "unlockPassphraseBox"
            Layout.fillWidth: true
            Layout.preferredHeight: 34
            color: root.surfaceAlt
            border.width: root.onePx
            border.pixelAligned: false
            border.color: root.invalidPassphrase
                ? theme.colors.red
                : (passphraseField.activeFocus ? theme.accent : root.borderSubtle)
            radius: Math.min(4, theme.radius)
            Behavior on border.color { ColorAnimation { duration: 100 } }

            transform: Translate { id: shakeTx; x: 0 }

            SequentialAnimation {
                id: shakeAnim
                NumberAnimation { target: shakeTx; property: "x"; to: -10; duration: 45; easing.type: Easing.OutQuad }
                NumberAnimation { target: shakeTx; property: "x"; to: 10; duration: 45; easing.type: Easing.InOutQuad }
                NumberAnimation { target: shakeTx; property: "x"; to: -7; duration: 42; easing.type: Easing.InOutQuad }
                NumberAnimation { target: shakeTx; property: "x"; to: 7; duration: 42; easing.type: Easing.InOutQuad }
                NumberAnimation { target: shakeTx; property: "x"; to: -4; duration: 38; easing.type: Easing.InOutQuad }
                NumberAnimation { target: shakeTx; property: "x"; to: 3; duration: 35; easing.type: Easing.InOutQuad }
                NumberAnimation { target: shakeTx; property: "x"; to: 0; duration: 35; easing.type: Easing.OutQuad }
            }

            TextInput {
                id: passphraseField
                objectName: "unlockPassphraseField"
                focus: true
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                verticalAlignment: Text.AlignVCenter
                echoMode: TextInput.Password
                font.letterSpacing: text.length > 0 ? 2 : 0
                color: theme.foreground
                selectionColor: theme.colors.selection
                selectedTextColor: theme.foreground
                font.family: theme.monoFont
                font.pixelSize: theme.textSize
                clip: true
                onTextChanged: {
                    if (root.invalidPassphrase) {
                        root.invalidPassphrase = false
                        backend.clearError()
                    }
                }
                onAccepted: root.submitUnlock()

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
            Layout.preferredHeight: 32
            radius: Math.min(4, theme.radius)
            color: unlockHover.hovered
                ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.11 : 0.10)
                : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.06 : 0.05)
            Behavior on color { ColorAnimation { duration: 100 } }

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
                onClicked: root.submitUnlock()
            }
        }
    }
}
