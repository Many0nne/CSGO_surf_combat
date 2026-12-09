# /// script
# dependencies = ["pillow", "numpy", "scipy", "scikit-image"]
# ///
# Cette méthode permet de composer, dans l'espace de la vue de face du globe (texture 1024, globe = cadre entier),
# la sclère retouchée de D et un iris récupéré (C recoloré ou A corrigé) aux proportions de la référence, lorsqu'on
# prépare les assemblages M1 et M2 : `oeil_compose.py mesure` puis `oeil_compose.py M1|M2`.
import json
import os
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, map_coordinates

sys.path.insert(0, str(Path(__file__).parent))
from oeil_vaisseaux import VARIANTES, gros_vaisseaux, reseau_fin  # noqa: E402

R = Path(__file__).parent
SRC = R / "oeil" / "assemblages" / "sources"
N = 1024
IRIS = 0.52  # diamètre de l'iris / diamètre du globe (référence)
PUPILLE = 0.37  # diamètre de la pupille / diamètre de l'iris (référence)
VEINES_C = float(os.environ.get("OEIL_VEINES_C", "1"))  # vaisseaux fins de C ajoutés au centre (0 : D seul)


# Cette méthode permet de lire une image en flottants 0-1 (RVB).
def lire(p):
    return np.asarray(Image.open(p).convert("RGB"), dtype=np.float64) / 255.0


# Cette méthode permet d'écrire une image flottante 0-1.
def ecrire(a, p):
    p.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8)).save(p)
    print("ECRIT", p)


# Cette méthode permet de calculer la luminance d'une image RVB.
def lum(a):
    return a @ np.array([0.2126, 0.7152, 0.0722])


# Cette méthode permet de mesurer sur le recadrage ×4 de la référence le centre de la pupille, le rayon de l'iris et le
# profil de couleur médiane par anneau (rayon normalisé à l'iris), lorsqu'on recolore un iris d'après l'image.
def profil_reference():
    ref = lire(R / "controle" / "oeil0_reference_x4.png")
    h, w, _ = ref.shape
    L = lum(ref)
    yy, xx = np.mgrid[0:h, 0:w]
    zone = (np.hypot(xx - w / 2, yy - h / 2) < 80) & (L < 0.12)
    cy, cx = yy[zone].mean(), xx[zone].mean()
    rr = np.hypot(xx - cx, yy - cy)
    # rayon de l'iris : le diamètre mesuré à l'œil (≈ 51 px ×4 = 204) sert de départ, affiné sur la remontée après
    # le limbe sombre (plus forte pente de luminance entre 85 et 125 px)
    rayons = np.arange(60, 140)
    prof = np.array([np.median(L[(rr >= q - 1) & (rr < q + 1)]) for q in rayons])
    pente = np.gradient(gaussian_filter(prof, 2))
    sel = (rayons >= 85) & (rayons <= 125)
    ri = rayons[sel][np.argmax(pente[sel])]
    s = rr / ri
    bins = np.linspace(0, 1.25, 51)
    couleurs = []
    for a, b in zip(bins[:-1], bins[1:]):
        m = (s >= a) & (s < b)
        # médiane par canal, en écartant les reflets (luminance > 0,8)
        m &= L < 0.8
        couleurs.append(np.median(ref[m], axis=0) if m.sum() > 5 else couleurs[-1])
    centres = (bins[:-1] + bins[1:]) / 2
    # bord de pupille de la référence (première remontée au-dessus de 0,15) recalé sur PUPILLE : le profil de l'iris
    # (anneau, mauve, limbe) garde ses proportions entre la pupille et le bord
    lp = lum(np.array(couleurs))
    sp_ref = centres[np.nonzero(lp > 0.15)[0][0]] - (centres[1] - centres[0]) / 2
    cal = np.where(centres < sp_ref, centres * PUPILLE / sp_ref,
                   np.where(centres <= 1, PUPILLE + (centres - sp_ref) * (1 - PUPILLE) / (1 - sp_ref), centres))
    return (cx, cy, ri), cal, np.array(couleurs)


# Cette méthode permet de trouver, sur une texture d'iris carrée, le centre, le rayon de l'iris et le bord de la pupille
# pour chaque angle (fente ou disque), lorsqu'on remappe la pupille.
def geometrie_iris(img, seuil=0.06, n_angles=720):
    h, w, _ = img.shape
    L = gaussian_filter(lum(img), 1.0)
    cx, cy = (w - 1) / 2, (h - 1) / 2
    ang = np.linspace(0, 2 * np.pi, n_angles, endpoint=False)
    rmax = min(w, h) / 2
    rs = np.linspace(0, rmax, 800)
    bord_p, bord_i = [], []
    for t in ang:
        xs, ys = cx + rs * np.cos(t), cy - rs * np.sin(t)
        v = map_coordinates(L, [ys, xs], order=1, mode="nearest")
        clair = np.nonzero(v > seuil)[0]
        bord_p.append(rs[clair[0]] if len(clair) else 0)
        # bord de l'iris : dernier rayon non noir (coins noirs autour du disque)
        allume = np.nonzero(v > 0.03)[0]
        bord_i.append(rs[allume[-1]] if len(allume) else rmax)
    return (cx, cy), ang, np.array(bord_p), float(np.median(bord_i))


# Cette méthode permet de rééchantillonner un iris source vers une grille polaire normalisée (s = rayon / rayon de
# l'iris, pupille cible à PUPILLE/2·2 = PUPILLE en diamètre relatif), en étirant chaque rayon du bord de pupille source
# au bord de l'iris, lorsqu'on arrondit une fente ou qu'on fixe la taille de pupille.
def iris_polaire(img, s_out, t_out, geo, canaux=None):
    (cx, cy), ang, bord_p, ri = geo
    bp = np.interp(t_out % (2 * np.pi), ang, bord_p, period=2 * np.pi) / ri
    sp = PUPILLE  # rayon de pupille / rayon d'iris = rapport des diamètres
    u = np.where(s_out < sp, 0, bp + (s_out - sp) / (1 - sp) * (1 - bp))
    rad = np.clip(u, 0, 1) * ri
    xs, ys = cx + rad * np.cos(t_out), cy - rad * np.sin(t_out)
    a = img if canaux is None else canaux
    out = np.stack([map_coordinates(a[..., c], [ys, xs], order=1, mode="nearest") for c in range(3)], -1)
    return out, s_out < sp


# Cette méthode permet de recolorer un iris en imposant le profil de couleur de la référence anneau par anneau, tout en
# gardant les variations de luminance relatives de la source (fibres), lorsqu'on rapproche un iris brun ou rose de l'image.
def recolorer(iris, s, prof_s, prof_c, contraste=1.0):
    Ls = lum(iris)
    # luminance moyenne de la source par anneau
    bins = np.linspace(0, 1.0, 41)
    idx = np.clip(np.digitize(s, bins) - 1, 0, 39)
    moy = np.array([Ls[idx == k].mean() if (idx == k).any() else 1 for k in range(40)])
    moy = gaussian_filter(moy, 1)
    rel = Ls / np.maximum(moy[idx], 1e-3)
    rel = 1 + (rel - 1) * contraste
    cible = np.stack([np.interp(s, prof_s, prof_c[:, c]) for c in range(3)], -1)
    return cible * rel[..., None]


# Cette méthode permet de construire la sclère : fond en dégradé radial (couleurs de la référence), vaisseaux rouge
# sombre extraits de D (et de C au centre), lorsqu'on atténue le rouge de D vers l'image.
def sclere(r, prof_ref, coul_ref, variante=None, gain=(1, 1, 1)):
    # fond : blanc cassé chaud au centre, rosé puis assombri vers le bord (couleurs relevées sur la référence)
    centre, rose, bord = coul_ref
    t1 = np.clip((r - 0.55) / 0.30, 0, 1)[..., None]
    t2 = np.clip((r - 0.85) / 0.15, 0, 1)[..., None]
    fond = centre * (1 - t1) + rose * t1
    fond = fond * (1 - t2) + bord * t2
    vaisseau = np.array([0.42, 0.07, 0.07])
    if variante in VARIANTES:
        # étape 2a : réseau fin atténué, puis gros troncs (D prolongés vers l'iris, épaissis au bord), couleur du cœur
        # donnée telle quelle dans la texture finale (hors gain d'étalonnage de la sclère)
        p = VARIANTES[variante]
        fin = reseau_fin(r) * p["fin"]
        fond = np.clip(fond * np.array(gain), 0, 1)
        fond = fond * (1 - fin[..., None]) + vaisseau * np.array(gain) * fin[..., None]
        gros, _, _ = gros_vaisseaux(variante)
        a = (gros * p["opacite"])[..., None]
        return fond * (1 - a) + np.array(p["coeur"]) / 255 * a
    D = lire(SRC / "aplat_D.png")
    C = lire(SRC / "aplat_C.png")
    LD, LC = lum(D), lum(C)
    veines_d = np.clip(gaussian_filter(LD, 5) - LD, 0, None) / 0.12
    veines_c = np.clip(gaussian_filter(LC, 5) - LC, 0, None) / 0.05
    # C : seulement hors de son iris (0,45 du globe) ; D : partout où il en a
    veines_c *= np.clip((r - 0.50) / 0.05, 0, 1)
    v = np.clip(np.maximum(veines_d, VEINES_C * 0.8 * veines_c), 0, 1)
    v = gaussian_filter(v, 0.6)
    fond = fond * (1 - v[..., None]) + vaisseau * v[..., None]
    return np.clip(fond * np.array(gain), 0, 1)


# Cette méthode permet de relever sur la référence trois couleurs de sclère (près de l'iris, mi-chemin, bord du globe
# visible) en médiane hors vaisseaux, lorsqu'on dessine le fond de la sclère.
def couleurs_sclere(geo_ref):
    ref = lire(R / "controle" / "oeil0_reference_x4.png")
    cx, cy, ri = geo_ref
    h, w, _ = ref.shape
    yy, xx = np.mgrid[0:h, 0:w]
    s = np.hypot(xx - cx, yy - cy) / ri  # en rayons d'iris ; globe ≈ 1/0,52 = 1,92
    L = lum(ref)
    res = []
    for a, b in ((1.25, 1.45), (1.55, 1.70), (1.78, 1.88)):
        m = (s >= a) & (s < b) & (L > np.percentile(L[(s >= a) & (s < b)], 40)) & (L < 0.85)
        res.append(np.median(ref[m], axis=0))
    return res


# Cette méthode permet d'assembler la texture couleur (et normales pour M2) d'un assemblage.
def composer(nom):
    geo_ref, prof_s, prof_c = profil_reference()
    yy, xx = np.mgrid[0:N, 0:N]
    X, Z = (xx + 0.5) / (N / 2) - 1, 1 - (yy + 0.5) / (N / 2)  # espace globe, R = 1, Z vers le haut
    r = np.hypot(X, Z)
    t = np.arctan2(Z, X)
    s = r / IRIS  # rayon relatif à l'iris
    coul = couleurs_sclere(geo_ref)
    # V1, V2 : M1 inchangé (iris, fond, gains) sauf les vaisseaux
    nom_gains = "M1" if nom in VARIANTES else nom
    g = lire_gains(nom_gains)
    fond = sclere(r, prof_s, coul, nom, g["sclere"])
    if nom in ("M1", "R1", *VARIANTES):  # R1 : iris de M1, gains réétalonnés sur la lame
        src = lire(SRC / "C" / "3D_jpg.png")
        geo = geometrie_iris(src)
        nrm_src = None
    else:
        src = lire(SRC / "A" / "Demon_Eye_01_04-diffuse_jpg.png")
        geo = geometrie_iris(src, seuil=0.05)
        nrm_src = lire(SRC / "A" / "Demon_Eye_01-diffuse_jpg.png")
    print(f"{nom} source : rayon iris {geo[3]:.1f} px, pupille min/med/max {geo[2].min():.1f}/{np.median(geo[2]):.1f}/{geo[2].max():.1f} px")
    dedans = s < 1.0
    iris, pup = iris_polaire(src, np.minimum(s, 1), t, geo)
    iris = recolorer(iris, np.minimum(s, 1), prof_s, prof_c, contraste=float(os.environ.get("OEIL_CONTRASTE", "1.0")))
    # étalonnage (gains.json, écrit par `calibre`) : gain de l'anneau vers s 0,47, du mauve à partir de 0,70
    w = np.clip((np.minimum(s, 1) - 0.47) / 0.23, 0, 1)[..., None]
    iris = iris * (np.array(g["anneau"]) * (1 - w) + np.array(g["mauve"]) * w)
    iris[pup] = 0.015
    # sclère seule (sans iris ni ombre du limbe), pour le globe fixe de l'étape 2
    ecrire(fond, R / "oeil" / "assemblages" / nom / "sclere.png")
    # limbe fondu : passage iris → sclère sur ~10 % du rayon, avec l'ombre du limbe relevée sur la référence
    a = np.clip((1.04 - s) / 0.10, 0, 1)[..., None]
    # ombre du limbe hors de l'iris : luminance du profil de la référence rapportée à sa valeur à s = 1,2 (sclère),
    # donc égale à 1 à 1,2 et au-delà : pas d'arête
    l_prof = lum(prof_c)
    l_fin = np.interp(1.2, prof_s, l_prof)
    ombre_rel = np.clip(np.interp(np.clip(s, 0, 1.2), prof_s, l_prof) / l_fin, 0.25, 1)
    ombre_rel = np.where(s >= 1.2, 1, ombre_rel)[..., None]
    fond2 = fond * ombre_rel
    image = iris * a + fond2 * (1 - a)
    image[r > 1] = fond[r > 1]
    ecrire(image, R / "oeil" / "assemblages" / nom / "couleur.png")
    # calotte d'iris (étape 2b) : iris opaque jusqu'au limbe fondu (alpha a), puis ombre du limbe en voile sombre
    # translucide (sclère × ombre ≈ sclère sur laquelle on pose un sombre d'opacité 1 − ombre) : reste juste quand
    # la calotte tourne au-dessus d'une autre zone de la sclère
    sombre = np.array([0.10, 0.05, 0.05])
    a_sh = np.clip((1 - ombre_rel[..., 0]) / (1 - 0.10), 0, 1) * (s > 0.9)
    a_ir = a[..., 0]
    A = a_ir + a_sh * (1 - a_ir)
    coul_cal = (iris * a_ir[..., None] + sombre * (a_sh * (1 - a_ir))[..., None]) / np.maximum(A, 1e-4)[..., None]
    np.save(R / "oeil" / "assemblages" / nom / "calotte_rgba.npy", np.dstack([coul_cal, A]).astype(np.float32))
    nrm = np.zeros((N, N, 3))
    nrm[...] = (0.5, 0.5, 1.0)
    if nrm_src is not None:
        ni, _ = iris_polaire(src, np.minimum(s, 1), t, geo, canaux=nrm_src)
        ni[pup] = (0.5, 0.5, 1.0)
        # le relief du bord de la fente d'origine, étiré par le remappage, dessine un ovale autour de la pupille ronde :
        # normales aplaties à l'intérieur (s < 0,55), relief des fibres gardé au-delà
        k = np.clip((s - 0.50) / 0.12, 0, 1)[..., None] * a
        nrm = np.where(dedans[..., None], ni * k + nrm * (1 - k), nrm)
    ecrire(nrm, R / "oeil" / "assemblages" / nom / "normales.png")
    print(f"{nom} iris {IRIS * N:.0f} px de diamètre dans la texture (source {2 * geo[3]:.0f} px)")


# Cette méthode permet de mesurer un rendu de face (oeil_candidats_rendu.py, 480 px) avec les mêmes anneaux que la
# référence et d'en déduire les gains par canal (sclère, iris) qui rapprochent le rendu de l'image, lorsqu'on étalonne
# l'albédo d'un assemblage : `oeil_compose.py calibre <rendu_face.png> [r_englobant]`.
def calibrer(chemin, nom=None, r_englobant=1.013):
    img = lire(chemin)
    h, w, _ = img.shape
    rg = 0.82 * w / 2 / r_englobant  # rayon du globe en px
    ri = IRIS * rg
    yy, xx = np.mgrid[0:h, 0:w]
    rr = np.hypot(xx - (w - 1) / 2, yy - (h - 1) / 2)
    L = lum(img)
    _, prof_s, prof_c = profil_reference()
    res = {}
    nom_m = nom
    for nom, (a, b) in {"iris": (0.45, 0.9), "anneau": (0.40, 0.55), "mauve": (0.60, 0.80), "sclere": (1.25, 1.70)}.items():
        m = (rr >= a * ri) & (rr < b * ri) & (L < 0.8)
        rendu = np.median(img[m], axis=0)
        if nom == "sclere":
            cible = np.mean(couleurs_sclere(profil_reference()[0])[:2], axis=0)
        else:
            sel = (prof_s >= a) & (prof_s < b)
            cible = np.median(prof_c[sel], axis=0)
        res[nom] = (rendu, cible, cible / np.maximum(rendu, 1e-3))
        print(f"{nom:7s} rendu {np.round(rendu * 255).astype(int)} ref {np.round(cible * 255).astype(int)} gain {np.round(cible / np.maximum(rendu, 1e-3), 2)}")
    if nom_m:
        anciens = lire_gains(nom_m)
        neufs = {k: (np.array(anciens[k]) * res[k][2]).tolist() for k in ("anneau", "mauve", "sclere")}
        (R / "oeil" / "assemblages" / nom_m / "gains.json").write_text(json.dumps(neufs, indent=1), encoding="utf-8")
        print("GAINS", nom_m, {k: np.round(v, 2).tolist() for k, v in neufs.items()})
    return res


# Cette méthode permet de lire les gains d'étalonnage d'un assemblage (1 par défaut).
def lire_gains(nom_m):
    p = R / "oeil" / "assemblages" / nom_m / "gains.json"
    if p.exists():
        return json.loads(p.read_text(encoding="utf-8"))
    return {"anneau": [1, 1, 1], "mauve": [1, 1, 1], "sclere": [1, 1, 1]}


# Cette méthode permet de rééchantillonner une image de l'espace « vue de face » (x, z = sin θ · (cos φ, sin φ)) vers
# un dépliage polaire (rayon UV ∝ θ, de 0 à theta_max), lorsqu'on texture la demi-sphère (θ max 90°) ou la calotte
# d'iris (θ max 40°) sans l'étirement de la projection de face au bord.
def vers_polaire(img, theta_max_deg, n=N):
    yy, xx = np.mgrid[0:n, 0:n]
    u, v = (xx + 0.5) / n - 0.5, 0.5 - (yy + 0.5) / n
    rho = np.minimum(2 * np.hypot(u, v), 1.0)
    phi = np.arctan2(v, u)
    th = rho * np.radians(theta_max_deg)
    x, z = np.sin(th) * np.cos(phi), np.sin(th) * np.sin(phi)
    m = img.shape[0]
    cols, lignes = (x + 1) * m / 2 - 0.5, (1 - z) * m / 2 - 0.5
    return np.stack([map_coordinates(img[..., c], [lignes, cols], order=1, mode="nearest") for c in range(img.shape[2])], -1)


THETA_CALOTTE = 40.0  # demi-angle de la calotte d'iris (iris 31,3°, ombre du limbe jusqu'à ~39°)


# Couleurs du fond de sclère de la reprise 1 (étape 2) : bord allégé (≥ 60 % de la clarté du centre, l'ombre de la
# demi-sphère fait le reste) ; vaisseaux V1 (cœur 120, 20, 22) générés en polaire.
FOND_R1 = {"centre": (193, 166, 155), "rose": (184, 140, 130), "bord": (158, 108, 100)}
VAISSEAU_V1 = (120, 20, 22)


# Cette méthode permet de construire la sclère de la reprise 1 directement dans le dépliage polaire : fond radial
# (fonction de r = sin θ, comme M1), gain d'étalonnage, puis vaisseaux sinueux générés en polaire.
def sclere_polaire_r1(gain):
    from oeil_vaisseaux_polaire import generer

    yy, xx = np.mgrid[0:N, 0:N]
    u, v = (xx + 0.5) / N - 0.5, 0.5 - (yy + 0.5) / N
    th = np.minimum(2 * np.hypot(u, v), 1.0) * np.pi / 2
    r = np.sin(th)
    c, ro, b = (np.array(FOND_R1[k]) / 255 for k in ("centre", "rose", "bord"))
    t1 = np.clip((r - 0.55) / 0.30, 0, 1)[..., None]
    t2 = np.clip((r - 0.85) / 0.15, 0, 1)[..., None]
    fond = c * (1 - t1) + ro * t1
    fond = np.clip((fond * (1 - t2) + b * t2) * np.array(gain), 0, 1)
    troncs, fins, sous = generer()
    vc = np.array(VAISSEAU_V1) / 255
    a = np.clip(0.30 * fins + 0.30 * sous, 0, 1)[..., None]
    fond = fond * (1 - a) + vc * a
    a = (0.92 * troncs)[..., None]
    print("SCLERE R1 clarté bord / centre", round(float(lum(b[None])[0] / lum(c[None])[0]), 3))
    return fond * (1 - a) + vc * a


# Couleurs des vaisseaux de l'œil étape 3 : bord du trait, cœur plus sombre, halo rosé autour des gros troncs au bord.
VAISSEAU3_BORD = (150, 36, 38)
VAISSEAU3_COEUR = (86, 9, 13)
VAISSEAU3_HALO = (176, 92, 88)
HALO3 = float(os.environ.get("OEIL3_HALO", "0.50"))


# Nappe rouge du bord (œil étape 3 reprise 1) : forces N1 (calée sur l'image), N2 (≈ 60 %), N3 (≈ 140 %, bande 1,3 ×
# plus large). Le multiplicateur par canal aux nœuds de rayon (r = sin θ) est étalonné sur le gros plan de face rendu
# (`oeil3r1_iteration.sh … maj`) et lu dans oeil/assemblages/R1/nappe.json.
NAPPE_FORCES = {1: (1.0, 1.0), 2: (0.6, 1.0), 3: (1.4, 1.3)}  # (force, largeur)
NAPPE_DEFAUT = {"r": [0.72, 0.8, 0.9, 0.97, 1.0],
                "m": [[1, 1, 1], [0.98, 0.955, 0.95], [0.88, 0.70, 0.72], [0.62, 0.375, 0.43], [0.62, 0.375, 0.43]]}
NAPPE_BRUIT = float(os.environ.get("OEIL3_NAPPE_BRUIT", "0.40"))  # variation de la largeur de bande (±)
NAPPE_INTENSITE = float(os.environ.get("OEIL3_NAPPE_INTENSITE", "0.25"))  # variation de la force (±)
NAPPE_TRONCS = float(os.environ.get("OEIL3_NAPPE_TRONCS", "1.2"))  # élargissement autour de la base des troncs


# Cette méthode permet de lire les nœuds étalonnés de la nappe (défaut si absents).
def lire_nappe():
    p = R / "oeil" / "assemblages" / "R1" / "nappe.json"
    return json.loads(p.read_text(encoding="utf-8")) if p.exists() else NAPPE_DEFAUT


# Cette méthode permet de calculer le multiplicateur de la nappe rouge (N×N×3) dans le dépliage polaire : profil par canal
# en fonction de r, bande élargie ou amincie par un bruit angulaire basse fréquence et autour de la base des gros troncs
# (flou large du masque des troncs), bords sans contour, lorsqu'on rougit le bord de la sclère sous les vaisseaux.
def nappe_multiplicateur(r, phi, trait, niveau):
    force, largeur = NAPPE_FORCES[niveau]
    rng = np.random.default_rng(694 + 7)
    bruit = sum(rng.uniform(0.5, 1) * np.sin(k * phi + rng.uniform(0, 2 * np.pi)) for k in (2, 3, 5))
    bruit = bruit / np.abs(bruit).max()
    base = gaussian_filter(trait * (r > 0.85), 20)
    base = base / max(base.max(), 1e-6)
    w = largeur * np.clip(1 + NAPPE_BRUIT * bruit + NAPPE_TRONCS * base, 0.3, None)
    r_eff = 1 - (1 - r) / w  # bande plus large là où w > 1
    nd = lire_nappe()
    m = np.stack([np.interp(r_eff, nd["r"], [mm[c] for mm in nd["m"]], left=1.0) for c in range(3)], -1)
    # la zone claire autour de l'iris (étalonnée) reste intacte : la nappe n'agit qu'au-delà de r 0,82, montée douce à 0,89
    porte = np.clip((r - 0.82) / 0.07, 0, 1)
    porte = (porte * porte * (3 - 2 * porte))[..., None]
    # intensité aussi irrégulière (±25 %, autre bruit) : nappe plus sombre par endroits
    rng2 = np.random.default_rng(694 + 11)
    b2 = sum(rng2.uniform(0.5, 1) * np.sin(k * phi + rng2.uniform(0, 2 * np.pi)) for k in (1, 3, 4))
    b2 = (1 + NAPPE_INTENSITE * b2 / np.abs(b2).max())[..., None]
    return np.clip(1 + force * b2 * porte * (m - 1), 0.05, 1.2)


# Cette méthode permet de construire la sclère de l'œil étape 3 (variantes O3C, O3A, O3B ; O3N<k> = A + nappe rouge de
# force k) : fond et gain de R1 inchangés, vaisseaux générés en polaire à la force demandée (trait, cœur sombre, halo),
# trame fine et sous l'iris comme R1 ; la nappe multiplie le fond, la trame et le halo, sous les troncs.
def sclere_polaire_3(gain, force, nappe=None):
    from oeil_vaisseaux_polaire import generer3

    yy, xx = np.mgrid[0:N, 0:N]
    u, v = (xx + 0.5) / N - 0.5, 0.5 - (yy + 0.5) / N
    th = np.minimum(2 * np.hypot(u, v), 1.0) * np.pi / 2
    r = np.sin(th)
    c, ro, b = (np.array(FOND_R1[k]) / 255 for k in ("centre", "rose", "bord"))
    t1 = np.clip((r - 0.55) / 0.30, 0, 1)[..., None]
    t2 = np.clip((r - 0.85) / 0.15, 0, 1)[..., None]
    fond = c * (1 - t1) + ro * t1
    fond = np.clip((fond * (1 - t2) + b * t2) * np.array(gain), 0, 1)
    trait, coeur, halo, fins, sous = generer3(force)
    vc = np.array(VAISSEAU_V1) / 255
    a = np.clip(0.30 * fins + 0.30 * sous, 0, 1)[..., None]
    fond = fond * (1 - a) + vc * a
    a = np.clip(HALO3 * halo, 0, 1)[..., None]
    fond = fond * (1 - a) + np.array(VAISSEAU3_HALO) / 255 * np.array(gain) * a
    if nappe:
        fond = fond * nappe_multiplicateur(r, np.arctan2(v, u), trait, nappe)
    a = (0.92 * trait)[..., None]
    fond = fond * (1 - a) + np.array(VAISSEAU3_BORD) / 255 * a
    a = (0.85 * coeur)[..., None]
    return fond * (1 - a) + np.array(VAISSEAU3_COEUR) / 255 * a


OEIL_DEFAUT = "O3N1"  # œil validé par l'utilisateur (étape 3 reprise 1) : vaisseaux A + nappe rouge N1


# Cette méthode permet d'écrire les deux textures polaires de l'œil posé (sclère du globe fixe, iris RGBA de la calotte).
def polaire(nom):
    d = R / "oeil" / "assemblages" / nom
    if nom.startswith("O3N"):  # œil étape 3 reprise 1 : A + nappe rouge du bord de force N1, N2, N3
        d = R / "oeil" / "assemblages" / "R1"
        sc_pol = sclere_polaire_3(lire_gains("R1")["sclere"], "A", nappe=int(nom[3]))
    elif nom.startswith("O3"):  # œil étape 3 : iris, fond et gains de R1, vaisseaux à la force O3<C|A|B>
        d = R / "oeil" / "assemblages" / "R1"
        sc_pol = sclere_polaire_3(lire_gains("R1")["sclere"], nom[2])
    elif nom == "R1":
        sc_pol = sclere_polaire_r1(lire_gains(nom)["sclere"])
    else:
        sc_pol = vers_polaire(lire(d / "sclere.png"), 90.0)
    if not (d / "calotte_rgba.npy").exists():  # intermédiaire non versionné (*.npy) : régénéré depuis l'assemblage
        composer(d.name)
    ecrire(sc_pol, R / "oeil" / "pose" / nom / "oeil_sclere.png")
    cal = vers_polaire(np.load(d / "calotte_rgba.npy").astype(np.float64), THETA_CALOTTE)
    p = R / "oeil" / "pose" / nom / "oeil_iris.png"
    Image.fromarray((np.clip(cal, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA").save(p)
    print("ECRIT", p, "alpha au bord", round(float(cal[N // 2, -2, 3]), 3))


if __name__ == "__main__":
    if sys.argv[1] == "polaire":
        # sans nom : l'œil retenu (OEIL_DEFAUT = O3N1 : iris M1/R1, vaisseaux A, nappe N1)
        polaire(sys.argv[2] if len(sys.argv) > 2 else OEIL_DEFAUT)
    elif sys.argv[1] == "calibre":
        # OEIL_R_ENGLOBANT : rayon englobant / R du rendu (1,013 avec la coque de M1, 1 pour l'œil posé)
        calibrer(sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None,
                 float(os.environ.get("OEIL_R_ENGLOBANT", "1.013")))
    elif sys.argv[1] == "mesure":
        (cx, cy, ri), ps, pc = profil_reference()
        print(f"REF pupille centre ({cx:.1f}, {cy:.1f}) rayon iris {ri} px (x4) -> diamètre {2 * ri / 4:.1f} px image")
        for k in range(0, len(ps), 2):
            print(f"   s={ps[k]:.3f} rvb={tuple(np.round(pc[k] * 255).astype(int))}")
        print("SCLERE", [tuple(np.round(c * 255).astype(int)) for c in couleurs_sclere((cx, cy, ri))])
        for nom, p, sl in (("C", SRC / "C" / "3D_jpg.png", 0.06), ("A", SRC / "A" / "Demon_Eye_01_04-diffuse_jpg.png", 0.05)):
            g = geometrie_iris(lire(p), seuil=sl)
            print(f"{nom} rayon iris {g[3]:.1f} pupille min/med/max {g[2].min():.1f}/{np.median(g[2]):.1f}/{g[2].max():.1f} rapport med {np.median(g[2]) / g[3]:.3f}")
    else:
        composer(sys.argv[1])
