import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 1040
    height: 720
    minimumWidth: 640
    minimumHeight: 440
    visible: true
    title: "Omaday"
    color: theme.background

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property real onePx: 1.0 / Math.max(1.0, Screen.devicePixelRatio)
    property bool settingsOpen: false
    property string pendingDeleteId: ""
    readonly property int sidebarDefaultWidth: 236
    readonly property int sidebarWideWidth: 295 // +25%
    readonly property int targetSidebarWidth: backend.sidebarWide ? sidebarWideWidth : sidebarDefaultWidth

    function askDeleteEntry(entryId) {
        if (!entryId)
            return
        pendingDeleteId = entryId
        deleteConfirmPopup.open()
    }
    readonly property color surfaceAlt: theme.light
        ? Qt.darker(theme.background, 1.03)
        : Qt.lighter(theme.background, 1.12)
    readonly property color borderSubtle: Qt.rgba(
        theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.12)
    readonly property color mutedText: theme.light
        ? Qt.lighter(theme.foreground, 1.55)
        : Qt.darker(theme.foreground, 1.55)
    readonly property color faintText: Qt.rgba(
        theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.42 : 0.40)

    onClosing: backend.flushPendingSave()

    // Editor-safe shortcuts (never claim bare typing keys).
    Shortcut { sequence: "Ctrl+N"; enabled: !backend.locked && !win.settingsOpen; onActivated: backend.newEntry() }
    Shortcut {
        sequence: "Ctrl+\\"
        enabled: !backend.locked && !win.settingsOpen
        onActivated: backend.sidebarVisible = !backend.sidebarVisible
    }
    Shortcut {
        sequence: "Ctrl+H"
        enabled: !backend.locked
        onActivated: {
            win.settingsOpen = false
            backend.openHome()
        }
    }
    Shortcut { sequence: "Alt+Up"; enabled: !backend.locked && !win.settingsOpen; onActivated: backend.selectRelative(-1) }
    Shortcut { sequence: "Alt+Down"; enabled: !backend.locked && !win.settingsOpen; onActivated: backend.selectRelative(1) }
    Shortcut { sequence: "Ctrl+L"; enabled: backend.encrypted && !backend.locked; onActivated: { win.settingsOpen = false; backend.lockVault() } }
    Shortcut {
        sequence: "Ctrl+Shift+S"
        enabled: !backend.locked
        onActivated: {
            if (backend.gitSyncConfigured) {
                backend.syncNow()
            } else {
                settingsView.activeSection = 1
                win.settingsOpen = true
            }
        }
    }
    Shortcut { sequence: "Ctrl+Shift+D"; enabled: !backend.locked && !win.settingsOpen && !backend.homeOpen && backend.hasSelectedEntry; onActivated: win.askDeleteEntry(backend.selectedEntryId) }
    Shortcut { sequence: "Ctrl+,"; enabled: !backend.locked; onActivated: win.settingsOpen = !win.settingsOpen }
    Shortcut {
        sequence: "Escape"
        enabled: win.settingsOpen && !helpOverlay.opened && !deleteConfirmPopup.opened
        onActivated: win.settingsOpen = false
    }
    Shortcut { sequence: "F1"; onActivated: helpOverlay.opened ? helpOverlay.close() : helpOverlay.open() }
    Shortcut { sequence: "Ctrl+?"; onActivated: helpOverlay.opened ? helpOverlay.close() : helpOverlay.open() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: { backend.flushPendingSave(); Qt.quit() } }
    Shortcut { sequence: "Ctrl+W"; onActivated: { backend.flushPendingSave(); Qt.quit() } }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // Non-intrusive error bar shown only when something needs attention (LockView shows its own shake + red border).
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: errorRow.implicitHeight + 14
                visible: backend.errorMessage !== "" && !backend.locked
                color: Qt.rgba(theme.colors.red.r, theme.colors.red.g, theme.colors.red.b, 0.14)

                RowLayout {
                    id: errorRow
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 12
                    spacing: 12

                    Label {
                        Layout.fillWidth: true
                        text: backend.errorMessage
                        color: theme.colors.red
                        font.family: theme.monoFont
                        font.pixelSize: theme.textSize
                        wrapMode: Text.Wrap
                    }

                    IconButton {
                        iconSource: "qrc:/icons/x.svg"
                        idleColor: theme.colors.red
                        hoverColor: theme.colors.red
                        onClicked: backend.clearError()
                    }
                }
            }

            StackLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: backend.locked ? 0 : (win.settingsOpen ? 2 : 1)

                Item {
                    LockView {
                        anchors.fill: parent
                        surfaceAlt: win.surfaceAlt
                        borderSubtle: win.borderSubtle
                        mutedText: win.mutedText
                        faintText: win.faintText
                    }
                }

                Item {
                    RowLayout {
                        anchors.fill: parent
                        spacing: 0

                        // Smoothly animated collapsible & 2-step resizable sidebar (236px default, 295px +25%).
                        Item {
                            Layout.preferredWidth: backend.sidebarVisible ? win.targetSidebarWidth : 0
                            Layout.fillHeight: true
                            clip: true

                            Behavior on Layout.preferredWidth {
                                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                            }

                            Sidebar {
                                id: sidebar
                                objectName: "sidebar"
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                anchors.right: parent.right
                                width: win.targetSidebarWidth
                                opacity: backend.sidebarVisible ? 1.0 : 0.0
                                surfaceAlt: win.surfaceAlt
                                borderSubtle: win.borderSubtle
                                mutedText: win.mutedText
                                faintText: win.faintText

                                Behavior on width {
                                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                                }

                                Behavior on opacity {
                                    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                                }

                                onSettingsRequested: function(section) {
                                    settingsView.activeSection = section
                                    win.settingsOpen = true
                                }
                                onDeleteEntryRequested: function(entryId) {
                                    win.askDeleteEntry(entryId)
                                }
                            }
                        }

                        // Hairline divider with 2-step snap resize (drag or double-click between 236px and +25%).
                        Rectangle {
                            id: sidebarDivider
                            objectName: "sidebarDivider"
                            z: 5
                            Layout.preferredWidth: backend.sidebarVisible ? 1 : 0
                            Layout.fillHeight: true
                            color: (dividerDrag.containsMouse || dividerDrag.pressed) ? win.mutedText : win.borderSubtle
                            opacity: backend.sidebarVisible ? 1.0 : 0.0
                            Behavior on opacity { NumberAnimation { duration: 140 } }
                            Behavior on color { ColorAnimation { duration: 100 } }

                            MouseArea {
                                id: dividerDrag
                                objectName: "sidebarResizeHandle"
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 9
                                enabled: backend.sidebarVisible
                                hoverEnabled: true
                                cursorShape: Qt.SizeHorCursor

                                property real pressGlobalX: 0

                                onPressed: function(mouse) {
                                    pressGlobalX = mapToItem(win.contentItem, mouse.x, 0).x
                                }
                                onPositionChanged: function(mouse) {
                                    if (!pressed)
                                        return
                                    const curX = mapToItem(win.contentItem, mouse.x, 0).x
                                    const delta = (curX - pressGlobalX) * (win.rightToLeft ? -1 : 1)
                                    if (!backend.sidebarWide && delta >= 14) {
                                        backend.sidebarWide = true
                                        pressGlobalX = curX
                                    } else if (backend.sidebarWide && delta <= -14) {
                                        backend.sidebarWide = false
                                        pressGlobalX = curX
                                    }
                                }
                                onDoubleClicked: backend.sidebarWide = !backend.sidebarWide
                            }
                        }

                        StackLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            currentIndex: backend.homeOpen ? 0 : 1

                            HomeView {
                                id: homeView
                                objectName: "homeView"
                                surfaceAlt: win.surfaceAlt
                                borderSubtle: win.borderSubtle
                                mutedText: win.mutedText
                                faintText: win.faintText
                            }

                            EditorPane {
                                id: editorPane
                                objectName: "editorPane"
                                surfaceAlt: win.surfaceAlt
                                borderSubtle: win.borderSubtle
                                mutedText: win.mutedText
                                faintText: win.faintText
                            }
                        }
                    }
                }

                Item {
                    SettingsView {
                        id: settingsView
                        objectName: "settingsView"
                        anchors.fill: parent
                        surfaceAlt: win.surfaceAlt
                        borderSubtle: win.borderSubtle
                        mutedText: win.mutedText
                        faintText: win.faintText
                        onCloseRequested: win.settingsOpen = false
                    }
                }
            }
        }
    }

    ShortcutsOverlay {
        id: helpOverlay
        objectName: "help"
        rightToLeft: win.rightToLeft
        borderSubtle: win.borderSubtle
        mutedText: win.mutedText
    }

    // Minimal monospace delete confirmation modal matching Omaday's visual language.
    Popup {
        id: deleteConfirmPopup
        objectName: "deleteConfirmPopup"
        anchors.centerIn: Overlay.overlay
        width: 340
        modal: true
        focus: true
        padding: 20
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        onOpened: deleteConfirmContent.forceActiveFocus()

        function confirmDeletion() {
            const id = win.pendingDeleteId
            win.pendingDeleteId = ""
            deleteConfirmPopup.close()
            if (id !== "")
                backend.deleteEntry(id)
        }

        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, theme.light ? 0.22 : 0.48)
        }

        background: Rectangle {
            color: theme.background
            border.color: win.borderSubtle
            border.width: win.onePx
            border.pixelAligned: false
            radius: Math.min(6, theme.radius)
        }

        Column {
            id: deleteConfirmContent
            width: parent.width
            spacing: 12
            focus: true
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            Keys.onReturnPressed: deleteConfirmPopup.confirmDeletion()
            Keys.onEnterPressed: deleteConfirmPopup.confirmDeletion()

            Label {
                width: parent.width
                text: qsTr("Delete entry?")
                font.family: theme.monoFont
                font.pixelSize: theme.titleSize
                font.weight: Font.Medium
                color: theme.foreground
            }

            Label {
                width: parent.width
                text: qsTr("This removes the entry from your journal. If sync is enabled, the deletion will also sync.")
                font.family: theme.monoFont
                font.pixelSize: theme.textSize
                color: win.mutedText
                wrapMode: Text.Wrap
            }

            RowLayout {
                width: parent.width
                spacing: 8

                Item { Layout.fillWidth: true }

                Rectangle {
                    implicitWidth: cancelLbl.implicitWidth + 20
                    implicitHeight: 30
                    radius: Math.min(4, theme.radius)
                    color: cancelHover.hovered
                        ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.09)
                        : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.03)
                    border.width: win.onePx
                    border.pixelAligned: false
                    border.color: cancelHover.hovered ? win.mutedText : win.borderSubtle
                    Behavior on color { ColorAnimation { duration: 100 } }
                    Behavior on border.color { ColorAnimation { duration: 100 } }

                    HoverHandler { id: cancelHover }
                    Label {
                        id: cancelLbl
                        anchors.centerIn: parent
                        text: qsTr("Cancel")
                        font.family: theme.monoFont
                        font.pixelSize: theme.textSize
                        color: theme.foreground
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            win.pendingDeleteId = ""
                            deleteConfirmPopup.close()
                        }
                    }
                }

                Rectangle {
                    implicitWidth: deleteLbl.implicitWidth + 20
                    implicitHeight: 30
                    radius: Math.min(4, theme.radius)
                    color: delBtnHover.hovered
                        ? Qt.rgba(theme.colors.red.r, theme.colors.red.g, theme.colors.red.b, 0.22)
                        : Qt.rgba(theme.colors.red.r, theme.colors.red.g, theme.colors.red.b, 0.12)
                    border.width: win.onePx
                    border.pixelAligned: false
                    border.color: Qt.rgba(theme.colors.red.r, theme.colors.red.g, theme.colors.red.b, 0.5)
                    Behavior on color { ColorAnimation { duration: 100 } }

                    HoverHandler { id: delBtnHover }
                    Label {
                        id: deleteLbl
                        anchors.centerIn: parent
                        text: qsTr("Delete")
                        font.family: theme.monoFont
                        font.pixelSize: theme.textSize
                        color: theme.colors.red
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: deleteConfirmPopup.confirmDeletion()
                    }
                }
            }
        }
    }
}
