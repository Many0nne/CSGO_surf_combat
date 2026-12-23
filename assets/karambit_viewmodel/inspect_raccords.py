# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow", "imageio-ffmpeg", "matplotlib"]
# ///
"""Raccords de l'Inspect du Karambit (#695, après S3) : post-traitement de la piste publiée en S3.

Entrée : la piste publiée en S3, lue dans git (`git show 45b556af:assets/karambit_viewmodel/export/anim_Inspect.json`),
jamais `retarget/source/anim_Inspect.json`, qui est la sortie de ce script.
Sortie : `retarget/source/anim_Inspect.json` (format make_rbxm, ancienne Idle), ou le chemin donné ; la piste en jeu
`export/anim_Inspect.json` s'obtient ensuite par `retarget/retarget.py` (#849).

  uv run assets/karambit_viewmodel/inspect_raccords.py build [<sortie.json>]
  uv run assets/karambit_viewmodel/inspect_raccords.py check [<piste.json>]
  (RIG et KNIFE_POINTS en variables d'environnement, comme export_anims.py)

Ce qui change par rapport à la piste S3 :
- R1 (18 → 24) : la fin du tour 1 rejoint la montée par un raccord de Bézier sur SO(3) et sur la place de l'anneau, qui
  reprend orientation et vitesse aux deux bouts (la S3 faisait 57°/quart d'image à 20).
- Lame présentée → tranche (204 → 213) : le couteau tourne jusqu'à être vu par la tranche (plan qui contient la visée)
  et s'y arrête, aux angles à l'écran de la réf. ; la S3 tournait d'un quart de tour de plus en une demi-image (207,5),
  lame montrée par l'autre face, « téléportation ».
- Tour autour de l'index (213 → 221) : dans le plan du couteau (pointe vers le bas → loin de la caméra → vers le
  haut, par la tranche à 217-218 comme la réf.), puis croissant face droite à 220, raccord à la S3 recalée (R2-B).
- Retour au repos (R2-C) : avant-bras et couteau sur un même profil quintique, au rythme du poing de la réf. (trajet
  parcouru image par image), repos atteint à 238 comme la réf. au lieu de 230 ; piste allongée à 240 images (8 s).
Mesures, vidéos et choix : worktrees/.briefs/karambit-695-inspect-raccords*, karambit-695-inspect-r2-tranche.
"""

import importlib.util
import json
import math
import os
import subprocess
import sys

import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.optimize import least_squares
from scipy.spatial.transform import Rotation, Slerp

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
BASE_REV = "45b556af"  # S3 : cinq pistes publiées (anim_Inspect id 100773559819296)
BASE_PATH = "assets/karambit_viewmodel/export/anim_Inspect.json"
OUT_DEFAULT = os.path.join(HERE, "retarget", "source", "anim_Inspect.json")
H = 0.25  # quart d'image
FPS = 30.0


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
MID = (G.blade_root + KP.tip) / 2


def base_track():
	"""Cette méthode permet de lire la piste Inspect publiée en S3 dans git (base fixe du post-traitement)."""
	out = subprocess.run(["git", "show", f"{BASE_REV}:{BASE_PATH}"], cwd=ROOT, capture_output=True, check=True)
	return json.loads(out.stdout.decode("utf-8"))


PUB = base_track()


def played(t):
	"""Cette méthode permet de donner (couteau, avant-bras) de la piste S3 telle que Roblox la joue à l'image t."""
	p = at.played_anim(RIG, PUB, t)
	return p["Handle"], p["RightLowerArm"]


# ── Outils de rotation ───────────────────────────────────────────────────────


def slerp(a, b, w):
	"""Cette méthode permet d'interpoler deux rotations (matrices 3×3) par le plus court chemin."""
	return Slerp([0.0, 1.0], Rotation.from_matrix(np.stack([a, b])))([w]).as_matrix()[0]


def ring_of(k):
	"""Cette méthode permet de donner l'anneau du couteau dans le repère caméra."""
	return bp.point(k, KP.ring)


def place(R, ring):
	"""Cette méthode permet de poser le couteau d'orientation R avec son anneau en `ring`."""
	m = bp.frame(R, np.zeros(3))
	m[:3, 3] = ring - R @ KP.ring
	return m


def smooth_step(s):
	"""Cette méthode permet de donner un profil 0 → 1 à vitesse et accélération nulles aux bouts (quintique)."""
	s = min(max(s, 0.0), 1.0)
	return s**3 * (10 - 15 * s + 6 * s * s)


def quintic(s):
	"""Cette méthode permet de donner les bases d'Hermite quintiques (position et vitesse aux bouts, accélérations
	nulles) à s ∈ [0, 1] : (h0, h1, g0, g1) pour p0, p1, v0, v1."""
	s2, s3, s4, s5 = s * s, s**3, s**4, s**5
	h0 = 1 - 10 * s3 + 15 * s4 - 6 * s5
	h1 = 10 * s3 - 15 * s4 + 6 * s5
	g0 = s - 6 * s3 + 8 * s4 - 3 * s5
	g1 = -4 * s3 + 7 * s4 - 3 * s5
	return h0, h1, g0, g1


def log_rel(a, b):
	"""Cette méthode permet de donner le vecteur rotation de a vers b (repère de a)."""
	return Rotation.from_matrix(a[:3, :3].T @ b[:3, :3]).as_rotvec()


def roll_about_blade(k, ang):
	"""Cette méthode permet de rouler le couteau de `ang` radians autour de son axe anneau → pointe (anneau fixe)."""
	r0, tp = ring_of(k), bp.point(k, KP.tip)
	v = bp.unit(tp - r0)
	rot = Rotation.from_rotvec(v * ang).as_matrix()
	out = k.copy()
	out[:3, :3] = rot @ k[:3, :3]
	out[:3, 3] = r0 + rot @ (k[:3, 3] - r0)
	return out


def measures(k):
	"""Cette méthode permet de donner (angle anneau → pointe à l'écran, inclinaison de la pointe vers la caméra, face
	signée : + = face montrée par la lame présentée à 205, 0 = tranche)."""
	r, t = ring_of(k), bp.point(k, KP.tip)
	d = gv.px(t) - gv.px(r)
	ang = math.degrees(math.atan2(d[1], d[0]))
	v = bp.unit(t - r)
	ray = bp.unit((r + t) / 2)
	inc = math.degrees(math.asin(float(np.clip(-v @ ray, -1, 1))))
	n = k[:3, :3] @ KP.axis
	face = float(n @ -bp.unit(bp.point(k, MID)))
	return ang, inc, face


def wrap(a):
	"""Cette méthode permet de ramener un angle (degrés) dans ]-180, 180]."""
	return (a + 180.0) % 360.0 - 180.0


def solve(R0, ring, ang, inc, face):
	"""Cette méthode permet de trouver l'orientation la plus proche de R0 dont la pose (anneau en `ring`) a l'angle à
	l'écran, l'inclinaison et la face voulus, lorsqu'on construit le couteau depuis les cibles de la réf."""

	def res(x):
		"""Cette méthode permet de mesurer l'écart aux cibles (et un léger rappel vers R0)."""
		R = Rotation.from_rotvec(x).as_matrix() @ R0
		a, i, f = measures(place(R, ring))
		return np.r_[wrap(a - ang) / 2.0, (i - inc) / 4.0, (f - face) * 20.0, x * 0.05]

	x = least_squares(res, np.zeros(3), x_scale=0.2).x
	return Rotation.from_rotvec(x).as_matrix() @ R0


def roll_signed(k, target, prev):
	"""Cette méthode permet de trouver le roulis autour de la lame (anneau fixe, radians) qui amène la face SIGNÉE à
	`target`, le plus proche de `prev` (suivi continu) ; garde `prev` si aucun n'y arrive à moins de 25°. Sur la face
	non signée (|cos|), deux racines symétriques existent et le suivi peut passer à l'autre face sans le dire."""
	grid = np.radians(np.linspace(-90, 90, 721))
	vals = np.array([measures(roll_about_blade(k, g))[2] - target for g in grid])
	roots = [grid[i] - vals[i] * (grid[i + 1] - grid[i]) / (vals[i + 1] - vals[i]) for i in range(len(grid) - 1) if vals[i] * vals[i + 1] <= 0 and vals[i] != vals[i + 1]]
	roots = [r for r in roots if abs(r - prev) < math.radians(25)]
	return min(roots, key=lambda r: abs(r - prev)) if roots else prev


# ── Raccords de Bézier (R1, et ceux de R2-B) ──────────────────────────────────


class Bridge:
	"""Cette classe permet de raccorder un couteau donné par une fonction t → matrice entre a et b : Bézier cubique sur
	SO(3) (de Casteljau par Slerp) et sur la place de l'anneau, vitesses reprises aux deux bouts (pas de saut de vitesse)."""

	def __init__(self, knife_at, a, b):
		"""Cette méthode permet de relever poses et vitesses aux bouts."""
		self.a, self.b, T = a, b, b - a
		ka, kb = knife_at(a), knife_at(b)
		ka0, kb1 = knife_at(a - H), knife_at(b + H)
		wa = Rotation.from_matrix(ka0[:3, :3].T @ ka[:3, :3]).as_rotvec() / H
		wb = Rotation.from_matrix(kb[:3, :3].T @ kb1[:3, :3]).as_rotvec() / H
		self.R = [ka[:3, :3], ka[:3, :3] @ Rotation.from_rotvec(wa * T / 3).as_matrix(), kb[:3, :3] @ Rotation.from_rotvec(-wb * T / 3).as_matrix(), kb[:3, :3]]
		pa, pb = ring_of(ka), ring_of(kb)
		la = (pa - ring_of(ka0)) / H
		lb = (ring_of(kb1) - pb) / H
		self.P = [pa, pa + la * T / 3, pb - lb * T / 3, pb]

	def __call__(self, t):
		"""Cette méthode permet de donner le couteau raccordé à l'instant t (a ≤ t ≤ b)."""
		s = min(max((t - self.a) / (self.b - self.a), 0.0), 1.0)
		r = list(self.R)
		while len(r) > 1:
			r = [slerp(r[i], r[i + 1], s) for i in range(len(r) - 1)]
		p = list(self.P)
		while len(p) > 1:
			p = [p[i] * (1 - s) + p[i + 1] * s for i in range(len(p) - 1)]
		m = bp.frame(r[0], np.zeros(3))
		m[:3, 3] = p[0] - r[0] @ KP.ring
		return m


def warp_tour2():
	"""Cette méthode permet de donner le recalage du calendrier du tour 2 de la S3 sur la réf. (t joué → t de la S3) :
	la bascule vers le haut (212 → 216) jouée plus vite, le couteau dressé (216 → 219) tenu plus longtemps."""
	f = PchipInterpolator([209.0, 210.0, 211.0, 216.0, 219.0, 221.0, 222.0, 223.0], [209.0, 210.0, 211.0, 217.0, 219.3, 221.0, 222.0, 223.0])
	return lambda t: float(f(t)) if 209.0 <= t <= 223.0 else t


def r2b():
	"""Cette méthode permet de donner la pose R2-B (S3 au calendrier du tour recalé, lâcher 205 → 210,5 et rattrapage
	221,5 → 224,5 raccordés) : base du tour et du retour."""
	tw = warp_tour2()
	src = lambda t: played(tw(t))  # noqa: E731
	kn = lambda t: src(t)[0]  # noqa: E731
	bridges = [Bridge(kn, 205.0, 210.5), Bridge(kn, 221.5, 224.5)]

	def pose(t):
		"""Cette méthode permet de donner (couteau, avant-bras) de R2-B à l'instant t."""
		k, lo = src(t)
		for b in bridges:
			if b.a <= t <= b.b:
				k = b(t)
		return k, lo

	return pose


# ── Lame présentée → tranche → tour (T-A, validée le 13/12) ──────────────────

# Cibles (réf. ajustée par ref_blade_fit, conjointe sur 205-212) : angle anneau → pointe à l'écran (°), face signée,
# inclinaison de la pointe vers la caméra (°). 204-207 : tenue A gardée. Pointe un peu vers l'arrière (-24°) : à 0°,
# la lame pendante entre dans l'avant-bras (qui vient de la caméra).
ROT_KEYS = {
	"ang": [(204.0, None), (206.0, 126.0), (207.0, 126.5), (208.0, 120.0), (209.0, 106.0), (210.0, 95.0), (211.0, 87.0), (212.0, 81.0), (212.75, 79.0)],
	"face": [(204.0, None), (206.0, 0.95), (207.0, 0.88), (208.0, 0.70), (209.0, 0.45), (210.0, 0.22), (211.0, 0.11), (212.0, 0.08), (212.75, 0.06)],
	"inc": [(204.0, None), (206.0, 0.0), (207.0, -2.0), (208.0, -12.0), (209.0, -24.0), (210.0, -24.0), (211.0, -24.0), (212.0, -24.0), (212.75, -24.0)],
}
# tour : angle dans le plan du couteau (°, 0 = pointe vers le bas à S0, + = pointe qui s'éloigne de la caméra)
SPIN_KEYS = [(212.5, 0.0), (212.75, 0.0), (214.0, 15.0), (215.25, 60.0), (217.0, 125.0), (218.0, 162.0), (219.0, 185.0)]
# angle à l'écran de la réf. pendant la sortie vers le haut (217 / 218 / 219), obtenu en tournant le plan autour de la visée
SCREEN_KEYS = [(217.0, -104.0), (218.0, -113.0), (219.0, -125.0)]


def curve(keys, first):
	"""Cette méthode permet de faire une courbe PCHIP depuis des clés (t, valeur), la valeur `None` remplacée par
	`first` (valeur de la base)."""
	return PchipInterpolator([t for t, _ in keys], [first if v is None else v for _, v in keys])


class Tranche:
	"""Cette classe permet de donner (couteau, avant-bras) de T-A : base R2-B hors fenêtre ; de A0 à S0 le couteau suit
	les cibles (rotation jusqu'à la tranche, tenue) avec l'anneau de la base ; de S0 à 219 il tourne autour de la normale
	de son plan (l'index), son plan tourné autour de la visée vers l'angle de la réf. et ramené à la tranche ; de S1 à J
	il rejoint la base par un raccord de Bézier. Avant-bras : celui de R2-B."""

	def __init__(self, a0=204.0, s0=212.75, s1=218.5, j=221.25):
		"""Cette méthode permet de précalculer les orientations au pas de 0,05 image."""
		self.a0, self.s0, self.s1, self.j = a0, s0, s1, j
		self.base = r2b()
		ka0 = self.base(a0)[0]
		a_b, i_b, f_b = measures(ka0)
		ca, cf, ci = curve(ROT_KEYS["ang"], a_b), curve(ROT_KEYS["face"], f_b), curve(ROT_KEYS["inc"], i_b)
		self.ts = np.round(np.arange(a0, 219.0 + 1e-9, 0.05), 3)
		Rs, R_prev = {}, ka0[:3, :3]
		for t in self.ts:
			if t > s0:
				break
			R_prev = Rs[t] = solve(R_prev, ring_of(self.base(float(t))[0]), float(ca(t)), float(ci(t)), float(cf(t)))
		Rs0 = Rs[round(s0, 3)]
		ring0 = ring_of(self.base(s0)[0])
		n = Rs0 @ KP.axis
		tip0 = Rs0 @ (KP.tip - KP.ring)
		spin_axis = n * (1.0 if np.cross(n, tip0) @ bp.unit(ring0) > 0 else -1.0)  # la pointe s'éloigne de la caméra
		cphi = PchipInterpolator([t for t, _ in SPIN_KEYS], [math.radians(v) for _, v in SPIN_KEYS])
		k0 = place(Rs0, ring0)
		up0 = measures(k0)[0] - 180.0  # ligne du plan, côté haut, à S0
		cpsi = PchipInterpolator([t for t, _ in SCREEN_KEYS], [wrap(v - up0) for _, v in SCREEN_KEYS])
		test = Rotation.from_rotvec(bp.unit(ring0) * 0.05).as_matrix() @ Rs0
		psi_sign = 1.0 if wrap(measures(place(test, ring0))[0] - measures(k0)[0]) > 0 else -1.0
		roll_prev = 0.0
		for t in self.ts:
			if t <= s0:
				continue
			ring = ring_of(self.base(float(t))[0])
			R = Rotation.from_rotvec(spin_axis * float(cphi(t))).as_matrix() @ Rs0
			psi = float(cpsi(min(t, 219.0))) * smooth_step((t - 215.5) / 1.5)
			R = Rotation.from_rotvec(bp.unit(ring) * math.radians(psi) * psi_sign).as_matrix() @ R
			wf = smooth_step((t - 216.6) / 0.9)  # après le passage pointe dans l'axe de visée (roulis indéfini)
			if wf > 0:
				k = place(R, ring)
				roll_prev = roll_signed(k, measures(k)[2] * (1.0 - wf), roll_prev)
				R = roll_about_blade(k, roll_prev)[:3, :3]
			Rs[t] = R
		self.Rs = Rs
		self.bridge = Bridge(lambda u: self.knife_core(u) if u <= self.s1 else self.base(u)[0], s1, j)

	def knife_core(self, t):
		"""Cette méthode permet de donner le couteau des cibles et du tour à l'instant t (A0 ≤ t ≤ S1)."""
		k = self.base(t)[0]
		if t <= self.a0:
			return k
		t = min(t, self.s1)
		i = int(np.clip(np.searchsorted(self.ts, t - 1e-9), 1, len(self.ts) - 1))
		t0, t1 = self.ts[i - 1], self.ts[i]
		return place(slerp(self.Rs[t0], self.Rs[t1], (t - t0) / (t1 - t0)), ring_of(k))

	def __call__(self, t):
		"""Cette méthode permet de donner (couteau, avant-bras) à l'instant t."""
		k, lo = self.base(t)
		if self.a0 < t <= self.j:
			k = self.knife_core(t) if t <= self.s1 else self.bridge(t)
		return k, lo


# ── Retour au repos (R2-C) ────────────────────────────────────────────────────


class Return:
	"""Cette classe permet de construire le retour au repos : avant-bras parti à arm_t0, couteau (par sa relation au
	bras) parti à rel_t0 ; les deux arrivent au repos à `end` sur des Hermite quintiques (vitesses reprises au départ,
	nulles à l'arrivée)."""

	def __init__(self, src, arm_t0, rel_t0, end, rest):
		"""Cette méthode permet de relever bras, couteau et vitesses aux départs."""
		self.src, self.a0, self.r0, self.end = src, arm_t0, rel_t0, end
		kr, lr = rest
		l0, l0m = src(arm_t0)[1], src(arm_t0 - H)[1]
		Ta, Tr = end - arm_t0, end - rel_t0
		self.l0 = l0
		self.pa = (l0[:3, 3], lr[:3, 3], (l0[:3, 3] - l0m[:3, 3]) / H * Ta)
		self.qa = (log_rel(l0, lr), log_rel(l0m, l0) / H * Ta)
		relr = np.linalg.inv(lr) @ kr
		rel0 = np.linalg.inv(self.arm(rel_t0)) @ src(rel_t0)[0]
		rel0m = np.linalg.inv(self.arm(rel_t0 - H)) @ src(rel_t0 - H)[0]
		self.rel0 = rel0
		self.qr = (log_rel(rel0, relr), log_rel(rel0m, rel0) / H * Tr)
		self.pr = (rel0[:3, 3], relr[:3, 3], (rel0[:3, 3] - rel0m[:3, 3]) / H * Tr)

	def arm(self, t):
		"""Cette méthode permet de donner l'avant-bras du retour à l'instant t (≥ arm_t0)."""
		h0, h1, g0, _ = quintic(min(max((t - self.a0) / (self.end - self.a0), 0.0), 1.0))
		p = self.pa[0] * h0 + self.pa[1] * h1 + self.pa[2] * g0
		q = self.qa[0] * h1 + self.qa[1] * g0
		return bp.frame(self.l0[:3, :3] @ Rotation.from_rotvec(q).as_matrix(), p)

	def __call__(self, t):
		"""Cette méthode permet de donner (couteau, avant-bras) du retour à l'instant t."""
		lo = self.arm(t)
		if t < self.r0:
			return self.src(t)[0], lo
		h0, h1, g0, _ = quintic(min(max((t - self.r0) / (self.end - self.r0), 0.0), 1.0))
		qr = self.qr[0] * h1 + self.qr[1] * g0
		pr = self.pr[0] * h0 + self.pr[1] * h1 + self.pr[2] * g0
		return lo @ bp.frame(self.rel0[:3, :3] @ Rotation.from_rotvec(qr).as_matrix(), pr), lo


# Minutage du retour : image jouée → image du retour construit (repos à 230). Le poing de la réf. part à 224 et arrive
# au repos à 238 (images 245-297 de la vidéo : arrêt sur image du montage, pas du mouvement) ; part du trajet parcouru
# par image, réf. (centre du gant) et nôtre (bout de l'avant-bras), mise en correspondance.
REF_RETURN = {224: 0.0, 225: 0.075, 226: 0.141, 227: 0.194, 228: 0.273, 229: 0.402, 230: 0.541, 231: 0.646, 232: 0.725, 233: 0.782, 234: 0.824, 235: 0.892, 236: 0.955, 237: 0.992, 238: 1.0}
REST_AT = 238.0  # repos atteint (réf.)
END = 240.0  # fin de la piste (repos tenu 2 images, comme 233 → 235 en S3)


def return_clock(pose_old):
	"""Cette méthode permet de construire le minutage du retour (PCHIP monotone, vitesse 1 jusqu'à 222) : à chaque image
	jouée de 224 à 238, l'image du retour construit où le bout de l'avant-bras a parcouru la même part de son trajet
	(223 → 230) que le poing de la réf. (224 → 238)."""
	ts = np.arange(223.0, 230.0 + 1e-9, 0.05)
	ends = np.array([gv.px(pf.fist_end(pose_old(float(t))[1])) for t in ts])
	cum = np.r_[0.0, np.cumsum(np.linalg.norm(np.diff(ends, axis=0), axis=1))]
	frac = cum / cum[-1]
	xs, ys = [219.0, 220.0, 221.0, 222.0, 223.0], [219.0, 220.0, 221.0, 222.0, 222.55]
	for f in range(224, 238):
		xs.append(float(f))
		ys.append(float(np.interp(REF_RETURN[f], frac, ts)))
	xs.append(REST_AT)
	ys.append(230.0)
	clock = PchipInterpolator(xs, ys)
	return lambda t: t if t <= 219.0 else (230.0 if t >= REST_AT else float(clock(t)))


def build_pose():
	"""Cette méthode permet de donner la pose finale t → (couteau, avant-bras) : R1-A, tranche et tour (T-A), retour
	R2-C au rythme de la réf., repos de la S3."""
	ta = Tranche()
	rest = played(235.0)
	ret = Return(ta, 221.0, 222.0, 230.0, rest)

	def old(t):
		"""Cette méthode permet de donner la pose au minutage d'avant (retour fini à 230)."""
		if t < 221.0:
			return ta(t)
		if t >= 230.0:
			return rest
		return ret(t)

	clock = return_clock(old)
	r1 = Bridge(lambda t: played(t)[0], 18.0, 24.0)

	def pose(t):
		"""Cette méthode permet de donner (couteau, avant-bras) de la piste finale à l'instant t."""
		if 18.0 <= t <= 24.0:
			return r1(t), played(t)[1]
		return old(clock(t))

	return pose


def write(pose, path):
	"""Cette méthode permet d'écrire la piste (format make_rbxm) : clés de la S3 avant 219, quarts d'image partout,
	marqueurs de la S3."""
	keys = sorted({round(f["t"] * FPS, 4) for f in PUB["frames"] if f["t"] * FPS < 219.0} | {round(q * H, 2) for q in range(int(END / H) + 1)})
	frames = []
	for t in keys:
		k, lo = pose(t)
		tf = RIG.transforms(RIG.placed(k, lo))
		frames.append({"t": round(t / FPS, 6), "poses": {p: bp.cf_list(m) for p, m in tf.items()}})
	anim = {"name": "Inspect", "loop": False, "frames": frames, "markers": PUB["markers"], "parents": PUB["parents"]}
	with open(path, "w", encoding="utf-8") as fh:
		json.dump(anim, fh)
	print(path, len(frames), "clés", f"{frames[-1]['t']:.3f} s")
	print("piste sur l'ancienne Idle : lancer ensuite retarget/retarget.py pour mettre export/ à jour (#849)")


def check(path):
	"""Cette méthode permet de contrôler une piste : durée, marqueurs, temps croissants, bouts sur la pose de l'Idle,
	seuils de la prise (lame dans le bras, coupe et coude dans le cadre), vitesses du couteau et plus grand saut d'un
	quart d'image au suivant par tronçon."""
	anim = json.load(open(path, encoding="utf-8"))
	idle = json.load(open(os.path.join(HERE, "retarget", "source", "anim_Idle.json"), encoding="utf-8"))
	end = anim["frames"][-1]["t"] * FPS
	ts = [f["t"] for f in anim["frames"]]
	pi = at.played_anim(RIG, idle, 0.0)
	d0 = max(float(np.abs(at.played_anim(RIG, anim, 0.0)[p] - pi[p]).max()) for p in ("Handle", "RightLowerArm"))
	d1 = max(float(np.abs(at.played_anim(RIG, anim, end)[p] - pi[p]).max()) for p in ("Handle", "RightLowerArm"))
	print(f"durée {end / FPS:.3f} s ({end:g} images), marqueurs {anim['markers']}, temps croissants {all(a < b for a, b in zip(ts, ts[1:]))}")
	print(f"début / fin − Idle : {d0:.1e} / {d1:.1e} stud")
	worst = {"lame": 0.0, "coupe": 0.0, "coude": 0.0}
	prev, w_prev = None, None
	spans = {(0, 30): [0.0, 0.0], (30, 204): [0.0, 0.0], (204, 222): [0.0, 0.0], (222, end): [0.0, 0.0]}
	for t in np.arange(0.0, end + 1e-9, H):
		p = at.played_anim(RIG, anim, float(t))
		k, lo = p["Handle"], p["RightLowerArm"]
		fm = at.frame_measures(G, k, lo)
		worst["lame"] = max(worst["lame"], fm["lame_dans_bras"])
		worst["coupe"] = max(worst["coupe"], gc_mod.cut_in_frame(lo))
		worst["coude"] = max(worst["coude"], max(af.inside_frame(q, 16 / 9) for q in jf.elbow_points(lo)))
		if prev is not None:
			w = math.degrees(Rotation.from_matrix(k[:3, :3] @ prev[:3, :3].T).magnitude())
			for (a, b), v in spans.items():
				if a < t <= b:
					v[0] = max(v[0], w)
					if w_prev is not None:
						v[1] = max(v[1], abs(w - w_prev))
			w_prev = w
		prev = k
	print(f"lame dans le bras {worst['lame']:.3f} (seuil 0,02), coupe dans le cadre {worst['coupe']:.3f}, coude {worst['coude']:.3f}")
	for (a, b), (wm, jm) in spans.items():
		print(f"  {a:g}-{b:g} : couteau max {wm:.1f} °/q, plus grand saut {jm:.1f} °/q")


if __name__ == "__main__":
	cmd = sys.argv[1] if len(sys.argv) > 1 else "build"
	target = sys.argv[2] if len(sys.argv) > 2 else OUT_DEFAULT
	if cmd == "build":
		write(build_pose(), target)
		check(target)
	elif cmd == "check":
		check(target)
	else:
		raise SystemExit(__doc__)
