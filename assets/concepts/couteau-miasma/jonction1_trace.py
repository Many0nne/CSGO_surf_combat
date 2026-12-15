# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Jonction (#694), étape 1 : tracé en formes pleines de la souche de la référence (corps, griffes, fenêtres, lanières),
# relevé à l'œil sur la grille ×4 (controle/jonction1_grille_x4.png), superposé au recadrage ×3, puis transposé sur
# notre arme (3/4 recalé et face orthographique) avec les mesures en studs.
#   uv run jonction1_trace.py [planches]
# Les points sont en pixels de la grille ×4 : réf = (300 + x/4, 240 + y/4) dans miasma-reference.png.
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
C = ICI / "controle"
BRIEFS = ICI.parents[3] / ".briefs" if (ICI.parents[3] / ".briefs").exists() else ICI.parents[4] / ".briefs"
REL = json.loads((C / "releve.json").read_text(encoding="utf-8"))
RP = REL["repere"]
S, XA, YJ = RP["s"], RP["x_axe"], RP["y_jonction"]
INFO = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
EMP = INFO["empties"]
KXG, KXD = INFO["info"]["KXG"], INFO["info"]["KXD"]
CXI, CYI, TH = 432.0, 576.0, math.radians(RP["angle_deg"])
try:
    F = ImageFont.truetype("arialbd.ttf", 22)
    FP = ImageFont.truetype("arial.ttf", 17)
except OSError:
    F = FP = ImageFont.load_default()

# ── Tracé (grille ×4) ──
# corps de la souche : un seul contour, griffes comprises (sens horaire depuis le bord gauche du manche)
CORPS = [
    (262, 232), (300, 222), (350, 204), (395, 172), (430, 140), (458, 112), (472, 118),  # haut de la gaine
    (478, 180), (490, 250), (505, 300), (528, 350), (558, 398), (600, 434),  # flanc droit, empattement
    (572, 446), (540, 442), (508, 452), (488, 482), (472, 525), (462, 600), (456, 720),  # dessous droit, tronc
    (404, 720), (398, 600), (394, 530), (352, 492), (300, 468), (262, 452),  # tronc gauche, arcade basse
    (236, 430), (210, 410), (186, 430), (165, 452),  # griffe basse (pointe)
    (182, 418), (212, 386), (244, 352), (252, 328),  # griffe basse, dessus
    (210, 314), (160, 306), (126, 308), (104, 314),  # griffe haute, dessous (pointe recourbée)
    (110, 296), (138, 282), (190, 276), (240, 276),  # griffe haute, dessus
    (258, 262),
]
# fenêtres en amande : centre (x, y), demi-largeur, demi-hauteur, inclinaison (degrés, sens horaire à l'écran)
FENETRES = {
    "F1 centre": (446, 390, 27, 48, -8),
    "F2 haut gauche": (362, 276, 17, 34, 12),
    "F3 fente droite": (446, 206, 10, 32, -6),
}
# lanières qui grimpent sur le bandage : polyligne pied → pointe, largeur au pied
LANIERES = {
    "L1 centre": ([(404, 300), (404, 220), (407, 140), (412, 70)], 26),
    "L2 droite": ([(478, 200), (470, 140), (462, 90), (452, 50)], 30),
    "L3 gauche": ([(330, 222), (348, 196), (366, 168), (382, 146)], 22),
    "L4 bord gauche": ([(268, 236), (278, 214), (288, 198)], 16),
}
# pointes des griffes et de l'empattement (pour les mesures)
GRIFFES = {"griffe haute": ((250, 280), (104, 314)), "griffe basse": ((250, 340), (165, 452)),
           "empattement droit": ((500, 300), (600, 434))}


# Cette méthode permet de passer de la grille ×4 aux pixels de la référence.
def g2r(p):
    return (300 + p[0] / 4, 240 + p[1] / 4)


# Cette méthode permet de passer de la référence à l'image redressée (même rotation que releve.py).
def r2red(p):
    x, y = p[0] - CXI, p[1] - CYI
    return (CXI + x * math.cos(TH) - y * math.sin(TH), CYI + x * math.sin(TH) + y * math.cos(TH))


R_H = RP.get("w_poignee_px", 47) / 2


# Cette méthode permet de convertir un point redressé en studs (X, Z) de notre arme : sur le manche (rond) l'abscisse
# est gardée, au-delà du rayon du manche (face de la lame) elle est élargie de KXG / KXD comme la lame.
def red2st(p):
    dx = p[0] - XA
    k = KXD if dx > 0 else KXG
    a = abs(dx)
    a2 = a if a <= R_H else R_H + (a - R_H) * k
    return (math.copysign(a2, dx) * S, (YJ - p[1]) * S)


# Cette méthode permet de renvoyer le contour d'une amande (fenêtre) en points de la grille.
def amande(cx, cy, a, b, inc, n=40):
    t = math.radians(inc)
    pts = []
    for i in range(n):
        u = 2 * math.pi * i / n
        x, y = a * math.sin(u) * (1 - abs(math.cos(u)) ** 3) ** 0.5, -b * math.cos(u)  # pointes en haut et en bas
        pts.append((cx + x * math.cos(t) - y * math.sin(t), cy + x * math.sin(t) + y * math.cos(t)))
    return pts


# Cette méthode permet de renvoyer le contour plein d'une lanière effilée (largeur w au pied, 0 à la pointe).
def ruban(pl, w):
    pl = np.array(pl, float)
    seg = np.r_[0, np.cumsum(np.hypot(*np.diff(pl, axis=0).T))]
    t = seg / seg[-1]
    g, d = [], []
    for i, p in enumerate(pl):
        tg = pl[min(i + 1, len(pl) - 1)] - pl[max(i - 1, 0)]
        n = np.array([-tg[1], tg[0]]) / np.hypot(*tg)
        h = w / 2 * (1 - t[i]) ** 0.8
        g.append(tuple(p + n * h))
        d.append(tuple(p - n * h))
    return g + d[::-1]


# toutes les formes, en points de la grille
FORMES = {"corps": CORPS}
FORMES.update({k: ruban(*v) for k, v in LANIERES.items()})
TROUS = {k: amande(*v) for k, v in FENETRES.items()}


# Cette méthode permet de dessiner les formes pleines (corps + lanières, fenêtres en creux) via une fonction de
# projection, sur un calque RGBA de la taille donnée.
def calque(taille, proj, coul=(255, 120, 0), alpha=150, trait=(255, 230, 0), creux=(40, 0, 60)):
    cq = Image.new("RGBA", taille, (0, 0, 0, 0))
    d = ImageDraw.Draw(cq)
    for nom, pts in FORMES.items():
        d.polygon([proj(p) for p in pts], fill=coul + (alpha,))
    for nom, pts in TROUS.items():
        d.polygon([proj(p) for p in pts], fill=creux + (min(255, alpha + 60),))
    for nom, pts in list(FORMES.items()) + list(TROUS.items()):
        q = [proj(p) for p in pts]
        d.line(q + [q[0]], fill=trait + (255,), width=2)
    return cq


# Cette méthode permet de poser un titre sur une image.
def titre(im, t):
    im = im.convert("RGB")
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, im.width, 32], fill=(0, 0, 0))
    d.text((8, 4), t, fill=(255, 230, 0), font=F)
    return im


# Cette méthode permet d'assembler des images côte à côte (même hauteur).
def cote(ims, h=None):
    h = h or max(i.height for i in ims)
    ims = [i.resize((round(i.width * h / i.height), h), Image.LANCZOS) for i in ims]
    out = Image.new("RGB", (sum(i.width for i in ims) + 10 * (len(ims) - 1), h), (30, 30, 30))
    x = 0
    for i in ims:
        out.paste(i, (x, 0))
        x += i.width + 10
    return out


# Cette méthode permet de calculer les mesures en studs du tracé transposé (repère de notre arme).
def mesures():
    st = lambda p: red2st(r2red(g2r(p)))  # noqa: E731
    corps = np.array([st(p) for p in CORPS])
    m = {}
    # largeur au pied : à la hauteur du bord de lame sur l'axe (Z ≈ 0), sans les griffes, puis avec
    zb = 0.0
    xs = []
    for i in range(len(corps)):
        a, b = corps[i], corps[(i + 1) % len(corps)]
        if (a[1] - zb) * (b[1] - zb) < 0:
            xs.append(a[0] + (b[0] - a[0]) * (zb - a[1]) / (b[1] - a[1]))
    m["largeur_au_pied_Z0_studs"] = round(max(xs) - min(xs), 3) if xs else None
    m["emprise_totale_X_studs"] = [round(corps[:, 0].min(), 3), round(corps[:, 0].max(), 3)]
    m["diametre_manche_studs"] = round(2 * R_H * S, 3)
    m["largeur_au_pied_sur_diametre"] = round(m["largeur_au_pied_Z0_studs"] / m["diametre_manche_studs"], 2)
    m["emprise_totale_sur_diametre"] = round((corps[:, 0].max() - corps[:, 0].min()) / m["diametre_manche_studs"], 2)
    # gaine : haut du corps sur le manche, côté gauche (bandage visible dessous) et côté droit
    m["gaine_haut_gauche_Z"] = round(st(CORPS[0])[1], 3)
    m["gaine_haut_droit_Z"] = round(st((472, 118))[1], 3)
    m["bas_souche_dans_la_chair_Z"] = round(corps[:, 1].min(), 3)
    for k, (pl, w) in LANIERES.items():
        m[f"{k}_pointe_Z"] = round(st(pl[-1])[1], 3)
        m[f"{k}_largeur_pied"] = round(w / 4 * S, 3)
    zp = max(st(pl[-1])[1] for pl, w in LANIERES.values())
    m["plus_haut_brin_Z"] = round(zp, 3)
    m["PriseBasse_Z"] = round(EMP["PriseBasse"]["loc"][2], 3)
    m["plus_haut_brin_sous_PriseBasse"] = round(m["PriseBasse_Z"] - zp, 3)
    m["haut_lame_axe_Z"] = round(INFO["info"]["Z_lame_axe"], 3)
    m["bague_Z"] = [round(INFO["info"]["Z_lame_axe"] - 0.01, 3), round(INFO["info"]["Z_lame_axe"] + 0.1, 3)]
    for k, (cx, cy, a, b, inc) in FENETRES.items():
        c = st((cx, cy))
        m[f"{k}"] = {"centre_XZ": [round(c[0], 3), round(c[1], 3)], "hauteur": round(2 * b / 4 * S, 3),
                     "largeur": round(2 * a / 4 * S * (KXD if c[0] > 0 else KXG) if abs(c[0]) > R_H * S else 2 * a / 4 * S, 3)}
    for k, (pied, pointe) in GRIFFES.items():
        a, b = st(pied), st(pointe)
        m[k] = {"longueur": round(math.dist(a, b), 3), "pointe_XZ": [round(b[0], 3), round(b[1], 3)]}
    return m


if __name__ == "__main__":
    ref = Image.open(BRIEFS / "miasma-reference.png").convert("RGBA")
    x3 = Image.open(BRIEFS / "miasma-ref-jonction-x3.png").convert("RGBA")
    # 1. sur le recadrage ×3 (réf [230, 20] → ×3)
    p_x3 = lambda p: ((g2r(p)[0] - 230) * 3, (g2r(p)[1] - 20) * 3)  # noqa: E731
    sup = x3.copy()
    sup.alpha_composite(calque(x3.size, p_x3, alpha=110))
    sil = Image.new("RGBA", x3.size, (235, 235, 235, 255))
    sil.alpha_composite(x3.point(lambda v: v // 4 + 40).convert("RGBA"))
    sil.alpha_composite(calque(x3.size, p_x3, coul=(30, 30, 30), alpha=255, trait=(30, 30, 30), creux=(235, 235, 235)))
    d = ImageDraw.Draw(sup)
    for k, (cx, cy, a, b, inc) in FENETRES.items():
        q = p_x3((cx + a + 6, cy))
        d.text(q, k.split()[0], fill=(255, 255, 255), font=F)
    for k, (pl, w) in LANIERES.items():
        d.text(p_x3((pl[-1][0] + 6, pl[-1][1] - 10)), k.split()[0], fill=(255, 255, 255), font=F)
    for k, (pied, pointe) in GRIFFES.items():
        d.text(p_x3((pointe[0] - 10, pointe[1] + 6)), k, fill=(255, 255, 255), font=FP)
    pl1 = cote([titre(x3, "image x3"), titre(sup, "trace sur l'image"), titre(sil, "formes pleines")], 900)
    pl1.save(C / "jonction1_trace_x3.png")
    # 2. transposé : 3/4 recalé (repère de l'image redressée) et face orthographique (studs)
    sys.path.insert(0, str(ICI))
    from oeil_planches3 import recale  # noqa: E402

    nous34 = recale(C / "jonction1_depart_34.png").convert("RGBA")
    p_red = lambda p: r2red(g2r(p))  # noqa: E731
    redref = Image.open(C / "reference_redressee.png").convert("RGBA")
    zone = (int(XA - 150), int(YJ - 150), int(XA + 150), int(YJ + 130))
    agr = lambda im: im.crop(zone).resize(((zone[2] - zone[0]) * 3, (zone[3] - zone[1]) * 3), Image.LANCZOS)  # noqa: E731
    p_zone = lambda p: ((p_red(p)[0] - zone[0]) * 3, (p_red(p)[1] - zone[1]) * 3)  # noqa: E731
    r_z, n_z = agr(redref), agr(nous34)
    r_s, n_s = r_z.copy(), n_z.copy()
    r_s.alpha_composite(calque(r_z.size, p_zone, alpha=110))
    n_s.alpha_composite(calque(n_z.size, p_zone, alpha=150))
    pl2 = cote([titre(r_s, "image (redressee) + trace"), titre(n_z, "nous 3/4, depart"), titre(n_s, "nous 3/4 + trace transpose")], 840)
    pl2.save(C / "jonction1_trace_34.png")
    # face orthographique
    cad = json.loads((C / "jonction1_face_cadre.json").read_text(encoding="utf-8"))
    k_ = cad["px_par_stud"]
    face = Image.open(C / "jonction1_face.png").convert("RGBA")
    fond = Image.new("RGBA", face.size, (12, 12, 14, 255))
    fond.alpha_composite(face)
    face = fond
    p_face = lambda p: (cad["rx"] / 2 + (red2st(p_red(p))[0] - cad["cx"]) * k_,  # noqa: E731
                        cad["ry"] / 2 - (red2st(p_red(p))[1] - cad["cz"]) * k_)
    f_s = face.copy()
    f_s.alpha_composite(calque(face.size, p_face, alpha=150))
    d = ImageDraw.Draw(f_s)
    for nom, z, c_ in (("PriseBasse", EMP["PriseBasse"]["loc"][2], (0, 255, 255)),
                       ("PriseHaute", EMP["PriseHaute"]["loc"][2], (0, 200, 255)), ("haut de lame (axe)", 0.0, (255, 255, 255))):
        y = cad["ry"] / 2 - (z - cad["cz"]) * k_
        d.line([(cad["rx"] / 2 - 260, y), (cad["rx"] / 2 + 260, y)], fill=c_ + (255,), width=2)
        d.text((cad["rx"] / 2 + 150, y - 22), nom, fill=c_ + (255,), font=FP)
    # graduation en studs (pas de 0,1) le long du bord gauche
    for i in range(-19, 18):
        z = i / 10
        y = cad["ry"] / 2 - (z - cad["cz"]) * k_
        d.line([(0, y), (14 if i % 5 else 30, y)], fill=(255, 255, 255, 255), width=1)
        if i % 5 == 0:
            d.text((34, y - 10), f"{z:+.1f}", fill=(255, 255, 255, 255), font=FP)
    pl3 = cote([titre(face, "nous de face, depart"), titre(f_s, "face + trace transpose (studs)")], 1100)
    pl3.save(C / "jonction1_trace_face.png")
    # 3. planche de départ : image | nous au 3/4
    refc = Image.open(C / "reference_redressee.png").convert("RGB")
    nous = recale(C / "jonction1_depart_34.png")
    h_ = min(refc.height, nous.height)
    pl0 = cote([titre(refc.crop((0, 0, refc.width, h_)), "image"), titre(nous.crop((0, 0, nous.width, h_)), "nous : chair G_E1 (matiere 5) + oeil H_N")], 1150)
    pl0.save(C / "jonction1_depart.png")
    m = mesures()
    (C / "jonction1_mesures.json").write_text(json.dumps(m, indent=1, ensure_ascii=False), encoding="utf-8")
    print(json.dumps(m, indent=1, ensure_ascii=False))
