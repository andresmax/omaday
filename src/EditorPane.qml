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

    signal deleteRequested()

    property bool syncingEditorText: false
    property bool editingDate: false

    function loadCurrentEntryIntoEditor() {
        syncingEditorText = true
        editor.text = backend.hasSelectedEntry ? backend.currentBody : ""
        locationField.text = backend.hasSelectedEntry ? backend.currentLocation : ""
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
        // Left: sidebar toggle · date/time · location · tags
        // Right: delete (on hover) · word count
        RowLayout {
            id: footerBar
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            Layout.bottomMargin: 10
            Layout.preferredHeight: 24
            spacing: 12

            HoverHandler { id: footerHover }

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

            // Plain inline tags (click any #tag to remove, type in borderless #tag input to add).
            RowLayout {
                visible: backend.hasSelectedEntry
                spacing: 8

                Repeater {
                    model: backend.currentTags
                    delegate: Label {
                        required property string modelData
                        text: "#" + modelData
                        font.family: theme.monoFont
                        font.pixelSize: 11
                        color: tagItemHover.hovered ? theme.colors.red : root.mutedText
                        HoverHandler { id: tagItemHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: backend.removeTagFromCurrent(modelData)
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
                visible: backend.syncError !== ""
                text: backend.syncError
                font.family: theme.monoFont
                font.pixelSize: 11
                color: theme.colors.red
                elide: Text.ElideRight
                Layout.maximumWidth: 260
            }

            // Quiet delete action (fades in only when hovering the bottom bar).
            Label {
                objectName: "deleteEntryButton"
                visible: backend.hasSelectedEntry && footerHover.hovered
                text: qsTr("delete")
                font.family: theme.monoFont
                font.pixelSize: 11
                color: delHover.hovered ? theme.colors.red : root.faintText
                HoverHandler { id: delHover }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.deleteRequested()
                }
            }

            // Word count in the bottom-right corner, like Omawrite.
            Label {
                objectName: "wordCountLabel"
                text: qsTr("%Ln Words", "", backend.currentWordCount)
                font.family: theme.monoFont
                font.pixelSize: 11
                color: root.faintText
            }
        }
    }
}
