import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Calm, Omawrite-minimal Home view: today's date, a quiet rotating prompt,
// On This Day memories (with a "this week in past years" fallback), and a
// rediscovered entry from the archive.
Item {
    id: root

    required property color surfaceAlt
    required property color borderSubtle
    required property color mutedText
    required property color faintText

    readonly property real onePx: 1.0 / Math.max(1.0, Screen.devicePixelRatio)

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        ScrollView {
            id: homeScroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

            Item {
                width: parent.width
                implicitHeight: homeCol.implicitHeight + 96

                WheelScroll {
                    flickable: homeScroll.contentItem
                    stepHeight: 32
                }

                ColumnLayout {
                    id: homeCol
                    anchors.top: parent.top
                    anchors.topMargin: 52
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width - 72, 600)
                    spacing: 24

                    // Editorial date masthead with right-aligned archive span and hairline rule.
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 18

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 16

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                Label {
                                    objectName: "homeWeekdayLabel"
                                    text: {
                                        void translator.language
                                        return backend.homeWeekdayText
                                    }
                                    font.family: theme.monoFont
                                    font.pixelSize: theme.captionSize
                                    font.weight: Font.Medium
                                    font.letterSpacing: 1.5
                                    color: theme.accent
                                }

                                Label {
                                    objectName: "homeDateHeading"
                                    Layout.fillWidth: true
                                    text: {
                                        void translator.language
                                        return backend.homeMonthDayText
                                    }
                                    font.family: theme.monoFont
                                    font.pixelSize: theme.headingSize + 8
                                    font.weight: Font.Medium
                                    color: theme.foreground
                                    wrapMode: Text.Wrap
                                }
                            }

                            ColumnLayout {
                                visible: backend.totalEntryCount > 0
                                Layout.alignment: Qt.AlignBottom
                                Layout.bottomMargin: 3
                                spacing: 2

                                Label {
                                    Layout.alignment: Qt.AlignRight
                                    text: qsTr("%Ln entries", "", backend.totalEntryCount)
                                    font.family: theme.monoFont
                                    font.pixelSize: theme.captionSize
                                    color: root.mutedText
                                }

                                Label {
                                    visible: backend.firstEntryYear > 0
                                    Layout.alignment: Qt.AlignRight
                                    text: qsTr("since %1").arg(backend.firstEntryYear)
                                    font.family: theme.monoFont
                                    font.pixelSize: theme.captionSize
                                    color: root.faintText
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.onePx
                            color: root.borderSubtle
                        }
                    }

                    // Block 1: Daily writing prompt card.
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Label {
                                Layout.fillWidth: true
                                text: qsTr("PROMPT")
                                font.family: theme.monoFont
                                font.pixelSize: theme.captionSize
                                color: root.faintText
                            }

                            IconButton {
                                objectName: "shufflePromptButton"
                                iconSource: "qrc:/icons/shuffle.svg"
                                iconSize: 13
                                idleColor: root.faintText
                                hoverColor: theme.foreground
                                tip: qsTr("Another prompt")
                                onClicked: backend.shufflePrompt()
                            }
                        }

                        Rectangle {
                            objectName: "homePromptCard"
                            Layout.fillWidth: true
                            Layout.preferredHeight: promptCol.implicitHeight + 28
                            radius: Math.min(6, theme.radius)
                            color: promptHover.hovered
                                ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.055 : 0.055)
                                : root.surfaceAlt
                            border.width: root.onePx
                            border.pixelAligned: false
                            border.color: promptHover.hovered ? root.mutedText : root.borderSubtle
                            Behavior on color { ColorAnimation { duration: 110 } }
                            Behavior on border.color { ColorAnimation { duration: 110 } }

                            HoverHandler { id: promptHover }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: backend.startEntryFromPrompt()
                            }

                            ColumnLayout {
                                id: promptCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: 16
                                anchors.rightMargin: 16
                                spacing: 8

                                Label {
                                    objectName: "homePromptText"
                                    Layout.fillWidth: true
                                    text: {
                                        void translator.language
                                        return backend.currentPrompt
                                    }
                                    font.family: theme.monoFont
                                    font.pixelSize: theme.textSize + 1
                                    color: theme.foreground
                                    wrapMode: Text.Wrap
                                }

                                Label {
                                    text: qsTr("Start writing →")
                                    font.family: theme.monoFont
                                    font.pixelSize: theme.captionSize
                                    color: promptHover.hovered ? theme.foreground : root.mutedText
                                    Behavior on color { ColorAnimation { duration: 100 } }
                                }
                            }
                        }
                    }

                    // Block 2: On This Day (or This week in past years).
                    ColumnLayout {
                        visible: backend.onThisDayEntries.length > 0
                        Layout.fillWidth: true
                        spacing: 10

                        Label {
                            objectName: "onThisDayHeader"
                            text: backend.onThisDayIsWeekFallback
                                ? qsTr("THIS WEEK IN PAST YEARS")
                                : qsTr("ON THIS DAY")
                            font.family: theme.monoFont
                            font.pixelSize: theme.captionSize
                            color: root.faintText
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: otdCol.implicitHeight
                            radius: Math.min(6, theme.radius)
                            color: root.surfaceAlt
                            border.width: root.onePx
                            border.pixelAligned: false
                            border.color: root.borderSubtle

                            ColumnLayout {
                                id: otdCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                spacing: 0

                                Repeater {
                                    model: backend.onThisDayEntries
                                    delegate: ColumnLayout {
                                        required property int index
                                        required property var modelData
                                        Layout.fillWidth: true
                                        spacing: 0

                                        Rectangle {
                                            visible: index > 0
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 1
                                            color: root.borderSubtle
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: memRow.implicitHeight + 24
                                            color: memHover.hovered
                                                ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.04)
                                                : "transparent"
                                            Behavior on color { ColorAnimation { duration: 90 } }

                                            HoverHandler { id: memHover }

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: backend.selectEntry(modelData.id)
                                            }

                                            RowLayout {
                                                id: memRow
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.leftMargin: 16
                                                anchors.rightMargin: 16
                                                spacing: 14

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 3

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 8

                                                        Label {
                                                            text: backend.onThisDayIsWeekFallback
                                                                ? modelData.dateLabel
                                                                : String(modelData.year)
                                                            font.family: theme.monoFont
                                                            font.pixelSize: theme.captionSize
                                                            color: root.mutedText
                                                        }

                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.title !== "" ? modelData.title : qsTr("Untitled")
                                                            font.family: theme.monoFont
                                                            font.pixelSize: theme.textSize
                                                            font.weight: Font.Medium
                                                            color: theme.foreground
                                                            elide: Text.ElideRight
                                                        }
                                                    }

                                                    Label {
                                                        visible: modelData.preview !== ""
                                                        Layout.fillWidth: true
                                                        text: modelData.preview
                                                        font.family: theme.monoFont
                                                        font.pixelSize: theme.captionSize
                                                        color: root.faintText
                                                        wrapMode: Text.Wrap
                                                        maximumLineCount: 2
                                                        elide: Text.ElideRight
                                                    }
                                                }

                                                Rectangle {
                                                    z: 2
                                                    visible: memHover.hovered || reflectHover.hovered
                                                    Layout.preferredWidth: reflectLbl.implicitWidth + 14
                                                    Layout.preferredHeight: 24
                                                    radius: Math.min(4, theme.radius)
                                                    color: reflectHover.hovered
                                                        ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.11)
                                                        : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.04)
                                                    border.width: root.onePx
                                                    border.pixelAligned: false
                                                    border.color: reflectHover.hovered ? root.mutedText : root.borderSubtle

                                                    HoverHandler { id: reflectHover }

                                                    Label {
                                                        id: reflectLbl
                                                        anchors.centerIn: parent
                                                        text: qsTr("Reflect")
                                                        font.family: theme.monoFont
                                                        font.pixelSize: theme.captionSize
                                                        color: reflectHover.hovered ? theme.foreground : root.mutedText
                                                    }

                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: backend.reflectOnEntry(modelData.id)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Block 3: From the Archive (random older memory + shuffle).
                    ColumnLayout {
                        visible: backend.hasArchiveMemory
                        Layout.fillWidth: true
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Label {
                                Layout.fillWidth: true
                                text: qsTr("FROM THE ARCHIVE")
                                font.family: theme.monoFont
                                font.pixelSize: theme.captionSize
                                color: root.faintText
                            }

                            IconButton {
                                objectName: "shuffleArchiveButton"
                                iconSource: "qrc:/icons/shuffle.svg"
                                iconSize: 13
                                idleColor: root.faintText
                                hoverColor: theme.foreground
                                tip: qsTr("Another memory")
                                onClicked: backend.shuffleArchiveMemory()
                            }
                        }

                        Rectangle {
                            objectName: "archiveMemoryCard"
                            Layout.fillWidth: true
                            Layout.preferredHeight: archCol.implicitHeight + 28
                            radius: Math.min(6, theme.radius)
                            color: archHover.hovered
                                ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.055 : 0.055)
                                : root.surfaceAlt
                            border.width: root.onePx
                            border.pixelAligned: false
                            border.color: archHover.hovered ? root.mutedText : root.borderSubtle
                            Behavior on color { ColorAnimation { duration: 110 } }
                            Behavior on border.color { ColorAnimation { duration: 110 } }

                            HoverHandler { id: archHover }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (backend.archiveMemory.id)
                                        backend.selectEntry(backend.archiveMemory.id)
                                }
                            }

                            ColumnLayout {
                                id: archCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: 16
                                anchors.rightMargin: 16
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    Label {
                                        Layout.fillWidth: true
                                        text: backend.archiveMemory.dateLabel || ""
                                        font.family: theme.monoFont
                                        font.pixelSize: theme.captionSize
                                        color: root.mutedText
                                    }

                                    Rectangle {
                                        z: 2
                                        visible: archHover.hovered || archReflectHover.hovered
                                        Layout.preferredWidth: archReflectLbl.implicitWidth + 14
                                        Layout.preferredHeight: 24
                                        radius: Math.min(4, theme.radius)
                                        color: archReflectHover.hovered
                                            ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.11)
                                            : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.04)
                                        border.width: root.onePx
                                        border.pixelAligned: false
                                        border.color: archReflectHover.hovered ? root.mutedText : root.borderSubtle

                                        HoverHandler { id: archReflectHover }

                                        Label {
                                            id: archReflectLbl
                                            anchors.centerIn: parent
                                            text: qsTr("Reflect")
                                            font.family: theme.monoFont
                                            font.pixelSize: theme.captionSize
                                            color: archReflectHover.hovered ? theme.foreground : root.mutedText
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (backend.archiveMemory.id)
                                                    backend.reflectOnEntry(backend.archiveMemory.id)
                                            }
                                        }
                                    }
                                }

                                Label {
                                    Layout.fillWidth: true
                                    text: (backend.archiveMemory.title && backend.archiveMemory.title !== "")
                                        ? backend.archiveMemory.title
                                        : qsTr("Untitled")
                                    font.family: theme.monoFont
                                    font.pixelSize: theme.textSize
                                    font.weight: Font.Medium
                                    color: theme.foreground
                                    elide: Text.ElideRight
                                }

                                Label {
                                    visible: backend.archiveMemory.preview !== undefined && backend.archiveMemory.preview !== ""
                                    Layout.fillWidth: true
                                    text: backend.archiveMemory.preview || ""
                                    font.family: theme.monoFont
                                    font.pixelSize: theme.captionSize
                                    color: root.faintText
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 3
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }
        }

        // Whisper-quiet bottom-left sidebar toggle matching EditorPane.
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 14
            Layout.rightMargin: 18
            Layout.bottomMargin: 10
            Layout.preferredHeight: 24
            spacing: 0

            IconButton {
                iconSource: "qrc:/icons/panel-left.svg"
                idleColor: root.mutedText
                hoverColor: theme.foreground
                tip: qsTr("Toggle sidebar")
                onClicked: backend.sidebarVisible = !backend.sidebarVisible
            }

            Item { Layout.fillWidth: true }
        }
    }
}
