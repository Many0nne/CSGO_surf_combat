# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "pillow", "zstandard"]
# ///
"""Prépare l'aperçu Studio du karambit CS:GO sans rien publier (#695) : meshs et cartes en un seul JSON.

  uv run assets/karambit_knife/csgo_preview.py <couteau.glb> <cartes> <sortie.json>

À servir par `CAPTURE_PORT=34990 uv run tools/anim/capture_server.py <captures> <sortie.json>`, puis lancer
dans `execute_luau` (mode Edit) le script csgo_preview.luau, embarqué dans le JSON :
  local h = game:GetService("HttpService")
  loadstring(h:JSONDecode(h:GetAsync("http://localhost:34990/frames")).luau)()

Sommets dans le repère local de `Handle` ; tableaux float32 et images
RGBA compressés en zstd puis base64.
"""

import base64
import json
import os
import struct
import sys

import numpy as np
import zstandard
from PIL import Image

GLB, TEX, OUT = sys.argv[1:4]
SIZE = {"Color": 1024, "Normal": 1024, "Rough": 512, "Metal": 512}


def pack(raw):
	"""Cette méthode permet de compresser des octets pour Studio (EncodingService : base64 puis zstd)."""
	return base64.b64encode(zstandard.ZstdCompressor(level=12).compress(raw)).decode("ascii")


def main():
	"""Cette méthode permet d'écrire, par pièce, 8 flottants par coin de triangle (position, normale, uv), puis les cartes."""
	b = open(GLB, "rb").read()
	n = struct.unpack("<I", b[12:16])[0]
	j, blob = json.loads(b[20 : 20 + n]), b[20 + n + 8 :]

	def read(i):
		"""Cette méthode permet de lire un accesseur glTF en tableau."""
		a = j["accessors"][i]
		v = j["bufferViews"][a["bufferView"]]
		kind = {5126: np.float32, 5125: np.uint32, 5123: np.uint16}[a["componentType"]]
		width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]
		start = v.get("byteOffset", 0) + a.get("byteOffset", 0)
		return np.frombuffer(blob, kind, a["count"] * width, start).reshape(a["count"], width)

	with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "csgo_preview.luau"), encoding="utf-8") as fh:
		out = {"meshes": {}, "maps": {}, "luau": fh.read()}
	for node in j["nodes"]:
		p = j["meshes"][node["mesh"]]["primitives"][0]
		at = p["attributes"]
		rows = np.hstack([read(at["POSITION"]), read(at["NORMAL"]), read(at["TEXCOORD_0"])])[read(p["indices"]).ravel()]
		lo, hi = rows[:, :3].min(0), rows[:, :3].max(0)
		centre = (lo + hi) / 2  # Studio centre une MeshPart sur la boîte de son mesh
		rows = rows.copy()
		rows[:, :3] -= centre
		out["meshes"][node["name"]] = {"mat": j["materials"][p["material"]]["name"], "at": centre.tolist(), "tris": len(rows) // 3, "data": pack(rows.astype("<f4").tobytes())}
	for mat in ("BLADE", "GRIP"):
		for kind, size in SIZE.items():
			im = Image.open(os.path.join(TEX, f"{mat}_{kind}.png")).convert("RGBA").resize((size, size), Image.BOX)
			out["maps"][f"{mat}_{kind}"] = {"size": size, "data": pack(im.tobytes())}
	with open(OUT, "w", encoding="ascii") as fh:
		json.dump(out, fh)
	print(OUT, round(os.path.getsize(OUT) / 1e6, 1), "Mo", {k: v["tris"] for k, v in out["meshes"].items()})


main()
