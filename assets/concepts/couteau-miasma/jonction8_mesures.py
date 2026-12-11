# /// script
# dependencies = ["numpy", "scipy"]
# ///
# Jonction (#694), étape 2 reprise 8 : mesures de J8A et J8B.
# - Tube (A) ou veines (B) : largeur et relief au départ (juste hors du bourrelet), à mi-chemin et à l'intersection,
#   mesurés en travers de l'axe sur la carte de hauteur de la chair ; comparés au bourrelet de la paupière à sa pointe
#   haute (G_E1, coupe à u = 0) et à un bras latéral de G_E1 à sa naissance (axes de G_E1, d_pau 0,03 à 0,08).
# - Branches entre l'œil et l'intersection (aucune attendue), fourches et pointes après l'intersection (lame + bandage).
# - Bandage : hauteur atteinte, marge sous PriseBasse, dépassement hors du bandage.
#   uv run jonction8_mesures.py   → jonction/J8_mesures.json
import json
from pathlib import Path

import numpy as np
from scipy import ndimage as ndi

ICI = Path(__file__).parent
G, U0, V0 = 0.004, -1.30, -3.30
PB = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["empties"]["PriseBasse"]["loc"][2]


# Cette méthode permet de mesurer, sur une carte de hauteur, la largeur continue (h > 0,003) et le relief maximal en
# travers d'un axe au point p, direction t.
def coupe(H, p, t):
    n = np.array([-t[1], t[0]])
    o = np.arange(-0.15, 0.15, G / 2)
    q = p[None] + o[:, None] * n[None]
    h = ndi.map_coordinates(H, [(q[:, 1] - V0) / G, (q[:, 0] - U0) / G], order=1)
    c = len(o) // 2
    g_, d_ = c, c
    while g_ > 0 and h[g_ - 1] > 0.003:
        g_ -= 1
    while d_ < len(o) - 1 and h[d_ + 1] > 0.003:
        d_ += 1
    return round(float((d_ - g_ + 1) * G / 2), 3), round(float(h[g_:d_ + 1].max()), 4)


m = {}
HE = np.load(ICI / "chair" / "G_E1" / "hauteur.npy")
col = HE[:, int(round((0 - U0) / G))]
vs = V0 + np.arange(len(col)) * G
Z = np.load(ICI / "chair" / "G_E1" / "zones.npy")[:, int(round((0 - U0) / G))]
pau = (Z == 2) & (vs > 0.3) & (vs < 0.7)
m["bourrelet_pointe_haute_G_E1"] = {"largeur_radiale": round(float(np.ptp(vs[pau]) + G), 3),
                                     "relief_max": round(float(col[pau].max()), 4),
                                     "relief_flanc_exterieur_v_0_48": round(float(np.interp(0.48, vs, col)), 4)}
AE = np.load(ICI / "chair" / "G_E1" / "axes4.npz")
nais = (AE["dp"] > 0.03) & (AE["dp"] < 0.08) & (2 * AE["r"] > 0.02)
m["bras_lateral_G_E1_naissance"] = {"largeur_mediane": round(float(np.median(2 * AE["r"][nais])), 3),
                                     "relief_median": round(float(np.median(AE["H"][nais])), 4)}
for V in ("A", "B"):
    D = ICI / "jonction" / (V if V.startswith("J") else f"J8{V}")
    if not (D / "axes.json").exists() or not (ICI / "chair" / (V if V.startswith("J") else f"J8{V}") / "hauteur.npy").exists():
        continue
    J = json.loads((D / "axes.json").read_text(encoding="utf-8"))
    H = np.load(ICI / "chair" / (V if V.startswith("J") else f"J8{V}") / "hauteur.npy")
    mv = {}
    for nom, pts in J["elements"].items():
        p = np.array([q[:2] for q in pts])
        s = np.r_[0, np.cumsum(np.hypot(*np.diff(p, axis=0).T))]
        res = {}
        for lab, sv in (("depart (v 0,62, hors du bourrelet)", None), ("mi_chemin", 0.5 * s[-1]),
                        ("intersection (0,03 avant)", s[-1] - 0.03)):
            if sv is None:
                sv = float(np.interp(0.62, p[:, 1], s))
            k = int(np.searchsorted(s, sv))
            k = min(max(k, 1), len(p) - 2)
            t = p[k + 1] - p[k - 1]
            t /= np.linalg.norm(t)
            res[lab] = dict(zip(("largeur", "relief"), coupe(H, p[k], t)))
        mv[nom] = res
    # branches : celles qui partent d'un nœud placé avant l'intersection (aucune attendue)
    # branche partie d'un point du tube / d'une veine autre que son bout (à moins de 0,02 de l'axe, à plus de 0,05 du bout)
    av = []
    for b in J["branches"].values():
        nd_ = np.array(J["noeuds"][b["depuis"]][:2])
        for e in J["elements"].values():
            p = np.array([q[:2] for q in e])
            if np.hypot(*(p - nd_).T).min() < 0.02 and np.hypot(*(p[-1] - nd_)) > 0.05:
                av.append(b)
    A_ = json.loads((D / "manche_arbre.json").read_text(encoding="utf-8"))["info"]
    VM = json.loads((D / "veines_manche.json").read_text(encoding="utf-8")) if (D / "veines_manche.json").exists() else {}
    mv["branches_avant_intersection"] = len(av)
    mv["apres_intersection"] = {"lame_fourches": A_["lame"]["fourches"], "lame_pointes": A_["lame"]["pointes"],
                                "bandage_fourches": A_["bande"]["fourches"], "bandage_pointes": A_["bande"]["pointes"],
                                "total_fourches": A_["lame"]["fourches"] + A_["bande"]["fourches"]
                                + (2 if V == "A" else 0),
                                "total_pointes": A_["lame"]["pointes"] + A_["bande"]["pointes"]}
    if VM:
        mv["bandage"] = {"z_max": VM["z_max"], "marge_sous_PriseBasse": round(PB - VM["z_max"], 3),
                         "depassement_max_hors_bandage": VM["depassement_max_hors_bandage"],
                         "relief_max": VM["relief_max"], "tour_s": VM["tour_s_min_max"], "perimetre": VM["perimetre"],
                         "recalage_couleur": VM["recalage_couleur"], "triangles": VM["triangles"]}
    m[(V if V.startswith("J") else f"J8{V}")] = mv
(ICI / "jonction" / "J8_mesures.json").write_text(json.dumps(m, indent=1, ensure_ascii=False), encoding="utf-8")
print(json.dumps(m, ensure_ascii=False))
