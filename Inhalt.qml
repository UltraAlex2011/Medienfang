import QtQuick

// Medienfang - die eigentliche Ansicht, ohne eigenen Grund: Flaeche, Material
// und Rand malt der Gastgeber (in der A-Shell die Notch, sonst Fenster.qml).
// Vertrag: Werkstatt/Doku/Vertrag.md.
Item {
    id: root

    property bool active: false        // sichtbar und darf Tasten nehmen
    property bool eingebettet: false   // true = in einer Shell, false = eigenes Fenster
    property string argument: ""       // z.B. eine Datei beim Oeffnen
    readonly property string titel: "Medienfang"   // Fenstertitel
    signal closeRequested()

    onActiveChanged: if (active) forceActiveFocus()
    Keys.onEscapePressed: closeRequested()

    Kopf {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        titel: "Medienfang"
        tasten: [["Esc", "schließen"]]
    }

    Schrift {
        anchors.centerIn: parent
        text: "Gerade ist es still"
        color: Stil.textMuted
        font.pixelSize: Stil.fs(15)
    }
}
