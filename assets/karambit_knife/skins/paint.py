# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "pillow", "scipy"]
# ///
"""Peint un skin du karambit (#827) : un module par skin dans ce dossier, avec une fonction paint(kn).

`uv run assets/karambit_knife/skins/paint.py <cuisson> <skin> <sortie> [--flat <profil>]`
<cuisson> : `blender -b --factory-startup --python tools/skins/bake_maps.py -- <cuisson> --glb <build_skin_model.glb>`.
Sortie : BLADE_<Carte>.png (Color, Rough, Metal, Normal), à ranger sous assets/skins/<skin>/Karambit. Le manche garde ses
cartes d'origine.
--flat : couleur peinte à sa place sur la toile, <profil>_A.png (repos) et <profil>_B.png (Inspect).
Skin « origine » : cartes d'origine telles quelles (comparaison). Skin « mire » : dessine puis
dégrade la fausse illustration dans <sortie>/mire.png avant de la poser (test de la chaîne).
"""

import importlib
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402


def test_chart(kn, out_dir):
	"""Cette méthode permet de passer la mire par toute la chaîne et de mesurer l'erreur de recalage sur la toile (px)."""
	import mire
	from scipy import ndimage

	path = os.path.join(out_dir, "mire.png")
	mire.distort(mire.draw(kn)).save(path)
	rgb, exact = mire.paint(kn, path)
	# décalage local par corrélation de blocs de 160 px entre la mire recalée et la mire exacte
	a, b = rgb.mean(-1), exact.mean(-1)
	shifts = []
	for y in range(0, common.H - 160, 80):
		for x in range(0, common.W - 160, 80):
			if kn.sil[y : y + 160, x : x + 160].mean() < 0.9:
				continue
			p, q = a[y : y + 160, x : x + 160], b[y : y + 160, x : x + 160]
			fp, fq = np.fft.rfft2(p - p.mean()), np.fft.rfft2(q - q.mean())
			cc = np.fft.irfft2(fp * np.conj(fq), s=p.shape)
			dy, dx = np.unravel_index(np.argmax(ndimage.gaussian_filter(cc, 1, mode="wrap")), cc.shape)
			shifts.append(np.hypot((dy + 80) % 160 - 80, (dx + 80) % 160 - 80))
	print(f"[mire] erreur de recalage : moyenne {np.mean(shifts):.1f} px, max {np.max(shifts):.1f} px de toile ({len(shifts)} blocs)")


def main():
	"""Cette méthode permet de peindre le skin demandé, d'écrire ses cartes et les aperçus à plat."""
	bake_dir, name, out_dir = sys.argv[1:4]
	os.makedirs(out_dir, exist_ok=True)
	kn = common.Knife(bake_dir)
	if name == "mire":
		test_chart(kn, out_dir)
	elif name != "origine":
		importlib.import_module(name).paint(kn)
	kn.save(out_dir)
	print(f"[skin] {name} -> {out_dir}")
	if "--flat" in sys.argv:
		prefix = sys.argv[sys.argv.index("--flat") + 1]
		kn.flat_view(prefix + "_A.png"), kn.flat_view(prefix + "_B.png", face_b=True)


main()
