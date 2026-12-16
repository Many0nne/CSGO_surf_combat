# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy"]
# ///
"""Calcule les poses d'un fichier de spécifications (Python, liste SPECS) puis les rend et les mesure dans Blender.

Usage (racine du worktree) : uv run assets/concepts/couteau-miasma/anim/run_poses.py <specs.py> <dossier_sortie> [filtre]
"""

import importlib.util
import json
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pose_lib as pl  # noqa: E402

BLENDER = r"C:\Program Files\Blender Foundation\Blender 5.2\blender.exe"
HERE = os.path.dirname(os.path.abspath(__file__))
BLEND = os.path.join(HERE, "..", "roblox", "export", "miasma_export.blend")


# Cette méthode permet de charger la liste SPECS d'un fichier de spécifications lorsqu'on lance une série de poses.
def load_specs(path):
    spec = importlib.util.spec_from_file_location("specs", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod.SPECS


# Cette méthode permet de calculer, rendre et mesurer toutes les poses d'un fichier lorsqu'on itère sur un cadrage.
def main():
    specs_path, out = sys.argv[1], sys.argv[2]
    filt = sys.argv[3] if len(sys.argv) > 3 else None
    os.makedirs(out, exist_ok=True)
    poses = []
    for name, spec in load_specs(specs_path):
        if filt and filt not in name:
            continue
        poses.append(pl.to_json(name, spec, pl.build_pose(spec)))
    pj = os.path.join(out, "poses.json")
    json.dump(poses, open(pj, "w", encoding="utf-8"), indent=1)
    r = subprocess.run(
        [BLENDER, "-b", "--factory-startup", BLEND, "--python", os.path.join(HERE, "blender_poses.py"), "--", pj, out],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if r.returncode != 0 or "Traceback" in r.stdout + r.stderr:
        print(r.stdout[-3000:], r.stderr[-3000:])
        sys.exit(1)
    mes = json.load(open(os.path.join(out, "mesures.json"), encoding="utf-8"))
    for p in poses:
        m, c = mes[p["name"]], p["checks"]
        aw = {k: (round(v, 3) if v else None) for k, v in c["arm_width"].items()}
        print(
            f"{p['name']:<14} couv {m['couverture']:.3f} (arme {m['arme']:.3f} bras {m['bras']:.3f}) "
            f"haut {m['moitie_haute']:.3f} retic {m['reticule']:.2f} centre {m['centre_40']:.2f} "
            f"oeil {m['oeil_px']}px {[round(x, 2) for x in m.get('oeil_uv', [])]} face {c['eye_facing']:.2f} "
            f"pupille {c['pupil_asked_deg']:.0f} bras {aw} "
            f"epaules {[round(a['shoulder_shift'], 2) for a in p['arms'].values()]} {c['defects']}"
        )


main()
