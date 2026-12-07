pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import QtQml.Models
import Quickshell
import Quickshell.Io
import Quickshell.Widgets

// Medienfang: Adresse einer Seite laden, gefundene Bilder und Videos als Raster
// zeigen, auswaehlen, herunterladen. Die Arbeit macht medienfang.py (nur
// Python-Bordmittel): Seite lesen, Vorschauen in den Cache holen, kopieren
// bzw. laden. Ohne eigenen Grund - den malt der Gastgeber (Vertrag.md).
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

    // ---- Zustand ---------------------------------------------------------------
    // phase: leer laden bereit holen fertig fehler
    property string phase: "leer"
    property string meldung: ""
    property string seitenUrl: ""
    property string seitenTitel: ""
    property bool suchtNoch: false        // Vorschauen laufen noch ein
    property string filter: "alle"        // alle | bild | video
    property bool kleineAus: true         // Symbole, Zaehlpixel ausblenden
    property string ziel: ""
    property int nBild: 0
    property int nVideo: 0
    property int nGewaehlt: 0
    property real gewaehltBytes: 0
    property int nKaputt: 0
    property int holI: 0
    property int holN: 0
    property real holAnteil: 0
    property string holName: ""
    property var fehlen: []
    property string ergebnis: ""

    ListModel { id: funde }

    function ladeSeite(adresse: string): void {
        adresse = adresse.trim();
        if (!adresse || worker.running) return;
        sucher.running = false;
        funde.clear();
        nBild = 0; nVideo = 0; nGewaehlt = 0; gewaehltBytes = 0; nKaputt = 0;
        seitenTitel = ""; meldung = ""; ergebnis = ""; fehlen = [];
        phase = "laden";
        suchtNoch = true;
        sucher.command = [py, "-I", tool, "suchen", adresse, cache];
        sucher.running = true;
    }

    function sichtbar(e: var): bool {
        if (e.doppelt) return false;
        if (e.art === "bild" && (e.kaputt || !e.pfad && e.groesse < 0 && !suchtNoch)) return false;
        if (kleineAus && e.art === "bild" && e.breite > 0 && Math.max(e.breite, e.hoehe) < 120) return false;
        return filter === "alle" || e.art === filter;
    }
    function einordnen(i: int): void {
        const it = sicht.items.get(i);
        it.inSichtbar = sichtbar(funde.get(i));
    }
    function alleEinordnen(): void {
        for (let i = 0; i < funde.count; i++) einordnen(i);
        zaehlen();
    }
    onFilterChanged: alleEinordnen()
    onKleineAusChanged: alleEinordnen()

    // Zaehlt nur, was man sieht: verborgene Auswahl laedt nicht still mit
    function zaehlen(): void {
        let b = 0, v = 0, g = 0, bytes = 0, k = 0;
        for (let i = 0; i < funde.count; i++) {
            const e = funde.get(i);
            if (e.kaputt && e.art === "bild") k++;
            const s = !e.doppelt && !(e.art === "bild" && e.kaputt)
                && !(kleineAus && e.art === "bild" && e.breite > 0 && Math.max(e.breite, e.hoehe) < 120);
            if (!s) continue;
            if (e.art === "bild") b++; else v++;
            if (e.gewaehlt && sicht.items.get(i).inSichtbar) { g++; bytes += Math.max(0, e.groesse); }
        }
        nBild = b; nVideo = v; nGewaehlt = g; gewaehltBytes = bytes; nKaputt = k;
    }

    function waehleAlle(an: bool): void {
        for (let i = 0; i < funde.count; i++)
            if (sicht.items.get(i).inSichtbar) funde.setProperty(i, "gewaehlt", an);
        zaehlen();
    }
    function umschalten(i: int): void {
        funde.setProperty(i, "gewaehlt", !funde.get(i).gewaehlt);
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

    function groesse(b: real): string {
        if (b < 0) return "";
        if (b >= 1073741824) return (b / 1073741824).toLocaleString(Qt.locale("de_DE"), "f", 1) + " GB";
        if (b >= 1048576) return (b / 1048576).toLocaleString(Qt.locale("de_DE"), "f", 1) + " MB";
        if (b >= 1024) return Math.round(b / 1024) + " KB";
        return Math.round(b) + " B";
    }

    // ---- Hintergrundarbeit -----------------------------------------------------
    Process {
        id: sucher
        stdout: SplitParser {
            onRead: zeile => {
                let d;
                try { d = JSON.parse(zeile); } catch (e) { return; }
                if (d.typ === "seite") {
                    root.seitenUrl = d.url;
                    root.seitenTitel = d.titel;
                    root.ziel = root.home + "/Downloads/Medienfang/" + root.ordnerName(d.titel);
                    root.phase = "bereit";
                } else if (d.typ === "fund") {
                    funde.append({ art: d.art, url: d.url, name: d.name, pfad: "", groesse: -1,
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
                        if (d.breite) { funde.setProperty(d.id, "breite", d.breite); funde.setProperty(d.id, "hoehe", d.hoehe); }
                        if (d.doppelt) funde.setProperty(d.id, "doppelt", true);
                    }
                    root.einordnen(d.id);
                    zaehlLater.restart();
                } else if (d.typ === "ende") {
                    root.suchtNoch = false;
                    root.alleEinordnen();
                } else if (d.typ === "fehler") {
                    root.suchtNoch = false;
                    root.meldung = d.text;
                    root.phase = "fehler";
                }
            }
        }
        onExited: code => {
            root.suchtNoch = false;
            if (root.phase === "laden") { root.phase = "fehler"; root.meldung = root.meldung || "Medienfang konnte die Seite nicht lesen."; }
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
        onExited: code => {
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

    // ---- Tastatur ----------------------------------------------------------------
    focus: true
    Keys.onPressed: event => {
        const strg = event.modifiers & Qt.ControlModifier;
        const k = event.key;
        if (strg && k === Qt.Key_L) { adresse.forceActiveFocus(); adresse.selectAll(); }
        else if (strg && k === Qt.Key_A) waehleAlle(true);
        else if (strg && k === Qt.Key_D) waehleAlle(false);
        else if (strg && k === Qt.Key_S) herunterladen();
        else if (strg && k === Qt.Key_O && ergebnis) { oeffner.command = ["xdg-open", ergebnis]; oeffner.running = true; }
        else if (!strg && k === Qt.Key_1) filter = "alle";
        else if (!strg && k === Qt.Key_2) filter = "bild";
        else if (!strg && k === Qt.Key_3) filter = "video";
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
        scale: knopfTap.pressed && !aus ? 0.96 : 1
        Behavior on scale { Feder { art: Stil.tippen; fein: true } }
        Behavior on opacity { NumberAnimation { duration: Stil.ms(160); easing.type: Easing.OutCubic } }
        Flaeche {
            anchors.fill: parent
            radius: Stil.r(10)
            farbe: knopf.primaer ? (knopfHover.hovered && !knopf.aus ? Qt.lighter(Stil.accent, 1.12) : Stil.accent)
                                 : Stil.fill(knopfHover.hovered && !knopf.aus ? 0.1 : 0.055)
        }
        Schrift {
            id: knopfText
            anchors.centerIn: parent
            text: knopf.label
            color: knopf.primaer ? Stil.bg : Stil.text
            font.weight: Font.DemiBold
            font.pixelSize: Stil.fs(13)
        }
        HoverHandler { id: knopfHover; cursorShape: knopf.aus ? Qt.ArrowCursor : Qt.PointingHandCursor }
        TapHandler { id: knopfTap; onTapped: if (!knopf.aus) knopf.geklickt() }
    }

    // Haarlinie als Ring, analytisch geglaettet wie Flaeche
    component Ring: Shape {
        id: ring
        property real radius: 0
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: 2
            strokeColor: Stil.accent
            fillColor: "transparent"
            PathSvg {
                path: {
                    const w = ring.width - 2, h = ring.height - 2;
                    if (w <= 0 || h <= 0) return "M 0 0";
                    const r = Math.max(0, Math.min(ring.radius - 1, w / 2, h / 2));
                    return "M " + (1 + r) + " 1 H " + (1 + w - r) + " A " + r + " " + r + " 0 0 1 " + (1 + w) + " " + (1 + r)
                         + " V " + (1 + h - r) + " A " + r + " " + r + " 0 0 1 " + (1 + w - r) + " " + (1 + h)
                         + " H " + (1 + r) + " A " + r + " " + r + " 0 0 1 1 " + (1 + h - r)
                         + " V " + (1 + r) + " A " + r + " " + r + " 0 0 1 " + (1 + r) + " 1 Z";
                }
            }
        }
    }

    component Wahl: Item {
        id: wahl
        property string label: ""
        property bool an: false
        signal geklickt()
        implicitWidth: wahlText.implicitWidth + Stil.sp(4)
        implicitHeight: 28
        Flaeche {
            anchors.fill: parent
            radius: Stil.r(14)
            farbe: wahl.an ? Stil.alpha(Stil.accent, 0.22) : Stil.fill(wahlHover.hovered ? 0.08 : 0.04)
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
        HoverHandler { id: wahlHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: wahl.geklickt() }
    }

    // ================= Kopf + Adresse ================================================
    Kopf {
        id: kopf
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        titel: "Medienfang"
        untertitel: root.seitenTitel
        tasten: [["Strg L", "Adresse"], ["Strg A", "alle"], ["Strg S", "speichern"], ["Esc", "schließen"]]
    }

    Item {
        id: adressZeile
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
        Rectangle {   // Fokuslinie unten, laeuft von der Mitte aus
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
            label: root.phase === "laden" ? "Lese …" : "Seite laden"
            primaer: true
            aus: !adresse.text.trim() || root.phase === "laden" || worker.running
            onGeklickt: root.ladeSeite(adresse.text)
        }
    }

    // ================= Filter ======================================================
    Item {
        id: leiste
        anchors.top: adressZeile.bottom
        anchors.topMargin: Stil.sp(3)
        anchors.left: parent.left
        anchors.right: parent.right
        height: 28
        opacity: funde.count > 0 ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Stil.ms(200); easing.type: Easing.OutCubic } }

        Row {
            spacing: Stil.sp(2)
            Wahl { label: "Alle  " + (root.nBild + root.nVideo); an: root.filter === "alle"; onGeklickt: root.filter = "alle" }
            Wahl { label: "Bilder  " + root.nBild; an: root.filter === "bild"; onGeklickt: root.filter = "bild" }
            Wahl { label: "Videos  " + root.nVideo; an: root.filter === "video"; onGeklickt: root.filter = "video" }
            Item { width: Stil.sp(2); height: 1 }
            Wahl {
                label: "Kleine ausblenden"
                an: root.kleineAus
                onGeklickt: root.kleineAus = !root.kleineAus
                HoverHandler { id: kleinHover }
                Schrift {   // Hinweis beim Darueberfahren
                    anchors.top: parent.bottom
                    anchors.topMargin: 6
                    opacity: kleinHover.hovered ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Stil.ms(160) } }
                    text: "Symbole und Bildchen unter 120 px"
                    color: Stil.textMuted
                    font.pixelSize: Stil.fs(11)
                    z: 5
                }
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
            required property int index
            required property string art
            required property string name
            required property string pfad
            required property real groesse
            required property int breite
            required property int hoehe
            required property bool gewaehlt
            required property bool kaputt
            required property string grund
            readonly property int fundIndex: DelegateModel.itemsIndex

            width: raster.cellWidth
            height: raster.cellHeight

            Item {
                id: karte
                anchors.fill: parent
                anchors.margins: Stil.sp(1.5)
                scale: kachelTap.pressed ? 0.97 : 1
                Behavior on scale { Feder { art: Stil.tippen; fein: true } }

                // Auswahlring: konzentrisch um das Bild (Radius + Abstand)
                Ring {
                    x: -5; y: -5
                    width: bild.width + 10
                    height: bild.height + 10
                    radius: Stil.r(12) + 5
                    opacity: kachel.gewaehlt ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Stil.ms(160); easing.type: Easing.OutCubic } }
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
                        visible: kachel.art === "bild"
                        source: kachel.pfad ? "file://" + kachel.pfad : ""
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
                        opacity: kachelHover.hovered ? 0.06 : 0
                        Behavior on opacity { NumberAnimation { duration: Stil.ms(140) } }
                    }
                    Column {
                        anchors.centerIn: parent
                        visible: kachel.art === "video" || vorschau.status !== Image.Ready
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
                                : (vorschau.status === Image.Error ? "keine Vorschau" : "lädt …")
                            color: Stil.textMuted
                            font.pixelSize: Stil.fs(11)
                        }
                    }
                }

                // Haken oben rechts
                Item {
                    anchors.right: bild.right
                    anchors.top: bild.top
                    anchors.margins: Stil.sp(2)
                    width: 22; height: 22
                    opacity: kachel.gewaehlt ? 1 : (kachelHover.hovered ? 0.85 : 0)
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
                    height: 18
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

                HoverHandler { id: kachelHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: kachelTap; onTapped: root.umschalten(kachel.fundIndex) }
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
        layer.enabled: true     // Quelle der Randmaske unten
        visible: false
        model: sicht
        readonly property int spalten: Math.max(2, Math.floor(width / 190))
        cellWidth: Math.floor(width / spalten)
        cellHeight: Math.round((cellWidth - Stil.sp(3)) * 0.75) + 18 + Stil.sp(4.5)
        cacheBuffer: cellHeight * 2
        boundsBehavior: Flickable.StopAtBounds
        reuseItems: true

        // Mausrad weich und genau: eine Rastung = eine Kachelzeile mit Kurve
        property real zielY: 0
        NumberAnimation { id: rollen; target: raster; property: "contentY"; duration: Stil.ms(260); easing.type: Easing.OutCubic }
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const maxY = Math.max(raster.originY, raster.originY + raster.contentHeight - raster.height);
                const dy = event.angleDelta.y;
                if (Math.abs(dy) >= 100) {
                    const basis = rollen.running ? raster.zielY : raster.contentY;
                    raster.zielY = Math.max(raster.originY, Math.min(maxY, basis - dy / 120 * raster.cellHeight * 0.6));
                    rollen.stop(); rollen.from = raster.contentY; rollen.to = raster.zielY; rollen.start();
                } else {
                    rollen.stop();
                    raster.contentY = Math.max(raster.originY, Math.min(maxY, raster.contentY - (event.pixelDelta.y || dy)));
                }
            }
        }
    }
    // Angeschnittene Kacheln am oberen/unteren Rand blenden weich aus: der Grund
    // gehoert dem Gastgeber, darum Deckkraft-Maske statt Farbverlauf
    Item {
        id: randMaske
        anchors.fill: raster
        visible: false
        layer.enabled: true
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: raster.atYBeginning ? "black" : "transparent" }
                GradientStop { position: Math.min(0.5, Stil.sp(6) / Math.max(1, randMaske.height)); color: "black" }
                GradientStop { position: 1 - Math.min(0.5, Stil.sp(6) / Math.max(1, randMaske.height)); color: "black" }
                GradientStop { position: 1; color: raster.atYEnd ? "black" : "transparent" }
            }
        }
    }
    MultiEffect {
        anchors.fill: raster
        source: raster
        maskEnabled: true
        maskSource: randMaske
        maskThresholdMin: 0.5   // mit Spread 1: weicher Verlauf ueber die ganze Maskenhoehe
        maskSpreadAtMin: 1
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
            text: root.phase === "laden" ? "Lese die Seite …"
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
            text: root.phase === "leer" ? "Füge oben die Adresse einer Seite ein und drücke Enter. Danach wählst du aus, was du behalten willst."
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
        opacity: funde.count > 0 || root.phase === "fertig" ? 1 : 0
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
                id: zielEingabe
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
                onGeklickt: { oeffner.command = ["xdg-open", root.ergebnis]; oeffner.running = true; }
            }
            Knopf {
                height: parent.height
                primaer: true
                aus: root.nGewaehlt === 0 || root.phase === "holen" || root.phase === "laden"
                label: root.nGewaehlt === 0 ? "Nichts ausgewählt"
                    : root.nGewaehlt + " herunterladen" + (root.gewaehltBytes > 0 ? "  ·  " + root.groesse(root.gewaehltBytes) : "")
                onGeklickt: root.herunterladen()
            }
        }
    }
}
