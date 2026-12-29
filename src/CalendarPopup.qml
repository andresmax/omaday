import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Minimalist monospace calendar popover anchored above the bottom-left date label.
Popup {
    id: popup
    width: 248
    focus: true
    padding: 12
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    required property color surfaceAlt
    required property color borderSubtle
    required property color mutedText
    required property color faintText
    required property date selectedDate

    signal datePicked(int year, int month, int day)

    property int viewYear: 2026
    property int viewMonth: 0 // 0-indexed JS month (0..11)

    function openForDate(d) {
        var ref = (d && !isNaN(d.getTime())) ? d : new Date()
        viewYear = ref.getFullYear()
        viewMonth = ref.getMonth()
        open()
    }

    function stepMonth(delta) {
        var m = viewMonth + delta
        var y = viewYear
        while (m < 0) { m += 12; y -= 1 }
        while (m > 11) { m -= 12; y += 1 }
        viewYear = y
        viewMonth = m
    }

    // 42 day cells starting Monday of the week containing the 1st of viewMonth.
    readonly property var dayCells: {
        var first = new Date(viewYear, viewMonth, 1)
        // Monday = 0 .. Sunday = 6
        var startOffset = (first.getDay() + 6) % 7
        var cells = []
        var today = new Date()
        var ty = today.getFullYear(), tm = today.getMonth(), td = today.getDate()
        var hasSel = selectedDate && !isNaN(selectedDate.getTime())
        var sy = hasSel ? selectedDate.getFullYear() : -1
        var sm = hasSel ? selectedDate.getMonth() : -1
        var sd = hasSel ? selectedDate.getDate() : -1

        for (let i = 0; i < 42; ++i) {
            const dt = new Date(viewYear, viewMonth, 1 - startOffset + i)
            const cy = dt.getFullYear()
            const cm = dt.getMonth()
            const cd = dt.getDate()
            cells.push({
                year: cy,
                month: cm + 1, // 1-indexed for QDate
                day: cd,
                inMonth: cm === viewMonth,
                isToday: cy === ty && cm === tm && cd === td,
                isSelected: cy === sy && cm === sm && cd === sd
            })
        }
        return cells
    }

    background: Rectangle {
        color: theme.background
        border.color: popup.borderSubtle
        border.width: 1.0 / Math.max(1.0, Screen.devicePixelRatio)
        border.pixelAligned: false
        radius: Math.min(6, theme.radius)
    }

    Column {
        width: parent.width
        spacing: 8

        // Month navigation header with standardized Lucide IconButtons.
        RowLayout {
            width: parent.width
            spacing: 4

            IconButton {
                iconSource: "qrc:/icons/chevron-left.svg"
                idleColor: popup.mutedText
                hoverColor: theme.foreground
                onClicked: popup.stepMonth(-1)
            }

            Label {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: {
                    void translator.language
                    return new Date(popup.viewYear, popup.viewMonth, 1)
                        .toLocaleDateString(Qt.locale(), "MMMM yyyy")
                }
                font.family: theme.monoFont
                font.pixelSize: theme.textSize
                color: theme.foreground
            }

            IconButton {
                iconSource: "qrc:/icons/chevron-right.svg"
                idleColor: popup.mutedText
                hoverColor: theme.foreground
                onClicked: popup.stepMonth(1)
            }
        }

        // Weekday headings (Mon..Sun).
        Grid {
            width: parent.width
            columns: 7
            rowSpacing: 2
            columnSpacing: 2

            Repeater {
                model: 7
                delegate: Label {
                    required property int index
                    width: 30
                    height: 20
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: {
                        void translator.language
                        // 2024-01-01 was a Monday.
                        return new Date(2024, 0, 1 + index)
                            .toLocaleDateString(Qt.locale(), "ddd")
                            .slice(0, 2)
                    }
                    font.family: theme.monoFont
                    font.pixelSize: theme.captionSize
                    color: popup.faintText
                }
            }
        }

        // Day grid.
        Grid {
            width: parent.width
            columns: 7
            rowSpacing: 2
            columnSpacing: 2

            Repeater {
                model: popup.dayCells
                delegate: Rectangle {
                    id: cell
                    required property var modelData
                    width: 30
                    height: 26
                    radius: Math.min(4, theme.radius)
                    color: modelData.isSelected
                        ? theme.accent
                        : (cellHover.hovered ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.09) : "transparent")
                    border.color: (!modelData.isSelected && modelData.isToday) ? theme.accent : "transparent"
                    border.width: 1.0 / Math.max(1.0, Screen.devicePixelRatio)
                    border.pixelAligned: false
                    Behavior on color { ColorAnimation { duration: 90 } }

                    HoverHandler { id: cellHover }

                    Label {
                        anchors.centerIn: parent
                        text: String(cell.modelData.day)
                        font.family: theme.monoFont
                        font.pixelSize: theme.captionSize
                        font.weight: cell.modelData.isSelected ? Font.DemiBold : Font.Normal
                        color: cell.modelData.isSelected
                            ? theme.accentForeground
                            : (cell.modelData.inMonth ? theme.foreground : popup.faintText)
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            popup.datePicked(cell.modelData.year, cell.modelData.month, cell.modelData.day)
                            popup.close()
                        }
                    }
                }
            }
        }

        // Quiet "today" shortcut link with matching hover pill.
        RowLayout {
            width: parent.width
            Item { Layout.fillWidth: true }
            Rectangle {
                implicitWidth: todayLabel.implicitWidth + 14
                implicitHeight: 22
                radius: Math.min(4, theme.radius)
                color: todayHover.hovered
                    ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.09)
                    : "transparent"
                Behavior on color { ColorAnimation { duration: 100 } }

                Label {
                    id: todayLabel
                    anchors.centerIn: parent
                    text: qsTr("today")
                    font.family: theme.monoFont
                    font.pixelSize: theme.captionSize
                    color: todayHover.hovered ? theme.foreground : popup.mutedText
                }
                HoverHandler { id: todayHover }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const t = new Date()
                        popup.datePicked(t.getFullYear(), t.getMonth() + 1, t.getDate())
                        popup.close()
                    }
                }
            }
            Item { Layout.fillWidth: true }
        }
    }
}
