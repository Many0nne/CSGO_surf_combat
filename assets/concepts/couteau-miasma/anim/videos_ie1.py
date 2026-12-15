# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "imageio-ffmpeg", "numpy", "scipy", "matplotlib"]
# ///
"""Livrables de l'étape E1 (#694, Idle et Equip de MIASMA), à partir des rendus Studio recadrés (crop_studio.py) et du
rapport de `specs_ie1.py` ; titres incrustés avec Pillow (drawtext de ffmpeg plante sur ce poste) :
- Idle_A_B.mp4 : A puis B, chacune deux boucles enchaînées à ×1 (raccord invisible attendu), puis le premier coup d'œil
  au ralenti ×0,25 ;
- Equip_A_B.mp4 : A puis B, chacune à ×1 puis à ×0,25, chaque passage suivi d'une seconde d'Idle (raccord comme en jeu :
  la piste finie s'efface en 0,3 s sur l'Idle) ;
- courbes.png : angle de la pupille au joueur et écart de la pointe à R2, image par image, pour les quatre pistes.

Usage (dossier anim) : uv run videos_ie1.py <images_recadrées> <rapport.json> <sortie>
"""

import json
import os
import sys

import numpy as np

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from PIL import Image, ImageDraw  # noqa: E402

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import specs_ie1 as ie  # noqa: E402
import videos_i1 as v1  # noqa: E402

FPS = v1.FPS
REPERE_S = 0.5


# Cette méthode permet d'incruster sur une image la lettre, le titre, la vitesse, le temps de la piste, le réticule et
# le repère actif (coup d'œil, R2, réveil, raccord) lorsqu'on monte une vidéo de contrôle.
def etiqueter(im, lettre, titre, vitesse, t, repere=None):
    im = im.copy()
    d = ImageDraw.Draw(im)
    w, h = im.size
    d.rectangle((0, 0, w, 30), fill=(20, 20, 20))
    d.text((8, 4), titre, fill="white", font=v1.FONT)
    d.text((w - 170, 6), f"{vitesse}  {t:4.2f} s", fill=(200, 200, 200), font=v1.SMALL)
    d.text((14, h - 80), lettre, fill=(255, 255, 255), font=v1.LETTRE, stroke_width=3, stroke_fill=(0, 0, 0))
    d.line((w / 2 - 9, h / 2, w / 2 + 9, h / 2), fill=(255, 40, 40), width=2)
    d.line((w / 2, h / 2 - 9, w / 2, h / 2 + 9), fill=(255, 40, 40), width=2)
    if repere:
        texte, couleur = repere
        tw = d.textlength(texte, font=v1.FONT)
        d.rectangle((w / 2 - tw / 2 - 12, h - 44, w / 2 + tw / 2 + 12, h - 12), fill=couleur)
        d.text((w / 2 - tw / 2, h - 41), texte, fill="white", font=v1.FONT)
    return im


# Cette méthode permet de donner le repère de l'Idle à l'instant t (coups d'œil), s'il y en a un.
def repere_idle(t):
    for k, (t0, tenue, nom, _) in enumerate(ie.COUPS_OEIL):
        if t0 <= t < t0 + tenue + 0.1:
            return (f"COUP D'ŒIL {k + 1} ({'réticule' if nom == 'reticule' else 'bas'})", (40, 90, 140))
    return None


# Cette méthode permet de donner le repère de l'Equip à l'instant t (arrivée en R2 et réveil de l'œil).
def repere_equip(t, t_r2):
    if t_r2 <= t < t_r2 + REPERE_S:
        return ("R2 : L'ŒIL SE RÉVEILLE", (150, 30, 60))
    return None


# Cette méthode permet de monter la vidéo des deux Idle : deux boucles à ×1, puis le premier coup d'œil à ×0,25.
def video_idle(dossier, sortie):
    seq = []
    for var in ("A", "B"):
        fr = v1.images(dossier, "Idle" + var)
        titre = f"Idle {var} : {'discrète' if var == 'A' else 'marquée (bras ×2)'}  (8 s, boucle)"
        for boucle in range(2):
            seq += [etiqueter(f, var, titre + f"  boucle {boucle + 1}/2", "x1", i / FPS, repere_idle(i / FPS))
                    for i, f in enumerate(fr)]
        t0, tenue, _, _ = ie.COUPS_OEIL[0]
        i0, i1 = int(round((t0 - 0.2) * FPS)), int(round((t0 + tenue + 0.3) * FPS))
        for i in range(i0, i1):
            seq += [etiqueter(fr[i], var, titre + "  coup d'œil 1", "x0.25", i / FPS, repere_idle(i / FPS))] * 4
    v1.encoder(seq, sortie)


# Cette méthode permet de monter la vidéo des Equip demandés : ×1 puis ×0,25, chaque passage suivi d'1 s d'Idle
# (raccord).
def video_equip(dossier, rapport, sortie, variantes=("A", "B")):
    seq = []
    for var in variantes:
        fr = v1.images(dossier, "Equip" + var)
        rac = v1.images(dossier, "Raccord" + var)
        r = rapport["Equip" + var]["resume"]
        t_r2 = r["arrivee_R2_s"]
        titre = f"Equip {r['titre']}  ({r['duree_s']:.2f} s, R2 à {t_r2:.2f} s)"
        for vitesse, rep in (("x1", 1), ("x0.25", 4)):
            seq += [etiqueter(fr[0], var, titre, vitesse, 0.0)] * (FPS // 2)
            for i, f in enumerate(fr):
                seq += [etiqueter(f, var, titre, vitesse, i / FPS, repere_equip(i / FPS, t_r2))] * rep
            for k, f in enumerate(rac):
                t = len(fr) / FPS + k / FPS
                seq.append(etiqueter(f, var, titre, "x1", t, ("RACCORD : IDLE A (fondu 0,3 s)", (60, 60, 60))))
    v1.encoder(seq, sortie)


# Cette méthode permet de monter la vidéo d'un seul Equip (E1c) : ×1 trois fois de suite, chacune suivie d'1 s
# d'Idle A (raccord), puis ×0,25 suivi d'1 s d'Idle A.
def video_equip_repete(dossier, rapport, var, sortie, fois=3):
    fr = v1.images(dossier, "Equip" + var)
    rac = v1.images(dossier, "Raccord" + var)
    r = rapport["Equip" + var]["resume"]
    t_r2 = r["arrivee_R2_s"]
    titre = f"Equip {r['titre']}  ({r['duree_s']:.2f} s, R2 à {t_r2:.2f} s)"
    seq = []
    for k in range(fois + 1):
        vitesse, rep = ("x1", 1) if k < fois else ("x0.25", 4)
        for i, f in enumerate(fr):
            seq += [etiqueter(f, var, titre + (f"  passage {k + 1}/{fois}" if k < fois else ""), vitesse, i / FPS,
                              repere_equip(i / FPS, t_r2))] * rep
        for j, f in enumerate(rac):
            seq.append(etiqueter(f, var, titre, "x1", (len(fr) + j) / FPS, ("RACCORD : IDLE A (fondu 0,3 s)", (60, 60, 60))))
    v1.encoder(seq, sortie)


# Cette méthode permet de faire la planche image par image d'un Equip de 0 à `fin` s (6 colonnes), chaque vignette
# avec son numéro, son temps, l'angle de la lame sous R2 et le réticule, lorsqu'on relit le geste sans vidéo.
def planche(dossier, rapport, var, sortie, fin=1.2):
    mes = rapport["Equip" + var]["par_image"]
    fr = v1.images(dossier, "Equip" + var, 320, 180)
    n = int(round(fin * FPS)) + 1
    cols = 6
    rows = (n + cols - 1) // cols
    im = Image.new("RGB", (cols * 320, rows * 180), (30, 30, 30))
    for i in range(n):
        f = fr[i].copy()
        d = ImageDraw.Draw(f)
        a = mes[i].get("angle_sous_R2_deg")
        d.rectangle((0, 0, 320, 20), fill=(20, 20, 20))
        d.text((4, 2), f"{var} im. {i:02d}  {i / FPS:.2f} s" + ("" if a is None else f"  lame {a:+.1f}° /R2"),
               fill="white", font=v1.SMALL)
        d.line((154, 90, 166, 90), fill=(255, 40, 40), width=1)
        d.line((160, 84, 160, 96), fill=(255, 40, 40), width=1)
        im.paste(f, ((i % cols) * 320, (i // cols) * 180))
    im.save(sortie)
    print("OK", sortie)


# Cette méthode permet de tracer l'angle de la pupille au joueur et l'écart de la pointe à R2 pour les quatre pistes.
def courbes(rapport, sortie):
    fig, ax = plt.subplots(2, 2, figsize=(14, 8))
    for col, pistes in enumerate((("IdleA", "IdleB"), ("EquipA", "EquipB"))):
        for nom, style in zip(pistes, (dict(color="#1f6fb4", lw=2), dict(color="#c0392b", lw=1.6, ls="--"))):
            mes = rapport[nom]["par_image"]
            t = [m["t"] for m in mes]
            # œil ou pointe hors de l'image (derrière la caméra au départ de l'Equip) : non tracés
            dedans = [0 <= m["pointe_px"][0] <= 1280 and 0 <= m["pointe_px"][1] <= 720 for m in mes]
            ax[0][col].plot(t, [m["pupille_joueur_deg"] if m["oeil_visible"] else np.nan for m in mes], label=nom,
                            **style)
            ax[1][col].plot(t, [m["ecart_pointe_px"] if ok else np.nan for m, ok in zip(mes, dedans)], label=nom,
                            **style)
            if nom.startswith("Equip"):
                ax[0][col].axvline(rapport[nom]["resume"]["arrivee_R2_s"], alpha=0.4, **{k: v for k, v in style.items()
                                                                                       if k == "color"})
        ax[0][col].axhline(35, color="black", alpha=0.3, lw=0.8)
        ax[0][col].set_title(("Idle" if col == 0 else "Equip") + " : angle pupille / joueur (°)", fontsize=10)
        ax[1][col].set_title(("Idle" if col == 0 else "Equip") + " : écart de la pointe à R2 (px, 1280×720)",
                             fontsize=10)
        for a in (ax[0][col], ax[1][col]):
            a.set_xlabel("temps (s)")
            a.grid(alpha=0.25)
            a.legend(fontsize=9)
    ax[1][1].set_yscale("symlog", linthresh=10)
    fig.tight_layout()
    fig.savefig(sortie, dpi=110)
    print("OK", sortie)


if __name__ == "__main__":
    if sys.argv[1] == "equip":  # E1b : uv run videos_ie1.py equip <images> <rapport.json> <sortie> A2 A3
        dossier, rapport, sortie, variantes = sys.argv[2], json.load(open(sys.argv[3], encoding="utf-8")), sys.argv[4], \
            sys.argv[5:]
        os.makedirs(sortie, exist_ok=True)
        video_equip(dossier, rapport, os.path.join(sortie, "Equip_" + "_".join(variantes) + ".mp4"), variantes)
        for var in variantes:
            planche(dossier, rapport, var, os.path.join(sortie, f"planche_Equip{var}_0-1,2s.png"))
        sys.exit(0)
    if sys.argv[1] == "repete":  # E1c : uv run videos_ie1.py repete <images> <rapport.json> <sortie> A4 [fin_planche]
        dossier, rapport, sortie, var = sys.argv[2], json.load(open(sys.argv[3], encoding="utf-8")), sys.argv[4], sys.argv[5]
        fin = float(sys.argv[6]) if len(sys.argv) > 6 else 1.1
        os.makedirs(sortie, exist_ok=True)
        video_equip_repete(dossier, rapport, var, os.path.join(sortie, f"Equip_{var}.mp4"))
        nom = f"planche_Equip{var}_0-{fin:g}s.png".replace(".", ",", 1)  # « 0-1,1s »
        planche(dossier, rapport, var, os.path.join(sortie, nom), fin)
        sys.exit(0)
    dossier, rapport, sortie = sys.argv[1], json.load(open(sys.argv[2], encoding="utf-8")), sys.argv[3]
    os.makedirs(sortie, exist_ok=True)
    courbes(rapport, os.path.join(sortie, "courbes.png"))
    video_idle(dossier, os.path.join(sortie, "Idle_A_B.mp4"))
    video_equip(dossier, rapport, os.path.join(sortie, "Equip_A_B.mp4"))
