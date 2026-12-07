pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import QtQml.Models
import Quickshell
import Quickshell.Io
import Quickshell.Widgets

// Medienfang: Adresse einer Seite laden - nur diese Seite oder die ganze
// Website darunter -, gefundene Bilder und Videos als Raster zeigen, einzeln
// auswaehlen (Klick, Umschalt+Klick, Tastatur, Grossansicht), herunterladen.
// Die Arbeit macht medienfang.py (nur Python-Bordmittel). Ohne eigenen
// Grund - den malt der Gastgeber (Werkstatt/Doku/Vertrag.md).
Item {
    id: root

    // Vertrag (Werkstatt/Doku/Vertrag.md)
    property bool active: false
    property bool eingebettet: false
    property string argument: ""          // Adresse beim Oeffnen
    readonly property string titel: "Medienfang"
    signal closeRequested()

    readonly property string home: Quickshell.env("HOME")
    readonly property string py: Stil.ordner + "/py"
    readonly property string tool: Stil.ordner + "/medienfang.py"
    readonly property string cache: (Quickshell.env("XDG_CACHE_HOME") || home + "/.cache") + "/medienfang/vorschau"
    readonly property color hot: Stil.m.error || Qt.lighter(Stil.accent, 1.6)
    readonly property int unterschriftHoehe: 18
    readonly property alias einstellungen: einstellung   // fuer den Pruefstand

    // ---- Einstellungen (bleiben ueber das Schliessen hinaus) ---------------------
    FileView {
        path: (Quickshell.env("XDG_CONFIG_HOME") || root.home + "/.config") + "/medienfang/einstellungen.json"
        onLoadFailed: err => { if (err === FileViewError.FileNotFound) writeAdapter(); }
        onAdapterUpdated: writeAdapter()
        JsonAdapter {
            id: einstellung
            property bool ganz: false          // ganze Website statt nur dieser Seite
            property int maxSeiten: 300        // Grenze fuer die ganze Website
            property bool kleineAus: true      // Symbole, Zaehlpixel ausblenden
            property string zielOrdner: ""     // leer = ~/Downloads/Medienfang
        }
    }

    // ---- Zustand ---------------------------------------------------------------
    // phase: leer laden bereit holen fertig fehler
    property string phase: "leer"
    property string meldung: ""
    property string seitenUrl: ""
    property string seitenTitel: ""
    property var seiten: []               // Titel je gelesener Seite (nr)
    property int seitenOffen: 0
    property int seitenUebrig: 0
    property bool suchtNoch: false        // Seiten bzw. Vorschauen laufen noch ein
    property bool angehalten: false
    property string filter: "alle"        // alle | bild | video
    property string ziel: ""
    property int nBild: 0
    property int nVideo: 0
    property int nGewaehlt: 0
    property real gewaehltBytes: 0
    property int holI: 0
    property int holN: 0
    property real holAnteil: 0
    property string holName: ""
    property var fehlen: []
    property string ergebnis: ""
    property bool tastatur: false         // Fokusring nur, solange mit Tasten gearbeitet wird
    property int anker: -1                // Platz im Raster fuer Umschalt+Klick
    // Hauptansicht tritt zurueck, solange die Grossansicht offen ist
    property real grund: grossSicht >= 0 && !grossZu ? 0 : 1
    Behavior on grund { NumberAnimation { duration: Stil.ms(root.grossZu ? 160 : 200); easing.type: Easing.OutCubic } }

    ListModel { id: funde }

    function ladeSeite(adresse: string): void {
        adresse = adresse.trim();
        if (!adresse || worker.running) return;
        schliesseGross(true);
        sucher.running = false;
        funde.clear();
        nBild = 0; nVideo = 0; nGewaehlt = 0; gewaehltBytes = 0;
        seitenTitel = ""; seiten = []; seitenOffen = 0; seitenUebrig = 0;
        meldung = ""; ergebnis = ""; fehlen = []; anker = -1; angehalten = false;
        raster.currentIndex = -1;
        phase = "laden";
        suchtNoch = true;
        const cmd = [py, "-I", tool, "suchen", adresse, cache];
        if (einstellung.ganz) cmd.push(String(Math.max(1, einstellung.maxSeiten)));
        sucher.command = cmd;
        sucher.running = true;
    }
    function anhalten(): void {
        if (!sucher.running) return;
        angehalten = true;
        sucher.running = false;
    }

    // Ein Fund erscheint, wenn er kein Doppel ist, eine Vorschau hat (Bilder)
    // und zu Filter und "Kleine ausblenden" passt
    function brauchbar(e: var): bool {
        if (e.doppelt) return false;
        if (e.art === "bild" && (e.kaputt || !e.pfad && e.groesse < 0 && !suchtNoch)) return false;
        return !(einstellung.kleineAus && e.art === "bild" && e.breite > 0 && Math.max(e.breite, e.hoehe) < 120);
    }
    function sichtbar(e: var): bool {
        return brauchbar(e) && (filter === "alle" || e.art === filter);
    }
    function einordnen(i: int): void {
        sicht.items.get(i).inSichtbar = sichtbar(funde.get(i));
    }
    function alleEinordnen(): void {
        for (let i = 0; i < funde.count; i++) einordnen(i);
        zaehlen();
    }
    onFilterChanged: { schliesseGross(true); alleEinordnen(); raster.currentIndex = -1; anker = -1; }
    Connections {
        target: einstellung
        function onKleineAusChanged(): void { root.alleEinordnen(); }
    }

    // Zaehlt nur, was man sieht: verborgene Auswahl laedt nicht still mit
    function zaehlen(): void {
        let b = 0, v = 0, g = 0, bytes = 0;
        for (let i = 0; i < funde.count; i++) {
            const e = funde.get(i);
            if (!brauchbar(e)) continue;
            if (e.art === "bild") b++; else v++;
            if (e.gewaehlt && sicht.items.get(i).inSichtbar) { g++; bytes += Math.max(0, e.groesse); }
        }
        nBild = b; nVideo = v; nGewaehlt = g; gewaehltBytes = bytes;
    }

    function fundVon(v: int): int {
        return v >= 0 && v < sichtbarGruppe.count ? sichtbarGruppe.get(v).itemsIndex : -1;
    }
    function waehleAlle(an: bool): void {
        for (let i = 0; i < funde.count; i++)
            if (sicht.items.get(i).inSichtbar) funde.setProperty(i, "gewaehlt", an);
        zaehlen();
        if (grossFund >= 0) grossDaten = funde.get(grossFund);
    }
    function umschalten(v: int): void {
        const i = fundVon(v);
        if (i < 0) return;
        funde.setProperty(i, "gewaehlt", !funde.get(i).gewaehlt);
        anker = v;
        zaehlen();
        if (i === grossFund) grossDaten = funde.get(i);
    }
    function bereich(v: int): void {
        if (anker < 0) { umschalten(v); return; }
        for (let k = Math.min(anker, v); k <= Math.max(anker, v); k++)
            funde.setProperty(fundVon(k), "gewaehlt", true);
        anker = v;
        zaehlen();
    }

    function ordnerName(t: string): string {
        const n = t.replace(/[\/\\:*?"<>|]+/g, " ").replace(/\s+/g, " ").trim().slice(0, 60);
        return n || "Seite";
    }

    function herunterladen(): void {
        if (nGewaehlt === 0 || worker.running || phase === "laden") return;
        const args = [py, "-I", tool, "holen", ziel, seitenUrl];
        for (let i = 0; i < funde.count; i++) {
            const e = funde.get(i);
            if (e.gewaehlt && sicht.items.get(i).inSichtbar)
                args.push(e.url, e.name, e.pfad || "-");
        }
        holI = 0; holN = nGewaehlt; holAnteil = 0; holName = ""; fehlen = []; ergebnis = "";
        phase = "holen";
        worker.command = args;
        worker.running = true;
    }
    function oeffneOrdner(): void {
        if (!ergebnis) return;
        oeffner.command = ["xdg-open", ergebnis];
        oeffner.running = true;
    }

    function groesse(b: real): string {
        if (b < 0) return "";
        if (b >= 1073741824) return (b / 1073741824).toLocaleString(Qt.locale("de_DE"), "f", 1) + " GB";
        if (b >= 1048576) return (b / 1048576).toLocaleString(Qt.locale("de_DE"), "f", 1) + " MB";
        if (b >= 1024) return Math.round(b / 1024) + " KB";
        return Math.round(b) + " B";
    }
    function dauer(s: int): string {
        const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), sek = String(s % 60).padStart(2, "0");
        return h > 0 ? h + ":" + String(m).padStart(2, "0") + ":" + sek : m + ":" + sek;
    }
    function zahl(n: int): string {
        return n.toLocaleString(Qt.locale("de_DE"), "f", 0);
    }

    // ---- Hintergrundarbeit -----------------------------------------------------
    Process {
        id: sucher
        stdout: SplitParser {
            onRead: zeile => {
                let d;
                try { d = JSON.parse(zeile); } catch (e) { return; }
                if (d.typ === "seite") {
                    root.seiten = root.seiten.concat([d.titel]);
                    if (d.nr === 0) {
                        root.seitenUrl = d.url;
                        root.seitenTitel = d.titel;
                        root.ziel = (einstellung.zielOrdner || root.home + "/Downloads/Medienfang") + "/" + root.ordnerName(d.titel);
                        root.phase = "bereit";
                    }
                } else if (d.typ === "stand") {
                    root.seitenOffen = d.offen;
                } else if (d.typ === "fund") {
                    funde.append({ art: d.art, url: d.url, name: d.name, seite: d.seite || 0, pfad: "", bildchen: "", bildchenBreite: 0, dauer: 0, groesse: -1,
                                   breite: 0, hoehe: 0, doppelt: false, kaputt: false, grund: "", gewaehlt: false });
                    root.einordnen(funde.count - 1);
                    zaehlLater.restart();
                } else if (d.typ === "info" || d.typ === "kaputt") {
                    if (d.id >= funde.count) return;
                    if (d.typ === "kaputt") {
                        funde.setProperty(d.id, "kaputt", true);
                        funde.setProperty(d.id, "grund", d.grund);
                    } else {
                        funde.setProperty(d.id, "groesse", d.groesse);
                        if (d.pfad) funde.setProperty(d.id, "pfad", d.pfad);
                        if (d.bildchen) { funde.setProperty(d.id, "bildchen", d.bildchen);
                                          funde.setProperty(d.id, "bildchenBreite", d.bildchenBreite); funde.setProperty(d.id, "dauer", d.dauer); }
                        if (d.breite) { funde.setProperty(d.id, "breite", d.breite); funde.setProperty(d.id, "hoehe", d.hoehe); }
                        if (d.doppelt) funde.setProperty(d.id, "doppelt", true);
                    }
                    root.einordnen(d.id);
                    if (d.id === root.grossFund) root.grossDaten = funde.get(d.id);
                    zaehlLater.restart();
                } else if (d.typ === "ende") {
                    root.seitenUebrig = d.uebrig || 0;
                } else if (d.typ === "fehler") {
                    root.meldung = d.text;
                    root.phase = "fehler";
                }
            }
        }
        onExited: {
            root.suchtNoch = false;
            root.seitenOffen = 0;
            root.alleEinordnen();
            if (root.phase === "laden") {
                root.phase = root.angehalten ? "leer" : "fehler";
                root.meldung = root.meldung || "Medienfang konnte die Seite nicht lesen.";
            }
        }
    }
    // Viele Funde kurz hintereinander: einmal zaehlen statt je Zeile
    Timer { id: zaehlLater; interval: 120; onTriggered: root.zaehlen() }

    Process {
        id: worker
        stdout: SplitParser {
            onRead: zeile => {
                const p = zeile.split(" ");
                if (p[0] === "fortschritt") {
                    root.holI = +p[1]; root.holN = +p[2];
                    const teil = +p[4] > 0 ? +p[3] / +p[4] : 0;
                    root.holAnteil = (root.holI - 1 + teil) / Math.max(1, root.holN);
                    root.holName = p.slice(5).join(" ");
                } else if (p[0] === "fehlt") {
                    root.fehlen = root.fehlen.concat([p[1] + " – " + p.slice(2).join(" ")]);
                } else if (p[0] === "fertig") {
                    root.holAnteil = 1;
                    root.ergebnis = p.slice(2).join(" ");
                    root.meldung = (+p[1] === 1 ? "1 Datei" : p[1] + " Dateien") + " gespeichert"
                        + (root.fehlen.length ? " · " + root.fehlen.length + " nicht ladbar" : "");
                    root.phase = "fertig";
                }
            }
        }
        onExited: {
            if (root.phase === "holen") { root.phase = "fehler"; root.meldung = "Herunterladen abgebrochen."; }
        }
    }
    Process { id: oeffner }

    onArgumentChanged: if (argument) { adresse.text = argument; ladeSeite(argument); }
    Component.onCompleted: {
        if (argument) { adresse.text = argument; ladeSeite(argument); }
        else adresse.forceActiveFocus();
    }
    onActiveChanged: if (active) (phase === "leer" ? adresse : root).forceActiveFocus()

    // ---- Raster per Tastatur -----------------------------------------------------------
    function bewege(schritt: int): void {
        if (sicht.count === 0) return;
        tastatur = true;
        const v = raster.currentIndex < 0 ? 0 : Math.max(0, Math.min(sicht.count - 1, raster.currentIndex + schritt));
        raster.currentIndex = v;
        raster.zeige(v);
    }

    focus: true
    Keys.onPressed: event => {
        const strg = event.modifiers & Qt.ControlModifier;
        const k = event.key;
        if (grossSicht >= 0) {
            if (k === Qt.Key_Left) blaettern(-1);
            else if (k === Qt.Key_Right) blaettern(1);
            else if (k === Qt.Key_Space) umschalten(grossSicht);
            else if (k === Qt.Key_Escape || k === Qt.Key_Return || k === Qt.Key_Enter) schliesseGross(false);
            else if (strg && k === Qt.Key_S) herunterladen();
            else return;
            event.accepted = true;
            return;
        }
        if (strg && k === Qt.Key_L) { adresse.forceActiveFocus(); adresse.selectAll(); }
        else if (strg && k === Qt.Key_A) waehleAlle(true);
        else if (strg && k === Qt.Key_D) waehleAlle(false);
        else if (strg && k === Qt.Key_S) herunterladen();
        else if (strg && k === Qt.Key_O) oeffneOrdner();
        else if (k === Qt.Key_Left) bewege(-1);
        else if (k === Qt.Key_Right) bewege(1);
        else if (k === Qt.Key_Up) bewege(-raster.spalten);
        else if (k === Qt.Key_Down) bewege(raster.spalten);
        else if (k === Qt.Key_Space && raster.currentIndex >= 0) { tastatur = true; umschalten(raster.currentIndex); }
        else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && raster.currentIndex >= 0) oeffneGross(raster.currentIndex);
        else if (k === Qt.Key_1) filter = "alle";
        else if (k === Qt.Key_2) filter = "bild";
        else if (k === Qt.Key_3) filter = "video";
        else if (k === Qt.Key_Escape) closeRequested();
        else return;
        event.accepted = true;
    }

    // ---- Bausteine -----------------------------------------------------------------
    component Knopf: Item {
        id: knopf
        property string label: ""
        property bool primaer: false
        property bool aus: false
        signal geklickt()
        implicitWidth: knopfText.implicitWidth + Stil.sp(5)
        implicitHeight: 34
        opacity: aus ? 0.4 : 1
        scale: knopfMaus.pressed && !aus ? 0.96 : 1
        Behavior on scale { Feder { art: Stil.tippen; fein: true } }
        Behavior on opacity { NumberAnimation { duration: Stil.ms(160); easing.type: Easing.OutCubic } }
        Flaeche {
            anchors.fill: parent
            radius: Stil.r(10)
            farbe: knopf.primaer ? (knopfMaus.containsMouse && !knopf.aus ? Qt.lighter(Stil.accent, 1.12) : Stil.accent)
                                 : Stil.fill(knopfMaus.containsMouse && !knopf.aus ? 0.1 : 0.055)
        }
        Schrift {
            id: knopfText
            anchors.centerIn: parent
            text: knopf.label
            color: knopf.primaer ? Stil.bg : Stil.text
            font.weight: Font.DemiBold
            font.pixelSize: Stil.fs(13)
            font.features: { "tnum": 1 }
        }
        MouseArea {
            id: knopfMaus
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: knopf.aus ? Qt.ArrowCursor : Qt.PointingHandCursor
            onClicked: if (!knopf.aus) knopf.geklickt()
        }
    }

    component Wahl: Item {
        id: wahl
        property string label: ""
        property bool an: false
        property string hinweis: ""
        signal geklickt()
        implicitWidth: wahlText.implicitWidth + Stil.sp(4)
        implicitHeight: 28
        Flaeche {
            anchors.fill: parent
            radius: Stil.r(14)
            farbe: wahl.an ? Stil.alpha(Stil.accent, 0.22) : Stil.fill(wahlMaus.containsMouse ? 0.08 : 0.04)
        }
        Schrift {
            id: wahlText
            anchors.centerIn: parent
            text: wahl.label
            color: wahl.an ? Stil.accent : Stil.textMuted
            font.weight: wahl.an ? Font.DemiBold : Font.Normal
            font.pixelSize: Stil.fs(12)
            font.features: { "tnum": 1 }
        }
        MouseArea {
            id: wahlMaus
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: wahl.geklickt()
        }
        Hinweis { text: wahl.hinweis; zeigen: wahlMaus.containsMouse && wahl.hinweis !== "" }
    }

    // Erklaerung beim Darueberfahren: schwebt unter dem Element, kurz verzoegert
    component Hinweis: Item {
        id: hinweis
        property string text: ""
        property bool zeigen: false
        property bool sichtbar: false
        anchors.top: parent.bottom
        anchors.topMargin: Stil.sp(1.5)
        z: 50
        width: hinweisText.implicitWidth + Stil.sp(4)
        height: hinweisText.implicitHeight + Stil.sp(2)
        opacity: sichtbar ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Stil.ms(140); easing.type: Easing.OutCubic } }
        onZeigenChanged: if (zeigen) verzoegert.restart(); else { verzoegert.stop(); sichtbar = false; }
        Timer { id: verzoegert; interval: 450; onTriggered: hinweis.sichtbar = true }
        Flaeche { anchors.fill: parent; radius: Stil.r(8); farbe: Stil.surfaceAlt }
        Schrift {
            id: hinweisText
            anchors.centerIn: parent
            text: hinweis.text
            font.pixelSize: Stil.fs(11)
        }
    }

    // Haarlinie als Ring, analytisch geglaettet wie Flaeche
    component Ring: Shape {
        id: ring
        property real radius: 0
        property color farbe: Stil.accent
        property real staerke: 2
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: ring.staerke
            strokeColor: ring.farbe
            fillColor: "transparent"
            PathSvg {
                path: {
                    const o = ring.staerke / 2, w = ring.width - 2 * o, h = ring.height - 2 * o;
                    if (w <= 0 || h <= 0) return "M 0 0";
                    const r = Math.max(0, Math.min(ring.radius - o, w / 2, h / 2));
                    return "M " + (o + r) + " " + o + " H " + (o + w - r) + " A " + r + " " + r + " 0 0 1 " + (o + w) + " " + (o + r)
                         + " V " + (o + h - r) + " A " + r + " " + r + " 0 0 1 " + (o + w - r) + " " + (o + h)
                         + " H " + (o + r) + " A " + r + " " + r + " 0 0 1 " + o + " " + (o + h - r)
                         + " V " + (o + r) + " A " + r + " " + r + " 0 0 1 " + (o + r) + " " + o + " Z";
                }
            }
        }
    }

    // ================= Kopf + Adresse ================================================
    Kopf {
        id: kopf
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        opacity: root.grund
        titel: "Medienfang"
        untertitel: root.seitenTitel
        tasten: [["Strg L", "Adresse"], ["Strg A", "alle"], ["Strg S", "speichern"], ["Esc", "schließen"]]
    }

    Item {
        id: adressZeile
        opacity: root.grund
        anchors.top: kopf.bottom
        anchors.topMargin: Stil.sp(4)
        anchors.left: parent.left
        anchors.right: parent.right
        height: 40

        Flaeche {
            id: feld
            anchors.left: parent.left
            anchors.right: ladenKnopf.left
            anchors.rightMargin: Stil.sp(2)
            height: parent.height
            radius: Stil.r(12)
            farbe: Stil.fill(adresse.activeFocus ? 0.09 : 0.055)
        }
        Rectangle {   // Fokuslinie unten, waechst aus der Mitte
            anchors.horizontalCenter: feld.horizontalCenter
            anchors.bottom: feld.bottom
            width: adresse.activeFocus ? feld.width - 2 * Stil.r(12) : 0
            height: 2
            radius: 1
            color: Stil.accent
            Behavior on width { Feder { art: Stil.form } }
        }
        TextInput {
            id: adresse
            anchors.fill: feld
            anchors.leftMargin: Stil.sp(4)
            anchors.rightMargin: Stil.sp(4)
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            color: Stil.text
            selectionColor: Stil.alpha(Stil.accent, 0.45)
            selectedTextColor: Stil.text
            font.family: Stil.font
            font.pixelSize: Stil.fs(14)
            Keys.onReturnPressed: { root.ladeSeite(text); root.forceActiveFocus(); }
            Keys.onEnterPressed: { root.ladeSeite(text); root.forceActiveFocus(); }
            Keys.onEscapePressed: root.forceActiveFocus()
            Schrift {
                anchors.verticalCenter: parent.verticalCenter
                visible: !adresse.text
                text: "Adresse einer Seite einfügen …"
                color: Stil.textMuted
                opacity: 0.7
                font.pixelSize: Stil.fs(14)
            }
        }
        Knopf {
            id: ladenKnopf
            anchors.right: parent.right
            height: parent.height
            label: root.suchtNoch ? "Anhalten" : einstellung.ganz ? "Website laden" : "Seite laden"
            primaer: !root.suchtNoch
            aus: !root.suchtNoch && (!adresse.text.trim() || worker.running)
            onGeklickt: root.suchtNoch ? root.anhalten() : root.ladeSeite(adresse.text)
        }
    }

    // ================= Umfang + Stand ================================================
    Item {
        id: umfangZeile
        opacity: root.grund
        anchors.top: adressZeile.bottom
        anchors.topMargin: Stil.sp(3)
        anchors.left: parent.left
        anchors.right: parent.right
        height: 28
        z: 3

        Row {
            id: umfang
            spacing: Stil.sp(2)
            Wahl {
                label: "Nur diese Seite"
                an: !einstellung.ganz
                onGeklickt: einstellung.ganz = false
            }
            Wahl {
                label: "Ganze Website"
                an: einstellung.ganz
                hinweis: "Alle Seiten unter dieser Adresse: gleicher Server, gleicher Ordner"
                onGeklickt: einstellung.ganz = true
            }
            Row {
                visible: einstellung.ganz
                height: parent.height
                spacing: Stil.sp(1.5)
                leftPadding: Stil.sp(1)
                Schrift {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "bis"
                    color: Stil.textMuted
                    font.pixelSize: Stil.fs(12)
                }
                Item {
                    width: Math.max(44, grenze.contentWidth + Stil.sp(4))
                    height: parent.height
                    Flaeche {
                        anchors.fill: parent
                        radius: Stil.r(14)
                        farbe: Stil.fill(grenze.activeFocus ? 0.09 : 0.055)
                    }
                    TextInput {
                        id: grenze
                        anchors.fill: parent
                        horizontalAlignment: TextInput.AlignHCenter
                        verticalAlignment: TextInput.AlignVCenter
                        text: String(einstellung.maxSeiten)
                        validator: IntValidator { bottom: 1; top: 100000 }
                        color: Stil.text
                        selectionColor: Stil.alpha(Stil.accent, 0.45)
                        font.family: Stil.font
                        font.pixelSize: Stil.fs(12)
                        font.features: { "tnum": 1 }
                        onEditingFinished: if (acceptableInput) einstellung.maxSeiten = parseInt(text)
                        Keys.onReturnPressed: root.forceActiveFocus()
                        Keys.onEscapePressed: { text = String(einstellung.maxSeiten); root.forceActiveFocus(); }
                    }
                }
                Schrift {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Seiten"
                    color: Stil.textMuted
                    font.pixelSize: Stil.fs(12)
                }
            }
        }

        Schrift {
            anchors.left: umfang.right
            anchors.leftMargin: Stil.sp(4)
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideLeft
            font.pixelSize: Stil.fs(12)
            font.features: { "tnum": 1 }
            color: Stil.textMuted
            visible: root.phase !== "leer" && root.phase !== "fehler"
            readonly property int anzahl: root.nBild + root.nVideo
            readonly property string fundText: anzahl === 1 ? "1 Fund" : root.zahl(anzahl) + " Funde"
            text: root.phase === "laden" ? "Lese die Seite …"
                : root.suchtNoch && root.seitenOffen > 0
                  ? root.zahl(root.seiten.length) + " Seiten gelesen · " + root.zahl(root.seitenOffen) + " offen · " + fundText
                : root.suchtNoch ? fundText + " · Vorschauen laden …"
                : (root.seiten.length > 1 ? root.zahl(root.seiten.length) + " Seiten · " : "") + fundText
                  + (root.seitenUebrig > 0 ? " · Grenze erreicht, " + root.zahl(root.seitenUebrig) + " Seiten nicht gelesen" : "")
                  + (root.angehalten ? " · angehalten" : "")
        }
    }

    // ================= Filter ======================================================
    Item {
        id: leiste
        anchors.top: umfangZeile.bottom
        anchors.topMargin: Stil.sp(2)
        anchors.left: parent.left
        anchors.right: parent.right
        height: 28
        z: 2
        opacity: (funde.count > 0 ? 1 : 0) * root.grund
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Stil.ms(200); easing.type: Easing.OutCubic } }

        Row {
            spacing: Stil.sp(2)
            Wahl { label: "Alle  " + root.zahl(root.nBild + root.nVideo); an: root.filter === "alle"; onGeklickt: root.filter = "alle" }
            Wahl { label: "Bilder  " + root.zahl(root.nBild); an: root.filter === "bild"; onGeklickt: root.filter = "bild" }
            Wahl { label: "Videos  " + root.zahl(root.nVideo); an: root.filter === "video"; onGeklickt: root.filter = "video" }
            Item { width: Stil.sp(2); height: 1 }
            Wahl {
                label: "Kleine ausblenden"
                an: einstellung.kleineAus
                hinweis: "Symbole und Bildchen unter 120 px"
                onGeklickt: einstellung.kleineAus = !einstellung.kleineAus
            }
        }
        Row {
            anchors.right: parent.right
            spacing: Stil.sp(2)
            Wahl { label: "Alle wählen"; onGeklickt: root.waehleAlle(true) }
            Wahl { label: "Keine"; onGeklickt: root.waehleAlle(false) }
        }
    }

    // ================= Raster ======================================================
    DelegateModel {
        id: sicht
        model: funde
        groups: [DelegateModelGroup { id: sichtbarGruppe; name: "sichtbar"; includeByDefault: false }]
        filterOnGroup: "sichtbar"
        delegate: Item {
            id: kachel
            required property int index          // Platz im Raster
            required property string art
            required property string name
            required property string pfad
            required property string bildchen    // Standbild eines Videos
            required property int dauer
            required property real groesse
            required property int breite
            required property int hoehe
            required property bool gewaehlt
            readonly property bool fokus: root.tastatur && raster.currentIndex === index
            readonly property bool offenGross: root.grossSicht === index

            width: raster.cellWidth
            height: raster.cellHeight

            Item {
                id: karte
                anchors.fill: parent
                anchors.margins: Stil.sp(1.5)
                scale: kachelMaus.pressed ? 0.97 : 1
                opacity: kachel.offenGross ? 0 : 1   // das Bild ist gerade in der Grossansicht
                Behavior on scale { Feder { art: Stil.tippen; fein: true } }

                // Auswahlring konzentrisch um das Bild, Tastaturfokus eine Stufe weiter aussen
                Ring {
                    x: -5; y: -5
                    width: bild.width + 10
                    height: bild.height + 10
                    radius: Stil.r(12) + 5
                    opacity: kachel.gewaehlt ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Stil.ms(160); easing.type: Easing.OutCubic } }
                }
                Ring {
                    x: kachel.gewaehlt ? -9 : -5; y: x
                    width: bild.width - 2 * x
                    height: bild.height - 2 * x
                    radius: Stil.r(12) - x
                    staerke: 1.5
                    farbe: Stil.text
                    opacity: kachel.fokus ? 0.7 : 0
                    Behavior on opacity { NumberAnimation { duration: Stil.ms(120) } }
                }

                ClippingRectangle {
                    id: bild
                    width: parent.width
                    height: parent.height - unterschrift.height - Stil.sp(1.5)
                    radius: Stil.r(12)
                    color: Stil.fill(0.05)
                    antialiasing: true

                    Image {
                        id: vorschau
                        // Fotos fuellen die Kachel; Logos, SVGs und Bildchen kleiner als
                        // die Kachel stehen ganz und mit Luft darin
                        readonly property bool ganz: /\.svg$/i.test(kachel.name)
                            || kachel.breite > 0 && kachel.breite < raster.cellWidth
                        anchors.fill: parent
                        anchors.margins: ganz ? Stil.sp(4) : 0
                        source: kachel.pfad || kachel.bildchen ? "file://" + (kachel.pfad || kachel.bildchen) : ""
                        sourceSize.width: Math.ceil(raster.cellWidth * 1.5)
                        fillMode: ganz ? Image.PreserveAspectFit : Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        smooth: true
                        mipmap: true
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Stil.ms(220); easing.type: Easing.OutCubic } }
                    }
                    Rectangle {   // Hover: sanftes Aufhellen
                        anchors.fill: parent
                        color: Stil.fill(1)
                        opacity: kachelMaus.containsMouse ? 0.06 : 0
                        Behavior on opacity { NumberAnimation { duration: Stil.ms(140) } }
                    }
                    Column {
                        anchors.centerIn: parent
                        visible: vorschau.status !== Image.Ready
                        spacing: Stil.sp(1)
                        Schrift {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: kachel.art === "video" ? "󰕧" : (vorschau.status === Image.Error ? "󰋩" : "")
                            color: kachel.art === "video" ? Stil.accent : Stil.textMuted
                            font.family: Stil.mono
                            font.pixelSize: Stil.fs(30)
                        }
                        Schrift {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: kachel.art === "video" ? (kachel.name.split(".").pop().toUpperCase() + "-Video")
                                : vorschau.status === Image.Error ? "keine Vorschau" : "lädt …"
                            color: Stil.textMuted
                            font.pixelSize: Stil.fs(11)
                        }
                    }
                }

                MouseArea {
                    id: kachelMaus
                    anchors.fill: bild
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: maus => {
                        root.tastatur = false;
                        raster.currentIndex = kachel.index;
                        if (maus.button === Qt.RightButton) root.oeffneGross(kachel.index);
                        else if (maus.modifiers & Qt.ShiftModifier) root.bereich(kachel.index);
                        else root.umschalten(kachel.index);
                    }
                }

                // Lupe oben links: Grossansicht
                Item {
                    anchors.left: bild.left
                    anchors.top: bild.top
                    anchors.margins: Stil.sp(2)
                    width: 24; height: 24
                    opacity: kachelMaus.containsMouse || lupeMaus.containsMouse ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: Stil.ms(140); easing.type: Easing.OutCubic } }
                    Flaeche {
                        anchors.fill: parent
                        radius: Stil.r(12)
                        farbe: Stil.alpha(Stil.bg, lupeMaus.containsMouse ? 0.9 : 0.7)
                    }
                    Schrift {
                        anchors.centerIn: parent
                        text: "󰁌"
                        font.family: Stil.mono
                        font.pixelSize: Stil.fs(13)
                    }
                    MouseArea {
                        id: lupeMaus
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { raster.currentIndex = kachel.index; root.oeffneGross(kachel.index); }
                    }
                }

                // Video: Marke mit Laenge unten links
                Item {
                    visible: kachel.art === "video" && vorschau.status === Image.Ready
                    anchors.left: bild.left
                    anchors.bottom: bild.bottom
                    anchors.margins: Stil.sp(2)
                    width: videoMarke.implicitWidth + Stil.sp(3)
                    height: 22
                    Flaeche { anchors.fill: parent; radius: Stil.r(11); farbe: Stil.alpha(Stil.bg, 0.75) }
                    Schrift {
                        id: videoMarke
                        anchors.centerIn: parent
                        text: "󰕧 " + (kachel.dauer > 0 ? root.dauer(kachel.dauer) : "Video")
                        font.pixelSize: Stil.fs(11)
                        font.features: { "tnum": 1 }
                    }
                }

                // Haken oben rechts
                Item {
                    anchors.right: bild.right
                    anchors.top: bild.top
                    anchors.margins: Stil.sp(2)
                    width: 22; height: 22
                    opacity: kachel.gewaehlt ? 1 : (kachelMaus.containsMouse ? 0.85 : 0)
                    scale: kachel.gewaehlt ? 1 : 0.8
                    Behavior on opacity { NumberAnimation { duration: Stil.ms(140); easing.type: Easing.OutCubic } }
                    Behavior on scale { Feder { art: Stil.tippen; fein: true } }
                    Flaeche {
                        anchors.fill: parent
                        radius: Stil.r(11)
                        farbe: kachel.gewaehlt ? Stil.accent : Stil.alpha(Stil.bg, 0.7)
                    }
                    Schrift {
                        anchors.centerIn: parent
                        text: "󰄬"
                        font.family: Stil.mono
                        font.pixelSize: Stil.fs(13)
                        color: kachel.gewaehlt ? Stil.bg : Stil.text
                    }
                }

                Row {
                    id: unterschrift
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: root.unterschriftHoehe
                    spacing: Stil.sp(2)
                    Schrift {
                        width: parent.width - info.width - parent.spacing
                        text: kachel.name
                        elide: Text.ElideMiddle
                        font.pixelSize: Stil.fs(12)
                        color: kachel.gewaehlt ? Stil.text : Stil.textMuted
                    }
                    Schrift {
                        id: info
                        text: (kachel.breite ? kachel.breite + "×" + kachel.hoehe + "  " : "") + root.groesse(kachel.groesse)
                        font.pixelSize: Stil.fs(11)
                        font.features: { "tnum": 1 }
                        color: Stil.textMuted
                        opacity: 0.8
                    }
                }
            }
        }
    }

    GridView {
        id: raster
        anchors.top: leiste.bottom
        anchors.topMargin: Stil.sp(3)
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: fuss.top
        anchors.bottomMargin: Stil.sp(3)
        anchors.leftMargin: -Stil.sp(1.5)
        anchors.rightMargin: -Stil.sp(1.5)
        clip: true
        opacity: root.grund
        // Weiche Raender ueber den eigenen Layer: das Raster bleibt sichtbar und
        // damit klickbar (ein unsichtbares Item bekommt keine Maus)
        layer.enabled: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: randMaske
            maskThresholdMin: 0.5   // mit Spread 1: weicher Verlauf ueber die ganze Maskenhoehe
            maskSpreadAtMin: 1
        }
        model: sicht
        currentIndex: -1
        highlightFollowsCurrentItem: false
        readonly property int spalten: Math.max(2, Math.floor(width / 190))
        cellWidth: Math.floor(width / spalten)
        cellHeight: Math.round((cellWidth - Stil.sp(3)) * 0.75) + root.unterschriftHoehe + Stil.sp(4.5)
        cacheBuffer: cellHeight * 2
        boundsBehavior: Flickable.StopAtBounds
        reuseItems: true

        readonly property real maxY: Math.max(originY, originY + contentHeight - height)
        property real zielY: 0
        NumberAnimation { id: rollen; target: raster; property: "contentY"; duration: Stil.ms(260); easing.type: Easing.OutCubic }
        function rolleNach(y: real): void {
            zielY = Math.max(originY, Math.min(maxY, y));
            rollen.stop(); rollen.from = contentY; rollen.to = zielY; rollen.start();
        }
        // Platz v ganz ins Bild holen, weich statt springend
        function zeige(v: int): void {
            const oben = originY + Math.floor(v / spalten) * cellHeight;
            if (oben < contentY) rolleNach(oben);
            else if (oben + cellHeight > contentY + height) rolleNach(oben + cellHeight - height);
        }
        // Mausrad weich und genau: eine Rastung = ein Stueck Kachelzeile mit Kurve
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const dy = event.angleDelta.y;
                if (Math.abs(dy) >= 100) {
                    raster.rolleNach((rollen.running ? raster.zielY : raster.contentY) - dy / 120 * raster.cellHeight * 0.6);
                } else {
                    rollen.stop();
                    raster.contentY = Math.max(raster.originY, Math.min(raster.maxY, raster.contentY - (event.pixelDelta.y || dy)));
                }
            }
        }
    }
    // Maske fuer die weichen Rasterraender: der Grund gehoert dem Gastgeber,
    // darum Deckkraft-Maske statt Farbverlauf
    Item {
        id: randMaske
        anchors.fill: raster
        visible: false
        layer.enabled: true
        readonly property real rand: Math.min(0.5, Stil.sp(6) / Math.max(1, height))
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: raster.atYBeginning ? "black" : "transparent" }
                GradientStop { position: randMaske.rand; color: "black" }
                GradientStop { position: 1 - randMaske.rand; color: "black" }
                GradientStop { position: 1; color: raster.atYEnd ? "black" : "transparent" }
            }
        }
    }

    // ---- Leere, Laden, Fehler ------------------------------------------------------
    Column {
        anchors.centerIn: raster
        width: Math.min(raster.width - Stil.sp(8), 460)
        spacing: Stil.sp(2)
        visible: sicht.count === 0 && root.phase !== "holen"
        Schrift {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.phase === "laden" ? (einstellung.ganz ? "Lese die Website …" : "Lese die Seite …")
                : root.phase === "fehler" ? root.meldung
                : root.phase === "leer" ? "Gerade ist es still"
                : root.suchtNoch ? "Suche nach Bildern und Videos …"
                : funde.count ? "Nichts in dieser Auswahl" : "Keine Bilder oder Videos gefunden"
            color: root.phase === "fehler" ? root.hot : Stil.text
            font.family: Stil.displayFont
            font.weight: Font.DemiBold
            font.pixelSize: Stil.fs(18)
            wrapMode: Text.Wrap
        }
        Schrift {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            color: Stil.textMuted
            font.pixelSize: Stil.fs(13)
            text: root.phase === "leer" ? "Füge oben die Adresse einer Seite ein und drücke Enter. Mit „Ganze Website“ liest Medienfang auch alle Unterseiten."
                : root.phase === "fehler" ? (/warten/.test(root.meldung) ? "Die Seite bremst gerade. In einer Minute noch einmal laden."
                  : "Stimmt die Adresse? Manche Seiten lassen nur Browser herein.")
                : root.phase === "bereit" && !root.suchtNoch && funde.count === 0
                  ? "Vielleicht baut die Seite ihre Bilder erst per JavaScript auf – das liest Medienfang nicht."
                : root.phase === "bereit" && !root.suchtNoch ? "Schalte oben einen anderen Filter ein." : ""
        }
    }

    // ================= Fuss: Ziel, Fortschritt, Herunterladen ============================
    Item {
        id: fuss
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 40
        opacity: (funde.count > 0 || root.phase === "fertig" ? 1 : 0) * root.grund
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Stil.ms(200); easing.type: Easing.OutCubic } }

        // Ziel (bearbeitbar) bzw. Fortschritt
        Item {
            anchors.left: parent.left
            anchors.right: fussKnoepfe.left
            anchors.rightMargin: Stil.sp(4)
            height: parent.height

            Schrift {
                id: zielLabel
                visible: root.phase !== "holen"
                anchors.verticalCenter: parent.verticalCenter
                text: root.phase === "fertig" ? "󰄬" : "Ziel"
                color: root.phase === "fertig" ? Stil.accent : Stil.textMuted
                font.family: root.phase === "fertig" ? Stil.mono : Stil.font
                font.pixelSize: Stil.fs(12)
            }
            TextInput {
                visible: root.phase !== "holen" && root.phase !== "fertig"
                anchors.left: zielLabel.right
                anchors.leftMargin: Stil.sp(2)
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                clip: true
                text: root.ziel
                onTextEdited: root.ziel = text
                color: Stil.text
                selectionColor: Stil.alpha(Stil.accent, 0.45)
                font.family: Stil.font
                font.pixelSize: Stil.fs(12)
                Keys.onReturnPressed: root.forceActiveFocus()
                Keys.onEscapePressed: root.forceActiveFocus()
            }
            Schrift {
                visible: root.phase === "fertig"
                anchors.left: zielLabel.right
                anchors.leftMargin: Stil.sp(2)
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.meldung + "  →  " + root.ergebnis.replace(root.home, "~")
                elide: Text.ElideMiddle
                font.pixelSize: Stil.fs(12)
            }
            Column {
                visible: root.phase === "holen"
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Schrift {
                    width: parent.width
                    text: root.holI + " von " + root.holN + "  ·  " + root.holName
                    elide: Text.ElideMiddle
                    font.pixelSize: Stil.fs(12)
                    font.features: { "tnum": 1 }
                    color: Stil.textMuted
                }
                Item {
                    width: parent.width
                    height: 4
                    Flaeche { anchors.fill: parent; radius: 2; farbe: Stil.fill(0.08) }
                    Flaeche {
                        height: parent.height
                        radius: 2
                        farbe: Stil.accent
                        width: Math.max(height, parent.width * root.holAnteil)
                        Behavior on width { Feder { art: Stil.gleiten } }
                    }
                }
            }
        }

        Row {
            id: fussKnoepfe
            anchors.right: parent.right
            height: parent.height
            spacing: Stil.sp(2)
            Knopf {
                height: parent.height
                visible: root.phase === "fertig"
                label: "Ordner öffnen"
                onGeklickt: root.oeffneOrdner()
            }
            Knopf {
                height: parent.height
                primaer: true
                aus: root.nGewaehlt === 0 || root.phase === "holen" || root.phase === "laden"
                label: root.nGewaehlt === 0 ? "Nichts ausgewählt"
                    : root.zahl(root.nGewaehlt) + " herunterladen" + (root.gewaehltBytes > 0 ? "  ·  " + root.groesse(root.gewaehltBytes) : "")
                onGeklickt: root.herunterladen()
            }
        }
    }

    // ================= Grossansicht =====================================================
    // Waechst aus der Kachel und kehrt dorthin zurueck; Pfeile blaettern durch das,
    // was das Raster gerade zeigt, Leertaste waehlt.
    property int grossSicht: -1           // Platz im Raster, -1 = zu
    property int grossFund: -1
    property var grossDaten: null
    property bool grossZu: false          // schliesst gerade (Rueckflug zur Kachel)
    property bool grossAnim: false
    property var grossRect: ({ x: 0, y: 0, w: 0, h: 0 })

    function kachelRect(v: int): var {
        const it = raster.itemAtIndex(v);
        if (!it) return null;
        const p = it.mapToItem(root, Stil.sp(1.5), Stil.sp(1.5));
        return { x: p.x, y: p.y, w: raster.cellWidth - Stil.sp(3),
                 h: raster.cellHeight - Stil.sp(3) - unterschriftHoehe - Stil.sp(1.5) };
    }
    function zielRect(): var {
        const fw = grossFlaeche.width, fh = grossFlaeche.height;
        const bereit = grossBild.status === Image.Ready && grossBild.implicitHeight > 0;
        let a = bereit ? grossBild.implicitWidth / grossBild.implicitHeight
              : grossDaten && grossDaten.hoehe > 0 ? grossDaten.breite / grossDaten.hoehe : 0;
        if (a <= 0) a = 16 / 9;
        let w = fw, h = fw / a;
        if (h > fh) { h = fh; w = fh * a; }
        // Nie unscharf hochziehen: Pixelbilder hoechstens in Originalgroesse,
        // Videos in der Groesse ihres Standbilds
        const svg = grossDaten && /\.svg$/i.test(grossDaten.name);
        const natur = !grossDaten || svg ? 0
            : grossDaten.art === "bild" ? (grossDaten.breite || (bereit ? grossBild.implicitWidth : 0))
            : grossDaten.bildchenBreite;
        if (natur > 0 && w > natur) { w = natur; h = natur / a; }
        return { x: grossFlaeche.x + (fw - w) / 2, y: grossFlaeche.y + (fh - h) / 2, w: w, h: h };
    }
    function oeffneGross(v: int): void {
        const i = fundVon(v);
        if (i < 0) return;
        schliessTimer.stop();
        grossAnim = false;
        grossSicht = v;
        grossFund = i;
        grossDaten = funde.get(i);
        grossZu = false;
        grossRect = kachelRect(v) || zielRect();
        root.forceActiveFocus();
        Qt.callLater(() => { root.grossAnim = true; root.grossRect = root.zielRect(); });
    }
    function blaettern(schritt: int): void {
        const v = grossSicht + schritt;
        if (v < 0 || v >= sicht.count) return;
        grossSicht = v;
        grossFund = fundVon(v);
        grossDaten = funde.get(grossFund);
        raster.currentIndex = v;
        raster.zeige(v);
        grossRect = zielRect();
    }
    function schliesseGross(sofort: bool): void {
        if (grossSicht < 0) return;
        if (sofort) { grossSicht = -1; grossFund = -1; grossDaten = null; grossZu = false; return; }
        raster.currentIndex = grossSicht;
        const t = kachelRect(grossSicht);
        grossZu = true;
        if (t) grossRect = t;
        schliessTimer.restart();
    }
    Timer {
        id: schliessTimer
        interval: Stil.ms(200)
        onTriggered: { root.grossSicht = -1; root.grossFund = -1; root.grossDaten = null; root.grossZu = false; }
    }

    Item {
        id: gross
        anchors.fill: parent
        z: 20
        visible: root.grossSicht >= 0
        readonly property bool offen: root.grossSicht >= 0 && !root.grossZu
        readonly property bool video: !!root.grossDaten && root.grossDaten.art === "video"

        MouseArea {   // Klick daneben schliesst
            anchors.fill: parent
            onClicked: root.schliesseGross(false)
        }

        Item {   // Platz fuer das Bild zwischen Kopf und Leiste
            id: grossFlaeche
            y: grossKopf.height + Stil.sp(3)
            width: parent.width
            height: parent.height - y - grossLeiste.height - Stil.sp(4)
            onWidthChanged: if (gross.offen) root.grossRect = root.zielRect()
            onHeightChanged: if (gross.offen) root.grossRect = root.zielRect()
        }

        ClippingRectangle {
            id: rahmen
            x: root.grossRect.x
            y: root.grossRect.y
            width: root.grossRect.w
            height: root.grossRect.h
            radius: Stil.r(12)
            color: Stil.fill(0.05)
            antialiasing: true
            opacity: root.grossZu ? 0 : 1
            Behavior on x { enabled: root.grossAnim; Feder { art: root.grossZu ? Stil.tippen : Stil.form } }
            Behavior on y { enabled: root.grossAnim; Feder { art: root.grossZu ? Stil.tippen : Stil.form } }
            Behavior on width { enabled: root.grossAnim; Feder { art: root.grossZu ? Stil.tippen : Stil.form } }
            Behavior on height { enabled: root.grossAnim; Feder { art: root.grossZu ? Stil.tippen : Stil.form } }
            Behavior on opacity { NumberAnimation { duration: Stil.ms(160); easing.type: Easing.OutCubic } }

            Image {
                id: grossBild
                anchors.fill: parent
                readonly property string datei: root.grossDaten ? root.grossDaten.pfad || root.grossDaten.bildchen : ""
                source: datei ? "file://" + datei : ""
                sourceSize: Qt.size(Math.ceil(grossFlaeche.width * 1.5), Math.ceil(grossFlaeche.height * 1.5))
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                smooth: true
                mipmap: true
                onStatusChanged: if (status === Image.Ready && gross.offen) root.grossRect = root.zielRect()
            }
            Schrift {   // Video ohne Standbild
                anchors.centerIn: parent
                visible: gross.video && grossBild.status !== Image.Ready
                text: "󰕧"
                color: Stil.accent
                font.family: Stil.mono
                font.pixelSize: Stil.fs(48)
            }
            MouseArea {   // Klick aufs Bild waehlt es
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.umschalten(root.grossSicht)
            }
        }
        Ring {   // Auswahl auch hier sichtbar
            x: rahmen.x - 5; y: rahmen.y - 5
            width: rahmen.width + 10
            height: rahmen.height + 10
            radius: Stil.r(12) + 5
            opacity: rahmen.opacity * (root.grossDaten && root.grossDaten.gewaehlt ? 1 : 0)
        }

        Item {
            anchors.fill: parent
            opacity: gross.offen ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Stil.ms(gross.offen ? 260 : 120); easing.type: Easing.OutCubic } }

            Kopf {
                id: grossKopf
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                titel: root.zahl(root.grossSicht + 1) + " von " + root.zahl(sicht.count)
                untertitel: root.grossDaten ? "auf: " + (root.seiten[root.grossDaten.seite] || root.seitenTitel) : ""
                tasten: [["← →", "blättern"], ["Leertaste", "wählen"], ["Esc", "zurück"]]
            }

            Item {
                id: grossLeiste
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 40
                Column {
                    anchors.left: parent.left
                    anchors.right: grossKnoepfe.left
                    anchors.rightMargin: Stil.sp(4)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Schrift {
                        width: parent.width
                        text: root.grossDaten ? root.grossDaten.name : ""
                        elide: Text.ElideMiddle
                        font.weight: Font.DemiBold
                        font.pixelSize: Stil.fs(13)
                    }
                    Schrift {
                        width: parent.width
                        elide: Text.ElideRight
                        color: Stil.textMuted
                        font.pixelSize: Stil.fs(11)
                        font.features: { "tnum": 1 }
                        text: !root.grossDaten ? "" : [
                                gross.video ? "Video" : "",
                                root.grossDaten.breite ? root.grossDaten.breite + " × " + root.grossDaten.hoehe + " px" : "",
                                root.grossDaten.dauer > 0 ? root.dauer(root.grossDaten.dauer) : "",
                                root.groesse(root.grossDaten.groesse),
                                gross.video ? (root.grossDaten.bildchen ? "Standbild" : "kein Standbild") : ""
                            ].filter(t => t).join("  ·  ")
                    }
                }
                Row {
                    id: grossKnoepfe
                    anchors.right: parent.right
                    height: parent.height
                    spacing: Stil.sp(2)
                    Knopf {
                        height: parent.height
                        label: "‹"
                        aus: root.grossSicht <= 0
                        onGeklickt: root.blaettern(-1)
                    }
                    Knopf {
                        height: parent.height
                        label: "›"
                        aus: root.grossSicht >= sicht.count - 1
                        onGeklickt: root.blaettern(1)
                    }
                    Knopf {
                        height: parent.height
                        primaer: !!root.grossDaten && root.grossDaten.gewaehlt
                        label: root.grossDaten && root.grossDaten.gewaehlt ? "󰄬  Ausgewählt" : "Auswählen"
                        onGeklickt: root.umschalten(root.grossSicht)
                    }
                }
            }
        }
    }
}
