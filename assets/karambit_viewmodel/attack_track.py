# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow", "imageio-ffmpeg", "matplotlib"]
# ///
"""Attaques du Karambit, couteau d'abord (#695, reprise R2) : le couteau prend, sur les images où la réf. le montre, la
pose 3D tirée de l'ajustement de la silhouette (ref_blade_fit.py seq) ; ailleurs, la piste publiée, corrigée en douceur
(la correction s'éteint hors champ et au retour). L'avant-bras porte le couteau par la prise E centrée, plié autour du
manche (le manche reste centré) pour garder la manche à l'angle relevé et la coupe du bras hors du cadre.

  uv run assets/karambit_viewmodel/attack_track.py build <Piste> <seq_fit.json> <dossier sortie>
  (RIG et KNIFE_POINTS en variables d'environnement, comme export_anims.py)

Écrit dans le dossier : anim_<Piste>.json (format de make_rbxm.luau, comme export_anims.py), frames_<Piste>.json
(pièces aux images telles que Roblox les joue, format de chain_render.luau), controle_<Piste>.json (mesures par image
et sous-image, publiée / nouvelle) et orientation_<Piste>.md.
"""

import importlib.util
import json
import math
import os
import sys

import numpy as np
from scipy.spatial.transform import Rotation, Slerp

HERE = os.path.dirname(os.path.abspath(__file__))


def _load(name):
	"""Cette méthode permet de charger un module voisin sans paquet Python."""
	spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + ".py"))
	mod = importlib.util.module_from_spec(spec)
	spec.loader.exec_module(mod)
	return mod


gc_mod = _load("grip_centre")
gv = gc_mod.gv
ea, af, pf, bp = gv.ea, gv.af, gv.pf, gv.bp
FPS = 30
# Par piste : dernière image, clés en plus des images (le départ du Shoot passe sous le bord bas), image où la correction
# du couteau est déjà pleine avant les images ajustées (hors champ ou à peine visible), image hors champ où elle s'est
# éteinte, angle de la manche relevé sur la réf. (« arm » de chain/<Piste>.json, 0 = droite, 90 = bas) là où la main se voit.
TRACKS = {
	"Shoot": {"last": 30, "extra": [0.25, 0.5, 0.75], "full_from": 1, "fade_to": 14},
	"Shoot2": {"last": 32, "extra": [], "full_from": 1, "fade_to": 14},
}
PHI = np.arange(-60.0, 60.1, 5.0)  # pli du poignet essayé (rotation de l'avant-bras autour du manche, degrés)


def sleeve_targets(track):
	"""Cette méthode permet de lire l'angle de la manche relevé sur la réf. par image (chain/<Piste>.json)."""
	d = json.load(open(os.path.join(HERE, "chain", f"{track}.json"), encoding="utf-8"))
	return {float(k): float(v["arm"]) for k, v in d["frames"].items() if "arm" in v}


def correction_schedule(track, rig, fits):
	"""Cette méthode permet de donner la correction du couteau (rotation, translation, repère caméra) aux instants clés :
	nulle au repos, pleine sur les images ajustées, éteinte hors champ ; entre deux, Slerp et interpolation linéaire."""
	cfg = TRACKS[track]
	frames = sorted(fits)
	corr = {}
	for f in frames:
		pub = gv.played(rig, track, f)[0]
		corr[float(f)] = (fits[f][:3, :3] @ pub[:3, :3].T, fits[f][:3, 3] - pub[:3, 3])
	first = corr[float(frames[0])]
	corr[float(cfg["full_from"])] = first
	corr[0.0] = (np.eye(3), np.zeros(3))
	corr[float(cfg["fade_to"])] = (np.eye(3), np.zeros(3))
	corr[float(cfg["last"])] = (np.eye(3), np.zeros(3))
	times = sorted(corr)
	rots = Slerp(times, Rotation.from_matrix(np.stack([corr[t][0] for t in times])))
	trans = np.array([corr[t][1] for t in times])

	def at(t):
		"""Cette méthode permet de donner la correction (rotation, translation) à l'instant t (en images)."""
		t = min(max(t, times[0]), times[-1])
		return rots([t]).as_matrix()[0], np.array([np.interp(t, times, trans[:, i]) for i in range(3)])

	return at


def wrist_plan(track, rig, g, knives, keys, grip):
	"""Cette méthode permet de choisir le pli du poignet clé par clé (programmation dynamique) : manche à l'angle relevé là
	où la main se voit, coupe du bras hors du cadre, lame hors du bras, anneau qui dépasse peu, pas de saut ; pli nul au
	repos (première et dernière clé)."""
	targets = sleeve_targets(track)
	tk = sorted(targets)
	cost = np.zeros((len(keys), len(PHI)))
	for i, (t, k) in enumerate(zip(keys, knives)):
		lo0 = k @ np.linalg.inv(grip)
		near = min(abs(t - x) for x in tk) <= 1.0
		want = float(np.interp(t, tk, [targets[x] for x in tk]))
		for j, d in enumerate(PHI):
			lo = gv.arm_about_handle(k, lo0, d)
			m = g.measure(k, lo)
			ring = gv.in_arm(g, k, lo)["anneau_hors_du_bras_max_stud"]
			c = abs(gv.arm_dir(lo) - want) if near else 0.0
			c += 5000 * gc_mod.cut_in_frame(lo) + 2000 * max(0.0, m["lame_dans_bras_stud"] - 0.02) + 500 * max(0.0, ring - 0.40)
			cost[i, j] = c
		if i in (0, len(keys) - 1):
			cost[i] += np.abs(PHI) * 100  # repos : prise E centrée telle quelle
		elif t >= keys[-1] - 8:
			cost[i] += np.abs(PHI) * 2.0 * (t - (keys[-1] - 8))  # retour au repos : le pli revient à zéro en douceur
	jump = np.abs(PHI[:, None] - PHI[None, :]) * 4.0
	acc, back = cost[0].copy(), []
	for i in range(1, len(keys)):
		tot = acc[:, None] + jump / max(keys[i] - keys[i - 1], 0.25)
		back.append(np.argmin(tot, axis=0))
		acc = tot.min(axis=0) + cost[i]
	j = int(np.argmin(acc))
	path = [j]
	for b in reversed(back):
		j = int(b[j])
		path.append(j)
	return [float(PHI[j]) for j in path[::-1]]


def build(track, seq_json, out_dir):
	"""Cette méthode permet de construire la piste (couteau d'abord, avant-bras par la prise E centrée), de l'exporter au
	format de make_rbxm.luau et de la contrôler telle que Roblox la joue."""
	os.makedirs(out_dir, exist_ok=True)
	cfg = TRACKS[track]
	rig = ea.KnifeRig(os.path.join(HERE, "rig_knife.json"))
	g = gv.Grip(os.environ["KNIFE_POINTS"])
	grip, _ = gc_mod.grip_ec(rig)
	seq = json.load(open(seq_json, encoding="utf-8"))[0]
	fits = {int(f): bp.cf_matrix(v["cf"]) for f, v in seq["images"].items()}
	corr = correction_schedule(track, rig, fits)
	keys = sorted(set(float(v) for v in range(cfg["last"] + 1)) | set(cfg["extra"]))
	knives = []
	for t in keys:
		pub = gv.played(rig, track, t)[0]
		r, dp = corr(t)
		knives.append(bp.frame(r @ pub[:3, :3], pub[:3, 3] + dp))
	phis = wrist_plan(track, rig, g, knives, keys, grip)
	lowers = [gv.arm_about_handle(k, k @ np.linalg.inv(grip), d) for k, d in zip(knives, phis)]
	frames = []
	for t, k, lo in zip(keys, knives, lowers):
		tf = rig.transforms(rig.placed(k, lo))
		frames.append({"t": round(t / FPS, 6), "poses": {p: bp.cf_list(m) for p, m in tf.items()}})
	anim = {"name": track, "loop": False, "frames": frames, "markers": [{"name": n, "t": tt} for n, tt in ea.MARKERS[track]], "parents": ea.PARENTS}
	path = os.path.join(out_dir, f"anim_{track}.json")
	json.dump(anim, open(path, "w", encoding="utf-8"))
	print(path, len(frames), "clés, durée", frames[-1]["t"], "s ; pli du poignet :", [(t, p) for t, p in zip(keys, phis)])
	check(track, rig, g, anim, fits, out_dir)


def played_anim(rig, anim, t):
	"""Cette méthode permet de donner couteau et avant-bras d'une piste exportée à l'instant t (images), comme Roblox."""
	p = rig.forward(ea.roblox_at(anim["frames"], t / FPS))
	return p


def orientation(m, g):
	"""Cette méthode permet de décrire l'orientation de la lame dans le repère caméra : élévation de la direction pied de
	lame → pointe au-dessus de l'horizon, azimut (0 = droit devant, + vers la droite), direction du tranchant, plat."""
	root, tip = bp.point(m, g.blade_root), bp.point(m, g.kp.tip)
	v = bp.unit(tip - root)
	spine, edge = bp.point(m, g.kp.spine_mid), bp.point(m, g.kp.edge[len(g.kp.edge) // 2])
	e = bp.unit(edge - spine)
	return {
		"elevation_deg": round(math.degrees(math.asin(float(np.clip(v[1], -1, 1)))), 1),
		"azimut_deg": round(math.degrees(math.atan2(float(v[0]), float(-v[2]))), 1),
		"tranchant": [round(float(x), 2) for x in e],
		"plat": round(gv.face(m, g), 2),
	}


def frame_measures(g, k, lo):
	"""Cette méthode permet de mesurer une pose jouée : manche dans la section, axe dans le bras, anneau, lame, coupe."""
	m = g.measure(k, lo)
	ia = gv.in_arm(g, k, lo)
	return {
		"section": ia["manche_dans_section"],
		"depuis_bout": ia["manche_depuis_bout_du_bras_stud"],
		"axe_dans_bras": m["axe_manche_dans_bras"],
		"anneau_hors": ia["anneau_hors_du_bras_max_stud"],
		"lame_dans_bras": m["lame_dans_bras_stud"],
		"coupe_cadre": round(gc_mod.cut_in_frame(lo), 3),
		"contact": m["contact_stud"],
	}


def check(track, rig, g, anim, fits, out_dir):
	"""Cette méthode permet de contrôler la piste exportée et la publiée telles que Roblox les joue (images et quarts
	d'image), d'écrire les images de rendu et le tableau d'orientation."""
	pub = json.load(open(os.path.join(HERE, "retarget", "source", f"anim_{track}.json"), encoding="utf-8"))
	last = TRACKS[track]["last"]
	rows, render = [], {}
	worst = {"section": 0.0, "axe_min": 1.0, "anneau": 0.0, "lame": 0.0, "coupe": 0.0}
	prev = None
	for q in np.arange(0, last + 1e-9, 0.25):
		new = played_anim(rig, anim, q)
		old = played_anim(rig, pub, q)
		mn = frame_measures(g, new["Handle"], new["RightLowerArm"])
		mo = frame_measures(g, old["Handle"], old["RightLowerArm"])
		speed = None if prev is None else round(math.degrees(Rotation.from_matrix(new["Handle"][:3, :3] @ prev[:3, :3].T).magnitude()), 1)
		prev = new["Handle"]
		rows.append({"image": float(q), "nouveau": mn, "publie": mo, "couteau_deg_par_quart": speed})
		worst["section"] = max(worst["section"], max(abs(v) for v in mn["section"]))
		worst["axe_min"] = min(worst["axe_min"], mn["axe_dans_bras"])
		worst["anneau"] = max(worst["anneau"], mn["anneau_hors"])
		worst["lame"] = max(worst["lame"], mn["lame_dans_bras"])
		worst["coupe"] = max(worst["coupe"], mn["coupe_cadre"])
		if abs(q - round(q)) < 1e-9:
			render[f"{track}R2_{int(round(q)):04d}"] = {p: bp.cf_list(new[p]) for p in ("Handle", "RightLowerArm", "RightUpperArm", "RightHand")}
	json.dump({"pire": worst, "lignes": rows}, open(os.path.join(out_dir, f"controle_{track}.json"), "w", encoding="utf-8"), indent=1)
	json.dump(render, open(os.path.join(out_dir, f"frames_{track}.json"), "w", encoding="utf-8"))
	outside = lambda key: [r["image"] for r in rows if r[key]["axe_dans_bras"] < 0.5 or r[key]["contact"] < 0.04]  # noqa: E731
	print(track, "pire (nouveau, images et quarts) :", worst)
	print("   manche hors du bras (axe < 0,5 ou contact < 0,04) publié :", outside("publie"))
	print("   manche hors du bras nouveau :", outside("nouveau"))
	print("   rotation du couteau max par quart d'image :", max(r["couteau_deg_par_quart"] or 0 for r in rows))
	lines = [f"# Orientation de la lame, {track} (réf. = ajustement de la silhouette, images où la lame se voit)", "",
		"Repère caméra : élévation au-dessus de l'horizon ; azimut 0 = droit devant, + vers la droite ; tranchant (x droite, y haut, z vers la caméra) ; plat 1 = de face.", "",
		"| image | réf. élév. / azim. / tranchant / plat | publié | nouveau |", "|---|---|---|---|"]
	for f in range(0, last + 1):
		o_new = orientation(played_anim(rig, anim, f)["Handle"], g)
		o_pub = orientation(played_anim(rig, pub, f)["Handle"], g)
		o_ref = orientation(fits[f], g) if f in fits else None
		fmt = lambda o: f"{o['elevation_deg']:+.0f}° / {o['azimut_deg']:+.0f}° / ({o['tranchant'][0]:+.2f} ; {o['tranchant'][1]:+.2f} ; {o['tranchant'][2]:+.2f}) / {o['plat']:.2f}"  # noqa: E731
		lines.append(f"| {f} | {fmt(o_ref) if o_ref else '—'} | {fmt(o_pub)} | {fmt(o_new)} |")
	open(os.path.join(out_dir, f"orientation_{track}.md"), "w", encoding="utf-8").write("\n".join(lines) + "\n")


if __name__ == "__main__":
	if sys.argv[1] == "build":
		build(sys.argv[2], sys.argv[3], sys.argv[4])
