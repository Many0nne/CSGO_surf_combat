# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Serveur local de la preuve d'identité (#694, branchement E1), sur 127.0.0.1:34990 (port autorisé pour le MCP).

Sert à `preuve.luau` le modèle publié, le viewmodel, les KeyframeSequence, les poses validées et les tables de vue,
capture la fenêtre Studio et reçoit les mesures.

GET /hex?f=<clé>       fichier en hexadécimal : src (Miasma.rbxm publié), vm (viewmodel), ks_<Piste>
GET /lua               preuve.luau (lancé dans Studio par loadstring, TRACK remplacé)
GET /json?f=<clé>      poses_<Piste> (poses.json du rendu validé), vue_<Piste>
GET /shot?name=X       capture la fenêtre Studio dans <captures>/X.png
GET /mesure?d=<json>   ajoute une ligne de mesures à <captures>/mesures.jsonl
GET /quit              arrête le serveur

Usage (racine du worktree) :
  uv run assets/miasma_viewmodel/preuve/serveur.py <captures> <viewmodel.rbxm> Shoot=<poses.json> Stab=<…> …
"""

import json
import os
import sys
import urllib.parse
from http.server import BaseHTTPRequestHandler, HTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..", "..")
EXPORT = os.path.join(HERE, "..", "export")
OUT, VM = sys.argv[1], sys.argv[2]
POSES = dict(a.split("=", 1) for a in sys.argv[3:])
CAPTURE = os.path.join(ROOT, "tools", "anim", "capture_server.py")
_ns = {"__name__": "capture"}
exec(open(CAPTURE, encoding="utf-8").read().split("class Handler")[0], _ns)
find_window, grab = _ns["find_window"], _ns["grab"]
os.makedirs(OUT, exist_ok=True)


# Cette méthode permet de trouver le fichier désigné par une clé de requête lorsque Studio demande une source.
def chemin(cle):
    if cle == "src":
        return os.path.join(ROOT, "assets", "concepts", "couteau-miasma", "roblox", "export", "Miasma.rbxm")
    if cle == "vm":
        return VM
    if cle.startswith("ks_"):
        return os.path.join(EXPORT, "Miasma_" + cle[3:] + ".rbxm")
    if cle.startswith("poses_"):
        return POSES[cle[6:]]
    if cle.startswith("vue_"):
        return os.path.join(EXPORT, cle + ".json")
    raise KeyError(cle)


class Handler(BaseHTTPRequestHandler):
    # Cette méthode permet de taire le journal HTTP lorsqu'on rend des centaines d'images.
    def log_message(self, *args):
        pass

    # Cette méthode permet de répondre avec un corps et un code HTTP.
    def reply(self, body, code=200):
        self.send_response(code)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    # Cette méthode permet de servir fichiers et captures lorsque Studio les demande.
    def do_GET(self):
        url = urllib.parse.urlparse(self.path)
        q = urllib.parse.parse_qs(url.query)
        try:
            if url.path == "/hex":
                return self.reply(open(chemin(q["f"][0]), "rb").read().hex().encode())
            if url.path == "/lua":
                return self.reply(open(os.path.join(HERE, "preuve.luau"), "rb").read())
            if url.path == "/json":
                return self.reply(open(chemin(q["f"][0]), "rb").read())
            if url.path == "/shot":
                wins = find_window()
                if not wins:
                    return self.reply(b"fenetre Studio introuvable", 500)
                ok, image = grab(wins[0][0])
                image.save(os.path.join(OUT, q["name"][0] + ".png"))
                return self.reply(json.dumps({"ok": ok, "size": image.size}).encode())
            if url.path == "/mesure":
                with open(os.path.join(OUT, "mesures.jsonl"), "a", encoding="utf-8") as f:
                    f.write(q["d"][0] + "\n")
                return self.reply(b"ok")
            if url.path == "/quit":
                self.reply(b"bye")
                os._exit(0)
        except (KeyError, OSError) as e:
            return self.reply(str(e).encode(), 404)
        self.reply(b"?", 404)


HTTPServer(("127.0.0.1", 34990), Handler).serve_forever()
