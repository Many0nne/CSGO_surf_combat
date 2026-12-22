# /// script
# requires-python = ">=3.11"
# dependencies = ["DracoPy", "numpy", "pillow"]
# ///
"""Assemble la visionneuse d'animations : un seul HTML, ouvrable hors ligne, avec le viewmodel et les pistes .rbxm tels
quels (ceux qu'on publie), les meshs et cartes publiés, et les clips de la vidéo de référence.

Usage, depuis la racine du worktree :
  uv run tools/anim/viewer/make_viewer.py <config.json> <sortie.html>

Config (chemins relatifs au fichier de config) :
  title      titre de la page
  viewmodel  .rbxm du viewmodel sur lequel jouent les pistes (rig à bras fins : thin_arms_redraw.luau --write)
  tracks     [{ id, label, short?, file, ref?, offset? }] : KeyframeSequence .rbxm ; `ref` = id de la référence montrée
             par défaut ; `offset` = instant de la piste où commence le temps 0 de la référence (s)
  refs       [{ id, label, video, zero, start, end, map, phases? }] : `zero` = image (vitesse réelle, 30 i/s) du temps 0
             du geste ; `start`, `end` en secondes depuis ce zéro ; `map` = noeuds [image réelle, image lue dans la
             vidéo] reliés par des droites (passage à vitesse réelle : [[a, a], [b, b]] ; ralenti : noeuds du calage) ;
             `phases` = [[début, fin, texte], …] affichées sous la barre de temps

Première exécution : npm installe three, fzstd et esbuild (versions épinglées, sans script d'installation) dans
%LOCALAPPDATA%/csgo-anim-viewer. Meshs et cartes : Open Cloud (ROBLOX_OPEN_CLOUD_KEY, scope legacy-asset:manage), gardés
dans le même dossier. ffmpeg, rojo et node doivent être dans le PATH.
"""

import base64
import hashlib
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "preview"))
import fetch_viewmodel as fv  # noqa: E402

PACKAGES = ["three@0.170.0", "fzstd@0.1.1", "esbuild@0.24.0", "playwright-core@1.49.0"]
CACHE = os.path.join(os.environ.get("LOCALAPPDATA") or os.path.expanduser("~/.cache"), "csgo-anim-viewer")
CLIP_RATE = 200  # images par seconde réelle du geste (le ralenti de la référence en contient 200)
CLIP_FPS = 50  # cadence du clip : x0,25 = vitesse nominale, toutes les images sont montrées
MAP_SIZE = 1024


def b64(data):
	return base64.b64encode(data).decode("ascii")


# Cette fonction permet d'installer les dépendances de la page dans le cache lorsqu'elles n'y sont pas à la bonne version.
def packages():
	stamp = os.path.join(CACHE, "installed.txt")
	wanted = " ".join(PACKAGES)
	if not (os.path.exists(stamp) and open(stamp, encoding="utf-8").read() == wanted):
		os.makedirs(CACHE, exist_ok=True)
		with open(os.path.join(CACHE, "package.json"), "w", encoding="utf-8") as f:
			f.write('{"private":true}')
		npm = shutil.which("npm")
		subprocess.run([npm, "install", "--ignore-scripts", "--no-audit", "--no-fund", "--save-exact", *PACKAGES], cwd=CACHE, check=True)
		with open(stamp, "w", encoding="utf-8") as f:
			f.write(wanted)
	return os.path.join(CACHE, "node_modules")


# Cette fonction permet de réunir viewer.js, rbxm.js et three.js en un seul script classique (pas de module : la page
# s'ouvre aussi depuis le disque).
def bundle(modules):
	cmd = ["node", os.path.join(modules, "esbuild", "bin", "esbuild"), os.path.join(HERE, "viewer.js"), "--bundle", "--minify", "--format=iife", "--target=es2022", "--charset=utf8", "--log-level=warning"]
	script = subprocess.run(cmd, check=True, stdout=subprocess.PIPE, env={**os.environ, "NODE_PATH": modules}).stdout.decode("utf-8")
	return script.replace("</script", "<\\/script")


# Cette fonction permet de lire les pièces visibles du viewmodel (bras compris), leur mesh et leurs cartes publiés.
def viewmodel_parts(path):
	with tempfile.TemporaryDirectory() as tmp:
		name = "Viewer"
		tree = {"$className": "DataModel", "ReplicatedStorage": {"ViewModels": {"$className": "Folder", name: {"$path": path.replace("\\", "/")}}}}
		project, place = os.path.join(tmp, "v.project.json"), os.path.join(tmp, "v.rbxlx")
		with open(project, "w", encoding="utf-8") as f:
			json.dump({"name": "viewer", "tree": tree}, f)
		subprocess.run(["rojo", "build", project, "-o", place], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
		fv.SKIP_MODELS.clear()
		return fv.read_viewmodel(place, name)


# Cette fonction permet d'embarquer un mesh ramené à une boîte d'un stud centrée : la page l'étire à la taille de la pièce.
def pack_mesh(data):
	pos, nrm, uv, faces = fv.parse_mesh(data)
	p = np.array(pos, np.float32)
	lo, hi = p.min(0), p.max(0)
	size = np.where(hi > lo, hi - lo, 1)
	# normales en repère de la boîte normalisée : three.js les remet à l'échelle par la transposée inverse
	n = np.array(nrm, np.float32) * size
	n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
	return {
		"pos": b64(((p - (lo + hi) / 2) / size).astype(np.float32).tobytes()),
		"nrm": b64(n.astype(np.float32).tobytes()),
		"uv": b64(np.array(uv, np.float32).tobytes()),
		"idx": b64(np.array(faces, np.uint32).tobytes()),
	}


def webp(image, quality):
	out = io.BytesIO()
	image.save(out, "WEBP", quality=quality, method=6)
	return "data:image/webp;base64," + b64(out.getvalue())


# Cette fonction permet de réunir meshs et cartes des pièces : rugosité (vert) et métal (bleu) dans une seule image.
def pack_look(parts, key):
	cache = os.path.join(CACHE, "assets")
	meshes, textures, looks = {}, {}, {}

	def image(aid, mode):
		im = Image.open(io.BytesIO(fv.download(aid, cache, key))).convert(mode)
		return im.resize((MAP_SIZE, MAP_SIZE), Image.LANCZOS) if im.width > MAP_SIZE else im

	for part in parts:
		if not part["mesh"]:
			continue
		if part["mesh"] not in meshes:
			meshes[part["mesh"]] = pack_mesh(fv.download(part["mesh"], cache, key))
		look, maps = {"mesh": part["mesh"]}, part["maps"]
		if {"Color", "Normal", "Rough", "Metal"} <= maps.keys():
			rm = f"{maps['Rough']}+{maps['Metal']}"
			if rm not in textures:
				textures[maps["Color"]] = webp(image(maps["Color"], "RGB"), 85)
				textures[maps["Normal"]] = webp(image(maps["Normal"], "RGB"), 94)
				rough, metal = image(maps["Rough"], "L"), image(maps["Metal"], "L")
				textures[rm] = webp(Image.merge("RGB", (Image.new("L", rough.size, 255), rough, metal.resize(rough.size))), 93)
			look["maps"] = {"Color": maps["Color"], "Normal": maps["Normal"], "RoughMetal": rm}
		elif maps:
			print(f"[make_viewer] {part['name']} : cartes incomplètes ({', '.join(maps)}), couleur unie")
		looks[part["name"]] = look
	return meshes, textures, looks


# Cette fonction permet de couper un geste de la vidéo en clip à cadence constante (CLIP_RATE images par seconde réelle),
# en prenant l'image voulue d'après les noeuds du calage ; images clés rapprochées pour l'avance image par image.
def make_clip(video, ref):
	real, read = zip(*ref["map"])
	frames = int(round((ref["end"] - ref["start"]) * CLIP_RATE))
	t = ref["start"] + (np.arange(frames) + 0.5) / CLIP_RATE
	x = ref["zero"] + t * 30
	if x[0] < real[0] - 1.01 or x[-1] > real[-1] + 1.01:
		raise SystemExit(f"[make_viewer] {ref['id']} : clip de {x[0]:.1f} à {x[-1]:.1f}, calage de {real[0]} à {real[-1]}")
	wanted = np.round(np.interp(x, real, read)).astype(int)
	tag = hashlib.sha256(json.dumps([os.path.basename(video), os.path.getsize(video), wanted.tolist(), CLIP_FPS]).encode()).hexdigest()[:16]
	out = os.path.join(CACHE, "clips", tag + ".mp4")
	if not os.path.exists(out):
		os.makedirs(os.path.dirname(out), exist_ok=True)
		probe = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height", "-of", "csv=p=0", video], check=True, stdout=subprocess.PIPE).stdout.decode()
		w, h = (int(v) for v in probe.strip().strip(",").split(",")[:2])
		first, last = int(wanted.min()), int(wanted.max())
		cmd = ["ffmpeg", "-v", "error", "-ss", f"{max(0, first / 30 - 0.0167):.4f}", "-i", video, "-frames:v", str(last - first + 1), "-fps_mode", "passthrough", "-f", "rawvideo", "-pix_fmt", "yuv420p", "-"]
		raw = subprocess.run(cmd, check=True, stdout=subprocess.PIPE).stdout
		n = w * h * 3 // 2
		if len(raw) != n * (last - first + 1):
			raise SystemExit(f"[make_viewer] {ref['id']} : {len(raw) // n} images lues au lieu de {last - first + 1}")
		enc = ["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "yuv420p", "-s", f"{w}x{h}", "-r", str(CLIP_FPS), "-i", "-", "-c:v", "libx264", "-preset", "slow", "-crf", "25", "-g", "12", "-bf", "0", "-pix_fmt", "yuv420p", "-movflags", "+faststart", out + ".tmp.mp4"]
		subprocess.run(enc, check=True, input=b"".join(raw[(i - first) * n : (i - first + 1) * n] for i in wanted))
		os.replace(out + ".tmp.mp4", out)
	with open(out, "rb") as f:
		data = f.read()
	print(f"[make_viewer] {ref['id']} : {frames} images, {len(data) / 1e6:.2f} Mo")
	return {"id": ref["id"], "label": ref["label"], "start": ref["start"], "end": ref["end"], "frames": frames, "rate": CLIP_RATE, "fps": CLIP_FPS, "phases": ref.get("phases", []), "clip": b64(data)}


def main():
	if len(sys.argv) != 3:
		raise SystemExit(__doc__)
	config_path, out = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
	with open(config_path, encoding="utf-8") as f:
		config = json.load(f)
	base = os.path.dirname(config_path)
	key = os.environ.get("ROBLOX_OPEN_CLOUD_KEY", "")

	def path(p):
		return os.path.normpath(os.path.join(base, p))

	def file64(p):
		with open(path(p), "rb") as f:
			return b64(f.read())

	meshes, textures, looks = pack_look(viewmodel_parts(path(config["viewmodel"])), key)
	with ThreadPoolExecutor(3) as pool:
		clips = list(pool.map(lambda r: make_clip(path(r["video"]), r), config["refs"]))
	data = {
		"viewmodel": file64(config["viewmodel"]),
		"background": config.get("background"),
		"meshes": meshes,
		"textures": textures,
		"parts": looks,
		"tracks": [{**{k: v for k, v in t.items() if k != "file"}, "file": file64(t["file"])} for t in config["tracks"]],
		"refs": clips,
	}
	with open(os.path.join(HERE, "template.html"), encoding="utf-8") as f:
		page = f.read()
	page = page.replace("__TITLE__", config["title"]).replace("__DATA__", json.dumps(data, ensure_ascii=False).replace("</", "<\\/")).replace("__SCRIPT__", bundle(packages()))
	with open(out, "w", encoding="utf-8", newline="\n") as f:
		f.write(page)
	print(f"[make_viewer] {out} : {os.path.getsize(out) / 1e6:.1f} Mo, pièces {', '.join(looks)}")


if __name__ == "__main__":
	sys.stdout.reconfigure(encoding="utf-8")
	main()
