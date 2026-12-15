#!/usr/bin/env bash
# Cette méthode permet de faire une passe courte du bourrelet (#694) : relief, pose (décimation, débattement), puis
# gros plans courts sur la lame. bash chair_iteration.sh <P|M> [nom]  (variables : CHAIR_*, CHAIR_IT_RES, _ECH, _VUES, _POSES)
set -e
cd "$(dirname "$0")"
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
V="$1"; N="${2:-$1}"
export PYTHONIOENCODING=utf-8
uv run -q chair_bourrelet.py "$V" "$N" | grep -E "BOURRELET" || true
if [ "$V" = "M" ]; then export CHAIR_DEB="${CHAIR_DEB:-30}"; fi  # M : débattement ramené à 30° (brief)
"$B" -b --factory-startup --disable-autoexec --python "$R/chair_pose.py" -- "$R" "$N" 2>&1 | grep -E "^(TRIANGLES|DEBATTEMENT)|Error|Traceback"
[ "${CHAIR_IT_RENDU:-1}" = "0" ] && exit 0
MIASMA_OEIL_POSE_34="${CHAIR_IT_POSE34:-0:0}" MIASMA_CHAIR="$R/chair/$N/bourrelet_$N.blend" MIASMA_OEIL_NOM="$N" MIASMA_OEIL_PREFIXE="${CHAIR_IT_PREFIXE:-chair_it}" \
  MIASMA_OEIL_VUES="${CHAIR_IT_VUES:-face,rasant}" MIASMA_OEIL_POSES="${CHAIR_IT_POSES:-centre:0:0}" \
  MIASMA_OEIL_DIST="${CHAIR_IT_DIST:-20}" MIASMA_OEIL_FOCALE="${CHAIR_IT_FOCALE:-300}" \
  MIASMA_OEIL_RES="${CHAIR_IT_RES:-400}" MIASMA_OEIL_ECH="${CHAIR_IT_ECH:-48}" \
  "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|Error|Traceback"
