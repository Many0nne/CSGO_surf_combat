# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Étape 0 (#694) : redressement de l'image, tracés du relevé posés sur l'image ×4 et cotes en studs.
# Entrées : image de référence, controle/masque.npy (releve_masque.py).
# Sorties (controle/) : redressement.png, releve_traces_x4.png (+ recadrages), releve_cotes.png, releve.json.
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as ndi
from skimage import measure, morphology

REF = Path(sys.argv[1])
OUT = Path(__file__).parent / "controle"
HAUTEUR_JOUEUR = 8.3  # studs, StarterCharacter mesuré (docs/ui.md, « Mesures »), pieds à -4,77 sous la racine
LONGUEUR_ARME = 0.8 * HAUTEUR_JOUEUR

img = Image.open(REF).convert("RGB")
W, H = img.size
arr = np.asarray(img).astype(np.float32)
lum = 0.2126 * arr[..., 0] + 0.7152 * arr[..., 1] + 0.0722 * arr[..., 2]
mask = np.load(OUT / "masque.npy")

# ── Relevés à l'œil sur les agrandissements quadrillés ×4 (controle/g_*.png), coordonnées de l'image source ──
# Bandes longitudinales des deux bords (ligne intérieure de la bande, de haut en bas)
BANDE_GAUCHE = [(242, 262), (262, 300), (271, 332), (272, 400), (280, 452), (300, 515), (322, 600), (345, 660),
                (367, 700), (390, 740), (417, 797), (445, 850), (462, 900), (485, 950), (500, 975)]
BANDE_DROITE = [(565, 349), (541, 372), (540, 420), (540, 500), (535, 540), (530, 600), (530, 720), (530, 840),
                (530, 960)]
# Arête du haut de l'épaulement (limite face avant / face du dessus éclairée)
ARETE_EPAULE_G = [(242, 261), (276, 315), (337, 337)]
ARETE_EPAULE_D = [(460, 372), (540, 370), (565, 349)]
# Pli vertical du bas de lame (limite du plan droit plus clair, ref_contraste.png ; arête ou pli, à confirmer)
ARETE_MEDIANE = [(455, 622), (470, 700), (482, 760), (490, 830), (496, 900), (502, 975)]
# Bout cassé de la pointe (bord inférieur)
POINTE_CASSEE = [(472, 988), (500, 980), (520, 968), (548, 958)]
# Fissures intérieures visibles (éclats qui entament la face)
FISSURES = [
    [(270, 332), (280, 338), (290, 336)],
    [(275, 530), (293, 538), (288, 548)],
    [(322, 603), (335, 610), (345, 620)],
    [(490, 885), (500, 870)],
    [(530, 905), (536, 895)],
]
# Entailles principales du contour (creux en V, marches), relevées sur g_*.png et gc_*.png
ENTAILLES = [(238, 352), (258, 487), (291, 538), (305, 607), (421, 862), (436, 906),
             (559, 402), (557, 452), (554, 490), (546, 578)]
# Œil : amande extérieure (bourrelet) et ouverture intérieure (lèvre), points extrêmes
AMANDE_EXT = {"haut": (420, 422), "bas": (452, 617), "gauche": (365, 515), "droite": (497, 510)}
AMANDE_INT = {"haut": (427, 462), "bas": (438, 577), "gauche": (378, 520), "droite": (482, 515)}
# coins rentrants où la silhouette du haut de lame rejoint la poignée (gauche, droite), relevés sur releve_x4_haut
JONCTION_G, JONCTION_D = (358, 303), (438, 337)
FIN_BANDE_Y = 265  # dernier tour de bande visible au-dessus des racines


# Cette méthode permet de trouver le centre d'une ligne de masque (milieu gauche-droite) lorsqu'on suit la poignée.
def centre_ligne(m, y):
    xs = np.nonzero(m[y])[0]
    return (xs.min() + xs.max()) / 2 if len(xs) else None


# ── Axe : centre de la poignée (rangées 100-250), ajusté par moindres carrés ──
rows = np.arange(100, 250)
cx = np.array([centre_ligne(mask, y) for y in rows])
pente, orig = np.polyfit(rows, cx, 1)  # x = pente * y + orig
angle_poignee = math.degrees(math.atan(pente))
ys, xs = np.nonzero(mask)
haut = (xs[ys == ys.min()].mean(), ys.min())
bas_i = np.argmax(ys)
bas = (xs[bas_i], ys[bas_i])
angle_pp = math.degrees(math.atan2(bas[0] - haut[0], bas[1] - haut[1]))
# axe retenu : poignée prolongée ; la ligne pommeau→point le plus bas est donnée pour comparaison
ANGLE = angle_poignee
print(f"axe poignée {angle_poignee:.2f}°, pommeau→point bas {angle_pp:.2f}°")

# Redressement : rotation autour du centre de l'image pour rendre l'axe vertical (pointe en bas)
CX, CY = W / 2, H / 2
th = math.radians(ANGLE)


# Cette méthode permet de projeter un point de l'image source dans l'image redressée (même rotation que PIL).
def rot(p):
    x, y = p[0] - CX, p[1] - CY
    return (CX + x * math.cos(th) - y * math.sin(th), CY + x * math.sin(th) + y * math.cos(th))


# PIL tourne dans le sens trigonométrique à l'écran pour un angle positif ; l'axe penche vers la droite en
# descendant (pente > 0), il faut donc tourner de -ANGLE à l'écran... vérifié ci-dessous sur l'axe.
img_r = img.rotate(-ANGLE, resample=Image.BICUBIC, center=(CX, CY), fillcolor=(8, 10, 12))
mask_r = np.asarray(Image.fromarray(mask.astype(np.uint8) * 255).rotate(-ANGLE, resample=Image.BILINEAR,
                                                                          center=(CX, CY))) > 127
a, b = rot((orig + pente * 100, 100)), rot((orig + pente * 250, 250))
print("contrôle axe redressé : x haut", round(a[0], 1), "x bas", round(b[0], 1))

ys, xs = np.nonzero(mask_r)
y_top, y_bot = ys.min(), ys.max()
L_px = y_bot - y_top
s = LONGUEUR_ARME / L_px  # studs par pixel
largeurs = {y: (np.nonzero(mask_r[y])[0].min(), np.nonzero(mask_r[y])[0].max()) for y in range(y_top, y_bot + 1)
            if mask_r[y].any()}
w_px = {y: r - l for y, (l, r) in largeurs.items()}
y_wmax = max(w_px, key=w_px.get)
x_axe = a[0]

# pommeau : largeur maximale dans les 70 premiers px, fin = étranglement sous la boule
zone = [y for y in range(y_top, y_top + 80)]
y_pom_fin = min(range(y_top + 25, y_top + 80), key=lambda y: w_px.get(y, 999))
w_poignee = np.median([w_px[y] for y in range(y_pom_fin + 10, y_pom_fin + 150)])
# fin visible de la bande enroulée (relevée à l'œil, z_poignee.png) : sous elle, les racines de l'œil cachent tout
y_fin_bande = rot((orig + pente * FIN_BANDE_Y, FIN_BANDE_Y))[1]
# jonction poignée-lame : l'axe croise le bord supérieur (silhouette) de la lame, entre les deux coins rentrants
(gx, gy), (dx_, dy_) = rot(JONCTION_G), rot(JONCTION_D)
y_jonction = gy + (dy_ - gy) * (x_axe - gx) / (dx_ - gx)
# épaulements : pointes gauche et droite redressées
ep_g, ep_d = rot(ARETE_EPAULE_G[0]), rot(ARETE_EPAULE_D[-1])

# ── Œil : sclérotique et iris tirés des pixels dans la zone de l'amande ──
box = (slice(455, 590), slice(370, 492))
sub = arr[box]
sl = lum[box]
# le bas de la sclérotique est dans l'ombre (rose < 140) : on prend l'enveloppe convexe des parties claires
scl = (sl > 120) & (sub[..., 0] > sub[..., 2])
scl = morphology.opening(scl, morphology.disk(2))
lab0 = measure.label(scl)
grands = [r for r in measure.regionprops(lab0) if r.area > 60]
scl = morphology.convex_hull_image(np.isin(lab0, [r.label for r in grands]))
lab = measure.label(scl)
p = max(measure.regionprops(lab), key=lambda r: r.area)
scl_c = (p.centroid[1] + 370, p.centroid[0] + 455)
scl_bbox = (p.bbox[1] + 370, p.bbox[0] + 455, p.bbox[3] + 370, p.bbox[2] + 455)
# iris : disque sombre (violet, anneau orangé, pupille noire) à l'intérieur de la sclérotique comblée
iris = (ndi.gaussian_filter(sl, 2.0) < 125) & (lab == p.label)
iris = ndi.binary_fill_holes(morphology.opening(iris, morphology.disk(3)))
ilab = measure.label(iris)
ip = max(measure.regionprops(ilab), key=lambda r: r.area)
iris_c = (ip.centroid[1] + 370, ip.centroid[0] + 455)
iris_r = math.sqrt(ip.area / math.pi)
print("sclérotique centre", scl_c, "boite", scl_bbox, "iris centre", iris_c, "rayon", round(iris_r, 1))

# ── Entailles du contour : creux entre le masque et sa fermeture (disque 9) ──
ferm = morphology.closing(mask, morphology.disk(9))
creux = measure.label(ferm & ~mask)
entailles = []
for r in measure.regionprops(creux):
    if r.area >= 25:
        cy, cxx = r.centroid
        entailles.append({"x": round(cxx), "y": round(cy), "aire_px": int(r.area),
                          "profondeur_px": int(max(r.bbox[2] - r.bbox[0], r.bbox[3] - r.bbox[1]))})
print("entailles", len(entailles))


# ── Rendu 1 : redressement avant/après ──
# Cette méthode permet de tracer une polyligne sur une image PIL avec un facteur d'échelle.
def poly(d, pts, k, col, w=2, ferme=False):
    pts = [(x * k, y * k) for x, y in pts]
    if ferme:
        pts = pts + [pts[0]]
    d.line(pts, fill=col, width=w, joint="curve")


try:
    FONT = ImageFont.truetype("arial.ttf", 18)
    FONT_G = ImageFont.truetype("arial.ttf", 40)
except OSError:
    FONT = FONT_G = ImageFont.load_default()

av = img.copy()
d = ImageDraw.Draw(av)
d.line([(orig + pente * 0, 0), (orig + pente * H, H)], fill=(0, 255, 255), width=2)
d.line([haut, bas], fill=(255, 0, 255), width=1)
d.text((10, 10), f"avant : axe de la poignée à {angle_poignee:.1f}° de la verticale", fill=(0, 255, 255), font=FONT)
d.text((10, 32), f"pommeau → point le plus bas : {angle_pp:.1f}°", fill=(255, 0, 255), font=FONT)
ap = img_r.copy()
d = ImageDraw.Draw(ap)
d.line([(x_axe, 0), (x_axe, H)], fill=(0, 255, 255), width=2)
d.text((10, 10), f"après : rotation de {ANGLE:.1f}° (sens horaire), aucune autre déformation", fill=(0, 255, 255),
       font=FONT)
red = Image.new("RGB", (2 * W + 10, H), (40, 40, 40))
red.paste(av, (0, 0))
red.paste(ap, (W + 10, 0))
red.save(OUT / "redressement.png")

# ── Rendu 2 : tracés sur l'image redressée ×4 ──
K = 4
big = img_r.resize((W * K, H * K), Image.LANCZOS)
d = ImageDraw.Draw(big)
for c in measure.find_contours(mask_r.astype(float), 0.5):
    if len(c) > 200:
        poly(d, [(q[1], q[0]) for q in c], K, (255, 230, 0), 3)
R = lambda pts: [rot(q) for q in pts]  # noqa: E731
poly(d, R(BANDE_GAUCHE), K, (0, 200, 255), 3)
poly(d, R(BANDE_DROITE), K, (0, 255, 120), 4)
poly(d, R(ARETE_EPAULE_G), K, (0, 200, 255), 3)
poly(d, R(ARETE_EPAULE_D), K, (0, 255, 120), 3)
poly(d, R(ARETE_MEDIANE), K, (255, 140, 0), 3)
poly(d, R(POINTE_CASSEE), K, (255, 60, 60), 5)
for f in FISSURES:
    poly(d, R(f), K, (255, 0, 255), 4)
for e in [{"x": q[0], "y": q[1]} for q in ENTAILLES] + entailles:
    x, y = rot((e["x"], e["y"]))
    d.ellipse([(x - 5) * K, (y - 5) * K, (x + 5) * K, (y + 5) * K], outline=(255, 0, 255), width=3)


# Cette méthode permet d'approcher une amande (lentille à pointes en haut et en bas) par ses 4 points extrêmes.
def amande(pts, n=80, pointu=0.75):
    hx, hy = pts["haut"]
    bx, by = pts["bas"]
    ax = np.array([bx - hx, by - hy], float)
    L = np.linalg.norm(ax)
    u = ax / L
    nrm = np.array([u[1], -u[0]])  # vers la gauche de l'image (côté gauche quand on descend)
    g, dr = np.array(pts["gauche"], float), np.array(pts["droite"], float)
    h = np.array([hx, hy], float)
    wg = abs(np.dot(g - h, nrm))
    wd = abs(np.dot(dr - h, nrm))
    sg = np.clip(np.dot(g - h, u) / L, 0.2, 0.8)
    sd_ = np.clip(np.dot(dr - h, u) / L, 0.2, 0.8)
    out = []
    for t in np.linspace(0, 1, n):  # côté droit, haut → bas
        sh = t ** (math.log(0.5) / math.log(sd_))
        out.append(h + u * L * t - nrm * wd * math.sin(math.pi * sh) ** pointu)
    for t in np.linspace(1, 0, n):  # côté gauche, bas → haut
        sh = t ** (math.log(0.5) / math.log(sg))
        out.append(h + u * L * t + nrm * wg * math.sin(math.pi * sh) ** pointu)
    return [tuple(q) for q in out]


am_ext, am_int = amande(AMANDE_EXT), amande(AMANDE_INT, pointu=0.5)
poly(d, R(am_ext), K, (255, 80, 160), 4, True)
poly(d, R(am_int), K, (255, 200, 220), 3, True)
ic = rot(iris_c)
d.ellipse([(ic[0] - iris_r) * K, (ic[1] - iris_r) * K, (ic[0] + iris_r) * K, (ic[1] + iris_r) * K],
          outline=(170, 120, 255), width=4)
d.line([(ic[0] - 8) * K, ic[1] * K, (ic[0] + 8) * K, ic[1] * K], fill=(170, 120, 255), width=3)
d.line([ic[0] * K, (ic[1] - 8) * K, ic[0] * K, (ic[1] + 8) * K], fill=(170, 120, 255), width=3)
# repères poignée / pommeau / jonction
for y, lab_, col in [(y_top, "haut du pommeau", (255, 255, 255)), (y_pom_fin, "fin du pommeau", (255, 255, 255)),
                     (y_fin_bande, "fin visible de la bande", (255, 255, 255)),
                     (y_jonction, "jonction poignée-lame (entre les coins rentrants)", (255, 255, 255)),
                     (y_bot, "point le plus bas", (255, 60, 60))]:
    d.line([(x_axe - 60) * K, y * K, (x_axe + 60) * K, y * K], fill=col, width=2)
    d.text(((x_axe + 64) * K, y * K - 20), lab_, fill=col, font=FONT_G)
d.line([x_axe * K, 0, x_axe * K, H * K], fill=(0, 255, 255), width=1)
leg = [("contour tiré des pixels", (255, 230, 0)), ("bande du bord gauche (ligne intérieure)", (0, 200, 255)),
       ("bande du bord droit (biseau supposé)", (0, 255, 120)), ("ligne médiane du bas de lame", (255, 140, 0)),
       ("bout cassé", (255, 60, 60)), ("entailles du bord (cercles) / fissures", (255, 0, 255)),
       ("amande extérieure (bourrelet)", (255, 80, 160)), ("ouverture intérieure (lèvre)", (255, 200, 220)),
       ("iris (tiré des pixels)", (170, 120, 255))]
for i, (t, c) in enumerate(leg):
    d.rectangle([40, 40 + i * 56, 80, 80 + i * 56], fill=c)
    d.text((95, 40 + i * 56), t, fill=c, font=FONT_G)
big.save(OUT / "releve_traces_x4.png")
# recadrages ×4 pour la lecture (coordonnées de l'image redressée)
for nom, (x0, y0, x1, y1) in {"haut": (200, 20, 620, 420), "oeil": (330, 380, 560, 660),
                              "milieu": (220, 380, 620, 720), "bas": (300, 680, 620, 1010)}.items():
    big.crop((x0 * K, y0 * K, x1 * K, y1 * K)).save(OUT / f"releve_x4_{nom}.png")

# ── Rendu 3 : cotes en studs sur la silhouette redressée ──
cot = img_r.copy().convert("RGB")
ov = np.asarray(cot).astype(np.float32)
ov[mask_r] = ov[mask_r] * 0.5 + np.array([80, 80, 90]) * 0.5
cot = Image.fromarray(ov.astype(np.uint8))
d = ImageDraw.Draw(cot)
f = lambda px: f"{px * s:.2f} st"  # noqa: E731
xl = 120
d.line([(xl, y_top), (xl, y_bot)], fill=(255, 255, 0), width=2)
d.text((xl - 110, (y_top + y_bot) / 2), f"totale\n{f(L_px)}\n({L_px} px)", fill=(255, 255, 0), font=FONT)
xp = 170
d.line([(xp, y_top), (xp, y_pom_fin)], fill=(255, 255, 255), width=2)
d.text((xp + 6, y_top), f"pommeau {f(y_pom_fin - y_top)}", fill=(255, 255, 255), font=FONT)
d.line([(xp, y_pom_fin), (xp, y_jonction)], fill=(0, 255, 255), width=2)
d.text((xp + 6, (y_pom_fin + y_jonction) / 2), f"poignée\n{f(y_jonction - y_pom_fin)}", fill=(0, 255, 255), font=FONT)
d.line([(xp, y_jonction), (xp, y_bot)], fill=(255, 140, 0), width=2)
d.text((xp + 6, y_jonction + 30), f"lame (jonction\n→ bas) {f(y_bot - y_jonction)}", fill=(255, 140, 0), font=FONT)
l_, r_ = largeurs[y_wmax]
d.line([(l_, y_wmax), (r_, y_wmax)], fill=(255, 80, 80), width=2)
d.text((r_ + 8, y_wmax - 10), f"largeur max\n{f(r_ - l_)}", fill=(255, 80, 80), font=FONT)
pg = rot(AMANDE_EXT["haut"]), rot(AMANDE_EXT["bas"])
d.line([(ic[0], y_top), (ic[0], ic[1])], fill=(170, 120, 255), width=1)
d.text((ic[0] + 50, ic[1] - 40), f"centre iris : {f(ic[1] - y_top)} sous le pommeau\n"
       f"{f(ic[1] - y_jonction)} sous la jonction\n{f(ic[0] - x_axe)} de l'axe", fill=(170, 120, 255), font=FONT)
d.ellipse([ic[0] - 3, ic[1] - 3, ic[0] + 3, ic[1] + 3], fill=(170, 120, 255))
for q in pg:
    d.ellipse([q[0] - 3, q[1] - 3, q[0] + 3, q[1] + 3], fill=(255, 80, 160))
cot.save(OUT / "releve_cotes.png")


# Cette méthode permet de mesurer une amande (hauteur pointe à pointe et largeur max) en studs.
def mesure_amande(pts):
    hgt = math.dist(pts["haut"], pts["bas"])
    hx, hy = pts["haut"]
    bx, by = pts["bas"]
    u = np.array([bx - hx, by - hy]) / hgt
    nrm = np.array([u[1], -u[0]])
    larg = abs(np.dot(np.subtract(pts["gauche"], pts["droite"]), nrm))
    return round(hgt * s, 3), round(larg * s, 3)


res = {
    "hauteur_joueur_studs": HAUTEUR_JOUEUR,
    "longueur_arme_studs": round(LONGUEUR_ARME, 3),
    "studs_par_px": s,
    "angle_poignee_deg": round(angle_poignee, 2),
    "angle_pommeau_point_bas_deg": round(angle_pp, 2),
    "longueur_px": int(L_px),
    "pommeau_studs": round((y_pom_fin - y_top) * s, 3),
    "pommeau_largeur_studs": round(max(w_px[y] for y in range(y_top, y_pom_fin)) * s, 3),
    "poignee_studs": round((y_jonction - y_pom_fin) * s, 3),
    "bande_visible_studs": round((y_fin_bande - y_pom_fin) * s, 3),
    "racines_fin_bande_a_jonction_studs": round((y_jonction - y_fin_bande) * s, 3),
    "epaulement_g_au_dessus_jonction_studs": round((y_jonction - ep_g[1]) * s, 3),
    "epaulement_d_au_dessus_jonction_studs": round((y_jonction - ep_d[1]) * s, 3),
    "poignee_largeur_studs": round(w_poignee * s, 3),
    "lame_studs": round((y_bot - y_jonction) * s, 3),
    "largeur_max_studs": round(w_px[y_wmax] * s, 3),
    "largeur_max_a_studs_sous_jonction": round((y_wmax - y_jonction) * s, 3),
    "epaulement_ecart_g_d_studs": round((ep_d[0] - ep_g[0]) * s, 3),
    "epaulement_pente_deg_apres_redressement": round(math.degrees(math.atan2(ep_d[1] - ep_g[1],
                                                                             ep_d[0] - ep_g[0])), 1),
    "iris_centre_sous_pommeau_studs": round((ic[1] - y_top) * s, 3),
    "iris_centre_sous_jonction_studs": round((ic[1] - y_jonction) * s, 3),
    "iris_centre_ecart_axe_studs": round((ic[0] - x_axe) * s, 3),
    "iris_centre_fraction_longueur_lame": round((ic[1] - y_jonction) / (y_bot - y_jonction), 3),
    "iris_diametre_studs": round(2 * iris_r * s, 3),
    "scl_largeur_studs": round((scl_bbox[2] - scl_bbox[0]) * s, 3),
    "scl_hauteur_studs": round((scl_bbox[3] - scl_bbox[1]) * s, 3),
    "amande_ext_hauteur_largeur_studs": mesure_amande(AMANDE_EXT),
    "amande_int_hauteur_largeur_studs": mesure_amande(AMANDE_INT),
    "bande_gauche_largeur_px_a_y450": None,
    "entailles_auto": entailles,
}
# largeur des bandes, mesurée horizontalement dans l'image redressée à quelques hauteurs
for nom, ligne, cote in [("gauche", BANDE_GAUCHE, 0), ("droite", BANDE_DROITE, 1)]:
    lr = R(ligne)
    vals = []
    for yy in (430, 520, 620, 760, 900):
        pts = sorted(lr, key=lambda q: q[1])
        for (x1, y1), (x2, y2) in zip(pts, pts[1:]):
            if y1 <= yy <= y2 and y2 > y1:
                xi = x1 + (x2 - x1) * (yy - y1) / (y2 - y1)
                bord = largeurs[yy][cote]
                vals.append((yy, round(abs(xi - bord) * s, 3)))
    res[f"bande_{nom}_largeur_studs"] = vals
del res["bande_gauche_largeur_px_a_y450"]
# repère et tracés redressés, repris par forme_geo.py (étape 1) ; masque redressé à part
res["repere"] = {"angle_deg": ANGLE, "cx": CX, "cy": CY, "x_axe": x_axe, "y_top": int(y_top), "y_bot": int(y_bot),
                 "y_pom_fin": int(y_pom_fin), "y_fin_bande": y_fin_bande, "y_jonction": y_jonction, "s": s,
                 "w_poignee_px": float(w_poignee), "iris_c": list(ic), "iris_r_px": iris_r}
res["traces_redresses"] = {nom: [list(rot(q)) for q in pts] for nom, pts in {
    "bande_gauche": BANDE_GAUCHE, "bande_droite": BANDE_DROITE, "arete_epaule_g": ARETE_EPAULE_G,
    "arete_epaule_d": ARETE_EPAULE_D, "arete_mediane": ARETE_MEDIANE, "pointe_cassee": POINTE_CASSEE,
    "entailles": ENTAILLES, "jonction": [JONCTION_G, JONCTION_D]}.items()}
res["traces_redresses"]["amande_ext"] = [list(rot(q)) for q in am_ext]
res["traces_redresses"]["amande_ext_points"] = {k: list(rot(v)) for k, v in AMANDE_EXT.items()}
np.save(OUT / "masque_redresse.npy", mask_r)
img_r.save(OUT / "reference_redressee.png")
(OUT / "releve.json").write_text(json.dumps(res, indent=1, ensure_ascii=False), encoding="utf-8")
print(json.dumps({k: v for k, v in res.items() if k != "entailles_auto"}, indent=1, ensure_ascii=False))
