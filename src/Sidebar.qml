import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQuick.Shapes

// Quiet, borderless typographic sidebar matching Omawrite's minimalism.
Item {
    id: root

    required property color surfaceAlt
    required property color borderSubtle
    required property color mutedText
    required property color faintText

    signal settingsRequested(int section)

    property string menuEntryId: ""

    function openEntryMenu(entryId, anchorItem, mx, my) {
        menuEntryId = entryId
        const pt = anchorItem.mapToItem(root, mx, my)
        entryMenu.x = Math.max(4, Math.min(pt.x, root.width - entryMenu.width - 4))
        entryMenu.y = Math.max(4, Math.min(pt.y, root.height - entryMenu.height - 4))
        entryMenu.open()
    }

    function focusSearch() {
        searchInput.forceActiveFocus()
        searchInput.selectAll()
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Borderless search line + quiet "+" new entry action.
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 18
            Layout.rightMargin: 14
            Layout.topMargin: 18
            Layout.bottomMargin: 10
            spacing: 8

            TextInput {
                id: searchInput
                objectName: "searchInput"
                Layout.fillWidth: true
                color: theme.foreground
                selectionColor: theme.colors.selection
                selectedTextColor: theme.foreground
                font.family: theme.monoFont
                font.pixelSize: 12
                clip: true
                text: backend.searchQuery
                onTextChanged: backend.searchQuery = text

                Label {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    text: qsTr("Search…")
                    color: root.faintText
                    font.family: theme.monoFont
                    font.pixelSize: 12
                    visible: searchInput.text.length === 0
                }
            }

            Label {
                visible: searchInput.text.length > 0
                text: "×"
                color: clearHover.hovered ? theme.foreground : root.mutedText
                font.family: theme.monoFont
                font.pixelSize: 13
                padding: 2
                HoverHandler { id: clearHover }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: backend.searchQuery = ""
                }
            }

            Label {
                objectName: "newEntryButton"
                text: "+"
                color: newHover.hovered ? theme.foreground : root.mutedText
                font.family: theme.monoFont
                font.pixelSize: 16
                leftPadding: 4
                rightPadding: 4
                HoverHandler { id: newHover }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: backend.newEntry()
                }
            }
        }

        // Plain inline tag filters (only visible when tags exist).
        Flickable {
            visible: backend.allTags.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: 18
            Layout.rightMargin: 16
            Layout.bottomMargin: 10
            Layout.preferredHeight: 20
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
                        font.pixelSize: 11
                        color: selected ? theme.foreground
                             : tagHover.hovered ? root.mutedText : root.faintText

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

        // Clean typographic entry list grouped by month — no boxes or cards.
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ListView {
                id: entryList
                objectName: "entryList"
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                anchors.topMargin: 4
                anchors.bottomMargin: 4
                clip: true
                spacing: 2
                model: backend.entries

                section.property: "monthLabel"
                section.criteria: ViewSection.FullString
                section.delegate: Item {
                    required property string section
                    width: ListView.view.width
                    height: 28

                    Label {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: section.toLowerCase()
                        font.family: theme.monoFont
                        font.pixelSize: 10
                        color: root.faintText
                        elide: Text.ElideRight
                    }
                }

                delegate: Item {
                    id: rowItem
                    required property var modelData
                    readonly property bool isCurrent: modelData.id === backend.selectedEntryId

                    width: ListView.view.width
                    height: rowCol.implicitHeight + 14

                    HoverHandler { id: rowHover }

                    // Subtle 2px vertical accent marker for the selected entry.
                    Rectangle {
                        visible: rowItem.isCurrent
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: 2
                        height: rowCol.implicitHeight
                        color: theme.accent
                    }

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
                        anchors.rightMargin: 8
                        spacing: 2

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Label {
                                text: rowItem.modelData.dayNumber
                                font.family: theme.monoFont
                                font.pixelSize: 11
                                color: rowItem.isCurrent ? root.mutedText : root.faintText
                            }

                            Label {
                                Layout.fillWidth: true
                                text: rowItem.modelData.title !== "" ? rowItem.modelData.title : qsTr("Untitled")
                                font.family: theme.monoFont
                                font.pixelSize: 12
                                color: rowItem.isCurrent ? theme.foreground
                                     : rowHover.hovered ? theme.foreground : root.mutedText
                                elide: Text.ElideRight
                            }
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.leftMargin: 22
                            visible: rowItem.modelData.preview !== ""
                            text: rowItem.modelData.preview
                            font.family: theme.monoFont
                            font.pixelSize: 10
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
                font.pixelSize: 11
            }
        }

        // Bottom-left quiet icon strip: settings cog, cloud (with sync states), optional lock.
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 14
            Layout.bottomMargin: 10
            Layout.preferredHeight: 24
            spacing: 12

            // Settings cog icon.
            Item {
                objectName: "settingsButton"
                Layout.preferredWidth: 18
                Layout.preferredHeight: 18

                HoverHandler { id: settingsHover }

                Shape {
                    anchors.centerIn: parent
                    width: 16
                    height: 16
                    scale: 0.9
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: settingsHover.hovered ? theme.foreground : root.faintText
                        strokeWidth: 1.4
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin
                        PathSvg {
                            // Crisp gear cog outline: inner hub + outer toothed ring.
                            path: "M8 5.8 A2.2 2.2 0 1 0 8 10.2 A2.2 2.2 0 1 0 8 5.8 Z"
                                + " M6.9 2.2 H9.1 L9.5 3.6 A4.6 4.6 0 0 1 10.9 4.2 L12.2 3.5 L13.7 5 L12.9 6.2 A4.6 4.6 0 0 1 13.4 7.5 L14.8 7.9 V9.9 L13.4 10.3 A4.6 4.6 0 0 1 12.8 11.6 L13.5 12.9 L12 14.4 L10.8 13.6 A4.6 4.6 0 0 1 9.5 14.1 L9.1 15.5 H6.9 L6.5 14.1 A4.6 4.6 0 0 1 5.2 13.5 L3.9 14.3 L2.4 12.8 L3.2 11.6 A4.6 4.6 0 0 1 2.7 10.3 L1.3 9.9 V7.9 L2.7 7.5 A4.6 4.6 0 0 1 3.2 6.2 L2.4 5 L3.9 3.5 L5.2 4.2 A4.6 4.6 0 0 1 6.5 3.6 Z"
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.settingsRequested(0)
                }

                ToolTip.visible: settingsHover.hovered
                ToolTip.delay: 500
                ToolTip.text: qsTr("Settings")
            }

            // Cloud sync icon (states: not configured/off, idle/synced, syncing, error).
            Item {
                id: cloudBtn
                objectName: "cloudSyncButton"
                Layout.preferredWidth: 20
                Layout.preferredHeight: 18

                readonly property color iconColor: backend.syncing
                    ? theme.accent
                    : backend.syncState === "error"
                        ? theme.colors.red
                        : cloudHover.hovered
                            ? theme.foreground
                            : backend.syncState === "synced"
                                ? root.mutedText
                                : root.faintText

                HoverHandler { id: cloudHover }

                Shape {
                    id: cloudShape
                    anchors.centerIn: parent
                    width: 18
                    height: 16
                    scale: 0.92
                    preferredRendererType: Shape.CurveRenderer

                    SequentialAnimation on opacity {
                        running: backend.syncing
                        loops: Animation.Infinite
                        NumberAnimation { from: 1.0; to: 0.35; duration: 650; easing.type: Easing.InOutSine }
                        NumberAnimation { from: 0.35; to: 1.0; duration: 650; easing.type: Easing.InOutSine }
                        onRunningChanged: if (!running) cloudShape.opacity = 1.0
                    }

                    // Cloud outline.
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: cloudBtn.iconColor
                        strokeWidth: 1.4
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin
                        PathSvg {
                            path: "M5 12.5 H13.2 A2.8 2.8 0 0 0 13.6 7 A4.2 4.2 0 0 0 5.5 5.8 A3 3 0 0 0 5 12.5 Z"
                        }
                    }

                    // Diagonal slash when cloud sync is not configured.
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: backend.syncConfigured ? "transparent" : cloudBtn.iconColor
                        strokeWidth: 1.4
                        capStyle: ShapePath.RoundCap
                        PathSvg {
                            path: "M2.5 13.5 L15.5 2.5"
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: !backend.syncing
                    cursorShape: Qt.PointingHandCursor
                    onClicked: backend.syncConfigured ? backend.syncNow() : root.settingsRequested(1)
                }

                ToolTip.visible: cloudHover.hovered
                ToolTip.delay: 500
                ToolTip.text: backend.syncing ? qsTr("Syncing…")
                    : backend.syncState === "error" ? (backend.syncError !== "" ? backend.syncError : qsTr("Sync error"))
                    : backend.syncState === "synced" ? qsTr("Synced — click to sync now")
                    : backend.syncConfigured ? qsTr("Sync now")
                    : qsTr("Cloud sync not configured")
            }

            // Lock icon (only when vault encryption is enabled).
            Item {
                visible: backend.encrypted
                Layout.preferredWidth: 18
                Layout.preferredHeight: 18

                HoverHandler { id: lockHover }

                Shape {
                    anchors.centerIn: parent
                    width: 16
                    height: 16
                    scale: 0.9
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: lockHover.hovered ? theme.foreground : root.faintText
                        strokeWidth: 1.4
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin
                        PathSvg {
                            path: "M4 7.5 H12 Q12.8 7.5 12.8 8.3 V12.7 Q12.8 13.5 12 13.5 H4 Q3.2 13.5 3.2 12.7 V8.3 Q3.2 7.5 4 7.5 Z"
                                + " M5.5 7.5 V5.2 A2.5 2.5 0 0 1 10.5 5.2 V7.5"
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: backend.lockVault()
                }

                ToolTip.visible: lockHover.hovered
                ToolTip.delay: 500
                ToolTip.text: qsTr("Lock vault")
            }

            Item { Layout.fillWidth: true }
        }
    }

    // Right-click context menu on sidebar entries (matching max.notes).
    Popup {
        id: entryMenu
        objectName: "entryContextMenu"
        width: 132
        focus: true
        padding: 4
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle {
            color: root.surfaceAlt
            border.color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.16 : 0.14)
            radius: Math.min(4, theme.radius)
        }

        Column {
            width: parent.width
            spacing: 2

            Rectangle {
                width: parent.width
                height: 28
                radius: Math.min(3, theme.radius)
                color: delMenuHover.hovered
                    ? Qt.rgba(theme.colors.red.r, theme.colors.red.g, theme.colors.red.b, 0.16)
                    : "transparent"

                HoverHandler { id: delMenuHover }

                Label {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Delete")
                    font.family: theme.monoFont
                    font.pixelSize: 12
                    color: delMenuHover.hovered ? theme.colors.red : theme.foreground
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const id = root.menuEntryId
                        entryMenu.close()
                        if (id !== "")
                            backend.deleteEntry(id)
                    }
                }
            }
        }
    }
}
