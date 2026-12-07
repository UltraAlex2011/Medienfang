#!/usr/bin/env python3
"""Medienfang backend: finds images and videos on a web page and downloads them.

Only the standard library, so the frozen runtime (./py) is enough.

    medienfang.py suchen <url> <cache-dir>
        One JSON object per line on stdout:
          {"typ": "seite", "url", "titel"}             page read
          {"typ": "fund", "id", "art", "url", "name"}  art = bild | video
          {"typ": "info", "id", "pfad", "groesse", "breite", "hoehe", "doppelt"}
          {"typ": "kaputt", "id", "grund"}
          {"typ": "ende", "anzahl"}  /  {"typ": "fehler", "text"}
        Images are fetched into the cache right away (preview, size, duplicate
        check); videos only get their size.

    medienfang.py holen <target-dir> <referer> (<url> <name> <cache-file or ->)...
        Lines: "fortschritt <i> <n> <bytes> <total> <name>", "fehlt <name> <reason>",
               "fertig <count> <target-dir>"
"""
import concurrent.futures as futures
import hashlib
import html
import html.parser
import json
import os
import re
import shutil
import struct
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

AGENT = "Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0"
TIMEOUT = 20
MAX_PAGE = 16 << 20          # bytes of HTML that are read at most
MAX_PREVIEW = 48 << 20       # larger images are not cached, only sized
MAX_FINDS = 800
WORKERS = 6

IMAGE_EXT = {"jpg", "jpeg", "png", "gif", "webp", "avif", "svg", "bmp", "jxl"}
VIDEO_EXT = {"mp4", "webm", "mov", "m4v", "mkv", "ogv"}
MIME_EXT = {
    "image/jpeg": "jpg", "image/png": "png", "image/gif": "gif", "image/webp": "webp",
    "image/avif": "avif", "image/svg+xml": "svg", "image/bmp": "bmp", "image/jxl": "jxl",
    "video/mp4": "mp4", "video/webm": "webm", "video/quicktime": "mov", "video/x-matroska": "mkv",
    "video/ogg": "ogv",
}
# Absolute media URLs anywhere in the source (scripts, JSON) - catches galleries
# that are only filled in by JavaScript but carry their addresses in the page.
RAW_URL = re.compile(
    r"""https?:(?:\\?/){2}[^\s"'<>()\\]+?\.(?:%s)(?:\?[^\s"'<>()\\]*)?(?=["'\s<>()\\]|$)"""
    % "|".join(sorted(IMAGE_EXT | VIDEO_EXT)), re.I)
CSS_URL = re.compile(r"""url\(\s*['"]?([^'")]+)['"]?\s*\)""", re.I)

out_lock = threading.Lock()


def say(obj):
    with out_lock:
        sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\n")
        sys.stdout.flush()


def request(url, referer=None, method="GET", head_range=False):
    headers = {"User-Agent": AGENT, "Accept": "*/*", "Accept-Language": "de,en;q=0.8"}
    if referer:
        headers["Referer"] = referer
    if head_range:
        headers["Range"] = "bytes=0-0"
    return urllib.request.urlopen(urllib.request.Request(url, headers=headers, method=method),
                                  timeout=TIMEOUT)


def extension(url):
    path = urllib.parse.urlsplit(url).path
    return path.rsplit(".", 1)[-1].lower() if "." in path.rsplit("/", 1)[-1] else ""


def kind_of(url, hint=""):
    ext = extension(url)
    if ext in VIDEO_EXT or hint == "video":
        return "video"
    if ext in IMAGE_EXT or hint == "bild":
        return "bild"
    return ""


def best_from_srcset(value):
    """Largest candidate of a srcset ("a.jpg 480w, b.jpg 1080w" or "2x")."""
    best, best_score = "", -1.0
    for part in value.split(","):
        bits = part.strip().split()
        if not bits:
            continue
        score = 1.0
        if len(bits) > 1:
            try:
                score = float(bits[1][:-1])
            except ValueError:
                pass
        if score > best_score:
            best, best_score = bits[0], score
    return best


class PageParser(html.parser.HTMLParser):
    LAZY = ("src", "data-src", "data-original", "data-lazy-src", "data-url", "data-full",
            "data-large", "data-hi-res", "data-zoom-src")

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.base = ""
        self.title = ""
        self.in_title = False
        self.found = []          # (url, hint)
        self.in_media = None     # "video" while inside <video>, for its <source>

    def add(self, url, hint=""):
        if url:
            self.found.append((url.strip(), hint))

    def handle_starttag(self, tag, attrs):
        a = {k: (v or "") for k, v in attrs}
        if tag == "base" and a.get("href") and not self.base:
            self.base = a["href"]
        elif tag == "title":
            self.in_title = True
        elif tag == "img":
            for key in ("srcset", "data-srcset"):
                if a.get(key):
                    self.add(best_from_srcset(a[key]), "bild")
            for key in self.LAZY:
                if a.get(key) and not a[key].startswith("data:"):
                    self.add(a[key], "bild")
        elif tag == "video":
            self.in_media = "video"
            self.add(a.get("src"), "video")
            self.add(a.get("poster"), "bild")
        elif tag == "source":
            if a.get("srcset"):
                self.add(best_from_srcset(a["srcset"]), "bild")
            if a.get("src"):
                typ = a.get("type", "")
                self.add(a["src"], "video" if self.in_media == "video" or typ.startswith("video") else "")
        elif tag == "a" and a.get("href"):
            if kind_of(a["href"]):
                self.add(a["href"])
        elif tag == "meta":
            prop = (a.get("property") or a.get("name") or "").lower()
            if prop in ("og:image", "og:image:url", "og:image:secure_url", "twitter:image"):
                self.add(a.get("content"), "bild")
            elif prop in ("og:video", "og:video:url", "og:video:secure_url", "twitter:player:stream"):
                self.add(a.get("content"), "video" if kind_of(a.get("content", "")) == "video" else "")
        elif tag == "link" and a.get("rel", "").lower() == "image_src":
            self.add(a.get("href"), "bild")
        if a.get("style"):
            for m in CSS_URL.finditer(a["style"]):
                self.add(m.group(1), "bild")

    def handle_endtag(self, tag):
        if tag == "title":
            self.in_title = False
        elif tag == "video":
            self.in_media = None

    def handle_data(self, data):
        if self.in_title:
            self.title += data


def file_name(url, kind, mime=""):
    """Readable, safe file name from the URL; extension from the type if missing."""
    path = urllib.parse.unquote(urllib.parse.urlsplit(url).path)
    name = re.sub(r"[^\w.\- ]+", "_", path.rsplit("/", 1)[-1]).strip(" ._")[:120]
    ext = extension(url)
    if not ext:
        ext = MIME_EXT.get(mime.split(";")[0].strip(), "mp4" if kind == "video" else "jpg")
        name = (name or ("video" if kind == "video" else "bild")) + "." + ext
    return name or "datei." + ext


def image_size(data):
    """(width, height) from the header of PNG, GIF, JPEG or WebP, else (0, 0)."""
    try:
        if data[:8] == b"\x89PNG\r\n\x1a\n":
            return struct.unpack(">II", data[16:24])
        if data[:6] in (b"GIF87a", b"GIF89a"):
            return struct.unpack("<HH", data[6:10])
        if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
            chunk = data[12:16]
            if chunk == b"VP8 ":
                w, h = struct.unpack("<HH", data[26:30])
                return w & 0x3FFF, h & 0x3FFF
            if chunk == b"VP8L":
                b = data[21:25]
                return 1 + (((b[1] & 0x3F) << 8) | b[0]), 1 + (((b[3] & 0xF) << 10) | (b[2] << 2) | ((b[1] & 0xC0) >> 6))
            if chunk == b"VP8X":
                return 1 + int.from_bytes(data[24:27], "little"), 1 + int.from_bytes(data[27:30], "little")
        if data[:2] == b"\xff\xd8":
            i = 2
            while i + 9 < len(data):
                if data[i] != 0xFF:
                    i += 1
                    continue
                marker = data[i + 1]
                if marker in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                    h, w = struct.unpack(">HH", data[i + 5:i + 9])
                    return w, h
                i += 2 + struct.unpack(">H", data[i + 2:i + 4])[0]
    except (struct.error, IndexError):
        pass
    return 0, 0


def reason(err):
    if isinstance(err, urllib.error.HTTPError):
        return {401: "nur mit Anmeldung", 403: "gesperrt", 404: "nicht gefunden", 410: "nicht mehr da",
                429: "zu viele Anfragen, kurz warten"}.get(err.code, "Server meldet Fehler %d" % err.code)
    if isinstance(err, (TimeoutError, OSError)) and "timed out" in str(err):
        return "keine Antwort"
    return "nicht erreichbar"


def search(page_url, cache):
    if "://" not in page_url:
        page_url = "https://" + page_url
    try:
        with request(page_url) as r:
            final = r.geturl()
            ctype = r.headers.get("Content-Type", "")
            raw = r.read(MAX_PAGE)
    except Exception as e:  # noqa: BLE001 - every failure becomes a readable line
        say({"typ": "fehler", "text": "Seite nicht ladbar: " + reason(e)})
        return

    shutil.rmtree(cache, ignore_errors=True)
    os.makedirs(cache, exist_ok=True)

    # The address itself is a picture or video
    if ctype.startswith(("image/", "video/")):
        page = {"typ": "seite", "url": final, "titel": file_name(final, "")}
        say(page)
        items = [(final, "video" if ctype.startswith("video/") else "bild")]
    else:
        charset = re.search(r"charset=([\w-]+)", ctype)
        text = raw.decode(charset.group(1) if charset else "utf-8", errors="replace")
        parser = PageParser()
        try:
            parser.feed(text)
        except Exception:  # noqa: BLE001 - broken markup: keep what was parsed
            pass
        say({"typ": "seite", "url": final,
             "titel": " ".join(parser.title.split()) or urllib.parse.urlsplit(final).netloc})
        base = urllib.parse.urljoin(final, parser.base) if parser.base else final
        items = [(urllib.parse.urljoin(base, html.unescape(u)), h) for u, h in parser.found]
        items += [(m.group(0).replace("\\/", "/"), "") for m in RAW_URL.finditer(text)]

    seen, finds = set(), []
    for url, hint in items:
        url = url.split("#", 1)[0]
        if not url.startswith(("http://", "https://")) or url in seen:
            continue
        kind = kind_of(url, hint)
        if not kind:
            continue
        seen.add(url)
        finds.append((len(finds), kind, url))
        if len(finds) >= MAX_FINDS:
            break

    for i, kind, url in finds:
        say({"typ": "fund", "id": i, "art": kind, "url": url, "name": file_name(url, kind)})

    hashes, hash_lock = {}, threading.Lock()

    def probe(item):
        i, kind, url = item
        try:
            if kind == "video":
                with request(url, final, head_range=True) as r:
                    total = r.headers.get("Content-Range", "").rsplit("/", 1)[-1]
                    size = int(total) if total.isdigit() else int(r.headers.get("Content-Length") or 0)
                    say({"typ": "info", "id": i, "groesse": size})
                return
            with request(url, final) as r:
                mime = r.headers.get("Content-Type", "")
                length = int(r.headers.get("Content-Length") or 0)
                if length > MAX_PREVIEW:
                    say({"typ": "info", "id": i, "groesse": length})
                    return
                data = r.read(MAX_PREVIEW + 1)
            if len(data) > MAX_PREVIEW or not data:
                say({"typ": "info", "id": i, "groesse": length or len(data)})
                return
            if mime and not mime.startswith("image/") and not image_size(data)[0]:
                say({"typ": "kaputt", "id": i, "grund": "kein Bild"})
                return
            digest = hashlib.sha1(data).hexdigest()
            with hash_lock:
                twin = hashes.setdefault(digest, i)
            path = os.path.join(cache, "%d.%s" % (i, file_name(url, "bild", mime).rsplit(".", 1)[-1]))
            with open(path, "wb") as f:
                f.write(data)
            w, h = image_size(data)
            say({"typ": "info", "id": i, "pfad": path, "groesse": len(data),
                 "breite": w, "hoehe": h, "doppelt": twin != i})
        except Exception as e:  # noqa: BLE001
            say({"typ": "kaputt", "id": i, "grund": reason(e)})

    with futures.ThreadPoolExecutor(WORKERS) as pool:
        list(pool.map(probe, finds))
    say({"typ": "ende", "anzahl": len(finds)})


def unique(folder, name):
    stem, dot, ext = name.rpartition(".")
    if not dot:
        stem, ext = name, ""
    candidate, n = name, 2
    while os.path.exists(os.path.join(folder, candidate)):
        candidate = "%s-%d%s" % (stem, n, "." + ext if ext else "")
        n += 1
    return os.path.join(folder, candidate)


def fetch(target, referer, triples):
    os.makedirs(target, exist_ok=True)
    jobs = [triples[k:k + 3] for k in range(0, len(triples) - 2, 3)]
    count = 0
    for i, (url, name, cached) in enumerate(jobs, 1):
        dest = unique(target, name)
        print("fortschritt %d %d 0 0 %s" % (i, len(jobs), name), flush=True)
        try:
            if cached != "-" and os.path.isfile(cached):
                shutil.copyfile(cached, dest)
            else:
                part = dest + ".teil"
                with request(url, referer) as r, open(part, "wb") as f:
                    total = int(r.headers.get("Content-Length") or 0)
                    done, last = 0, 0.0
                    while chunk := r.read(1 << 16):
                        f.write(chunk)
                        done += len(chunk)
                        now = time.monotonic()
                        if now - last > 0.15:
                            print("fortschritt %d %d %d %d %s" % (i, len(jobs), done, total, name), flush=True)
                            last = now
                os.replace(part, dest)
            count += 1
        except Exception as e:  # noqa: BLE001
            if os.path.exists(dest + ".teil"):
                os.remove(dest + ".teil")
            print("fehlt %s %s" % (name, reason(e)), flush=True)
    print("fertig %d %s" % (count, target), flush=True)


def main():
    args = sys.argv[1:]
    if len(args) == 3 and args[0] == "suchen":
        search(args[1].strip(), args[2])
    elif len(args) >= 6 and args[0] == "holen":
        fetch(args[1], args[2], args[3:])
    else:
        print(__doc__, file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()
