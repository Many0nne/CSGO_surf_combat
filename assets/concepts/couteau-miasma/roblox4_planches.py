# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Préparation Roblox (#694), étape 4 : planches Blender (version basse avec cartes, étape 2) | Studio (captures MCP, au
# niveau du jeu, éclairage de la place, FOV 40°) et planches des contrôles (relief, cuir, cornée, pupille). Les captures
# Studio sont copiées depuis le dossier des résultats d'outils sous des noms explicites (S_<vue>.jpg).
#   uv run roblox4_planches.py <dossier des captures Studio>   → roblox/controle4/planche_*.png
import shutil
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
D = ICI / "roblox" / "controle4"
D2 = ICI / "roblox" / "controle2"
SRC = Path(sys.argv[1])
CAPTURES = {
    "34": "1797037750064-e1ok53", "face": "1797037802512-z8woer", "dos": "1797037810696-zt8g5t",
    "oeil": "1797037820467-66rbzx", "jonction": "1797037823012-vm08xz", "jonction_dos": "1797037830634-74ooau",
    "manche": "1797037833096-r3fdq2", "casse": "1797037835536-5yg4sq",
    "rasante_jonction": "1797037874167-htv5qi", "rasante_casse": "1797037877581-4x2cxm",
    "cuir_face": "1797037889326-6bvtil", "cuir_dos": "1797037891744-85kifk", "cuir_profil_plusX": "1797037894193-k6qu3q",
    "cuir_profil_moinsX": "1797037896625-bxpg0w",
    "cornee_A_glass": "1797037820467-66rbzx", "cornee_A2_transparence": "1797037906760-z8ou8w", "cornee_B_sans": "1797037909312-sr47id",
    "pupille_haut": "1797037938044-mxw3al", "pupille_bas": "1797037940827-x4zpeb", "pupille_gauche": "1797037943561-nqpfd3",
    "pupille_droite": "1797037946343-khwsem", "pommeau_normales_v2": "1797037971439-51upgr",
}
try:
    FONTE = ImageFont.truetype("arial.ttf", 26)
except OSError:
    FONTE = ImageFont.load_default()
for nom, cle in CAPTURES.items():
    f = next(SRC.glob(f"mcp-Roblox_Studio-blob-{cle}.jpg"))
    shutil.copy(f, D / f"S_{nom}.jpg")


# Cette méthode permet d'ouvrir une image (fond transparent posé sur gris clair) avec une étiquette.
def ouvrir(p, etiquette):
    im = Image.open(p).convert("RGBA")
    fond = Image.new("RGBA", im.size, (200, 198, 194, 255))
    fond.alpha_composite(im)
    out = fond.convert("RGB")
    ImageDraw.Draw(out).text((12, 10), etiquette, fill=(255, 255, 255), font=FONTE, stroke_width=2, stroke_fill=(0, 0, 0))
    return out


# Cette méthode permet de recadrer une capture large (1611 × 685) au centre pour la mettre au format d'un rendu Blender.
def recadrer(im, ratio):
    w, h = im.size
    cw = min(w, int(h * ratio))
    x0 = (w - cw) // 2
    return im.crop((x0, 0, x0 + cw, h))


# Cette méthode permet d'assembler des images en grille (hauteur commune) sur fond blanc.
def grille(ims, par_rangee, haut):
    ims = [im.resize((int(im.width * haut / im.height), haut)) for im in ims]
    rangees = [ims[i : i + par_rangee] for i in range(0, len(ims), par_rangee)]
    W = max(sum(im.width for im in r) + 10 * (len(r) - 1) for r in rangees)
    out = Image.new("RGB", (W, len(rangees) * (haut + 10)), "white")
    y = 0
    for r in rangees:
        x = 0
        for im in r:
            out.paste(im, (x, y))
            x += im.width + 10
        y += haut + 10
    return out


# ressemblance : Blender bas (étape 2, Cycles, lumière de la scène) | Studio (jeu)
for nom, vues, n_r, haut in (("ressemblance_entiere", ["34", "face", "dos"], 2, 900),
                             ("ressemblance_gros_plans", ["oeil", "jonction", "jonction_dos", "manche", "casse"], 2, 700)):
    ims = []
    for v in vues:
        b = ouvrir(D2 / f"B_{v}.png", f"BLENDER bas {v}")
        s = ouvrir(D / f"S_{v}.jpg", f"STUDIO {v}")
        ims += [b, recadrer(s, b.width / b.height)]
    grille(ims, n_r, haut).save(D / f"planche_{nom}.png")
ims = []
for v in ("jonction", "casse"):
    ims += [ouvrir(D / f"B_rasante_{v}.png", f"BLENDER rasante {v}"), ouvrir(D / f"S_rasante_{v}.jpg", f"STUDIO rasante {v}")]
grille(ims, 2, 600).save(D / "planche_relief_rasant.png")
grille([ouvrir(D / f"S_cuir_{v}.jpg", f"cuir {v}") for v in ("face", "dos", "profil_plusX", "profil_moinsX")], 2, 600).save(D / "planche_cuir_4_cotes.png")
grille([ouvrir(D / f"S_cornee_{v}.jpg", v) for v in ("A_glass", "A2_transparence", "B_sans")], 3, 500).save(D / "planche_cornee.png")
grille([ouvrir(D / f"S_pupille_{v}.jpg", f"pupille {v} 17°") for v in ("haut", "bas", "gauche", "droite")], 2, 600).save(D / "planche_pupille.png")
print("FIN")
