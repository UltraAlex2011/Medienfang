# Medienfang

Paste the address of a page and Medienfang shows every image and video on it as a grid –
from **just this page** or the **whole website** below it. Pick them one by one; “download”
puts the selection into `~/Downloads/Medienfang/<page title>` (target can be changed at the bottom).

    ./start.sh [address]

In the app launcher (SUPER+SPACE) as “Medienfang”, category Internet; also found via
“media”, “images”, “videos”, “download”. The entry is written by `einrichten.sh`
(with the real path, so there is no fixed .desktop file in the repo).

## Controls
| Key | Action |
|---|---|
| Enter (in the address field) | load page or website |
| Click | select or deselect an image/video |
| Shift + click | select everything between the last click and here |
| Right click / magnifier / Enter | large view |
| Arrow keys, Space | move in the grid, select |
| ← → / Space / Esc (large view) | browse / select / back to the tile |
| Ctrl L | address field |
| 1 / 2 / 3 | All / Images / Videos |
| Ctrl A / Ctrl D | select all visible / none |
| Ctrl S | download selection |
| Ctrl O | open target folder (after downloading) |
| Esc | close |

**Whole website:** reads every page below the address – same server, same folder
(`example.com/gallery/` → everything under `/gallery/`), follows links and “next page”, respects
`robots.txt`, at most as many pages as set (default 300). “Stop” keeps what has already been
found. The status line shows pages read and pending.

Settings (scope, page limit, “Hide small ones”, `zielOrdner`) are kept in
`~/.config/medienfang/einstellungen.json`.

“Hide small ones” (on) hides icons and tracking pixels under 120 px. Byte-identical images
show up only once. Only what is selected **and** currently visible gets downloaded.

## Structure
- `medienfang.py` – does the work, Python standard library only (runs via `./py`, frozen runtime):
  - `suchen <address> <cache> [max-pages]`: read the page (or with max-pages the whole website, 3 pages
    at a time), finds as JSON lines; images go straight into the cache (`~/.cache/medienfang/vorschau`,
    emptied on every new search) with size, dimensions, duplicate check; videos: size (range request),
    length and a still frame via ffmpeg (frozen from the runtime, otherwise system, otherwise no still frame).
  - `holen <target> <referer> (url name cache)…`: copy images from the cache, download videos
    (`.teil` file, renamed only once complete), progress per line; nothing is overwritten (`-2`, `-3` …).
- `Inhalt.qml` – the view: address, scope, filter, grid (GridView, virtualized), large view, footer
  with target/progress.
- `pruefstand.sh` – renders invisibly (Qt offscreen, real GPU via OpenGL) into a PNG.
- `programm.json`, `Stil.qml`, building blocks, `fenster/`, `start.sh` – from the Werkstatt.

## What gets found
`<img>` (src, srcset → largest size, data-src & other lazy attributes), `<picture>/<source>`,
`<video>` + `<source>` + poster, links to media files, `og:image`/`og:video`, `style="url(…)"`,
plus every absolute media address anywhere in the source (scripts, JSON) – so galleries that are
only filled in by JavaScript often come in anyway. At most 5000 finds per search.

## Limits (honestly)
- No browser: pages that load content only via JavaScript and never carry the addresses in their
  source show less or nothing.
- Only direct video files (mp4, webm, mov, m4v, mkv, ogv). Streams (m3u8/DASH, YouTube & co.)
  are not downloaded.
- Videos don't play inside Medienfang: the frozen runtime has no QtMultimedia. Instead a
  still frame + length.
- No login/cookies: content behind logins stays out.

## Decisions
- Python loads the previews into the cache with the page as referer, instead of letting Qt fetch
  them straight from the net: many servers block images without a referer, and downloading then
  only needs to copy.
- Logos/SVGs and images smaller than the tile are fitted in with space around them, photos fill the tile.
- The grid's edge fade is a `layer.effect` (MultiEffect mask, threshold 0.5 + spread 1), because the
  host paints the background. **Never** set the grid to `visible: false` and draw it separately:
  invisible items get no mouse input – that is exactly why selecting was dead at first (07.12.).
- The large view grows out of the tile (springs on x/y/width/height) and flies back faster when
  closing; meanwhile the main view fades out instead of showing through dimmed. Pixel images
  at most at original size.
- Video still frame from 10 % into the length (intros fade in from black) with the `thumbnail` filter.

## Testing
    ./pruefstand.sh /tmp/image.png <address> [width height] [seconds]
    PRUEF_WAEHLE=3 PRUEF_HOLEN=1 PRUEF_FILTER=bild ./pruefstand.sh …
    PRUEF_GANZ=50 PRUEF_SKRIPT='t.mouseClick(...); t.keyClick(Qt.Key_Right); console.warn(a.nGewaehlt)' ./pruefstand.sh …
The test bench simulates clicks and keys with QtTest only inside the invisible window (no real mouse).
Measured 07.12.2026 (2): click, Shift+click, right click, arrows/Space select correctly; website search
on a test page: folder boundary, foreign servers, robots.txt, `rel=next`, page limit all work.
Measured 07.12.2026: edges of tile and selection ring with intermediate values (smoothed), edge fade
39 → 27 over ~20 px, test bench instance ~107 MB RSS.
