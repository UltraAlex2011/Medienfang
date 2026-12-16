import QtQuick

// Opacity/values on the shell's curve:  Behavior on opacity { Anim {} }
NumberAnimation {
    property int ms: 220
    duration: Stil.ms(ms)
    easing.type: Easing.BezierSpline
    easing.bezierCurve: Stil.raus
}
