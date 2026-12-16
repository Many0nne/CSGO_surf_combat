# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Tenue R2 validée de MIASMA (#694) figée dans un fichier, pour que l'Inspect I1 (`specs_i1.py`) s'y raccorde sans
recalculer l'attaque A10 à chaque fois (≈ 80 s) : centre du manche, orientation, épaules de la tenue (correction de
`specs_a10.epaules_continues` appliquée à l'image de repos seule, comme `specs_h3`).

Usage (dossier anim) : uv run repos_r2.py . inspect_i1/repos_r2.json
"""

import copy
import json
import os
import sys

ANIM = os.path.abspath(sys.argv[1])
SORTIE = os.path.abspath(sys.argv[2])
sys.path.insert(0, ANIM)
os.chdir(ANIM)
import specs_a10 as a10  # noqa: E402

fr0 = a10.FRAMES[0]
ep = a10.epaules_continues([copy.deepcopy(fr0) for _ in range(3)])[0]["epaules"]
last = a10.FRAMES[-1]
json.dump({"H": fr0["H"], "R": fr0["R"], "epaules": ep, "epaules_f0": fr0["epaules"], "epaules_last": last["epaules"],
           "H_last": last["H"], "R_last": last["R"], "vue0": fr0["vue"]}, open(SORTIE, "w"), indent=1)
print(json.dumps(ep))
