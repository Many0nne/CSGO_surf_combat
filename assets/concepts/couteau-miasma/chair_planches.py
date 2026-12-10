# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Chair, étape 1 (#694) : planches de contrôle du bourrelet contre l'image, et mesures de couleur aux mêmes zones.
#   uv run chair_planches.py gp <prefixe> <nom>...   → controle/<sortie> : REF | noms, de face ; 2e ligne en rasant
#   uv run chair_planches.py couleurs <prefixe> <nom>  → RVB médians image / rendu (gouttière, lèvre, pli, cordons)
# Les gros plans de face sont rendus par matiere_blender.py (étape « oeil ») : caméra perspective, focale F, à D studs du
# centre du globe, image carrée de N px. Largeur couverte : D × 36 / F studs (capteur de 36 mm).
import json
import os
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
OUT = ICI / "controle"
E = os.environ.get
FOCALE, DIST = float(E("CHAIR_IT_FOCALE", "300")), float(E("CHAIR_IT_DIST", "20"))
LARGEUR = DIST * 36 / FOCALE  # studs couverts par le gros plan de face
try:
    POLICE = ImageFont.truetype("arialbd.ttf", 18)
except OSError:
    POLICE = ImageFont.load_default()


# Cette méthode permet de recadrer l'image redressée sur le globe, à la même échelle que le gros plan de face.
def ref_face(n):
    rel = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))
    s = json.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]["s"]
    cx, cy = rel["centre"]
    d = LARGEUR / 2 / s
    return Image.open(OUT / "reference_redressee.png").convert("RGB").crop((cx - d, cy - d, cx + d, cy + d)).resize((n, n), Image.LANCZOS)


# Cette méthode permet d'écrire un titre lisible en haut à gauche d'une vignette.
def titre(im, t):
    ImageDraw.Draw(im).text((6, 4), t, fill=(255, 235, 0), font=POLICE, stroke_width=2, stroke_fill=(0, 0, 0))
    return im


# Cette méthode permet de composer la planche de gros plans : REF puis chaque variante, de face, puis en rasant.
def gros_plans(prefixe, noms, sortie):
    lignes = []
    for vue in ("face", "rasant"):
        cases = []
        for nom in noms:
            f = OUT / f"{prefixe}_{nom}_{vue}_centre.png"
            im = Image.open(f).convert("RGBA")
            fond = Image.new("RGBA", im.size, (12, 12, 14, 255))
            cases.append(titre(Image.alpha_composite(fond, im).convert("RGB"), f"{nom}, {vue}"))
        n = cases[0].width
        ref = titre(ref_face(n), "image (face)") if vue == "face" else titre(Image.new("RGB", (n, n), (12, 12, 14)), "image : pas de vue rasante")
        lignes.append([ref] + cases)
    # troisième ligne : image | première variante, de face, en niveaux de gris au même étirement de contraste
    n = lignes[0][0].width
    if E("CHAIR_GRIS_TOUS") == "1":  # étape 4 : toutes les variantes en gris
        gs = gris_meme_contraste(lignes[0])
        lignes.append([titre(gs[0], "image, gris")] + [titre(g_, f"{nom}, gris") for g_, nom in zip(gs[1:], noms)])
    else:
        g_ref, g_var = gris_meme_contraste([lignes[0][0], lignes[0][1]])
        vide = [Image.new("RGB", (n, n), (12, 12, 14)) for _ in lignes[0][2:]]
        lignes.append([titre(g_ref, "image, gris"), titre(g_var, f"{noms[0]}, gris"), *vide])
    pl = Image.new("RGB", (len(lignes[0]) * (n + 6) - 6, len(lignes) * (n + 6) - 6), (0, 0, 0))
    for j, l in enumerate(lignes):
        for i, c in enumerate(l):
            pl.paste(c, (i * (n + 6), j * (n + 6)))
    pl.save(OUT / sortie)
    print(OUT / sortie, pl.size)


# Cette méthode permet de mesurer les RVB médians du rendu de face aux zones du bourrelet (zones.npy) et de l'image aux
# zones du relevé (chair0_releve.json, rvb) ; gouttière limitée au haut et au bas, là où elle se voit sur l'image.
def couleurs(prefixe, nom):
    dos = ICI / "chair" / nom
    z = np.load(dos / "zones.npy")
    g = json.loads((dos / "bourrelet.json").read_text(encoding="utf-8"))["grille"]
    im = np.asarray(Image.open(OUT / f"{prefixe}_{nom}_face_centre.png").convert("RGB")).astype(float)
    n = im.shape[0]
    yy, xx = np.mgrid[0:n, 0:n]
    u = (xx + 0.5 - n / 2) / n * LARGEUR
    v = -(yy + 0.5 - n / 2) / n * LARGEUR
    i = np.clip(np.round((u - g["u0"]) / g["pas"]).astype(int), 0, g["nx"] - 1)
    j = np.clip(np.round((v - g["v0"]) / g["pas"]).astype(int), 0, g["ny"] - 1)
    zz = z[j, i]
    ref = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))["cotes"]["rvb"]
    res = {}
    for code, cle, cle_ref in ((1, "gouttiere", "gouttiere"), (2, "levre", "levre"), (3, "pli", "pli"), (4, "cordons", "cordons_0,55-0,8")):
        m = zz == code
        if code == 1:
            m &= np.abs(v) > 0.30
        res[cle] = {"image": ref[cle_ref], "rendu": [int(x) for x in np.median(im[m], axis=0)] if m.any() else None, "px": int(m.sum())}
    print(json.dumps(res, ensure_ascii=False))
    return res


# Cette méthode permet de tracer les coupes de profil à l'échelle vraie : à v = 0 (côté droit, la lèvre contre le flanc du
# globe) et à u = 0 (haut : gouttière, pointe de l'amande, tige), pour plusieurs bourrelets, avec le globe, la face, la
# lame et la limite balayée par le bord de la cornée au débattement retenu de chaque variante.
def profil(noms, sortie):
    R = 0.37
    K = 1100  # px par stud
    coul = [(255, 170, 60), (90, 200, 255), (255, 90, 200), (140, 255, 120), (255, 255, 255)]
    panneaux = []
    for cle, axe, (a0, a1), t in (("coupe_u", "u", (0.22, 0.95), "coupe horizontale à v = 0 (côté droit)"),
                                   ("coupe_v", "v", (0.25, 1.00), "coupe verticale à u = 0 (haut)")):
        W, Hp = int((a1 - a0) * K) + 80, int(0.42 * K)
        im = Image.new("RGB", (W, Hp), (16, 16, 18))
        d = ImageDraw.Draw(im)
        X = lambda x: 40 + (x - a0) * K
        Y = lambda h: Hp - 40 - (h + 0.06) * K
        d.rectangle([X(a0), Y(0), X(a1), Y(-0.06)], fill=(70, 70, 74))  # pierre (face à h = 0)
        d.line([X(a0), Y(0), X(a1), Y(0)], fill=(150, 150, 150), width=1)
        th = np.linspace(0, np.pi / 2, 200)  # globe : demi-sphère posée sur la face
        d.line([(X(R * np.sin(x)), Y(R * np.cos(x))) for x in th if R * np.sin(x) >= a0], fill=(235, 225, 215), width=2)
        for k, nom in enumerate(noms):
            dj = json.loads((ICI / "chair" / nom / "bourrelet.json").read_text(encoding="utf-8"))
            pj = ICI / "chair" / nom / "pose.json"
            x = np.array(dj[cle][axe])
            h = np.array(dj[cle]["h"])
            m = (x >= a0) & (x <= a1)
            d.line([(X(a), Y(b)) for a, b in zip(x[m], h[m])], fill=coul[k], width=3)
            if pj.exists():  # limite balayée par le bord de la cornée (42° + débattement retenu), sur la sphère de 1,003 R
                deb = json.loads(pj.read_text(encoding="utf-8"))["debattement_retenu"]
                b = np.radians(min(42 + deb, 92))
                r = 1.003 * R
                d.line([(X(0.6 * r * np.sin(b)), Y(0.6 * r * np.cos(b))), (X(1.12 * r * np.sin(b)), Y(1.12 * r * np.cos(b)))], fill=coul[k], width=1)
            d.text((W - 330, 10 + 24 * k), f"{nom} : lèvre {dj['h_levre']:.3f}" + (f", cornée {deb:g}°" if pj.exists() else ""), fill=coul[k], font=POLICE)
        for g in np.arange(np.ceil(a0 * 10) / 10, a1 + 1e-6, 0.1):  # graduations tous les 0,1 stud
            d.line([X(g), Y(-0.06), X(g), Y(-0.07)], fill=(200, 200, 200))
            d.text((X(g) - 14, Y(-0.072)), f"{g:.1f}", fill=(200, 200, 200), font=POLICE)
        for g in (0.05, 0.10, 0.15):
            d.line([X(a0), Y(g), X(a0) + 8, Y(g)], fill=(200, 200, 200))
            d.text((X(a0) + 10, Y(g) - 10), f"h {g:.2f}", fill=(200, 200, 200), font=POLICE)
        d.text((10, 10), t + " ; échelle vraie, studs", fill=(255, 235, 0), font=POLICE)
        panneaux.append(im)
    W = max(p.width for p in panneaux)
    pl = Image.new("RGB", (W, sum(p.height for p in panneaux) + 6), (0, 0, 0))
    y = 0
    for p_ in panneaux:
        pl.paste(p_, (0, y))
        y += p_.height + 6
    pl.save(OUT / sortie)
    print(OUT / sortie, pl.size)


# Cette méthode permet d'assembler les 6 poses de la pupille (centre, haut, bas, gauche, droite, diagonale) au débattement
# retenu de chaque variante, une ligne par variante, avec la marge calculée par chair_pose.py sous la ligne.
def poses(noms, sortie):
    lignes = []
    for nom in noms:
        pj = json.loads((ICI / "chair" / nom / "pose.json").read_text(encoding="utf-8"))
        d = pj["debattement_retenu"]
        cases = []
        for p_, t in (("centre", "centre"), ("haut", f"haut {d:g}°"), ("bas", f"bas {d:g}°"), ("gauche", f"gauche {d:g}°"),
                      ("droite", f"droite {d:g}°"), ("diag", f"haut-droite {d:g}°")):
            im = Image.open(OUT / f"{E('CHAIR_PREF', 'chair1')}p_{nom}_face_{p_}.png").convert("RGBA")
            fond = Image.new("RGBA", im.size, (12, 12, 14, 255))
            cases.append(titre(Image.alpha_composite(fond, im).convert("RGB"), f"{nom}, {t}"))
        n = cases[0].width
        ligne = Image.new("RGB", (6 * (n + 6) - 6, n + 34), (0, 0, 0))
        for i, c in enumerate(cases):
            ligne.paste(c, (i * (n + 6), 0))
        m = pj["marge_studs_a_la_pose_extreme"]
        mini = min(m.values(), key=lambda x: x["studs"])
        mind = min(m.values(), key=lambda x: x["degres"])
        ImageDraw.Draw(ligne).text((8, n + 6), f"{nom} : débattement retenu {d:g}° ; aucun contact (BVH, 8 directions) ; marge mini "
                                   f"{mini['studs']:.4f} stud, {mind['degres']:g}° avant contact avec la chair", fill=(255, 255, 255), font=POLICE)
        lignes.append(ligne)
    pl = Image.new("RGB", (lignes[0].width, sum(l.height for l in lignes) + 6 * (len(lignes) - 1)), (0, 0, 0))
    y = 0
    for l in lignes:
        pl.paste(l, (0, y))
        y += l.height + 6
    pl.save(OUT / sortie)
    print(OUT / sortie, pl.size)


# Cette méthode permet de résumer une liste de pixels RVB : médiane, 75e et 90e centiles (ordonnés par clarté) et
# saturation médiane et au 90e centile (TSV, en %).
def centiles(px):
    lum = px.mean(1)
    o = np.argsort(lum)
    q = lambda f: [int(x) for x in px[o[int(f * (len(o) - 1))]]]
    mx, mn = px.max(1), px.min(1)
    sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1), 0) * 100
    return {"p50": q(0.5), "p75": q(0.75), "p90": q(0.9), "sat50": int(np.median(sat)), "sat90": int(np.percentile(sat, 90))}


# Cette méthode permet de mesurer la couleur de la chair par anneaux, selon la distance au bord extérieur de la lèvre :
# sur l'image (contour relevé r_out, masque de chair) et sur le rendu de face (d_levre.npy du bourrelet), aux mêmes rayons.
def anneaux(prefixe, nom, bandes=((0.04, 0.08), (0.12, 0.16), (0.20, 0.24), (0.30, 0.40))):
    rel = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))
    s = json.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]["s"]
    cg = rel["centre"]
    im = np.asarray(Image.open(OUT / "reference_redressee.png").convert("RGB")).astype(float)
    m = np.load(OUT / "chair0_masque.npy")
    H, W = m.shape
    yy, xx = np.mgrid[0:H, 0:W]
    r = np.hypot(xx - cg[0], yy - cg[1]) * s
    th = np.arctan2(-(yy - cg[1]), xx - cg[0]) % (2 * np.pi)
    N = len(rel["angles_deg"])
    ro = np.array([v if v is not None else np.nan for v in rel["r_out"]]) * s
    d_i = r - ro[(th / (2 * np.pi) * N).astype(int) % N]
    dos = ICI / "chair" / nom
    dl = np.load(dos / "d_levre.npy")
    g = json.loads((dos / "bourrelet.json").read_text(encoding="utf-8"))["grille"]
    rd = np.asarray(Image.open(OUT / f"{prefixe}_{nom}_face_centre.png").convert("RGB")).astype(float)
    n = rd.shape[0]
    y2, x2 = np.mgrid[0:n, 0:n]
    u = (x2 + 0.5 - n / 2) / n * LARGEUR
    v = -(y2 + 0.5 - n / 2) / n * LARGEUR
    d_r = dl[np.clip(np.round((v - g["v0"]) / g["pas"]).astype(int), 0, g["ny"] - 1), np.clip(np.round((u - g["u0"]) / g["pas"]).astype(int), 0, g["nx"] - 1)]
    res = []
    for a_, b_ in bandes:
        zi = m & (d_i >= a_) & (d_i < b_) & (np.abs(-(yy - cg[1]) * s) < 0.75)
        zr = (d_r >= a_) & (d_r < b_) & (np.abs(v) < 0.75)
        res.append({"bande": [a_, b_], "image": centiles(im[zi]), "rendu": centiles(rd[zr]) if zr.any() else None})
    print(json.dumps(res, ensure_ascii=False))
    return res


# Cette méthode permet de mettre l'image et le rendu en niveaux de gris avec le même étirement de contraste (centiles 2
# et 98 de chaque image ramenés à 0 et 255), pour juger les masses sans la couleur.
def gris_meme_contraste(ims):
    out = []
    for im in ims:
        a_ = np.asarray(im.convert("L")).astype(float)
        lo, hi = np.percentile(a_, 2), np.percentile(a_, 98)
        out.append(Image.fromarray(np.clip((a_ - lo) / max(hi - lo, 1) * 255, 0, 255).astype(np.uint8)).convert("RGB"))
    return out


# Cette méthode permet de mesurer la densité de la couronne, sur l'image (masque de chair) et sur le bourrelet (champ de
# hauteur, chair > 0,003) : part de chair par anneau autour du bord extérieur de la lèvre, et nombre de cordons coupés
# par une courbe à 0,15 et à 0,30 de ce bord (segments de chair distincts le long de la courbe).
def densite(nom, bandes=((0.04, 0.08), (0.12, 0.16), (0.20, 0.24)), cercles=(0.15, 0.30)):
    from scipy import ndimage as ndi
    rel = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))
    s = json.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]["s"]
    cg = rel["centre"]
    m = np.load(OUT / "chair0_masque.npy")
    H, W = m.shape
    yy, xx = np.mgrid[0:H, 0:W]
    r = np.hypot(xx - cg[0], yy - cg[1]) * s
    th = np.arctan2(-(yy - cg[1]), xx - cg[0]) % (2 * np.pi)
    N = len(rel["angles_deg"])
    ro = np.array([v if v is not None else np.nan for v in rel["r_out"]]) * s
    d_i = r - ro[(th / (2 * np.pi) * N).astype(int) % N]
    zone_i = np.abs(-(yy - cg[1]) * s) < 0.75  # hors des pointes et des tiges
    dos = ICI / "chair" / nom
    dl = np.load(dos / "d_levre.npy")  # distance au bord de la lèvre où il y a de la chair, -1 ailleurs
    hh = np.load(dos / "hauteur.npy")
    g = json.loads((dos / "bourrelet.json").read_text(encoding="utf-8"))["grille"]
    vv = g["v0"] + np.arange(g["ny"])[:, None] * g["pas"] + 0 * np.arange(g["nx"])[None, :]
    # distance au bord de la lèvre partout (pas seulement sur la chair) : recalculée depuis l'empreinte de la lèvre
    lev = ndi.binary_fill_holes((dl >= 0) & (dl < 0.003))  # lèvre et intérieur de l'amande
    d_r = ndi.distance_transform_edt(~lev) * g["pas"]
    zone_r = np.abs(vv) < 0.75
    chair_r = hh > 0.003
    res = {"couverture": [], "coupes": []}
    for a_, b_ in bandes:
        zi = zone_i & (d_i >= a_) & (d_i < b_)
        zr = zone_r & (d_r >= a_) & (d_r < b_)
        res["couverture"].append({"bande": [a_, b_], "image": round(float(m[zi].mean()), 2), "rendu": round(float(chair_r[zr].mean()), 2)})
    for c in cercles:
        ri = zone_i & (np.abs(d_i - c) < 0.5 * s)
        rr = zone_r & (np.abs(d_r - c) < 0.5 * g["pas"])
        # segments d'au moins 0,015 stud le long de la courbe (les miettes du masque ne comptent pas)
        li, ni = ndi.label(m & ri, structure=np.ones((3, 3)))
        ni = int((np.bincount(li.ravel())[1:] >= 0.015 / s).sum()) if ni else 0
        lr, nr = ndi.label(chair_r & rr, structure=np.ones((3, 3)))
        nr = int((np.bincount(lr.ravel())[1:] >= 0.015 / g["pas"]).sum()) if nr else 0
        res["coupes"].append({"distance": c, "image": int(ni), "rendu": int(nr)})
    print(json.dumps(res, ensure_ascii=False))
    return res


# Cette méthode permet de poser les cordons tracés à la main sur l'image agrandie, à côté de l'image nue, pour vérifier
# qu'ils suivent bien les cordons de l'image (numéro au départ, boucles en vert, fourches tracées en jaune).
def trace(nom_traces, sortie, cadre=(280, 320, 600, 740), k=3):
    x0, y0, x1, y1 = cadre
    tr = json.loads((ICI / "chair" / nom_traces).read_text(encoding="utf-8"))["cordons"]
    nue = Image.open(OUT / "reference_redressee.png").convert("RGB").crop(cadre)
    nue = nue.resize((nue.width * k, nue.height * k), Image.LANCZOS)
    avec = nue.copy()
    d = ImageDraw.Draw(avec, "RGBA")
    bouts = {tuple(c["pts"][-1]) for c in tr}
    for i, c in enumerate(tr):
        pts = [((x - x0) * k, (y - y0) * k) for x, y in c["pts"]]
        coul = (80, 255, 120, 230) if c.get("boucle") else ((255, 230, 0, 230) if tuple(c["pts"][0]) in bouts else (255, 60, 255, 230))
        d.line(pts, fill=coul, width={"g": 5, "m": 3, "f": 2}[c["calibre"]], joint="curve")
        d.text(pts[0], str(i), fill=(255, 255, 255), font=POLICE, stroke_width=2, stroke_fill=(0, 0, 0))
    titre(nue, "image x3")
    titre(avec, f"{len(tr)} cordons traces (vert : boucles, jaune : brins de fourche)")
    pl = Image.new("RGB", (nue.width * 2 + 8, nue.height), (0, 0, 0))
    pl.paste(nue, (0, 0))
    pl.paste(avec, (nue.width + 8, 0))
    pl.save(OUT / sortie)
    print(OUT / sortie, pl.size)


# Cette méthode permet de mesurer l'écart entre le bord intérieur de la lèvre du modèle (amande redressée, symétrique)
# et celui relevé sur l'image (r_in, côtés gauche et droit), et de poser le contour du modèle sur l'image redressée.
def contour(nom, sortie, k=4):
    rel = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))
    s = json.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]["s"]
    cg = rel["centre"]
    c = np.array(json.loads((ICI / "chair" / nom / "bourrelet.json").read_text(encoding="utf-8"))["contour_int"])
    ang = np.radians(rel["angles_deg"])
    ri = np.array([v if v is not None else np.nan for v in rel["r_in"]]) * s
    ui, vi = ri * np.cos(ang), ri * np.sin(ang)
    ok = np.isfinite(ui)
    res = {}
    # écart : pour chaque point relevé, distance au contour du modèle (moitié droite et son miroir), en studs
    cm = np.r_[c, c * [-1, 1]]
    d = np.array([np.min(np.hypot(cm[:, 0] - a, cm[:, 1] - b)) for a, b in zip(ui[ok], vi[ok])])
    res["ecart_brut_max"], res["ecart_brut_median"] = round(float(d.max()), 3), round(float(np.median(d)), 3)
    # écart au contour moyen (gauche et droite en miroir, recentré) : c'est la cible de l'amande redressée
    dx = float(np.nanmean(ui[ok & (np.abs(vi) < 0.1) & (ui > 0)])) + float(np.nanmean(ui[ok & (np.abs(vi) < 0.1) & (ui < 0)]))
    um = np.abs(ui - dx / 2)
    d2 = np.array([np.min(np.hypot(c[:, 0] - a, c[:, 1] - b)) for a, b in zip(um[ok], vi[ok])])
    res["decalage_horizontal_image"] = round(dx / 2, 3)
    res["ecart_moyen_max"], res["ecart_moyen_median"] = round(float(d2.max()), 3), round(float(np.median(d2)), 3)
    print(json.dumps(res, ensure_ascii=False))
    x0, y0, x1, y1 = int(cg[0] - 0.75 / s), int(cg[1] - 0.75 / s), int(cg[0] + 0.75 / s), int(cg[1] + 0.75 / s)
    im = Image.open(OUT / "reference_redressee.png").convert("RGB").crop((x0, y0, x1, y1))
    im = im.resize((im.width * k, im.height * k), Image.LANCZOS)
    dr = ImageDraw.Draw(im)
    P = lambda u, v: ((cg[0] + (u + dx / 2) / s - x0) * k, (cg[1] - v / s - y0) * k)
    for sg in (1, -1):
        dr.line([P(sg * u, v) for u, v in c], fill=(0, 255, 255), width=2)
    dr.point([P(a, b) for a, b in zip(ui[ok], vi[ok])], fill=(255, 255, 0))
    titre(im, f"contour du modele (cyan) / releve (jaune) ; ecart max {res['ecart_moyen_max']} (moyen), {res['ecart_brut_max']} (brut)")
    im.save(OUT / sortie)
    return res, im


# Cette méthode permet de comparer les textures candidates : ligne 1, gros plan de face (image puis T1…Tn) ; ligne 2,
# recadrage de l'œil dans l'arme au 3/4 ramené à 124 px par stud (échelle de jeu), à côté du même recadrage de l'image.
def textures(nom, lettres, sortie, n=360):
    import json as _j
    rp = _j.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]
    l1 = [titre(ref_face(n), "image")]
    for t in lettres:
        im = Image.open(OUT / f"chair1r3t_{nom}{t}_face_centre.png").convert("RGBA")
        fond = Image.new("RGBA", im.size, (12, 12, 14, 255))
        l1.append(titre(Image.alpha_composite(fond, im).convert("RGB").resize((n, n), Image.LANCZOS), t))
    # 3/4 : on recale chaque rendu sur l'image (même code que oeil_planches3.recale), puis on recadre l'œil
    import importlib.util
    spec = importlib.util.spec_from_file_location("op3", ICI / "oeil_planches3.py")
    op3 = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(op3)
    ic = rp["iris_c"]
    demi = int(0.75 / rp["s"])
    bx = (round(ic[0]) - demi, round(ic[1]) - demi, round(ic[0]) + demi, round(ic[1]) + demi)
    k = 124 * rp["s"]  # px de l'image redressée → px à 124 par stud
    taille = int(2 * demi * k)
    ref = Image.open(OUT / "reference_redressee.png").convert("RGB").crop(bx).resize((taille, taille), Image.LANCZOS)
    l2 = [titre(ref.resize((n, n), Image.NEAREST), "image, 124 px/stud")]
    for t in lettres:
        arme = op3.recale(OUT / f"chair1r3t_{nom}{t}_34.png").crop(bx).resize((taille, taille), Image.LANCZOS)
        l2.append(titre(arme.resize((n, n), Image.NEAREST), f"{t} au 3/4, 124 px/stud"))
    pl = Image.new("RGB", (len(l1) * (n + 6) - 6, 2 * n + 6), (0, 0, 0))
    for j, l in enumerate((l1, l2)):
        for i, c in enumerate(l):
            pl.paste(c, (i * (n + 6), j * (n + 6)))
    pl.save(OUT / sortie)
    print(OUT / sortie, pl.size, "3/4 :", taille, "px pour 1,5 stud")


# Cette méthode permet de mesurer les couleurs de l'étape 1B : paupière (image : du bord rouge intérieur jusqu'au
# bordeaux franc mesuré, chair1b_mesure.json ; rendu : zone 2) et membrane (image : sclère → bord de la paupière ;
# rendu : zone 1), médiane, 75e et 90e centiles et saturation.
def zones_1b(prefixe, nom):
    rel = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))
    s = json.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]["s"]
    mz = json.loads((OUT / "chair1b_mesure.json").read_text(encoding="utf-8"))
    cg = rel["centre"]
    im = np.asarray(Image.open(OUT / "reference_redressee.png").convert("RGB")).astype(float)
    H, W = im.shape[:2]
    yy, xx = np.mgrid[0:H, 0:W]
    r = np.hypot(xx - cg[0], yy - cg[1]) * s
    th = np.arctan2(-(yy - cg[1]), xx - cg[0]) % (2 * np.pi)
    N = len(rel["angles_deg"])
    k = (th / (2 * np.pi) * N).astype(int) % N
    f = lambda key: np.array([v if v is not None else np.nan for v in rel[key]]) * s
    ri, rs_ = f("r_in"), f("r_scl")
    wb = np.array(mz["W_bordeaux"])
    pau_i = (r >= ri[k]) & (r < ri[k] + np.where(wb > 0, wb, 0)[k])
    mem_i = (r >= rs_[k] + 0.006) & (r < ri[k])
    dos = ICI / "chair" / nom
    z = np.load(dos / "zones.npy")
    g = json.loads((dos / "bourrelet.json").read_text(encoding="utf-8"))["grille"]
    rd = np.asarray(Image.open(OUT / f"{prefixe}_{nom}_face_centre.png").convert("RGB")).astype(float)
    n = rd.shape[0]
    y2, x2 = np.mgrid[0:n, 0:n]
    u = (x2 + 0.5 - n / 2) / n * LARGEUR
    v = -(y2 + 0.5 - n / 2) / n * LARGEUR
    zz = z[np.clip(np.round((v - g["v0"]) / g["pas"]).astype(int), 0, g["ny"] - 1), np.clip(np.round((u - g["u0"]) / g["pas"]).astype(int), 0, g["nx"] - 1)]
    res = {"paupiere": {"image": centiles(im[pau_i]), "rendu": centiles(rd[zz == 2])},
           "membrane": {"image": centiles(im[mem_i]), "rendu": centiles(rd[zz == 1])}}
    print(json.dumps(res, ensure_ascii=False))
    return res


# Cette méthode permet de comparer les textures de la paupière (étape 1B) : ligne 1, gros plan de face (2,4 studs) ;
# ligne 2, zoom ×3 (0,8 stud, focale 900) ; image puis candidates lettrées.
def textures_1b(nom, lettres, sortie, n=380):
    rel = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))
    s = json.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]["s"]
    cx, cy = rel["centre"]
    ref = Image.open(OUT / "reference_redressee.png").convert("RGB")
    lignes = []
    pt, pz = E("CHAIR_PREF_T", "chair1bt"), E("CHAIR_PREF_Z", "chair1bz")
    for pref, larg, t_ in ((pt, LARGEUR, "face"), (pz, DIST * 36 / 900, "zoom x3")):
        d = larg / 2 / s
        cases = [titre(ref.crop((cx - d, cy - d, cx + d, cy + d)).resize((n, n), Image.LANCZOS), f"image, {t_}")]
        for t in lettres:
            im = Image.open(OUT / f"{pref}_{nom}{t}_face_centre.png").convert("RGBA")
            fond = Image.new("RGBA", im.size, (12, 12, 14, 255))
            cases.append(titre(Image.alpha_composite(fond, im).convert("RGB").resize((n, n), Image.LANCZOS), f"{t}, {t_}"))
        lignes.append(cases)
    pl = Image.new("RGB", (len(lignes[0]) * (n + 6) - 6, 2 * n + 6), (0, 0, 0))
    for j, l in enumerate(lignes):
        for i, c in enumerate(l):
            pl.paste(c, (i * (n + 6), j * (n + 6)))
    pl.save(OUT / sortie)
    print(OUT / sortie, pl.size)


# Cette méthode permet de tracer la coupe de profil avant / après l'étape 1B, à l'échelle vraie : à v = 0 (côté droit)
# et à u = 0 (haut) ; globe avant (centre sur la face) et après (enfoncé), chair de la reprise 4 et paupière 1B.
def profil_1b(avant, apres, sortie):
    R = 0.37
    K = 1300
    ja = json.loads((ICI / "chair" / avant / "bourrelet.json").read_text(encoding="utf-8"))
    jb = json.loads((ICI / "chair" / apres / "bourrelet.json").read_text(encoding="utf-8"))
    dep = jb["enfonce"]
    panneaux = []
    for cle, axe, (a0, a1), t in (("coupe_u", "u", (0.0, 0.70), "coupe horizontale à v = 0 (côté droit)"),
                                   ("coupe_v", "v", (0.0, 0.85), "coupe verticale à u = 0 (haut)")):
        W, Hp = int((a1 - a0) * K) + 80, int(0.50 * K)
        im = Image.new("RGB", (W, Hp), (16, 16, 18))
        d = ImageDraw.Draw(im)
        X = lambda x: 40 + (x - a0) * K
        Y = lambda h: Hp - 50 - (h + 0.04) * K
        d.rectangle([X(a0), Y(0), X(a1), Y(-0.04)], fill=(70, 70, 74))
        th = np.linspace(0, np.pi / 2, 300)
        for c0, coul, lab in ((-ja.get("enfonce", 0.0), (120, 120, 120), avant), (-dep, (235, 225, 215), apres)):
            pts = [(X(R * np.sin(x)), Y(c0 + R * np.cos(x))) for x in th if c0 + R * np.cos(x) >= 0]
            d.line(pts, fill=coul, width=2 if c0 else 1)
        for jj, coul, lab in ((ja, (255, 120, 60), avant), (jb, (90, 220, 255), apres)):
            x = np.array(jj[cle][axe])
            h = np.array(jj[cle]["h"])
            m = (x >= a0) & (x <= a1) & (h > 0.001)
            seg = []
            for a_, b_, k_ in zip(x, h, m):
                if k_:
                    seg.append((X(a_), Y(b_)))
                elif seg:
                    d.line(seg, fill=coul, width=3)
                    seg = []
            if seg:
                d.line(seg, fill=coul, width=3)
        for g in np.arange(0, a1 + 1e-6, 0.1):
            d.line([X(g), Y(-0.04), X(g), Y(-0.05)], fill=(200, 200, 200))
            d.text((X(g) - 12, Y(-0.052)), f"{g:.1f}", fill=(200, 200, 200), font=POLICE)
        for g in (0.1, 0.2, 0.3):
            d.line([X(a0), Y(g), X(a0) + 8, Y(g)], fill=(200, 200, 200))
            d.text((X(a0) + 10, Y(g) - 10), f"h {g:.1f}", fill=(200, 200, 200), font=POLICE)
        d.text((10, 8), t + " ; échelle vraie, studs", fill=(255, 235, 0), font=POLICE)
        dep_a = ja.get("enfonce", 0.0)
        d.text((10, 32), f"gris : globe {avant} (sommet {R - dep_a:.3f}) ; blanc : globe {apres} (sommet {R - dep:.3f})", fill=(230, 230, 230), font=POLICE)
        d.text((10, 56), f"orange : chair {avant} (crête {ja.get('h_crete_max', ja.get('h_max', 0)):.3f}) ; bleu : chair {apres} (crête {jb['h_crete_max']:.3f})", fill=(230, 230, 230), font=POLICE)
        panneaux.append(im)
    W = max(p.width for p in panneaux)
    pl = Image.new("RGB", (W, sum(p.height for p in panneaux) + 6), (0, 0, 0))
    y = 0
    for p_ in panneaux:
        pl.paste(p_, (0, y))
        y += p_.height + 6
    pl.save(OUT / sortie)
    print(OUT / sortie, pl.size)


# Cette méthode permet de comparer les deux pistes de l'étape 2 sur le quadrant bas-droit : image (recadrage), piste R
# (outil de racines BlenderKit, mode par défaut, rendu Workbench de face) et piste S (splines du plan, rendu Cycles de
# face, chair2q_), au même cadrage (4 × 4 studs centrés 0,55 à droite et 1,0 sous l'œil).
def pistes(rendu_r, sortie, n=520):
    rel = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))
    s = json.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]["s"]
    cx, cy = rel["centre"]
    larg = 20 * 36 / 180  # 4 studs : focale 180 à 20 studs
    d = larg / 2 / s
    ux, vz = 0.55, -1.0
    ref = Image.open(OUT / "reference_redressee.png").convert("RGB").crop((cx + ux / s - d, cy - vz / s - d, cx + ux / s + d, cy - vz / s + d))
    cases = [titre(ref.resize((n, n), Image.LANCZOS), "image")]
    r_ = Image.open(rendu_r).convert("RGB").resize((n, n), Image.LANCZOS)
    cases.append(titre(r_, "R : outil de racines (aleatoire)"))
    im = Image.open(OUT / "chair2q_V_face_centre.png").convert("RGBA")
    fond = Image.new("RGBA", im.size, (12, 12, 14, 255))
    cases.append(titre(Image.alpha_composite(fond, im).convert("RGB").resize((n, n), Image.LANCZOS), "S : splines du plan"))
    pl = Image.new("RGB", (3 * (n + 6) - 6, n), (0, 0, 0))
    for i, c in enumerate(cases):
        pl.paste(c, (i * (n + 6), 0))
    pl.save(OUT / sortie)
    print(OUT / sortie, pl.size)


# Cette méthode permet de mettre l'arme entière de face (rendu chair2ens_) à côté du plan transposé de l'étape 0.
def face_plan(sortie, h=1100):
    im = Image.open(OUT / "chair2ens_V_face_centre.png").convert("RGBA")
    fond = Image.new("RGBA", im.size, (12, 12, 14, 255))
    a_ = Image.alpha_composite(fond, im).convert("RGB")
    b_ = Image.open(OUT / "chair0_plan.png").convert("RGB")
    b_ = b_.crop((b_.width // 2 + 6, 0, b_.width, b_.height))  # panneau du plan seul
    a_ = a_.resize((int(a_.width * h / a_.height), h), Image.LANCZOS)
    b_ = b_.resize((int(b_.width * h / b_.height), h), Image.LANCZOS)
    pl = Image.new("RGB", (a_.width + b_.width + 8, h), (0, 0, 0))
    pl.paste(titre(a_, "rendu de face (etape 2)"), (0, 0))
    pl.paste(titre(b_, "plan transpose (etape 0)"), (a_.width + 8, 0))
    pl.save(OUT / sortie)
    print(OUT / sortie, pl.size)


# Cette méthode permet de mesurer la couleur des veines par distance au bord de la paupière : sur l'image (masque de
# chair, distance au bord extérieur relevé r_out) et sur le rendu d'ensemble de face (chair2…ens_, carte dist_veines),
# par bandes ; renvoie médiane, 90e centile et saturation.
def veines_rvb(prefixe, nom, larg, decal=(0.1, -0.5), bandes=((0.05, 0.15), (0.2, 0.4), (0.5, 1.0), (1.2, 2.2))):
    rel = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))
    s = json.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]["s"]
    cg = rel["centre"]
    im = np.asarray(Image.open(OUT / "reference_redressee.png").convert("RGB")).astype(float)
    m = np.load(OUT / "chair0_masque.npy")
    H, W = m.shape
    yy, xx = np.mgrid[0:H, 0:W]
    r = np.hypot(xx - cg[0], yy - cg[1]) * s
    th = np.arctan2(-(yy - cg[1]), xx - cg[0]) % (2 * np.pi)
    N = len(rel["angles_deg"])
    ro = np.array([v if v is not None else np.nan for v in rel["r_out"]]) * s
    d_i = r - ro[(th / (2 * np.pi) * N).astype(int) % N]
    dos = ICI / "chair" / nom
    dv = np.load(dos / "dist_veines.npy")
    g = json.loads((dos / "bourrelet.json").read_text(encoding="utf-8"))["grille"]
    rd = np.asarray(Image.open(OUT / f"{prefixe}_{nom}_face_centre.png").convert("RGB")).astype(float)
    n = rd.shape[0]
    y2, x2 = np.mgrid[0:n, 0:n]
    u = (x2 + 0.5 - n / 2) / n * larg + decal[0]
    v = -(y2 + 0.5 - n / 2) / n * larg + decal[1]
    j = np.clip(np.round((v - g["v0"]) / g["pas"]).astype(int), 0, g["ny"] - 1)
    i = np.clip(np.round((u - g["u0"]) / g["pas"]).astype(int), 0, g["nx"] - 1)
    d_r = dv[j, i]
    res = []
    for a_, b_ in bandes:
        zi = m & (d_i >= a_) & (d_i < b_)
        zr = (d_r >= a_) & (d_r < b_)
        res.append({"bande": [a_, b_], "image": centiles(im[zi]) if zi.any() else None, "rendu": centiles(rd[zr]) if zr.sum() > 20 else None})
    print(json.dumps(res, ensure_ascii=False))
    return res


# Cette méthode permet de mettre l'arme entière de face (rendu d'ensemble) à côté de l'image redressée au même cadrage
# (même centre et même largeur en studs).
def face_image(rendu, sortie, larg, decal=(0.1, -0.5), h=1100):
    rel = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))
    s = json.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]["s"]
    cx, cy = rel["centre"]
    d = larg / 2 / s
    x0, y0 = cx + decal[0] / s, cy - decal[1] / s
    ref = Image.open(OUT / "reference_redressee.png").convert("RGB")
    fond = Image.new("RGB", (int(2 * d), int(2 * d)), (12, 12, 14))
    fond.paste(ref, (int(d - x0), int(d - y0)))
    im = Image.open(OUT / rendu).convert("RGBA")
    f2 = Image.new("RGBA", im.size, (12, 12, 14, 255))
    a_ = Image.alpha_composite(f2, im).convert("RGB").resize((h, h), Image.LANCZOS)
    b_ = fond.resize((h, h), Image.LANCZOS)
    pl = Image.new("RGB", (2 * h + 8, h), (0, 0, 0))
    pl.paste(titre(b_, "image redressee"), (0, 0))
    pl.paste(titre(a_, "rendu de face"), (h + 8, 0))
    pl.save(OUT / sortie)
    print(OUT / sortie, pl.size)


if __name__ == "__main__":
    if sys.argv[1] == "gp":
        gros_plans(sys.argv[2], sys.argv[3:], E("CHAIR_SORTIE", f"{sys.argv[2]}_planche.png"))
    elif sys.argv[1] == "veinesrvb":
        veines_rvb(sys.argv[2], sys.argv[3], float(sys.argv[4]))
    elif sys.argv[1] == "faceimage":
        face_image(sys.argv[2], sys.argv[3], float(sys.argv[4]))
    elif sys.argv[1] == "pistes":
        pistes(sys.argv[2], E("CHAIR_SORTIE", "chair2_pistes.png"))
    elif sys.argv[1] == "faceplan":
        face_plan(E("CHAIR_SORTIE", "chair2_face.png"))
    elif sys.argv[1] == "profil1b":
        profil_1b(sys.argv[2], sys.argv[3], E("CHAIR_SORTIE", "chair1b_profil.png"))
    elif sys.argv[1] == "textures1b":
        textures_1b(sys.argv[2], sys.argv[3:], E("CHAIR_SORTIE", "chair1b_textures.png"))
    elif sys.argv[1] == "zones1b":
        zones_1b(sys.argv[2], sys.argv[3])
    elif sys.argv[1] == "textures":
        textures(sys.argv[2], sys.argv[3:], E("CHAIR_SORTIE", "chair1r3_textures.png"))
    elif sys.argv[1] == "contour":
        contour(sys.argv[2], E("CHAIR_SORTIE", "chair1r3_contour.png"))
    elif sys.argv[1] == "trace":
        trace(sys.argv[2], E("CHAIR_SORTIE", "chair1r2_trace.png"))
    elif sys.argv[1] == "densite":
        densite(sys.argv[2])
    elif sys.argv[1] == "anneaux":
        anneaux(sys.argv[2], sys.argv[3])
    elif sys.argv[1] == "poses":
        poses(sys.argv[2:], E("CHAIR_SORTIE", "chair1_poses.png"))
    elif sys.argv[1] == "profil":
        profil(sys.argv[2:], E("CHAIR_SORTIE", "chair1_profil.png"))
    elif sys.argv[1] == "couleurs":
        couleurs(sys.argv[2], sys.argv[3])
