import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Quiet, borderless typographic sidebar matching Omawrite's minimalism.
Item {
    id: root

    required property color borderSubtle
    required property color mutedText
    required property color faintText

    signal settingsRequested()

    property string menuEntryId: ""

    function openEntryMenu(entryId, anchorItem, mx, my) {
        menuEntryId = entryId
        var pt = anchorItem.mapToItem(root, mx, my)
        entryMenu.x = Math.max(4, Math.min(pt.x, root.width - entryMenu.implicitWidth - 4))
        entryMenu.y = Math.max(4, Math.min(pt.y, root.height - entryMenu.implicitHeight - 4))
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

        // Bottom-left quiet strip aligned with the editor's bottom bar.
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 18
            Layout.rightMargin: 14
            Layout.bottomMargin: 10
            Layout.preferredHeight: 24
            spacing: 12

            RowLayout {
                spacing: 5
                HoverHandler { id: syncHover }

                Rectangle {
                    Layout.preferredWidth: 5
                    Layout.preferredHeight: 5
                    radius: 3
                    color: backend.syncing ? theme.accent
                         : backend.syncState === "error" ? theme.colors.red
                         : backend.syncState === "synced" ? theme.colors.green
                         : root.faintText
                }

                Label {
                    text: backend.syncing ? qsTr("syncing")
                        : backend.syncConfigured ? qsTr("sync")
                        : qsTr("cloud")
                    font.family: theme.monoFont
                    font.pixelSize: 11
                    color: syncHover.hovered ? theme.foreground : root.faintText

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: backend.syncConfigured ? backend.syncNow() : root.settingsRequested()
                    }
                }
            }

            Label {
                visible: backend.encrypted
                text: qsTr("lock")
                font.family: theme.monoFont
                font.pixelSize: 11
                color: lockHover.hovered ? theme.foreground : root.faintText
                HoverHandler { id: lockHover }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: backend.lockVault()
                }
            }

            Label {
                objectName: "settingsButton"
                text: qsTr("settings")
                font.family: theme.monoFont
                font.pixelSize: 11
                color: settingsHover.hovered ? theme.foreground : root.faintText
                HoverHandler { id: settingsHover }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.settingsRequested()
                }
            }

            Item { Layout.fillWidth: true }

            Label {
                visible: backend.streak > 0
                text: qsTr("%Ln d", "", backend.streak)
                font.family: theme.monoFont
                font.pixelSize: 11
                color: root.faintText
            }
        }
    }

    // Right-click context menu on sidebar entries (matching max.notes).
    Popup {
        id: entryMenu
        objectName: "entryContextMenu"
        focus: true
        padding: 4
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle {
            color: theme.background
            border.color: root.borderSubtle
            radius: Math.min(4, theme.radius)
        }

        ColumnLayout {
            implicitWidth: 120
            spacing: 2

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                radius: Math.min(3, theme.radius)
                color: delMenuHover.hovered
                    ? Qt.rgba(theme.colors.red.r, theme.colors.red.g, theme.colors.red.b, 0.14)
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
                        var id = root.menuEntryId
                        entryMenu.close()
                        if (id !== "")
                            backend.deleteEntry(id)
                    }
                }
            }
        }
    }
}
