#!/usr/bin/env python3
"""Small web server that sends custom skins and sounds to players quickly.

start.sh runs this next to the game server. It listens on this computer only,
so a Cloudflare tunnel (or similar) has to point at it. Map requests are passed
on to fastdl.me.

It also tells the website which address to join, when the server starts, every
few minutes after that, and when it stops. That needs the key in
config/site-key.txt, which only works for changing the address on the site.
"""
import bz2
import http.client
import os
import re
import signal
import sys
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import quote, unquote, urlsplit

GAME = Path(__file__).resolve().parent / "server" / "cstrike"
CACHE = Path(__file__).resolve().parent / ".runtime" / "fastdl"
SKINS = Path(__file__).resolve().parent / "skins"
MAPS = "http://main.fastdl.me/maps/"
SITE = os.environ.get("SITE_URL", "https://tunghop.rizzfox.com")
SITE_KEY = Path(__file__).resolve().parent / "config" / "site-key.txt"
LOG = GAME / "console.log"
lock = threading.Lock()


def join_address():
    """The server's current Steam relay address, or None.

    Player chat is in the log too, so only trust the first address after the
    line the server prints when it asks for one. Chat always has a "name: " in
    it, so nobody can fake that line.
    """
    address = None
    waiting = False
    try:
        with open(LOG, encoding="utf-8", errors="replace") as log:
            for line in log:
                if line.rstrip() == "Requesting FakeIP as per -enablefakeip":
                    address, waiting = None, True
                elif waiting and (found := re.match(r"FakeIP allocation succeeded: ([\d.]+:\d+)", line)):
                    address, waiting = found[1], False
    except OSError:
        pass
    return address


def shared_files():
    """The only files this server will send: skins and the timer's own files."""
    files = {}
    for folder in (SKINS / "models", SKINS / "materials"):
        for path in folder.rglob("*"):
            if path.is_file():
                files[path.relative_to(SKINS).as_posix()] = path
    for folder in (GAME / "sound" / "shavit", GAME / "materials" / "shavit"):
        for path in folder.rglob("*"):
            if path.is_file():
                files[path.relative_to(GAME).as_posix()] = path
    return files


def compressed(name, path):
    target = CACHE / f"{name}.bz2"
    with lock:
        if not target.exists() or target.stat().st_mtime < path.stat().st_mtime:
            target.parent.mkdir(parents=True, exist_ok=True)
            part = target.with_name(target.name + ".part")
            part.write_bytes(bz2.compress(path.read_bytes()))
            part.replace(target)
    return target


class Handler(BaseHTTPRequestHandler):
    server_version = "tungHop"
    sys_version = ""

    def reply(self, send_body):
        name = unquote(urlsplit(self.path).path).lstrip("/")
        if name.startswith("maps/"):
            self.send_response(302)
            self.send_header("Location", MAPS + quote(name[len("maps/"):]))
            self.send_header("Content-Length", "0")
            self.end_headers()
            return

        if name == "address.txt":
            address = join_address()
            body = f"{address}\n".encode() if address else b"off\n"
            self.send_response(200 if address else 503)
            self.send_header("Content-Type", "text/plain")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("Access-Control-Allow-Origin", "*")
            self.end_headers()
            if send_body:
                self.wfile.write(body)
            return

        path = self.server.files.get(name)
        if path is None and name.endswith(".bz2") and name[:-4] in self.server.files:
            path = compressed(name[:-4], self.server.files[name[:-4]])
        if path is None:
            self.send_error(404)
            return
        body = path.read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if send_body:
            self.wfile.write(body)

    def do_GET(self):
        self.reply(True)

    def do_HEAD(self):
        self.reply(False)

    def log_message(self, *args):
        pass


def tell_site(address):
    """Send the join address, or "off", to the website. Returns an error or None."""
    request = urllib.request.Request(
        f"{SITE}/address.txt", data=address.encode(), method="PUT",
        headers={"Authorization": f"Bearer {SITE_KEY.read_text().strip()}", "User-Agent": "tungHop"})
    try:
        with urllib.request.urlopen(request, timeout=10):
            return None
    except urllib.error.HTTPError as error:
        return f"the website said {error.code} {error.read(100).decode(errors='replace').strip()}"
    except (OSError, http.client.HTTPException) as error:
        return f"couldn't reach the website ({error})"


def watch(parent):
    """Keep the website up to date, and stop when the game server does."""
    sent = complaint = None
    next_time = 0
    while os.getppid() == parent:
        address = join_address() if SITE_KEY.exists() else None
        if address and (address != sent or time.monotonic() >= next_time):
            error = tell_site(address)
            if error and error != complaint:
                print(f"Website: the address wasn't updated: {error}. Trying again every minute.", flush=True)
            elif not error and (address != sent or complaint):
                print(f"Website: now shows {address}", flush=True)
            sent, complaint = address, error
            next_time = time.monotonic() + (60 if error else 300)
        time.sleep(2)
    if sent:
        tell_site("off")
    os._exit(0)


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 27080
    # When everything is told to stop at once, stay long enough to tell the website.
    for name in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(name, signal.SIG_IGN)
    threading.Thread(target=watch, args=(os.getppid(),), daemon=True).start()
    try:
        # In a container, FASTDL_BIND lets the tunnel's container reach this.
        server = ThreadingHTTPServer((os.environ.get("FASTDL_BIND", "127.0.0.1"), port), Handler)
    except OSError as error:
        sys.exit(f"Skins won't download quickly: port {port} can't be used ({error.strerror}). Is another copy of the server running?")
    server.files = shared_files()
    server.serve_forever()
