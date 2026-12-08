# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Étape 0 (#694) : silhouette de l'arme tirée des pixels, fumée et socle exclus.
# Critère : texture locale (écart type de la clarté sur 5 px). Le fond et la fumée sont lisses (p99 du fond < 1),
# la pierre et la bande de la poignée sont grenues, même là où elles sont aussi sombres que le fond (poignée, bas de lame).
# Au-dessus du socle (y >= Y_SOCLE), la pointe se découpe en sombre sur le plateau clair : seuil de clarté.
# Sortie : controle/masque.npy, controle/masque_superpose.png.
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi
from skimage import draw, measure, morphology

REF = Path(sys.argv[1])
OUT = Path(__file__).parent / "controle"
OUT.mkdir(exist_ok=True)

T_TEXTURE = 4.0  # écart type local (5 px) lissé : fond p99 ≈ 1, fumée < 3, pierre et bande > 5
Y_SOCLE = 950
T_POINTE = 50  # sur le plateau : pointe < 50 < plateau (60-120)
X_POINTE = (430, 570)

img = np.asarray(Image.open(REF).convert("RGB")).astype(np.float32)
lum = 0.2126 * img[..., 0] + 0.7152 * img[..., 1] + 0.0722 * img[..., 2]

mu = ndi.uniform_filter(lum, 5)
sd = np.sqrt(np.maximum(ndi.uniform_filter(lum * lum, 5) - mu * mu, 0))
tex = ndi.gaussian_filter(sd, 1.5) > T_TEXTURE
tex[Y_SOCLE:] = False
tex = morphology.closing(tex, morphology.disk(3))
tex = ndi.binary_fill_holes(tex)
tex = morphology.opening(tex, morphology.disk(3))  # coupe les filaments de fumée
lab = measure.label(tex)
props = sorted(measure.regionprops(lab), key=lambda p: -p.area)
arme = lab == props[0].label
print("composante principale", props[0].area, "suivantes", [int(p.area) for p in props[1:4]])

# pointe sur le plateau
lum_s = ndi.gaussian_filter(lum, 1.5)
bas = np.zeros_like(arme)
bas[Y_SOCLE - 2 : 1000, X_POINTE[0] : X_POINTE[1]] = lum_s[Y_SOCLE - 2 : 1000, X_POINTE[0] : X_POINTE[1]] < T_POINTE
bas = morphology.opening(bas, morphology.disk(2))
bl = measure.label(bas)
contact = set(np.unique(bl[Y_SOCLE - 2][arme[Y_SOCLE - 3]])) - {0}
for k in contact:
    arme |= bl == k
print("morceaux de pointe", contact)

arme = morphology.closing(arme, morphology.disk(2))
arme = ndi.binary_fill_holes(arme)
# la fenêtre de texture (5 px) et le lissage débordent de 3 à 5 px vers l'extérieur (mesuré sur la poignée, le
# pommeau et la pointe d'épaulement gauche) : érosion de 3 px pour retomber sur le bord vu
arme = morphology.erosion(arme, morphology.disk(3))
# fumée posée sur l'épaulement droit (x 445-565) : rien au-dessus du bord supérieur, relevé à l'œil
yy, xx = np.mgrid[0 : arme.shape[0], 0 : arme.shape[1]]
bord_sup = 337 + (xx - 438) * (347 - 337) / (565 - 438)
arme[(xx > 445) & (xx < 570) & (yy < bord_sup) & (yy > 280)] = False
# bas de lame (y >= Y_BAS) : pierre sombre sous la fumée verte, la texture y suit la fumée et rate la bande gauche.
# Contour retracé à l'œil sur l'image contrastée ×3 (controle/gc_1..3.png, ref_contraste.png), coordonnées source.
Y_BAS = 560
LAME_BAS = [
    (283, 560), (293, 600), (315, 650), (338, 700), (355, 750), (370, 780), (390, 800), (412, 850), (422, 858),
    (420, 868), (427, 880), (430, 900), (438, 908), (445, 930), (458, 960), (472, 988),  # bord gauche, entailles
    (490, 983), (520, 965), (553, 960),  # bout cassé
    (553, 900), (553, 780), (551, 700), (550, 620), (550, 560),  # bord droit
]
rr, cc = draw.polygon([p[1] for p in LAME_BAS], [p[0] for p in LAME_BAS], arme.shape)
bas_poly = np.zeros_like(arme)
bas_poly[rr, cc] = True
arme[Y_BAS:] = bas_poly[Y_BAS:]
lab = measure.label(arme)
arme = lab == max(measure.regionprops(lab), key=lambda p: p.area).label
np.save(OUT / "masque.npy", arme)
ys, xs = np.nonzero(arme)
print("boite", xs.min(), ys.min(), xs.max(), ys.max(), "aire", arme.sum())

ov = img.copy()
ov[arme] = ov[arme] * 0.6 + np.array([255, 40, 40]) * 0.4
edge = arme ^ morphology.erosion(arme, morphology.disk(1))
ov[edge] = [255, 230, 0]
Image.fromarray(ov.clip(0, 255).astype(np.uint8)).save(OUT / "masque_superpose.png")
