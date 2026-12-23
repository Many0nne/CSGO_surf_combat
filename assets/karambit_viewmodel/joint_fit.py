# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow", "imageio-ffmpeg", "matplotlib"]
# ///
"""Attaques du Karambit, couteau et bras ajustés ensemble (#695, reprise R2b). Sur les images où la réf. montre la lame,
on ajuste à la fois la pose du couteau (silhouette de la lame, comme ref_blade_fit.py) et le poignet : rotation de
l'avant-bras autour du centre du manche (le manche reste centré dans la section), pli autour de l'axe du manche (±45°)
et déviation perpendiculaire (±25°), en courbes continues (nœuds aux images 1 à 6, PCHIP). Le bras vise l'angle de la
manche relevé sur la réf., garde coude et coupe hors du cadre et ne cache pas la lame.

  uv run assets/karambit_viewmodel/joint_fit.py fit <Piste> <knife_tris.npz> <dossier fit_<Piste>> <dossier sortie>
  (RIG et KNIFE_POINTS en variables d'environnement, comme export_anims.py)
"""

import importlib.util
import json
import math
import os
import sys

import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.optimize import least_squares
from scipy.spatial.transform import Rotation, Slerp

HERE = os.path.dirname(os.path.abspath(__file__))


def _load(name):
	"""Cette méthode permet de charger un module voisin sans paquet Python."""
	spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + ".py"))
	mod = importlib.util.module_from_spec(spec)
	spec.loader.exec_module(mod)
	return mod


at = _load("attack_track")
rbf = _load("ref_blade_fit")
gv, gc_mod = at.gv, at.gc_mod
ea, af, pf, bp = gv.ea, gv.af, gv.pf, gv.bp
_PLAYED, _played_raw = {}, gv.played


def _played_cached(rig, name, frame):
	"""Cette méthode permet de garder en mémoire les poses de la piste publiée (la lecture du fichier à chaque appel
	rendait l'ajustement des heures plus long)."""
	key = (name, round(float(frame), 5))
	if key not in _PLAYED:
		_PLAYED[key] = _played_raw(rig, name, frame)
	return _PLAYED[key]


gv.played = _played_cached
FITTED = (2, 3, 4)  # images où la lame de la réf. est ajustée
KNOTS = (1, 2, 3, 4, 5, 6)  # nœuds des courbes du poignet
PLI_MAX, DEV_MAX = math.radians(45), math.radians(25)
ELEV_TOL = 20.0  # écart d'élévation toléré à l'ajustement de silhouette (degrés)
EDGE_UP_MAX = 0.8
LOSS = os.environ.get("JOINT_LOSS", "soft_l1")  # « linear » pour que les pénalités (anneau, tranchant, cadre) pèsent pleinement
# décalage du bras dans sa section (stud) : centre du manche gardé dans ±0,30 de la demi-section (X part de -0,15)
OX_RANGE, OZ_RANGE = (-0.45 * 0.425, 0.15 * 0.425), (-0.30 * 0.425, 0.30 * 0.425)
SIL_WEIGHT = {"Shoot2": {4: 0.3}}  # images dont la silhouette est peu fiable (anneau caché, ajustement isolé ambigu)
SLEEVE_OFFSET = float(os.environ.get("JOINT_SLEEVE_OFFSET", "0"))  # degrés ajoutés à l'angle de manche visé (essai d'arbitrage)
STARTS = ((0, 0), (-30, 0), (30, 0), (0, -15), (0, 15))  # départs du poignet (pli, déviation), degrés  # tranchant jamais tourné vers le ciel (composante verticale du tranchant)


def wrist_arm(knife, grip, pli, dev, ox=0.0, oz=0.0):
	"""Cette méthode permet de placer l'avant-bras porté par la prise, tourné autour du centre du manche : pli autour de
	l'axe du manche, puis déviation autour de l'axe perpendiculaire au manche et à l'avant-bras ; puis décalé dans le plan
	de sa section de (ox, oz) stud (le manche s'écarte d'autant du centre, dans la tolérance accordée)."""
	lo0 = knife @ np.linalg.inv(grip)
	ha = bp.unit(knife[:3, 2])
	perp = bp.unit(np.cross(lo0[:3, 1], ha))
	r = Rotation.from_rotvec(ha * pli).as_matrix() @ Rotation.from_rotvec(perp * dev).as_matrix()
	lo = gv.rotate_about(lo0, knife[:3, 3], r)
	lo[:3, 3] = lo[:3, 3] + lo[:3, 0] * ox + lo[:3, 2] * oz
	return lo


def elbow_points(lower):
	"""Cette méthode permet de donner les coins de la section de l'avant-bras au coude (4,2 stud du bout)."""
	end, d = pf.fist_end(lower), lower[:3, 1]
	hx, hz = lower[:3, 0] * 0.425, lower[:3, 2] * 0.425
	return [end + d * bp.LOWER_LEN + hx * sx + hz * sz for sx in (-1, 1) for sz in (-1, 1)]


def frame_penalty(lower):
	"""Cette méthode permet de mesurer ce qui ne devrait pas être dans le cadre 16:9 : coupe du bras et coude."""
	return max(af.inside_frame(p, 16 / 9) for p in af.far_points(lower) + elbow_points(lower))


def occlusion(knife, lower, pts):
	"""Cette méthode permet de mesurer, de façon continue, combien la lame est cachée par l'avant-bras : pour chaque point
	de la lame plus loin que l'avant-bras, enfoncement (px) de sa projection dans la bande que l'avant-bras occupe à l'écran."""
	end, d = pf.fist_end(lower), lower[:3, 1]
	a, b = end, end + d * 3.0
	pa, pb = bp.project(a) * [1280, 720], bp.project(b) * [1280, 720]
	out = []
	for p in pts:
		q = bp.point(knife, p)
		pq = bp.project(q) * [1280, 720]
		ab = pb - pa
		t = float(np.clip((pq - pa) @ ab / max(ab @ ab, 1e-9), 0, 1))
		c3 = a + (b - a) * t
		depth = max(-c3[2], 0.2)
		half = 0.425 / depth * 360  # demi-largeur apparente (px), FOV vertical 90°
		dist = float(np.linalg.norm(pq - (pa + ab * t)))
		behind = -q[2] > -c3[2] - 0.2
		out.append(max(0.0, half - dist) if behind else 0.0)
	return np.array(out)


def visible_share(knife, lower, pts):
	"""Cette méthode permet de donner la part des points de la lame non cachés par l'avant-bras (lancer de rayons)."""
	return 1.0 - pf.hidden_blade(knife, lower, list(pts)) / len(pts)


def elevation(m, g):
	"""Cette méthode permet de donner l'élévation (degrés) de la lame au-dessus de l'horizon et la composante verticale du
	tranchant."""
	o = at.orientation(m, g)
	return o["elevation_deg"], o["tranchant"][1]


def fit(track, tris_path, fit_dir, out_dir, init_json=None):
	"""Cette méthode permet d'ajuster couteau (images 2 à 4) et poignet (courbes continues) ensemble, depuis plusieurs
	départs du poignet, et d'écrire joint_fit.json (poses, nœuds, mesures, ce qui a été cédé)."""
	os.makedirs(out_dir, exist_ok=True)
	rig = ea.KnifeRig(os.path.join(HERE, "rig_knife.json"))
	g = gv.Grip(os.environ["KNIFE_POINTS"])
	grip, _ = gc_mod.grip_ec(rig)
	tris = {k: v for k, v in np.load(tris_path).items()}
	res = json.load(open(os.path.join(fit_dir, "ref_fit.json"), encoding="utf-8"))
	seq = json.load(open(os.path.join(fit_dir, "seq_fit.json"), encoding="utf-8"))[0]
	fitters = {}
	for f in FITTED:
		blade = np.load(os.path.join(fit_dir, f"ref_{f}_lame.npy"))
		dark = np.load(os.path.join(fit_dir, f"ref_{f}_gant.npy"))
		fitters[f] = (rbf.Fitter(tris, os.environ["KNIFE_POINTS"], blade, dark, np.zeros_like(blade), res[str(f)].get("anneau_ref")), dark)
	k_seq = {f: bp.cf_matrix(seq["images"][str(f)]["cf"]) for f in FITTED}
	elev_ref = {f: elevation(k_seq[f], g)[0] for f in FITTED}
	targets = at.sleeve_targets(track)
	tk = sorted(targets)
	blade_pts = list(g.kp.blade) + [g.kp.tip]
	sub_blade = blade_pts[::4]

	def unpack(x):
		"""Cette méthode permet de lire les paramètres : poses du couteau aux images ajustées, nœuds du poignet."""
		knives = {f: bp.frame(Rotation.from_rotvec(x[6 * i : 6 * i + 3]).as_matrix(), x[6 * i + 3 : 6 * i + 6]) for i, f in enumerate(FITTED)}
		w = x[6 * len(FITTED) :].reshape(len(KNOTS), 4)
		return knives, w

	def knife_at(t, knives):
		"""Cette méthode permet de donner le couteau à l'instant t : poses ajustées, ailleurs la piste publiée corrigée."""
		corr = at.correction_schedule(track, rig, knives)
		pub = gv.played(rig, track, t)[0]
		r, dp = corr(t)
		return bp.frame(r @ pub[:3, :3], pub[:3, 3] + dp)

	def residuals(x):
		"""Cette méthode permet de calculer tous les écarts de l'ajustement conjoint."""
		knives, w = unpack(x)
		# courbes du poignet : nulles au repos (image 0), comme dans la piste construite (build)
		tk0 = (0.0,) + tuple(float(v) for v in KNOTS)
		pli = PchipInterpolator(tk0, np.r_[0.0, w[:, 0]])
		dev = PchipInterpolator(tk0, np.r_[0.0, w[:, 1]])
		oxc = PchipInterpolator(tk0, np.r_[0.0, w[:, 2]])
		ozc = PchipInterpolator(tk0, np.r_[0.0, w[:, 3]])
		out = []
		for f in FITTED:
			k = knives[f]
			fit_res = fitters[f][0].residuals(np.r_[Rotation.from_matrix(k[:3, :3]).as_rotvec(), k[:3, 3]])
			out.extend(fit_res * SIL_WEIGHT.get(track, {}).get(f, 1.0))
			lo = wrist_arm(k, grip, float(pli(f)), float(dev(f)), float(oxc(f)), float(ozc(f)))
			want = float(np.interp(f, tk, [targets[v] for v in tk])) + SLEEVE_OFFSET
			diff = (gv.arm_dir(lo) - want + 180) % 360 - 180
			out.append(diff / 10.0 * 3.0)  # manche : 10° d'écart pèsent comme 3 px de silhouette
			out.extend(occlusion(k, lo, sub_blade) / 10.0)
			el, eu = elevation(k, g)
			out.append(max(0.0, abs(el - elev_ref[f]) - ELEV_TOL) / 2.0)
			out.append(max(0.0, eu - EDGE_UP_MAX) * 300.0)
			m = g.measure(k, lo)
			out.append(max(0.0, m["lame_dans_bras_stud"] - 0.02) * 100.0)
			out.append(max(0.0, gv.in_arm(g, k, lo)["anneau_hors_du_bras_max_stud"] - 0.39) * 400.0)
		# coude et coupe hors du cadre, aux quarts d'image, du départ (plongée sous le bord bas comprise) à la sortie du champ
		corr = at.correction_schedule(track, rig, knives)
		for t in np.arange(0.25, KNOTS[-1] + 1e-9, 0.25):
			pub = gv.played(rig, track, t)[0]
			r, dp = corr(t)
			k = bp.frame(r @ pub[:3, :3], pub[:3, 3] + dp)
			lo = wrist_arm(k, grip, float(pli(t)), float(dev(t)), float(oxc(t)), float(ozc(t)))
			out.append(frame_penalty(lo) * 400.0)
			if abs(t - 1.0) < 1e-9 and 1.0 in targets:  # manche à l'image 1 (la main entre par le bas à gauche)
				out.append(((gv.arm_dir(lo) - targets[1.0] + 180) % 360 - 180) / 10.0 * 1.5)
		# régularité : variation de la rotation du couteau entre les images ajustées
		rv = [Rotation.from_matrix(knives[b][:3, :3] @ knives[a][:3, :3].T).as_rotvec() for a, b in zip(FITTED, FITTED[1:])]
		out.extend((rv[1] - rv[0]) * 2.0)
		# poignet : courbure des courbes (pas de saut)
		out.extend(np.diff(w[:, 0], 2) * 4.0)
		out.extend(np.diff(w[:, 1], 2) * 4.0)
		out.extend(np.diff(w[:, 2], 2) * 20.0)
		out.extend(np.diff(w[:, 3], 2) * 20.0)
		out.extend(w[:, 2:].ravel() * 2.0)  # le manche reste centré tant que rien ne demande de l'écarter
		return np.array(out)

	base = []
	for f in FITTED:
		base.extend([*Rotation.from_matrix(k_seq[f][:3, :3]).as_rotvec(), *k_seq[f][:3, 3]])
	lo_b = [-np.inf] * (6 * len(FITTED)) + [-PLI_MAX, -DEV_MAX, OX_RANGE[0], OZ_RANGE[0]] * len(KNOTS)
	hi_b = [np.inf] * (6 * len(FITTED)) + [PLI_MAX, DEV_MAX, OX_RANGE[1], OZ_RANGE[1]] * len(KNOTS)
	results = []
	import time

	t0 = time.time()
	residuals(np.array(base + [0.0, 0.0, 0.0, 0.0] * len(KNOTS)))
	print(f"une évaluation : {time.time() - t0:.3f} s", flush=True)
	starts = [(p0, d0, np.array(base + [math.radians(p0), math.radians(d0), 0.0, 0.0] * len(KNOTS))) for p0, d0 in STARTS]
	if init_json:  # reprise d'un ajustement précédent (poses et nœuds), un seul départ
		prev = json.load(open(init_json, encoding="utf-8"))
		xi = []
		for f in FITTED:
			m = bp.cf_matrix(prev["images"][str(f)]["cf"])
			xi.extend([*Rotation.from_matrix(m[:3, :3]).as_rotvec(), *m[:3, 3]])
		for t in KNOTS:
			a, b = prev["noeuds_poignet_deg"][str(t)][:2]
			o = prev.get("noeuds_decalage_stud", {}).get(str(t), [0.0, 0.0])
			xi.extend([math.radians(min(max(a, -44.9), 44.9)), math.radians(min(max(b, -24.9), 24.9)), *o])
		starts = [("reprise", "", np.array(xi))]
	for p0, d0, x0 in starts:
		if True:
			sol = least_squares(residuals, x0, bounds=(lo_b, hi_b), loss=LOSS, f_scale=2.0, max_nfev=80, x_scale="jac")
			results.append((float(sol.cost), p0, d0, sol.x))
			print(f"départ {p0} {d0} : coût {sol.cost:.2f}", flush=True)
	results.sort(key=lambda r: r[0])
	cost, p0, d0, x = results[0]
	knives, w = unpack(x)
	pli = PchipInterpolator(KNOTS, w[:, 0])
	dev = PchipInterpolator(KNOTS, w[:, 1])
	oxc = PchipInterpolator(KNOTS, w[:, 2])
	ozc = PchipInterpolator(KNOTS, w[:, 3])
	report = {"cout": round(cost, 3), "depart": [p0, d0], "noeuds_poignet_deg": {str(t): [round(math.degrees(r[0]), 1), round(math.degrees(r[1]), 1)] for t, r in zip(KNOTS, w)}, "noeuds_decalage_stud": {str(t): [round(float(r[2]), 4), round(float(r[3]), 4)] for t, r in zip(KNOTS, w)}, "images": {}}
	for f in FITTED:
		k = knives[f]
		lo = wrist_arm(k, grip, float(pli(f)), float(dev(f)), float(oxc(f)), float(ozc(f)))
		fit, dark = fitters[f]
		el, eu = elevation(k, g)
		want = float(np.interp(f, tk, [targets[v] for v in tk]))
		ks = k_seq[f]
		report["images"][str(f)] = {
			"cf": bp.cf_list(k),
			"contour_px": fit.contour_error(k, dark),
			"elevation_deg": el,
			"elevation_silhouette_deg": round(elev_ref[f], 1),
			"tranchant_vertical": eu,
			"manche_deg": round(gv.arm_dir(lo), 1),
			"manche_ref_deg": want,
			"lame_visible": round(visible_share(k, lo, blade_pts), 2),
			"coude_coupe_dans_cadre": round(frame_penalty(lo), 3),
			"anneau_px_ecart_silhouette": round(float(np.linalg.norm((bp.project(bp.point(k, g.kp.ring)) - bp.project(bp.point(ks, g.kp.ring))) * [1280, 720])), 1),
			"pointe_px_ecart_silhouette": round(float(np.linalg.norm((bp.project(bp.point(k, g.kp.tip)) - bp.project(bp.point(ks, g.kp.tip))) * [1280, 720])), 1),
			"lame_dans_bras": g.measure(k, lo)["lame_dans_bras_stud"],
			"anneau_hors_du_bras": gv.in_arm(g, k, lo)["anneau_hors_du_bras_max_stud"],
			"manche_dans_section": gv.in_arm(g, k, lo)["manche_dans_section"],
		}
	report["departs"] = [[round(c, 2), a, b] for c, a, b, _ in results]
	json.dump(report, open(os.path.join(out_dir, f"joint_{track}.json"), "w", encoding="utf-8"), indent=1, ensure_ascii=False)
	print(json.dumps({k: v for k, v in report.items() if k != "images"}, ensure_ascii=False))
	for f, v in report["images"].items():
		print(f, {k: v[k] for k in v if k != "cf"})


def build(track, joint_json, out_dir):
	"""Cette méthode permet de construire la piste depuis l'ajustement conjoint : couteau aux images ajustées, piste publiée
	corrigée ailleurs (correction éteinte hors champ), poignet en courbes continues (nul au repos, éteint hors champ),
	export au format de make_rbxm.luau, contrôles et tableau d'orientation (manche, lame visible)."""
	os.makedirs(out_dir, exist_ok=True)
	cfg = at.TRACKS[track]
	rig = ea.KnifeRig(os.path.join(HERE, "rig_knife.json"))
	g = gv.Grip(os.environ["KNIFE_POINTS"])
	grip, _ = gc_mod.grip_ec(rig)
	joint = json.load(open(joint_json, encoding="utf-8"))
	knives_fit = {int(f): bp.cf_matrix(v["cf"]) for f, v in joint["images"].items()}
	corr = at.correction_schedule(track, rig, knives_fit)
	kn = sorted((float(t), math.radians(v[0]), math.radians(v[1])) for t, v in joint["noeuds_poignet_deg"].items())
	wt = [0.0] + [t for t, _, _ in kn] + [float(cfg["fade_to"]), float(cfg["last"])]
	pli = PchipInterpolator(wt, [0.0] + [a for _, a, _ in kn] + [0.0, 0.0])
	dev = PchipInterpolator(wt, [0.0] + [b for _, _, b in kn] + [0.0, 0.0])
	offs = sorted((float(t), o[0], o[1]) for t, o in joint.get("noeuds_decalage_stud", {}).items())
	oxc = PchipInterpolator(wt, [0.0] + [o[1] for o in offs] + [0.0, 0.0]) if offs else (lambda t: 0.0)
	ozc = PchipInterpolator(wt, [0.0] + [o[2] for o in offs] + [0.0, 0.0]) if offs else (lambda t: 0.0)
	# clés aux demi-images pendant le coup : sans elles, Roblox interpole les articulations en ligne droite et l'angle de
	# la manche oscillait de 4 à 10° entre deux images
	half = {float(v) + 0.5 for v in range(KNOTS[0], KNOTS[-1])}
	keys = sorted(set(float(v) for v in range(cfg["last"] + 1)) | set(cfg["extra"]) | half)
	frames = []
	for t in keys:
		pub = gv.played(rig, track, t)[0]
		r, dp = corr(t)
		k = bp.frame(r @ pub[:3, :3], pub[:3, 3] + dp)
		lo = wrist_arm(k, grip, float(pli(t)), float(dev(t)), float(oxc(t)), float(ozc(t)))
		tf = rig.transforms(rig.placed(k, lo))
		frames.append({"t": round(t / at.FPS, 6), "poses": {p: bp.cf_list(m) for p, m in tf.items()}})
	anim = {"name": track, "loop": False, "frames": frames, "markers": [{"name": n, "t": tt} for n, tt in ea.MARKERS[track]], "parents": ea.PARENTS}
	json.dump(anim, open(os.path.join(out_dir, f"anim_{track}.json"), "w", encoding="utf-8"))
	print(track, len(frames), "clés, durée", frames[-1]["t"], "s, marqueurs", anim["markers"])
	at.check(track, rig, g, anim, knives_fit, out_dir)
	# manche, lame visible, coude / coupe, vitesse du bras (images et quarts), publiée / nouvelle
	pub = json.load(open(os.path.join(HERE, "retarget", "source", f"anim_{track}.json"), encoding="utf-8"))
	targets = at.sleeve_targets(track)
	blade_pts = list(g.kp.blade) + [g.kp.tip]
	rows, prev = [], None
	for q in np.arange(0, cfg["last"] + 1e-9, 0.25):
		new = at.played_anim(rig, anim, q)
		old = at.played_anim(rig, pub, q)
		lo = new["RightLowerArm"]
		sp = None if prev is None else round(math.degrees(Rotation.from_matrix(lo[:3, :3] @ prev[:3, :3].T).magnitude()), 1)
		prev = lo
		rows.append({
			"image": float(q),
			"manche": round(gv.arm_dir(lo), 1),
			"manche_publie": round(gv.arm_dir(old["RightLowerArm"]), 1),
			"manche_ref": targets.get(float(q)),
			"lame_visible": round(visible_share(new["Handle"], lo, blade_pts), 2),
			"lame_visible_publie": round(visible_share(old["Handle"], old["RightLowerArm"], blade_pts), 2),
			"coude_coupe_cadre": round(frame_penalty(lo), 3),
			"coude_coupe_cadre_publie": round(frame_penalty(old["RightLowerArm"]), 3),
			"bras_deg_par_quart": sp,
		})
	json.dump(rows, open(os.path.join(out_dir, f"bras_{track}.json"), "w", encoding="utf-8"), indent=1)
	worst = max(r["coude_coupe_cadre"] for r in rows)
	print("   coude / coupe dans le cadre (max, quarts) :", worst, [r["image"] for r in rows if r["coude_coupe_cadre"] > 0])
	print("   bras, vitesse max par quart :", max(r["bras_deg_par_quart"] or 0 for r in rows))
	ret = [r for r in rows if r["image"] >= cfg["fade_to"]]
	sp = [r["bras_deg_par_quart"] for r in ret]
	rises = [ret[i]["image"] for i in range(1, len(sp)) if sp[i] > sp[i - 1] + 1.0 and ret[i]["image"] > cfg["fade_to"] + 4]
	print("   retour : vitesse du bras qui remonte (> +1°/quart) aux images :", rises)
	md = os.path.join(out_dir, f"orientation_{track}.md")
	lines = ["", "| image | manche réf. / publié / nouveau | lame visible publié / nouveau | coude ou coupe dans le cadre publié / nouveau |", "|---|---|---|---|"]
	for r in rows:
		if abs(r["image"] - round(r["image"])) < 1e-9 and r["image"] <= 8:
			ref = f"{r['manche_ref']:.0f}°" if r["manche_ref"] is not None else "—"
			lines.append(f"| {int(r['image'])} | {ref} / {r['manche_publie']:.0f}° / {r['manche']:.0f}° | {r['lame_visible_publie']:.2f} / {r['lame_visible']:.2f} | {r['coude_coupe_cadre_publie']:.2f} / {r['coude_coupe_cadre']:.2f} |")
	open(md, "a", encoding="utf-8").write("\n".join(lines) + "\n")


if __name__ == "__main__":
	if sys.argv[1] == "fit":
		fit(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5], sys.argv[6] if len(sys.argv) > 6 else None)
	elif sys.argv[1] == "build":
		build(sys.argv[2], sys.argv[3], sys.argv[4])
