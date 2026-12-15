#!/usr/bin/env bash
# Cette méthode permet de faire une passe d'étalonnage de l'œil posé sur la lame (#694, étape 2 reprise 1) : texture,
# œil posé, gros plan de face court (œil = 0,82 du cadre), mesure par anneaux ; avec « maj », les gains sont mis à jour.
# bash oeil_iteration.sh <variante ex. R1> [maj]   (variables : OEIL_EMISSION_IRIS, OEIL_IT_RES, OEIL_IT_ECH)
set -e
cd "$(dirname "$0")"
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
V="$1"
export PYTHONIOENCODING=utf-8
uv run -q oeil_compose.py "$V" > /dev/null
uv run -q oeil_compose.py polaire "$V" | grep -E "SCLERE" || true
"$B" -b --factory-startup --disable-autoexec --python "$R/oeil_pose.py" -- "$R" "$V" 2>&1 | grep -E "^(TRIANGLES|DEBATTEMENT)|Error|Traceback"
# focale : cadre de 0,74 / 0,82 stud à 12 studs (capteur 36 mm) → 479 mm
MIASMA_OEIL="$R/oeil/pose/$V/oeil_$V.blend" MIASMA_OEIL_NOM="${V}it" MIASMA_OEIL_VUES=face MIASMA_OEIL_FOCALE=479 \
  MIASMA_OEIL_RES="${OEIL_IT_RES:-400}" MIASMA_OEIL_ECH="${OEIL_IT_ECH:-48}" \
  "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|Error|Traceback"
OEIL_R_ENGLOBANT=1.0 uv run -q oeil_compose.py calibre "controle/oeil2_${V}it_face_centre.png" ${2:+$V} | grep -v "^GAINS" || true
