# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Chair, étape 4 (#694) : micro-veines sans géométrie au-delà du bout de chaque bras. Depuis chaque bout (bouts.json,
# chair4.py), un tracé de 0,15 à 0,5 stud suit les creux de la pierre : à chaque pas, la direction (± 40° autour de la
# précédente) qui descend le plus dans la carte de relief de rock_face_03 posée sur la lame (chair/relief_face.png,
# chair4_relief.py), sans virage brusque ni retour, sans repasser sur la chair. Largeur 0,010 → 0,004, opacité qui
# s'éteint vers le bout ; une fourche fine sur un tracé sur deux. Face de l'œil seulement.
#   uv run chair4_microveines.py <nom>   → chair/<nom>/microveines.png (R = couleur, G = relief), microveines.json
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

ICI = Path(__file__).parent
NOM = sys.argv[1] if len(sys.argv) > 1 else "F_A"
DOS = ICI / "chair" / NOM
import os  # noqa: E402

PAS = 0.004  # pas du tracé (studs)
C5 = os.environ.get("CHAIR_5", "0") == "1"
W0, W1 = (0.012, 0.005) if C5 else (0.010, 0.004)  # largeur au départ et au bout (5 : lisible à ×3)
LISSE_TRACE = 3.0 if C5 else 0.0  # lissage du tracé (en pas)
L_MIN, L_MAX = 0.15, 0.5
lisse = lambda x: np.clip(x, 0, 1) ** 2 * (3 - 2 * np.clip(x, 0, 1))


# Cette méthode permet de lire la carte de relief posée (grille du plan, ligne 0 = v minimal) : relief centré réduit
# localement (négatif = creux), face de l'œil, lame présente.
def relief(pl):
    im = np.asarray(Image.open(os.environ.get("CHAIR_RELIEF", str(ICI / "chair" / "relief_face.png")))).astype(float)
    im = im[::-1] / (65535.0 if im.max() > 255 else 255.0)
    d = im[..., 0]
    face = (im[..., 1] > 0.5) & (im[..., 3] > 0.5 if im.shape[2] > 3 else True)
    g = pl["pas"]
    d = ndi.gaussian_filter(d, 0.003 / g)
    loc = ndi.gaussian_filter(d, 0.04 / g)
    sd = np.sqrt(ndi.gaussian_filter((d - loc) ** 2, 0.04 / g)) + 1e-4
    return (d - loc) / sd, face


# Cette méthode permet de tracer une micro-veine depuis p dans la direction a (radians), sur une longueur L : renvoie
# la liste des points (studs).
def tracer(p, a, L, rel, libre, pl, rng):
    g = pl["pas"]
    smp = lambda q: ndi.map_coordinates(rel, [[(q[1] - pl["v_min"]) / g - 0.5], [(q[0] - pl["u_min"]) / g - 0.5]], order=1, mode="nearest")[0]

    # Cette méthode permet de dire si un point est sur la pierre libre (pixel le plus proche, hors grille = non).
    def ok(q):
        j, i = int(round((q[1] - pl["v_min"]) / g - 0.5)), int(round((q[0] - pl["u_min"]) / g - 0.5))
        return 0 <= j < libre.shape[0] and 0 <= i < libre.shape[1] and bool(libre[j, i])
    pts, a0 = [np.array(p, float)], a
    s = 0.0
    while s < L:
        best, cout_min = None, 1e9
        for da in np.radians(np.linspace(-40, 40, 9)):
            b = a + da
            dvec = np.array([math.cos(b), math.sin(b)])
            q1, q2 = pts[-1] + dvec * 2 * PAS, pts[-1] + dvec * 4 * PAS
            if not ok(q1):
                continue
            c = 0.6 * smp(q1) + 0.4 * smp(q2) + 0.9 * abs(da) / math.radians(40) + 0.8 * abs(math.remainder(b - a0, 2 * math.pi)) / math.pi
            c += rng.normal(0, 0.15)
            if c < cout_min:
                best, cout_min = b, c
        if best is None:
            break
        a = a + 0.5 * math.remainder(best - a, 2 * math.pi)
        q = pts[-1] + np.array([math.cos(a), math.sin(a)]) * PAS
        if not ok(q):
            break
        pts.append(q)
        s += PAS
    return np.array(pts)


# Cette méthode permet de poser une polyligne sur la grille : disques de largeur décroissante (W0 → W1), opacité qui
# s'éteint vers le bout ; renvoie la couverture et l'opacité (maximum des disques).
def poser(pts, mask, op_, pl, w0=W0, w1=W1, o0=0.95, o1=0.35):
    g = pl["pas"]
    n = len(pts)
    NY, NX = mask.shape
    for k, (u, v) in enumerate(pts):
        f = k / max(n - 1, 1)
        w = w1 + (w0 - w1) * (1 - f) ** 1.2
        o = o1 + (o0 - o1) * (1 - f) ** 0.8
        r = w / 2
        kk = int(math.ceil((r + 2 * g) / g))
        i, j = int((u - pl["u_min"]) / g), int((v - pl["v_min"]) / g)
        ja, jb, ia, ib = max(j - kk, 0), min(j + kk + 1, NY), max(i - kk, 0), min(i + kk + 1, NX)
        if ja >= jb or ia >= ib:
            continue
        yy, xx = np.mgrid[ja:jb, ia:ib]
        d = np.hypot(pl["u_min"] + (xx + 0.5) * g - u, pl["v_min"] + (yy + 0.5) * g - v)
        c = np.clip(1 - (d - r) / (0.8 * g), 0, 1) * np.clip(r / (0.6 * g), 0.35, 1)  # anticrénelé ; plus pâle si < 1 px
        mask[ja:jb, ia:ib] = np.maximum(mask[ja:jb, ia:ib], c)
        op_[ja:jb, ia:ib] = np.maximum(op_[ja:jb, ia:ib], c * o)


def main():
    pl = json.loads((DOS / "plan.json").read_text(encoding="utf-8"))
    rel, face = relief(pl)
    bouts = json.loads((DOS / "bouts.json").read_text(encoding="utf-8"))
    fins = np.load(DOS / "bouts_fins.npy").astype(bool)
    h = np.load(DOS / "hauteur.npy")  # grille grossière (pas 0,004)
    k2 = int(round(0.004 / pl["pas"]))
    chair = ndi.zoom((h > 0.0015).astype(float), k2, order=0)[: face.shape[0], : face.shape[1]] > 0.5
    chair = np.pad(chair, ((0, face.shape[0] - chair.shape[0]), (0, face.shape[1] - chair.shape[1])))
    libre = face & ~ndi.binary_dilation(chair & ~fins, iterations=3)
    rng = np.random.default_rng(694)
    mask, op_ = np.zeros(face.shape), np.zeros(face.shape)
    stats = []
    for b in bouts:
        L = rng.uniform(L_MIN, L_MAX)
        p, d = np.array(b["uv"]), np.array(b["dir"])
        a = math.atan2(d[1], d[0])
        # point de départ : le bout lui-même (au bord de la chair, que le tracé quitte tout de suite)
        libre_b = libre.copy()
        g = pl["pas"]
        jj, ii = np.ogrid[: face.shape[0], : face.shape[1]]
        libre_b |= face & ((pl["u_min"] + (ii + 0.5) * g - p[0]) ** 2 + (pl["v_min"] + (jj + 0.5) * g - p[1]) ** 2 < 0.016 ** 2)
        pts = tracer(p, a, L, rel, libre_b, pl, rng)
        for da in (25, -25, 50, -50):  # tracé bloqué trop tôt (autre bras, bord de la lame) : autre départ, on garde le plus long
            if (len(pts) - 1) * PAS >= L_MIN:
                break
            q = tracer(p, a + math.radians(da), L, rel, libre_b, pl, rng)
            pts = q if len(q) > len(pts) else pts
        if len(pts) < 5:
            stats.append({"bout": b["uv"], "longueur": 0.0})
            continue
        if LISSE_TRACE:  # étape 5 : courbes de veine, pas des zigzags de fissure ; départ raccordé dans le bout du bras
            ps = np.c_[ndi.gaussian_filter1d(pts[:, 0], LISSE_TRACE, mode="nearest"), ndi.gaussian_filter1d(pts[:, 1], LISSE_TRACE, mode="nearest")]
            ps[0] = pts[0]
            amont = np.array([p - d * t for t in np.arange(0.02, 0, -PAS)])
            pts = np.r_[amont, ps]
        poser(pts, mask, op_, pl)
        long_ = float(np.sum(np.hypot(*np.diff(pts, axis=0).T)))
        st = {"bout": [round(x, 3) for x in b["uv"]], "longueur": round(long_, 3), "fourche": None}
        if rng.random() < 0.5 and len(pts) > 25:  # fourche fine vers le milieu du tracé
            k = int(len(pts) * rng.uniform(0.3, 0.55))
            dd = pts[k + 1] - pts[k]
            a2 = math.atan2(dd[1], dd[0]) + rng.choice([-1, 1]) * math.radians(rng.uniform(25, 40))
            p2 = tracer(pts[k], a2, (L - k * PAS) * rng.uniform(0.4, 0.7), rel, libre, pl, rng)
            if len(p2) > 5:
                f0 = k / len(pts)
                poser(p2, mask, op_, pl, w0=W1 + (W0 - W1) * (1 - f0) ** 1.2 * 0.75, o0=0.8, o1=0.3)
                st["fourche"] = round(float(np.sum(np.hypot(*np.diff(p2, axis=0).T))), 3)
        stats.append(st)
    # relais sous les bouts fins des cordons : si la décimation mange la pointe, la lame la peint
    mask = np.maximum(mask, fins * 0.9)
    op_ = np.maximum(op_, fins * 0.9)
    mask, op_ = mask * face, op_ * face
    img = np.dstack([op_, mask, np.zeros_like(mask)])
    Image.fromarray((np.clip(img[::-1], 0, 1) * 255).round().astype(np.uint8)).save(DOS / "microveines.png")
    L_ = [s["longueur"] for s in stats if s["longueur"] > 0]
    res = {"traces": len(L_), "bouts": len(bouts), "longueur_min_med_max": [round(min(L_), 3), round(float(np.median(L_)), 3), round(max(L_), 3)] if L_ else None,
           "fourches": sum(1 for s in stats if s.get("fourche")), "largeur": [W1, W0], "details": stats}
    (DOS / "microveines.json").write_text(json.dumps(res, indent=1, ensure_ascii=False), encoding="utf-8")
    print("MICRO", NOM, json.dumps({k: v for k, v in res.items() if k != "details"}, ensure_ascii=False))


if __name__ == "__main__":
    main()
