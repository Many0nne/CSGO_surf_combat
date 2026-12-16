# /// script
# dependencies = ["numpy", "pillow", "scikit-image"]
# ///
# Étape 1, reprise 7 (#694) : contrôles de la lame affûtée (matière A, 3/4 recalé) contre l'image.
# Sorties (controle/) : etape1r7_34_cote_a_cote.png, etape1r7_contours_x2.png, etape1r7_face_pointe.png,
# etape1r7_recadrage_haut.png, etape1r7_recadrage_bas.png, etape1r7_profil.png ; écarts des bords en console.
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from skimage import measure

ICI = Path(__file__).parent
C = ICI / "controle"
rp = json.loads((C / "releve.json").read_text(encoding="utf-8"))["repere"]
LB = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["lame_biseaux"]
ref = Image.open(C / "reference_redressee.png").convert("RGB")
W, H = ref.size
m_img = np.load(C / "masque_redresse.npy")
try:
    F = ImageFont.truetype("arial.ttf", 22)
except OSError:
    F = ImageFont.load_default()


# Cette méthode permet de poser un titre sur une image.
def titre(im, t):
    im = im.copy()
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, im.width, 32], fill=(0, 0, 0))
    d.text((8, 4), t, fill=(255, 255, 255), font=F)
    return im


# Cette méthode permet d'assembler des images côte à côte (même hauteur).
def planche(ims):
    out = Image.new("RGB", (sum(i.width for i in ims) + 8 * (len(ims) - 1), max(i.height for i in ims)), (30, 30, 30))
    x = 0
    for im in ims:
        out.paste(im, (x, 0))
        x += im.width + 8
    return out


# recalage du 3/4 (alpha du rendu brut)
r = Image.open(C / "etape2_A_34.png").convert("RGBA")
al = np.asarray(r)[..., 3] > 127
ys, xs = np.nonzero(al)
rt, rb = ys.min(), ys.max()
k = (rp["y_bot"] - rp["y_top"]) / (rb - rt)
cx = xs[ys < rt + 12].mean()
off = (round(rp["x_axe"] - cx * k), round(rp["y_top"] - rt * k))
rs = r.resize((round(r.width * k), round(r.height * k)), Image.LANCZOS)
fond = Image.new("RGBA", (W, H), (10, 10, 12, 255))
fond.alpha_composite(rs, off)
rec = fond.convert("RGB")
a_rs = Image.new("L", (W, H), 0)
a_rs.paste(rs.getchannel("A"), off)
m_r = np.asarray(a_rs) > 127
planche([titre(ref, "image"), titre(rec, "lame affûtée, matière A, 3/4 recalé")]).save(C / "etape1r7_34_cote_a_cote.png")

# écarts des bords
lignes = []
for y0 in range(300, 1000, 100):
    eg, ed = [], []
    for y in range(max(y0, int(rp["y_jonction"]) + 10), min(y0 + 100, 985)):
        if m_img[y].any() and m_r[y].any():
            eg.append(np.nonzero(m_r[y])[0].min() - np.nonzero(m_img[y])[0].min())
            ed.append(np.nonzero(m_r[y])[0].max() - np.nonzero(m_img[y])[0].max())
    if eg:
        lignes.append((y0, float(np.median(eg)), float(np.max(np.abs(eg))), float(np.median(ed)),
                       float(np.max(np.abs(ed)))))
for row in lignes:
    print("%4d-%4d | gauche %+5.1f (max %4.1f) | droite %+5.1f (max %4.1f)" % (row[0], row[0] + 99, *row[1:]))
print("IoU", round(float((m_r & m_img).sum() / (m_r | m_img).sum()), 3))
K = 2
big = ref.resize((W * K, H * K), Image.LANCZOS)
d = ImageDraw.Draw(big)
for msk, col, w in ((m_img, (255, 230, 0), 2), (m_r, (255, 50, 50), 3)):
    for cc in measure.find_contours(msk.astype(float), 0.5):
        if len(cc) > 150:
            d.line([(q[1] * K, q[0] * K) for q in cc], fill=col, width=w)
d.text((20, 20), "jaune : silhouette de l'image ; rouge : lame en 3/4 recalé", fill=(255, 255, 255), font=F)
for i, row in enumerate(lignes):
    d.text((20, 60 + 28 * i), "y %d-%d : gauche %+.0f px (max %.0f), droite %+.0f px (max %.0f)" % (
        row[0], row[0] + 99, *row[1:]), fill=(255, 255, 255), font=F)
big.save(C / "etape1r7_contours_x2.png")

# face (ortho, repère de face) avec la pointe virtuelle en pointillé
face = Image.open(C / "etape1_rendu_face.png").convert("RGB")
d = ImageDraw.Draw(face)
s = rp["s"]


# Cette méthode permet de projeter un point de face (X, Z) dans l'image de la vue de face orthographique.
def px(p):
    return (rp["x_axe"] + p[0] / s, rp["y_jonction"] - p[1] / s)


# Cette méthode permet de tracer un segment en pointillé.
def pointille(a, b, col, pas=8):
    a, b = np.array(a), np.array(b)
    L = np.linalg.norm(b - a)
    for t0 in np.arange(0, L, 2 * pas):
        t1 = min(t0 + pas, L)
        d.line([tuple(a + (b - a) * t0 / L), tuple(a + (b - a) * t1 / L)], fill=col, width=3)


pv, (cg, cdr) = px(LB["pointe_virtuelle"]), (px(LB["coupe"][0]), px(LB["coupe"][1]))
pointille(cg, pv, (255, 210, 0))
pointille(cdr, pv, (255, 210, 0))
d.line([cg, cdr], fill=(255, 80, 80), width=3)
d.text((20, 20), "vue de face ; pointillé : lame prolongée jusqu'à sa pointe ; rouge : coupe", fill=(255, 255, 255),
       font=F)
H2 = int(max(pv[1] + 30, H))
face2 = Image.new("RGB", (W, H2), (12, 12, 14))
face2.paste(face, (0, 0))
d = ImageDraw.Draw(face2)
pointille(cg, pv, (255, 210, 0))
pointille(cdr, pv, (255, 210, 0))
face2.save(C / "etape1r7_face_pointe.png")

# recadrages ×2 image | rendu
for nom, (x0, y0, x1, y1) in {"haut": (200, 200, 650, 440), "bas": (330, 690, 640, 1000)}.items():
    a_, b_ = (im.crop((x0, y0, x1, y1)) for im in (ref, rec))
    a_, b_ = (im.resize((im.width * 2, im.height * 2), Image.LANCZOS) for im in (a_, b_))
    planche([titre(a_, "image"), titre(b_, "rendu")]).save(C / f"etape1r7_recadrage_{nom}.png")
# profil
prof = Image.open(C / "etape1_rendu_tranche_dos.png").convert("RGB").crop((300, 0, 564, 1152))
titre(prof, "profil").save(C / "etape1r7_profil.png")
