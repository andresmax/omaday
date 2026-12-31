import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQuick.Templates as T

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
    property bool cursorFollowPending: false
    property string loadedEntryId: ""

    function clampContentY() {
        const maxY = Math.max(0, editorFlick.contentHeight - editorFlick.height)
        if (editorFlick.contentY > maxY)
            editorFlick.contentY = maxY
        else if (editorFlick.contentY < 0)
            editorFlick.contentY = 0
    }

    function ensureCursorVisible() {
        cursorFollowPending = false
        if (editorFlick.height <= 0)
            return
        const rect = editor.cursorRectangle
        if (!rect || rect.height <= 0)
            return
        const contentH = Math.max(editorFlick.height, editor.contentHeight + editor.topPadding + editor.bottomPadding)
        const maxY = Math.max(0, contentH - editorFlick.height)
        const topPad = Math.min(editor.topPadding, Math.floor(editorFlick.height * 0.25))
        const bottomPad = Math.min(editor.bottomPadding, Math.floor(editorFlick.height * 0.25))

        const curTop = rect.y
        const curBottom = rect.y + rect.height
        let targetY = editorFlick.contentY

        if (curTop - topPad < targetY)
            targetY = curTop - topPad
        else if (curBottom + bottomPad > targetY + editorFlick.height)
            targetY = curBottom + bottomPad - editorFlick.height

        targetY = Math.max(0, Math.min(maxY, targetY))
        if (Math.abs(targetY - editorFlick.contentY) > 0.5)
            editorFlick.contentY = targetY
    }

    function scheduleEnsureCursorVisible() {
        if (cursorFollowPending)
            return
        cursorFollowPending = true
        Qt.callLater(ensureCursorVisible)
    }

    function loadCurrentEntryIntoEditor() {
        const nextId = backend.hasSelectedEntry ? backend.selectedEntryId : ""
        const nextBody = backend.hasSelectedEntry ? backend.currentBody : ""
        const switchedEntry = nextId !== loadedEntryId
        loadedEntryId = nextId

        if (switchedEntry || backend.extractRawText(editor.textDocument) !== nextBody) {
            syncingEditorText = true
            editor.text = nextBody
            syncingEditorText = false
        }
        if (switchedEntry) {
            editorFlick.contentY = 0
            editor.cursorPosition = 0
        }
    }

    Connections {
        target: backend
        function onSelectionChanged() {
            root.loadCurrentEntryIntoEditor()
        }
        function onFocusEditorRequested() {
            Qt.callLater(function() {
                editor.cursorPosition = editor.length
                editor.forceActiveFocus()
                root.scheduleEnsureCursorVisible()
            })
        }
    }

    Component.onCompleted: {
        backend.attachHighlighter(editor.textDocument)
        loadCurrentEntryIntoEditor()
        if (!backend.locked && !backend.homeOpen) {
            Qt.callLater(function() {
                editor.cursorPosition = editor.length
                editor.forceActiveFocus()
                root.scheduleEnsureCursorVisible()
            })
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Full-width scrollable canvas with centered writing column so the
        // scrollbar stays quietly on the outer edge and typing always follows
        // the cursor with comfortable bottom breathing room.
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Flickable {
                id: editorFlick
                objectName: "editorFlick"
                anchors.fill: parent
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.VerticalFlick
                interactive: false
                contentWidth: width
                contentHeight: editor.height

                property bool scrollRevealed: false

                Timer {
                    id: scrollRevealTimer
                    interval: 900
                    onTriggered: editorFlick.scrollRevealed = false
                }

                onContentYChanged: {
                    if (contentHeight > height + 1) {
                        scrollRevealed = true
                        scrollRevealTimer.restart()
                    }
                }
                onHeightChanged: root.clampContentY()
                onContentHeightChanged: root.clampContentY()

                WheelScroll {
                    flickable: editorFlick
                    stepHeight: 28
                }

                ScrollBar.vertical: T.ScrollBar {
                    id: editorScrollBar
                    objectName: "editorScrollBar"
                    z: 10
                    width: 14
                    leftPadding: 3
                    rightPadding: 3
                    topPadding: 6
                    bottomPadding: 6
                    interactive: true
                    minimumSize: 0.08
                    policy: T.ScrollBar.AsNeeded

                    readonly property bool scrollable: editorFlick.contentHeight > editorFlick.height + 1
                    readonly property bool shown: scrollable && (pressed || hovered || active || editorFlick.scrollRevealed)

                    visible: scrollable
                    background: null

                    contentItem: Item {
                        implicitWidth: 8
                        implicitHeight: 36

                        Rectangle {
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.right: parent.right
                            width: (editorScrollBar.hovered || editorScrollBar.pressed) ? 6 : 4
                            radius: Math.min(width / 2, theme.radius)
                            color: theme.foreground
                            opacity: !editorScrollBar.shown ? 0.0
                                : editorScrollBar.pressed ? 0.55
                                : editorScrollBar.hovered ? 0.38
                                : 0.22

                            Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        }
                    }
                }

                TextArea {
                    id: editor
                    objectName: "editor"
                    readonly property real maxLineWidth: 680
                    readonly property real sidePadding: Math.max(24, Math.floor((editorFlick.width - maxLineWidth) / 2))

                    x: 0
                    y: 0
                    width: editorFlick.width
                    height: Math.max(editorFlick.height, contentHeight + topPadding + bottomPadding)
                    wrapMode: TextEdit.Wrap
                    color: theme.foreground
                    selectionColor: theme.colors.selection
                    selectedTextColor: theme.foreground
                    font.family: theme.monoFont
                    font.pixelSize: theme.textSize + 2
                    topInset: 0
                    bottomInset: 0
                    leftInset: 0
                    rightInset: 0
                    leftPadding: sidePadding
                    rightPadding: sidePadding
                    topPadding: 56
                    bottomPadding: 56
                    background: null

                    Label {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.leftMargin: editor.leftPadding
                        anchors.rightMargin: editor.rightPadding
                        anchors.topMargin: editor.topPadding
                        text: qsTr("# Start writing")
                        color: root.mutedText
                        font: editor.font
                        visible: editor.length === 0
                    }

                    onTextChanged: {
                        if (!root.syncingEditorText) {
                            backend.updateCurrentBody(backend.extractRawText(editor.textDocument))
                            if (activeFocus)
                                root.scheduleEnsureCursorVisible()
                        }
                    }

                    onCursorRectangleChanged: {
                        if (!root.syncingEditorText && activeFocus)
                            root.scheduleEnsureCursorVisible()
                    }

                    Keys.onPressed: function(event) {
                        if ((event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp)
                                && (event.modifiers === Qt.NoModifier || event.modifiers === Qt.ShiftModifier)) {
                            const step = Math.max(40, editorFlick.height - 64)
                            const dir = event.key === Qt.Key_PageDown ? 1 : -1
                            const rect = editor.cursorRectangle
                            const maxY = Math.max(0, editorFlick.contentHeight - editorFlick.height)
                            const nextScrollY = Math.max(0, Math.min(maxY, editorFlick.contentY + dir * step))
                            const targetCursorY = Math.max(
                                editor.topPadding,
                                Math.min(editor.topPadding + editor.contentHeight - 1, rect.y + dir * step))
                            const nextPos = editor.positionAt(rect.x, targetCursorY)
                            if (event.modifiers & Qt.ShiftModifier)
                                editor.moveCursorSelection(nextPos, TextEdit.SelectCharacters)
                            else
                                editor.cursorPosition = nextPos
                            editorFlick.contentY = nextScrollY
                            root.scheduleEnsureCursorVisible()
                            event.accepted = true
                        }
                    }

                    Keys.onEscapePressed: editor.focus = false
                }
            }
        }

        // Whisper-quiet bottom corner bar matching max.notes' footer baseline.
        RowLayout {
            id: footerBar
            Layout.fillWidth: true
            Layout.topMargin: 8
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
