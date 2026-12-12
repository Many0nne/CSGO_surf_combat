"""Préparation Roblox (#694), étape 4 : publication Open Cloud des pièces de MIASMA (roblox/export/).

Pour chaque pièce demandée : le FBX en Model (tools/publish_asset.sh), puis chacune de ses cartes PNG en Decal et l'id de
l'image contenue dans le Decal (Asset Delivery, comme tools/skins/publish_skin.py : l'id du Decal ne s'affiche pas sur
une SurfaceAppearance). Les ids sont écrits au fur et à mesure dans roblox/export/ids.json ; une entrée déjà présente
n'est pas republiée (reprise sans doublon).

Usage (depuis la racine du worktree) :
  uv run assets/concepts/couteau-miasma/roblox4_publier.py <Piece>[,<Piece>…]
"""

import json
import os
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path("tools/skins").resolve()))
from publish_skin import image_id  # noqa: E402

E = Path("assets/concepts/couteau-miasma/roblox/export")
SORTIE = E / "ids.json"


# Cette méthode permet de lire la clé Open Cloud lorsqu'elle n'est définie que comme variable utilisateur Windows
# (absente du terminal courant), sans jamais l'afficher.
def cle():
	k = os.environ.get("ROBLOX_OPEN_CLOUD_KEY")
	if k:
		return k
	r = subprocess.run(["powershell.exe", "-NoProfile", "-Command",
	                    "[Environment]::GetEnvironmentVariable('ROBLOX_OPEN_CLOUD_KEY','User')"],
	                   capture_output=True, text=True)
	return r.stdout.strip()


# Cette méthode permet de publier un fichier par tools/publish_asset.sh et de renvoyer l'assetId lorsque l'envoi aboutit ;
# arrête tout sinon (pas de contournement : quota, modération, clé).
def publier(chemin, type_, nom):
	r = subprocess.run(["bash", "tools/publish_asset.sh", str(chemin), type_, nom], capture_output=True, text=True)
	if r.returncode != 0:
		raise SystemExit(f"[roblox4_publier] {chemin.name} : {r.stderr.strip()}")
	return r.stdout.strip().splitlines()[-1]


if __name__ == "__main__":
	pieces = sys.argv[1].split(",")
	k = cle()
	if not k:
		raise SystemExit("[roblox4_publier] clé ROBLOX_OPEN_CLOUD_KEY absente")
	info = json.loads((E / "miasma.json").read_text(encoding="utf-8"))
	ids = json.loads(SORTIE.read_text(encoding="utf-8")) if SORTIE.exists() else {}
	for p in pieces:
		e = ids.setdefault(p, {})
		if not e.get("Model"):
			e["Model"] = publier(E / f"{p}.fbx", "Model", f"CSGO_Miasma_{p}")
			SORTIE.write_text(json.dumps(ids, indent=1, sort_keys=True), encoding="utf-8")
			print(f"[roblox4_publier] {p} Model {e['Model']}", flush=True)
		for carte, fichier in info["pieces"][p]["cartes"].items():
			c = e.setdefault("cartes", {}).setdefault(carte, {})
			if c.get("image"):
				continue
			if not c.get("Decal"):
				c["Decal"] = publier(E / fichier, "Decal", f"CSGO_Miasma_{p}_{carte}")
				SORTIE.write_text(json.dumps(ids, indent=1, sort_keys=True), encoding="utf-8")
			c["image"] = f"rbxassetid://{image_id(c['Decal'], k)}"
			SORTIE.write_text(json.dumps(ids, indent=1, sort_keys=True), encoding="utf-8")
			print(f"[roblox4_publier] {p} {carte} Decal {c['Decal']} -> image {c['image']}", flush=True)
	print(f"[roblox4_publier] {SORTIE}")
