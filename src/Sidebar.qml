import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

Rectangle {
    id: root
    color: surfaceAlt

    required property color surfaceAlt
    required property color borderSubtle
    required property color mutedText

    signal settingsRequested()

    function focusSearch() {
        searchInput.forceActiveFocus()
        searchInput.selectAll()
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Header: title, streak pill, and New Entry button.
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 12
            Layout.topMargin: 14
            Layout.bottomMargin: 10
            spacing: 8

            Label {
                text: "Omaday"
                font.pixelSize: 16
                font.weight: Font.DemiBold
                color: theme.foreground
            }

            Rectangle {
                visible: backend.streak > 0
                implicitWidth: streakLabel.implicitWidth + 12
                implicitHeight: 20
                radius: Math.min(10, Math.max(4, theme.radius))
                color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.16)

                Label {
                    id: streakLabel
                    anchors.centerIn: parent
                    text: qsTr("%Ln d", "", backend.streak)
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: theme.accent
                }
            }

            Item { Layout.fillWidth: true }

            Button {
                id: newEntryBtn
                objectName: "newEntryButton"
                text: qsTr("New")
                highlighted: true
                Material.roundedScale: theme.radius
                implicitHeight: 30
                leftPadding: 12
                rightPadding: 12
                topPadding: 0
                bottomPadding: 0
                focusPolicy: Qt.NoFocus
                onClicked: backend.newEntry()

                contentItem: Label {
                    text: newEntryBtn.text
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: theme.accentForeground
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }

        // Search input.
        Rectangle {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.bottomMargin: 8
            Layout.preferredHeight: 34
            radius: Math.min(6, theme.radius)
            color: theme.background
            border.color: searchInput.activeFocus ? theme.accent : root.borderSubtle
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 6
                spacing: 6

                TextInput {
                    id: searchInput
                    objectName: "searchInput"
                    Layout.fillWidth: true
                    color: theme.foreground
                    selectionColor: theme.colors.selection
                    selectedTextColor: theme.foreground
                    font.pixelSize: 13
                    clip: true
                    text: backend.searchQuery
                    onTextChanged: backend.searchQuery = text

                    Label {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        text: qsTr("Search entries…")
                        color: root.mutedText
                        font.pixelSize: 13
                        visible: searchInput.text.length === 0
                    }
                }

                Label {
                    visible: searchInput.text.length > 0
                    text: "×"
                    color: root.mutedText
                    font.pixelSize: 16
                    padding: 4

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: backend.searchQuery = ""
                    }
                }
            }
        }

        // Tag filter row (shown when tags exist).
        Flickable {
            visible: backend.allTags.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.bottomMargin: 8
            Layout.preferredHeight: 28
            contentWidth: tagRow.implicitWidth
            contentHeight: height
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Row {
                id: tagRow
                spacing: 6

                Rectangle {
                    implicitWidth: allTagLabel.implicitWidth + 14
                    height: 24
                    radius: Math.min(12, Math.max(4, theme.radius))
                    color: backend.activeTag === "" ? theme.accent : "transparent"
                    border.color: backend.activeTag === "" ? theme.accent : root.borderSubtle

                    Label {
                        id: allTagLabel
                        anchors.centerIn: parent
                        text: qsTr("All")
                        font.pixelSize: 11
                        font.weight: backend.activeTag === "" ? Font.DemiBold : Font.Normal
                        color: backend.activeTag === "" ? theme.accentForeground : root.mutedText
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: backend.activeTag = ""
                    }
                }

                Repeater {
                    model: backend.allTags
                    delegate: Rectangle {
                        required property string modelData
                        readonly property bool selected: backend.activeTag.toLowerCase() === modelData.toLowerCase()
                        implicitWidth: chipLabel.implicitWidth + 14
                        height: 24
                        radius: Math.min(12, Math.max(4, theme.radius))
                        color: selected ? theme.accent : "transparent"
                        border.color: selected ? theme.accent : root.borderSubtle

                        Label {
                            id: chipLabel
                            anchors.centerIn: parent
                            text: "#" + modelData
                            font.pixelSize: 11
                            font.weight: selected ? Font.DemiBold : Font.Normal
                            color: selected ? theme.accentForeground : root.mutedText
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: backend.activeTag = selected ? "" : modelData
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: root.borderSubtle
        }

        // Chronological entry list grouped by month.
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ListView {
                id: entryList
                objectName: "entryList"
                anchors.fill: parent
                anchors.margins: 8
                clip: true
                spacing: 4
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
                        text: section.toUpperCase()
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.8
                        color: root.mutedText
                        elide: Text.ElideRight
                    }
                }

                delegate: Rectangle {
                    id: rowCard
                    required property var modelData
                    readonly property bool isCurrent: modelData.id === backend.selectedEntryId

                    width: ListView.view.width
                    height: rowContent.implicitHeight + 16
                    radius: Math.min(6, theme.radius)
                    color: isCurrent
                        ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, theme.light ? 0.14 : 0.16)
                        : (rowHover.hovered ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.05) : "transparent")

                    HoverHandler { id: rowHover }

                    RowLayout {
                        id: rowContent
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 10

                        // Compact Day / Weekday block.
                        ColumnLayout {
                            Layout.preferredWidth: 32
                            Layout.alignment: Qt.AlignTop
                            spacing: 0

                            Label {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.dayNumber
                                font.pixelSize: 16
                                font.weight: Font.DemiBold
                                color: rowCard.isCurrent ? theme.accent : theme.foreground
                            }

                            Label {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.weekday
                                font.pixelSize: 10
                                color: root.mutedText
                            }
                        }

                        // Entry title, snippet, and quiet metadata.
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Label {
                                Layout.fillWidth: true
                                text: modelData.title !== "" ? modelData.title : qsTr("Untitled")
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                color: modelData.title !== "" ? theme.foreground : root.mutedText
                                elide: Text.ElideRight
                            }

                            Label {
                                Layout.fillWidth: true
                                visible: modelData.preview !== ""
                                text: modelData.preview
                                font.pixelSize: 11
                                color: root.mutedText
                                elide: Text.ElideRight
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                visible: modelData.location !== "" || modelData.tags.length > 0

                                Label {
                                    visible: modelData.location !== ""
                                    text: modelData.location
                                    font.pixelSize: 10
                                    color: root.mutedText
                                    elide: Text.ElideRight
                                    Layout.maximumWidth: 110
                                }

                                Label {
                                    visible: modelData.tags.length > 0
                                    text: modelData.tags.slice(0, 2).map(function(t) { return "#" + t }).join(" ")
                                    font.pixelSize: 10
                                    color: theme.accent
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: backend.selectEntry(modelData.id)
                    }
                }
            }

            // Empty list message.
            ColumnLayout {
                anchors.centerIn: parent
                width: parent.width - 32
                visible: backend.filteredEntryCount === 0
                spacing: 6

                Label {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: backend.totalEntryCount === 0
                        ? qsTr("No entries yet")
                        : qsTr("No matching entries")
                    color: root.mutedText
                    font.pixelSize: 13
                }

                Label {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    visible: backend.totalEntryCount === 0
                    text: qsTr("Press Ctrl+N to start writing")
                    color: root.mutedText
                    font.pixelSize: 11
                    wrapMode: Text.Wrap
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: root.borderSubtle
        }

        // Bottom utility footer: Sync, Lock, Settings.
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 10
            Layout.rightMargin: 10
            Layout.topMargin: 6
            Layout.bottomMargin: 6
            spacing: 4

            Button {
                id: syncBtn
                flat: true
                Material.roundedScale: theme.radius
                implicitHeight: 28
                topInset: 0
                bottomInset: 0
                leftPadding: 8
                rightPadding: 8
                focusPolicy: Qt.NoFocus
                enabled: !backend.syncing
                onClicked: backend.syncConfigured ? backend.syncNow() : root.settingsRequested()

                contentItem: RowLayout {
                    spacing: 6
                    Rectangle {
                        Layout.preferredWidth: 7
                        Layout.preferredHeight: 7
                        radius: 4
                        color: backend.syncing ? theme.accent
                             : backend.syncState === "error" ? theme.colors.red
                             : backend.syncState === "synced" ? theme.colors.green
                             : backend.syncConfigured ? root.mutedText
                             : Qt.rgba(root.mutedText.r, root.mutedText.g, root.mutedText.b, 0.4)
                    }
                    Label {
                        text: backend.syncing ? qsTr("Syncing…")
                            : backend.syncConfigured ? qsTr("Sync")
                            : qsTr("Cloud")
                        font.pixelSize: 12
                        color: syncBtn.hovered ? theme.foreground : root.mutedText
                    }
                }
            }

            Item { Layout.fillWidth: true }

            Button {
                id: lockBtn
                visible: backend.encrypted
                flat: true
                Material.roundedScale: theme.radius
                implicitHeight: 28
                topInset: 0
                bottomInset: 0
                leftPadding: 8
                rightPadding: 8
                focusPolicy: Qt.NoFocus
                text: qsTr("Lock")
                onClicked: backend.lockVault()
                contentItem: Label {
                    text: lockBtn.text
                    font.pixelSize: 12
                    color: lockBtn.hovered ? theme.foreground : root.mutedText
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }

            Button {
                id: settingsBtn
                objectName: "settingsButton"
                flat: true
                Material.roundedScale: theme.radius
                implicitHeight: 28
                topInset: 0
                bottomInset: 0
                leftPadding: 8
                rightPadding: 8
                focusPolicy: Qt.NoFocus
                text: qsTr("Settings")
                onClicked: root.settingsRequested()
                contentItem: Label {
                    text: settingsBtn.text
                    font.pixelSize: 12
                    color: settingsBtn.hovered ? theme.foreground : root.mutedText
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }
    }
}
