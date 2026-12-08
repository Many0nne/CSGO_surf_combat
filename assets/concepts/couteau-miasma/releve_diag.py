# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Diagnostic (#694) : écart de clarté au fond modélisé et texture locale, pour séparer poignée et bas de lame du fond.
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

REF = Path(sys.argv[1])
OUT = Path(__file__).parent / "controle"
img = np.asarray(Image.open(REF).convert("RGB")).astype(np.float32)
lum = 0.2126 * img[..., 0] + 0.7152 * img[..., 1] + 0.0722 * img[..., 2]
H, W = lum.shape

# fond : surface quadratique ajustée sur les colonnes de bord (hors arme et socle)
yy, xx = np.mgrid[0:H, 0:W]
sel = ((xx < 190) | (xx > 640)) & (yy < 930)
A = np.stack([np.ones_like(xx), xx, yy, xx * xx, yy * yy, xx * yy], -1).astype(np.float64) / 1.0
A[..., 1] /= W
A[..., 2] /= H
A[..., 3] /= W * W
A[..., 4] /= H * H
A[..., 5] /= W * H
coef, *_ = np.linalg.lstsq(A[sel], ndi.median_filter(lum, 9)[sel], rcond=None)
bg = A @ coef
diff = ndi.gaussian_filter(lum, 1.0) - bg
print("diff fond : p50 p99 =", np.percentile(diff[sel], [50, 99]))

mu = ndi.uniform_filter(lum, 7)
sd = np.sqrt(np.maximum(ndi.uniform_filter(lum * lum, 7) - mu * mu, 0))
print("ecart type fond p50 p99 =", np.percentile(sd[sel], [50, 99]))
# saturation verte de la fumée
g_exc = img[..., 1] - 0.5 * (img[..., 0] + img[..., 2])
print("vert fond p99", np.percentile(g_exc[sel], 99))

Image.fromarray(np.clip(diff * 4 + 40, 0, 255).astype(np.uint8)).save(OUT / "diag_diff.png")
Image.fromarray(np.clip(sd * 12, 0, 255).astype(np.uint8)).save(OUT / "diag_texture.png")
np.save(OUT / "diff.npy", diff)
np.save(OUT / "sd.npy", sd)
