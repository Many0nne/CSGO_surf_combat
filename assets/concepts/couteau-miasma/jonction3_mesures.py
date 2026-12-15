# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Jonction (#694), étape 2 reprise 3, arrêt B : tracé complété sur l'image (arcades, côtes) et courbes de largeur et de
# relief mesurées sur notre chair J3 (axes et carte de hauteur qui font le maillage) et sur les brins, comparées à
# l'image ; contrôle de la règle « jamais de remontée le long d'un chemin depuis la paupière » (+10 % aux fourches).
#   uv run jonction3_mesures.py → controle/jonction3_trace.png, controle/jonction3_courbes.png, jonction/J3/mesures.json
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as ndi
from scipy.spatial import cKDTree

import jonction2r3a_trace as A3  # tracé de l'arrêt A (tige, bords, branches, brins de l'image)
import jonction3_axes as J3  # éléments posés (px de l'image redressée) et leur passage au plan de la chair

ICI = Path(__file__).parent
C = ICI / "controle"
D = ICI / "jonction" / "J3"
S = J3.S
try:
    F = ImageFont.truetype("arialbd.ttf", 18)
    FP = ImageFont.truetype("arial.ttf", 14)
except OSError:
    F = FP = ImageFont.load_default()

# ── 1. tracé complété sur l'image redressée (×4) et sur le recadrage ×3 ──
COUL = {"tige": (255, 120, 0), "F1": (255, 190, 0), "arcade": (255, 60, 160), "cote": (0, 220, 255),
        "branche": (255, 235, 60), "brin": (120, 200, 255)}
ELEMS = []
for nom, pts in J3.EL.items():
    ELEMS.append((nom, next(v for k, v in COUL.items() if nom.startswith(k)), [(x, y, w) for x, y, w, h in pts]))
for nom, (nd, pts) in J3.BRANCHES.items():
    x0, y0, w0 = J3.NOEUDS[nd]
    ELEMS.append((nom, COUL["branche"], [(x0, y0, w0)] + [(x, y, w) for x, y, w, h in pts]))
for nom, (typ, pts) in A3.ELEMENTS.items():
    if typ == "brin":
        ELEMS.append((nom, COUL["brin"], pts))


# Cette méthode permet de poser le tracé complet (formes pleines) sur une image via une projection et une échelle.
def calque(taille, proj, k, alpha):
    cq = Image.new("RGBA", taille, (0, 0, 0, 0))
    d = ImageDraw.Draw(cq)
    for nom, c, pts in ELEMS:
        A3.dessine(d, pts, c + (alpha,), proj, k)
    for nom, (x, y, w) in J3.NOEUDS.items():
        p = proj((x, y))
        d.ellipse([p[0] - w * k / 2, p[1] - w * k / 2, p[0] + w * k / 2, p[1] + w * k / 2], fill=COUL["tige"] + (alpha,))
    x, y, w, h = J3.F1
    p = proj((x, y))
    d.ellipse([p[0] - w * k / 2, p[1] - h * k / 2, p[0] + w * k / 2, p[1] + h * k / 2], fill=(40, 0, 70, 230))
    return cq


red = Image.open(C / "reference_redressee.png").convert("RGBA")
Z0 = (340, 230, 530, 470)
zr = red.crop(Z0).resize(((Z0[2] - Z0[0]) * 4, (Z0[3] - Z0[1]) * 4), Image.LANCZOS)
pz = lambda p: ((p[0] - Z0[0]) * 4, (p[1] - Z0[1]) * 4)  # noqa: E731
zs = zr.copy()
zs.alpha_composite(calque(zr.size, pz, 4, 140))
pleine = Image.new("RGBA", zr.size, (235, 235, 235, 255))
pleine.alpha_composite(zr.point(lambda v: v // 4 + 40))
pleine.alpha_composite(calque(zr.size, pz, 4, 255))
x3 = Image.open(A3.BRIEFS / "miasma-ref-jonction-x3.png").convert("RGBA")
p3 = lambda p: ((A3.red2raw(p)[0] - 230) * 3, (A3.red2raw(p)[1] - 20) * 3)  # noqa: E731
x3s = x3.copy()
x3s.alpha_composite(calque(x3.size, p3, 3, 140))
A3.cote([A3.titre(zr, "image redressee x4"), A3.titre(zs, "trace complet"), A3.titre(pleine, "formes pleines"),
         A3.titre(x3s, "recadrage x3 + trace")], 1100).save(C / "jonction3_trace.png")
# emprise de la nappe (arcade gauche → arcade droite) sur l'image, à mi-hauteur et au pied du manche
ag, ad = np.array(J3.EL["arcade gauche"])[:, :3], np.array(J3.EL["arcade droite"])[:, :3]
emprise = {}
for nom, y in (("mi_hauteur_Z_-0,32", 365.0), ("pied_du_manche_Z_-0,08", 332.0)):
    xg = np.interp(y, ag[::-1, 1], ag[::-1, 0]) - np.interp(y, ag[::-1, 1], ag[::-1, 2]) / 2
    xd = np.interp(y, ad[::-1, 1], ad[::-1, 0]) + np.interp(y, ad[::-1, 1], ad[::-1, 2]) / 2
    emprise[nom] = {"image": round((xd - xg) * S, 3), "nous_face": round((xd - xg) * S * J3.KX, 3)}

# ── 2. mesures sur notre chair : axes du graphe (rayon et relief qui font le maillage) le long de chaque élément ──
AX = np.load(ICI / "chair" / "J3" / "axes4.npz")
uv, r, H = AX["uv"], AX["r"], AX["H"]
hmap = np.load(ICI / "chair" / "J3" / "hauteur.npy")
G, U0, V0 = 0.004, -1.30, -3.30
axe = json.loads((D / "axes.json").read_text(encoding="utf-8"))
kd = cKDTree(uv)


# Cette méthode permet de relever, sur la carte de hauteur de la chair (celle qui fait le maillage), le relief sur l'axe
# et la largeur à mi-hauteur en travers, tous les 0,02 le long d'un élément posé (départ sur la paupière).
def le_long(pts):
    P = np.array([p[:2] for p in pts])
    s = np.r_[0, np.cumsum(np.hypot(*np.diff(P, axis=0).T))]
    t = np.linspace(0, s[-1], max(3, int(s[-1] / 0.02) + 1))
    Q = np.c_[np.interp(t, s, P[:, 0]), np.interp(t, s, P[:, 1])]
    T = np.gradient(Q, axis=0)
    T /= np.linalg.norm(T, axis=1, keepdims=True) + 1e-12
    Nn = np.c_[-T[:, 1], T[:, 0]]
    lam = np.arange(-0.09, 0.0901, 0.002)
    w, h = [], []
    for q, n in zip(Q, Nn):
        L = q[None] + lam[:, None] * n[None]
        prof = ndi.map_coordinates(hmap, [(L[:, 1] - V0) / G, (L[:, 0] - U0) / G], order=1)
        c = len(lam) // 2
        hc = prof[c - 2:c + 3].max()
        if hc < 0.0015:
            w.append(0.0)
            h.append(float(hc))
            continue
        moit = prof >= 0.5 * hc
        i0, i1 = c, c
        while i0 > 0 and moit[i0 - 1]:
            i0 -= 1
        while i1 < len(lam) - 1 and moit[i1 + 1]:
            i1 += 1
        w.append(float((i1 - i0 + 1) * 0.002))
        h.append(float(hc))
    return t, np.array(w), np.array(h), np.array(h), np.zeros(len(t))


mes = {"emprise_nappe": emprise, "elements": {}}
chemins = {"tige": 0.0, "F1 bord gauche": None, "F1 bord droit": None, "arcade gauche": 0.0, "arcade droite": 0.0}
courbes = {}
for nom, pts in axe["elements"].items():
    t, w, h, hm, d = le_long(pts)
    courbes[nom] = (t, w, h, hm)
    # remontée : rapport au plus petit déjà rencontré depuis le départ (hors premier 0,04, encore dans la paupière)
    k0 = int(np.searchsorted(t, 0.04))
    wm, hm_ = np.minimum.accumulate(np.maximum(w[k0:], 1e-6)), np.minimum.accumulate(np.maximum(h[k0:], 1e-6))
    remonte_w = float(np.max(w[k0:] / wm) - 1) if len(w) > k0 else 0.0
    remonte_h = float(np.max(h[k0:] / hm_) - 1) if len(h) > k0 else 0.0
    mes["elements"][nom] = {"largeur_depart_fin": [round(float(w[0]), 3), round(float(w[-1]), 3)],
                            "relief_depart_fin": [round(float(h[0]), 4), round(float(h[-1]), 4)],
                            "relief_carte_max": round(float(hm.max()), 4), "remontee_max_largeur": round(remonte_w, 3),
                            "remontee_max_relief": round(remonte_h, 3), "ecart_axe_max": round(float(d.max()), 4)}
for nom, b in axe["branches"].items():
    nd = axe["noeuds"][b["depuis"]]
    t, w, h, hm, d = le_long([nd] + b["pts"])
    courbes[nom] = (t, w, h, hm)
    mes["elements"][nom] = {"largeur_depart_fin": [round(float(w[0]), 3), round(float(w[-1]), 3)],
                            "relief_depart_fin": [round(float(h[0]), 4), round(float(h[-1]), 4)],
                            "remontee_max_largeur": round(float(np.max(w / np.minimum.accumulate(np.maximum(w, 1e-6))) - 1), 3)}
# brins (second objet) : largeur et relief de construction (axe enfoncé de r − h)
BR = json.loads((D / "brins.json").read_text(encoding="utf-8"))
Vb, Rb, Hb = np.array(BR["V"]), np.array(BR["R"]), np.array(BR["H"])
deb = sorted(set(range(len(Vb))) - {b for a, b in BR["E"]})
fins = deb[1:] + [len(Vb)]
for (nom, inf), a, b in zip(BR["info"].items(), deb, fins):
    P = Vb[a:b]
    t = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]
    courbes[nom] = (t, 2 * Rb[a:b], Hb[a:b], Hb[a:b])
    mes["elements"][nom] = {"largeur_depart_fin": [round(float(2 * Rb[a]), 3), round(float(2 * Rb[b - 1]), 3)],
                            "relief_depart_fin": [round(float(Hb[a]), 4), round(float(Hb[b - 1]), 4)],
                            "pointe_Z": inf["pointe_Z"], "tour_deg": inf["tour_deg"]}
# raccords : largeur de l'élément au nœud N et départ des brins
mes["noeud_N_largeur"] = round(float(axe["noeuds"]["N"][2]), 3)
mes["pointe_paupiere_notre"] = {"Z": round(0.55 - 1.365, 3), "largeur": 0.11, "relief": 0.024}
(D / "mesures.json").write_text(json.dumps(mes, indent=1, ensure_ascii=False), encoding="utf-8")

# ── 3. courbes : nous (traits pleins) et image (pointillés), le long des chemins depuis la paupière ──
W_, H_ = 1200, 760
g = Image.new("RGB", (W_, H_), (250, 250, 250))
d = ImageDraw.Draw(g)
ox, oy, kx, kw, kh = 80, 380, 1050 / 1.4, 320 / 0.14, 330 / 0.04
X = lambda t: ox + t * kx  # noqa: E731
YW = lambda w: oy - w * kw  # noqa: E731
YH = lambda h: H_ - 40 - h * kh  # noqa: E731
d.text((20, 8), "Largeur (haut) et relief (bas) le long des chemins depuis la paupiere (stud) - nous : traits, image : pointilles",
       fill=(0, 0, 0), font=F)
for v in np.arange(0, 0.141, 0.02):
    d.line([X(0), YW(v), X(1.4), YW(v)], fill=(220, 220, 220))
    d.text((20, YW(v) - 8), f"{v:.2f}", fill=(80, 80, 80), font=FP)
for v in np.arange(0, 0.041, 0.01):
    d.line([X(0), YH(v), X(1.4), YH(v)], fill=(220, 220, 220))
    d.text((20, YH(v) - 8), f"{v:.2f}", fill=(80, 80, 80), font=FP)
for t in np.arange(0, 1.41, 0.1):
    d.text((X(t) - 10, oy + 6), f"{t:.1f}", fill=(80, 80, 80), font=FP)
CC = {"tige": (230, 100, 0), "F1": (220, 160, 0), "arcade": (220, 40, 140), "cote": (0, 170, 220), "griffe": (160, 140, 0),
      "empattement": (160, 140, 0), "lien": (120, 120, 120), "B": (60, 120, 230)}


# Cette méthode permet de tracer une courbe (largeur et relief) décalée de t0 le long du chemin.
def trace(nom, t0):
    t, w, h, hm = courbes[nom]
    c = next(v for k, v in CC.items() if nom.startswith(k))
    d.line([(X(t0 + a), YW(b)) for a, b in zip(t, w)], fill=c, width=3)
    d.line([(X(t0 + a), YH(b)) for a, b in zip(t, h)], fill=c, width=3)
    return t0 + t[-1]


fin_tige = trace("tige", 0.0)
for k in ("F1 bord gauche", "F1 bord droit"):
    fin_f1 = trace(k, fin_tige)
for k in ("arcade gauche", "arcade droite"):
    fin_arc = trace(k, 0.0)
for k in [k for k in courbes if k.startswith("cote")]:
    trace(k, 0.0)
for k in ("griffe haute", "griffe basse", "empattement"):
    trace(k, fin_arc)
for k in [k for k in courbes if k.startswith("B")]:
    trace(k, fin_f1)
# image : tige et bords (relevé de l'arrêt A), × K_W × KX, distances × KV
img = json.loads((C / "jonction2r3a_largeurs.json").read_text(encoding="utf-8"))
tt = [p["distance"] * J3.KV for p in img["tige"]]
ww = [p["largeur"] * J3.K_W * J3.KX for p in img["tige"]]
for a, b in zip(zip(tt[:-1], ww[:-1]), zip(tt[1:], ww[1:])):
    d.line([(X(a[0]), YW(a[1])), (X(b[0]), YW(b[1]))], fill=(230, 100, 0), width=1)
    d.ellipse([X(a[0]) - 3, YW(a[1]) - 3, X(a[0]) + 3, YW(a[1]) + 3], outline=(230, 100, 0))
d.text((X(0.02), YW(0.135)), "tige (image : cercles)", fill=(230, 100, 0), font=FP)
d.text((X(0.9), YW(0.135)), "arcades (rose), cotes (bleu clair), F1 (jaune), griffes (olive), brins (bleu)", fill=(60, 60, 60),
       font=FP)
g.save(C / "jonction3_courbes.png")
print(json.dumps(mes, ensure_ascii=False)[:3000])
