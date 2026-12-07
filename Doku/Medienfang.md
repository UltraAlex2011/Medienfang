# Medienfang

Adresse einer Seite einfügen, Medienfang zeigt alle Bilder und Videos darauf als Raster.
Anklicken wählt aus, „herunterladen“ legt die Auswahl in `~/Downloads/Medienfang/<Seitentitel>`
(Ziel unten änderbar).

    ./start.sh [adresse]

Im App-Launcher (SUPER+SPACE) als „Medienfang“, Kategorie Internet; findet sich auch über
„Medienempfänger“, „Bilder“, „Videos“, „Download“. Den Eintrag schreibt `einrichten.sh`
(mit dem echten Pfad, darum keine feste .desktop-Datei im Repo).

## Bedienung
| Taste | Wirkung |
|---|---|
| Enter (im Adressfeld) | Seite laden |
| Strg L | Adressfeld |
| 1 / 2 / 3 | Alle / Bilder / Videos |
| Strg A / Strg D | alle sichtbaren wählen / keine |
| Strg S | Auswahl herunterladen |
| Strg O | Zielordner öffnen (nach dem Laden) |
| Esc | schließen |

„Kleine ausblenden“ (an) versteckt Symbole und Zählpixel unter 120 px. Byte-gleiche Bilder
erscheinen nur einmal. Heruntergeladen wird nur, was gewählt **und** gerade sichtbar ist.

## Aufbau
- `medienfang.py` – die Arbeit, nur Python-Bordmittel (läuft über `./py`, eingefrorene Laufzeit):
  - `suchen <adresse> <cache>`: Seite lesen, Funde als JSON-Zeilen; Bilder gleich in den Cache
    (`~/.cache/medienfang/vorschau`, bei jeder neuen Suche geleert) mit Größe, Maßen, Doppelt-Prüfung;
    Videos nur ihre Größe (Range-Anfrage).
  - `holen <ziel> <referer> (url name cache)…`: Bilder aus dem Cache kopieren, Videos laden
    (`.teil`-Datei, erst fertig umbenannt), Fortschritt je Zeile; nichts wird überschrieben (`-2`, `-3` …).
- `Inhalt.qml` – Ansicht: Adresse, Filter, Raster (GridView, virtualisiert), Fuß mit Ziel/Fortschritt.
- `pruefstand.sh` – rendert unsichtbar (Qt offscreen, echte GPU über OpenGL) in ein PNG.
- `programm.json`, `Stil.qml`, Baukasten, `fenster/`, `start.sh` – aus der Werkstatt.

## Was gefunden wird
`<img>` (src, srcset → größte Stufe, data-src & andere Lazy-Attribute), `<picture>/<source>`,
`<video>` + `<source>` + Poster, Links auf Mediendateien, `og:image`/`og:video`, `style="url(…)"`,
dazu jede absolute Medienadresse irgendwo im Quelltext (Skripte, JSON) – so kommen auch Galerien,
die erst per JavaScript gefüllt werden, oft trotzdem herein. Höchstens 800 Funde je Seite.

## Grenzen (ehrlich)
- Kein Browser: Seiten, die Inhalte nur per JavaScript nachladen und die Adressen nirgends im
  Quelltext tragen, zeigen weniger oder nichts.
- Nur direkte Videodateien (mp4, webm, mov, m4v, mkv, ogv). Streams (m3u8/DASH, YouTube & Co.)
  werden nicht geladen.
- Keine Anmeldung/Cookies: Inhalte hinter Logins bleiben draußen.

## Entscheidungen
- Vorschauen lädt Python mit Referer der Seite in den Cache, statt sie Qt direkt aus dem Netz holen
  zu lassen: viele Server sperren Bilder ohne Referer, und beim Herunterladen wird nur noch kopiert.
- Logos/SVGs und Bilder kleiner als die Kachel stehen eingepasst mit Luft, Fotos füllen die Kachel.
- Randausblendung des Rasters als Deckkraft-Maske (MultiEffect, Schwelle 0,5 + Spread 1), weil den
  Grund der Gastgeber malt.

## Prüfen
    ./pruefstand.sh /tmp/bild.png <adresse> [breite hoehe] [sekunden]
    PRUEF_WAEHLE=3 PRUEF_HOLEN=1 PRUEF_FILTER=bild ./pruefstand.sh …
Gemessen 07.12.2026: Kanten von Kachel und Auswahlring mit Zwischenwerten (geglättet), Randausblendung
39 → 27 über ~20 px, Prüfstand-Instanz ~107 MB RSS.
