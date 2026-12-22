# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "numba"]
# ///
"""Ce que le joueur voit vraiment du karambit en 1re personne (#769, #827) : part de surface visible et pixels d'écran par
unité, pièce par pièce et face par face, au repos (Idle) et pendant l'Inspect, avant de placer un dessin.

`uv run assets/karambit_knife/skins/view_1p.py <karambit.glb> <rig.json> <sortie.npz>`
<karambit.glb> : build_skin_model.py, ou tools/preview/fetch_viewmodel.py Karambit. <rig.json> : rojo build puis dump_rig.luau.
Les poses viennent des pistes publiées (assets/karambit_viewmodel/export/anim_*.json), rejouées sur le rig du jeu.

Chaque image est rendue en tampon de profondeur 1920 x 1080 (FOV vertical 90°, celui du jeu), bras compris. La surface
du couteau est semée de points réguliers (DENSITY par unité) : un point est vu s'il est dans l'écran, tourné vers la
caméra et devant tout le reste. <sortie.npz> garde ces points (repère du modèle, pièce) et leur visibilité, que
`gabarit.py` projette sur le gabarit annoté.
"""

import json
import os
import struct
import sys

import numpy as np
from numba import njit, prange

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
ANIMS = os.path.join(ROOT, "assets", "karambit_viewmodel", "export")
W, H, FOV = 1920, 1080, 90.0
DENSITY = 300  # points de mesure par unité de longueur, sur la surface du couteau
STEP = 1 / 15  # pas de temps entre deux images mesurées de l'Inspect (s)
PIECES = ("Blade", "Frame", "Handle", "HandleStuds")
ARMS = ("RightHand", "RightLowerArm", "RightUpperArm", "LeftHand", "LeftLowerArm", "LeftUpperArm")


def box_triangles(n=24):
	"""Cette méthode permet de mailler finement une boîte unité : un bras passe derrière la caméra, et `zbuffer` écarte tout
	triangle qui touche le plan proche. En deux triangles par face, tout l'avant-bras disparaissait et le manche paraissait
	dégagé au repos, ce que la capture en jeu a démenti."""
	g = np.linspace(-0.5, 0.5, n + 1)
	a, b = (m.ravel() for m in np.meshgrid(g[:-1], g[:-1], indexing="ij"))
	d = 1 / n
	quads = [np.stack([(a, b), (a + d, b), (a + d, b + d)], 0), np.stack([(a, b), (a + d, b + d), (a, b + d)], 0)]
	flat = np.concatenate([q.transpose(2, 0, 1) for q in quads])  # triangles x sommets x (a, b)
	out = []
	for axis in range(3):
		for side in (-0.5, 0.5):
			out.append(np.insert(flat, axis, side, axis=2))
	return np.concatenate(out)


BOX = box_triangles()


def read_glb(path):
	"""Cette méthode permet de lire un .glb de fetch_viewmodel.py : par pièce, sommets, UV et triangles."""
	buf = open(path, "rb").read()
	size = struct.unpack_from("<I", buf, 12)[0]
	doc, blob = json.loads(buf[20 : 20 + size]), buf[28 + size :]

	def accessor(i):
		a = doc["accessors"][i]
		n = {"VEC3": 3, "VEC2": 2, "SCALAR": 1}[a["type"]]
		dtype = {5126: np.float32, 5125: np.uint32, 5123: np.uint16}[a["componentType"]]
		return np.frombuffer(blob, dtype, a["count"] * n, doc["bufferViews"][a["bufferView"]]["byteOffset"]).reshape(-1, n)

	out = {}
	for m in doc["meshes"]:
		p = m["primitives"][0]
		at = p["attributes"]
		tris = accessor(p["indices"]).reshape(-1, 3).astype(np.int64)
		out[m["name"]] = (accessor(at["POSITION"]).astype(np.float64), accessor(at["TEXCOORD_0"]).astype(np.float64), tris)
	return out


def cf(c):
	"""Cette méthode permet de convertir les 12 composantes d'un CFrame en matrice 4 x 4."""
	m = np.eye(4)
	m[:3, 3], m[:3, :3] = c[:3], np.reshape(c[3:], (3, 3))
	return m


class Rig:
	"""Le viewmodel du jeu dans le repère de la caméra (HumanoidRootPart), pièces posées par une image de piste."""

	def __init__(self, path):
		"""Cette méthode permet de charger le rig écrit par dump_rig.luau."""
		d = json.load(open(path))
		self.rest = {k: cf(v["cf"]) for k, v in d["parts"].items()}
		self.size = {k: np.array(v["size"]) for k, v in d["parts"].items()}
		self.motors = {m["p1"]: (m["p0"], cf(m["c0"]), cf(m["c1"])) for m in d["motors"]}

	def pose(self, frame):
		"""Cette méthode permet de calculer la matrice de chaque pièce animée pour une image de piste (Transform par pièce)."""
		done = {"HumanoidRootPart": self.rest["HumanoidRootPart"]}

		def solve(name):
			if name not in done:
				if name in self.motors and name in frame["poses"]:
					p0, c0, c1 = self.motors[name]
					done[name] = solve(p0) @ c0 @ cf(frame["poses"][name]) @ np.linalg.inv(c1)
				else:  # pièce soudée ou non animée
					done[name] = self.rest[name]
			return done[name]

		return {n: solve(n) for n in self.rest}


def frames_of(name, step=None):
	"""Cette méthode permet de lire les images d'une piste publiée, une tous les `step` s (la première seule sinon)."""
	frames = json.load(open(os.path.join(ANIMS, f"anim_{name}.json")))["frames"]
	if step is None:
		return frames[:1]
	times = np.array([f["t"] for f in frames])
	return [frames[i] for i in sorted({int(np.argmin(abs(times - t))) for t in np.arange(0, times[-1], step)})]


@njit(cache=True)
def zbuffer(tri, w, h, f, near):
	"""Cette méthode permet de rendre des triangles (repère caméra, regard -Z) en tampon de profondeur inverse (1/z)."""
	buf = np.zeros((h, w), np.float32)
	for k in range(tri.shape[0]):
		za, zb, zc = -tri[k, 0, 2], -tri[k, 1, 2], -tri[k, 2, 2]
		if za < near or zb < near or zc < near:
			continue
		ax, ay = w / 2 + f * tri[k, 0, 0] / za, h / 2 - f * tri[k, 0, 1] / za
		bx, by = w / 2 + f * tri[k, 1, 0] / zb, h / 2 - f * tri[k, 1, 1] / zb
		cx, cy = w / 2 + f * tri[k, 2, 0] / zc, h / 2 - f * tri[k, 2, 1] / zc
		d = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
		if abs(d) < 1e-9:
			continue
		x0, x1 = max(int(min(ax, bx, cx)), 0), min(int(max(ax, bx, cx)) + 1, w - 1)
		y0, y1 = max(int(min(ay, by, cy)), 0), min(int(max(ay, by, cy)) + 1, h - 1)
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				l1 = ((x + 0.5 - ax) * (cy - ay) - (y + 0.5 - ay) * (cx - ax)) / d
				l2 = ((bx - ax) * (y + 0.5 - ay) - (by - ay) * (x + 0.5 - ax)) / d
				if l1 >= -1e-6 and l2 >= -1e-6 and l1 + l2 <= 1 + 1e-6:
					iz = (1 - l1 - l2) / za + l1 / zb + l2 / zc
					if iz > buf[y, x]:
						buf[y, x] = iz
	return buf


@njit(cache=True, parallel=True)
def seen(p, n, buf, f, eps):
	"""Cette méthode permet de dire quels points (position, normale, repère caméra) sont vus, et à combien de pixels
	d'écran par unité (hors et dans le sens du regard : racine de l'aire projetée sur l'aire réelle)."""
	h, w = buf.shape
	out = np.zeros(p.shape[0], np.float32)
	for i in prange(p.shape[0]):
		z = -p[i, 2]
		if z < 0.05:
			continue
		dist = np.sqrt(p[i, 0] ** 2 + p[i, 1] ** 2 + z * z)
		cos = -(p[i, 0] * n[i, 0] + p[i, 1] * n[i, 1] + p[i, 2] * n[i, 2]) / dist
		if cos <= 0:
			continue
		x, y = int(np.floor(w / 2 + f * p[i, 0] / z)), int(np.floor(h / 2 - f * p[i, 1] / z))
		if x < 0 or y < 0 or x >= w or y >= h or 1 / z < buf[y, x] - eps / (z * z):
			continue
		out[i] = f / z * np.sqrt(cos * dist / z)
	return out


def surface_points(mesh):
	"""Cette méthode permet de semer des points à pas constant sur la surface d'une pièce ; renvoie points, normales de
	face et aire portée par chaque point."""
	rng = np.random.default_rng(1)
	pos, _, tris = mesh
	a, b, c = (pos[tris[:, i]] for i in range(3))
	cr = np.cross(b - a, c - a)
	area = np.linalg.norm(cr, axis=1) / 2
	n = rng.multinomial(int(area.sum() * DENSITY**2), area / area.sum())
	k = np.repeat(np.arange(len(tris)), n)
	u, v = rng.random(len(k)), rng.random(len(k))
	u, v = np.where(u + v > 1, 1 - u, u), np.where(u + v > 1, 1 - v, v)
	p = a[k] + (b - a)[k] * u[:, None] + (c - a)[k] * v[:, None]
	return p, (cr / np.maximum(np.linalg.norm(cr, axis=1, keepdims=True), 1e-12))[k], np.full(len(k), area.sum() / len(k))


def main():
	"""Cette méthode permet de mesurer le repos et l'Inspect, d'écrire les points et leur visibilité, et le tableau."""
	glb, rig_path, out = sys.argv[1:4]
	mesh, rig = read_glb(glb), Rig(rig_path)
	focal = H / 2 / np.tan(np.radians(FOV / 2))
	# .glb de build_skin_model.py (axes de la Handle) ou de fetch_viewmodel.py (axes de la place, à tourner) ; dans les
	# deux cas, la boîte de la Handle est centrée sur l'origine de la pièce
	turn = rig.rest["Handle"][:3, :3]
	if np.abs(np.ptp(mesh["Handle"][0], axis=0) - rig.size["Handle"]).max() < 0.002:
		turn = np.eye(3)
	h = mesh["Handle"][0] @ turn
	origin = (h.min(0) + h.max(0)) / 2
	gap = np.abs(np.ptp(h, axis=0) - rig.size["Handle"]).max()
	if gap > 0.002:
		sys.exit(f"[view_1p] boîte de la Handle à {gap:.4f} de sa taille : le .glb ne correspond pas au rig")

	pts, nrm, area, piece = [], [], [], []
	for i, name in enumerate(PIECES):
		p, n, a = surface_points(mesh[name])
		pts.append(p), nrm.append(n), area.append(a), piece.append(np.full(len(p), i))
	pts, nrm, area, piece = np.vstack(pts), np.vstack(nrm), np.concatenate(area), np.concatenate(piece)
	local_p, local_n = pts @ turn - origin, nrm @ turn
	knife = np.vstack([mesh[n][0][mesh[n][2]] for n in PIECES]).reshape(-1, 3)
	knife = knife @ turn - origin
	result = {}
	# repos_nu : le repos sans les bras, pour distinguer ce que cache le bras de ce que cache la garde
	for name, frames in (("repos", frames_of("Idle")), ("repos_nu", frames_of("Idle")), ("inspect", frames_of("Inspect", STEP))):
		rows = []
		for fr in frames:
			pose = rig.pose(fr)
			m = pose["Handle"]
			tri = [(knife @ m[:3, :3].T + m[:3, 3]).reshape(-1, 3, 3)]
			for arm in ARMS:
				if name != "repos_nu" and arm in pose and rig.size[arm].max() > 0.3:
					tri.append((BOX * rig.size[arm]) @ pose[arm][:3, :3].T + pose[arm][:3, 3])
			buf = zbuffer(np.ascontiguousarray(np.vstack(tri)), W, H, focal, 0.05)
			rows.append(seen(np.ascontiguousarray(local_p @ m[:3, :3].T + m[:3, 3]), np.ascontiguousarray(local_n @ m[:3, :3].T), buf, focal, 0.006))
		result[name] = np.array(rows)
		result[name + "_t"] = np.array([f["t"] for f in frames])
	np.savez_compressed(out, points=pts, normals=nrm, piece=piece, area=area, pieces=np.array(PIECES), **result)

	# faces : A = celle que le joueur voit au repos, B = l'autre ; tranche entre les deux (épaisseur = axe le plus court)
	c0 = pts.mean(0)
	flat = np.linalg.svd(pts[::20] - c0, full_matrices=False)[2][2]
	side = nrm @ flat
	if (result["repos"][0][side > 0.5] > 0).mean() < 0.5:
		flat, side = -flat, -side
	print("pièce        face      aire u²  | repos : vu %  px/u méd | inspect : vu >= 1 image %  vu (moy.) %  px/u méd  p90")
	for i, name in enumerate(PIECES):
		for label, m in (("face A", side > 0.5), ("face B", side < -0.5), ("tranche", abs(side) <= 0.5)):
			sel = (piece == i) & m
			if not sel.any():
				continue
			r, q = result["repos"][0][sel], result["inspect"][:, sel]
			med = np.median(r[r > 0]) if (r > 0).any() else 0
			qv = q[q > 0]
			print(
				f"{name:12s} {label:8s} {area[sel].sum():7.3f}  | {100 * (r > 0).mean():5.1f}  {med:6.0f}            |"
				f" {100 * (q > 0).any(0).mean():5.1f}  {100 * (q > 0).mean():5.1f}  {np.median(qv) if len(qv) else 0:6.0f} {np.percentile(qv, 90) if len(qv) else 0:6.0f}"
			)
	print(f"[view_1p] inspect : {len(result['inspect'])} images, {result['inspect_t'][-1]:.2f} s ; face A = {flat.round(3)} -> {out}")


if __name__ == "__main__":
	main()
