import QtQuick

// Responsive mouse-wheel and Wayland touchpad scrolling matching Omarchy's
// shell and max.notes (3.0x touchpad pixelDelta, 3-row wheel steps).
WheelHandler {
    id: root

    required property var flickable
    property real stepHeight: 36

    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    target: null

    Component.onCompleted: {
        if (root.flickable && root.flickable.boundsBehavior !== undefined)
            root.flickable.boundsBehavior = Flickable.StopAtBounds
    }

    onWheel: function(event) {
        const f = root.flickable
        if (!f || f.contentHeight === undefined) {
            event.accepted = false
            return
        }
        const delta = event.pixelDelta.y !== 0
            ? event.pixelDelta.y * 3.0
            : (event.angleDelta.y / 120.0) * root.stepHeight * 3.0
        if (delta === 0) {
            event.accepted = false
            return
        }
        const origin = f.originY !== undefined ? f.originY : 0
        const bottom = origin + Math.max(0, f.contentHeight - f.height)
        const nextY = Math.max(origin, Math.min(bottom, f.contentY - delta))
        if (nextY !== f.contentY)
            f.contentY = nextY
        event.accepted = true
    }
}
