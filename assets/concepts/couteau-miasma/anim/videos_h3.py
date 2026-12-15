# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "imageio-ffmpeg", "numpy"]
# ///
"""Vidéo, planche et couverture Studio de l'étape H3 (#694) :
- vidéo H2 | H3 synchronisés sur le clic (×1 trois fois, puis ×0,25), sans référence ;
- planche des instants clés des deux versions, avec les mesures des bras de H3 ;
- couverture des bras mesurée sur le rendu Studio à fond uni (pixels couleur peau : rouge > bleu, fond bleu-gris),
  image par image, écrite dans `couverture_studio.json`.

Usage : uv run videos_h3.py <images_h2> <controle_h2.json> <images_h3> <images_h3_fond_uni> <controle_h3.json> <sortie>
"""

import glob
import json
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

from videos_a3 import FONT, FPS, frames_of
from videos_h1 import planche, video_comparee


# Cette méthode permet de mesurer la part de l'écran couverte par les bras sur une image rendue à fond uni (et dans le
# centre 0,25-0,75) : pixels couleur peau (rouge nettement au-dessus du bleu, vert entre les deux), l'œil rouge exclu.
def couverture_studio(chemin):
    a = np.asarray(Image.open(chemin).convert("RGB")).astype(int)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    m = (r > 100) & (r - b > 15) & (r - b < 80) & (g - b > 5) & (r - g < 45)
    h, w = m.shape
    return round(float(m.mean()), 3), round(float(m[h // 4:3 * h // 4, w // 4:3 * w // 4].mean()), 3)


# Cette méthode permet d'incruster sous la planche les mesures des bras de H3.
def legende_h3(chemin, c, studio):
    im = Image.open(chemin)
    b = c["9_bras_style_jeu"]
    texte = (f"H3 | couverture Studio max : montée {studio['montee_max']}, chute {studio['chute_max']} | avant-bras max "
             f"{b['piste']['largeur_max_droit']} / {b['piste']['largeur_max_gauche']} (> 0,12 : images "
             f"{b['piste']['images_avant_bras_plus_de_0_12']}) | haut de bras ou coude : images "
             f"{b['piste']['images_haut_de_bras_ou_coude'] or 'aucune'}")
    out = Image.new("RGB", (im.width, im.height + 34), (25, 25, 25))
    out.paste(im, (0, 0))
    ImageDraw.Draw(out).text((8, im.height + 6), texte, fill="white", font=FONT)
    out.save(chemin, quality=88)


if __name__ == "__main__":
    d2, c2, d3, d3u, c3, out_dir = sys.argv[1:7]
    ctl2, ctl3 = json.load(open(c2, encoding="utf-8")), json.load(open(c3, encoding="utf-8"))
    os.makedirs(out_dir, exist_ok=True)
    tp = ctl3["H3"]["6_temps"]
    i_som = round(tp["arme_s"] * FPS)
    i_sus = round((tp["arme_s"] + tp["suspension_s"]) * FPS)
    i_elan = tp["image_degats"] + 5
    cov = {}
    for p in sorted(glob.glob(os.path.join(d3u, "uni_LourdH3_*.png"))):
        cov[int(p[-8:-4])] = couverture_studio(p)
    studio = {"par_image": cov,
              "montee_max": max(v[0] for i, v in cov.items() if i <= i_som),
              "suspension_max": max(v[0] for i, v in cov.items() if i_som <= i <= i_sus),
              "chute_max": max(v[0] for i, v in cov.items() if i_sus <= i <= i_elan),
              "piste_max": max(v[0] for v in cov.values()),
              "centre_suspension_max": max(v[1] for i, v in cov.items() if i_som <= i <= i_sus)}
    json.dump(studio, open(os.path.join(out_dir, "couverture_studio.json"), "w"), indent=1)
    print("couverture Studio", {k: v for k, v in studio.items() if k != "par_image"})
    deg2, deg3 = ctl2["H2"]["6_temps"]["image_degats"], tp["image_degats"]
    pistes = {
        "H2": (frames_of(d2, "LourdH2"), f"H2 (dégâts {deg2 / FPS:.2f} s)", deg2),
        "H3": (frames_of(d3, "LourdH3"), f"H3 : bras du viewmodel seulement (dégâts {deg3 / FPS:.2f} s)", deg3),
    }
    video_comparee(list(pistes.values()), os.path.join(out_dir, "CoupLourd_H2_H3.mp4"))
    chemin = os.path.join(out_dir, "planche_controle.jpg")
    planche(pistes, {"H2": ctl2["H2"], "H3": ctl3["H3"]}, chemin)
    legende_h3(chemin, ctl3["H3"], studio)
