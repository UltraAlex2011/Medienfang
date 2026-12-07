#!/usr/bin/env python3
"""Medienfang backend: finds images and videos on a web page and downloads them.

Only the standard library, so the frozen runtime (./py) is enough.

    medienfang.py suchen <url> <cache-dir> [max-pages]
        Without max-pages only this page; with it every page below the address
        (same host and folder, robots.txt respected), up to max-pages.
        One JSON object per line on stdout:
          {"typ": "seite", "nr", "url", "titel"}       page read (nr 0 = start)
          {"typ": "stand", "seiten", "offen"}          crawl progress
          {"typ": "fund", "id", "art", "url", "name", "seite"}  art = bild | video
          {"typ": "info", "id", "pfad", "groesse", "breite", "hoehe", "doppelt"}
          videos: {"typ": "info", "id", "groesse", "bildchen", "bildchenBreite", "breite", "hoehe", "dauer"}
          (bildchen = still frame via ffmpeg, if there is one)
          {"typ": "kaputt", "id", "grund"}
          {"typ": "ende", "anzahl", "seiten", "uebrig"}  /  {"typ": "fehler", "text"}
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
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import urllib.robotparser

AGENT = "Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0"
TIMEOUT = 20
MAX_PAGE = 16 << 20          # bytes of HTML that are read at most
MAX_PREVIEW = 48 << 20       # larger images are not cached, only sized
MAX_FINDS = 5000
WORKERS = 6              # media probes at once
PAGE_WORKERS = 3         # pages at once: gentle on the server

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
        self.links = []          # further pages, for the whole-site search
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
        elif tag in ("a", "area") and a.get("href"):
            if kind_of(a["href"]):
                self.add(a["href"])
            else:
                self.links.append(a["href"].strip())
        elif tag == "meta":
            prop = (a.get("property") or a.get("name") or "").lower()
            if prop in ("og:image", "og:image:url", "og:image:secure_url", "twitter:image"):
                self.add(a.get("content"), "bild")
            elif prop in ("og:video", "og:video:url", "og:video:secure_url", "twitter:player:stream"):
                self.add(a.get("content"), "video" if kind_of(a.get("content", "")) == "video" else "")
        elif tag == "link" and a.get("rel", "").lower() == "image_src":
            self.add(a.get("href"), "bild")
        elif tag == "link" and a.get("rel", "").lower() == "next" and a.get("href"):
            self.links.append(a["href"].strip())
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


def ffmpeg():
    """ffmpeg of the frozen runtime (like ./py), else the system's, else None."""
    lz = os.path.expanduser("~/.local/share/quickshell-laufzeit/aktuell")
    exe = os.path.join(lz, "bin", "ffmpeg")
    if os.access(exe, os.X_OK) and not os.path.exists(os.path.expanduser("~/.config/a-shell/ohne-laufzeit")):
        for loader in ("/usr/lib/ld-linux-x86-64.so.2", "/lib64/ld-linux-x86-64.so.2", "/usr/lib64/ld-linux-x86-64.so.2"):
            if os.access(loader, os.X_OK):
                return [loader, "--library-path", os.path.join(lz, "lib"), exe]
    system = shutil.which("ffmpeg")
    return [system] if system else None


FFMPEG = ffmpeg()


def video_frame(url, referer, out):
    """Still frame (at most 640 px wide) plus size and length of a video, or None.
    The frame comes from a tenth into the clip (intros fade in from black), and
    the thumbnail filter picks the most telling of the next frames."""
    if not FFMPEG:
        return None
    base = FFMPEG + ["-nostdin", "-hide_banner", "-headers", "Referer: %s\r\nUser-Agent: %s\r\n" % (referer, AGENT)]
    try:
        probe = subprocess.run(base + ["-i", url], capture_output=True, text=True, timeout=30)
    except (OSError, subprocess.TimeoutExpired):
        return None
    dims = re.search(r"Video: .*?, (\d{2,5})x(\d{2,5})", probe.stderr)
    length = re.search(r"Duration: (\d+):(\d+):(\d+(?:\.\d+)?)", probe.stderr)
    seconds = int(length.group(1)) * 3600 + int(length.group(2)) * 60 + float(length.group(3)) if length else 0
    try:
        run = subprocess.run(base + ["-ss", "%.2f" % min(seconds * 0.1, 30), "-i", url, "-frames:v", "1",
                                     "-vf", "thumbnail=24,scale='min(640,iw)':-2", "-y", out],
                             capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired):
        return None
    if run.returncode != 0 or not os.path.isfile(out) or os.path.getsize(out) == 0:
        return None
    with open(out, "rb") as f:
        frame_w = image_size(f.read(1 << 16))[0]
    return {"bildchen": out, "bildchenBreite": frame_w, "dauer": round(seconds),
            "breite": int(dims.group(1)) if dims else 0, "hoehe": int(dims.group(2)) if dims else 0}


def reason(err):
    if isinstance(err, urllib.error.HTTPError):
        return {401: "nur mit Anmeldung", 403: "gesperrt", 404: "nicht gefunden", 410: "nicht mehr da",
                429: "zu viele Anfragen, kurz warten"}.get(err.code, "Server meldet Fehler %d" % err.code)
    if isinstance(err, (TimeoutError, OSError)) and "timed out" in str(err):
        return "keine Antwort"
    return "nicht erreichbar"


def scope_of(url):
    """Host (without www.) and folder of the start address: the crawl stays below it."""
    parts = urllib.parse.urlsplit(url)
    folder = parts.path if parts.path.endswith("/") else parts.path.rsplit("/", 1)[0] + "/"
    return parts.netloc.lower().removeprefix("www."), folder


def in_scope(url, scope):
    parts = urllib.parse.urlsplit(url)
    return (parts.scheme in ("http", "https")
            and parts.netloc.lower().removeprefix("www.") == scope[0]
            and parts.path.startswith(scope[1]))


def page_key(url):
    """One key for /a/, /a/index.html, /a/index.php: the same page is read once."""
    return re.sub(r"/index\.(?:html?|php|aspx?)$", "/", url.split("#", 1)[0])


def page_candidate(url):
    """Could be another HTML page (not a media file, archive, feed ...)."""
    ext = extension(url)
    return not ext or ext in ("html", "htm", "php", "asp", "aspx", "jsp", "shtml", "cgi")


def read_page(url):
    """(final url, content type, html text or raw bytes) of one address."""
    with request(url) as r:
        final = r.geturl()
        ctype = r.headers.get("Content-Type", "")
        raw = r.read(MAX_PAGE)
    if not ctype.startswith("text/html") and "xhtml" not in ctype:
        return final, ctype, raw
    charset = re.search(r"charset=([\w-]+)", ctype)
    try:
        return final, ctype, raw.decode(charset.group(1) if charset else "utf-8", errors="replace")
    except LookupError:
        return final, ctype, raw.decode("utf-8", errors="replace")


def media_and_links(final, text):
    parser = PageParser()
    try:
        parser.feed(text)
    except Exception:  # noqa: BLE001 - broken markup: keep what was parsed
        pass
    base = urllib.parse.urljoin(final, parser.base) if parser.base else final
    media = [(urllib.parse.urljoin(base, html.unescape(u)), h) for u, h in parser.found]
    media += [(m.group(0).replace("\\/", "/"), "") for m in RAW_URL.finditer(text)]
    links = [urllib.parse.urljoin(base, html.unescape(u)).split("#", 1)[0] for u in parser.links]
    title = " ".join(parser.title.split())
    return media, links, title


class Search:
    """Reads one page or, with whole=True, every page below the start address
    (same host, same folder), and probes the media it finds on the way."""

    def __init__(self, cache, whole, max_pages):
        self.cache = cache
        self.whole = whole
        self.max_pages = max_pages if whole else 1
        self.seen_media = set()
        self.count = 0
        self.lock = threading.Lock()
        self.hashes = {}
        self.probes = futures.ThreadPoolExecutor(WORKERS)
        self.referer = ""

    def add_media(self, items, page_no):
        new = []
        with self.lock:
            for url, hint in items:
                url = url.split("#", 1)[0]
                if not url.startswith(("http://", "https://")) or url in self.seen_media:
                    continue
                kind = kind_of(url, hint)
                if not kind or self.count >= MAX_FINDS:
                    continue
                self.seen_media.add(url)
                new.append((self.count, kind, url))
                self.count += 1
        for i, kind, url in new:
            say({"typ": "fund", "id": i, "art": kind, "url": url, "name": file_name(url, kind), "seite": page_no})
            self.probes.submit(self.probe, i, kind, url)

    def probe(self, i, kind, url):
        try:
            if kind == "video":
                with request(url, self.referer, head_range=True) as r:
                    total = r.headers.get("Content-Range", "").rsplit("/", 1)[-1]
                    size = int(total) if total.isdigit() else int(r.headers.get("Content-Length") or 0)
                say({"typ": "info", "id": i, "groesse": size})
                frame = video_frame(url, self.referer, os.path.join(self.cache, "%d-bild.jpg" % i))
                if frame:
                    say({"typ": "info", "id": i, "groesse": size, **frame})
                return
            with request(url, self.referer) as r:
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
            with self.lock:
                twin = self.hashes.setdefault(digest, i)
            path = os.path.join(self.cache, "%d.%s" % (i, file_name(url, "bild", mime).rsplit(".", 1)[-1]))
            with open(path, "wb") as f:
                f.write(data)
            w, h = image_size(data)
            say({"typ": "info", "id": i, "pfad": path, "groesse": len(data),
                 "breite": w, "hoehe": h, "doppelt": twin != i})
        except Exception as e:  # noqa: BLE001
            say({"typ": "kaputt", "id": i, "grund": reason(e)})

    def run(self, start):
        if "://" not in start:
            start = "https://" + start
        try:
            final, ctype, body = read_page(start)
        except Exception as e:  # noqa: BLE001 - every failure becomes a readable line
            say({"typ": "fehler", "text": "Seite nicht ladbar: " + reason(e)})
            return
        shutil.rmtree(self.cache, ignore_errors=True)
        os.makedirs(self.cache, exist_ok=True)
        self.referer = final

        # The address itself is a picture or video
        if ctype.startswith(("image/", "video/")):
            say({"typ": "seite", "nr": 0, "url": final, "titel": file_name(final, "")})
            self.add_media([(final, "video" if ctype.startswith("video/") else "bild")], 0)
            self.finish(1)
            return
        if isinstance(body, bytes):
            say({"typ": "fehler", "text": "Unter dieser Adresse liegt keine Seite."})
            return

        scope = scope_of(final)
        robots = urllib.robotparser.RobotFileParser()
        if self.whole:
            try:
                parts = urllib.parse.urlsplit(final)
                with request("%s://%s/robots.txt" % (parts.scheme, parts.netloc)) as r:
                    robots.parse(r.read(1 << 20).decode("utf-8", errors="replace").splitlines())
            except Exception:  # noqa: BLE001 - no robots.txt: everything allowed
                robots.parse([])

        queued = {page_key(final), page_key(start)}
        queue = []
        pages = 0

        def take(url, text):
            nonlocal pages
            media, links, title = media_and_links(url, text)
            no = pages
            pages += 1
            say({"typ": "seite", "nr": no, "url": url, "titel": title or urllib.parse.urlsplit(url).netloc})
            self.add_media(media, no)
            if not self.whole:
                return
            for link in links:
                if (page_key(link) not in queued and in_scope(link, scope) and page_candidate(link)
                        and robots.can_fetch(AGENT, link)):
                    queued.add(page_key(link))
                    queue.append(link)

        take(final, body)
        with futures.ThreadPoolExecutor(PAGE_WORKERS) as pool:
            running = {}
            while (queue or running) and pages < self.max_pages:
                while queue and len(running) < PAGE_WORKERS and pages + len(running) < self.max_pages:
                    url = queue.pop(0)
                    running[pool.submit(read_page, url)] = url
                say({"typ": "stand", "seiten": pages, "offen": len(queue) + len(running)})
                done, _ = futures.wait(running, return_when=futures.FIRST_COMPLETED)
                for job in done:
                    running.pop(job)
                    try:
                        url, ctype, body = job.result()
                    except Exception:  # noqa: BLE001 - a dead link costs nothing
                        continue
                    if isinstance(body, str) and in_scope(url, scope) and pages < self.max_pages:
                        take(url, body)
            for job in running:
                job.cancel()
        self.finish(pages, len(queue))

    def finish(self, pages, left=0):
        say({"typ": "stand", "seiten": pages, "offen": 0, "uebrig": left, "fertig": True})
        self.probes.shutdown(wait=True)
        say({"typ": "ende", "anzahl": self.count, "seiten": pages, "uebrig": left})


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
    if len(args) in (3, 4) and args[0] == "suchen":
        max_pages = int(args[3]) if len(args) == 4 else 0
        Search(args[2], max_pages > 0, max_pages).run(args[1].strip())
    elif len(args) >= 6 and args[0] == "holen":
        fetch(args[1], args[2], args[3:])
    else:
        print(__doc__, file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()
