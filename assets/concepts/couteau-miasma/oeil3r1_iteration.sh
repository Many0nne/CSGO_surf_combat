#!/usr/bin/env bash
# Cette méthode permet de faire une passe d'étalonnage de la nappe rouge (œil étape 3 reprise 1, #694) : textures,
# œil posé, gros plan de face court (œil = 0,82 du cadre), profil radial contre la référence, zone sclère de
# l'étalonnage ; avec « maj », les nœuds de la nappe (oeil/assemblages/R1/nappe.json) sont mis à jour.
# bash oeil3r1_iteration.sh <O3N1|O3N2|O3N3> [maj]
set -e
cd "$(dirname "$0")"
V="$1"
export PYTHONIOENCODING=utf-8
bash oeil3_iteration.sh "$V" | grep -E "RENDU|DEBATTEMENT|FACE|Error|Traceback" || true
uv run -q oeil3r1_profil.py "controle/oeil2_${V}it_face_centre.png" | grep -v PROFIL
OEIL_R_ENGLOBANT=1.0 uv run -q oeil_compose.py calibre "controle/oeil2_${V}it_face_centre.png" | grep -E "^sclere" || true
if [ "$2" = "maj" ]; then
  uv run -q oeil3r1_profil.py maj "controle/oeil2_${V}it_face_centre.png"
fi
