# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "matplotlib"]
# ///
"""Courbes de la taille simulée A5 (#694) : vitesses angulaires du buste, des bras et de la lame, vitesse des mains,
décélération maximale comparée à A4 bis. Usage : uv run courbes_a5.py <sortie.png> [mesures_a4bis.json]"""

import json
import math
import sys

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402

import specs_a5 as sp  # noqa: E402


# Cette méthode permet de tracer les courbes et d'écrire les chiffres clés lorsqu'on relit la simulation.
def main(out, a4=None):
    t = np.array([e["t"] for e in sp.ETATS])
    fig, ax = plt.subplots(2, 1, figsize=(10, 7), sharex=True)
    for k, lab in (("w_buste", "buste"), ("w_bras", "bras"), ("w_lame", "lame")):
        ax[0].plot(t, [e[k] for e in sp.ETATS], label=lab)
    ax[0].axvline(0.6, color="k", ls=":", label="verrou 0,6 s")
    ax[0].set_ylabel("vitesse angulaire (rad/s)")
    ax[0].legend()
    H = np.array([f["H"] for f in sp.FRAMES])
    v = np.r_[0, np.linalg.norm(np.diff(H, axis=0), axis=1) * sp.FPS]
    acc = np.r_[0, np.diff(v) * sp.FPS]
    ax[1].plot(t, v, label="mains A5 (studs/s)")
    res = {"pic_mains": round(float(v.max()), 1), "decel_max_mains_A5": round(float(-acc[6:32].min()), 1)}
    if a4:
        rows = json.load(open(a4, encoding="utf-8"))
        rows = rows[0]["tranche"] if isinstance(rows, list) and "tranche" in rows[0] else rows
        va = np.array([r["v_mains"] for r in rows if "v_mains" in r])
        ta = np.arange(1, len(va) + 1) / sp.FPS
        ax[1].plot(ta, va, ls="--", label="mains A4 bis")
        res["decel_max_mains_A4bis"] = round(float(-(np.diff(va) * sp.FPS).min()), 1)
    ax[1].set_xlabel("temps (s)")
    ax[1].legend()
    fig.tight_layout()
    fig.savefig(out, dpi=110)
    print(json.dumps(res, ensure_ascii=False))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None)
