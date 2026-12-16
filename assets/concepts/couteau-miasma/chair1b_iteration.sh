#!/usr/bin/env bash
# Cette méthode permet de faire une passe courte de l'étape 1B (#694) : paupière (chair_paupiere.py), pose (décimation,
# débattement avec l'œil enfoncé), gros plans courts. bash chair1b_iteration.sh [nom]
# (variables : CHAIR_*, CHAIR_IT_RES, CHAIR_IT_ECH, CHAIR_IT_VUES, CHAIR_IT_RENDU=0 pour ne pas rendre)
set -e
cd "$(dirname "$0")"
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
N="${1:-B}"
export PYTHONIOENCODING=utf-8
export CHAIR_TRIANGLES="${CHAIR_TRIANGLES:-3950}"
uv run -q chair_paupiere.py "$N" | grep -E "PAUPIERE" || true
"$B" -b --factory-startup --disable-autoexec --python "$R/chair_pose.py" -- "$R" "$N" 2>&1 | grep -E "^(TRIANGLES|DEBATTEMENT)|Error|Traceback"
[ "${CHAIR_IT_RENDU:-1}" = "0" ] && exit 0
MIASMA_OEIL_POSE_34=0:0 MIASMA_CHAIR="$R/chair/$N/bourrelet_$N.blend" MIASMA_OEIL_NOM="$N" MIASMA_OEIL_PREFIXE="${CHAIR_IT_PREFIXE:-chair_it}" \
  MIASMA_OEIL_VUES="${CHAIR_IT_VUES:-face,rasant}" MIASMA_OEIL_POSES=centre:0:0 MIASMA_OEIL_DIST=20 MIASMA_OEIL_FOCALE="${CHAIR_IT_FOCALE:-300}" \
  MIASMA_OEIL_RES="${CHAIR_IT_RES:-500}" MIASMA_OEIL_ECH="${CHAIR_IT_ECH:-48}" \
  "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|Error|Traceback"
