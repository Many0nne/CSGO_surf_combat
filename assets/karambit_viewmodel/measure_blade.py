# Usage : uv run --with pillow --with numpy python assets/karambit_viewmodel/measure_blade.py <dossier> <capture.png> <masque.png> [...]
import sys
import numpy as np
from PIL import Image

sys.stdout.reconfigure(encoding="utf-8")
D = sys.argv[1].rstrip("/") + "/"


def stats(name, mask_name):
    """Cette méthode permet de mesurer la teinte moyenne et le contraste de la lame d'une capture, via son masque vert."""
    im = np.asarray(Image.open(D + name).convert("RGB")).astype(float) / 255
    mk = np.asarray(Image.open(D + mask_name).convert("RGB")).astype(float) / 255
    m = (mk[..., 1] > 0.6) & (mk[..., 0] < 0.5) & (mk[..., 2] < 0.5)
    m[:268] = False
    m[:, 1626:] = False
    px = im[m]
    mean = px.mean(0)
    mx, mn = mean.max(), mean.min()
    sat_mean = (mx - mn) / max(mx, 1e-6)
    pmx, pmn = px.max(1), px.min(1)
    sat_px = np.median((pmx - pmn) / np.maximum(pmx, 1e-6))
    lum = px @ [0.2126, 0.7152, 0.0722]
    p = np.percentile(lum, [10, 50, 90])
    print(f"{name}: {m.sum()} px, RGB moyen {np.round(mean * 255).astype(int)}, saturation de la teinte moyenne {sat_mean:.3f}, "
          f"saturation médiane par pixel {sat_px:.3f}, luminance p10/p50/p90 {p[0]:.2f}/{p[1]:.2f}/{p[2]:.2f}, écart p90-p10 {p[2]-p[0]:.2f}")


for n, mk in zip(sys.argv[2::2], sys.argv[3::2]):
    stats(n, mk)
