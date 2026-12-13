# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""Vidéo et planche de l'étape H1 (#694) : coup lourd vertical, variantes A et B, rendu Studio recadré (crop_studio.py).

- Vidéo comparée A | B synchronisée sur le clic : ×1 trois fois (pause d'une demi-seconde), puis ×0,25 ; sans référence.
  Une piste plus courte reste sur sa dernière image. « DÉGÂTS » s'affiche à l'image des dégâts de chaque voie.
- Planche de contrôle : les instants clés de chaque voie (tenue, montée, armé haut, suspension, entrée de la lame dans
  le cadre, dégâts, élan, bas, relevé), une ligne par voie, avec les mesures principales.

Usage : uv run videos_h1.py <images_recadrees> <controle.json> <dossier_sortie>
"""

import json
import os
import sys

from PIL import Image, ImageDraw

from videos_a3 import FONT, FPS, W, H, encode, frames_of
from videos_a6 import label

TITRES = {"A": "A : mains juste au-dessus de la tête", "B": "B : bras presque tendus vers le haut"}


# Cette méthode permet de faire la vidéo comparée A | B synchronisée sur le clic : ×1 trois fois, puis ×0,25.
def video_comparee(pistes, out):
    n = max(len(fr) for fr, _, _ in pistes)

    # Cette méthode permet de composer les deux voies côte à côte à un instant donné.
    def paire(k, speed):
        im = Image.new("RGB", (2 * W, H))
        for j, (fr, titre, deg) in enumerate(pistes):
            kk = min(k, len(fr) - 1)
            im.paste(label(fr[kk], titre, speed, kk, deg), (j * W, 0))
        return im

    seq = []
    for _ in range(3):
        seq += [paire(k, "x1") for k in range(n)]
        seq += [paire(n - 1, "x1")] * (FPS // 2)
    for k in range(n):
        seq += [paire(k, "x0.25")] * 4
    encode(seq, out)


# Cette méthode permet de faire la planche de contrôle : instants clés de chaque voie, une ligne par voie, mesures en
# légende.
def planche(pistes, ctl, out):
    cols = 9
    w, h = W // 2, H // 2
    im = Image.new("RGB", (cols * w, len(pistes) * (h + 60) + 10), (25, 25, 25))
    d = ImageDraw.Draw(im)
    for r, (v, (fr, titre, deg)) in enumerate(pistes.items()):
        c = ctl[v]
        tp = c["6_temps"]
        i_som = round(tp["arme_s"] * FPS)
        i_sus = round((tp["arme_s"] + tp["suspension_s"]) * FPS)
        cles = [("tenue", 0), ("montée", i_som // 2), ("armé haut", i_som), ("fin suspension", i_sus),
                ("entrée", (i_sus + deg) // 2 + 1), ("DÉGÂTS", deg), ("élan", deg + 3), ("bas", deg + 8),
                ("relevé", min(len(fr) - 1, deg + 25))]
        y0 = r * (h + 60) + 10
        mes = (f"{titre} | fil/trajectoire {c['1_tranchant']['angle_fil_trajectoire_autour_degats']}° | "
               f"décél. hors impact {c['2_poids']['decel_max_hors_impact_deg_s']}°/s/img | "
               f"inclinaison ≤ {c['3_plan_vertical']['inclinaison_ecran_max_deg']}° | mains u "
               f"{c['3_plan_vertical']['mains_u_min_max']} | tangage armé {c['4_vue']['tangage_max_arme_deg']}° | "
               f"réticule {c['5_degats']['distance_reticule']} | chute {tp['chute_s']} s, dégâts {tp['degats_s']} s")
        d.text((8, y0), mes, fill="white", font=FONT)
        for k, (nom, i) in enumerate(cles):
            i = max(0, min(len(fr) - 1, i))
            vignette = fr[i].resize((w, h))
            dv = ImageDraw.Draw(vignette)
            dv.line((w / 2 - 6, h / 2, w / 2 + 6, h / 2), fill=(255, 40, 40), width=2)
            dv.line((w / 2, h / 2 - 6, w / 2, h / 2 + 6), fill=(255, 40, 40), width=2)
            dv.rectangle((0, h - 28, w, h), fill=(170, 20, 20) if i == deg else (20, 20, 20))
            dv.text((6, h - 26), f"{nom}  {i / FPS:.2f} s", fill="white", font=FONT)
            im.paste(vignette, (k * w, y0 + 30))
    im.save(out, quality=88)


if __name__ == "__main__":
    folder, ctl, out_dir = sys.argv[1], json.load(open(sys.argv[2], encoding="utf-8")), sys.argv[3]
    os.makedirs(out_dir, exist_ok=True)
    pistes = {}
    for v in TITRES:
        deg = ctl[v]["6_temps"]["image_degats"]
        pistes[v] = (frames_of(folder, "Lourd" + v), f"{TITRES[v]} (dégâts {deg / FPS:.2f} s)", deg)
    video_comparee(list(pistes.values()), os.path.join(out_dir, "CoupLourd_H1_A_B.mp4"))
    planche(pistes, ctl, os.path.join(out_dir, "planche_controle.jpg"))
