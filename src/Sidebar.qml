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

    readonly property real onePx: 1.0 / Math.max(1.0, Screen.devicePixelRatio)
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

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Top action row: "Home" and "New entry" pills with matching 11px Lucide icons beside each label.
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.topMargin: 14
            Layout.bottomMargin: 8
            spacing: 6

            Rectangle {
                objectName: "homeNavButton"
                Layout.preferredWidth: homeNavRow.implicitWidth + 22
                Layout.preferredHeight: newEntryLabel.implicitHeight + 14
                radius: Math.min(6, theme.radius)
                color: backend.homeOpen
                    ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.12 : 0.11)
                    : (homeNavHover.hovered
                        ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.10 : 0.09)
                        : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.06 : 0.05))
                Behavior on color { ColorAnimation { duration: 100 } }

                HoverHandler { id: homeNavHover }

                RowLayout {
                    id: homeNavRow
                    anchors.centerIn: parent
                    spacing: 6

                    ToolButton {
                        Layout.preferredWidth: 11
                        Layout.preferredHeight: 11
                        padding: 0
                        topInset: 0
                        bottomInset: 0
                        leftInset: 0
                        rightInset: 0
                        enabled: false
                        display: AbstractButton.IconOnly
                        background: null
                        icon.source: "qrc:/icons/home.svg"
                        icon.width: 11
                        icon.height: 11
                        icon.color: (backend.homeOpen || homeNavHover.hovered) ? theme.foreground : root.mutedText
                    }

                    Label {
                        id: homeNavLabel
                        text: qsTr("Home")
                        font.family: theme.monoFont
                        font.pixelSize: theme.textSize
                        font.weight: backend.homeOpen ? Font.Medium : Font.Normal
                        color: (backend.homeOpen || homeNavHover.hovered) ? theme.foreground : root.mutedText
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: backend.openHome()
                }
            }

            Rectangle {
                objectName: "newEntryButton"
                Layout.fillWidth: true
                Layout.preferredHeight: newEntryLabel.implicitHeight + 14
                radius: Math.min(6, theme.radius)
                color: newEntryHover.hovered
                    ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.11 : 0.10)
                    : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.06 : 0.05)

                Behavior on color { ColorAnimation { duration: 100 } }

                HoverHandler { id: newEntryHover }

                RowLayout {
                    anchors.centerIn: parent
                    spacing: 6

                    ToolButton {
                        Layout.preferredWidth: 11
                        Layout.preferredHeight: 11
                        padding: 0
                        topInset: 0
                        bottomInset: 0
                        leftInset: 0
                        rightInset: 0
                        enabled: false
                        display: AbstractButton.IconOnly
                        background: null
                        icon.source: "qrc:/icons/plus.svg"
                        icon.width: 11
                        icon.height: 11
                        icon.color: newEntryHover.hovered ? theme.foreground : root.mutedText
                    }

                    Label {
                        id: newEntryLabel
                        text: qsTr("New entry")
                        font.family: theme.monoFont
                        font.pixelSize: theme.textSize
                        color: theme.foreground
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: backend.newEntry()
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
                boundsBehavior: Flickable.StopAtBounds
                spacing: 2
                model: backend.entries

                WheelScroll {
                    flickable: entryList
                    stepHeight: 42
                }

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
                        color: theme.accent
                        elide: Text.ElideRight
                    }
                }

                delegate: Rectangle {
                    id: rowItem
                    required property var modelData
                    readonly property bool isCurrent: !backend.homeOpen && modelData.id === backend.selectedEntryId

                    width: ListView.view.width
                    height: rowCol.implicitHeight + 12
                    radius: Math.min(6, theme.radius)
                    color: rowItem.isCurrent
                        ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.08 : 0.07)
                        : (rowHover.hovered ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.04) : "transparent")
                    Behavior on color { ColorAnimation { duration: 90 } }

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

        // Bottom-left quiet Lucide icon strip: tight cluster with standardized IconButton.
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.bottomMargin: 10
            Layout.preferredHeight: 24
            spacing: 2

            IconButton {
                objectName: "settingsButton"
                iconSource: "qrc:/icons/settings.svg"
                idleColor: root.mutedText
                hoverColor: theme.foreground
                tip: qsTr("Settings")
                onClicked: root.settingsRequested(0)
            }

            IconButton {
                id: cloudBtn
                objectName: "cloudSyncButton"
                enabled: !backend.syncing
                iconSource: backend.syncing ? "qrc:/icons/cloud-sync.svg"
                    : !backend.syncConfigured ? "qrc:/icons/cloud-off.svg"
                    : backend.syncState === "synced" ? "qrc:/icons/cloud-check.svg"
                    : "qrc:/icons/cloud.svg"
                idleColor: backend.syncing ? theme.accent
                    : backend.syncState === "error" ? theme.colors.red
                    : root.mutedText
                hoverColor: backend.syncState === "error" ? theme.colors.red : theme.foreground
                tip: backend.syncing ? qsTr("Syncing…")
                    : backend.syncState === "error" ? (backend.syncError !== "" ? backend.syncError : qsTr("Sync error"))
                    : !backend.gitSyncConfigured && backend.isCustomVaultPath ? qsTr("Synced folder active")
                    : backend.syncState === "synced" ? qsTr("Synced — click to sync now")
                    : backend.syncConfigured ? qsTr("Sync now")
                    : qsTr("Sync not configured")
                onClicked: backend.gitSyncConfigured ? backend.syncNow() : root.settingsRequested(1)

                SequentialAnimation on opacity {
                    running: backend.syncing
                    loops: Animation.Infinite
                    NumberAnimation { from: 1.0; to: 0.35; duration: 650; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 0.35; to: 1.0; duration: 650; easing.type: Easing.InOutSine }
                    onRunningChanged: if (!running) cloudBtn.opacity = 1.0
                }
            }

            IconButton {
                visible: backend.encrypted
                iconSource: "qrc:/icons/lock.svg"
                idleColor: root.mutedText
                hoverColor: theme.foreground
                tip: qsTr("Lock vault")
                onClicked: backend.lockVault()
            }

            Item { Layout.fillWidth: true }
        }
    }

    // Right-click context menu matching Omaday's standardized popup style.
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
            border.width: root.onePx
            border.pixelAligned: false
            radius: Math.min(6, theme.radius)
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
                Behavior on color { ColorAnimation { duration: 90 } }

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
