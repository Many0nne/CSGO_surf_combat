# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow", "imageio-ffmpeg", "matplotlib"]
# ///
"""Redescente du Stab du Karambit (#695, après S3) : post-traitement de la piste publiée en S3.

Entrée : la piste publiée en S3, lue dans git (`git show 45b556af:assets/karambit_viewmodel/export/anim_Stab.json`),
jamais `export/anim_Stab.json`, qui est la sortie de ce script.
Sortie : `export/anim_Stab.json` (format make_rbxm), ou le chemin donné.

  uv run assets/karambit_viewmodel/stab_descente.py build <variante> [<sortie.json>]
  uv run assets/karambit_viewmodel/stab_descente.py check [<piste.json>]
  (RIG et KNIFE_POINTS en variables d'environnement, comme export_anims.py)

Ce qui change par rapport à la S3 (aller 0 → 18 inchangé) : la redescente reste construite côté bras.
- De 18 à ~22, la main descend sans que l'avant-bras tourne : le couteau garde son orientation à l'écran (anneau en
  haut, croissant à gauche), comme la réf. La S3 tournait dès 18 (manche penché de 40° vers la droite à 21, puis
  rabattu de 120° vers la gauche en une image et demie, 23 → 24,5).
- Puis l'avant-bras tourne d'un seul tenant (Slerp, quintique) vers le repos, corrigé par une cloche et un S nuls aux
  bouts, réglés pour que le manche ne tourne que vers la gauche à l'écran, que la face de la lame ne se rouvre pas, que
  les rotations restantes et le grand axe visible du bras ne reviennent jamais en arrière, la pointe pas trop bas.
- Le bout du bras suit une courbe qui descend puis part à gauche, au rythme du poing de la réf. (part du trajet par
  image), repos à 29 comme la réf. (S3 : 28) ; le couteau suit par sa relation au bras (interpolée sur la descente).
Variantes A / B / C : fin de la rotation à 28 / 28,5 / 29 (départ à 21).
Mesures, vidéos et choix : worktrees/.briefs/karambit-695-stab-descente.
"""

import importlib.util
import json
import math
import os
import subprocess
import sys

import numpy as np
from scipy.interpolate import CubicHermiteSpline, PchipInterpolator
from scipy.spatial.transform import Rotation, Slerp

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
BASE_REV = "45b556af"  # S3 : Stab publiée (id 81964246531967)
BASE_PATH = "assets/karambit_viewmodel/export/anim_Stab.json"
OUT_DEFAULT = os.path.join(HERE, "export", "anim_Stab.json")
H = 0.25  # quart d'image
FPS = 30.0
T0 = 18.0  # départ de la redescente (aller de la S3 gardé jusque-là)
LAST = 36.0  # fin de la piste (1,200 s)


def _load(name):
	"""Cette méthode permet de charger un module voisin sans paquet Python."""
	spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + ".py"))
	mod = importlib.util.module_from_spec(spec)
	spec.loader.exec_module(mod)
	return mod


ae = _load("attack_exit")
gv, bp, pf, at, gc_mod, jf, af = ae.gv, ae.bp, ae.pf, ae.at, ae.gc_mod, ae.jf, ae.af
RIG = ae.ea.KnifeRig(os.path.join(HERE, "rig_knife.json"))
G = gv.Grip(os.environ["KNIFE_POINTS"])
KP = G.kp


def base_track():
	"""Cette méthode permet de lire la piste Stab publiée en S3 dans git (base fixe du post-traitement)."""
	out = subprocess.run(["git", "show", f"{BASE_REV}:{BASE_PATH}"], cwd=ROOT, capture_output=True, check=True)
	return json.loads(out.stdout.decode("utf-8"))


PUB = base_track()


def played(t):
	"""Cette méthode permet de donner (couteau, avant-bras) de la piste S3 telle que Roblox la joue à l'image t."""
	p = at.played_anim(RIG, PUB, t)
	return p["Handle"], p["RightLowerArm"]


# Réf. (images 18 → 29, relevées à la main, cf. mesures.md de l'étape 1) : part du trajet du poing (sommet de
# l'anneau) parcourue par image ; la main est immobile à 29.
REF_POS = {18: 0.0, 19: 0.106, 20: 0.212, 21: 0.324, 22: 0.452, 23: 0.591, 24: 0.712, 25: 0.811, 26: 0.889, 27: 0.946, 28: 0.982, 29: 1.0}
REST = 29.0  # main au repos (réf.)

# Variantes : fenêtre de la rotation de l'avant-bras (départ, fin), en images.
VARIANTS = {"A": (21.0, 28.0), "B": (21.0, 28.5), "C": (21.0, 29.0)}


def smooth_step(s):
	"""Cette méthode permet de donner un profil 0 → 1 à vitesse et accélération nulles aux bouts (quintique)."""
	s = min(max(s, 0.0), 1.0)
	return s**3 * (10 - 15 * s + 6 * s * s)


def clock(keys, t_end, v0):
	"""Cette méthode permet de donner une avance 0 → 1 au fil des images, qui passe par les clés de la réf. recalées sur
	[T0, t_end], part à la vitesse v0 (part / image) et arrive à vitesse nulle (spline d'Hermite, pentes de la réf.)."""
	ks = sorted(keys)
	src_end = ks[-1]
	xs = np.array([T0 + (k - T0) * (t_end - T0) / (src_end - T0) for k in ks])
	ys = np.array([keys[k] for k in ks])
	d = PchipInterpolator(xs, ys).derivative()(xs)
	d[0], d[-1] = v0, 0.0
	f = CubicHermiteSpline(xs, ys, d)
	return lambda t: 0.0 if t <= T0 else (1.0 if t >= t_end else float(np.clip(f(t), 0.0, 1.0)))


def wrap(a):
	"""Cette méthode permet de ramener un angle (degrés) dans ]-180, 180]."""
	return (a + 180.0) % 360.0 - 180.0


def screen_measures(k):
	"""Cette méthode permet de mesurer l'orientation du couteau à l'écran : angle du manche (garde → anneau, degrés,
	0 = droite, 90 = bas), inclinaison du manche vers la caméra (degrés) et face signée (normale du plat vers la caméra)."""
	g, r = bp.point(k, G.guard), bp.point(k, KP.ring)
	d = gv.px(r) - gv.px(g)
	v = bp.unit(r - g)
	inc = math.degrees(math.asin(float(np.clip(-v @ bp.unit((g + r) / 2), -1, 1))))
	root, tip = bp.point(k, G.blade_root), bp.point(k, KP.tip)
	face = float((k[:3, :3] @ KP.axis) @ -bp.unit((root + tip) / 2))
	return math.degrees(math.atan2(d[1], d[0])), inc, face


class Descente:
	"""Cette classe permet de construire la redescente : avant-bras tenu en orientation puis tourné d'un seul tenant vers
	le repos (Slerp corrigé), bout sur une courbe au rythme du poing de la réf., couteau porté par sa relation au bras."""

	def __init__(self, roll):
		"""Cette méthode permet de relever les poses aux bouts, de préparer les horloges et de régler la correction."""
		self.k0, self.lo0 = played(T0)
		self.kR, self.loR = played(LAST)
		# rotation de l'avant-bras 18 → repos (par le plus court : l'autre sens le fait passer à la verticale)
		self.rot_v = Rotation.from_matrix(self.lo0[:3, :3].T @ self.loR[:3, :3]).as_rotvec()
		# relation couteau / bras (repère du bras), aux deux bouts
		rel0 = np.linalg.inv(self.lo0) @ self.k0
		relR = np.linalg.inv(self.loR) @ self.kR
		self.rel_rot = Slerp([0, 1], Rotation.from_matrix(np.stack([rel0[:3, :3], relR[:3, :3]])))
		self.rel_p = (rel0[:3, 3], relR[:3, 3])
		# bout du bras : courbe qui descend puis part à gauche (Bézier cubique, départ dans le sens de l'aller)
		self.p0, self.p1 = pf.fist_end(self.lo0), pf.fist_end(self.loR)
		v0 = (self.p0 - pf.fist_end(played(T0 - H)[1])) / H  # stud / image
		L = float(np.linalg.norm(self.p1 - self.p0))
		self.c1 = self.p0 + bp.unit(v0) * L * 0.45
		self.c2 = self.p1 + (self.p0 - self.p1) * np.array([0.35, 0.0, 0.0])
		self.ss = np.linspace(0, 1, 401)
		pts = np.array([self.bez(s) for s in self.ss])
		self.arc = np.r_[0.0, np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))]
		self.pos_clock = clock(REF_POS, REST, float(np.linalg.norm(v0)) / self.arc[-1])
		a, b = roll
		self.roll = roll
		self.rot_clock = lambda t: smooth_step((t - a) / (b - a))
		self.rest = max(REST, b)
		self.bv = np.zeros(6)
		self._fit_bump()

	def bez(self, s):
		"""Cette méthode permet de donner le point de la courbe du bout du bras au paramètre s."""
		u = 1 - s
		return u**3 * self.p0 + 3 * u * u * s * self.c1 + 3 * u * s * s * self.c2 + s**3 * self.p1

	def end_at(self, f):
		"""Cette méthode permet de donner le bout du bras à la part f du trajet (longueur parcourue)."""
		return self.bez(float(np.interp(f * self.arc[-1], self.arc, self.ss)))

	def bump(self, s, v=None):
		"""Cette méthode permet de donner la correction de rotation (vecteur rotation, repère caméra) à l'avance s du Slerp :
		une cloche et un S, nuls aux deux bouts."""
		v = self.bv if v is None else v
		return v[:3] * 4 * s * (1 - s) + v[3:] * 10.4 * s * (1 - s) * (1 - 2 * s)

	def _fit_bump(self):
		"""Cette méthode permet de régler la cloche et le S pour que, sur la rotation, l'angle du manche à l'écran ne tourne
		que vers la gauche, la face de la lame ne se rouvre pas, les rotations restantes du couteau et du bras et le grand
		axe visible du bras ne reviennent jamais en arrière, la pointe ne descende pas sous 0,85, coude et coupe hors du
		cadre."""
		from scipy.optimize import least_squares

		a, b = self.roll
		ts = np.arange(a, b + 1e-9, 0.25)

		def res(v):
			"""Cette méthode permet de mesurer les retours en arrière et les seuils pour des réglages v."""
			self.bv = v
			out, prev = [], None
			for t in ts:
				k, lo = self(float(t))
				ang, _, face = screen_measures(k)
				rk = math.degrees(Rotation.from_matrix(self.kR[:3, :3] @ k[:3, :3].T).magnitude())
				rb = math.degrees(Rotation.from_matrix(self.loR[:3, :3] @ lo[:3, :3].T).magnitude())
				axv = ae.mask_axis(ae.arm_mask(lo))[0] or 0.0
				tip = ae.screen(bp.point(k, KP.tip))
				out.append(jf.frame_penalty(lo) * 400.0)
				out.append(max(0.0, tip[1] - 0.85) * 100.0)
				if prev is not None:
					pa, pface, prk, prb, pax = prev
					out.append(max(0.0, wrap(ang - pa)) * 1.0)
					out.append(max(0.0, face - pface) * 40.0)
					out.append(max(0.0, rk - prk) / 2.0)
					out.append(max(0.0, rb - prb) / 2.0)
					out.append(max(0.0, axv - pax) / 2.0)
				prev = (ang, face, rk, rb, axv)
			return np.r_[np.array(out), v * 2.0]

		c0 = float(np.sum(res(np.zeros(6)) ** 2) / 2)
		sol = least_squares(res, np.zeros(6), diff_step=1e-2, max_nfev=200)
		self.bv = sol.x
		print("correction : coût", round(c0, 2), "->", round(float(sol.cost), 2), "réglages", np.round(sol.x, 3))

	def __call__(self, t):
		"""Cette méthode permet de donner (couteau, avant-bras) à l'instant t (images)."""
		if t <= T0:
			return played(t)
		if t >= self.rest:
			return self.kR, self.loR
		s_rot, s_pos = self.rot_clock(t), self.pos_clock(t)
		R = Rotation.from_rotvec(self.bump(s_rot)).as_matrix() @ self.lo0[:3, :3] @ Rotation.from_rotvec(self.rot_v * s_rot).as_matrix()
		lo = bp.frame(R, self.end_at(s_pos) + R[:, 1] * pf.LOWER_PIECE / 2)
		rel = bp.frame(self.rel_rot([s_pos]).as_matrix()[0], self.rel_p[0] * (1 - s_pos) + self.rel_p[1] * s_pos)
		return lo @ rel, lo


def write(pose, path, rest):
	"""Cette méthode permet d'écrire la piste (format make_rbxm) : clés de la S3 jusqu'à 18, quarts d'image sur la
	redescente, images entières ensuite, marqueurs de la S3."""
	keys = sorted({round(f["t"] * FPS, 4) for f in PUB["frames"] if f["t"] * FPS <= T0} | {round(T0 + H * i, 2) for i in range(int((math.ceil(rest) - T0) / H) + 1)} | {float(i) for i in range(int(math.ceil(rest)), int(LAST) + 1)})
	frames = []
	for t in keys:
		k, lo = pose(t)
		tf = RIG.transforms(RIG.placed(k, lo))
		frames.append({"t": round(t / FPS, 6), "poses": {p: bp.cf_list(m) for p, m in tf.items()}})
	anim = {"name": "Stab", "loop": False, "frames": frames, "markers": PUB["markers"], "parents": PUB["parents"]}
	with open(path, "w", encoding="utf-8") as fh:
		json.dump(anim, fh)
	print(path, len(frames), "clés", f"{frames[-1]['t']:.3f} s")


def check(path):
	"""Cette méthode permet de contrôler une piste : durée, marqueurs, temps croissants, bouts sur la pose de l'Idle,
	seuils de la prise sur tous les quarts d'image, vitesses du couteau et plus grand saut d'un quart d'image au suivant."""
	anim = json.load(open(path, encoding="utf-8"))
	idle = json.load(open(os.path.join(HERE, "export", "anim_Idle.json"), encoding="utf-8"))
	end = anim["frames"][-1]["t"] * FPS
	ts = [f["t"] for f in anim["frames"]]
	pi = at.played_anim(RIG, idle, 0.0)
	d0 = max(float(np.abs(at.played_anim(RIG, anim, 0.0)[p] - pi[p]).max()) for p in ("Handle", "RightLowerArm"))
	d1 = max(float(np.abs(at.played_anim(RIG, anim, end)[p] - pi[p]).max()) for p in ("Handle", "RightLowerArm"))
	print(f"durée {end / FPS:.3f} s ({end:g} images), marqueurs {anim['markers']}, temps croissants {all(a < b for a, b in zip(ts, ts[1:]))}")
	print(f"début / fin − Idle : {d0:.1e} / {d1:.1e} stud")
	worst = {"axe_min": 9.0, "anneau": 0.0, "lame": 0.0, "coude_coupe": 0.0}
	prev, w_prev, jmax, wmax = None, None, {"aller": 0.0, "redescente": 0.0}, {"aller": 0.0, "redescente": 0.0}
	for t in np.arange(0.0, end + 1e-9, H):
		p = at.played_anim(RIG, anim, float(t))
		k, lo = p["Handle"], p["RightLowerArm"]
		fm = at.frame_measures(G, k, lo)
		worst["axe_min"] = min(worst["axe_min"], fm["axe_dans_bras"])
		worst["anneau"] = max(worst["anneau"], fm["anneau_hors"])
		worst["lame"] = max(worst["lame"], fm["lame_dans_bras"])
		worst["coude_coupe"] = max(worst["coude_coupe"], jf.frame_penalty(lo))
		if prev is not None:
			w = math.degrees(Rotation.from_matrix(k[:3, :3] @ prev[:3, :3].T).magnitude())
			span = "aller" if t <= T0 else "redescente"
			wmax[span] = max(wmax[span], w)
			if w_prev is not None:
				jmax[span] = max(jmax[span], abs(w - w_prev))
			w_prev = w
		prev = k
	print(f"axe dans le bras ≥ {worst['axe_min']:.2f} (seuil 0,5), anneau hors ≤ {worst['anneau']:.3f} (0,40), lame dans le bras ≤ {worst['lame']:.3f} (0,02), coude / coupe dans le cadre ≤ {worst['coude_coupe']:.3f} (0)")
	for s in ("aller", "redescente"):
		print(f"  {s} : couteau max {wmax[s]:.1f} °/q, plus grand saut {jmax[s]:.2f} °/q")


if __name__ == "__main__":
	cmd = sys.argv[1] if len(sys.argv) > 1 else "build"
	if cmd == "build":
		name = sys.argv[2] if len(sys.argv) > 2 else "A"
		target = sys.argv[3] if len(sys.argv) > 3 else OUT_DEFAULT
		d = Descente(VARIANTS[name])
		write(d, target, d.rest)
		check(target)
	elif cmd == "check":
		check(sys.argv[2] if len(sys.argv) > 2 else OUT_DEFAULT)
	else:
		raise SystemExit(__doc__)
