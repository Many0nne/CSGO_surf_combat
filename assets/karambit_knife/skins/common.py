"""Outils communs des skins du karambit (#769, #827) : tout le couteau sur une seule toile de profil.

Deux séries de cartes par skin (`MAPS_OF`) : BLADE habille la lame et l'anneau (`Blade`, `Frame`), GRIP le manche et ses
plots (`Handle`, `HandleStuds`). Le dessin ne connaît pas ce découpage : il se fait sur UNE toile de profil (2520 x 1080,
la taille du gabarit donné au modèle d'image), lue par chaque texel à sa place, donc continu de la pointe à l'anneau.

La toile montre le couteau comme le joueur le voit au repos : face A, pointe à droite, tranchant (creux) en haut. La face
B, celle de l'Inspect, lit la même toile à travers l'épaisseur : le dessin y est en miroir, mais toujours à l'endroit.
Dessus, dessous et bouts (`thick`) sont dépliés contre le bord qu'ils touchent : une bande autour de la silhouette,
large de la demi-épaisseur de la pièce (`band`), dont le bord extérieur est le milieu de la tranche.
"""

import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
sys.path.insert(0, os.path.join(ROOT, "tools", "skins"))
import make_skins as ms  # noqa: E402

mix, smooth, fbm, add_relief = ms.mix, ms.smooth, ms.fbm, ms.add_relief
STEEL = ms.STEEL
W, H = 2520, 1080
FILL = 0.92  # part de la largeur de la toile occupée par le couteau
TEXTURES = os.path.join(ROOT, "assets", "karambit_knife", "textures_cgtrader")
# Cartes d'origine : celles de la lame et de l'anneau suivent leur dépliage propre, celles du manche sont l'atlas du modèle
ORIGINAL = {"BLADE": "BLADE_{}.png", "GRIP": "Karambit_CG_{}.png"}
MAPS_OF = {"BLADE": ("Blade", "Frame"), "GRIP": ("Handle", "HandleStuds")}
EDGE_NEAR = 0.03  # un texel de tranche n'est déplié que s'il est à moins de cette distance du contour (unités)


class Card:
	"""Une série de cartes en cours de peinture : cartes d'origine, place de chaque texel sur la toile, face, pièce."""

	def __init__(self, name, mat):
		"""Cette méthode permet de partir des cartes d'origine d'un matériau cuit (`make_skins.Mat`)."""
		self.name, self.m = name, mat
		self.color, self.rough, self.metal = mat.color.copy(), mat.rough.copy(), mat.metal.copy()
		self.height = np.zeros((mat.H, mat.W), np.float32)

	def paint(self, a, rgb, rough, metal, detail=0.4, ao=0.5):
		"""Cette méthode permet de poser une encre (couleur, rugosité, métal) avec une opacité a (0 à 1) par texel, en
		gardant une part du détail d'origine et de l'occlusion cuite (même contrat que la M9)."""
		m = self.m
		a = np.clip(np.broadcast_to(np.asarray(a, np.float32), self.rough.shape), 0, 1)
		col = np.broadcast_to(np.asarray(rgb, np.float32), self.color.shape)
		col = col * mix(1, m.detail, detail)[..., None] * mix(1, m.ao, ao)[..., None]
		self.color = mix(self.color, col, a)
		self.rough = mix(self.rough, np.broadcast_to(np.asarray(rough, np.float32), self.rough.shape), a)
		self.metal = mix(self.metal, np.broadcast_to(np.asarray(metal, np.float32), self.metal.shape), a)


class Knife:
	"""Le karambit prêt à repeindre : ses deux séries de cartes (`cards`) et la toile de profil commune."""

	def __init__(self, bake_dir):
		"""Cette méthode permet de charger la cuisson (bake_maps.py --glb) et les cartes d'origine, de cadrer la toile sur
		le couteau et de placer chaque texel dessus."""
		self.cards = {}
		for name in MAPS_OF:
			maps = {k: os.path.join(TEXTURES, ORIGINAL[name].format(k)) for k in ("Color", "Rough", "Metal", "Normal")}
			self.cards[name] = Card(name, ms.Mat("karambit", name, bake_dir, maps))
		# repère du couteau (Blender) : x épaisseur (face A vers -x), +y pointe, +z dos
		pts = np.vstack([c.m.pos[c.m.cov] for c in self.cards.values()])[:, 1:]
		self.c = pts.mean(0)
		axis = np.linalg.svd((pts - self.c)[::7], full_matrices=False)[2][0]
		self.axis = axis * np.sign(axis[0])  # vers la pointe : droite de la toile
		self.down = np.array([-self.axis[1], self.axis[0]])  # vers le dos : bas de la toile
		q = np.c_[(pts - self.c) @ self.axis, (pts - self.c) @ self.down]
		lo, hi = q.min(0), q.max(0)
		self.s = FILL * W / (hi[0] - lo[0])  # pixels de toile par unité
		self.o = np.array([W / 2, H / 2]) - (lo + hi) / 2 * self.s
		self.half = {}
		for c in self.cards.values():
			self._place(c)
		self._silhouettes()
		for c in self.cards.values():
			self._unfold(c)

	def to_canvas(self, y, z):
		"""Cette méthode permet de convertir des positions du couteau (y vers la pointe, z vers le dos) en pixels de toile."""
		p = np.stack([np.asarray(y) - self.c[0], np.asarray(z) - self.c[1]], -1)
		return p @ self.axis * self.s + self.o[0], p @ self.down * self.s + self.o[1]

	def _place(self, c):
		"""Cette méthode permet de placer les texels d'une série de cartes sur la toile (u, v), par simple profil."""
		c.u, c.v = self.to_canvas(c.m.pos[..., 1], c.m.pos[..., 2])
		c.x = c.m.pos[..., 0]
		c.face_b = c.m.nrm[..., 0] > 0
		c.piece = {n: c.m.obj(n) & c.m.cov for n in MAPS_OF[c.name]}
		for n, sel in c.piece.items():
			self.half[n] = float(np.percentile(np.abs(c.x[sel]), 99.5))

	def _silhouettes(self):
		"""Cette méthode permet de rastériser la silhouette de chaque pièce puis du couteau, sa distance au bord et la
		bande dépliée (`band`) : une demi-épaisseur de la pièce la plus proche, trou de l'anneau compris."""
		self.sil_of, self.band = {}, np.zeros((H, W), bool)
		for c in self.cards.values():
			for n, sel in c.piece.items():
				a = np.zeros((H, W), bool)
				a[np.clip(c.v[sel].astype(int), 0, H - 1), np.clip(c.u[sel].astype(int), 0, W - 1)] = True
				self.sil_of[n] = ndimage.binary_opening(ndimage.binary_closing(a, iterations=6), iterations=2)
		self.sil_of["Handle"] |= self.sil_of.pop("HandleStuds")
		self.sil_of["Handle"] = ndimage.binary_fill_holes(self.sil_of["Handle"])
		self.sil_of["Blade"] = ndimage.binary_fill_holes(self.sil_of["Blade"])
		self.sil = np.any(list(self.sil_of.values()), 0)
		self.dist = ndimage.distance_transform_edt(self.sil)
		for n, a in self.sil_of.items():
			self.band |= ndimage.distance_transform_edt(~a) <= self.half[n] * self.s
		self.band &= ~self.sil
		self.full = self.sil | self.band  # tout ce que l'illustration doit couvrir

	def _unfold(self, c):
		"""Cette méthode permet de pousser les texels de tranche hors de la silhouette, selon leur normale de profil, d'autant
		qu'ils s'éloignent de la face : dessus et dessous lisent la bande au lieu d'étirer le bord du dessin."""
		n = c.m.nrm[..., 1:]
		nu, nv = n @ self.axis, n @ self.down
		flat = np.hypot(nu, nv)
		half = np.zeros_like(c.x)
		for name, sel in c.piece.items():
			half[sel] = self.half[name]
		near = ndimage.map_coordinates(self.dist, [c.v.ravel(), c.u.ravel()], order=1, mode="constant").reshape(c.u.shape)
		c.thick = smooth(0.5, 0.85, flat) * (near < EDGE_NEAR * self.s) * c.m.cov
		push = np.clip(half - np.abs(c.x), 0, None) * self.s * c.thick / np.maximum(flat, 1e-3)
		c.u, c.v = c.u + nu * push, c.v + nv * push

	def sample(self, c, img, order=1):
		"""Cette méthode permet de lire une image de toile (H x W ou H x W x 3) sur les texels d'une série de cartes."""
		co = [c.v.ravel(), c.u.ravel()]
		if img.ndim == 2:
			return ndimage.map_coordinates(img.astype(np.float32), co, order=order, mode="nearest").reshape(c.u.shape)
		return np.stack([self.sample(c, img[..., i], order) for i in range(img.shape[2])], -1)

	def save(self, out_dir, relief=0.8):
		"""Cette méthode permet d'écrire les huit cartes du skin (<BLADE|GRIP>_<Carte>.png) dans out_dir."""
		for c in self.cards.values():
			ms.write(out_dir, c.name, c.m, c.color, c.rough, c.metal, add_relief(c.m, c.height, relief))

	def flat_view(self, path, face_b=False):
		"""Cette méthode permet d'écrire la couleur peinte vue de profil (face A, ou B telle qu'on la voit : en miroir), pour
		régler un dessin en quelques secondes sans rendu 3D."""
		img = np.ones((H // 2, W // 2, 3), np.float32)
		depth = np.full((H // 2, W // 2), -np.inf)
		for c in self.cards.values():
			sel = c.m.cov & (c.face_b == face_b) & (np.abs(c.m.nrm[..., 0]) > 0.3)
			u, v = self.to_canvas(c.m.pos[sel][:, 1], c.m.pos[sel][:, 2])
			x, y = (u / 2).astype(int), (v / 2).astype(int)
			d = np.abs(c.x[sel])
			order = np.argsort(d)
			x, y, d, col = x[order], y[order], d[order], np.clip(c.color[sel][order], 0, 1)
			ok = d >= depth[y, x] - 0.01
			img[y[ok], x[ok]], depth[y[ok], x[ok]] = col[ok], d[ok]
		hole = np.isinf(depth) & ndimage.binary_closing(~np.isinf(depth), iterations=2)
		_, (iy, ix) = ndimage.distance_transform_edt(np.isinf(depth), return_indices=True)
		img[hole] = img[iy[hole], ix[hole]]
		out = Image.fromarray((img * 255).astype(np.uint8))
		(out.transpose(Image.FLIP_LEFT_RIGHT) if face_b else out).save(path)
