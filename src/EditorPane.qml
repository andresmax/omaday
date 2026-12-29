import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Omawrite / max.notes distraction-free canvas: pure monospace writing space
// following Omarchy's live font base-size, with quiet date (calendar picker),
// tags, and word count tucked into the bottom corners.
Item {
    id: root

    required property color surfaceAlt
    required property color borderSubtle
    required property color mutedText
    required property color faintText

    property bool syncingEditorText: false
    property bool confirmingDelete: false

    function loadCurrentEntryIntoEditor() {
        syncingEditorText = true
        editor.text = backend.hasSelectedEntry ? backend.currentBody : ""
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

        // Centered pure writing canvas aligned with the sidebar top baseline.
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ScrollView {
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width - 44, 680)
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
                    font.pixelSize: theme.textSize
                    leftPadding: 0
                    rightPadding: 8
                    topPadding: 20
                    bottomPadding: 48
                    background: null

                    Label {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.topMargin: editor.topPadding
                        text: qsTr("# Start writing")
                        color: root.mutedText
                        font: editor.font
                        visible: editor.length === 0
                    }

                    onTextChanged: {
                        if (!root.syncingEditorText)
                            backend.updateCurrentBody(backend.extractRawText(editor.textDocument))
                    }
                    Keys.onEscapePressed: editor.focus = false
                }
            }
        }

        // Whisper-quiet bottom corner bar matching max.notes' footer baseline.
        RowLayout {
            id: footerBar
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            Layout.bottomMargin: 12
            Layout.preferredHeight: 22
            spacing: 12

            // Minimal Lucide sidebar toggle.
            ToolButton {
                objectName: "toggleSidebarButton"
                Layout.preferredWidth: 22
                Layout.preferredHeight: 22
                padding: 0
                topInset: 0
                bottomInset: 0
                leftInset: 0
                rightInset: 0
                focusPolicy: Qt.NoFocus
                display: AbstractButton.IconOnly
                background: null
                icon.source: "qrc:/icons/panel-left.svg"
                icon.width: 14
                icon.height: 14
                icon.color: hovered ? theme.foreground : root.mutedText
                onClicked: backend.sidebarVisible = !backend.sidebarVisible

                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }

            // Date only — clicking opens the calendar popover right above it.
            Label {
                id: dateLabel
                objectName: "dateLabel"
                visible: backend.hasSelectedEntry
                text: {
                    void translator.language
                    var d = backend.currentCreated
                    if (!d || isNaN(d.getTime()))
                        return ""
                    return d.toLocaleDateString(Qt.locale(), "MMM d, yyyy")
                }
                font.family: theme.monoFont
                font.pixelSize: theme.captionSize
                color: (dateHover.hovered || calendarPopup.opened) ? theme.foreground : root.mutedText

                HoverHandler { id: dateHover }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (calendarPopup.opened)
                            calendarPopup.close()
                        else
                            calendarPopup.openForDate(backend.currentCreated)
                    }
                }

                CalendarPopup {
                    id: calendarPopup
                    objectName: "calendarPopup"
                    x: 0
                    y: -implicitHeight - 8
                    surfaceAlt: root.surfaceAlt
                    borderSubtle: root.borderSubtle
                    mutedText: root.mutedText
                    faintText: root.faintText
                    selectedDate: backend.currentCreated
                    onDatePicked: function(year, month, day) {
                        backend.updateCurrentDate(year, month, day)
                    }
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
                            font.pixelSize: theme.captionSize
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
                                font.pixelSize: theme.captionSize + 1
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
                    font.pixelSize: theme.captionSize
                    clip: true
                    onTextChanged: {
                        if (text.indexOf(",") !== -1) {
                            const parts = text.split(",")
                            const trailing = parts.pop()
                            const toAdd = parts.join(",")
                            if (toAdd.trim() !== "")
                                backend.addTagToCurrent(toAdd)
                            text = trailing.trim()
                        }
                    }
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
                        font.pixelSize: theme.captionSize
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
                font.pixelSize: theme.captionSize
                color: theme.colors.red
                elide: Text.ElideRight
                Layout.maximumWidth: 260
            }

            // Quiet inline delete confirmation (triggered by Ctrl+Shift+D).
            RowLayout {
                visible: root.confirmingDelete && backend.hasSelectedEntry
                spacing: 10

                Label {
                    text: qsTr("delete entry?")
                    font.family: theme.monoFont
                    font.pixelSize: theme.captionSize
                    color: root.mutedText
                }

                Label {
                    text: qsTr("yes")
                    font.family: theme.monoFont
                    font.pixelSize: theme.captionSize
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
                    font.pixelSize: theme.captionSize
                    color: confirmNoHover.hovered ? theme.foreground : root.faintText
                    HoverHandler { id: confirmNoHover }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.confirmingDelete = false
                    }
                }
            }

            // Word count in the bottom-right corner.
            Label {
                objectName: "wordCountLabel"
                visible: !root.confirmingDelete
                text: qsTr("%Ln Words", "", backend.currentWordCount)
                font.family: theme.monoFont
                font.pixelSize: theme.captionSize
                color: root.mutedText
            }
        }
    }
}
