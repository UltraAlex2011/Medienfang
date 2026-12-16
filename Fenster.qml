import QtQuick

// Background for the standalone window (fenster/shell.qml) when no shell
// hosts the program: the shell's glass color and rounding, padding like in
// the notch. Without a shell nobody may blur behind it - so it is denser
// than the shell's glass, keeping text readable at all times. When the
// A-Shell's liquid glass lies underneath, pure glass like Terminal and Desk.
Item {
    id: root
    readonly property alias ansicht: inhalt.item
    property string argument: ""
    // Like in the notch: programm.json "groesse" is the whole area
    readonly property var groesse: Stil.programm.groesse || [900, 620]

    Flaeche {
        anchors.fill: parent
        farbe: Stil.glasPur ? Stil.glass : Stil.alpha(Stil.glass, Math.max(0.88, Stil.glass.a))
        radius: Stil.panelRadius
    }

    Loader {
        id: inhalt
        anchors.fill: parent
        anchors.margins: Stil.sp(4)
        source: Stil.programm.ansicht || "Inhalt.qml"
        onLoaded: {
            item.argument = Qt.binding(() => root.argument);
            item.active = true;
        }
    }
}
