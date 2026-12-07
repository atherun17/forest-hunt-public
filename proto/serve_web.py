"""Open the local build at the same origin on every launch, preserving web saves."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.error import URLError
from urllib.request import urlopen
import webbrowser

ADDRESS = ("127.0.0.1", 18793)
URL = f"http://{ADDRESS[0]}:{ADDRESS[1]}/"
ROOT = Path(__file__).resolve().parent / "web"


class GameFiles(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("X-Local-Game", "act1-village")
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()


def main():
    try:
        server = ThreadingHTTPServer(ADDRESS, partial(GameFiles, directory=str(ROOT)))
    except OSError:
        try:
            with urlopen(URL, timeout=2) as response:
                if response.headers.get("X-Local-Game") == "act1-village":
                    webbrowser.open(URL)
                    return
        except (OSError, URLError):
            pass
        raise SystemExit("The game's local port is in use.")
    with server:
        webbrowser.open(URL)
        print(URL, flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
