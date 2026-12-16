import QtQuick
import QtQuick.Shapes

// Rounded surface, smoothed analytically (CurveRenderer): on a transparent
// background Rectangle.radius does not antialias and shows a staircase.
Item {
    id: root
    property color farbe: "transparent"
    property real radius: 0
    enabled: false

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1
            fillColor: root.farbe
            Behavior on fillColor { ColorAnimation { duration: Stil.ms(220); easing.type: Easing.OutCubic } }
            PathSvg {
                path: {
                    const w = root.width, h = root.height;
                    if (w <= 0 || h <= 0)
                        return "M 0 0";
                    const r = Math.max(0, Math.min(root.radius, w / 2, h / 2));
                    return "M " + r + " 0 H " + (w - r) + " A " + r + " " + r + " 0 0 1 " + w + " " + r
                         + " V " + (h - r) + " A " + r + " " + r + " 0 0 1 " + (w - r) + " " + h
                         + " H " + r + " A " + r + " " + r + " 0 0 1 0 " + (h - r)
                         + " V " + r + " A " + r + " " + r + " 0 0 1 " + r + " 0 Z";
                }
            }
        }
    }
}
