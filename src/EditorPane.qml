import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

Item {
    id: root

    required property color surfaceAlt
    required property color borderSubtle
    required property color mutedText

    signal deleteRequested()

    property bool syncingEditorText: false
    property bool editingDate: false

    function loadCurrentEntryIntoEditor() {
        syncingEditorText = true
        editor.text = backend.currentBody
        locationField.text = backend.currentLocation
        dateInput.text = backend.currentDateText
        timeInput.text = backend.currentTimeText
        editingDate = false
        syncingEditorText = false
    }

    Connections {
        target: backend
        function onSelectionChanged() {
            root.loadCurrentEntryIntoEditor()
        }
        function onFocusEditorRequested() {
            editor.forceActiveFocus()
        }
    }

    Component.onCompleted: {
        backend.attachHighlighter(editor.textDocument)
        loadCurrentEntryIntoEditor()
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Quiet top toolbar: sidebar toggle + delete action.
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            Layout.topMargin: 10
            Layout.bottomMargin: 4
            spacing: 8

            Button {
                id: toggleSidebarBtn
                objectName: "toggleSidebarButton"
                flat: true
                Material.roundedScale: theme.radius
                implicitHeight: 28
                topInset: 0
                bottomInset: 0
                leftPadding: 10
                rightPadding: 10
                focusPolicy: Qt.NoFocus
                text: backend.sidebarVisible ? qsTr("Focus") : qsTr("Entries")
                onClicked: backend.sidebarVisible = !backend.sidebarVisible
                contentItem: Label {
                    text: toggleSidebarBtn.text
                    font.pixelSize: 12
                    color: toggleSidebarBtn.hovered ? theme.foreground : root.mutedText
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }

            Item { Layout.fillWidth: true }

            Label {
                visible: backend.hasSelectedEntry && backend.saveState === "saving"
                text: qsTr("Saving…")
                font.pixelSize: 11
                color: root.mutedText
            }

            Button {
                id: deleteEntryBtn
                objectName: "deleteEntryButton"
                visible: backend.hasSelectedEntry
                flat: true
                Material.roundedScale: theme.radius
                implicitHeight: 28
                topInset: 0
                bottomInset: 0
                leftPadding: 10
                rightPadding: 10
                focusPolicy: Qt.NoFocus
                text: qsTr("Delete")
                onClicked: root.deleteRequested()
                contentItem: Label {
                    text: deleteEntryBtn.text
                    font.pixelSize: 12
                    color: deleteEntryBtn.hovered ? theme.colors.red : root.mutedText
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }

        // Empty canvas when there are no entries at all.
        Item {
            visible: !backend.hasSelectedEntry
            Layout.fillWidth: true
            Layout.fillHeight: true

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 16

                Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("Your journal is quiet.")
                    font.pixelSize: 22
                    font.weight: Font.Light
                    color: root.mutedText
                }

                Button {
                    id: emptyNewBtn
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("New entry")
                    highlighted: true
                    Material.roundedScale: theme.radius
                    focusPolicy: Qt.NoFocus
                    onClicked: backend.newEntry()

                    contentItem: Label {
                        text: emptyNewBtn.text
                        font: emptyNewBtn.font
                        color: theme.accentForeground
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }

        // Centered Omawrite-style writing canvas.
        Item {
            visible: backend.hasSelectedEntry
            Layout.fillWidth: true
            Layout.fillHeight: true

            ColumnLayout {
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width - 48, 680)
                spacing: 0

                // Date heading + inline backdate editor.
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 12
                    Layout.bottomMargin: 6
                    spacing: 10

                    Label {
                        visible: !root.editingDate
                        Layout.fillWidth: true
                        // Reference translator.language so dates re-render on language change.
                        text: {
                            void translator.language
                            var d = backend.currentCreated
                            if (!d || isNaN(d.getTime()))
                                return ""
                            return d.toLocaleDateString(Qt.locale(), Locale.LongFormat) + " · " + Qt.formatTime(d, "HH:mm")
                        }
                        font.pixelSize: 14
                        font.weight: Font.Medium
                        color: theme.accent
                        elide: Text.ElideRight

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                dateInput.text = backend.currentDateText
                                timeInput.text = backend.currentTimeText
                                root.editingDate = true
                                dateInput.forceActiveFocus()
                            }
                        }
                    }

                    RowLayout {
                        visible: root.editingDate
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.preferredWidth: 112
                            Layout.preferredHeight: 30
                            radius: Math.min(4, theme.radius)
                            color: root.surfaceAlt
                            border.color: dateInput.activeFocus ? theme.accent : root.borderSubtle

                            TextInput {
                                id: dateInput
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                verticalAlignment: Text.AlignVCenter
                                color: theme.foreground
                                font.pixelSize: 12
                                onAccepted: {
                                    if (backend.updateCurrentDateTime(dateInput.text, timeInput.text))
                                        root.editingDate = false
                                }
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 68
                            Layout.preferredHeight: 30
                            radius: Math.min(4, theme.radius)
                            color: root.surfaceAlt
                            border.color: timeInput.activeFocus ? theme.accent : root.borderSubtle

                            TextInput {
                                id: timeInput
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                verticalAlignment: Text.AlignVCenter
                                color: theme.foreground
                                font.pixelSize: 12
                                onAccepted: {
                                    if (backend.updateCurrentDateTime(dateInput.text, timeInput.text))
                                        root.editingDate = false
                                }
                            }
                        }

                        Button {
                            text: qsTr("Set")
                            flat: true
                            implicitHeight: 30
                            Material.roundedScale: theme.radius
                            onClicked: {
                                if (backend.updateCurrentDateTime(dateInput.text, timeInput.text))
                                    root.editingDate = false
                            }
                        }

                        Button {
                            text: qsTr("Cancel")
                            flat: true
                            implicitHeight: 30
                            Material.roundedScale: theme.radius
                            onClicked: root.editingDate = false
                        }

                        Item { Layout.fillWidth: true }
                    }
                }

                // Location + tags metadata strip.
                RowLayout {
                    Layout.fillWidth: true
                    Layout.bottomMargin: 12
                    spacing: 12

                    // Location inline field.
                    Rectangle {
                        Layout.preferredWidth: 180
                        Layout.preferredHeight: 28
                        radius: Math.min(4, theme.radius)
                        color: locationField.activeFocus ? root.surfaceAlt : "transparent"
                        border.color: locationField.activeFocus ? theme.accent : "transparent"

                        TextInput {
                            id: locationField
                            objectName: "locationField"
                            anchors.fill: parent
                            anchors.leftMargin: locationField.activeFocus ? 8 : 0
                            anchors.rightMargin: 6
                            verticalAlignment: Text.AlignVCenter
                            color: root.mutedText
                            selectionColor: theme.colors.selection
                            selectedTextColor: theme.foreground
                            font.pixelSize: 12
                            clip: true
                            onTextChanged: {
                                if (!root.syncingEditorText)
                                    backend.updateCurrentLocation(text)
                            }

                            Label {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                text: qsTr("Add location…")
                                color: Qt.rgba(root.mutedText.r, root.mutedText.g, root.mutedText.b, 0.7)
                                font.pixelSize: 12
                                visible: locationField.text.length === 0
                            }
                        }
                    }

                    // Tags flow (existing tags + quick add).
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: backend.currentTags
                            delegate: Rectangle {
                                required property string modelData
                                implicitWidth: tagRowItem.implicitWidth + 12
                                height: 24
                                radius: Math.min(12, Math.max(4, theme.radius))
                                color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.14)

                                RowLayout {
                                    id: tagRowItem
                                    anchors.centerIn: parent
                                    spacing: 4

                                    Label {
                                        text: "#" + modelData
                                        font.pixelSize: 11
                                        color: theme.accent
                                    }

                                    Label {
                                        text: "×"
                                        font.pixelSize: 12
                                        color: root.mutedText

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: backend.removeTagFromCurrent(modelData)
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            width: 96
                            height: 24
                            radius: Math.min(12, Math.max(4, theme.radius))
                            color: tagInput.activeFocus ? root.surfaceAlt : "transparent"
                            border.color: tagInput.activeFocus ? theme.accent : root.borderSubtle

                            TextInput {
                                id: tagInput
                                objectName: "tagInput"
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                verticalAlignment: Text.AlignVCenter
                                color: theme.foreground
                                font.pixelSize: 11
                                clip: true
                                onAccepted: {
                                    if (text.trim() !== "") {
                                        backend.addTagToCurrent(text.trim())
                                        text = ""
                                    }
                                }

                                Label {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    text: qsTr("+ tag")
                                    color: root.mutedText
                                    font.pixelSize: 11
                                    visible: tagInput.text.length === 0
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    Layout.bottomMargin: 16
                    color: root.borderSubtle
                }

                // Scrollable Markdown writing area.
                ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                    TextArea {
                        id: editor
                        objectName: "editor"
                        width: parent.width
                        wrapMode: TextEdit.Wrap
                        color: theme.foreground
                        selectionColor: theme.colors.selection
                        selectedTextColor: theme.foreground
                        font.pixelSize: 16
                        leftPadding: 0
                        rightPadding: 8
                        topPadding: 0
                        bottomPadding: 48
                        background: null
                        placeholderText: qsTr("Write about your day…")
                        placeholderTextColor: Qt.rgba(root.mutedText.r, root.mutedText.g, root.mutedText.b, 0.55)

                        onTextChanged: {
                            if (!root.syncingEditorText)
                                backend.updateCurrentBody(backend.extractRawText(editor.textDocument))
                        }
                    }
                }

                // Quiet bottom word count / status footer.
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 6
                    Layout.bottomMargin: 10
                    spacing: 12

                    Label {
                        objectName: "wordCountLabel"
                        text: qsTr("%Ln words", "", backend.currentWordCount)
                        font.pixelSize: 11
                        color: root.mutedText
                    }

                    Item { Layout.fillWidth: true }

                    Label {
                        visible: backend.syncError !== ""
                        text: backend.syncError
                        font.pixelSize: 11
                        color: theme.colors.red
                        elide: Text.ElideRight
                        Layout.maximumWidth: 320
                    }

                    Label {
                        visible: backend.syncError === ""
                        text: backend.saveState === "saving" ? qsTr("Saving…")
                            : backend.saveState === "saved" ? qsTr("Saved")
                            : ""
                        font.pixelSize: 11
                        color: root.mutedText
                    }
                }
            }
        }
    }
}
