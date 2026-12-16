#!/usr/bin/env bash
# Cette méthode permet de faire une passe de l'étape 2 (#694) : paupière + veines (chair_paupiere.py, CHAIR_VEINES=1,
# œil posé E1), pose (décimation, projection sur la lame, débattement), gros plans. bash chair2_iteration.sh [nom]
# (variables : CHAIR_*, CHAIR_IT_* ; CHAIR_IT_RENDU=0 pour ne pas rendre)
set -e
cd "$(dirname "$0")"
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
N="${1:-V}"
export PYTHONIOENCODING=utf-8 CHAIR_VEINES=1 CHAIR_ENFONCE="${CHAIR_ENFONCE:-0}" CHAIR_TRIANGLES="${CHAIR_TRIANGLES:-11950}" CHAIR_DEB="${CHAIR_DEB:-13.5}"
export CHAIR_TEXTURE= CHAIR_RIDES="${CHAIR_RIDES:-0.9}" CHAIR_RIDES_PROF=0.5 CHAIR_RIDES_POW=4 CHAIR_RIDES_COUL=0.2,0.03,0.035 CHAIR_VAISSEAUX=0 CHAIR_RIDES_N=60 CHAIR_RIDES_SEUIL=0.5
uv run -q chair_paupiere.py "$N" | grep -E "PAUPIERE" | cut -c1-400 || true
"$B" -b --factory-startup --disable-autoexec --python "$R/chair_pose.py" -- "$R" "$N" 2>&1 | grep -E "^(TRIANGLES|DEBATTEMENT|PROJECTION)|Error|Traceback" | cut -c1-400
[ "${CHAIR_IT_RENDU:-1}" = "0" ] && exit 0
MIASMA_OEIL_POSE_34=0:0 MIASMA_CHAIR="$R/chair/$N/bourrelet_$N.blend" MIASMA_OEIL_NOM="$N" MIASMA_OEIL_PREFIXE="${CHAIR_IT_PREFIXE:-chair_it}" \
  MIASMA_OEIL_VUES="${CHAIR_IT_VUES:-face,rasant}" MIASMA_OEIL_POSES=centre:0:0 MIASMA_OEIL_DIST="${CHAIR_IT_DIST:-20}" MIASMA_OEIL_FOCALE="${CHAIR_IT_FOCALE:-300}" \
  MIASMA_OEIL_DECAL="${CHAIR_IT_DECAL:-0,0,0}" MIASMA_OEIL_RES="${CHAIR_IT_RES:-500}" MIASMA_OEIL_ECH="${CHAIR_IT_ECH:-48}" \
  "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|Error|Traceback"
