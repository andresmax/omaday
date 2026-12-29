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
    property bool settingsOpen: false
    readonly property color surfaceAlt: theme.light
        ? Qt.darker(theme.background, 1.03)
        : Qt.lighter(theme.background, 1.14)
    readonly property color borderSubtle: Qt.rgba(
        theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.08 : 0.06)
    readonly property color mutedText: Qt.rgba(
        theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.48 : 0.44)
    readonly property color faintText: Qt.rgba(
        theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.34 : 0.28)

    onClosing: backend.flushPendingSave()

    // Editor-safe shortcuts (never claim bare typing keys).
    Shortcut { sequence: "Ctrl+N"; enabled: !backend.locked && !win.settingsOpen; onActivated: backend.newEntry() }
    Shortcut {
        sequence: "Ctrl+F"
        enabled: !backend.locked && !win.settingsOpen
        onActivated: {
            backend.sidebarVisible = true
            sidebar.focusSearch()
        }
    }
    Shortcut {
        sequence: "Ctrl+\\"
        enabled: !backend.locked && !win.settingsOpen
        onActivated: backend.sidebarVisible = !backend.sidebarVisible
    }
    Shortcut { sequence: "Alt+Up"; enabled: !backend.locked && !win.settingsOpen; onActivated: backend.selectRelative(-1) }
    Shortcut { sequence: "Alt+Down"; enabled: !backend.locked && !win.settingsOpen; onActivated: backend.selectRelative(1) }
    Shortcut { sequence: "Ctrl+L"; enabled: backend.encrypted && !backend.locked; onActivated: { win.settingsOpen = false; backend.lockVault() } }
    Shortcut { sequence: "Ctrl+Shift+S"; enabled: !backend.locked; onActivated: backend.syncNow() }
    Shortcut { sequence: "Ctrl+Shift+D"; enabled: !backend.locked && !win.settingsOpen && backend.hasSelectedEntry; onActivated: deleteDialog.open() }
    Shortcut { sequence: "Ctrl+,"; enabled: !backend.locked; onActivated: win.settingsOpen = !win.settingsOpen }
    Shortcut { sequence: "Escape"; enabled: win.settingsOpen && !helpOverlay.opened; onActivated: win.settingsOpen = false }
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

            // Non-intrusive error bar shown only when something needs attention.
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: errorRow.implicitHeight + 14
                visible: backend.errorMessage !== ""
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
                        font.pixelSize: 12
                        wrapMode: Text.Wrap
                    }

                    Label {
                        text: "×"
                        color: theme.colors.red
                        font.pixelSize: 15
                        padding: 4
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: backend.clearError()
                        }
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

                        Sidebar {
                            id: sidebar
                            objectName: "sidebar"
                            visible: backend.sidebarVisible
                            Layout.preferredWidth: 236
                            Layout.fillHeight: true
                            borderSubtle: win.borderSubtle
                            mutedText: win.mutedText
                            faintText: win.faintText
                            onSettingsRequested: win.settingsOpen = true
                        }

                        Rectangle {
                            visible: backend.sidebarVisible
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            color: win.borderSubtle
                        }

                        EditorPane {
                            id: editorPane
                            objectName: "editorPane"
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            borderSubtle: win.borderSubtle
                            mutedText: win.mutedText
                            faintText: win.faintText
                            onDeleteRequested: deleteDialog.open()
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

    Dialog {
        id: deleteDialog
        objectName: "deleteDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        title: qsTr("Delete entry?")
        Material.roundedScale: theme.radius
        background: Rectangle {
            color: theme.background
            border.color: win.borderSubtle
            radius: theme.radius
        }

        ColumnLayout {
            implicitWidth: 320
            spacing: 12
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                text: qsTr("This removes the entry from your journal. If sync is enabled, the deletion will also sync.")
                wrapMode: Text.Wrap
                color: win.mutedText
                font.pixelSize: 13
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Item { Layout.fillWidth: true }

                Button {
                    text: qsTr("Cancel")
                    flat: true
                    Material.roundedScale: theme.radius
                    onClicked: deleteDialog.reject()
                }

                Button {
                    id: confirmDeleteBtn
                    text: qsTr("Delete")
                    Material.roundedScale: theme.radius
                    Material.background: theme.colors.red
                    onClicked: {
                        deleteDialog.accept()
                        backend.deleteCurrentEntry()
                    }
                    contentItem: Label {
                        text: confirmDeleteBtn.text
                        font: confirmDeleteBtn.font
                        color: "white"
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }
    }
}
