# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""Vidéo et planche de l'étape H2 (#694) : H1 A | H2 synchronisés sur le clic (×1 trois fois, puis ×0,25), sans
référence ; planche des instants clés des deux versions, avec les mesures de H2 (bras au sommet, lame pendant l'armé).

Usage : uv run videos_h2.py <images_h1_recadrees> <controle_h1.json> <images_h2_recadrees> <controle_h2.json> <sortie>
"""

import json
import os
import sys

from PIL import ImageDraw

from videos_a3 import FONT, FPS, frames_of
from videos_h1 import planche, video_comparee


# Cette méthode permet d'incruster sous la planche la ligne des mesures propres à H2 (bras au sommet, lame à l'armé).
def legende_h2(chemin, c):
    from PIL import Image

    im = Image.open(chemin)
    b, lame = c["7_bras"], c["8_lame_arme"]
    texte = (f"H2 | bras pendant la suspension : couverture max {b['couverture_max_suspension']}, centre couvert "
             f"{b['centre_couvert_max_suspension']}, distance à l'œil ≥ {b['distance_oeil_min_suspension_studs']} stud, "
             f"coudes dans le cadre {b['coudes_dans_le_cadre_suspension'] or 'aucun'} | lame dans le cadre pendant l'armé : "
             f"images {lame['premiere_image_dans_le_cadre']} à {lame['derniere_image_dans_le_cadre_avant_chute']}, "
             f"roulis hors champ {lame['roulis_hors_champ_total_deg']}°")
    out = Image.new("RGB", (im.width, im.height + 34), (25, 25, 25))
    out.paste(im, (0, 0))
    ImageDraw.Draw(out).text((8, im.height + 6), texte, fill="white", font=FONT)
    out.save(chemin, quality=88)


if __name__ == "__main__":
    d1, c1, d2, c2, out_dir = sys.argv[1:6]
    ctl1, ctl2 = json.load(open(c1, encoding="utf-8")), json.load(open(c2, encoding="utf-8"))
    os.makedirs(out_dir, exist_ok=True)
    deg1, deg2 = ctl1["A"]["6_temps"]["image_degats"], ctl2["H2"]["6_temps"]["image_degats"]
    pistes = {
        "A": (frames_of(d1, "LourdA"), f"H1 A (dégâts {deg1 / FPS:.2f} s)", deg1),
        "H2": (frames_of(d2, "LourdH2"), f"H2 : armé hors du cadre (dégâts {deg2 / FPS:.2f} s)", deg2),
    }
    video_comparee(list(pistes.values()), os.path.join(out_dir, "CoupLourd_H1A_H2.mp4"))
    chemin = os.path.join(out_dir, "planche_controle.jpg")
    planche(pistes, {"A": ctl1["A"], "H2": ctl2["H2"]}, chemin)
    legende_h2(chemin, ctl2["H2"])
