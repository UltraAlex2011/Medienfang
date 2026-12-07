import QtQuick
import Quickshell

// Eigenes Fenster, wenn keine Shell das Programm aufnimmt (start.sh). Alles
// Sichtbare liegt eine Ebene hoeher in Fenster.qml - Quickshell laedt Dateien
// ausserhalb des eigenen Ordners nur ueber eine absolute file://-Adresse.
ShellRoot {
    FloatingWindow {
        id: fenster
        title: grund.item && grund.item.ansicht ? grund.item.ansicht.titel || "" : ""
        implicitWidth: grund.item ? grund.item.groesse[0] : 900
        implicitHeight: grund.item ? grund.item.groesse[1] : 620
        color: "transparent"

        onClosed: Qt.quit()
        onVisibleChanged: if (!visible) Qt.quit()

        Loader {
            id: grund
            anchors.fill: parent
            source: "file://" + Quickshell.shellDir + "/../Fenster.qml"
            onLoaded: item.argument = Quickshell.env("PROGRAMM_ARGUMENT") || ""
        }
        Connections {
            target: grund.item ? grund.item.ansicht : null
            function onCloseRequested() { Qt.quit(); }
        }
    }
}
