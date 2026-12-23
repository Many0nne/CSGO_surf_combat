"""Rendus des skins du catalogue et planches de tri, recomposées depuis les saisons actuelles (#631, #830).

Un rendu par skin, sans titre de caisse : docs/skins/rendus/<awp|m9|karambit>_<appearance>.png (AWP de profil gauche,
M9 en vue « lame », karambit face A, fond transparent recadré). Les planches se recomposent à partir de ces rendus, et
suivent donc les saisons et la réserve de ShopCatalog.luau et les noms d'InventoryRules.luau quand ceux-ci changent.

Usage (depuis la racine du dépôt) :
  uv run --with pillow tools/skins/catalog_boards.py render --glb <m9.glb> [--only pan,zone] [--force]
  uv run --with pillow tools/skins/catalog_boards.py boards <dossier> [--by-weapon]
`render` ne rend que les skins sans rendu (sauf --only / --force) ; le .glb de la M9 vient de
tools/preview/fetch_viewmodel.py, celui du karambit de assets/karambit_knife/skins/build_skin_model.py. `boards` écrit
une planche par saison (armes mêlées) et une par arme ayant une réserve, ou avec --by-weapon une planche par arme avec
tous ses skins, triés par rareté. Il lit ShopCatalog par Lune (dump_catalog.luau).
"""

import json
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
RENDERS = os.path.join(ROOT, "docs", "skins", "rendus")
BLENDER = os.environ.get("BLENDER", r"C:\Program Files\Blender Foundation\Blender 5.2\blender.exe")
WEAPONS = {"weapon.awp": ("awp", "AWP", "AWP"), "weapon.m9bayonet": ("m9", "M9Bayonet", "M9"),
	"weapon.karambit": ("karambit", "Karambit", "KARAMBIT")}
# Vue du catalogue par arme (render_views.py)
VIEW = {"awp": "profil", "m9": "lame", "karambit": "face_a"}
RARITIES = [
	("common", "COMMUN", (150, 160, 172)),
	("rare", "RARE", (70, 120, 230)),
	("exceptional", "EXCEPTIONNEL", (170, 70, 220)),
	("legendary", "LÉGENDAIRE", (235, 75, 75)),
]
CW, CH, LABEL, COLS, PAD, HEAD = 600, 340, 46, 4, 10, 90
FONT = "C:/Windows/Fonts/bahnschrift.ttf"


# Cette méthode permet de lire un fichier source Luau du dépôt.
def read(rel):
	with open(os.path.join(ROOT, rel), encoding="utf-8") as f:
		return f.read()


# Cette méthode permet de lister les skins d'InventoryRules (arme, nom affiché, apparence, rareté imposée éventuelle).
def catalog_skins():
	skins = {}
	for block in re.findall(r"\{[^{}]*type = \"skin\"[^{}]*\}", read("src/shared/InventoryRules.luau")):
		f = {k: (re.search(k + r' = "([^"]*)"', block) or [None, None])[1] for k in ("weapon", "appearance", "name", "rarity")}
		skins[(f["weapon"], f["appearance"])] = {"name": f["name"], "rarity": f["rarity"]}
	return skins


# Cette méthode permet de lister les planches à écrire depuis ShopCatalog : (titre, [(rareté, arme, apparence)]) pour
# chaque saison puis pour chaque arme en réserve ; arrêt avec un message si aucune saison n'est trouvée.
def groups():
	try:
		run = subprocess.run(["lune", "run", "tools/skins/dump_catalog.luau"], cwd=ROOT, capture_output=True, check=True,
			encoding="utf-8")
	except (OSError, subprocess.CalledProcessError) as err:
		sys.exit(f"lecture de ShopCatalog impossible : {getattr(err, 'stderr', None) or err}")
	data = json.loads(run.stdout)
	order = [r for r, _, _ in RARITIES]
	# une table Luau vide s'encode en liste, d'où le `or {}`
	cells = lambda weapon, content: [(r, weapon, a) for r in order for a in (content or {}).get(r, [])]
	out = []
	for season in data["seasons"]:
		content = [c for w in season["weapons"] for c in cells(w, (season["skins"] or {}).get(w))]
		if content:
			out.append((season["name"], sorted(content, key=lambda c: order.index(c[0]))))
	if not out:
		sys.exit("aucune saison avec des skins dans ShopCatalog.SEASONS : aucune planche écrite")
	for weapon, content in (data["reserve"] or {}).items():
		if cells(weapon, content):
			out.append((WEAPONS[weapon][2] + " · RÉSERVE", cells(weapon, content)))
	return out


# Cette méthode permet de donner le chemin du rendu d'un skin.
def render_path(weapon, appearance):
	return os.path.join(RENDERS, f"{WEAPONS[weapon][0]}_{appearance}.png")


# Cette méthode permet de rendre un skin dans Blender sans interface puis de recadrer le rendu sur l'arme.
def render_one(weapon, appearance, glb):
	short, folder, _ = WEAPONS[weapon]
	tex = os.path.join(ROOT, "assets", "skins", appearance, folder).replace("\\", "/")
	with tempfile.TemporaryDirectory() as tmp:
		out = os.path.join(tmp, "r").replace("\\", "/")
		script = os.path.join(ROOT, "tools", "skins", "render_views.py")
		if short == "awp":
			cmd = [BLENDER, "-b", os.path.join(ROOT, "assets", "awp", "AWP.blend"), "--factory-startup", "--python", script,
				"--", "awp", tex, out, "--views", "profil", "--samples", "32"]
		else:
			cmd = [BLENDER, "-b", "--factory-startup", "--python", script, "--", short, tex, out, "--glb", glb, "--views",
				VIEW[short], "--samples", "32"]
		subprocess.run(cmd, capture_output=True, check=True)
		im = Image.open(f"{out}_{VIEW[short]}.png").convert("RGBA")
		bbox = im.getchannel("A").point(lambda a: 255 if a > 8 else 0).getbbox()
		(im.crop(bbox) if bbox else im).save(render_path(weapon, appearance), optimize=True)
	return appearance


# Cette méthode permet de rendre les skins demandés, ou ceux qui n'ont pas encore de rendu, quatre à la fois.
def cmd_render(args):
	only = set(args[args.index("--only") + 1].split(",")) if "--only" in args else None
	glb = args[args.index("--glb") + 1] if "--glb" in args else ""
	os.makedirs(RENDERS, exist_ok=True)
	todo = [(w, a) for (w, a) in catalog_skins() if (only is None or a in only)
		and ("--force" in args or only or not os.path.exists(render_path(w, a)))]
	knives = {w for w, _ in todo if w != "weapon.awp"}
	if knives and (not glb or len(knives) > 1):
		sys.exit("--glb <couteau.glb> requis pour rendre les skins d'un couteau, un seul couteau à la fois (--only)")
	with ThreadPoolExecutor(4) as pool:
		for done in pool.map(lambda t: render_one(t[0], t[1], glb), todo):
			print("rendu", done)


# Cette méthode permet de dessiner une planche titrée d'après une liste de (rareté, arme, apparence).
def board(title, cells, path, skins):
	font, small, big = ImageFont.truetype(FONT, 26), ImageFont.truetype(FONT, 18), ImageFont.truetype(FONT, 44)
	rows = (len(cells) + COLS - 1) // COLS
	img = Image.new("RGB", (CW * COLS, HEAD + (CH + LABEL) * rows), (20, 22, 26))
	d = ImageDraw.Draw(img)
	d.text((24, 22), title, font=big, fill=(235, 235, 240))
	colors = {r: (label, c) for r, label, c in RARITIES}
	for i, (rarity, weapon, appearance) in enumerate(cells):
		x, y = (i % COLS) * CW, HEAD + (i // COLS) * (CH + LABEL)
		for yy in range(CH):
			k = yy / CH
			d.line([(x + 4, y + yy), (x + CW - 4, y + yy)], fill=tuple(int(a + (b - a) * k) for a, b in zip((62, 66, 76), (28, 30, 35))))
		p = render_path(weapon, appearance)
		if os.path.exists(p):
			im = Image.open(p).convert("RGBA")
			im.thumbnail((CW - 2 * PAD, CH - 2 * PAD), Image.LANCZOS)
			img.paste(im, (x + (CW - im.width) // 2, y + (CH - im.height) // 2), im)
		else:
			d.text((x + CW // 2, y + CH // 2), "pas de rendu", font=font, fill=(200, 90, 90), anchor="mm")
		label, color = colors.get(rarity, ("?", (200, 200, 200)))
		d.rectangle([x + 4, y + CH, x + CW - 4, y + CH + 5], fill=color)
		name = (skins.get((weapon, appearance)) or {}).get("name") or appearance
		d.text((x + 14, y + CH + 12), name, font=font, fill=(240, 240, 240))
		d.text((x + CW - 14, y + CH + 17), label, font=small, fill=color, anchor="ra")
	img.save(path, quality=90)
	print(path)


# Cette méthode permet d'écrire les planches par saison et par réserve (ou par arme) dans le dossier donné.
def cmd_boards(args):
	out = args[0]
	os.makedirs(out, exist_ok=True)
	skins = catalog_skins()
	order = [r for r, _, _ in RARITIES]
	boards = groups()
	if "--by-weapon" in args:
		rarity = {(w, a): r for _, content in boards for r, w, a in content}
		for weapon, (short, _, label) in WEAPONS.items():
			cells = [(skins[k]["rarity"] or rarity.get(k, "?"), weapon, k[1]) for k in skins if k[0] == weapon]
			if not cells:  # arme prête à recevoir des skins mais sans skin au catalogue (karambit, #769)
				continue
			cells.sort(key=lambda c: (order.index(c[0]) if c[0] in order else 9, c[2]))
			board(f"{label} · TOUS LES SKINS", cells, os.path.join(out, f"planche_{short}_tous.jpg"), skins)
		return
	for i, (name, cells) in enumerate(boards):
		slug = re.sub(r"[^a-z0-9]+", "_", name.lower().replace("é", "e").replace("è", "e")).strip("_")
		board(name, cells, os.path.join(out, f"planche_{i + 1:02d}_{slug}.jpg"), skins)


if __name__ == "__main__":
	{"render": cmd_render, "boards": cmd_boards}[sys.argv[1]](sys.argv[2:])
