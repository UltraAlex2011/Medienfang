import QtQuick

// Grund fuer das eigene Fenster (fenster/shell.qml), wenn keine Shell das
// Programm aufnimmt: Glas-Farbe und Rundung der Shell, Innenabstand wie in
// der Notch. Ohne Shell blurt vielleicht niemand dahinter - darum dichter
// als das Glas der Shell, damit Text immer lesbar bleibt. Liegt das
// Flüssigglas der A-Shell darunter, pures Glas wie Terminal und Desk.
Item {
    id: root
    readonly property alias ansicht: inhalt.item
    property string argument: ""
    // Wie in der Notch: programm.json "groesse" ist die ganze Flaeche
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
