#!/bin/sh
# Pruefstand: rendert Medienfang unsichtbar (Qt offscreen) mit einer echten
# Seite in ein PNG - kein Fenster auf dem Bildschirm, aber echte GPU (OpenGL),
# damit Masken und Effekte wie im Alltag gerendert werden.
#   pruefstand.sh ziel.png <adresse> [breite hoehe] [sekunden]
# Optional: PRUEF_WAEHLE=<n> waehlt die ersten n Funde, PRUEF_FILTER=bild|video,
#           PRUEF_ROLLEN=<px> rollt das Raster, PRUEF_HOLEN=1 laedt die Auswahl herunter.
hier="$(cd "$(dirname "$0")" && pwd)"
ziel="$(realpath -m "${1:?Ziel-PNG fehlt}")"
adresse="${2:?Adresse fehlt}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
QS="$HOME/.config/quickshell/scripts/qs"; [ -x "$QS" ] || QS=quickshell
cat > "$tmp/shell.qml" <<QML
import QtQuick
import Quickshell
ShellRoot {
    FloatingWindow {
        implicitWidth: ${3:-1040}
        implicitHeight: ${4:-720}
        visible: true
        color: "transparent"
        Item {
            id: bild
            anchors.fill: parent
            // Ersatz fuer das Wallpaper hinter dem Glas
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0; color: "#1d2a33" }
                    GradientStop { position: 1; color: "#0a0b0d" }
                }
            }
            Loader {
                id: grund
                anchors.fill: parent
                source: "file://$hier/Fenster.qml"
                onLoaded: item.argument = "$adresse"
            }
        }
        Timer {
            interval: ${5:-6} * 1000 - 1500
            running: true
            onTriggered: {
                const a = grund.item.ansicht;
                const f = Quickshell.env("PRUEF_FILTER");
                if (f) a.filter = f;
                const n = Number(Quickshell.env("PRUEF_WAEHLE") || 0);
                for (let i = 0; i < n; i++) a.umschalten(i);
                if (Quickshell.env("PRUEF_HOLEN")) { a.ziel = "$tmp/ziel"; a.herunterladen(); }
                const r = Number(Quickshell.env("PRUEF_ROLLEN") || 0);
                if (r) a.children.find(c => c.cellWidth !== undefined).contentY = r;
            }
        }
        Timer {
            interval: ${5:-6} * 1000
            running: true
            onTriggered: bild.grabToImage(r => { r.saveToFile("$ziel"); Qt.quit(); })
        }
    }
}
QML
QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=rhi QSG_RHI_BACKEND=opengl nice -n 15 timeout 60 "$QS" -p "$tmp" 2>&1 \
    | grep -E 'WARN|ERROR|Error|error:|qml:' | grep -v -e 'invalid nullptr' -e WAYLAND -e 'If you are' -e '--- WARNING' -e 'window masks' | head -20
[ -n "$PRUEF_HOLEN" ] && ls -la "$tmp/ziel" 2>/dev/null
[ -s "$ziel" ] && echo "Bild: $ziel" || echo "kein Bild entstanden"
