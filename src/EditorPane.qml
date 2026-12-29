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

    function loadCurrentEntryIntoEditor() {
        syncingEditorText = true
        editor.text = backend.hasSelectedEntry ? backend.currentBody : ""
        syncingEditorText = false
    }

    Connections {
        target: backend
        function onSelectionChanged() {
            root.loadCurrentEntryIntoEditor()
        }
        function onFocusEditorRequested() {
            editor.cursorPosition = editor.length
            editor.forceActiveFocus()
        }
    }

    Component.onCompleted: {
        backend.attachHighlighter(editor.textDocument)
        loadCurrentEntryIntoEditor()
        if (!backend.locked && !backend.homeOpen)
            editor.forceActiveFocus()
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Centered pure writing canvas aligned with the sidebar top baseline.
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            WheelScroll {
                flickable: editorScroll.contentItem
                stepHeight: 28
            }

            ScrollView {
                id: editorScroll
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width - 44, 680)
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                Component.onCompleted: {
                    if (contentItem && contentItem.boundsBehavior !== undefined)
                        contentItem.boundsBehavior = Flickable.StopAtBounds
                }

                TextArea {
                    id: editor
                    objectName: "editor"
                    width: parent.width
                    wrapMode: TextEdit.Wrap
                    color: theme.foreground
                    selectionColor: theme.colors.selection
                    selectedTextColor: theme.foreground
                    font.family: theme.monoFont
                    font.pixelSize: theme.textSize + 2
                    leftPadding: 0
                    rightPadding: 8
                    topPadding: 56
                    bottomPadding: 56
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
            Layout.leftMargin: 14
            Layout.rightMargin: 16
            Layout.bottomMargin: 10
            Layout.preferredHeight: 24
            spacing: 10

            // Minimal Lucide sidebar toggle using standardized IconButton.
            IconButton {
                objectName: "toggleSidebarButton"
                iconSource: "qrc:/icons/panel-left.svg"
                idleColor: root.mutedText
                hoverColor: theme.foreground
                tip: qsTr("Toggle sidebar")
                onClicked: backend.sidebarVisible = !backend.sidebarVisible
            }

            // Date only — subtle hover pill, clicking opens the calendar popover right above it.
            Rectangle {
                id: dateBtn
                visible: backend.hasSelectedEntry
                Layout.preferredWidth: dateLabel.implicitWidth + 12
                Layout.preferredHeight: 24
                radius: Math.min(4, theme.radius)
                color: (dateHover.hovered || calendarPopup.opened)
                    ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.09)
                    : "transparent"
                Behavior on color { ColorAnimation { duration: 100 } }

                Label {
                    id: dateLabel
                    objectName: "dateLabel"
                    anchors.centerIn: parent
                    text: {
                        void translator.language
                        const d = backend.currentCreated
                        if (!d || isNaN(d.getTime()))
                            return ""
                        return d.toLocaleDateString(Qt.locale(), "MMM d, yyyy")
                    }
                    font.family: theme.monoFont
                    font.pixelSize: theme.captionSize
                    color: (dateHover.hovered || calendarPopup.opened) ? theme.foreground : root.mutedText
                }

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
                visible: backend.syncError !== ""
                text: backend.syncError
                font.family: theme.monoFont
                font.pixelSize: theme.captionSize
                color: theme.colors.red
                elide: Text.ElideRight
                Layout.maximumWidth: 260
            }

            // Word count in the bottom-right corner.
            Label {
                objectName: "wordCountLabel"
                text: qsTr("%Ln Words", "", backend.currentWordCount)
                font.family: theme.monoFont
                font.pixelSize: theme.captionSize
                color: root.mutedText
            }
        }
    }
}
