import QtQuick

// Feder im Tempo der Shell:  Behavior on x { Feder { art: Stil.form } }
SpringAnimation {
    property var art: Stil.gleiten
    property bool fein: false
    spring: Stil.spring(art)
    damping: Stil.damping(art)
    epsilon: fein ? 0.002 : 0.25
}
