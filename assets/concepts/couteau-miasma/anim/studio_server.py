# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Serveur local pour rendre les poses MIASMA dans Studio (#694, A2), sur 127.0.0.1:34990 (port autorisé pour le MCP).

GET /rbxm          Miasma.rbxm en hexadécimal (Studio le relit par SerializationService:DeserializeInstancesAsync)
GET /poses         le fichier de poses (pose_lib.to_json)
GET /shot?name=X   capture la fenêtre Studio dans <dossier>/X.png
GET /quit          arrête le serveur

Usage (racine du worktree) : uv run assets/concepts/couteau-miasma/anim/studio_server.py <dossier_captures> <poses.json>
"""

import json
import os
import sys
import urllib.parse
from http.server import BaseHTTPRequestHandler, HTTPServer

OUT, POSES = sys.argv[1], sys.argv[2]
CAPTURE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "..", "tools", "anim", "capture_server.py")
# find_window et grab de capture_server.py, sans son serveur (qui démarre à la fin du fichier)
cap = type("cap", (), {})()
_ns = {"__name__": "capture"}
exec(open(CAPTURE, encoding="utf-8").read().split("class Handler")[0], _ns)
cap.find_window, cap.grab = _ns["find_window"], _ns["grab"]

RBXM = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "roblox", "export", "Miasma.rbxm")
os.makedirs(OUT, exist_ok=True)


class Handler(BaseHTTPRequestHandler):
    # Cette méthode permet de taire le journal HTTP lorsqu'on rend des dizaines d'images.
    def log_message(self, *args):
        pass

    # Cette méthode permet de répondre avec un corps et un code HTTP.
    def reply(self, body, code=200):
        self.send_response(code)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    # Cette méthode permet de servir le modèle, les poses ou une capture lorsque Studio les demande.
    def do_GET(self):
        url = urllib.parse.urlparse(self.path)
        q = urllib.parse.parse_qs(url.query)
        if url.path == "/rbxm":
            return self.reply(open(RBXM, "rb").read().hex().encode())
        if url.path == "/poses":
            return self.reply(open(POSES, "rb").read())
        if url.path == "/shot":
            wins = cap.find_window()
            if not wins:
                return self.reply(b"fenetre Studio introuvable", 500)
            ok, image = cap.grab(wins[0][0])
            image.save(os.path.join(OUT, q["name"][0] + ".png"))
            return self.reply(json.dumps({"ok": ok, "size": image.size}).encode())
        if url.path == "/quit":
            self.reply(b"bye")
            os._exit(0)
        self.reply(b"?", 404)


HTTPServer(("127.0.0.1", 34990), Handler).serve_forever()
