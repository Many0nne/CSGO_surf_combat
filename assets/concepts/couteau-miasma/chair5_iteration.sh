#!/usr/bin/env bash
# Cette méthode permet de faire une passe de l'étape 5 (#694) : œil incrusté, liseré rouge-brun strié, bras en toit, faisceau et radicelles
# (chair_paupiere.py, CHAIR_5=1, base B, profondeur CHAIR_ENFONCE), pose (décimation, projection, débattement), micro-veines, gros
# plans. CHAIR_ENFONCE=<0.08|0.14> bash chair5_iteration.sh <G_E1|G_E2> (variables : CHAIR_*, CHAIR4_*, CHAIR_IT_* ; CHAIR_IT_RENDU=0 sans rendu,
# CHAIR_IT_POSE=0 sans repasser la géométrie)
set -e
cd "$(dirname "$0")"
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
N="${1:?}"

export PYTHONIOENCODING=utf-8 CHAIR_VEINES=1 CHAIR_4=1 CHAIR_5=1 CHAIR4_VAR=B CHAIR_ENFONCE="${CHAIR_ENFONCE:?}"
export CHAIR_TRIANGLES="${CHAIR_TRIANGLES:-14000}" CHAIR_TEXTURE= CHAIR_RIDES=0 CHAIR_VAISSEAUX=0
if [ "${CHAIR_IT_POSE:-1}" = "1" ]; then
  uv run -q chair_paupiere.py "$N" | grep -E "PAUPIERE" | cut -c1-400 || true
  [ -f chair/relief_face.png ] || "$B" -b --factory-startup --python "$R/chair4_relief.py" -- "$R" "$R/chair/$N" 2>&1 | grep -E "^RELIEF|Error|Traceback"
  uv run -q chair4_microveines.py "$N" | grep -E "MICRO|Traceback" || true
  "$B" -b --factory-startup --disable-autoexec --python "$R/chair_pose.py" -- "$R" "$N" 2>&1 | grep -E "^(TRIANGLES|DEBATTEMENT|PROJECTION)|Error|Traceback" | cut -c1-600
fi
[ "${CHAIR_IT_RENDU:-1}" = "0" ] && exit 0
MIASMA_OEIL_POSE_34=0:0 MIASMA_CHAIR="$R/chair/$N/bourrelet_$N.blend" MIASMA_OEIL_NOM="$N" MIASMA_OEIL_PREFIXE="${CHAIR_IT_PREFIXE:-chair5_it}" \
  MIASMA_OEIL_VUES="${CHAIR_IT_VUES:-face,rasant}" MIASMA_OEIL_POSES=centre:0:0 MIASMA_OEIL_DIST="${CHAIR_IT_DIST:-20}" MIASMA_OEIL_FOCALE="${CHAIR_IT_FOCALE:-300}" \
  MIASMA_OEIL_DECAL="${CHAIR_IT_DECAL:-0,0,0}" MIASMA_OEIL_RES="${CHAIR_IT_RES:-400}" MIASMA_OEIL_ECH="${CHAIR_IT_ECH:-48}" \
  "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|MICRO|Error|Traceback"
