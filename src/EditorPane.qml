import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Omawrite-style distraction-free canvas: pure writing space with quiet
// date, location, tags, and word count tucked into the bottom corners.
Item {
    id: root

    required property color borderSubtle
    required property color mutedText
    required property color faintText

    property bool syncingEditorText: false
    property bool editingDate: false
    property bool confirmingDelete: false

    function loadCurrentEntryIntoEditor() {
        syncingEditorText = true
        editor.text = backend.hasSelectedEntry ? backend.currentBody : ""
        locationField.text = backend.hasSelectedEntry ? backend.currentLocation : ""
        dateInput.text = backend.currentDateText
        timeInput.text = backend.currentTimeText
        editingDate = false
        confirmingDelete = false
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
        editor.forceActiveFocus()
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Centered pure writing canvas — nothing above it.
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ScrollView {
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width - 64, 680)
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                TextArea {
                    id: editor
                    objectName: "editor"
                    width: parent.width
                    wrapMode: TextEdit.Wrap
                    color: theme.foreground
                    selectionColor: theme.colors.selection
                    selectedTextColor: theme.foreground
                    font.family: theme.monoFont
                    font.pixelSize: 15
                    leftPadding: 0
                    rightPadding: 8
                    topPadding: 52
                    bottomPadding: 56
                    background: null

                    Label {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.topMargin: editor.topPadding
                        text: qsTr("# Start writing")
                        color: root.faintText
                        font: editor.font
                        visible: editor.length === 0
                    }

                    onTextChanged: {
                        if (!root.syncingEditorText)
                            backend.updateCurrentBody(backend.extractRawText(editor.textDocument))
                    }
                }
            }
        }

        // Whisper-quiet bottom corner bar:
        // Left: sidebar toggle · date/time · location · tags (hover expands × in place)
        // Right: inline delete confirm (Ctrl+Shift+D) or word count
        RowLayout {
            id: footerBar
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            Layout.bottomMargin: 10
            Layout.preferredHeight: 24
            spacing: 12

            // Minimal sidebar toggle.
            Label {
                objectName: "toggleSidebarButton"
                text: backend.sidebarVisible ? "◧" : "☰"
                font.family: theme.monoFont
                font.pixelSize: 13
                color: toggleHover.hovered ? theme.foreground : root.faintText
                HoverHandler { id: toggleHover }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: backend.sidebarVisible = !backend.sidebarVisible
                }
            }

            // Date & time (click to edit inline, no box).
            Label {
                visible: backend.hasSelectedEntry && !root.editingDate
                text: {
                    void translator.language
                    var d = backend.currentCreated
                    if (!d || isNaN(d.getTime()))
                        return ""
                    return d.toLocaleDateString(Qt.locale(), Locale.ShortFormat) + " " + Qt.formatTime(d, "HH:mm")
                }
                font.family: theme.monoFont
                font.pixelSize: 11
                color: dateHover.hovered ? theme.foreground : root.faintText

                HoverHandler { id: dateHover }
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
                visible: backend.hasSelectedEntry && root.editingDate
                spacing: 6

                TextInput {
                    id: dateInput
                    Layout.preferredWidth: 78
                    color: theme.foreground
                    font.family: theme.monoFont
                    font.pixelSize: 11
                    onAccepted: {
                        if (backend.updateCurrentDateTime(dateInput.text, timeInput.text))
                            root.editingDate = false
                    }
                    Keys.onEscapePressed: root.editingDate = false
                }

                TextInput {
                    id: timeInput
                    Layout.preferredWidth: 42
                    color: theme.foreground
                    font.family: theme.monoFont
                    font.pixelSize: 11
                    onAccepted: {
                        if (backend.updateCurrentDateTime(dateInput.text, timeInput.text))
                            root.editingDate = false
                    }
                    Keys.onEscapePressed: root.editingDate = false
                }

                Label {
                    text: qsTr("ok")
                    font.family: theme.monoFont
                    font.pixelSize: 11
                    color: theme.foreground
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (backend.updateCurrentDateTime(dateInput.text, timeInput.text))
                                root.editingDate = false
                        }
                    }
                }
            }

            // Borderless inline location text.
            TextInput {
                id: locationField
                objectName: "locationField"
                visible: backend.hasSelectedEntry
                Layout.preferredWidth: Math.max(66, Math.min(160, contentWidth + 8))
                color: activeFocus ? theme.foreground : root.mutedText
                selectionColor: theme.colors.selection
                selectedTextColor: theme.foreground
                font.family: theme.monoFont
                font.pixelSize: 11
                clip: true
                onTextChanged: {
                    if (!root.syncingEditorText)
                        backend.updateCurrentLocation(text)
                }
                Keys.onReturnPressed: editor.forceActiveFocus()
                Keys.onEscapePressed: editor.forceActiveFocus()

                Label {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    text: qsTr("location")
                    color: root.faintText
                    font.family: theme.monoFont
                    font.pixelSize: 11
                    visible: locationField.text.length === 0
                }
            }

            // Plain inline tags: hovering expands smoothly to the right to reveal × in place.
            RowLayout {
                visible: backend.hasSelectedEntry
                spacing: 8

                Repeater {
                    model: backend.currentTags
                    delegate: Item {
                        id: tagChip
                        required property string modelData

                        implicitWidth: tagText.implicitWidth + removeSlot.width
                        implicitHeight: footerBar.height

                        HoverHandler { id: tagHover }

                        Label {
                            id: tagText
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            text: "#" + tagChip.modelData
                            font.family: theme.monoFont
                            font.pixelSize: 11
                            color: tagHover.hovered ? theme.foreground : root.mutedText
                        }

                        Item {
                            id: removeSlot
                            anchors.left: tagText.right
                            anchors.verticalCenter: parent.verticalCenter
                            height: parent.height
                            width: tagHover.hovered ? removeMark.implicitWidth + 6 : 0
                            opacity: tagHover.hovered ? 1 : 0
                            clip: true

                            Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 100 } }

                            Label {
                                id: removeMark
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: "×"
                                font.family: theme.monoFont
                                font.pixelSize: 12
                                color: removeMouse.containsMouse ? theme.colors.red : root.mutedText
                            }

                            MouseArea {
                                id: removeMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: backend.removeTagFromCurrent(tagChip.modelData)
                            }
                        }
                    }
                }

                TextInput {
                    id: tagInput
                    objectName: "tagInput"
                    Layout.preferredWidth: Math.max(46, Math.min(110, contentWidth + 8))
                    color: theme.foreground
                    font.family: theme.monoFont
                    font.pixelSize: 11
                    clip: true
                    onAccepted: {
                        if (text.trim() !== "") {
                            backend.addTagToCurrent(text.trim())
                            text = ""
                        }
                    }
                    Keys.onEscapePressed: {
                        text = ""
                        editor.forceActiveFocus()
                    }

                    Label {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        text: qsTr("#tag")
                        color: root.faintText
                        font.family: theme.monoFont
                        font.pixelSize: 11
                        visible: tagInput.text.length === 0
                    }
                }
            }

            Item { Layout.fillWidth: true }

            // Sync error (only if an error occurred).
            Label {
                visible: backend.syncError !== "" && !root.confirmingDelete
                text: backend.syncError
                font.family: theme.monoFont
                font.pixelSize: 11
                color: theme.colors.red
                elide: Text.ElideRight
                Layout.maximumWidth: 260
            }

            // Quiet inline delete confirmation (triggered by Ctrl+Shift+D, never a modal).
            RowLayout {
                visible: root.confirmingDelete && backend.hasSelectedEntry
                spacing: 10

                Label {
                    text: qsTr("delete entry?")
                    font.family: theme.monoFont
                    font.pixelSize: 11
                    color: root.mutedText
                }

                Label {
                    text: qsTr("yes")
                    font.family: theme.monoFont
                    font.pixelSize: 11
                    color: confirmYesHover.hovered ? theme.colors.red : theme.foreground
                    HoverHandler { id: confirmYesHover }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.confirmingDelete = false
                            backend.deleteCurrentEntry()
                        }
                    }
                }

                Label {
                    text: qsTr("cancel")
                    font.family: theme.monoFont
                    font.pixelSize: 11
                    color: confirmNoHover.hovered ? theme.foreground : root.faintText
                    HoverHandler { id: confirmNoHover }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.confirmingDelete = false
                    }
                }
            }

            // Word count in the bottom-right corner, like Omawrite.
            Label {
                objectName: "wordCountLabel"
                visible: !root.confirmingDelete
                text: qsTr("%Ln Words", "", backend.currentWordCount)
                font.family: theme.monoFont
                font.pixelSize: 11
                color: root.faintText
            }
        }
    }
}
