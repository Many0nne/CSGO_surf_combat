# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Étape 1 (#694) : contrôles du rendu Workbench contre l'image redressée (même grille de pixels en vue de face).
# Sorties (controle/) : etape1_transparence.png, etape1_cote_a_cote.png, etape1_contours.png, etape1_ecart.png,
# etape1_34_cote_a_cote.png, etape1_gros_plans.png, etape1_vues.png ; mesures dans etape1_mesures.json.
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from skimage import measure, morphology

ICI = Path(__file__).parent
C = ICI / "controle"
REL = json.loads((C / "releve.json").read_text(encoding="utf-8"))
S = REL["repere"]["s"]
try:
    F = ImageFont.truetype("arial.ttf", 22)
    FG = ImageFont.truetype("arial.ttf", 30)
except OSError:
    F = FG = ImageFont.load_default()

ref = Image.open(C / "reference_redressee.png").convert("RGB")
face = Image.open(C / "etape1_rendu_face.png").convert("RGB")
sil = np.asarray(Image.open(C / "etape1_silhouette_face.png"))[..., 3] > 127
img_m = np.load(C / "masque_redresse.npy")
W, H = ref.size


# Cette méthode permet de poser un titre en haut d'une image (bandeau sombre) lorsqu'on assemble une planche.
def titre(im, t):
    im = im.copy()
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, im.width, 34], fill=(0, 0, 0))
    d.text((8, 5), t, fill=(255, 255, 255), font=F)
    return im


# Cette méthode permet d'assembler des images de même hauteur côte à côte.
def planche(ims, h=None):
    if h:
        ims = [im.resize((round(im.width * h / im.height), h)) for im in ims]
    out = Image.new("RGB", (sum(im.width for im in ims) + 8 * (len(ims) - 1), ims[0].height), (30, 30, 30))
    x = 0
    for im in ims:
        out.paste(im, (x, 0))
        x += im.width + 8
    return out


# 1. transparence 50 % et côte à côte (vue de face, ortho, même grille)
Image.blend(ref, face, 0.5).save(C / "etape1_transparence.png")
planche([titre(ref, "image redressée"), titre(face, "rendu, face à l'œil (ortho)")]).save(C / "etape1_cote_a_cote.png")

# 2. contours du rendu sur l'image ×3
K = 3
big = ref.resize((W * K, H * K), Image.LANCZOS)
d = ImageDraw.Draw(big)
for c in measure.find_contours(sil.astype(float), 0.5):
    if len(c) > 50:
        d.line([(q[1] * K, q[0] * K) for q in c] + [(c[0][1] * K, c[0][0] * K)], fill=(255, 60, 60), width=3)
for c in measure.find_contours(img_m.astype(float), 0.5):
    if len(c) > 200:
        d.line([(q[1] * K, q[0] * K) for q in c], fill=(255, 230, 0), width=2)
d.text((20, 20), "rouge : contour du rendu ; jaune : silhouette de l'image (étape 0)", fill=(255, 255, 255), font=FG)
big.save(C / "etape1_contours.png")

# 3. écart de silhouette
ec = np.zeros((H, W, 3), np.uint8)
ec[sil & img_m] = (150, 150, 150)
ec[img_m & ~sil] = (60, 110, 255)
ec[sil & ~img_m] = (255, 60, 60)
iou = float((sil & img_m).sum() / (sil | img_m).sum())
seul_img, seul_rendu = int((img_m & ~sil).sum()), int((sil & ~img_m).sum())
eci = titre(Image.fromarray(ec), f"IoU {iou:.3f}  gris commun, bleu image seule, rouge rendu seul")
eci.save(C / "etape1_ecart.png")
# part de l'écart « image seule » expliquée par la tranche du dos (bande gauche) et la face du dessus
tr = REL["traces_redresses"]
yy, xx = np.mgrid[0:H, 0:W]
bg = sorted(tr["bande_gauche"], key=lambda q: q[1])
xl = np.interp(yy, [q[1] for q in bg], [q[0] for q in bg])
zone_tranche = (xx < xl) & (yy > bg[0][1])
bleu = img_m & ~sil
part_tranche = float((bleu & zone_tranche).sum() / max(bleu.sum(), 1))

# 4. tranche vue au trois-quarts (ortho, tranche rouge) : largeur par rangée en studs
m34 = np.asarray(Image.open(C / "etape1_mesure_tranche_34.png").convert("RGB")).astype(int)
rouge = (m34[..., 0] > 200) & (m34[..., 1] < 60) & (m34[..., 2] < 60)
larg = []
for y in range(H):
    xs = np.nonzero(rouge[y])[0]
    if len(xs) > 2:
        # tranche gauche seulement : première plage rouge depuis la gauche
        run = np.split(xs, np.nonzero(np.diff(xs) > 1)[0] + 1)[0]
        larg.append(len(run) * S)
larg = np.array(larg)
mes = {
    "iou_face": round(iou, 4),
    "px_image_seule": seul_img,
    "px_rendu_seul": seul_rendu,
    "part_image_seule_dans_la_tranche_du_dos": round(part_tranche, 3),
    "tranche_34_largeur_studs_p25_p50_p75": [round(float(np.percentile(larg, q)), 3) for q in (25, 50, 75)],
}

# 5. trois-quarts recalé sur l'image : même hauteur d'arme (haut du pommeau → point le plus bas), pommeau sur l'axe ;
# mise à l'échelle uniforme et translation seulement
rp = REL["repere"]


# Cette méthode permet de recaler un rendu 3/4 (fond transparent) sur l'image redressée : même hauteur d'arme
# (haut du pommeau → point le plus bas), pommeau sur l'axe ; échelle uniforme et translation seulement.
def recale(chemin):
    r = Image.open(chemin).convert("RGBA")
    al_ = np.asarray(r)[..., 3] > 127
    ys2, xs2 = np.nonzero(al_)
    rt_, rb_ = ys2.min(), ys2.max()
    k_ = (rp["y_bot"] - rp["y_top"]) / (rb_ - rt_)
    cx_ = xs2[ys2 < rt_ + 12].mean()
    rs = r.resize((round(r.width * k_), round(r.height * k_)), Image.LANCZOS)
    fond_ = Image.new("RGBA", (W, H), (10, 10, 12, 255))
    fond_.alpha_composite(rs, (round(rp["x_axe"] - cx_ * k_), round(rp["y_top"] - rt_ * k_)))
    return fond_.convert("RGB")


r34a = recale(C / "etape1_rendu_34.png")
r34a.save(C / "etape1_34_recale.png")
planche([titre(ref, "image redressée"), titre(r34a, "rendu 3/4 recalé (yaw 33,4°, tangage 3°)")]).save(
    C / "etape1_34_cote_a_cote.png")
CADRES = {"haut": (200, 200, 650, 440), "poignee": (330, 20, 540, 340), "bas": (330, 690, 640, 1000),
          "dos": (230, 300, 470, 1000)}
for nom, (x0, y0, x1, y1) in CADRES.items():
    a_, b_ = [im.crop((x0, y0, x1, y1)) for im in (ref, r34a)]
    a_, b_ = [im.resize((im.width * 2, im.height * 2), Image.LANCZOS) for im in (a_, b_)]
    planche([titre(a_, "image"), titre(b_, "rendu 3/4 recalé")]).save(C / f"etape1_recadrage_{nom}.png")
# aperçu éclairé (EEVEE), mêmes recalage et recadrages
if (C / "etape1_apercu_34.png").exists():
    ap = recale(C / "etape1_apercu_34.png")
    ap.save(C / "etape1_apercu_recale.png")
    planche([titre(ref, "image redressée"), titre(ap, "aperçu éclairé 3/4 recalé (EEVEE)")]).save(
        C / "etape1_apercu_cote_a_cote.png")
    for nom, (x0, y0, x1, y1) in CADRES.items():
        a_, b_ = [im.crop((x0, y0, x1, y1)) for im in (ref, ap)]
        a_, b_ = [im.resize((im.width * 2, im.height * 2), Image.LANCZOS) for im in (a_, b_)]
        planche([titre(a_, "image"), titre(b_, "aperçu éclairé")]).save(C / f"etape1_apercu_{nom}.png")
# face et tranche du dos
planche([titre(Image.open(C / f"{f}.png").convert("RGB").crop((150, 0, 714, 1152)), t_) for t_, f in
         [("face (ortho, lame élargie ×1/0,84)", "etape1_rendu_face"), ("tranche côté dos", "etape1_rendu_tranche_dos")]
         ], h=1000).save(C / "etape1_face_tranche.png")

# 6. vues : face, dos, tranches, 3/4
vues = [("face", "etape1_rendu_face"), ("autre face (dos plan)", "etape1_rendu_dos"),
        ("tranche côté dos", "etape1_rendu_tranche_dos"), ("tranche côté fil", "etape1_rendu_tranche_fil"),
        ("3/4", "etape1_rendu_34")]
planche([titre(Image.open(C / f"{f}.png").convert("RGB").crop((180, 0, 690, 1152)), t) for t, f in vues], h=1000).save(
    C / "etape1_vues.png")
gp = [("creux, globe fantôme", "etape1_gp_creux_34"), ("creux vide", "etape1_gp_creux_vide"),
      ("creux, profil (saillie)", "etape1_gp_creux_profil"), ("pointe cassée", "etape1_gp_pointe")]
planche([titre(Image.open(C / f"{f}.png").convert("RGB"), t) for t, f in gp], h=600).save(C / "etape1_gros_plans.png")
pg = Image.open(C / "etape1_gp_poignee.png").convert("RGB")
ech = Image.open(C / "etape1_echelle_r15.png").convert("RGB")
planche([titre(pg, "bande et pommeau"), titre(ech, "échelle : R15 de 8,3 studs, arme 6,64")], h=900).save(
    C / "etape1_poignee_echelle.png")
(C / "etape1_mesures.json").write_text(json.dumps(mes, indent=1, ensure_ascii=False), encoding="utf-8")
print(json.dumps(mes, indent=1, ensure_ascii=False))
