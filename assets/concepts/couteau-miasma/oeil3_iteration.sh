#!/usr/bin/env bash
# Cette méthode permet de faire une passe courte de l'œil étape 3 (#694) : sclère polaire de la force demandée, œil posé
# (X = OEIL_X, sinon OeilCentre de miasma_forme.blend), gros plans courts sur la lame (vues MIASMA_OEIL_VUES).
# bash oeil3_iteration.sh <O3C|O3A|O3B>   (variables : OEIL_X, OEIL_IT_RES, OEIL_IT_ECH, OEIL_IT_VUES, OEIL_IT_POSES)
set -e
cd "$(dirname "$0")"
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
V="$1"
export PYTHONIOENCODING=utf-8
uv run -q oeil_compose.py polaire "$V" | grep -E "VAISSEAUX3" || true
"$B" -b --factory-startup --disable-autoexec --python "$R/oeil_pose.py" -- "$R" "$V" 2>&1 | grep -E "^(OEILCENTRE|FACE|TRIANGLES|DEBATTEMENT)|Error|Traceback"
MIASMA_OEIL="$R/oeil/pose/$V/oeil_$V.blend" MIASMA_OEIL_NOM="${OEIL_IT_NOM:-${V}it}" MIASMA_OEIL_VUES="${OEIL_IT_VUES:-face}" \
  MIASMA_OEIL_POSES="${OEIL_IT_POSES:-centre:0:0}" MIASMA_OEIL_FOCALE="${OEIL_IT_FOCALE:-479}" \
  MIASMA_OEIL_RES="${OEIL_IT_RES:-400}" MIASMA_OEIL_ECH="${OEIL_IT_ECH:-48}" \
  "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|OEIL centre|Error|Traceback"
