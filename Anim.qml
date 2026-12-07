import QtQuick

// Deckkraft/Werte mit der Kurve der Shell:  Behavior on opacity { Anim {} }
NumberAnimation {
    property int ms: 220
    duration: Stil.ms(ms)
    easing.type: Easing.BezierSpline
    easing.bezierCurve: Stil.raus
}
