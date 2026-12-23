# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow", "imageio-ffmpeg", "matplotlib"]
# ///
"""Redescente du Stab du Karambit (#695, après S3) : post-traitement de la piste publiée en S3.

Entrée : la piste publiée en S3, lue dans git (`git show 45b556af:assets/karambit_viewmodel/export/anim_Stab.json`),
jamais `retarget/source/anim_Stab.json`, qui est la sortie de ce script.
Sortie : `retarget/source/anim_Stab.json` (format make_rbxm, ancienne Idle), ou le chemin donné ; la piste en jeu
`export/anim_Stab.json` s'obtient ensuite par `retarget/retarget.py` (#849).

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
Variante E3 (étape 1c, E'') : E2, avec la fin de la montée (4 → 10) décalée d'un bloc en x caméra (classe Montee).
Variante F (étape 1c, retour 1) : même décalage, réglé pour le plus petit pas par image, anneau sortant près de la réf.
Variante J (étape 1e) : montée de la publiée sur la ligne x de 5, arrêt juste après la sortie du couteau, tenue figée, raccord à H.
Variante K (étape 1e, retour 1) : montée de H arrêtée dès que la main a passé le bord haut, tenue figée, descente de H sans rotation.
Variante M (stab-droit, étape 1c) : L avec la lame vers l'horizon ; N (stab-lame) : M, lame de la descente montrée de plat
comme la réf., bras visible tenu sur celui de L.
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
OUT_DEFAULT = os.path.join(HERE, "retarget", "source", "anim_Stab.json")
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
		self.c1 = self.p0 + bp.unit(v0) * L * float(os.environ.get("STAB_C1", "0.45"))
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


def _clip_rect(poly, x1, y1):
	"""Cette méthode permet de couper un polygone 2D par le rectangle [0, x1] × [0, y1] (Sutherland-Hodgman)."""
	for axis, val, keep_low in ((0, 0.0, False), (0, x1, True), (1, 0.0, False), (1, y1, True)):
		out = []
		for i, a in enumerate(poly):
			b = poly[(i + 1) % len(poly)]
			ina = a[axis] <= val if keep_low else a[axis] >= val
			inb = b[axis] <= val if keep_low else b[axis] >= val
			if ina:
				out.append(a)
			if ina != inb:
				t = (val - a[axis]) / (b[axis] - a[axis])
				out.append(a + (b - a) * t)
		poly = out
		if len(poly) < 3:
			return []
	return poly


def _arm_poly(lower, near=0.05):
	"""Cette méthode permet de donner la silhouette visible du bras (polygone 2D, x en 16/9 de large, y de 0 à 1) : enveloppe
	des coins projetés de la boîte du bras (coupée au plan proche), coupée par le cadre ; [] si le bras n'est pas visible."""
	from scipy.spatial import ConvexHull

	end, d = pf.fist_end(lower), lower[:3, 1]
	hx, hz = lower[:3, 0] * af.HALF[0], lower[:3, 2] * af.HALF[2]
	corners = {(i, j, k): end + d * (0.0, af.FAR_END)[i] + hx * (-1, 1)[j] + hz * (-1, 1)[k] for i in (0, 1) for j in (0, 1) for k in (0, 1)}
	pts = [c for c in corners.values() if -c[2] >= near]
	for a, ca in corners.items():
		for axis in range(3):
			if a[axis] == 0:
				b = tuple(1 if n == axis else a[n] for n in range(3))
				cb = corners[b]
				da, db = -ca[2] - near, -cb[2] - near
				if da * db < 0:
					pts.append(ca + (cb - ca) * (da / (da - db)))
	if len(pts) < 3:
		return []
	P = np.array([bp.project(p) for p in pts]) * [16 / 9, 1.0]
	try:
		hull = ConvexHull(P)
	except Exception:  # noqa: BLE001 - points alignés : pas de surface
		return []
	return _clip_rect([P[i] for i in hull.vertices], 16 / 9, 1.0)


def arm_centroid_smooth(lower):
	"""Cette méthode permet de donner le centre (x, y de 0 à 1) de la partie visible du bras sans masque en pixels (aire
	du polygone de _arm_poly), continu donc réglable ; None si le bras n'est pas visible."""
	poly = _arm_poly(lower)
	if len(poly) < 3:
		return None
	x, y = np.array([p[0] for p in poly]), np.array([p[1] for p in poly])
	x1, y1 = np.roll(x, -1), np.roll(y, -1)
	c = x * y1 - x1 * y
	A = c.sum() / 2
	if abs(A) < 1e-9:
		return None
	return float(((x + x1) * c).sum() / (6 * A) * 9 / 16), float(((y + y1) * c).sum() / (6 * A))


def arm_axis_smooth(lower, near=0.05):
	"""Cette méthode permet de donner le grand axe de la partie visible du bras (degrés, comme mask_axis) sans masque en
	pixels : la boîte du bras est convexe, sa silhouette est l'enveloppe de ses coins projetés (coupée au plan proche),
	coupée par le cadre 16:9, et son grand axe vient des moments d'aire du polygone ; continu, donc réglable."""
	from scipy.spatial import ConvexHull

	end, d = pf.fist_end(lower), lower[:3, 1]
	hx, hz = lower[:3, 0] * af.HALF[0], lower[:3, 2] * af.HALF[2]
	corners = {(i, j, k): end + d * (0.0, af.FAR_END)[i] + hx * (-1, 1)[j] + hz * (-1, 1)[k] for i in (0, 1) for j in (0, 1) for k in (0, 1)}
	pts = [c for c in corners.values() if -c[2] >= near]
	for a, ca in corners.items():
		for axis in range(3):
			if a[axis] == 0:
				b = tuple(1 if n == axis else a[n] for n in range(3))
				cb = corners[b]
				da, db = -ca[2] - near, -cb[2] - near
				if da * db < 0:
					pts.append(ca + (cb - ca) * (da / (da - db)))
	if len(pts) < 3:
		return None
	P = np.array([bp.project(p) for p in pts]) * [16 / 9, 1.0]
	try:
		hull = ConvexHull(P)
	except Exception:  # noqa: BLE001 - points alignés : pas de surface
		return None
	poly = _clip_rect([P[i] for i in hull.vertices], 16 / 9, 1.0)
	if len(poly) < 3:
		return None
	x, y = np.array([p[0] for p in poly]), np.array([p[1] for p in poly])
	x1, y1 = np.roll(x, -1), np.roll(y, -1)
	c = x * y1 - x1 * y
	A = c.sum() / 2
	if abs(A) < 1e-9:
		return None
	cx, cy = ((x + x1) * c).sum() / (6 * A), ((y + y1) * c).sum() / (6 * A)
	sxx = ((x * x + x * x1 + x1 * x1) * c).sum() / (12 * A) - cx * cx
	syy = ((y * y + y * y1 + y1 * y1) * c).sum() / (12 * A) - cy * cy
	sxy = ((x * y1 + 2 * x * y + 2 * x1 * y1 + x1 * y) * c).sum() / (24 * A) - cx * cy
	_, vec = np.linalg.eigh(np.array([[sxx, sxy], [sxy, syy]]))
	v = vec[:, 1] if vec[0, 1] >= 0 else -vec[:, 1]
	return math.degrees(math.atan2(v[1], v[0]))


# Réf. : grand axe de la manche (°) aux images 18 → 28 (refsleeve.py, masque de couleur), pour l'abaissement du bras.
REF_SLEEVE = {18: 74.3, 19: 70.1, 20: 60.8, 21: 40.8, 22: 23.5, 23: 15.3, 24: 11.0, 25: 6.6, 26: 3.5, 27: 2.5, 28: 1.5}
PLI = float(os.environ.get("STAB_PLI", "45"))  # borne du pli (degrés) ; 45 = celle de joint_fit.py
DEV = float(os.environ.get("STAB_DEV", "25"))  # borne de la déviation (degrés) ; O : élargie (lame relevée de la réf.)
MONO = float(os.environ.get("STAB_MONO", "4"))  # poids du grand axe du bras qui remonte d'un quart d'image au suivant
ACC0 = float(os.environ.get("STAB_ACC0", "0.5"))  # poids de l'accélération du poignet avant 19,5
POLE_Q = float(os.environ.get("STAB_POLE_Q", "10"))  # vitesse du manche à l'écran au-delà de laquelle on pénalise (°/quart)
RING_FIT = float(os.environ.get("STAB_RING_FIT", "0.39"))  # anneau hors du bras visé au plus (seuil du brief : 0,40)
LAME_W = float(os.environ.get("STAB_LAME_W", "200"))  # poids de la lame dans le bras (par stud) ; Q2 : 2000
SMOOTH = float(os.environ.get("STAB_SMOOTH", "1.0"))  # poids de l'accélération angulaire du bras (°/quart²)
START_MIX = float(os.environ.get("STAB_START_MIX", "1.0"))  # part de vitesse initiale du poignet à 18
A_MIN = float(os.environ.get("STAB_A_MIN", "19.5"))  # fin au plus tôt de la première étape du poignet (images)
KNOTS = [18.5, 19.0, 19.5, 20.0, 20.5, 21.0, 21.5, 22.0, 22.5, 23.0, 23.5, 24.0, 25.0, 26.0, 27.0, 28.0]  # nœuds du poignet


class Tenue:
	"""Cette classe permet de construire la variante A' : couteau d'abord (centre du manche sur le trajet de A), orientation
	tenue jusqu'à hold_end (petite correction qui garde la face), puis une seule rotation vers le repos jusqu'à rot_end
	(Slerp corrigé) ; l'avant-bras est porté par le poignet (pli, déviation autour du centre du manche), réglé quart
	d'image après quart d'image pour que son grand axe visible s'abaisse au rythme de la manche de la réf., sans jamais
	remonter, coude et coupe hors du cadre."""

	def __init__(self, hold_end=22.5, rot_end=28.0, base=(21.0, 28.0)):
		"""Cette méthode permet de relever les bouts, puis de régler la tenue, la rotation et le poignet."""
		self.base = Descente(base)
		self.k0, self.lo0 = played(T0)
		self.kR, self.loR = played(LAST)
		self.grip, _ = gc_mod.grip_ec(RIG)
		self.h1, self.r1 = hold_end, rot_end
		self.rest = max(REST, rot_end)
		self.c = np.zeros(3)
		self.bv = np.zeros(6)
		self.w18 = self.wrist_of(self.k0, self.lo0)
		self.w_arm18 = Rotation.from_matrix(self.lo0[:3, :3] @ played(T0 - H)[1][:3, :3].T).as_rotvec()  # vitesse de l'aller
		self.wk = {}
		self._fit_hold()
		self._fit_rot()
		self.spline = None
		self.simple = None
		if os.environ.get("STAB_WRIST_MODE", "simple") == "simple":
			self._fit_wrist_simple()
		else:
			self._fit_wrist()
			self._fit_wrist_global()

	def arm(self, k, w):
		"""Cette méthode permet de placer l'avant-bras porté par le couteau k et le poignet w = (pli, déviation) en degrés."""
		return jf.wrist_arm(k, self.grip, math.radians(w[0]), math.radians(w[1]))

	def wrist_of(self, k, lo):
		"""Cette méthode permet de retrouver le poignet (pli, déviation) qui place l'avant-bras lo sur le couteau k."""
		from scipy.optimize import least_squares

		res = lambda w: np.r_[(self.arm(k, w)[:3, :3] - lo[:3, :3]).ravel() * 10, self.arm(k, w)[:3, 3] - lo[:3, 3]]  # noqa: E731
		sol = least_squares(res, np.zeros(2))
		print("poignet à 18 :", np.round(sol.x, 2), "écart", f"{float(np.abs(res(sol.x)).max()):.1e}")
		return sol.x

	def hold_R(self, t):
		"""Cette méthode permet de donner l'orientation du couteau pendant la tenue (18 → hold_end)."""
		s = smooth_step((t - T0) / (self.h1 - T0))
		return Rotation.from_rotvec(self.c * s).as_matrix() @ self.k0[:3, :3]

	def knife(self, t, bv=None):
		"""Cette méthode permet de donner le couteau à l'instant t : centre du manche sur le trajet de A, orientation tenue
		puis tournée d'un seul tenant (Slerp corrigé par une cloche et un S) vers le repos."""
		p = self.base(min(t, self.base.rest))[0][:3, 3]
		if t <= self.h1:
			return bp.frame(self.hold_R(t), p)
		Ra = self.hold_R(self.h1)
		v = Rotation.from_matrix(Ra.T @ self.kR[:3, :3]).as_rotvec()
		s = smooth_step((t - self.h1) / (self.r1 - self.h1))
		bv = self.bv if bv is None else bv
		bump = bv[:3] * 4 * s * (1 - s) + bv[3:] * 10.4 * s * (1 - s) * (1 - 2 * s)
		R = Rotation.from_rotvec(bump).as_matrix() @ Ra @ Rotation.from_rotvec(v * s).as_matrix()
		return bp.frame(R, p)

	def _fit_hold(self):
		"""Cette méthode permet de régler la petite correction de la tenue : face de la lame ≤ 0,60, manche à son angle de
		18, couteau sous 1 °/quart d'image."""
		from scipy.optimize import least_squares

		ts = np.arange(T0, self.h1 + 1e-9, H)
		m18 = screen_measures(self.k0)

		def res(c):
			"""Cette méthode permet de mesurer les écarts de la tenue pour une correction c."""
			self.c = c
			out, prev = [], None
			for t in ts:
				k = bp.frame(self.hold_R(float(t)), self.base(float(t))[0][:3, 3])
				a, _, f = screen_measures(k)
				out += [max(0.0, f - 0.60) * 40.0, wrap(a - m18[0]) / 2.0]
				if prev is not None:
					w = math.degrees(Rotation.from_matrix(k[:3, :3] @ prev.T).magnitude())
					out.append(max(0.0, w - 0.9) * 10.0)
				prev = k[:3, :3]
			return np.r_[np.array(out), c * 2.0]

		sol = least_squares(res, np.zeros(3), diff_step=1e-2)
		self.c = sol.x
		print("tenue : coût", round(float(sol.cost), 3), "correction", np.round(np.degrees(sol.x), 2), "°")

	def _fit_rot(self):
		"""Cette méthode permet de régler la cloche et le S de la rotation : manche qui ne tourne que vers la gauche, face
		qui ne se rouvre pas, rotation restante qui ne fait que baisser, pointe pas plus bas que 0,85 et qui ne redescend
		pas après être remontée."""
		from scipy.optimize import least_squares

		ts = np.arange(self.h1, self.r1 + 1e-9, H)

		def res(bv):
			"""Cette méthode permet de mesurer les retours en arrière de la rotation pour des réglages bv."""
			out, prev, ys, ws, Rp = [], None, [], [], None
			for t in ts:
				k = self.knife(float(t), bv)
				a, _, f = screen_measures(k)
				rk = math.degrees(Rotation.from_matrix(self.kR[:3, :3] @ k[:3, :3].T).magnitude())
				y = float(ae.screen(bp.point(k, KP.tip))[1])
				ys.append(y)
				if Rp is not None:
					ws.append(math.degrees(Rotation.from_matrix(k[:3, :3] @ Rp.T).magnitude()))
				Rp = k[:3, :3]
				out.append(max(0.0, y - 0.85) * 100.0)
				if prev is not None:
					pa, pfc, prk = prev
					out += [max(0.0, wrap(a - pa)) * 3.0, max(0.0, abs(wrap(a - pa)) - POLE_Q) * 1.5, max(0.0, f - pfc) * 40.0, max(0.0, rk - prk) / 2.0]
				prev = (a, f, rk)
			i = int(np.argmax(ys))
			out += [max(0.0, ys[j] - ys[j - 1]) * 300.0 for j in range(i + 1, len(ys))]
			# une seule bosse de vitesse : elle monte jusqu'à son pic, puis ne fait que baisser
			m = int(np.argmax(ws))
			out += [max(0.0, ws[j - 1] - ws[j]) * 5.0 for j in range(1, m + 1)]
			out += [max(0.0, ws[j] - ws[j - 1]) * 5.0 for j in range(m + 1, len(ws))]
			return np.r_[np.array(out), bv * 2.0]

		c0 = float(np.sum(res(np.zeros(6)) ** 2) / 2)
		sol = least_squares(res, np.zeros(6), diff_step=1e-2, max_nfev=200)
		self.bv = sol.x
		print("rotation : coût", round(c0, 2), "->", round(float(sol.cost), 2), "réglages", np.round(sol.x, 3))

	def _fit_wrist(self):
		"""Cette méthode permet de régler le poignet quart d'image après quart d'image : grand axe visible du bras sur la
		cible (manche de la réf. ramenée à notre repos, jamais au-dessus de la valeur précédente), coude et coupe hors du
		cadre, seuils de la prise, continuité (écart et accélération), retour au neutre au repos."""
		from scipy.optimize import least_squares

		ks = sorted(REF_SLEEVE)
		frac = PchipInterpolator(ks, [(REF_SLEEVE[18] - REF_SLEEVE[k]) / (REF_SLEEVE[18] - REF_SLEEVE[28]) for k in ks])
		ax18 = arm_axis_smooth(self.lo0)
		ax_rest = arm_axis_smooth(self.loR)
		low = float(os.environ.get("STAB_ARM_LOW", "15.0"))  # où mènerait la courbe de la réf., avant le plancher du repos
		knee = float(os.environ.get("STAB_ARM_KNEE", "28.0"))  # grand axe visé à 23, puis descente lente jusqu'au repos

		def target(t):
			"""Cette méthode permet de donner le grand axe visé : courbe de la réf. jusqu'à 23 (sans passer sous knee), puis
			descente régulière jusqu'à celui du repos."""
			if t <= 23.0:
				return max(knee, ax18 - float(frac(t)) * (ax18 - low))
			return knee + (ax_rest - knee) * min(1.0, (t - 23.0) / (self.rest - 0.5 - 23.0))

		self.target = target
		w_prev2 = w_prev = np.array(self.w18, float)
		ax_prev = ax18
		self.wk = {T0: w_prev.copy()}
		self.fit_log = []
		for t in np.arange(T0 + H, self.rest - H + 1e-9, H):
			t = round(float(t), 2)
			k = self.knife(t)
			pull = 2.0 * smooth_step((t - (self.rest - 2.0)) / 2.0)

			def res(w, k=k, t=t, wp=w_prev, wp2=w_prev2, pull=pull, axp=ax_prev):
				"""Cette méthode permet de mesurer les écarts d'un poignet w à l'instant t : cible souple, jamais au-dessus
				du quart d'image précédent."""
				lo = self.arm(k, w)
				ax = arm_axis_smooth(lo) or 0.0
				fm = at.frame_measures(G, k, lo)
				return np.r_[
					(ax - target(t)) / 3.0,
					max(0.0, ax - axp + 0.05) * MONO,
					max(0.0, ax_rest - 0.3 - ax) * 4.0,
					jf.frame_penalty(lo) * 400.0,
					max(0.0, 0.55 - fm["axe_dans_bras"]) * 100.0,
					max(0.0, fm["anneau_hors"] - RING_FIT) * 400.0,
					fm["lame_dans_bras"] * 200.0,
					(w - wp) * 0.12,
					(w - 2 * wp + wp2) * (0.5 if t > 19.5 else ACC0),
					w * pull,
				]

			x = least_squares(res, np.clip(w_prev, [-PLI + 1e-6, -DEV + 1e-6], [PLI - 1e-6, DEV - 1e-6]), bounds=([-PLI, -DEV], [PLI, DEV])).x
			self.wk[t] = x
			lo = self.arm(k, x)
			ax_prev = arm_axis_smooth(lo) or 0.0
			self.fit_log.append((t, round(target(t), 1), arm_axis_smooth(lo), np.round(x, 1), round(jf.frame_penalty(lo), 3)))
			w_prev2, w_prev = w_prev, x
		self.wk[round(self.rest, 2)] = np.zeros(2)
		for row in self.fit_log:
			print("  poignet", row)

	def _fit_wrist_global(self):
		"""Cette méthode permet de régler le poignet d'un seul coup sur toute la redescente : pli et déviation en splines
		cubiques (nœuds de KNOTS, vitesse nulle aux bouts, poignet de la S3 à 18 et neutre au repos), partant du réglage
		quart d'image par quart d'image ; mêmes écarts (cible, grand axe qui ne remonte pas, plancher du repos, seuils)."""
		from scipy.interpolate import CubicSpline
		from scipy.optimize import least_squares

		knots = [k for k in KNOTS if T0 < k < self.rest]
		x0 = np.concatenate([self.wrist(k) for k in knots])
		ts = [round(float(t), 2) for t in np.arange(T0 + H, self.rest - H + 1e-9, H)]
		knives = {t: self.knife(t) for t in ts}
		ax18 = arm_axis_smooth(self.lo0)
		ax_rest = arm_axis_smooth(self.loR)

		def make(x):
			"""Cette méthode permet de faire les splines du poignet depuis les valeurs aux nœuds."""
			xs = [T0] + knots + [self.rest]
			vals = np.vstack([self.w18, x.reshape(-1, 2), np.zeros(2)])
			return CubicSpline(xs, vals, bc_type=((2, np.zeros(2)), (1, np.zeros(2))))

		def res(x):
			"""Cette méthode permet de mesurer les écarts de tout le trajet du poignet pour des valeurs aux nœuds x."""
			sp = make(x)
			out, axp = [], ax18
			Rp, wp = self.lo0[:3, :3], self.w_arm18
			for t in ts:
				k = knives[t]
				w = sp(t)
				lo = self.arm(k, w)
				wr = Rotation.from_matrix(lo[:3, :3] @ Rp.T).as_rotvec()
				out.extend(np.degrees(wr - wp) * SMOOTH)  # accélération angulaire du bras (pas de dents de scie)
				Rp, wp = lo[:3, :3], wr
				ax = arm_axis_smooth(lo) or 0.0
				fm = at.frame_measures(G, k, lo)
				out += [
					(ax - self.target(t)) / (1.5 if t <= 23.5 else 3.0),
					max(0.0, ax - axp + 0.05) * MONO,
					max(0.0, ax_rest - 0.3 - ax) * 4.0,
					jf.frame_penalty(lo) * 400.0,
					max(0.0, 0.55 - fm["axe_dans_bras"]) * 100.0,
					max(0.0, fm["anneau_hors"] - RING_FIT) * 400.0,
					fm["lame_dans_bras"] * 200.0,
					max(0.0, abs(w[0]) - PLI) * 20.0,
					max(0.0, abs(w[1]) - DEV) * 20.0,
				]
				axp = ax
			return np.r_[np.array(out), np.diff(x.reshape(-1, 2), n=2, axis=0).ravel() * 0.05]

		c0 = float(np.sum(res(x0) ** 2) / 2)
		# grand axe calculé exactement (arm_axis_smooth) : le masque 320×180 donnait un gradient nul aux petits pas
		sol = least_squares(res, x0, max_nfev=int(os.environ.get("STAB_NFEV", "120")))
		self.spline = make(sol.x)
		print("poignet global : coût", round(c0, 2), "->", round(float(sol.cost), 2))
		for k, v in zip(knots, sol.x.reshape(-1, 2)):
			print(f"  nœud {k:5.2f} pli {v[0]:6.1f} dév {v[1]:6.1f}")

	def simple_wrist(self, t, p):
		"""Cette méthode permet de donner le poignet à l'instant t pour les réglages p = (a, P1, D1, c, P2, D2) : du
		poignet de la S3 à (P1, D1) entre 18 et a, puis à (P2, D2) entre a et c, puis au neutre entre c et le repos
		(profils quintiques, lisses)."""
		a, P1, D1, c, P2, D2 = p
		w1, w2 = np.array([P1, D1]), np.array([P2, D2])
		if t <= a:
			x = min(max((t - T0) / (a - T0), 0.0), 1.0)
			u = START_MIX * x * (1 - x) ** 2 + smooth_step(x)  # départ à vitesse non nulle : le bras ne remonte pas à 18,25
			return np.array(self.w18) * (1 - u) + w1 * u
		if t <= c:
			u = smooth_step((t - a) / (c - a))
			return w1 * (1 - u) + w2 * u
		u = smooth_step((t - c) / (self.rest - c))
		return w2 * (1 - u)

	def score_wrist(self, p, ts, knives, detail=False):
		"""Cette méthode permet de noter un poignet simple : grand axe du bras qui remonte ou dépasse 74°, écart à la cible
		de la réf., plancher du repos, anneau au-delà de 0,40, coude et coupe dans le cadre, axe du manche, accélération
		angulaire du bras."""
		ax18 = arm_axis_smooth(self.lo0)
		ax_rest = arm_axis_smooth(self.loR)
		cost, axp, Rp, wp, rows = 0.0, ax18, self.lo0[:3, :3], self.w_arm18, []
		for t in ts:
			k = knives[t]
			lo = self.arm(k, self.simple_wrist(t, p))
			ax = arm_axis_smooth(lo) or 0.0
			fm = at.frame_measures(G, k, lo)
			wr = Rotation.from_matrix(lo[:3, :3] @ Rp.T).as_rotvec()
			acc = float(np.degrees(np.linalg.norm(wr - wp)))
			cost += (max(0.0, ax - axp) * 4.0) ** 2 + (max(0.0, ax - ax18 + 0.2) * 10.0) ** 2 + ((ax - self.target(t)) / 3.0) ** 2
			cost += (max(0.0, ax_rest - 0.5 - ax) * 2.0) ** 2 + (max(0.0, fm["anneau_hors"] - 0.395) * 400.0) ** 2
			cost += (jf.frame_penalty(lo) * 400.0) ** 2 + (max(0.0, 0.55 - fm["axe_dans_bras"]) * 100.0) ** 2 + (acc * SMOOTH) ** 2
			rows.append((t, round(ax, 1), round(fm["anneau_hors"], 3), round(acc, 2)))
			axp, Rp, wp = ax, lo[:3, :3], wr
		return (cost, rows) if detail else cost

	def _fit_wrist_simple(self):
		"""Cette méthode permet de choisir le poignet simple sur une grille (a, P, D, b), puis de l'affiner."""
		from scipy.optimize import minimize

		ks = sorted(REF_SLEEVE)
		frac = PchipInterpolator(ks, [(REF_SLEEVE[18] - REF_SLEEVE[k]) / (REF_SLEEVE[18] - REF_SLEEVE[28]) for k in ks])
		ax18, ax_rest = arm_axis_smooth(self.lo0), arm_axis_smooth(self.loR)
		low = float(os.environ.get("STAB_ARM_LOW", "15.0"))
		knee = float(os.environ.get("STAB_ARM_KNEE", "28.0"))
		self.target = lambda t: max(knee, ax18 - float(frac(t)) * (ax18 - low)) if t <= 23.0 else knee + (ax_rest - knee) * min(1.0, (t - 23.0) / (self.rest - 0.5 - 23.0))
		ts = [round(float(t), 2) for t in np.arange(T0 + H, self.rest + 1e-9, H)]
		knives = {t: self.knife(t) for t in ts}
		best = None
		for a in [v for v in (21.0, 22.0, 23.0) if v >= A_MIN]:
			for P1 in (-25.0, -35.0, -45.0):
				for D1 in (-4.0, 0.0, 4.0):
					for c in (25.0, 26.5):
						for P2 in (-10.0, -25.0, -40.0):
							for D2 in (-4.0, 0.0):
								x = (a, P1, D1, c, P2, D2)
								cst = self.score_wrist(x, ts, knives)
								if best is None or cst < best[0]:
									best = (cst, x)
		print("poignet simple, grille :", round(best[0], 1), best[1])
		lo_b, hi_b = np.array([A_MIN, -PLI, -DEV, 23.5, -PLI, -DEV]), np.array([24.0, 0.0, DEV, 28.5, 0.0, DEV])
		f = lambda x: self.score_wrist(tuple(np.clip(x, lo_b, hi_b)), ts, knives)  # noqa: E731
		sol = minimize(f, np.array(best[1]), method="Nelder-Mead", options={"xatol": 0.05, "fatol": 0.5, "maxiter": 500})
		self.simple = tuple(np.clip(sol.x, lo_b, hi_b))
		cost, rows = self.score_wrist(self.simple, ts, knives, detail=True)
		print("poignet simple, affiné :", round(cost, 1), np.round(self.simple, 2))
		for r in rows[::2]:
			print("  ", r)

	def soft_start(self, t_join, k0):
		"""Cette méthode permet d'étaler le départ du poignet (variante A'') : de 18 à t_join, une Hermite cubique part du
		poignet de la S3 à la vitesse k0 × la moyenne, et rejoint A' exactement (poignet et vitesse) à t_join."""
		self.start = None
		wj = self.wrist(t_join)
		vj = (self.wrist(t_join + 0.01) - self.wrist(t_join - 0.01)) / 0.02
		T = t_join - T0
		w0 = np.array(self.w18, float)
		self.start = (t_join, T, w0, (wj - w0) / T * k0, wj, vj)

	def wrist(self, t):
		"""Cette méthode permet de donner le poignet à l'instant t : départ étalé (A''), poignet simple, spline réglée
		globalement, sinon interpolation des quarts d'image réglés un à un."""
		st = getattr(self, "start", None)
		if st is not None and t < st[0]:
			t_join, T, w0, m0, wj, vj = st
			s = max(t - T0, 0.0) / T
			h00, h10, h01, h11 = 2 * s**3 - 3 * s * s + 1, s**3 - 2 * s * s + s, -2 * s**3 + 3 * s * s, s**3 - s * s
			return h00 * w0 + h10 * T * m0 + h01 * wj + h11 * T * vj
		if getattr(self, "simple", None) is not None:
			return self.simple_wrist(min(max(t, T0), self.rest), self.simple)
		if getattr(self, "spline", None) is not None:
			return np.asarray(self.spline(min(max(t, T0), self.rest)))
		ts = sorted(self.wk)
		return np.array([np.interp(t, ts, [self.wk[u][i] for u in ts]) for i in range(2)])

	def __call__(self, t):
		"""Cette méthode permet de donner (couteau, avant-bras) à l'instant t (images)."""
		if t <= T0:
			return played(t)
		if t >= self.rest:
			return self.kR, self.loR
		k = self.knife(t)
		return k, self.arm(k, self.wrist(t))


# Réf., image 19 : orientation du couteau ajustée sur la silhouette de la lame (ref_blade_fit.py, ajustement conjoint
# des images 18 à 20). Solution « lame vers l'horizon » (pointe 2,3 stud plus loin que l'anneau), coût 24,8 contre 43,6
# pour sa miroir « lame vers la caméra » (celle que suivaient la S3 sur la tenue et A'). Rotation, repère caméra.
REF_HOLD = np.array([[-0.93795, -0.07478, -0.33862], [-0.1068, -0.86672, 0.48723], [-0.32992, 0.49316, 0.80495]])
REF_HOLD_POS = np.array([2.02803, 0.79638, -1.96404])  # position du repère du couteau de la réf. à 19 (même ajustement)
AL_END = 5.0  # fin de l'aller gardé tel quel (images)
# Variantes « lame vers l'horizon » : fin du passage de l'orientation de l'aller à celle de la réf. (hors champ), fenêtre
# de la rotation vers le repos, horloge de l'anneau (« s3 » : trajet de la S3, repos à 28 ; « ref » : repos à 29).
HZ_VARIANTS = {
	"D": {"turn_end": 9.0, "rot": (23.0, 28.0), "clock": "s3"},
	"E": {"turn_end": 9.0, "rot": (22.5, 28.5), "clock": "ref"},
	"D2": {"turn_end": 9.0, "rot": (23.0, 28.0), "clock": "s3", "top_x": 1.05, "end_w": 1500.0},
	"E2": {"turn_end": 9.0, "rot": (22.5, 28.5), "clock": "ref", "top_x": 1.05, "end_w": 300.0},
	# étape 1d : montée tout droit (x de l'anneau tenu à celui de 5), descente sur la même ligne puis vers la gauche ;
	# livrée avec STAB_HZ_ARM_W=4 STAB_RING_FIT=0.38 (abaissement du bras moins pesant, marge sur l'anneau)
	"H": {"turn_end": 9.0, "rot": (22.5, 28.5), "clock": "ref", "straight": True, "bend": 0.35, "cap": (float(os.environ.get("STAB_CAP_Y0", "-0.05")), float(os.environ.get("STAB_CAP_L", "0.12"))), "end_w": 300.0, "vis_w": 300.0},
}
HZ_VIS_TOL = 0.01  # écart toléré du centre du bras visible à celui de 5 pendant la montée (part de la largeur)
HZ_KNOTS = [5.25, 5.5, 6.0, 6.5, 7.0, 8.0, 9.0, 10.0, 11.0, 12.0, 13.0, 14.0, 15.0, 16.0, 17.0, 18.0, 19.0, 20.0, 21.0, 22.0, 23.0, 24.0, 25.0, 26.0, 27.0, 28.0]
HZ_A18 = float(os.environ.get("STAB_HZ_A18", "58"))  # grand axe visible du bras visé à 18 (le plus haut atteignable ~61)
HZ_ARM_W = float(os.environ.get("STAB_HZ_ARM_W", "1.5"))  # degrés d'écart au grand axe visé qui pèsent 1
HZ_TOP_X = float(os.environ["STAB_HZ_TOP_X"]) if os.environ.get("STAB_HZ_TOP_X") else None  # x à l'écran de l'anneau au haut de la tenue (S3 : 0,846)
HZ_CHORD_TOL = 0.015  # écart toléré du bout du bras à sa corde (part de la largeur), sous le seuil de 0,02
HZ_SHIFT_FROM = 6.0  # début du décalage de la fin de la montée vers ce haut de la tenue (images)
HZ_END_W = float(os.environ.get("STAB_HZ_END_W", "300"))  # poids du bout du bras qui repart à droite ou remonte (par unité d'écran)


def ortho(R):
	"""Cette méthode permet de ramener une matrice proche d'une rotation à la rotation la plus proche (SVD)."""
	u, _, vt = np.linalg.svd(R)
	return u @ vt


class Horizon:
	"""Cette classe permet de construire les variantes D / E (et D2 / E2) : lame vers l'horizon et boucle vers nous de la
	fin de l'aller jusqu'à la rotation vers le repos (orientation de la réf. ajustée sur sa lame, tenue), anneau qui
	descend en ligne droite à l'écran du haut de la tenue au repos, une seule rotation vers le repos ; l'avant-bras porté
	par un poignet lisse dont le bout ne repart jamais à droite ni ne remonte pendant la descente."""

	ARM_FROM = 18.0  # instant à partir duquel le grand axe visible du bras est visé

	def __init__(self, turn_end=8.0, rot=(23.0, 28.0), clock="s3", top_x=None, chord_w=0.0, end_w=None, straight=False, bend=None, vis_w=0.0, cap=None):
		"""Cette méthode permet de relever les bouts, de régler la rotation vers le repos, puis le poignet ; top_x : x à
		l'écran de l'anneau au haut de la tenue (None : celui de la S3) ; chord_w : poids de l'écart du bout du bras à sa
		corde (du haut de la tenue au repos) au-delà de HZ_CHORD_TOL (essai écarté : l'anneau sort du bras) ; end_w : poids
		du bout du bras qui repart à droite ou remonte (None : HZ_END_W) ; straight : anneau tenu au x de 5 jusqu'au haut de
		la tenue ; bend : part de la descente (en y) faite tout droit avant d'aller vers la gauche ; vis_w : poids du centre
		du bras visible qui s'écarte de celui de 5 pendant la montée ou va à droite ensuite ; cap : (y0, L), plafond doux de
		l'anneau à l'écran au-dessus de y0 (haut vers y0 − L), le bras ne pouvant garder sa place si le poing monte plus."""
		self.straight, self.bend, self.vis_w, self.cap = straight, bend, vis_w, cap
		self.top_x = HZ_TOP_X if top_x is None else top_x
		self.chord_w = chord_w
		self.end_w = HZ_END_W if end_w is None else end_w
		self.k5, self.lo5 = played(AL_END)
		self.kR, self.loR = played(LAST)
		self.Rh = ortho(REF_HOLD)
		self.grip, _ = gc_mod.grip_ec(RIG)
		self.ring_s3(0.0)  # relève le haut de la tenue et la corde de la descente
		k_prev = played(AL_END - H)[0]
		self.om5 = Rotation.from_matrix(self.k5[:3, :3] @ k_prev[:3, :3].T).as_rotvec() / H  # vitesse de l'aller (rad / image)
		self.r_end = Rotation.from_matrix(self.Rh @ self.k5[:3, :3].T).as_rotvec()
		self.t1 = turn_end
		self.a, self.b = rot
		self.clock = clock
		self.rest = max(self.b, 29.0 if clock == "ref" else 28.0)
		if clock == "ref":
			# part du trajet de l'anneau (S3, 18 → 28) donnée au rythme du poing de la réf. (18 → 29)
			ts = np.arange(T0, 28.0 + 1e-9, H)
			pts = np.array([self.ring_s3(float(t)) for t in ts])
			arc = np.r_[0.0, np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))]
			self.arc_ts, self.arc = ts, arc / arc[-1]
			v0 = float(np.linalg.norm(self.ring_s3(T0) - self.ring_s3(T0 - H)) / H) / arc[-1]
			self.ref_clock = self._ref_clock(v0)
		self.bv = np.zeros(6)
		self._fit_rot()
		self._fit_wrist()

	def _ref_clock(self, v0):
		"""Cette méthode permet de donner la part du trajet de l'anneau à l'instant t, au rythme du poing de la réf."""
		ks = sorted(REF_POS)
		xs, ys = np.array(ks, float), np.array([REF_POS[k] for k in ks])
		d = PchipInterpolator(xs, ys).derivative()(xs)
		d[0], d[-1] = v0, 0.0
		f = CubicHermiteSpline(xs, ys, d)
		return lambda t: 0.0 if t <= T0 else (1.0 if t >= REST else float(np.clip(f(t), 0.0, 1.0)))

	@staticmethod
	def ring_raw(t):
		"""Cette méthode permet de donner l'anneau de la S3 (repère caméra) à l'instant t, tel quel."""
		return bp.point(played(t)[0], KP.ring)

	def _ymap(self, y):
		"""Cette méthode permet d'appliquer le plafond doux au y à l'écran de l'anneau (pente 1 sous y0, tend vers y0 − L)."""
		if self.cap is None or y >= self.cap[0]:
			return y
		y0, L = self.cap
		return y0 + L * math.tanh((y - y0) / L)

	def ring_s3(self, t):
		"""Cette méthode permet de donner l'anneau à l'instant t : trajet de la S3 jusqu'au haut de la tenue (y le plus haut à
		l'écran), puis descente en ligne droite à l'écran jusqu'au repos (corde), au rythme de la descente en y de la S3 ;
		la profondeur reste celle de la S3."""
		p = self.ring_raw(t)
		if getattr(self, "_line", None) is None:
			ts = np.arange(6.0, 16.0 + 1e-9, H)
			ys = [float(ae.screen(self.ring_raw(float(u)))[1]) for u in ts]
			t_top = float(ts[int(np.argmin(ys))])
			top = np.array(ae.screen(self.ring_raw(t_top)), float)
			x_s3 = float(top[0])
			if self.straight:
				top[0] = float(ae.screen(self.ring_raw(AL_END))[0])
				top[1] = self._ymap(float(top[1]))
			elif self.top_x is not None:
				top[0] = self.top_x
			self._line = (t_top, top, ae.screen(self.ring_raw(LAST)), x_s3)
			print("descente droite : haut de la tenue à", t_top, "anneau", np.round(top, 3), "(S3 :", round(x_s3, 3), ") repos", np.round(self._line[2], 3))
		t_top, top, rest, x_s3 = self._line
		if t <= (AL_END if self.straight else HZ_SHIFT_FROM):
			return p
		q = p.copy()
		if t <= t_top and self.straight:
			x = top[0]  # montée tout droit : x de 5 tenu
		elif t <= t_top:
			# fin de la montée (hors champ pour l'anneau) : décalage progressif vers le haut de la tenue choisi
			x = float(ae.screen(p)[0]) + (top[0] - x_s3) * smooth_step((t - HZ_SHIFT_FROM) / (t_top - HZ_SHIFT_FROM))
		else:
			y = self._ymap(float(ae.screen(p)[1]))
			u = (y - top[1]) / (rest[1] - top[1])
			if self.bend is not None:
				# tout droit vers le bas, puis vers la gauche de plus en plus (arrivée au repos en allant à gauche)
				u = 0.0 if u <= self.bend else ((u - self.bend) / (1.0 - self.bend)) ** 2
			x = top[0] + (rest[0] - top[0]) * u
		q[0] = (x - 0.5) * (-p[2]) * 2 * 16 / 9
		if self.cap is not None:
			q[1] = (0.5 - self._ymap(float(ae.screen(p)[1]))) * 2 * (-p[2])
		return q

	def ring(self, t):
		"""Cette méthode permet de donner la place de l'anneau à l'instant t : trajet de la S3, au rythme choisi."""
		if self.clock != "ref" or t <= T0:
			return self.ring_s3(min(t, LAST))
		u = self.ref_clock(t)
		return self.ring_s3(float(np.interp(u, self.arc, self.arc_ts)))

	def orient(self, t, bv=None):
		"""Cette méthode permet de donner l'orientation du couteau : aller de la S3 jusqu'à 5, passage (hors champ, vitesse
		de l'aller reprise) à l'orientation de la réf., tenue, puis une seule rotation (Slerp corrigé) vers le repos."""
		if t <= AL_END:
			return played(t)[0][:3, :3]
		R5 = self.k5[:3, :3]
		if t < self.t1:
			T = self.t1 - AL_END
			s = (t - AL_END) / T
			h10, h01 = s**3 - 2 * s * s + s, -2 * s**3 + 3 * s * s
			r = h10 * T * self.om5 + h01 * self.r_end
			return Rotation.from_rotvec(r).as_matrix() @ R5
		if t <= self.a:
			return self.Rh
		if t >= self.b:
			return self.kR[:3, :3]
		s = smooth_step((t - self.a) / (self.b - self.a))
		bv = self.bv if bv is None else bv
		v = Rotation.from_matrix(self.Rh.T @ self.kR[:3, :3]).as_rotvec()
		bump = bv[:3] * 4 * s * (1 - s) + bv[3:] * 10.4 * s * (1 - s) * (1 - 2 * s)
		return Rotation.from_rotvec(bump).as_matrix() @ self.Rh @ Rotation.from_rotvec(v * s).as_matrix()

	def knife(self, t, bv=None):
		"""Cette méthode permet de donner le couteau à l'instant t : orientation, anneau à sa place."""
		if t <= AL_END:
			return played(t)[0]
		R = self.orient(t, bv)
		return bp.frame(R, self.ring(t) - R @ KP.ring)

	def _fit_rot(self):
		"""Cette méthode permet de régler la cloche et le S de la rotation vers le repos : manche qui ne tourne que vers la
		gauche à l'écran et sans pointe de vitesse, pointe qui ne fait que revenir de l'horizon (profondeur), rotation
		restante qui ne fait que baisser, une seule bosse de vitesse."""
		from scipy.optimize import least_squares

		ts = np.arange(self.a, self.b + 1e-9, H)

		def res(bv):
			"""Cette méthode permet de mesurer les retours en arrière de la rotation pour des réglages bv."""
			out, prev, ws, Rp = [], None, [], None
			for t in ts:
				k = self.knife(float(t), bv)
				a, _, _ = screen_measures(k)
				ring, tip = bp.point(k, KP.ring), bp.point(k, KP.tip)
				d = float(ring[2] - tip[2])
				rk = math.degrees(Rotation.from_matrix(self.kR[:3, :3] @ k[:3, :3].T).magnitude())
				if Rp is not None:
					ws.append(math.degrees(Rotation.from_matrix(k[:3, :3] @ Rp.T).magnitude()))
				Rp = k[:3, :3]
				if prev is not None:
					pa, pd, prk = prev
					out += [max(0.0, wrap(a - pa)) * 3.0, max(0.0, abs(wrap(a - pa)) - POLE_Q) * 1.5, max(0.0, d - pd) * 40.0, max(0.0, rk - prk) / 2.0]
				prev = (a, d, rk)
			m = int(np.argmax(ws))
			out += [max(0.0, ws[j - 1] - ws[j]) * 5.0 for j in range(1, m + 1)]
			out += [max(0.0, ws[j] - ws[j - 1]) * 5.0 for j in range(m + 1, len(ws))]
			return np.r_[np.array(out), bv * 2.0]

		c0 = float(np.sum(res(np.zeros(6)) ** 2) / 2)
		sol = least_squares(res, np.zeros(6), diff_step=1e-2, max_nfev=200)
		self.bv = sol.x
		print("rotation : coût", round(c0, 2), "->", round(float(sol.cost), 2), "réglages", np.round(sol.x, 3))

	def arm(self, k, w):
		"""Cette méthode permet de placer l'avant-bras porté par le couteau k et le poignet w = (pli, déviation) en degrés."""
		return jf.wrist_arm(k, self.grip, math.radians(w[0]), math.radians(w[1]))

	def wrist_of(self, k, lo):
		"""Cette méthode permet de retrouver le poignet (pli, déviation) qui place l'avant-bras lo sur le couteau k."""
		from scipy.optimize import least_squares

		res = lambda w: np.r_[(self.arm(k, w)[:3, :3] - lo[:3, :3]).ravel() * 10, self.arm(k, w)[:3, 3] - lo[:3, 3]]  # noqa: E731
		sol = least_squares(res, np.zeros(2))
		return sol.x, float(np.abs(res(sol.x)).max())

	RING_IN_FRAME = False  # Q : le seuil de l'anneau hors du bras ne vaut que quand l'anneau est dans le cadre

	def ring_pen(self, fm, k):
		"""Cette méthode permet de donner la pénalité de l'anneau hors du bras au-delà de RING_FIT ; nulle quand l'anneau est
		hors du cadre 16:9 si la variante le demande (RING_IN_FRAME)."""
		if self.RING_IN_FRAME:
			x, y = ae.screen(bp.point(k, KP.ring))
			if not (0.0 <= x <= 1.0 and 0.0 <= y <= 1.0):
				return 0.0
		return max(0.0, fm["anneau_hors"] - RING_FIT) * 400.0

	def arm_target(self, t):
		"""Cette méthode permet de donner le grand axe visible du bras visé à partir de 18 : la manche de la réf. ramenée de
		HZ_A18 (18) au grand axe du repos (28), au rythme de la réf."""
		ks = sorted(REF_SLEEVE)
		f = PchipInterpolator(ks, [(REF_SLEEVE[k] - REF_SLEEVE[28]) / (REF_SLEEVE[18] - REF_SLEEVE[28]) for k in ks])
		tt = min(max(t, 18.0), 28.0)
		if self.clock == "ref":
			tt = 18.0 + (tt - 18.0) * 10.0 / 11.0 if t < 29.0 else 28.0
		return self.ax_rest + (HZ_A18 - self.ax_rest) * float(f(tt))

	def _terms(self, t, k, lo, ax, axp, Rp, wp):
		"""Cette méthode permet de donner les écarts d'une pose du bras : coude et coupe hors du cadre, seuils de la prise,
		grand axe visé (dès 18) et qui ne remonte pas, accélération angulaire du bras."""
		fm = at.frame_measures(G, k, lo)
		wr = Rotation.from_matrix(lo[:3, :3] @ Rp.T).as_rotvec()
		out = [
			jf.frame_penalty(lo) * 2000.0,
			max(0.0, 0.55 - fm["axe_dans_bras"]) * 100.0,
			self.ring_pen(fm, k),
			fm["lame_dans_bras"] * LAME_W,
		]
		if t >= 18.0:
			out += [(ax - self.arm_target(t)) / HZ_ARM_W, max(0.0, ax - axp + 0.05) * MONO]
		else:
			out += [0.0, 0.0]
		out += list(np.degrees(wr - wp) * SMOOTH)
		return np.array(out), wr

	def _fit_wrist(self):
		"""Cette méthode permet de régler le poignet : départ choisi sur une grille (programmation dynamique), puis d'un seul
		coup sur toute la piste en splines cubiques (nœuds HZ_KNOTS), poignet de la S3 et sa vitesse à 5, poignet du repos à
		vitesse nulle au repos ; le bout du bras ne repart jamais à droite ni ne remonte après le haut de la tenue."""
		from scipy.interpolate import CubicSpline
		from scipy.optimize import least_squares

		self.ax_rest = arm_axis_smooth(self.loR)
		self.w5, e5 = self.wrist_of(self.k5, self.lo5)
		w5b, _ = self.wrist_of(played(AL_END - H)[0], played(AL_END - H)[1])
		self.dw5 = (self.w5 - w5b) / H
		self.wR, eR = self.wrist_of(self.kR, self.loR)
		print("poignet à 5 :", np.round(self.w5, 2), f"(écart {e5:.1e}), au repos :", np.round(self.wR, 2), f"(écart {eR:.1e})")
		self.ts = [round(float(t), 2) for t in np.arange(AL_END + H, self.rest + 1e-9, H)]
		self.knives = {t: self.knife(t) for t in self.ts}
		lo_prev = played(AL_END - H)[1]
		Rp, wp = self.lo5[:3, :3], Rotation.from_matrix(self.lo5[:3, :3] @ lo_prev[:3, :3].T).as_rotvec()
		self.w_arm5 = wp.copy()
		knots = [k for k in HZ_KNOTS if AL_END < k < self.rest and not self.in_hold(k)]
		dp = self._dp_wrist(knots)
		x0 = np.concatenate([dp[k] for k in knots])

		def make(x):
			"""Cette méthode permet de faire les splines du poignet depuis les valeurs aux nœuds."""
			xs = [self.sigma(u) for u in [AL_END] + knots + [self.rest]]
			vals = np.vstack([self.w5, x.reshape(-1, 2), self.wR])
			return CubicSpline(xs, vals, bc_type=((1, self.dw5), (1, np.zeros(2))))

		def res_all(x):
			"""Cette méthode permet de mesurer les écarts de tout le trajet du poignet pour des valeurs aux nœuds x."""
			sp = make(x)
			out = []
			axp = arm_axis_smooth(self.lo5) or 0.0
			Rp, wp = self.lo5[:3, :3], self.w_arm5
			endp = ae.screen(pf.fist_end(self.lo5))
			end_rest = np.array(ae.screen(pf.fist_end(self.loR)), float)
			top_end = None
			for t in self.ts:
				k = self.knives[t]
				w = sp(self.sigma(t))
				lo = self.arm(k, w)
				ax = arm_axis_smooth(lo) or 0.0
				terms, wr = self._terms(t, k, lo, ax, axp, Rp, wp)
				out.extend(terms)
				out += [max(0.0, abs(w[0]) - PLI) * 20.0, max(0.0, abs(w[1]) - DEV) * 20.0]
				out += self._vis_terms(t, lo)
				end = ae.screen(pf.fist_end(lo))
				if abs(t - self.t_top()) < 1e-9:
					top_end = np.array(end, float)
				if t > self.t_top() + 1e-9:
					out += [max(0.0, end[0] - endp[0]) * self.end_w, max(0.0, endp[1] - end[1]) * self.end_w]
					d = end_rest - top_end
					dev = float((np.array(end) - top_end) @ np.array([-d[1], d[0]]) / max(float(np.linalg.norm(d)), 1e-9))
					out.append(max(0.0, abs(dev) - HZ_CHORD_TOL) * self.chord_w)
				else:
					out += [0.0, 0.0, 0.0]
				Rp, wp, axp, endp = lo[:3, :3], wr, ax, end
			return np.array(out)

		self.spline = make(x0)
		c0 = float(np.sum(res_all(x0) ** 2) / 2)
		sol = least_squares(res_all, x0, max_nfev=int(os.environ.get("STAB_NFEV", "60")))
		self.spline = make(sol.x)
		print("poignet global : coût", round(c0, 2), "->", round(float(sol.cost), 2))
		for kn, v in zip(knots, sol.x.reshape(-1, 2)):
			print(f"  nœud {kn:5.2f} pli {v[0]:6.1f} dév {v[1]:6.1f}")

	def _vis_terms(self, t, lo):
		"""Cette méthode permet de mesurer, pour le centre du bras visible à t : écart à celui de 5 au-delà de HZ_VIS_TOL
		pendant la montée et la tenue, pas vers la droite ensuite (par rapport au quart précédent)."""
		if not self.vis_w:
			return []
		c = arm_centroid_smooth(lo)
		if c is None:
			self._vis_prev = None
			return [0.0, 0.0]
		if not hasattr(self, "_vis5"):
			self._vis5 = arm_centroid_smooth(self.lo5)[0]
		straight = abs(float(ae.screen(self.ring(t))[0]) - self._line[1][0]) < 1e-6  # montée, tenue et descente tout droit
		dev = max(0.0, abs(c[0] - self._vis5) - HZ_VIS_TOL) * self.vis_w if straight else 0.0
		prev = getattr(self, "_vis_prev", None)
		right = max(0.0, c[0] - prev) * self.vis_w if prev is not None and t > self.t_top() else 0.0
		self._vis_prev = c[0] if t < self.rest - 1e-9 else None
		return [dev, right]

	def _dp_wrist(self, knots, step=2.5):
		"""Cette méthode permet de choisir un départ du poignet aux nœuds par programmation dynamique sur une grille (pli,
		déviation) : coût de nœud = seuils de la prise, coude et coupe hors du cadre, grand axe visé (dès 18) ; coût d'arête
		= saut du poignet, plus bout du bras qui repart à droite ou remonte après le haut de la tenue ; poignet de la S3 à 5
		et du repos au bout."""
		P = np.arange(-PLI, PLI + 1e-9, step)
		D = np.arange(-DEV, DEV + 1e-9, step)
		grid = np.array([(p, d) for p in P for d in D])
		node, ends = [], []
		for kn in knots:
			k = self.knife(kn)
			c = np.empty(len(grid))
			e = np.empty((len(grid), 2))
			for i, w in enumerate(grid):
				lo = self.arm(k, w)
				e[i] = ae.screen(pf.fist_end(lo))
				fm = at.frame_measures(G, k, lo)
				pen = jf.frame_penalty(lo) * 400.0
				pen += max(0.0, 0.55 - fm["axe_dans_bras"]) * 100.0 + self.ring_pen(fm, k)
				pen += fm["lame_dans_bras"] * LAME_W
				cost = pen * pen
				if self.vis_w and abs(float(ae.screen(self.ring(kn))[0]) - self._line[1][0]) < 1e-6:
					cc = arm_centroid_smooth(lo)
					if not hasattr(self, "_vis5"):
						self._vis5 = arm_centroid_smooth(self.lo5)[0]
					if cc is not None:
						cost += (max(0.0, abs(cc[0] - self._vis5) - HZ_VIS_TOL) * self.vis_w) ** 2
				if kn >= self.ARM_FROM:
					ax = arm_axis_smooth(lo)
					cost += 1e4 if ax is None else ((ax - self.arm_target(kn)) / HZ_ARM_W) ** 2
				cost += self._dp_extra(kn, lo)
				c[i] = cost
			node.append(c)
			ends.append(e)
			print(f"  grille {kn:5.2f} : admissibles {int((c < 1.0).sum())}, meilleur {c.min():.2f}")
		xs = [self.sigma(u) for u in [AL_END] + knots + [self.rest]]

		def edge(wa, wb, dt):
			"""Cette méthode permet de donner le coût d'un saut du poignet de wa à wb en dt images."""
			return ((np.linalg.norm(wb - wa, axis=-1) / dt) / 4.0) ** 2

		acc = edge(np.array(self.w5)[None], grid, xs[1] - xs[0]) + node[0]
		back = []
		for j in range(1, len(knots)):
			dt = xs[j + 1] - xs[j]
			tot = acc[:, None] + edge(grid[:, None, :], grid[None, :, :], dt)
			if knots[j] > self.t_top() + 1e-9:
				ea, eb = ends[j - 1][:, None, :], ends[j][None, :, :]
				tot = tot + (np.maximum(0.0, eb[..., 0] - ea[..., 0]) * self.end_w) ** 2 + (np.maximum(0.0, ea[..., 1] - eb[..., 1]) * self.end_w) ** 2
			arg = np.argmin(tot, axis=0)
			back.append(arg)
			acc = tot[arg, np.arange(len(grid))] + node[j]
		acc = acc + edge(grid, np.array(self.wR)[None], xs[-1] - xs[-2])
		i = int(np.argmin(acc))
		path = [i]
		for arg in reversed(back):
			i = int(arg[i])
			path.append(i)
		path.reverse()
		out = {kn: grid[i].copy() for kn, i in zip(knots, path)}
		print("poignet, programmation dynamique :", {kn: tuple(np.round(v, 1)) for kn, v in out.items()})
		return out

	def _dp_extra(self, t, lo):
		"""Cette méthode permet d'ajouter un coût de nœud propre à une variante (aucun ici)."""
		return 0.0

	def wrist(self, t):
		"""Cette méthode permet de donner le poignet (pli, déviation) à l'instant t."""
		return np.asarray(self.spline(self.sigma(min(max(t, AL_END), self.rest))))

	def sigma(self, t):
		"""Cette méthode permet de donner l'horloge du poignet (images) : le temps lui-même ; une variante à tenue figée
		l'arrête pendant la tenue, pour que le poignet n'y bouge pas."""
		return t

	def in_hold(self, t):
		"""Cette méthode permet de dire si t tombe dans une tenue figée (aucune ici)."""
		return False

	def t_top(self):
		"""Cette méthode permet de donner l'instant à partir duquel le bout du bras ne doit plus aller à droite ni remonter."""
		return self._line[0]

	def __call__(self, t):
		"""Cette méthode permet de donner (couteau, avant-bras) à l'instant t (images)."""
		if t <= AL_END:
			return played(t)
		if t >= self.rest:
			return self.kR, self.loR
		k = self.knife(t)
		return k, self.arm(k, self.wrist(t))


# Étape 1c : fin de montée sans à-coup vers la droite. Base Horizon, début du décalage (ts) et haut de la tenue (te), où
# la pose rejoint la base, inchangée ensuite.
MONTEE_VARIANTS = {"E3": {"base": "E2", "ts": 4.0, "te": 10.0}}


class Montee:
	"""Cette classe permet de construire E3 (E'') : la pose de la base (aller de la S3, puis E2) décalée d'un bloc en x
	caméra de ts au haut de la tenue, pour que le centre de la partie visible du bras aille toujours à droite, à vitesse
	qui décroît en continu jusqu'à s'annuler au haut de la tenue, au lieu du « gauche puis droite » de 5 à 10."""

	def __init__(self, base, ts=4.0, te=10.0):
		"""Cette méthode permet de relever, sur la base, le centre du bras et sa vitesse à ts, son centre au haut de la
		tenue, puis l'exposant du profil de vitesse v0 (1 - s)^p qui y mène."""
		self.base, self.ts, self.te, self.rest = base, ts, te, base.rest
		cx = lambda t: arm_centroid_smooth(base(t)[1])[0]  # noqa: E731
		self.x0, self.x1 = cx(ts), cx(te)
		self.v0 = (self.x0 - cx(ts - H)) / H
		self.p = self.v0 * (te - ts) / (self.x1 - self.x0) - 1.0
		self._dx = {}
		print(f"montée : centre du bras {self.x0:.3f} (v {self.v0:.4f} / image) → {self.x1:.3f} à {te:g}, exposant {self.p:.2f}")

	def target(self, t):
		"""Cette méthode permet de donner le x visé du centre de la partie visible du bras à l'instant t."""
		s = (t - self.ts) / (self.te - self.ts)
		return self.x0 + (self.x1 - self.x0) * (1.0 - (1.0 - s) ** (self.p + 1.0))

	@staticmethod
	def shifted(m, dx):
		"""Cette méthode permet de décaler une pose (matrice 4×4) de dx en x caméra."""
		m = m.copy()
		m[0, 3] += dx
		return m

	def dx(self, t):
		"""Cette méthode permet de trouver (Brent) le décalage en x caméra qui met le centre du bras sur la cible à t."""
		from scipy.optimize import brentq

		key = round(t, 4)
		if key not in self._dx:
			lo, g = self.base(t)[1], self.target(t)
			f = lambda d: arm_centroid_smooth(self.shifted(lo, d))[0] - g  # noqa: E731
			a, b = -0.05, 0.05
			while f(b) < 0:
				b += 0.05
			while f(a) > 0:
				a -= 0.05
			self._dx[key] = brentq(f, a, b, xtol=1e-7)
		return self._dx[key]

	def __call__(self, t):
		"""Cette méthode permet de donner (couteau, avant-bras) à l'instant t (images)."""
		k, lo = self.base(t)
		if not (self.ts < t < self.te):
			return k, lo
		d = self.dx(t)
		return self.shifted(k, d), self.shifted(lo, d)


# Étape 1c, retour 1 : variante F. Anneau à 6 au plus RING6, dérive de l'anneau de 4 à 6 au plus DRIFT (réf. : gant
# +0,032), poids de la plus forte reprise de vitesse (par quart²) face au pas maximal par image.
MONTEE_F = {"ring6": 0.80, "drift": 0.06, "rise_w": 3.0}


class MonteeF(Montee):
	"""Cette classe permet de construire F : même décalage d'un bloc que E3, mais choisi par optimisation (SLSQP) pour le
	plus petit pas maximal par image du bras visible (4 → 10) et de l'anneau tant qu'il est visible, l'anneau sortant
	du cadre près de la réf. (x à 6, dérive de 4 à 6 bornés) ; le bras visible ne recule pas, sa vitesse ne fait que
	décroître de 6 à 10 et s'annule au haut de la tenue, et les reprises de vitesse sont pénalisées."""

	def __init__(self, base, ts=4.0, te=10.0, ring6=0.80, drift=0.06, rise_w=3.0):
		"""Cette méthode permet de relever, quart par quart, centre du bras et anneau sur une grille de décalages, puis de
		régler les décalages."""
		self.base, self.ts, self.te, self.rest = base, ts, te, base.rest
		self.ring6, self.drift, self.rise_w = ring6, drift, rise_w
		self.tt = [round(float(t), 2) for t in np.arange(ts + H, te - H + 1e-9, H)]
		self.grid = np.arange(-0.5, 3.6, 0.02)
		self.tab_bc, self.tab_rx, self.tab_fp, self.ry, self.fixed = [], [], [], {}, {}
		for t in self.tt:
			k, lo = base(t)
			self.tab_bc.append([(arm_centroid_smooth(self.shifted(lo, d)) or (1.05, 0.0))[0] for d in self.grid])
			self.tab_fp.append([jf.frame_penalty(self.shifted(lo, d)) for d in self.grid])
			ring = bp.point(k, KP.ring)
			self.tab_rx.append([float(ae.screen(ring + np.array([d, 0.0, 0.0]))[0]) for d in self.grid])
			self.ry[t] = float(ae.screen(ring)[1])
		for t in list(np.arange(ts - 1.0, ts + 1e-9, H)) + list(np.arange(te, te + 1.0 + 1e-9, H)):
			t = round(float(t), 2)
			k, lo = base(t)
			ring = ae.screen(bp.point(k, KP.ring))
			self.fixed[t] = (arm_centroid_smooth(lo)[0], float(ring[0]))
			self.ry[t] = float(ring[1])
		self.all = sorted(set(self.fixed) | set(self.tt))
		self._fit()

	def _series(self, x):
		"""Cette méthode permet de donner centre du bras et x de l'anneau à chaque quart pour les décalages x."""
		bc, rx = {}, {}
		for i, t in enumerate(self.tt):
			bc[t] = float(np.interp(x[i], self.grid, self.tab_bc[i]))
			rx[t] = float(np.interp(x[i], self.grid, self.tab_rx[i]))
		for t, (b, r) in self.fixed.items():
			bc[t], rx[t] = b, r
		return bc, rx

	def steps(self, x):
		"""Cette méthode permet de donner les pas par image (glissants au quart) du bras visible de ts à te et de l'anneau
		tant qu'il est visible."""
		bc, rx = self._series(x)
		ts_ = [t for t in self.all if self.ts <= t and round(t + 1, 2) <= self.te]
		sb = [bc[round(t + 1, 2)] - bc[t] for t in ts_]
		sr = [rx[round(t + 1, 2)] - rx[t] for t in ts_ if self.ry[t] >= 0 and self.ry[round(t + 1, 2)] >= 0]
		return np.array(sb), np.array(sr)

	def _fit(self):
		"""Cette méthode permet de régler les décalages : pas maximal z, plus forte reprise de vitesse r, lissé du décalage."""
		from scipy.optimize import minimize

		def objective(v):
			"""Cette méthode permet de mesurer le coût : pas maximal, reprise de vitesse, lissé."""
			d = np.r_[0.0, 0.0, v[:-2], 0.0, 0.0]
			return v[-2] + self.rise_w * v[-1] + 2e-4 * float(np.sum(np.diff(d, 2) ** 2))

		def cons(v):
			"""Cette méthode permet de donner les contraintes (>= 0) de la montée."""
			x, z, r = v[:-2], v[-2], v[-1]
			sb, sr = self.steps(x)
			bc, rx = self._series(x)
			out = list(z - np.abs(sb)) + list(z - np.abs(sr))
			out += [self.ring6 - rx[6.0], self.drift - (rx[6.0] - rx[self.ts])]
			out += list(np.diff([bc[t] for t in self.all if self.ts <= t <= self.te]))
			v6 = [bc[round(t + H, 2)] - bc[t] for t in self.all if 6.0 <= t and t + H <= self.te]
			out += list(np.array(v6[:-1]) - np.array(v6[1:]))
			out += list(np.diff([rx[t] for t in self.all if self.ts <= t <= self.te and self.ry[t] >= 0]))
			vb = np.diff([bc[t] for t in self.all if self.ts - H <= t <= self.te])
			vr = np.diff([rx[t] for t in self.all if self.ts - H <= t <= self.te and self.ry[t] >= 0])
			out += list(r - np.diff(vb)) + list(r - np.diff(vr))
			out.append(0.002 - (bc[self.te] - bc[round(self.te - H, 2)]))
			out += [-float(np.interp(x[i], self.grid, self.tab_fp[i])) * 100 for i in range(len(self.tt))]  # coude et coupe hors du cadre
			return np.array(out)

		sol = minimize(objective, np.r_[np.zeros(len(self.tt)), 0.1, 0.05], constraints=[{"type": "ineq", "fun": cons}], method="SLSQP", options={"maxiter": 500, "ftol": 1e-9})
		self.x = sol.x[:-2]
		sb, sr = self.steps(self.x)
		print(f"montée F : {sol.message} ; contrainte la plus tendue {float(cons(sol.x).min()):.1e} ; pas max bras {np.abs(sb).max():.3f}, anneau visible {np.abs(sr).max():.3f}")

	def dx(self, t):
		"""Cette méthode permet de donner le décalage à l'instant t (linéaire entre les quarts réglés, nul aux bouts)."""
		xs = [self.ts] + self.tt + [self.te]
		return float(np.interp(t, xs, np.r_[0.0, self.x, 0.0]))


# Étape 1e : variante J. Montée de la publiée tenue sur la ligne x de 5, ralentie de STOP_A sur STOP_D images (arrêt
# juste après la sortie entière du couteau), pose figée, puis raccord à la descente de H de JOIN_A à JOIN_B.
ARRET_J = {
	"stop_a": float(os.environ.get("STAB_J_STOP_A", "6.0")),
	"stop_d": float(os.environ.get("STAB_J_STOP_D", "2.0")),
	"join": (float(os.environ.get("STAB_J_JOIN_A", "12.0")), float(os.environ.get("STAB_J_JOIN_B", "16.5"))),
}


class Arret:
	"""Cette classe permet de construire J : montée de la publiée (couteau et bras d'un bloc, décalés en x caméra pour que
	l'anneau reste sur la ligne de 5), ralentie jusqu'à l'arrêt juste après la sortie du couteau, tenue figée, puis passage
	en douceur (avant-bras en Slerp autour du poing, poignet interpolé, couteau porté) à la descente de H, inchangée ensuite."""

	def __init__(self, base, stop_a=6.25, stop_d=2.0, join=(12.0, 16.5)):
		"""Cette méthode permet de relever la pose figée (fin de la montée ralentie) et son poignet."""
		self.base, self.rest = base, base.rest
		self.a, self.d = stop_a, stop_d
		self.t_stop = stop_a + stop_d
		self.ja, self.jb = join
		self.x_line = float(ae.screen(bp.point(played(AL_END)[0], KP.ring))[0])
		self.frozen = self._montee(self.t_stop)
		self.w_frozen, err = base.wrist_of(*self.frozen)
		print(f"arrêt : temps publié {self.tau(self.t_stop):.3f} atteint à {self.t_stop:g}, poignet figé {np.round(self.w_frozen, 2)} (écart {err:.1e})")

	def tau(self, t):
		"""Cette méthode permet de donner le temps de la publiée joué à t : tel quel, puis ralenti (vitesse 1 → 0 sans à-coup)."""
		if t <= self.a:
			return t
		s = min((t - self.a) / self.d, 1.0)
		return self.a + self.d * (s - s**3 + s**4 / 2)

	def _montee(self, t):
		"""Cette méthode permet de donner la pose de la publiée au temps ralenti, décalée en x caméra (anneau sur la ligne)."""
		k, lo = played(self.tau(t))
		p = bp.point(k, KP.ring)
		dx = (self.x_line - 0.5) * (-p[2]) * 2 * 16 / 9 - p[0]
		return Montee.shifted(k, dx), Montee.shifted(lo, dx)

	def __call__(self, t):
		"""Cette méthode permet de donner (couteau, avant-bras) à l'instant t (images)."""
		if t <= AL_END:
			return played(t)
		if t <= self.t_stop:
			return self._montee(t)
		if t <= self.ja:
			return self.frozen
		if t >= self.jb:
			return self.base(t)
		s = smooth_step((t - self.ja) / (self.jb - self.ja))
		lf, (_, lh) = self.frozen[1], self.base(t)
		R = Slerp([0.0, 1.0], Rotation.from_matrix([lf[:3, :3], lh[:3, :3]]))(s).as_matrix()
		end = pf.fist_end(lf) * (1 - s) + pf.fist_end(lh) * s
		lo = bp.frame(R, end + R[:, 1] * pf.LOWER_PIECE / 2)
		w = self.w_frozen * (1 - s) + self.base.wrist(t) * s
		return lo @ np.linalg.inv(self.base.arm(np.eye(4), w)), lo


# Étape 1e, retour 1 : variante K. Montée de H ralentie de STOP_A sur STOP_D images (arrêt dès que l'anneau et le poing
# ont passé le bord haut), orientation de l'arrêt tenue jusqu'à la rotation vers le repos, descente de H depuis ce haut
# (départ en douceur sur JOIN images, au moment où l'anneau de H repasse par cette hauteur).
MAIN_K = {
	"stop_a": float(os.environ.get("STAB_K_STOP_A", "6.0")),
	"stop_d": float(os.environ.get("STAB_K_STOP_D", "1.5")),
	"join": float(os.environ.get("STAB_K_JOIN", "1.5")),
}


class MainHaute(Horizon):
	"""Cette classe permet de construire K : montée de H (anneau sur la ligne) ralentie jusqu'à l'arrêt dès que la main a
	passé le bord haut, tenue figée (couteau, et poignet par une horloge arrêtée), puis descente de H depuis ce haut, sans
	rotation avant celle vers le repos (orientation de l'arrêt tenue), poignet réglé sur toute la piste."""

	def __init__(self, stop_a=6.0, stop_d=1.5, join=1.5, **hz):
		"""Cette méthode permet de fixer l'arrêt (temps de H atteint, instant de l'arrêt) puis de construire comme H."""
		self.ka, self.kd, self.kj = stop_a, stop_d, join
		self.tau_end, self.t_stop = stop_a + stop_d / 2, stop_a + stop_d
		self._top, self._td = None, None
		super().__init__(**hz)

	def tau(self, t):
		"""Cette méthode permet de donner le temps de H joué à t : tel quel, puis ralenti (vitesse 1 → 0 sans à-coup)."""
		if t <= self.ka:
			return t
		s = min((t - self.ka) / self.kd, 1.0)
		return self.ka + self.kd * (s - s**3 + s**4 / 2)

	def _fit_rot(self):
		"""Cette méthode permet de prendre pour tenue l'orientation de H à l'arrêt, puis de régler la rotation vers le repos."""
		self.Rh = Horizon.orient(self, self.tau_end)
		super()._fit_rot()

	def orient(self, t, bv=None):
		"""Cette méthode permet de donner l'orientation : montée de H ralentie, puis celle de l'arrêt jusqu'à la rotation."""
		if AL_END < t <= self.t_stop:
			return Horizon.orient(self, self.tau(t))
		if self.t_stop < t <= self.a:
			return self.Rh
		return Horizon.orient(self, t, bv)

	def _screen_ring(self, p):
		"""Cette méthode permet de donner (x, y) à l'écran d'un point du repère caméra."""
		return np.array(ae.screen(p), float)

	def t_down(self):
		"""Cette méthode permet de donner l'instant où l'anneau de H repasse, en descendant, par la hauteur de l'arrêt."""
		if self._td is None:
			self._top = Horizon.ring(self, self.tau_end)
			y0 = self._screen_ring(self._top)[1]
			f = lambda t: self._screen_ring(Horizon.ring(self, t))[1] - y0  # noqa: E731
			a = 10.0
			while f(a + H) < 0:
				a += H
			from scipy.optimize import brentq

			self._td = brentq(f, a, a + H, xtol=1e-6) if f(a) < 0 else a
			print(f"arrêt : temps de H {self.tau_end:g} atteint à {self.t_stop:g}, anneau {np.round(self._screen_ring(self._top), 3)}, descente à {self._td:.3f}")
		return self._td

	def x_of_y(self, y):
		"""Cette méthode permet de donner le x de la ligne de descente de H à la hauteur y (tout droit, puis à gauche)."""
		_, top, rest, _ = self._line
		u = (y - top[1]) / (rest[1] - top[1])
		if self.bend is not None:
			u = 0.0 if u <= self.bend else ((u - self.bend) / (1.0 - self.bend)) ** 2
		return top[0] + (rest[0] - top[0]) * u

	def ring(self, t):
		"""Cette méthode permet de donner l'anneau : montée de H ralentie, tenue, puis départ en douceur vers la descente de H."""
		if t <= AL_END:
			return Horizon.ring(self, t)
		if t <= self.t_stop:
			return Horizon.ring(self, self.tau(t))
		td = self.t_down()
		if t <= td:
			return self._top
		h = Horizon.ring(self, t)
		if t >= td + self.kj:
			return h
		s = smooth_step((t - td) / self.kj)
		st, sh = self._screen_ring(self._top), self._screen_ring(h)
		y = st[1] + (sh[1] - st[1]) * s
		z = self._top[2] + (h[2] - self._top[2]) * s
		return np.array([(self.x_of_y(y) - 0.5) * (-z) * 2 * 16 / 9, (0.5 - y) * 2 * (-z), z])

	def sigma(self, t):
		"""Cette méthode permet d'arrêter l'horloge du poignet pendant la tenue."""
		if t <= self.t_stop:
			return t
		td = self.t_down()
		return self.t_stop if t <= td else t - (td - self.t_stop)

	def in_hold(self, t):
		"""Cette méthode permet de dire si t tombe dans la tenue figée."""
		return self.t_stop < t < self.t_down()

	def t_top(self):
		"""Cette méthode permet de faire partir de l'arrêt la règle « le bout du bras ne va plus à droite ni ne remonte »."""
		return self.t_stop


# Variante L (stab-droit, étape 1) : P déplacée d'un bloc en x caméra (couteau et bras ensemble, aucune rotation).
ARM_EXT = float(os.environ.get("STAB_ARM_EXT", "0"))  # rallonge du bras vers l'arrière (stud), au-delà de sa coupe
BLOC_L = {
	"t_line": 5.0,  # l'anneau reste à son x de cette image (ligne de la montée)
	"lead": float(os.environ.get("STAB_L_LEAD", "0.75")),  # départ vers la gauche avant le recroisement de P (images)
	"lag": float(os.environ.get("STAB_L_LAG", "0.75")),  # raccord à P après le recroisement (images)
}


class Bloc:
	"""Cette classe permet de construire L : la piste publiée P, déplacée à chaque instant d'un bloc le long de l'axe x de
	la caméra (couteau et bras ensemble, orientations de P), pour que l'anneau garde le x de l'image 5 jusqu'à rejoindre P."""

	def __init__(self, t_line=5.0, lead=0.75, lag=0.75):
		"""Cette méthode permet de trouver le recroisement de P avec la ligne de la montée et de fixer le raccord (Hermite
		cubique : vitesse nulle au départ, vitesse de P à l'arrivée)."""
		self.t_line = t_line
		self.x_line = self.ring_x(t_line)
		ts = np.arange(T0, 28.0, 0.01)
		xs = np.array([self.ring_x(float(t)) for t in ts])
		i = int(np.argmax(xs < self.x_line))
		self.t_cross = float(ts[i - 1] + (ts[i] - ts[i - 1]) * (xs[i - 1] - self.x_line) / (xs[i - 1] - xs[i]))
		self.t_a = round((self.t_cross - lead) / H) * H
		self.t_b = round((self.t_cross + lag) / H) * H
		e = 0.01
		self.xb = self.ring_x(self.t_b)
		self.vb = (self.ring_x(self.t_b + e) - self.ring_x(self.t_b - e)) / (2 * e)
		self.rest = self.t_b

	@staticmethod
	def ring_x(t):
		"""Cette méthode permet de donner le x à l'écran de l'anneau de P joué à t."""
		k, _ = played(t)
		return float(ae.screen(bp.point(k, KP.ring))[0])

	def target_x(self, t):
		"""Cette méthode permet de donner le x visé de l'anneau : P avant la ligne et après le raccord, la ligne entre les
		deux, Hermite de la ligne vers P sur le raccord."""
		if t <= self.t_line or t >= self.t_b:
			return None
		if t <= self.t_a:
			return self.x_line
		L = self.t_b - self.t_a
		s = (t - self.t_a) / L
		h00, h01, h11 = 2 * s**3 - 3 * s**2 + 1, -2 * s**3 + 3 * s**2, s**3 - s**2
		return h00 * self.x_line + h01 * self.xb + h11 * L * self.vb

	def shift(self, t):
		"""Cette méthode permet de donner le décalage du bloc (stud, axe x de la caméra) qui met l'anneau de P sur le x visé."""
		x = self.target_x(t)
		if x is None:
			return 0.0
		k, _ = played(t)
		r = bp.point(k, KP.ring)
		dxdX = float(ae.screen(r + np.array([1.0, 0.0, 0.0]))[0] - ae.screen(r)[0])  # projection linéaire en X à profondeur fixe
		return (x - float(ae.screen(r)[0])) / dxdX

	def __call__(self, t):
		"""Cette méthode permet de donner (couteau, avant-bras) de L à t : P jouée, translatée du décalage."""
		k, lo = played(t)
		dx = self.shift(t)
		if dx:
			k, lo = k.copy(), lo.copy()
			k[0, 3] += dx
			lo[0, 3] += dx
		return k, lo

	def keys(self):
		"""Cette méthode permet de donner les instants des clés : celles de P hors du décalage, quarts d'image dedans."""
		pk = {round(f["t"] * FPS, 4) for f in PUB["frames"]}
		return sorted({t for t in pk if t <= self.t_line or t >= self.t_b} | {round(self.t_line + H * i, 2) for i in range(int((self.t_b - self.t_line) / H) + 1)})


# Variante M (stab-droit, étape 1c) : L avec la lame réorientée vers l'horizon (orientation de la réf. ajustée à 19,
# celle de E'), anneau de L tenu, bras le plus près de celui de L.
LAME_M = {
	"turn_end": float(os.environ.get("STAB_M_TURN", "9.0")),  # fin du passage de l'orientation de l'aller à celle de la réf.
	"rot": (float(os.environ.get("STAB_M_ROT_A", "22.5")), float(os.environ.get("STAB_M_ROT_B", "28.25"))),  # rotation vers le repos
	"turn_from": float(os.environ.get("STAB_M_FROM", "5.0")),  # début du passage (aller de la publiée gardé jusque-là)
}
M_ARM_W = float(os.environ.get("STAB_M_ARM_W", "1.0"))  # degrés d'écart au bras de L qui pèsent 1
M_RIGHT_W = float(os.environ.get("STAB_M_RIGHT_W", "1500"))
# inclinaison de la lame vers le plan de l'écran (degrés), installée pendant la tenue (de, à : images)
M_TILT = (float(os.environ.get("STAB_M_TILT", "25")), float(os.environ.get("STAB_M_TILT_A", "11")), float(os.environ.get("STAB_M_TILT_B", "15")))  # poids du bras visible qui va plus à droite que celui de L


def edge_top(lower):
	"""Cette méthode permet de donner le x (0-1) du milieu du croisement du bras visible avec le bord haut, None sinon."""
	poly = _arm_poly(lower)
	xs = [p[0] * 9 / 16 for p in poly if abs(p[1]) < 1e-9]
	return None if not xs else (min(xs) + max(xs)) / 2


def far_penalty(lower):
	"""Cette méthode permet de mesurer de combien la coupe du bras (rallongé) entre dans le cadre 16:9 ; le coude tendu
	peut entrer (raccord invisible, étape 1b)."""
	return max(af.inside_frame(p, 16 / 9) for p in af.far_points(lower))


class Lame(Horizon):
	"""Cette classe permet de construire M : trajet de l'anneau de L (à l'identique), orientation du couteau de la publiée
	jusqu'à turn_from, passage à l'orientation de la réf. (lame vers l'horizon), tenue, puis une seule rotation vers le
	repos ; poignet réglé pour garder le bras visible au plus près de celui de L, sans aller plus à droite que lui."""

	ARM_FROM = AL_END

	def __init__(self, bloc, turn_from=5.0, **hz):
		"""Cette méthode permet de garder L (trajet de l'anneau, bras visé), puis de construire comme Horizon."""
		self.bloc = bloc
		self.t0 = turn_from
		self._lo_L, self._ax_L, self._c_L = {}, {}, {}
		super().__init__(clock="s3", **hz)

	def ring(self, t):
		"""Cette méthode permet de donner l'anneau de L à l'instant t (repère caméra)."""
		return bp.point(self.bloc(min(t, LAST))[0], KP.ring)

	def lo_L(self, t):
		"""Cette méthode permet de donner l'avant-bras de L à l'instant t (mis en cache)."""
		t = round(t, 4)
		if t not in self._lo_L:
			self._lo_L[t] = self.bloc(min(t, LAST))[1]
		return self._lo_L[t]

	def arm_target(self, t):
		"""Cette méthode permet de donner le grand axe visible du bras de L à l'instant t (visé)."""
		t = round(t, 4)
		if t not in self._ax_L:
			self._ax_L[t] = arm_axis_smooth(self.lo_L(t))
		return self._ax_L[t] if self._ax_L[t] is not None else self.ax_rest

	def centre_L(self, t):
		"""Cette méthode permet de donner le x du centre du bras visible de L (None hors champ)."""
		t = round(t, 4)
		if t not in self._c_L:
			c = arm_centroid_smooth(self.lo_L(t))
			self._c_L[t] = None if c is None else c[0]
		return self._c_L[t]

	def view_hold(self, t):
		"""Cette méthode permet de donner l'orientation de la réf. (image 19) vue depuis l'anneau de L à t : la rotation de
		la réf. tournée du plus petit angle qui amène sa ligne de visée (caméra → anneau) sur celle de l'anneau de L, pour
		que la lame garde à l'écran l'aspect de la réf. (longueur, angle) là où passe notre anneau."""
		a = bp.unit(REF_HOLD @ KP.ring + REF_HOLD_POS)
		b = bp.unit(self.ring(t))
		ax = np.cross(a, b)
		n = float(np.linalg.norm(ax))
		q = np.eye(3) if n < 1e-9 else Rotation.from_rotvec(ax / n * math.atan2(n, float(a @ b))).as_matrix()
		R = q @ self.Rh
		th = math.radians(M_TILT[0]) * smooth_step((t - M_TILT[1]) / (M_TILT[2] - M_TILT[1]))
		if th:
			# lame inclinée vers le plan de l'écran (autour de l'anneau) : vue moins en bout, longueur de la réf.
			bl = R @ (KP.tip - KP.ring)
			k = np.cross(b, bl)
			R = Rotation.from_rotvec(k / float(np.linalg.norm(k)) * th).as_matrix() @ R
		return R

	def orient(self, t, bv=None):
		"""Cette méthode permet de donner l'orientation : publiée jusqu'à turn_from, passage (vitesse de la publiée reprise)
		à l'orientation de la réf. vue depuis l'anneau, tenue à cet aspect jusqu'à la rotation, puis une seule rotation
		(Slerp corrigé par la cloche et le S d'Horizon) vers le repos."""
		if t <= self.t0:
			return played(t)[0][:3, :3]
		if t < self.t1:
			R0 = played(self.t0)[0][:3, :3]
			if not hasattr(self, "_om0"):
				self._om0 = Rotation.from_matrix(R0 @ played(self.t0 - H)[0][:3, :3].T).as_rotvec() / H
				self._rend0 = Rotation.from_matrix(self.view_hold(self.t1) @ R0.T).as_rotvec()
			T_ = self.t1 - self.t0
			s = (t - self.t0) / T_
			h10, h01 = s**3 - 2 * s * s + s, -2 * s**3 + 3 * s * s
			return Rotation.from_rotvec(h10 * T_ * self._om0 + h01 * self._rend0).as_matrix() @ R0
		if t <= self.a:
			return self.view_hold(t)
		if t >= self.b:
			return self.kR[:3, :3]
		Ra = self.view_hold(t)  # départ de la tenue qui continue de suivre l'anneau : vitesse reprise sans raté
		s = smooth_step((t - self.a) / (self.b - self.a))
		bv = self.bv if bv is None else bv
		v = Rotation.from_matrix(Ra.T @ self.kR[:3, :3]).as_rotvec()
		bump = bv[:3] * 4 * s * (1 - s) + bv[3:] * 10.4 * s * (1 - s) * (1 - 2 * s)
		return Rotation.from_rotvec(bump).as_matrix() @ Ra @ Rotation.from_rotvec(v * s).as_matrix()

	def knife(self, t, bv=None):
		"""Cette méthode permet de donner le couteau à l'instant t : orientation, anneau de L à sa place."""
		if t <= self.t0:
			return played(t)[0]
		R = self.orient(t, bv)
		return bp.frame(R, self.ring(t) - R @ KP.ring)

	def _terms(self, t, k, lo, ax, axp, Rp, wp):
		"""Cette méthode permet de donner les écarts d'une pose du bras : coupe (rallongée) hors du cadre, seuils de la
		prise, grand axe visible au plus près de celui de L, bras visible qui ne va pas plus à droite que celui de L,
		accélération angulaire du bras."""
		fm = at.frame_measures(G, k, lo)
		wr = Rotation.from_matrix(lo[:3, :3] @ Rp.T).as_rotvec()
		out = [
			far_penalty(lo) * 2000.0,
			max(0.0, 0.55 - fm["axe_dans_bras"]) * 100.0,
			self.ring_pen(fm, k),
			fm["lame_dans_bras"] * LAME_W,
			(ax - self.arm_target(t)) / M_ARM_W,
		]
		c = arm_centroid_smooth(lo)
		cL, cLp = self.centre_L(t), self.centre_L(t - H)
		prev = getattr(self, "_cprev", None)
		if c is not None and prev is not None and cL is not None and cLp is not None and t > AL_END + H:
			out.append(max(0.0, (c[0] - prev) - max(0.0, cL - cLp)) * M_RIGHT_W)
		else:
			out.append(0.0)
		self._cprev = None if c is None or t >= self.rest - 1e-9 else c[0]
		e, eL, eLp = edge_top(lo), edge_top(self.lo_L(t)), edge_top(self.lo_L(t - H))
		eprev = getattr(self, "_eprev", None)
		if e is not None and eprev is not None and eL is not None and eLp is not None and t > AL_END + H:
			out.append(max(0.0, (e - eprev) - max(0.0, eL - eLp)) * M_RIGHT_W / 2)
		else:
			out.append(0.0)
		self._eprev = None if e is None or t >= self.rest - 1e-9 else e
		out += list(np.degrees(wr - wp) * SMOOTH)
		return np.array(out), wr

	def __call__(self, t):
		"""Cette méthode permet de donner (couteau, avant-bras) à l'instant t (images)."""
		if t <= min(self.t0, AL_END):
			return played(t)
		return super().__call__(t)


# Variante N (stab-lame, étape 1) : M jusqu'à N_FROM, puis lame de la descente montrée de plat comme la réf. (aire, angle
# à l'écran, pointe à +1,0-1,2 de l'anneau : vu depuis notre anneau, plus loin de la caméra que celui de la réf., l'
# orientation ajustée de la réf. ne montre qu'une lame en bout) ; bras visible tenu sur celui de L (centre, bord haut).
# Orientations conçues image par image sur l'anneau de L (lame_design.py, brief stab-lame), ramenées à la ligne de
# visée (0, 0, −1) : vecteurs de rotation, images 18 → 21.
N_KEYS = {
	18: (-1.91599, -1.67562, -1.35687),
	19: (-1.64924, -1.44113, -1.20313),
	20: (-1.29223, -1.70085, -1.30514),
	21: (-1.20807, -1.57915, -1.34160),
}
N_FROM = float(os.environ.get("STAB_N_FROM", "16.0"))  # orientation de M gardée jusque-là, puis vers les orientations conçues
N_TRACK = float(os.environ.get("STAB_N_TRACK", "7.0"))  # début du suivi du bras visible de L (centre, bord haut)
N_TRACK_END = float(os.environ.get("STAB_N_TRACK_END", "20.5"))  # fin du suivi (le bras de L part vers le repos dès 19,5 ; au-delà, la lame entre dans le bras) ; ensuite, pas plus à droite que L
N_C_W = float(os.environ.get("STAB_N_CW", "400"))  # poids de l'écart au bras de L au-delà de N_C_TOL (par unité d'écran)
N_C_TOL = float(os.environ.get("STAB_N_CTOL", "0.01"))
EYE = np.array([0.0, 0.0, -1.0])
N_OFF_KNOTS = [6.0, 7.0, 8.0, 9.0, 10.0, 12.0, 14.0, 16.0, 17.0, 18.0, 19.0, 20.0, 21.0, 22.0, 23.0, 24.0, 25.0, 26.0, 27.0]  # nœuds du décalage
N_OFF_MAX = float(os.environ.get("STAB_N_OFF_MAX", "0.2"))  # décalage du bras dans sa section au plus (stud)
N_OFF_SMOOTH = float(os.environ.get("STAB_N_OFF_SMOOTH", "300"))  # poids de l'accélération du décalage (par stud / quart²)


def view_turn(R, a, b):
	"""Cette méthode permet de tourner une orientation vue le long de la direction a pour qu'elle garde son aspect vue le
	long de b (plus petite rotation qui amène a sur b)."""
	a, b = bp.unit(a), bp.unit(b)
	ax = np.cross(a, b)
	n = float(np.linalg.norm(ax))
	q = np.eye(3) if n < 1e-9 else Rotation.from_rotvec(ax / n * math.atan2(n, float(a @ b))).as_matrix()
	return q @ R


class LameN(Lame):
	"""Cette classe permet de construire N : M (trajet de l'anneau de L, montée de M) jusqu'à N_FROM, puis passage aux
	orientations conçues de la descente (spline de rotations vue depuis l'anneau), tenue de celle de 21 jusqu'à la
	rotation finale ; poignet réglé pour garder en plus le centre et le bord haut du bras visible sur ceux de L."""

	def _n_spline(self):
		"""Cette méthode permet de faire la spline des orientations (ramenées à la ligne de visée (0, 0, −1)) : M à
		N_FROM − 0,5 et N_FROM (vitesse de M reprise), orientations conçues de 18 à 21, arrêt en 21,5."""
		from scipy.spatial.transform import RotationSpline

		if getattr(self, "_nsp", None) is None:
			ts = [N_FROM - 0.5, N_FROM] + sorted(N_KEYS) + [21.5]
			Rs = [view_turn(Lame.view_hold(self, t), self.ring(t), EYE) for t in ts[:2]]
			Rs += [Rotation.from_rotvec(N_KEYS[i]).as_matrix() for i in sorted(N_KEYS)] + [Rotation.from_rotvec(N_KEYS[21]).as_matrix()]
			self._nsp = RotationSpline(ts, Rotation.from_matrix(np.array(Rs)))
		return self._nsp

	def view_hold(self, t):
		"""Cette méthode permet de donner l'orientation tenue : celle de M jusqu'à N_FROM, puis la spline des orientations
		conçues, vue depuis l'anneau de L à t, figée à celle de 21 ensuite."""
		if t <= N_FROM:
			return Lame.view_hold(self, t)
		Rn = self._n_spline()(min(t, 21.0)).as_matrix()
		return view_turn(Rn, EYE, self.ring(t))

	def _track(self, t, lo):
		"""Cette méthode permet de mesurer l'écart du bras visible à celui de L au-delà de N_C_TOL : centre, bord haut."""
		if t < N_TRACK or t > N_TRACK_END:
			return [0.0, 0.0]
		c, cL = arm_centroid_smooth(lo), self.centre_L(t)
		e, eL = edge_top(lo), edge_top(self.lo_L(t))
		dc = 0.0 if c is None or cL is None else max(0.0, abs(c[0] - cL) - N_C_TOL) * N_C_W
		de = 0.0 if e is None or eL is None else max(0.0, abs(e - eL) - N_C_TOL) * N_C_W / 2
		return [dc, de]

	def _dp_extra(self, t, lo):
		"""Cette méthode permet d'ajouter au choix de départ du poignet l'écart au bras visible de L."""
		return float(sum(v * v for v in self._track(t, lo)))

	def _terms(self, t, k, lo, ax, axp, Rp, wp):
		"""Cette méthode permet de donner les écarts de M, plus l'écart au centre et au bord haut du bras visible de L."""
		out, wr = super()._terms(t, k, lo, ax, axp, Rp, wp)
		return np.r_[out, self._track(t, lo)], wr

	def __init__(self, bloc, turn_from=5.0, **hz):
		"""Cette méthode permet de construire comme M, puis (STAB_N_OFFSET=1) de régler le décalage du bras dans sa section."""
		super().__init__(bloc, turn_from=turn_from, **hz)
		self._osp = None
		if os.environ.get("STAB_N_OFFSET", "0") == "1":
			self._fit_offset()

	def offset(self, t):
		"""Cette méthode permet de donner le décalage (ox, oz) du bras dans sa section à t (nul hors réglage)."""
		if self._osp is None or t <= AL_END or t >= self.rest:
			return np.zeros(2)
		return np.asarray(self._osp(t))

	def _fit_offset(self):
		"""Cette méthode permet de régler, poignet fixé, le décalage du bras dans sa section (spline, nul et immobile à 5
		et au repos) pour tenir le bras visible sur celui de L sans aller plus à droite que lui, dans les seuils de prise ;
		décalage borné à N_OFF_MAX, accélération pénalisée."""
		from scipy.interpolate import CubicSpline
		from scipy.optimize import least_squares

		knots = [k for k in N_OFF_KNOTS if AL_END < k < self.rest]
		xs = [AL_END] + knots + [self.rest]
		ts = self.ts

		def make(x):
			"""Cette méthode permet de faire la spline du décalage depuis ses valeurs aux nœuds."""
			return CubicSpline(xs, np.vstack([np.zeros(2), x.reshape(-1, 2), np.zeros(2)]), bc_type=((1, np.zeros(2)), (1, np.zeros(2))))

		def res(x):
			"""Cette méthode permet de mesurer les écarts de tout le trajet pour des décalages x aux nœuds."""
			sp = make(x)
			out, prev_o, prev_d, cprev, eprev = [], None, None, None, None
			for t in ts:
				k = self.knives[t]
				o = np.asarray(sp(t))
				w = self.wrist(t)
				lo = jf.wrist_arm(k, self.grip, math.radians(w[0]), math.radians(w[1]), o[0], o[1])
				fm = at.frame_measures(G, k, lo)
				out += [far_penalty(lo) * 2000.0, max(0.0, 0.55 - fm["axe_dans_bras"]) * 100.0, self.ring_pen(fm, k), fm["lame_dans_bras"] * 2000.0]
				out += self._track(t, lo)
				c, e = arm_centroid_smooth(lo), edge_top(lo)
				cL, cLp = self.centre_L(t), self.centre_L(t - H)
				eL, eLp = edge_top(self.lo_L(t)), edge_top(self.lo_L(t - H))
				r1 = max(0.0, (c[0] - cprev) - max(0.0, cL - cLp)) * M_RIGHT_W if c is not None and cprev is not None and cL is not None and cLp is not None and t > N_TRACK else 0.0
				r2 = max(0.0, (e - eprev) - max(0.0, eL - eLp)) * M_RIGHT_W / 2 if e is not None and eprev is not None and eL is not None and eLp is not None and t > N_TRACK else 0.0
				out += [r1, r2]
				cprev, eprev = (None if c is None else c[0]), e
				out += list(np.maximum(0.0, np.abs(o) - N_OFF_MAX) * 200.0)
				if prev_o is not None:
					d = o - prev_o
					if prev_d is not None:
						out += list((d - prev_d) * N_OFF_SMOOTH)
					prev_d = d
				prev_o = o
			return np.array(out)

		x0 = np.zeros(2 * len(knots))
		c0 = float(np.sum(res(x0) ** 2) / 2)
		sol = least_squares(res, x0, max_nfev=int(os.environ.get("STAB_N_NFEV", "40")))
		self._osp = make(sol.x)
		print("décalage du bras : coût", round(c0, 2), "->", round(float(sol.cost), 2))
		for kn, v in zip(knots, sol.x.reshape(-1, 2)):
			print(f"  nœud {kn:5.2f} ox {v[0]:+.3f} oz {v[1]:+.3f}")

	def __call__(self, t):
		"""Cette méthode permet de donner (couteau, avant-bras) à l'instant t (images), décalage du bras compris."""
		if t <= min(self.t0, AL_END) or t >= self.rest or self._osp is None:
			return super().__call__(t)
		k = self.knife(t)
		w, o = self.wrist(t), self.offset(t)
		return k, jf.wrist_arm(k, self.grip, math.radians(w[0]), math.radians(w[1]), o[0], o[1])


# Variante O (stab-analyse, étape B) : trajet de l'anneau et bras de L, orientation 3D du couteau de la réf. relevée
# image par image (worktrees/.briefs/karambit-695-stab-analyse/etapeA/releve_ref.json, anneau du maillage à sa taille),
# sans vitesse héritée de la publiée : P jusqu'à 3, puis une courbe qui passe par les clés, interpolée composante par
# composante sur les quaternions (Hermite cubique, pentes de PCHIP, centrées sur la descente), repos de l'Idle à la fin.
# Clés : vecteurs de rotation du couteau en repère caméra (relevé, images entières). Tenue (8 → 14) sans clé : elle
# va de 7 à 15 d'un trait (l'utilisateur ne voit pas l'arme changer d'orientation pendant la tenue).
O_KEYS = {
	4: (0.37861, -1.80789, -2.30388),  # image moyenne (lame cachée) : raccord à la publiée sans creux de vitesse ni de face
	5: (0.03212, 1.71004, 2.50782),
	6: (-0.28919, -0.42009, -2.35892),
	7: (-0.21658, 0.38903, -2.42757),
	15: (0.34474, 0.17366, -2.69563),
	17: (0.44293, -0.15655, -2.78018),
	18: (0.38762, -0.40661, -2.90794),
	19: (0.48348, -0.78111, -2.93805),
	20: (-0.57389, 1.05665, 2.66473),
	21: (-0.62704, 1.31335, 2.41430),
	22: (-0.68585, 1.61589, 2.18324),
	25: (1.06936, -1.83963, -2.18157),  # 23 et 27 (moyennes, lame cachée) retirées : vitesse sans bosses entre 22 et le repos
}
# O2 : rotation (degrés) de la clé autour de la ligne de visée de l'anneau de L, la plus petite qui ramène la direction
# anneau → pointe à l'écran à 5° de celle de la réf. (images où la lame se voit ; 17 porté à 14,5° pour que le cap ne
# remonte pas de 17 à 18) ; pointe − anneau gardée > 0. Une rotation pleine (écart 0°) faisait repartir le cap à droite
# de 5 à 5,5 puis à gauche (−5,7° puis +30°).
O2_TURN = {5: 0.0, 6: -7.75, 7: 0.0, 15: 12.25, 17: 14.5, 18: 14.5, 19: 15.75, 20: 7.5, 21: 2.0, 22: 0.0}
O_FROM = 3.0  # publiée gardée jusque-là (écart 3D à la réf. ≤ 9° à 3)
O_CENTRED = 17.0  # à partir de cette clé, pente centrée (clés serrées de la descente) ; avant, pente de PCHIP


class LameO(LameN):
	"""Cette classe permet de construire O1 / O2 : anneau de L, bras tenu sur celui de L comme N (centre, bord haut,
	décalage dans la section), orientation du couteau = courbe par les clés relevées sur la réf. (O_KEYS), tournées
	autour de la ligne de visée de l'anneau pour O2 (O2_TURN)."""

	def __init__(self, bloc, screen=False, **hz):
		"""Cette méthode permet de préparer la courbe d'orientation, puis de régler le poignet comme N."""
		self.screen = screen
		self.bloc = bloc
		self._osp_q = None
		hz.pop("turn_from", None)
		super().__init__(bloc, turn_from=O_FROM, **hz)

	def _fit_rot(self):
		"""Cette méthode permet de ne rien régler : la rotation vers le repos fait partie de la courbe par les clés."""
		self.bv = np.zeros(6)

	def _keys(self):
		"""Cette méthode permet de donner les clés (instant, rotation) : publiée à O_FROM − 1, − 0,5 et O_FROM (raccord sans cassure),
		clés relevées (tournées pour O2), repos de l'Idle au repos de la piste."""
		ts, Rs = [], []
		for t in (O_FROM - 1.0, O_FROM - 0.5, O_FROM):
			ts.append(t)
			Rs.append(played(t)[0][:3, :3])
		for f in sorted(O_KEYS):
			R = Rotation.from_rotvec(O_KEYS[f]).as_matrix()
			if self.screen and f in O2_TURN:
				ring = bp.point(self.bloc(float(f))[0], KP.ring)
				R = Rotation.from_rotvec(bp.unit(ring) * math.radians(O2_TURN[f])).as_matrix() @ R
			ts.append(float(f))
			Rs.append(R)
		ts.append(self.rest)
		Rs.append(self.kR[:3, :3])
		return ts, Rs

	def _curve(self):
		"""Cette méthode permet de faire la courbe d'orientation : quaternions des clés (signe aligné d'une clé à la
		suivante), Hermite cubique par composante avec les pentes de PCHIP (aucun dépassement, tenue comprise), sauf aux
		clés serrées de la descente (≥ O_CENTRED) où la pente est centrée (PCHIP l'y annulait : creux de vitesse à 22),
		pente nulle au repos (arrêt sans à-coup) ; renormalisé."""
		if self._osp_q is None:
			self._osp_q = self._spline(*self._keys())
		return self._osp_q

	@staticmethod
	def _spline(ts, Rs, q0=None, d0=None):
		"""Cette méthode permet de faire la courbe de quaternions par des clés (signe aligné sur q0 ou d'une clé à la
		suivante, pentes de PCHIP, centrées dès O_CENTRED, nulle au repos) ; d0 : pente imposée à la première clé."""
		qs = Rotation.from_matrix(np.array(Rs)).as_quat()
		if q0 is not None and qs[0] @ q0 < 0:
			qs[0] = -qs[0]
		for i in range(1, len(qs)):
			if qs[i] @ qs[i - 1] < 0:
				qs[i] = -qs[i]
		tt = np.array(ts)
		dq = PchipInterpolator(tt, qs, axis=0).derivative()(tt)
		sel = (tt >= O_CENTRED) & (tt < tt[-1])
		dq[sel] = np.gradient(qs, tt, axis=0)[sel]
		dq[-1] = 0.0
		if d0 is not None:
			dq[0] = d0
		return CubicHermiteSpline(tt, qs, dq, axis=0)

	def orient(self, t, bv=None):
		"""Cette méthode permet de donner l'orientation du couteau à t : publiée jusqu'à O_FROM, courbe par les clés
		ensuite, repos de l'Idle au repos de la piste."""
		if t <= O_FROM:
			return played(t)[0][:3, :3]
		if t >= self.rest:
			return self.kR[:3, :3]
		q = self._curve()(t)
		return Rotation.from_quat(q / np.linalg.norm(q)).as_matrix()


# Variante Q (stab-aspect, étape 1, correctif du 16/12) : montée de O2 telle quelle (0 → Q_SPLIT, validée par
# l'utilisateur), puis une ligne lente pendant la tenue (anneau hors champ) vers les clés d'aspect de la descente :
# orientations conçues image par image sur l'anneau de L (worktrees/.briefs/karambit-695-stab-aspect, outils/cles_q.py),
# bras réellement porté devant la lame (poignet réglé sur le bras de L : grand axe, centre, bord haut) : angle anneau →
# pointe de la réf., lame visible rapportée au poing, à gauche du poing, même face, sans contresens d'une clé à la
# suivante. Étape 2 (Q2) : même courbure que la réf. (pointe au niveau du pied de lame de 15 à 18), longueur rapportée
# au poing de 85 à 120 % de la réf., lame hors du bras. Vecteurs de rotation du couteau en repère caméra. Dernière clé
# → repos : une seule rotation. Pas de clé à 22 : avec le bras de L, aucune orientation n'y montre le crochet sous le
# poing (meilleur essai : 5 % de l'aire de la réf.). Le bras est celui de L partout où il se voit ; le seuil de l'anneau
# hors du bras ne vaut que quand l'anneau est dans le cadre.
Q_KEYS = {
	15: (-0.95126, -0.18111, -2.78091),
	16: (-0.57451, -0.20349, -2.86312),
	17: (-0.37307, -0.28334, -2.95612),
	18: (-0.45890, -0.40663, -2.90829),
	19: (-0.17092, -0.76204, -2.99422),
	20: (-0.21224, 1.12644, 2.80444),
	21: (-0.40528, 1.30184, 2.62325),
}
Q_SPLIT = float(os.environ.get("STAB_Q_SPLIT", "8.0"))  # fin de la montée d'O2 gardée telle quelle (images)


class LameQ(LameO):
	"""Cette classe permet de construire Q : orientation de O2 jusqu'à Q_SPLIT, puis courbe raccordée (même orientation et
	même vitesse à Q_SPLIT) par les clés d'aspect Q_KEYS, puis une rotation unique vers le repos ; bras tenu sur celui de
	L, anneau hors du bras toléré hors du cadre."""

	RING_IN_FRAME = True

	def _desc(self):
		"""Cette méthode permet de faire la courbe de la descente : orientation et vitesse de O2 à Q_SPLIT, clés d'aspect,
		repos de l'Idle au repos de la piste."""
		if getattr(self, "_dsp", None) is None:
			o2 = self._curve()
			q0 = o2(Q_SPLIT)
			ts = [Q_SPLIT] + [float(f) for f in sorted(Q_KEYS)] + [self.rest]
			Rs = [Rotation.from_quat(q0 / np.linalg.norm(q0)).as_matrix()] + [Rotation.from_rotvec(Q_KEYS[f]).as_matrix() for f in sorted(Q_KEYS)] + [self.kR[:3, :3]]
			self._dsp = self._spline(ts, Rs, q0=q0, d0=o2.derivative()(Q_SPLIT))
		return self._dsp

	def orient_curve(self, t):
		"""Cette méthode permet de donner l'orientation de la courbe à t : O2 jusqu'à Q_SPLIT, courbe de la descente ensuite."""
		if t <= Q_SPLIT:
			return LameO.orient(self, t)
		if t >= self.rest:
			return self.kR[:3, :3]
		q = self._desc()(t)
		return Rotation.from_quat(q / np.linalg.norm(q)).as_matrix()

	def orient(self, t, bv=None):
		"""Cette méthode permet de donner l'orientation du couteau à t : courbe jusqu'à la dernière clé d'aspect, puis
		(STAB_Q_FIN=slerp) une seule rotation autour d'un axe fixe vers le repos, partie à la vitesse de la courbe le long
		de cet axe et arrivée à vitesse nulle (STAB_Q_PERP=1 : la part de la vitesse hors de l'axe s'éteint d'elle-même)."""
		t_end = float(max(Q_KEYS))
		if os.environ.get("STAB_Q_FIN", "slerp") != "slerp" or t <= t_end or t >= self.rest:
			return self.orient_curve(t)
		if getattr(self, "_fin", None) is None:
			R0 = self.orient_curve(t_end)
			v = Rotation.from_matrix(self.kR[:3, :3] @ R0.T).as_rotvec()
			th = float(np.linalg.norm(v))
			om = Rotation.from_matrix(R0 @ self.orient_curve(t_end - 0.01).T).as_rotvec() / 0.01  # rad / image
			s0 = float(om @ v) / (th * th)  # avance initiale (part de la rotation par image)
			perp = om - v * float(om @ v) / (th * th)  # vitesse hors de l'axe (rad / image)
			self._fin = (R0, v, s0, perp if os.environ.get("STAB_Q_PERP", "0") == "1" else np.zeros(3))
		R0, v, s0, perp = self._fin
		T = self.rest - t_end
		s = (t - t_end) / T
		h01, h10 = -2 * s**3 + 3 * s * s, s**3 - 2 * s * s + s
		corr = perp * T * s * (1 - s) ** 2  # vitesse perp au départ, nulle et immobile au repos
		return Rotation.from_rotvec(corr).as_matrix() @ Rotation.from_rotvec(v * (h01 + h10 * T * s0)).as_matrix() @ R0


# Variante Q3 (stab-zigzag, étape 1, 16/12) : Q2 sans le zigzag de la descente. Q2 gardée à l'identique jusqu'à 12 et à
# partir de 22 (images de la piste Q2 recopiées telles quelles) ; entre les deux, l'orientation du couteau suit une seule
# courbe (Hermite cubique de quaternions) de l'orientation et de la vitesse de Q2 à 12 à celles de Q2 à 21, par quelques
# nœuds intérieurs réglés hors build (worktrees/.briefs/karambit-695-stab-zigzag, outils/courbe_q3.py) : cap, angle à
# l'écran, pointe, face et élévation sans changement de sens, vitesse qui ne fait que croître de 13 à 20, angle à l'écran à
# ≤ 6° de Q2 aux images 15-21, cap jamais plus à gauche que Q2. Nœuds : instant → (vecteur de rotation du couteau en
# repère caméra, vitesse angulaire en rad / image). Anneau de L. Le bras (pli, déviation, décalage dans la section) est
# réglé de 12 à 22, raccordé à celui de Q2 aux deux bouts : bras de L (grand axe, centre, bord haut), sans aller-retour.
Q3_NODES = {
	14.0: ((-0.593474, -0.017241, -2.881542), (-0.121827, 0.043821, -0.040123)),
	16.0: ((-0.568856, -0.339468, -2.914928), (-0.066786, -0.091764, 0.034581)),
	18.0: ((-0.296055, -0.535941, -3.049312), (-0.197766, -0.065354, 0.036550)),
	19.5: ((0.170942, -0.985960, -2.908810), (-0.214326, -0.222940, -0.066470)),
}
Q3_A, Q3_B, Q3_END = 12.0, 21.0, 22.0  # début de la courbe, fin de la courbe (Q2 ensuite), fin du bras réglé
Q3_ARM_KNOTS = [13.0, 14.0, 15.0, 16.0, 16.5, 17.0, 18.0, 19.0, 20.0, 21.0, 21.5]  # nœuds du bras (pli, déviation, ox, oz)
Q3_AX_RISE, Q3_AX_HOLD = 62.0, 63.0  # grand axe visible visé à 14,5 et à 18 (degrés), entre celui de Q2 à 12 et à 22
Q3_AX_W = float(os.environ.get("STAB_Q3_AX_W", "1.0"))  # poids d'un degré d'écart au grand axe visé


def qmul(a, b):
	"""Cette méthode permet de multiplier deux quaternions (x, y, z, w)."""
	ax, ay, az, aw = a
	bx, by, bz, bw = b
	return np.array([aw * bx + ax * bw + ay * bz - az * by, aw * by - ax * bz + ay * bw + az * bx, aw * bz + ax * by - ay * bx + az * bw, aw * bw - ax * bx - ay * by - az * bz])


def q2_orient():
	"""Cette méthode permet de donner la courbe d'orientation de Q2 seule (LameQ sans réglage du bras), au repos de 28,25."""
	q = object.__new__(LameQ)
	q.rest, q.kR, q._osp_q, q.screen, q._dsp = 28.25, played(LAST)[0], None, True, None
	q.bloc = Bloc(**BLOC_L)
	return q


class LameQ3:
	"""Cette classe permet de construire Q3 : Q2 (piste lue) hors de ]12, 22[, courbe d'orientation Q3_NODES de 12 à 21,
	bras réglé de 12 à 22 sur celui de L, raccordé à celui de Q2."""

	def __init__(self, q2_path, nodes=None):
		"""Cette méthode permet de lire Q2, de faire la courbe d'orientation, puis de régler le bras."""
		self.q2 = q2_orient()
		self.anim2 = json.load(open(q2_path, encoding="utf-8"))
		self.grip, _ = gc_mod.grip_ec(RIG)
		self.nodes = Q3_NODES if nodes is None else nodes
		self.curve = self._curve()
		self._lo_L, self._m_L = {}, {}
		self._fit_arm()

	def played2(self, t):
		"""Cette méthode permet de donner (couteau, avant-bras) de Q2 telle que Roblox la joue à t."""
		p = at.played_anim(RIG, self.anim2, float(t))
		return p["Handle"], p["RightLowerArm"]

	def _curve(self):
		"""Cette méthode permet de faire la courbe de quaternions de 12 à 21 : bouts de Q2 (valeur et pente), nœuds Q3_NODES."""
		desc = self.q2._desc()
		dd = desc.derivative()
		ts, qs, dqs = [Q3_A], [desc(Q3_A)], [dd(Q3_A)]
		for t in sorted(self.nodes):
			rv, w = self.nodes[t]
			q = Rotation.from_rotvec(rv).as_quat()
			if q @ qs[-1] < 0:
				q = -q
			ts.append(float(t))
			qs.append(q)
			dqs.append(0.5 * qmul(np.r_[w, 0.0], q))
		qe, de = desc(Q3_B), dd(Q3_B)
		if qe @ qs[-1] < 0:
			qe, de = -qe, -de
		return CubicHermiteSpline(ts + [Q3_B], np.array(qs + [qe]), np.array(dqs + [de]), axis=0)

	def orient(self, t):
		"""Cette méthode permet de donner l'orientation du couteau à t : Q2 hors de ]12, 21[, la courbe dedans."""
		if t <= Q3_A or t >= Q3_B:
			return self.q2.orient(t)
		q = self.curve(t)
		return Rotation.from_quat(q / np.linalg.norm(q)).as_matrix()

	def knife(self, t):
		"""Cette méthode permet de donner le couteau à t : orientation, anneau de L à sa place."""
		R = self.orient(t)
		ring = bp.point(self.q2.bloc(min(t, LAST))[0], KP.ring)
		return bp.frame(R, ring - R @ KP.ring)

	def arm(self, k, p):
		"""Cette méthode permet de placer l'avant-bras porté par le couteau k : p = (pli, déviation en degrés, ox, oz en stud)."""
		return jf.wrist_arm(k, self.grip, math.radians(p[0]), math.radians(p[1]), p[2], p[3])

	def params_of(self, k, lo, p0=None):
		"""Cette méthode permet de retrouver (pli, déviation, ox, oz) qui placent l'avant-bras lo sur le couteau k (au plus près)."""
		from scipy.optimize import least_squares

		res = lambda p: np.r_[(self.arm(k, p)[:3, :3] - lo[:3, :3]).ravel() * 10, self.arm(k, p)[:3, 3] - lo[:3, 3]]  # noqa: E731
		sol = least_squares(res, np.zeros(4) if p0 is None else p0)
		return sol.x, float(np.abs(res(sol.x)).max())

	def m_L(self, t):
		"""Cette méthode permet de donner le bras visible de L à t (grand axe, centre x, bord haut), mis en cache."""
		t = round(t, 4)
		if t not in self._m_L:
			lo = self.q2.bloc(min(t, LAST))[1]
			c = arm_centroid_smooth(lo)
			self._m_L[t] = (arm_axis_smooth(lo), None if c is None else c[0], edge_top(lo))
		return self._m_L[t]

	def axis_target(self, t):
		"""Cette méthode permet de donner le grand axe visible visé à t : celui de Q2 à 12 (sa pente comprise), creux à 12,5,
		montée à 62° à 14,5, puis 63° à 18 et celui de Q2 à 22 (pente nulle), sans jamais redescendre."""
		if getattr(self, "_axt", None) is None:
			a11, a12, a22 = arm_axis_smooth(self.played2(Q3_A - H)[1]), arm_axis_smooth(self.played2(Q3_A)[1]), arm_axis_smooth(self.played2(Q3_END)[1])
			s12 = (a12 - a11) / H
			ts = [Q3_A, Q3_A + 0.5, 14.5, 18.0, Q3_END]
			ys = [a12, a12 + s12 * 0.25, Q3_AX_RISE, Q3_AX_HOLD, a22]
			self._axt = CubicHermiteSpline(ts, ys, [s12, 0.0, 1.0, 0.25, 0.0])
		return float(self._axt(t))

	def _knot_params(self, t, p0):
		"""Cette méthode permet de choisir le poignet d'un nœud seul : grand axe visé, centre de L (≤ 0,015), lame hors du
		bras, seuils de prise, décalage borné, au plus près du nœud précédent (départ du réglage d'ensemble)."""
		from scipy.optimize import least_squares

		k = self.knives[t]
		_, cL, _ = self.m_L(t)

		def res(p):
			"""Cette méthode permet de mesurer les écarts d'un poignet p au nœud."""
			lo = self.arm(k, p)
			fm = at.frame_measures(G, k, lo)
			ax, c = arm_axis_smooth(lo), arm_centroid_smooth(lo)
			return np.r_[
				0.0 if ax is None else ax - self.axis_target(t),
				0.0 if c is None or cL is None else max(0.0, abs(c[0] - cL) - 0.015) * 400.0,
				fm["lame_dans_bras"] * 2000.0,
				far_penalty(lo) * 2000.0,
				max(0.0, 0.55 - fm["axe_dans_bras"]) * 100.0,
				np.maximum(0.0, np.abs(p[2:]) - N_OFF_MAX) * 200.0,
				(p[:2] - p0[:2]) / 20.0,
				(p[2:] - p0[2:]) / 0.2,
			]

		return least_squares(res, p0, diff_step=1e-3, max_nfev=40).x

	def _fit_arm(self):
		"""Cette méthode permet de régler le bras de 12 à 22 : splines de (pli, déviation, ox, oz) par Q3_ARM_KNOTS, raccordées
		à Q2 (trois quarts d'image de chaque côté), départ choisi nœud par nœud ; écarts : seuils de prise, lame hors du bras,
		grand axe visé (axis_target) sans aller-retour et à ≤ 7° de L, centre de L (≤ 0,015), bout du bras qui ne fait qu'aller
		à droite, bord haut qui ne fait qu'aller à gauche sans saut (≤ 0,02 par quart), bras sans à-coup."""
		from scipy.interpolate import CubicSpline
		from scipy.optimize import least_squares

		fixed_a, fixed_b = [Q3_A - 0.5, Q3_A - 0.25, Q3_A], [Q3_END, Q3_END + 0.25, Q3_END + 0.5]
		pa, pb, worst = [], [], 0.0
		prev = None
		for t in fixed_a + fixed_b:
			p, e = self.params_of(*self.played2(t), prev)
			(pa if t <= Q3_A else pb).append(p)
			prev, worst = p, max(worst, e)
		print("bras de Q2 aux raccords : écart de reconstruction", f"{worst:.1e}")
		self.ts = [round(Q3_A + H * i, 2) for i in range(1, int((Q3_END - Q3_A) / H))]
		self.knives = {t: self.knife(t) for t in self.ts}
		x0, prev = [], pa[-1]
		for kn in Q3_ARM_KNOTS:
			p0, _ = self.params_of(self.knives[kn], self.played2(kn)[1], prev)
			p = self._knot_params(kn, p0)
			x0.append(p)
			prev = p
		x0 = np.concatenate(x0)
		xs = fixed_a + Q3_ARM_KNOTS + fixed_b

		def make(x):
			"""Cette méthode permet de faire la spline du bras depuis ses valeurs aux nœuds."""
			return CubicSpline(xs, np.vstack(pa + list(x.reshape(-1, 4)) + pb))

		k12, lo12 = self.played2(Q3_A)
		lo22 = self.played2(Q3_END)[1]
		ax12, ax22 = arm_axis_smooth(lo12), arm_axis_smooth(lo22)
		fx12, fx22 = ae.screen(pf.fist_end(lo12))[0], ae.screen(pf.fist_end(lo22))[0]
		lo_pre = self.played2(Q3_A - H)[1]
		w12 = Rotation.from_matrix(lo12[:3, :3] @ lo_pre[:3, :3].T).as_rotvec()
		e12 = edge_top(lo12)
		lo_post = self.played2(Q3_END + H)[1]

		def terms(x):
			"""Cette méthode permet de donner les écarts étiquetés du bras de 12 à 22 pour des valeurs aux nœuds x."""
			sp = make(x)
			out, axmax, fxmax = [], ax12, fx12
			Rp, wp, ep = lo12[:3, :3], w12, e12
			for t in self.ts + [Q3_END]:
				if t < Q3_END:
					k = self.knives[t]
					p = sp(t)
					lo = self.arm(k, p)
					fm = at.frame_measures(G, k, lo)
					rx, ry = ae.screen(bp.point(k, KP.ring))
					ring_in = 0.0 <= rx <= 1.0 and 0.0 <= ry <= 1.0
					out += [("coupe", far_penalty(lo) * 2000.0), ("axe_prise", max(0.0, 0.55 - fm["axe_dans_bras"]) * 100.0)]
					out += [("anneau", max(0.0, fm["anneau_hors"] - RING_FIT) * 400.0 if ring_in else 0.0), ("lame", fm["lame_dans_bras"] * 2000.0)]
					ax, c, e = arm_axis_smooth(lo), arm_centroid_smooth(lo), edge_top(lo)
					aL, cL, eL = self.m_L(t)
					out.append(("axe_visé", 0.0 if ax is None else (ax - self.axis_target(t)) * Q3_AX_W))
					out.append(("axe_L", 0.0 if ax is None or aL is None else max(0.0, abs(ax - aL) - 7.0) * 5.0))
					out.append(("centre_L", 0.0 if c is None or cL is None else max(0.0, abs(c[0] - cL) - 0.015) * 400.0))
					out.append(("haut_L", 0.0 if e is None or eL is None else max(0.0, abs(e - eL) - 0.045) * 100.0))
					out.append(("haut_saut", 0.0 if e is None or ep is None else max(0.0, abs(e - ep) - 0.02) * 800.0))
					out.append(("haut_droite", 0.0 if e is None or ep is None else max(0.0, e - ep - 0.002) * 800.0))
					out += [("décalage", max(0.0, abs(p[2]) - N_OFF_MAX) * 200.0), ("décalage", max(0.0, abs(p[3]) - N_OFF_MAX) * 200.0)]
					fx = ae.screen(pf.fist_end(lo))[0]
					ep = e
				else:
					lo, ax, fx = lo22, ax22, fx22
				if ax is not None:
					out += [("axe_retour", max(0.0, axmax - ax - 0.5) * 8.0), ("axe_retour", max(0.0, ax - ax22 - 0.5) * 8.0)]
					axmax = max(axmax, ax)
				out += [("bout_retour", max(0.0, fxmax - fx - 0.0008) * 4000.0), ("bout_retour", max(0.0, fx - fx22 - 0.0008) * 4000.0)]
				fxmax = max(fxmax, fx)
				wr = Rotation.from_matrix(lo[:3, :3] @ Rp.T).as_rotvec()
				out += [("à-coup", v) for v in np.degrees(wr - wp) * SMOOTH * 2.0]
				Rp, wp = lo[:3, :3], wr
			wr = Rotation.from_matrix(lo_post[:3, :3] @ lo22[:3, :3].T).as_rotvec()
			out += [("à-coup", v) for v in np.degrees(wr - wp) * SMOOTH * 2.0]
			return out

		def res(x):
			"""Cette méthode permet de mesurer les écarts du bras pour des valeurs aux nœuds x."""
			return np.array([v for _, v in terms(x)])

		def breakdown(x):
			"""Cette méthode permet d'écrire le coût par famille d'écarts."""
			acc = {}
			for lab, v in terms(x):
				acc[lab] = acc.get(lab, 0.0) + v * v / 2
			return ", ".join(f"{k} {v:.1f}" for k, v in sorted(acc.items(), key=lambda kv: -kv[1]) if v > 0.05)

		print("départ nœud par nœud :", breakdown(x0))
		sol = least_squares(res, x0, diff_step=1e-3, max_nfev=int(os.environ.get("STAB_Q3_NFEV", "80")))
		self.spline = make(sol.x)
		print("bras de Q3 : coût", round(float(np.sum(res(x0) ** 2) / 2), 2), "->", round(float(sol.cost), 2), ";", breakdown(sol.x))
		for kn, v in zip(Q3_ARM_KNOTS, sol.x.reshape(-1, 4)):
			print(f"  nœud {kn:5.2f} pli {v[0]:6.1f} dév {v[1]:6.1f} ox {v[2]:+.3f} oz {v[3]:+.3f}")


	def __call__(self, t):
		"""Cette méthode permet de donner (couteau, avant-bras) à t : Q2 hors de ]12, 22[, Q3 dedans."""
		if t <= Q3_A or t >= Q3_END:
			return self.played2(t)
		k = self.knife(t)
		return k, self.arm(k, self.spline(t))

	def write(self, path):
		"""Cette méthode permet d'écrire la piste : images de Q2 recopiées telles quelles hors de ]12, 22[, quarts d'image de Q3
		dedans (aux mêmes instants que Q2)."""
		frames = []
		for f in self.anim2["frames"]:
			t = round(f["t"] * FPS, 4)
			if t <= Q3_A or t >= Q3_END:
				frames.append(f)
			else:
				k, lo = self(t)
				tf = RIG.transforms(RIG.placed(k, lo))
				frames.append({"t": f["t"], "poses": {p: bp.cf_list(m) for p, m in tf.items()}})
		anim = dict(self.anim2)
		anim["frames"] = frames
		with open(path, "w", encoding="utf-8") as fh:
			json.dump(anim, fh)
		print(path, len(frames), "clés", f"{frames[-1]['t']:.3f} s")
		print("piste sur l'ancienne Idle : lancer ensuite retarget/retarget.py pour mettre export/ à jour (#849)")


def write(pose, path, rest, start=T0, keys=None):
	"""Cette méthode permet d'écrire la piste (format make_rbxm) : clés de la S3 jusqu'à `start`, quarts d'image ensuite
	jusqu'au repos, images entières après (ou les instants `keys`), marqueurs de la S3."""
	if keys is None:
		keys = sorted({round(f["t"] * FPS, 4) for f in PUB["frames"] if f["t"] * FPS <= start} | {round(start + H * i, 2) for i in range(int((math.ceil(rest) - start) / H) + 1)} | {float(i) for i in range(int(math.ceil(rest)), int(LAST) + 1)})
	frames = []
	for t in keys:
		k, lo = pose(t)
		tf = RIG.transforms(RIG.placed(k, lo))
		frames.append({"t": round(t / FPS, 6), "poses": {p: bp.cf_list(m) for p, m in tf.items()}})
	anim = {"name": "Stab", "loop": False, "frames": frames, "markers": PUB["markers"], "parents": PUB["parents"]}
	with open(path, "w", encoding="utf-8") as fh:
		json.dump(anim, fh)
	print(path, len(frames), "clés", f"{frames[-1]['t']:.3f} s")
	print("piste sur l'ancienne Idle : lancer ensuite retarget/retarget.py pour mettre export/ à jour (#849)")


def check(path):
	"""Cette méthode permet de contrôler une piste : durée, marqueurs, temps croissants, bouts sur la pose de l'Idle,
	seuils de la prise sur tous les quarts d'image, vitesses du couteau et plus grand saut d'un quart d'image au suivant."""
	anim = json.load(open(path, encoding="utf-8"))
	idle = json.load(open(os.path.join(HERE, "retarget", "source", "anim_Idle.json"), encoding="utf-8"))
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
		if name in ("M", "N"):
			af.FAR_END += ARM_EXT  # coupe du bras rallongé
			jf.frame_penalty = far_penalty  # coude tendu admis dans le cadre (raccord invisible), coupe seule contrôlée
			b = Bloc(**BLOC_L)
			d = (Lame if name == "M" else LameN)(b, **LAME_M, top_x=1.05, end_w=float(os.environ.get("STAB_M_END_W", "0")))
			write(d, target, d.rest, start=AL_END)
			check(target)
			raise SystemExit(0)
		if name in ("O1", "O2", "Q"):
			af.FAR_END += ARM_EXT  # coupe du bras rallongé
			jf.frame_penalty = far_penalty
			AL_END = O_FROM  # la publiée n'est gardée que jusqu'à O_FROM (poignet réglé dès là)
			HZ_KNOTS = [3.5, 4.0, 4.5, 5.0] + HZ_KNOTS  # nœuds du poignet sur le nouveau début du coup
			N_OFF_KNOTS = [4.0, 5.0] + N_OFF_KNOTS
			b = Bloc(**BLOC_L)
			cls = LameQ if name == "Q" else LameO
			d = cls(b, screen=name in ("O2", "Q"), **LAME_M, top_x=1.05, end_w=float(os.environ.get("STAB_M_END_W", "0")))
			write(d, target, d.rest, start=AL_END)
			check(target)
			raise SystemExit(0)
		if name == "Q3":
			af.FAR_END += ARM_EXT  # coupe du bras rallongé
			jf.frame_penalty = far_penalty
			d = LameQ3(os.environ["STAB_Q2"])
			d.write(target)
			check(target)
			raise SystemExit(0)
		if name == "L":
			for m in {id(af): af, id(jf.af): jf.af}.values():  # contrôle de la coupe sur le bras rallongé (deux instances du module)
				m.FAR_END += ARM_EXT
			d = Bloc(**BLOC_L)
			print(f"L : ligne x {d.x_line:.4f} (image {d.t_line:g}), recroisement de P à {d.t_cross:.2f}, raccord {d.t_a:g} → {d.t_b:g}, rallonge {ARM_EXT:g}")
			write(d, target, d.rest, keys=d.keys())
			check(target)
			raise SystemExit(0)
		if name == "K":
			d = MainHaute(**MAIN_K, **HZ_VARIANTS["H"])
			write(d, target, d.rest, start=AL_END)
			check(target)
			raise SystemExit(0)
		if name == "J":
			d = Arret(Horizon(**HZ_VARIANTS["H"]), **ARRET_J)
			write(d, target, d.rest, start=AL_END)
			check(target)
			raise SystemExit(0)
		if name == "F":
			d = MonteeF(Horizon(**HZ_VARIANTS["E2"]), **MONTEE_F)
			write(d, target, d.rest, start=d.ts)
			check(target)
			raise SystemExit(0)
		if name in MONTEE_VARIANTS:
			v = MONTEE_VARIANTS[name]
			d = Montee(Horizon(**HZ_VARIANTS[v["base"]]), v["ts"], v["te"])
			write(d, target, d.rest, start=v["ts"])
			check(target)
			raise SystemExit(0)
		if name in HZ_VARIANTS:
			d = Horizon(**HZ_VARIANTS[name])
			write(d, target, d.rest, start=AL_END)
			check(target)
			raise SystemExit(0)
		if name in ("A2", "A3"):
			d = Tenue(rot_end=float(os.environ.get("STAB_ROT_END", "28")))
			if name == "A3":
				d.soft_start(float(os.environ.get("STAB_JOIN", "20.5")), float(os.environ.get("STAB_START_K", "1.0")))
		else:
			d = Descente(VARIANTS[name])
		write(d, target, d.rest)
		check(target)
	elif cmd == "check":
		check(sys.argv[2] if len(sys.argv) > 2 else OUT_DEFAULT)
	else:
		raise SystemExit(__doc__)
