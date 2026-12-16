import QtQuick

// Vertically scrolling surface: mouse wheel smooth and precise (one notch = one
// step with a curve), touchpad direct, edges brake instead of bouncing.
Flickable {
    id: flick
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    flickableDirection: Flickable.VerticalFlick
    pixelAligned: true
    maximumFlickVelocity: 3400
    flickDeceleration: 3800

    property real schritt: 130
    readonly property real maxY: Math.max(0, contentHeight - height)
    property real zielY: 0

    Anim {
        id: rollen
        target: flick
        property: "contentY"
        ms: 380
    }
    function rolle(dy) {
        const basis = rollen.running ? zielY : contentY;
        zielY = Math.max(0, Math.min(maxY, basis + dy));
        if (Math.abs(zielY - contentY) < 0.5)
            return;
        rollen.stop();
        rollen.from = contentY;
        rollen.to = zielY;
        rollen.start();
    }
    function nachOben() {
        rollen.stop();
        contentY = 0;
        zielY = 0;
    }
    onDragStarted: rollen.stop()
    onFlickStarted: rollen.stop()
    onMaxYChanged: {
        zielY = Math.min(zielY, maxY);
        contentY = Math.min(contentY, maxY);
    }

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => {
            const dy = event.angleDelta.y;
            if (dy === 0)
                return;
            if (Math.abs(dy) >= 100) {
                flick.rolle(-(dy / 120) * flick.schritt);
            } else {
                rollen.stop();
                flick.contentY = Math.max(0, Math.min(flick.maxY, flick.contentY - dy * 1.1));
                flick.zielY = flick.contentY;
            }
        }
    }
}
