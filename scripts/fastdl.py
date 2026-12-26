#!/usr/bin/env python3
"""Small web server that sends custom skins and sounds to players quickly.

start.sh runs this next to the game server. It listens on this computer only,
so a Cloudflare tunnel (or similar) has to point at it. Map requests are passed
on to fastdl.me. /address.txt is the address to join, for the website.
"""
import bz2
import os
import re
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import quote, unquote, urlsplit

GAME = Path(__file__).resolve().parent / "server" / "cstrike"
CACHE = Path(__file__).resolve().parent / ".runtime" / "fastdl"
SKINS = Path(__file__).resolve().parent / "skins"
MAPS = "http://main.fastdl.me/maps/"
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


def stop_with_parent(parent):
    while os.getppid() == parent:
        time.sleep(2)
    os._exit(0)


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 27080
    threading.Thread(target=stop_with_parent, args=(os.getppid(),), daemon=True).start()
    try:
        # In a container, FASTDL_BIND lets the tunnel's container reach this.
        server = ThreadingHTTPServer((os.environ.get("FASTDL_BIND", "127.0.0.1"), port), Handler)
    except OSError as error:
        sys.exit(f"Skins won't download quickly: port {port} can't be used ({error.strerror}). Is another copy of the server running?")
    server.files = shared_files()
    server.serve_forever()
