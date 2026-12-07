# Medienfang

Adresse einer Seite einfügen, Medienfang zeigt alle Bilder und Videos darauf als Raster –
von **nur dieser Seite** oder der **ganzen Website** darunter. Einzeln auswählen, „herunterladen“
legt die Auswahl in `~/Downloads/Medienfang/<Seitentitel>` (Ziel unten änderbar).

    ./start.sh [adresse]

Im App-Launcher (SUPER+SPACE) als „Medienfang“, Kategorie Internet; findet sich auch über
„Medienempfänger“, „Bilder“, „Videos“, „Download“. Den Eintrag schreibt `einrichten.sh`
(mit dem echten Pfad, darum keine feste .desktop-Datei im Repo).

## Bedienung
| Taste | Wirkung |
|---|---|
| Enter (im Adressfeld) | Seite bzw. Website laden |
| Klick | Bild/Video wählen oder abwählen |
| Umschalt + Klick | alles zwischen letztem Klick und hier wählen |
| Rechtsklick / Lupe / Enter | Großansicht |
| Pfeiltasten, Leertaste | im Raster bewegen, wählen |
| ← → / Leertaste / Esc (Großansicht) | blättern / wählen / zurück zur Kachel |
| Strg L | Adressfeld |
| 1 / 2 / 3 | Alle / Bilder / Videos |
| Strg A / Strg D | alle sichtbaren wählen / keine |
| Strg S | Auswahl herunterladen |
| Strg O | Zielordner öffnen (nach dem Laden) |
| Esc | schließen |

**Ganze Website:** liest alle Seiten unter der Adresse – gleicher Server, gleicher Ordner
(`beispiel.de/galerie/` → alles unter `/galerie/`), folgt Links und „nächste Seite“, hält sich an
`robots.txt`, höchstens so viele Seiten wie eingestellt (Standard 300). „Anhalten“ behält, was schon
gefunden ist. Die Statuszeile zeigt gelesene und offene Seiten.

Einstellungen (Umfang, Seitengrenze, „Kleine ausblenden“, `zielOrdner`) bleiben in
`~/.config/medienfang/einstellungen.json`.

„Kleine ausblenden“ (an) versteckt Symbole und Zählpixel unter 120 px. Byte-gleiche Bilder
erscheinen nur einmal. Heruntergeladen wird nur, was gewählt **und** gerade sichtbar ist.

## Aufbau
- `medienfang.py` – die Arbeit, nur Python-Bordmittel (läuft über `./py`, eingefrorene Laufzeit):
  - `suchen <adresse> <cache> [max-seiten]`: Seite (oder mit max-seiten die ganze Website, 3 Seiten
    gleichzeitig) lesen, Funde als JSON-Zeilen; Bilder gleich in den Cache (`~/.cache/medienfang/vorschau`,
    bei jeder neuen Suche geleert) mit Größe, Maßen, Doppelt-Prüfung; Videos: Größe (Range-Anfrage),
    Länge und ein Standbild per ffmpeg (eingefroren aus der Laufzeit, sonst System, sonst ohne Standbild).
  - `holen <ziel> <referer> (url name cache)…`: Bilder aus dem Cache kopieren, Videos laden
    (`.teil`-Datei, erst fertig umbenannt), Fortschritt je Zeile; nichts wird überschrieben (`-2`, `-3` …).
- `Inhalt.qml` – Ansicht: Adresse, Umfang, Filter, Raster (GridView, virtualisiert), Großansicht, Fuß
  mit Ziel/Fortschritt.
- `pruefstand.sh` – rendert unsichtbar (Qt offscreen, echte GPU über OpenGL) in ein PNG.
- `programm.json`, `Stil.qml`, Baukasten, `fenster/`, `start.sh` – aus der Werkstatt.

## Was gefunden wird
`<img>` (src, srcset → größte Stufe, data-src & andere Lazy-Attribute), `<picture>/<source>`,
`<video>` + `<source>` + Poster, Links auf Mediendateien, `og:image`/`og:video`, `style="url(…)"`,
dazu jede absolute Medienadresse irgendwo im Quelltext (Skripte, JSON) – so kommen auch Galerien,
die erst per JavaScript gefüllt werden, oft trotzdem herein. Höchstens 5000 Funde je Suche.

## Grenzen (ehrlich)
- Kein Browser: Seiten, die Inhalte nur per JavaScript nachladen und die Adressen nirgends im
  Quelltext tragen, zeigen weniger oder nichts.
- Nur direkte Videodateien (mp4, webm, mov, m4v, mkv, ogv). Streams (m3u8/DASH, YouTube & Co.)
  werden nicht geladen.
- Videos spielen in Medienfang nicht ab: die eingefrorene Laufzeit hat kein QtMultimedia. Statt
  dessen Standbild + Länge.
- Keine Anmeldung/Cookies: Inhalte hinter Logins bleiben draußen.

## Entscheidungen
- Vorschauen lädt Python mit Referer der Seite in den Cache, statt sie Qt direkt aus dem Netz holen
  zu lassen: viele Server sperren Bilder ohne Referer, und beim Herunterladen wird nur noch kopiert.
- Logos/SVGs und Bilder kleiner als die Kachel stehen eingepasst mit Luft, Fotos füllen die Kachel.
- Randausblendung des Rasters als `layer.effect` (MultiEffect-Maske, Schwelle 0,5 + Spread 1), weil den
  Grund der Gastgeber malt. **Nie** das Raster `visible: false` schalten und separat zeichnen:
  unsichtbare Items bekommen keine Maus – genau so war das Auswählen anfangs tot (07.12.).
- Großansicht wächst aus der Kachel (Federn auf x/y/Breite/Höhe) und fliegt beim Schließen schneller
  zurück; die Hauptansicht blendet währenddessen aus statt abgedunkelt durchzuscheinen. Pixelbilder
  höchstens in Originalgröße.
- Video-Standbild von 10 % der Länge (Intros blenden aus Schwarz ein) mit `thumbnail`-Filter.

## Prüfen
    ./pruefstand.sh /tmp/bild.png <adresse> [breite hoehe] [sekunden]
    PRUEF_WAEHLE=3 PRUEF_HOLEN=1 PRUEF_FILTER=bild ./pruefstand.sh …
    PRUEF_GANZ=50 PRUEF_SKRIPT='t.mouseClick(...); t.keyClick(Qt.Key_Right); console.warn(a.nGewaehlt)' ./pruefstand.sh …
Klicks und Tasten simuliert der Prüfstand mit QtTest nur im unsichtbaren Fenster (keine echte Maus).
Gemessen 07.12.2026 (2): Klick, Umschalt+Klick, Rechtsklick, Pfeile/Leertaste wählen richtig; Website-Suche
auf Testseite: Ordnergrenze, fremde Server, robots.txt, `rel=next`, Seitengrenze greifen.
Gemessen 07.12.2026: Kanten von Kachel und Auswahlring mit Zwischenwerten (geglättet), Randausblendung
39 → 27 über ~20 px, Prüfstand-Instanz ~107 MB RSS.
