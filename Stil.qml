pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Look of the shell the program is currently running in (contract, see
// Werkstatt/Doku/Vertrag.md): the shell writes its colors, fonts and shapes
// to ~/.local/state/quickshell/theme-colors.json, "bereiche.<id>" layers a
// program-specific color variant on top. When the theme or wallpaper
// changes, the program follows immediately - no restart.
Singleton {
    id: stil

    // The program's folder (valid embedded as well as in its own window)
    readonly property string ordner: String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "").replace(/\/$/, "")
    property var programm: ({})
    readonly property string kennung: programm.id || ""

    property var c: ({})
    readonly property var m: c.m || ({})

    readonly property color bg: c.bg || "#131313"
    readonly property color surface: c.surface || "#1d1d1d"
    readonly property color surfaceAlt: c.surfaceAlt || Qt.lighter(surface, 1.3)
    readonly property color accent: c.accent || "#8a9a8c"
    readonly property color ornament: c.ornament || Qt.lighter(accent, 1.3)
    readonly property color text: c.text || "#ececec"
    readonly property color textMuted: c.textMuted || "#adadad"
    // The shell's glass: only for the standalone window, embedded the shell paints it
    readonly property color glass: c.glass || Qt.rgba(surface.r, surface.g, surface.b, 0.85)
    // The shell's liquid glass lies under the window: then pure glass
    readonly property bool glasPur: !!c.glasPur
    readonly property color line: c.line || Qt.rgba(textMuted.r, textMuted.g, textMuted.b, 0.2)
    readonly property int lineWidth: c.lineWidth || 1
    readonly property int radius: pixel ? 0 : c.radius !== undefined ? c.radius : 14
    readonly property int panelRadius: pixel ? 0 : c.panelRadius !== undefined ? c.panelRadius : 20
    readonly property bool pixel: !!c.pixel
    readonly property bool minimal: !!c.minimal
    readonly property string font: c.font || "Adwaita Sans"
    readonly property string displayFont: c.displayFont || font
    readonly property int displayWeight: c.displayWeight || Font.DemiBold
    readonly property string mono: c.mono || "JetBrainsMono Nerd Font"
    readonly property real schrift: c.schrift || 1

    // Motion: factor applied to all durations, calm = opacity only
    readonly property real tempo: Math.max(0.05, (c.bewegung || {}).faktor || 1)
    readonly property bool ruhig: !!(c.bewegung || {}).ruhig
    function ms(x) {
        return Math.max(1, Math.round(x * tempo));
    }
    // Springs [stiffness, damping] like the shell; slower = softer
    readonly property var tippen: [22, 0.65]
    readonly property var form: [11, 0.55]
    readonly property var gleiten: [9, 0.6]
    function spring(f) { return Math.min(56, f[0] / (tempo * tempo)); }
    function damping(f) { return Math.min(0.99, f[1] / tempo); }
    // Curve for opacity/color: quick start, soft finish
    readonly property var raus: [0.23, 1, 0.32, 1, 1, 1]
    // Pixel style: border line
    readonly property color pixelLine: Qt.rgba((surface.r + accent.r) / 2, (surface.g + accent.g) / 2, (surface.b + accent.b) / 2, 1)

    // Font size: in pixel style snapped to whole steps of the block font
    function fs(x) {
        const v = x * schrift;
        return pixel ? 8 * (v < 16 ? 1 : Math.max(2, Math.round(v / 11))) : Math.round(v);
    }
    // Corner radius: hard corners in pixel style
    function r(x) {
        return pixel ? 0 : x;
    }
    // 4 px grid
    function sp(n) {
        return n * 4;
    }
    // Concentric corners: a surface inset by pad inside one with radius outer
    function inner(outer, pad) {
        return pixel ? 0 : Math.max(4, outer - pad);
    }
    function alpha(farbe, a) {
        return Qt.rgba(farbe.r, farbe.g, farbe.b, a);
    }
    function fill(a) {
        return Qt.rgba(1, 1, 1, a);
    }

    FileView {
        path: stil.ordner + "/programm.json"
        printErrors: false
        onLoaded: {
            try { stil.programm = JSON.parse(text()); } catch (e) {}
        }
    }

    property var roh: ({})
    onKennungChanged: mischen()
    function mischen() {
        c = Object.assign({}, roh, (roh.bereiche || {})[kennung] || {});
    }

    FileView {
        path: Quickshell.env("HOME") + "/.local/state/quickshell/theme-colors.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        // If the file is missing or broken, the last good state stays
        onLoaded: {
            try {
                stil.roh = JSON.parse(text());
                stil.mischen();
            } catch (e) {}
        }
    }
}
