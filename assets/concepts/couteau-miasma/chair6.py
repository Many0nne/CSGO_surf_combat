# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Chair, étape 6 (#694) : matière seule sur la géométrie figée de G_E1 (aucune géométrie refaite).
# - Copie chair/G_E1 → chair/<nom> (champ de hauteur, maillage dense, fibres, micro-veines, bouts).
# - creux.png (grille du plan) : occlusion cuite de la chair (creux entre bras, pied des flancs, fentes, fond des
#   sillons) ; et, dans le canal B de microveines.png, l'ombre de contact sur la pierre au pied de la chair.
# - oeil_sclere.png : la sclère de l'œil retenu, teintée d'un dégradé rouge-brun sur le pourtour (profil par anneaux et
#   par quadrant calé sur l'image), vaisseaux élargis et adoucis (même tracé), croissant d'ombre sous la paupière
#   supérieure. Cuite dans la texture du globe, qui ne tourne pas : l'ombre reste liée à la paupière quand la pupille
#   bouge (la calotte iris + cornée, qui tourne, n'est pas touchée).
#   uv run chair6.py <nom> <force>   (force 1 = M1, 1,25 = M2 : creux et pourtour plus sombres, ombre plus large)
import json
import math
import shutil
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

ICI = Path(__file__).parent
NOM, FORCE = sys.argv[1], float(sys.argv[2])
SRC, DOS = ICI / "chair" / "G_E1", ICI / "chair" / sys.argv[1]
R = 0.37
lisse = lambda x: np.clip(x, 0, 1) ** 2 * (3 - 2 * np.clip(x, 0, 1))
# profil de la sclère mesuré sur l'image / sur E1 étape 5 (chair6_base.json), RVB par anneau (limbe → bord)
RAPPORTS = json.loads((ICI / "controle" / "chair6_base.json").read_text(encoding="utf-8"))
# second recalage (facultatif) : mesure de la sclère d'une passe précédente de M1 (controle/chair6_corr.json)
_c = ICI / "controle" / "chair6_corr.json"
CORR = json.loads(_c.read_text(encoding="utf-8"))["chair6_it:H_M1"]["sclere"] if _c.exists() else None
# reprise 1 (variante N) : voile rose-rouge, vaisseaux fondus, croissant marqué, éclats cuits sur les crêtes ; recalages
# successifs de la sclère sur les mesures de M1 final puis des passes de N (chair6r1_corr.json)
R1 = NOM.startswith("H_N")
CORRS = [CORR] if CORR else []
if R1:
    CORRS.append(json.loads((ICI / "controle" / "chair6_mesures.json").read_text(encoding="utf-8"))["chair6:H_M1"]["sclere"])
    _c2 = ICI / "controle" / "chair6r1_corr.json"
    if _c2.exists():
        CORRS += [v["sclere"] for v in json.loads(_c2.read_text(encoding="utf-8"))]


# Cette méthode permet de recopier la géométrie figée de G_E1 dans le dossier de la variante.
def copier():
    DOS.mkdir(parents=True, exist_ok=True)
    for f in SRC.iterdir():
        if f.suffix in (".npz", ".npy", ".json", ".png") and f.name not in ("apercu.png",):
            shutil.copy2(f, DOS / f.name)


# Cette méthode permet de cuire l'occlusion de la chair (creux.png) et l'ombre de contact sur la pierre (canal B de
# microveines.png), sur la grille fine du plan, à partir du champ de hauteur figé.
def creux():
    pl = json.loads((DOS / "plan.json").read_text(encoding="utf-8"))
    h = np.load(DOS / "hauteur.npy").astype(float)
    k2 = int(round(0.004 / pl["pas"]))
    hf = ndi.zoom(h, k2, order=1)[: pl["ny"], : pl["nx"]]
    hf = np.pad(hf, ((0, pl["ny"] - hf.shape[0]), (0, pl["nx"] - hf.shape[1])))
    g = pl["pas"]
    chair = hf > 0.0015
    # creux : la surface est sous la moyenne de son voisinage (fentes, entre deux bras soudés, fond des sillons)
    cav = np.clip((ndi.gaussian_filter(hf, 0.012 / g) - hf) / 0.006, 0, 1)
    # pied des flancs : bas par rapport au sommet local du cordon
    sommet = ndi.gaussian_filter(ndi.maximum_filter(hf, size=int(0.03 / g) | 1), 2)
    pied = np.clip(1 - hf / np.maximum(0.45 * sommet, 1e-4), 0, 1)
    c = np.clip(0.75 * cav + 0.8 * pied ** 1.5, 0, 1) * chair
    c = ndi.gaussian_filter(c, 1.0) * chair
    fib = np.asarray(Image.open(DOS / "fibres.png")).astype(float)[::-1] / 255
    c = np.clip(c + 0.35 * np.clip(0.45 - fib[..., 0], 0, 1) * chair, 0, 1)  # fond des sillons
    c = np.clip(c * min(FORCE, 1.4), 0, 1)
    # reprise 1 : éclats cuits (canal G) : petits points et traits courts sur les crêtes près de l'œil (≤ 0,6 du centre),
    # là où le vernis seul ne donne pas de reflet saturé ; tiennent aussi en jeu (texture)
    ecl = np.zeros_like(c)
    if R1:
        UF = pl["u_min"] + (np.arange(pl["nx"]) + 0.5) * g
        VF = pl["v_min"] + (np.arange(pl["ny"]) + 0.5) * g
        rr = np.hypot(*np.meshgrid(UF, VF))
        b = ndi.gaussian_filter(np.random.default_rng(6948).standard_normal(c.shape), 0.004 / g)
        pts = b > np.percentile(b, 97.5)
        ecl = (fib[..., 2] > 0.8) * pts * lisse((0.65 - rr) / 0.25) * chair
        ecl = np.clip(ndi.gaussian_filter(ecl.astype(float), 0.8) * 2.5, 0, 1)
    Image.fromarray((np.dstack([c, ecl, np.zeros_like(c)])[::-1] * 255).round().astype(np.uint8)).save(DOS / "creux.png")
    # ombre de contact sur la pierre (hors chair), qui s'éteint sur ~0,015
    d_out = ndi.distance_transform_edt(~chair) * g
    contact = np.exp(-d_out / (0.015 * FORCE)) * ~chair
    mv = np.asarray(Image.open(DOS / "microveines.png")).astype(float) / 255
    mv[..., 2] = np.clip(contact[::-1] * min(FORCE, 1.3), 0, 1)
    Image.fromarray((mv * 255).round().astype(np.uint8)).save(DOS / "microveines.png")
    return {"creux_moyen_sur_chair": round(float(c[chair].mean()), 3), "creux_p90": round(float(np.percentile(c[chair], 90)), 3)}


# Cette méthode permet de refaire la sclère du globe : vaisseaux élargis (masque dilaté et adouci, même tracé),
# multiplicateur par anneau et par quadrant (rapport image / E1 étape 5, interpolé en angle), croissant d'ombre sous la
# paupière supérieure. Coordonnées polaires du globe : rayon de texture = θ / 90° × 0,5, angle = φ (0 à droite, 90° en
# haut).
def sclere():
    src = ICI / "oeil" / "pose" / "O3N1" / "oeil_sclere.png"
    im = np.asarray(Image.open(src).convert("RGB")).astype(float) / 255
    n = im.shape[0]
    yy, xx = np.mgrid[0:n, 0:n]
    u, v = (xx + 0.5) / n - 0.5, 0.5 - (yy + 0.5) / n
    rho, phi = np.hypot(u, v), np.degrees(np.arctan2(v, u)) % 360
    th = rho / 0.5 * 90.0
    r_proj = R * np.sin(np.radians(np.clip(th, 0, 90)))
    # vaisseaux : plus sombres et plus rouges que le fond lissé ; élargis × ~1,6 et adoucis
    lum = im.mean(2)
    fond = ndi.median_filter(lum, size=15)
    vas = np.clip((fond - lum - 0.05) / 0.12, 0, 1) * (im[..., 0] > im[..., 1] * 1.2)
    large = np.clip(ndi.gaussian_filter(ndi.grey_dilation(vas, size=(3, 3)), 1.2) * 1.3, 0, 1)
    c_vas = np.array([0.42, 0.06, 0.07])
    # profil par anneaux : fraction t du limbe (0,155) au bord (ouverture, 0,31 sur les côtés, 0,34 en haut et en bas)
    bord = 0.31 + 0.033 * np.abs(np.sin(np.radians(phi)))
    t = np.clip((r_proj - 0.155) / (bord - 0.155), 0, 1.3)
    if R1:  # vaisseaux fondus dans le voile : tous effacés (fond lissé), puis seulement les troncs du pourtour, flous
        fond_rgb = np.stack([ndi.median_filter(im[..., k], size=21) for k in range(3)], -1)
        base = im * (1 - vas[..., None]) + fond_rgb * vas[..., None]
        garde = lisse((t - 0.4) / 0.35)
        tronc = ndi.grey_opening(vas, size=(2, 2)) * garde  # les branches les plus fines disparaissent
        large = np.clip(ndi.gaussian_filter(ndi.grey_dilation(tronc, size=(3, 3)), 2.2) * 1.6, 0, 1)
        out = base * (1 - 0.5 * large[..., None]) + c_vas * 0.5 * large[..., None]
    else:
        out = im * (1 - 0.55 * large[..., None]) + c_vas * 0.55 * large[..., None]
    img, e1 = RAPPORTS["image"]["sclere"], RAPPORTS["chair5:G_E1"]["sclere"]
    quad = {"droite": 0, "haut": 90, "gauche": 180, "bas": 270}
    mult = np.zeros((n, n, 3))
    poids = np.zeros((n, n, 1))
    for q, a in quad.items():
        rap = np.array([np.array(img[q][j]) / np.maximum(np.array(e1[q][j]), 1) for j in range(4)])  # 4 × 3
        rap = np.clip(rap, 0.25, 1.4)
        for co in CORRS:  # recalages : rapport image / passe précédente (cumulés)
            if q in co and all(co[q]):
                rap = rap * np.clip(np.array([np.array(img[q][j]) / np.maximum(np.array(co[q][j]), 1) for j in range(4)]), 0.7, 1.4)
        # anneaux un peu plus sombres en M2 (pourtour 25 % plus sombre)
        rap = rap * np.array([1, 1, 1 - 0.25 * (FORCE - 1) * 2, 1 - 0.25 * (FORCE - 1) * 4])[:, None]
        tc = np.array([0.125, 0.375, 0.625, 0.875])
        m_q = np.stack([np.interp(t, tc, rap[:, k]) for k in range(3)], -1)
        w = np.cos(np.radians(((phi - a + 180) % 360) - 180) / 2) ** 8  # poids angulaire lisse
        mult += m_q * w[..., None]
        poids += w[..., None]
    mult = mult / poids
    k_t = lisse((t - 0.0) / 0.15)[..., None]  # rien sur la calotte (près de l'iris)
    out = out * (1 - k_t + k_t * mult)
    # croissant d'ombre sous la paupière supérieure : sur le haut (φ 20 à 160°), du bord vers l'intérieur
    larg = 0.18 * FORCE
    if R1:  # croissant marqué, visible : plein dès t = 0,85 (sous le bord de la paupière), ~22 % du rayon, bord flou
        larg = 0.22
        cr = lisse((t - 0.66) / 0.2) * np.clip(np.sin(np.radians(phi)), 0, 1) ** 1.2
        out = out * (1 - 0.62 * cr[..., None]) + np.array([0.22, 0.07, 0.06]) * 0.62 * cr[..., None] * 0.35
    else:
        cr = lisse((t - (1 - larg)) / larg) * np.clip(np.sin(np.radians(phi)), 0, 1) ** 1.5
        out = out * (1 - 0.55 * cr[..., None]) + np.array([0.18, 0.05, 0.05]) * 0.55 * cr[..., None] * 0.4
    Image.fromarray((np.clip(out, 0, 1) * 255).round().astype(np.uint8)).save(DOS / "oeil_sclere.png")
    return {"vaisseaux_part": round(float((large > 0.3).mean()), 3), "croissant_largeur_t": larg}


if __name__ == "__main__":
    copier()
    info = {"force": FORCE, "creux": creux(), "sclere": sclere()}
    (DOS / "matiere6.json").write_text(json.dumps(info, indent=1), encoding="utf-8")
    print("CHAIR6", NOM, json.dumps(info))
