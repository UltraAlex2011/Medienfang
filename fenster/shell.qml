import QtQuick
import Quickshell

// Standalone window when no shell hosts the program (start.sh). Everything
// visible lives one level up in Fenster.qml - Quickshell only loads files
// outside its own folder through an absolute file:// address.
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
