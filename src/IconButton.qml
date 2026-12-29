import QtQuick
import QtQuick.Controls

// Standardized monochrome Lucide icon button used across sidebar, editor footer,
// calendar navigation, and banners.
ToolButton {
    id: btn

    property url iconSource
    property color idleColor: theme.foreground
    property color hoverColor: theme.foreground
    property int iconSize: 14
    property string tip: ""

    implicitWidth: 24
    implicitHeight: 24
    padding: 0
    topInset: 0
    bottomInset: 0
    leftInset: 0
    rightInset: 0
    focusPolicy: Qt.NoFocus
    display: AbstractButton.IconOnly

    background: Rectangle {
        radius: Math.min(4, theme.radius)
        color: btn.hovered && btn.enabled
            ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.09)
            : "transparent"
        Behavior on color { ColorAnimation { duration: 100 } }
    }

    icon.source: btn.iconSource
    icon.width: btn.iconSize
    icon.height: btn.iconSize
    icon.color: btn.hovered && btn.enabled ? btn.hoverColor : btn.idleColor

    HoverHandler { cursorShape: Qt.PointingHandCursor }

    ToolTip.visible: btn.hovered && btn.tip !== ""
    ToolTip.delay: 500
    ToolTip.text: btn.tip
}
