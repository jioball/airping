"""Tiny HTTP file server for staging AirPing .shortcut files to the iPhone.

Serves the shortcuts/ folder with a forced application/octet-stream attachment
Content-Disposition so Safari downloads the signed file instead of rendering it.
"""
import os
import posixpath
import sys
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlsplit

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "shortcuts"))
DOWNLOAD_NAMES = {
    "airping-lost.shortcut": "I lost my phone.shortcut",
    "airping-found.shortcut": "I found my phone.shortcut",
}


class Handler(SimpleHTTPRequestHandler):
    def end_headers(self):
        path = unquote(urlsplit(self.path).path)
        if path.endswith(".shortcut"):
            disk_name = posixpath.basename(path).replace('"', "")
            name = DOWNLOAD_NAMES.get(disk_name, disk_name)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Disposition", f'attachment; filename="{name}"')
        self.send_header("Cache-Control", "no-store")
        super().end_headers()


def main():
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8899
    handler = partial(Handler, directory=ROOT)
    server = ThreadingHTTPServer(("0.0.0.0", port), handler)
    print(f"serving {ROOT} on 0.0.0.0:{port}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
