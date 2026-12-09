# /// script
# dependencies = ["pillow", "numpy", "scipy"]
# ///
# Cette méthode permet de voir en quelques secondes, sans Blender, les sclères polaires de l'œil étape 3 reprojetées en
# vue de face (globe = cadre) à côté de la référence ×4, lorsqu'on règle nombre et épaisseur des vaisseaux.
# uv run oeil3_apercu.py <sortie.png> R1 O3C O3A O3B
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy.ndimage import map_coordinates

R = Path(__file__).parent
T = 420


# Cette méthode permet de reprojeter une texture polaire (rayon UV ∝ θ, 90° au bord) en vue de face orthographique.
def face(pol):
    n = T
    yy, xx = np.mgrid[0:n, 0:n]
    x, z = (xx + 0.5) / (n / 2) - 1, 1 - (yy + 0.5) / (n / 2)
    r = np.hypot(x, z)
    th = np.arcsin(np.clip(r, 0, 1))
    phi = np.arctan2(z, x)
    rho = th / (np.pi / 2) * 0.5
    m = pol.shape[0]
    u, v = 0.5 + rho * np.cos(phi), 0.5 + rho * np.sin(phi)
    cols, lig = u * m - 0.5, (1 - v) * m - 0.5
    out = np.stack([map_coordinates(pol[..., c], [lig, cols], order=1) for c in range(3)], -1)
    out[r > 1] = 0.08
    return out


ref = Image.open(R / "controle" / "oeil0_reference_x4.png").convert("RGB")
# globe de la référence : centre (240, 246), rayon 200 px (iris 104 px = 0,52)
ref = ref.crop((40, 46, 440, 446)).resize((T, T), Image.LANCZOS)
ims = [("REF", ref)]
for nom in sys.argv[2:]:
    pol = np.asarray(Image.open(R / "oeil" / "pose" / nom / "oeil_sclere.png").convert("RGB"), float) / 255
    ims.append((nom, Image.fromarray((np.clip(face(pol), 0, 1) * 255).astype(np.uint8))))
try:
    F = ImageFont.truetype("arialbd.ttf", 22)
except OSError:
    F = ImageFont.load_default()
out = Image.new("RGB", (len(ims) * (T + 8), T + 34), (30, 30, 30))
d = ImageDraw.Draw(out)
for i, (t, im) in enumerate(ims):
    out.paste(im, (i * (T + 8), 34))
    d.text((i * (T + 8) + 6, 4), t, fill=(255, 230, 0), font=F)
out.save(sys.argv[1])
print("ECRIT", sys.argv[1])
