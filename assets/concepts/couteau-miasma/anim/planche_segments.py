# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""Planche des segments d'une référence découpée (#694, A7) : une ligne par segment, N images régulièrement réparties
entre son début et sa fin, étiquetées (numéro du segment, instant). Sert à nommer chaque animation de la liste.

Usage : uv run planche_segments.py <video> <segments.json> <sortie.jpg> [n_par_ligne] [premier] [dernier]
"""

import io
import os
import json
import subprocess
import sys

import imageio_ffmpeg
from PIL import Image, ImageDraw, ImageFont

FF = imageio_ffmpeg.get_ffmpeg_exe()
CW, CH = int(os.environ.get("CW", 320)), int(os.environ.get("CH", 180))
FONT = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 16)


# Cette méthode permet d'extraire une image de la vidéo à l'instant t, à la taille d'une case.
def grab(video, t):
    cmd = [FF, "-v", "error", "-ss", f"{t:.3f}", "-i", video, "-frames:v", "1", "-vf", f"scale={CW}:{CH}",
           "-f", "image2pipe", "-c:v", "png", "-"]
    return Image.open(io.BytesIO(subprocess.run(cmd, capture_output=True, check=True).stdout)).convert("RGB")


if __name__ == "__main__":
    video, segs, out = sys.argv[1], json.load(open(sys.argv[2]))["segments"], sys.argv[3]
    n = int(sys.argv[4]) if len(sys.argv) > 4 else 6
    a = int(sys.argv[5]) if len(sys.argv) > 5 else 1
    b = int(sys.argv[6]) if len(sys.argv) > 6 else len(segs)
    rows = list(range(a, b + 1))
    sheet = Image.new("RGB", (CW * n, CH * len(rows)), "black")
    d = ImageDraw.Draw(sheet)
    for r, k in enumerate(rows):
        t0, t1 = segs[k - 1]
        for c in range(n):
            t = t0 + (t1 - t0) * c / (n - 1)
            sheet.paste(grab(video, t), (c * CW, r * CH))
            d.rectangle((c * CW, r * CH, c * CW + 120, r * CH + 22), fill=(150, 20, 20))
            d.text((c * CW + 4, r * CH + 2), f"#{k}  {t:.2f}s", fill="white", font=FONT)
    sheet.save(out, quality=85)
    print("OK", out)
