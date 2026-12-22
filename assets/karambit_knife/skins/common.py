"""Outils communs des skins du karambit (#769, #827) : la partie métal du couteau sur une toile de dessin.

**Un skin du karambit n'habille que la lame et l'anneau** (pièces `Blade` et `Frame`, cartes BLADE_*), décision de
l'utilisateur : le manche (`Handle`, `HandleStuds`) garde toujours ses cartes d'origine, qu'un skin ne fournit pas
(`WeaponSkins` remet alors celles du viewmodel).

La toile (2520 x 1080, la taille du gabarit donné au modèle d'image) porte deux éléments séparés, placés par `PLACE` : la
lame, aussi grande que possible, et l'anneau. Chacun est vu par la face A, celle du repos : pointe à droite, tranchant
(creux) en haut. La lame est tournée pour que sa corde soit horizontale : à l'écran elle monte de 15° au repos et descend
de 39° à l'Inspect, contre 27° de montée sur le profil. La face B, celle de l'Inspect, lit la même toile à travers
l'épaisseur : le dessin y est en miroir, mais toujours à l'endroit. Dessus, dessous et bouts (`thick`) sont dépliés contre
le bord qu'ils touchent : une bande (`band`) large de la demi-épaisseur, dont le bord extérieur est le milieu de la tranche.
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
MARGIN = 36  # blanc laissé autour de chaque élément (px de toile)
# Place de chaque pièce : rotation (degrés, sens horaire à l'écran), px de toile par unité, coin de la toile où elle est
# calée (0 : gauche ou haut, 1 : droite ou bas). Cherché pour la plus grande lame qui laisse l'anneau à ~960 px par unité :
# rendue à 1493 px de large par le modèle d'image, l'illustration y garde la finesse des cartes (562 texels par unité).
PLACE = {"Blade": (27.0, 1480.0, (0, 0)), "Frame": (0.0, 962.0, (1, 1))}
TEXTURES = os.path.join(ROOT, "assets", "karambit_knife", "textures_cgtrader")
MAPS_OF = {"BLADE": ("Blade", "Frame")}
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
	"""Le karambit prêt à repeindre : les cartes de sa partie métal (`cards`) et la toile de dessin."""

	def __init__(self, bake_dir):
		"""Cette méthode permet de charger la cuisson (bake_maps.py --glb) et les cartes d'origine, de placer la lame et
		l'anneau sur la toile, puis chaque texel dessus."""
		self.cards, self.half, self.frame = {}, {}, {}
		for name, parts in MAPS_OF.items():
			maps = {k: os.path.join(TEXTURES, f"{name}_{k}.png") for k in ("Color", "Rough", "Metal", "Normal")}
			c = self.cards[name] = Card(name, ms.Mat("karambit", name, bake_dir, maps))
			c.m.den = np.load(os.path.join(bake_dir, f"{name}.npz"))["den"]
			c.x = c.m.pos[..., 0]
			c.face_b = c.m.nrm[..., 0] > 0  # repère du couteau (Blender) : x épaisseur (face A vers -x), +y pointe, +z dos
			c.piece = {n: c.m.obj(n) & c.m.cov for n in parts}
			c.u, c.v = np.full_like(c.x, -1e4), np.full_like(c.x, -1e4)
			for n, sel in c.piece.items():
				self._fit(n, c.m.pos[sel])
				c.u[sel], c.v[sel] = self.to_canvas(n, c.m.pos[sel][:, 1], c.m.pos[sel][:, 2])
		self._silhouettes()
		for c in self.cards.values():
			self._unfold(c)

	def _fit(self, name, pos):
		"""Cette méthode permet de calculer le repère d'une pièce sur la toile (axes, échelle, origine) depuis `PLACE`, bande
		dépliée comprise."""
		self.half[name] = float(np.percentile(np.abs(pos[:, 0]), 99.5))
		deg, s, corner = PLACE[name]
		a = np.radians(deg)
		right, down = np.array([np.cos(a), -np.sin(a)]), np.array([np.sin(a), np.cos(a)])
		q = np.c_[pos[:, 1:] @ right, pos[:, 1:] @ down] * s
		pad = MARGIN + self.half[name] * s
		lo, hi = q.min(0) - pad, q.max(0) + pad
		o = np.where(np.array(corner) == 0, -lo, np.array([W, H]) - hi)
		self.frame[name] = (right, down, s, o)

	def to_canvas(self, name, y, z):
		"""Cette méthode permet de convertir des positions d'une pièce (y vers la pointe, z vers le dos) en pixels de toile."""
		right, down, s, o = self.frame[name]
		p = np.stack([np.asarray(y), np.asarray(z)], -1)
		return p @ right * s + o[0], p @ down * s + o[1]

	def _silhouettes(self):
		"""Cette méthode permet de rastériser la silhouette de la lame et de l'anneau, leur distance au bord et leur bande
		dépliée (`band`), trou de l'anneau compris ; refuse un placement où les deux éléments se touchent."""
		self.sil_of, self.band_of = {}, {}
		for c in self.cards.values():
			for n, sel in c.piece.items():
				a = np.zeros((H, W), bool)
				a[np.clip(c.v[sel].astype(int), 0, H - 1), np.clip(c.u[sel].astype(int), 0, W - 1)] = True
				a = ndimage.binary_closing(a, iterations=6)
				a = ndimage.binary_fill_holes(a) if n == "Blade" else a
				self.sil_of[n] = ndimage.gaussian_filter(a.astype(np.float32), 2) > 0.5
				self.band_of[n] = (ndimage.distance_transform_edt(~self.sil_of[n]) <= self.half[n] * self.frame[n][2]) & ~self.sil_of[n]
		full = {n: self.sil_of[n] | self.band_of[n] for n in self.sil_of}
		self.gap = float(ndimage.distance_transform_edt(~full["Blade"])[full["Frame"]].min())
		if self.gap < MARGIN / 2:
			raise SystemExit(f"[karambit] lame et anneau à {self.gap:.0f} px sur la toile : revoir PLACE")
		self.sil, self.band = self.sil_of["Blade"] | self.sil_of["Frame"], self.band_of["Blade"] | self.band_of["Frame"]
		self.dist = ndimage.distance_transform_edt(self.sil)
		self.full = self.sil | self.band  # tout ce que l'illustration doit couvrir

	def _unfold(self, c):
		"""Cette méthode permet de pousser les texels de tranche hors de la silhouette, selon leur normale de profil, d'autant
		qu'ils s'éloignent de la face : dessus et dessous lisent la bande au lieu d'étirer le bord du dessin."""
		near = ndimage.map_coordinates(self.dist, [c.v.ravel(), c.u.ravel()], order=1, mode="constant").reshape(c.u.shape)
		c.thick = np.zeros_like(c.x)
		for name, sel in c.piece.items():
			right, down, s, _ = self.frame[name]
			n = c.m.nrm[sel][:, 1:]
			nu, nv = n @ right, n @ down
			flat = np.hypot(nu, nv)
			thick = smooth(0.5, 0.85, flat) * (near[sel] < EDGE_NEAR * s)
			push = np.clip(self.half[name] - np.abs(c.x[sel]), 0, None) * s * thick / np.maximum(flat, 1e-3)
			c.thick[sel] = thick
			c.u[sel], c.v[sel] = c.u[sel] + nu * push, c.v[sel] + nv * push

	def sample(self, c, img):
		"""Cette méthode permet de lire une image de toile (H x W ou H x W x 3) sur les texels d'une série de cartes, adoucie
		au pas des texels de chaque pièce : la toile est ~2 fois plus fine qu'eux, un trait fin y crénellerait."""
		if img.ndim == 3:
			return np.stack([self.sample(c, img[..., i]) for i in range(img.shape[2])], -1)
		out = np.zeros_like(c.u, dtype=np.float32)
		for name, sel in c.piece.items():
			step = self.frame[name][2] / float(np.median(c.m.den[sel]))
			soft = ndimage.gaussian_filter(img.astype(np.float32), 0.35 * step)
			out[sel] = ndimage.map_coordinates(soft, [c.v[sel], c.u[sel]], order=1, mode="nearest")
		return out

	def save(self, out_dir, relief=0.8):
		"""Cette méthode permet d'écrire les quatre cartes du skin (BLADE_<Carte>.png) dans out_dir."""
		for c in self.cards.values():
			ms.write(out_dir, c.name, c.m, c.color, c.rough, c.metal, add_relief(c.m, c.height, relief))

	def flat_view(self, path, face_b=False):
		"""Cette méthode permet d'écrire la couleur peinte à sa place sur la toile (face A, ou B telle qu'on la voit : en
		miroir), pour régler un dessin en quelques secondes sans rendu 3D."""
		img, seen = np.ones((H // 2, W // 2, 3), np.float32), np.zeros((H // 2, W // 2), bool)
		for c in self.cards.values():
			for name, piece in c.piece.items():
				sel = piece & (c.face_b == face_b) & (np.abs(c.m.nrm[..., 0]) > 0.3)
				u, v = self.to_canvas(name, c.m.pos[sel][:, 1], c.m.pos[sel][:, 2])
				x, y = (u / 2).astype(int).clip(0, W // 2 - 1), (v / 2).astype(int).clip(0, H // 2 - 1)
				img[y, x], seen[y, x] = np.clip(c.color[sel], 0, 1), True
		hole = ~seen & ndimage.binary_closing(seen, iterations=2)
		_, (iy, ix) = ndimage.distance_transform_edt(~seen, return_indices=True)
		img[hole] = img[iy[hole], ix[hole]]
		out = Image.fromarray((img * 255).astype(np.uint8))
		(out.transpose(Image.FLIP_LEFT_RIGHT) if face_b else out).save(path)
