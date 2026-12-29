import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Sidebar styled to match max.notes: live Omarchy font scale, subtle + New entry
// control, crisp typographic list with accent selection marker, and tooltip-bordered
// right-click context menu.
Item {
    id: root

    required property color surfaceAlt
    required property color borderSubtle
    required property color mutedText
    required property color faintText

    signal settingsRequested(int section)
    signal deleteEntryRequested(string entryId)

    readonly property color rowIdleText: theme.light
        ? Qt.lighter(theme.foreground, 1.18)
        : Qt.darker(theme.foreground, 1.15)

    property string menuEntryId: ""

    function openEntryMenu(entryId, anchorItem, mx, my) {
        menuEntryId = entryId
        const pt = anchorItem.mapToItem(root, mx, my)
        entryMenu.x = Math.max(6, Math.min(pt.x, root.width - entryMenu.width - 6))
        entryMenu.y = Math.max(6, Math.min(pt.y, root.height - entryMenu.height - 6))
        entryMenu.open()
    }

    function focusSearch() {
        searchInput.forceActiveFocus()
        searchInput.selectAll()
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Subtle "+ New entry" bar matching max.notes' "+ New note".
        Rectangle {
            objectName: "newEntryButton"
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.topMargin: 14
            Layout.bottomMargin: 8
            Layout.preferredHeight: newEntryLabel.implicitHeight + 14
            radius: Math.min(6, theme.radius)
            color: newEntryHover.hovered
                ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.12)
                : Qt.rgba(root.mutedText.r, root.mutedText.g, root.mutedText.b, 0.14)
            border.width: newEntryHover.hovered ? 1 : 0
            border.color: theme.accent

            HoverHandler { id: newEntryHover }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 8

                ToolButton {
                    Layout.preferredWidth: 14
                    Layout.preferredHeight: 14
                    padding: 0
                    topInset: 0
                    bottomInset: 0
                    leftInset: 0
                    rightInset: 0
                    enabled: false
                    display: AbstractButton.IconOnly
                    background: null
                    icon.source: "qrc:/icons/plus.svg"
                    icon.width: 13
                    icon.height: 13
                    icon.color: newEntryHover.hovered ? theme.accent : root.mutedText
                }

                Label {
                    id: newEntryLabel
                    Layout.fillWidth: true
                    text: qsTr("New entry")
                    font.family: theme.monoFont
                    font.pixelSize: theme.textSize
                    color: theme.foreground
                    elide: Text.ElideRight
                }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: backend.newEntry()
            }
        }

        // Search bar with subtle background, Lucide icon, and "/" shortcut badge.
        Rectangle {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.bottomMargin: 8
            Layout.preferredHeight: newEntryLabel.implicitHeight + 14
            radius: Math.min(6, theme.radius)
            color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.04 : 0.03)
            border.width: 1
            border.color: searchInput.activeFocus ? root.mutedText : root.borderSubtle

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 7
                spacing: 8

                ToolButton {
                    Layout.preferredWidth: 14
                    Layout.preferredHeight: 14
                    padding: 0
                    topInset: 0
                    bottomInset: 0
                    leftInset: 0
                    rightInset: 0
                    enabled: false
                    display: AbstractButton.IconOnly
                    background: null
                    icon.source: "qrc:/icons/search.svg"
                    icon.width: 13
                    icon.height: 13
                    icon.color: searchInput.activeFocus ? theme.foreground : root.mutedText
                }

                TextInput {
                    id: searchInput
                    objectName: "searchInput"
                    Layout.fillWidth: true
                    color: theme.foreground
                    selectionColor: theme.colors.selection
                    selectedTextColor: theme.foreground
                    font.family: theme.monoFont
                    font.pixelSize: theme.textSize
                    clip: true
                    text: backend.searchQuery
                    onTextChanged: backend.searchQuery = text
                    Keys.onEscapePressed: {
                        if (text.length > 0)
                            backend.searchQuery = ""
                        focus = false
                    }

                    Label {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        text: qsTr("Search…")
                        color: root.faintText
                        font.family: theme.monoFont
                        font.pixelSize: theme.textSize
                        visible: searchInput.text.length === 0
                    }
                }

                Rectangle {
                    visible: searchInput.text.length === 0 && !searchInput.activeFocus
                    Layout.preferredWidth: 18
                    Layout.preferredHeight: 18
                    radius: Math.min(4, Math.max(2, theme.radius))
                    color: "transparent"
                    border.width: 1
                    border.color: root.borderSubtle

                    Label {
                        anchors.centerIn: parent
                        text: "/"
                        font.family: theme.monoFont
                        font.pixelSize: theme.captionSize
                        color: root.faintText
                    }
                }

                Label {
                    visible: searchInput.text.length > 0
                    text: "×"
                    color: clearHover.hovered ? theme.foreground : root.mutedText
                    font.family: theme.monoFont
                    font.pixelSize: theme.textSize + 1
                    leftPadding: 4
                    rightPadding: 2
                    HoverHandler { id: clearHover }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: backend.searchQuery = ""
                    }
                }
            }
        }

        // Plain inline tag filters (only visible when tags exist).
        Flickable {
            visible: backend.allTags.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: 14
            Layout.rightMargin: 14
            Layout.bottomMargin: 8
            Layout.preferredHeight: 18
            contentWidth: tagRow.implicitWidth
            contentHeight: height
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Row {
                id: tagRow
                spacing: 10

                Repeater {
                    model: backend.allTags
                    delegate: Label {
                        required property string modelData
                        readonly property bool selected: backend.activeTag.toLowerCase() === modelData.toLowerCase()
                        text: "#" + modelData
                        font.family: theme.monoFont
                        font.pixelSize: theme.captionSize
                        color: selected ? theme.accent
                             : tagHover.hovered ? theme.foreground : root.faintText

                        HoverHandler { id: tagHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: backend.activeTag = selected ? "" : modelData
                        }
                    }
                }
            }
        }

        // Entry list grouped by month — compact rhythm matching max.notes.
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ListView {
                id: entryList
                objectName: "entryList"
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                anchors.topMargin: 2
                anchors.bottomMargin: 4
                clip: true
                spacing: 2
                model: backend.entries

                section.property: "monthLabel"
                section.criteria: ViewSection.FullString
                section.delegate: Item {
                    required property string section
                    width: ListView.view.width
                    height: 24

                    Label {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: section.toLowerCase()
                        font.family: theme.monoFont
                        font.pixelSize: theme.captionSize
                        color: root.faintText
                        elide: Text.ElideRight
                    }
                }

                delegate: Rectangle {
                    id: rowItem
                    required property var modelData
                    readonly property bool isCurrent: modelData.id === backend.selectedEntryId

                    width: ListView.view.width
                    height: rowCol.implicitHeight + 12
                    radius: Math.min(6, theme.radius)
                    color: rowItem.isCurrent
                        ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.07 : 0.06)
                        : (rowHover.hovered ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.04) : "transparent")
                    border.width: rowItem.isCurrent ? 1 : 0
                    border.color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.16)

                    HoverHandler { id: rowHover }

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: function(mouse) {
                            if (mouse.button === Qt.RightButton)
                                root.openEntryMenu(rowItem.modelData.id, rowItem, mouse.x, mouse.y)
                            else
                                backend.selectEntry(rowItem.modelData.id)
                        }
                    }

                    ColumnLayout {
                        id: rowCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 2

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Label {
                                text: rowItem.modelData.dayNumber
                                font.family: theme.monoFont
                                font.pixelSize: theme.captionSize
                                color: rowItem.isCurrent ? root.mutedText : root.faintText
                            }

                            Label {
                                Layout.fillWidth: true
                                text: rowItem.modelData.title !== "" ? rowItem.modelData.title : qsTr("Untitled")
                                font.family: theme.monoFont
                                font.pixelSize: theme.textSize
                                font.weight: rowItem.isCurrent ? Font.Medium : Font.Normal
                                color: rowItem.isCurrent ? theme.foreground
                                     : rowHover.hovered ? theme.foreground : root.rowIdleText
                                elide: Text.ElideRight
                            }
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.leftMargin: 20
                            visible: rowItem.modelData.preview !== ""
                            text: rowItem.modelData.preview
                            font.family: theme.monoFont
                            font.pixelSize: theme.captionSize
                            color: root.faintText
                            elide: Text.ElideRight
                        }
                    }
                }
            }

            // Quiet empty filter hint.
            Label {
                anchors.centerIn: parent
                visible: backend.filteredEntryCount === 0 && backend.totalEntryCount > 0
                text: qsTr("No matches")
                color: root.faintText
                font.family: theme.monoFont
                font.pixelSize: theme.captionSize
            }
        }

        // Bottom-left quiet Lucide icon strip: tight cluster with subtle hover pills.
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.bottomMargin: 10
            Layout.preferredHeight: 24
            spacing: 2

            ToolButton {
                id: settingsBtn
                objectName: "settingsButton"
                Layout.preferredWidth: 24
                Layout.preferredHeight: 24
                padding: 0
                topInset: 0
                bottomInset: 0
                leftInset: 0
                rightInset: 0
                focusPolicy: Qt.NoFocus
                display: AbstractButton.IconOnly
                background: Rectangle {
                    radius: Math.min(4, Math.max(3, theme.radius))
                    color: settingsBtn.hovered
                        ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.09)
                        : "transparent"
                    Behavior on color { ColorAnimation { duration: 100 } }
                }
                icon.source: "qrc:/icons/settings.svg"
                icon.width: 14
                icon.height: 14
                icon.color: hovered ? theme.foreground : root.mutedText
                onClicked: root.settingsRequested(0)

                HoverHandler { cursorShape: Qt.PointingHandCursor }

                ToolTip.visible: hovered
                ToolTip.delay: 500
                ToolTip.text: qsTr("Settings")
            }

            ToolButton {
                id: cloudBtn
                objectName: "cloudSyncButton"
                Layout.preferredWidth: 24
                Layout.preferredHeight: 24
                padding: 0
                topInset: 0
                bottomInset: 0
                leftInset: 0
                rightInset: 0
                focusPolicy: Qt.NoFocus
                display: AbstractButton.IconOnly
                enabled: !backend.syncing
                background: Rectangle {
                    radius: Math.min(4, Math.max(3, theme.radius))
                    color: cloudBtn.hovered
                        ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.09)
                        : "transparent"
                    Behavior on color { ColorAnimation { duration: 100 } }
                }
                icon.source: backend.syncing ? "qrc:/icons/cloud-sync.svg"
                    : !backend.syncConfigured ? "qrc:/icons/cloud-off.svg"
                    : backend.syncState === "synced" ? "qrc:/icons/cloud-check.svg"
                    : "qrc:/icons/cloud.svg"
                icon.width: 14
                icon.height: 14
                icon.color: backend.syncing ? theme.accent
                    : backend.syncState === "error" ? theme.colors.red
                    : hovered ? theme.foreground
                    : root.mutedText
                onClicked: backend.syncConfigured ? backend.syncNow() : root.settingsRequested(1)

                HoverHandler { cursorShape: Qt.PointingHandCursor }

                SequentialAnimation on opacity {
                    running: backend.syncing
                    loops: Animation.Infinite
                    NumberAnimation { from: 1.0; to: 0.35; duration: 650; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 0.35; to: 1.0; duration: 650; easing.type: Easing.InOutSine }
                    onRunningChanged: if (!running) cloudBtn.opacity = 1.0
                }

                ToolTip.visible: hovered
                ToolTip.delay: 500
                ToolTip.text: backend.syncing ? qsTr("Syncing…")
                    : backend.syncState === "error" ? (backend.syncError !== "" ? backend.syncError : qsTr("Sync error"))
                    : backend.syncState === "synced" ? qsTr("Synced — click to sync now")
                    : backend.syncConfigured ? qsTr("Sync now")
                    : qsTr("Cloud sync not configured")
            }

            ToolButton {
                id: lockBtn
                visible: backend.encrypted
                Layout.preferredWidth: 24
                Layout.preferredHeight: 24
                padding: 0
                topInset: 0
                bottomInset: 0
                leftInset: 0
                rightInset: 0
                focusPolicy: Qt.NoFocus
                display: AbstractButton.IconOnly
                background: Rectangle {
                    radius: Math.min(4, Math.max(3, theme.radius))
                    color: lockBtn.hovered
                        ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.09)
                        : "transparent"
                    Behavior on color { ColorAnimation { duration: 100 } }
                }
                icon.source: "qrc:/icons/lock.svg"
                icon.width: 14
                icon.height: 14
                icon.color: hovered ? theme.foreground : root.mutedText
                onClicked: backend.lockVault()

                HoverHandler { cursorShape: Qt.PointingHandCursor }

                ToolTip.visible: hovered
                ToolTip.delay: 500
                ToolTip.text: qsTr("Lock vault")
            }

            Item { Layout.fillWidth: true }
        }
    }

    // Right-click context menu matching max.notes' tooltip-bordered popup.
    Popup {
        id: entryMenu
        objectName: "entryContextMenu"
        width: 152
        focus: true
        padding: 4
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle {
            color: theme.background
            border.color: root.borderSubtle
            border.width: 1
            radius: Math.min(6, Math.max(4, theme.radius))
        }

        Column {
            width: parent.width
            spacing: 2

            Rectangle {
                width: parent.width
                height: 28
                radius: Math.min(4, theme.radius)
                color: delMenuHover.hovered
                    ? Qt.rgba(theme.colors.red.r, theme.colors.red.g, theme.colors.red.b, 0.16)
                    : "transparent"

                HoverHandler { id: delMenuHover }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 8

                    ToolButton {
                        Layout.preferredWidth: 14
                        Layout.preferredHeight: 14
                        padding: 0
                        topInset: 0
                        bottomInset: 0
                        leftInset: 0
                        rightInset: 0
                        enabled: false
                        display: AbstractButton.IconOnly
                        background: null
                        icon.source: "qrc:/icons/trash.svg"
                        icon.width: 13
                        icon.height: 13
                        icon.color: delMenuHover.hovered ? theme.colors.red : root.mutedText
                    }

                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Delete entry")
                        font.family: theme.monoFont
                        font.pixelSize: theme.textSize
                        color: delMenuHover.hovered ? theme.colors.red : theme.foreground
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const id = root.menuEntryId
                        entryMenu.close()
                        if (id !== "")
                            root.deleteEntryRequested(id)
                    }
                }
            }
        }
    }
}
