#!/usr/bin/env bash
# Cette méthode permet de faire une passe de l'étape 6 (#694), matière seule sur la géométrie figée de G_E1 : copie,
# occlusion cuite et sclère (chair6.py), pose (même décimation, matière de l'étape 6), gros plan de face.
# bash chair6_iteration.sh <H_M1|H_M2> <force 1|1.25>   (CHAIR_IT_RENDU=0 sans rendu ; CHAIR_IT_DEB=1 avec débattement)
set -e
cd "$(dirname "$0")"
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
N="${1:?}"
F="${2:-1}"
export PYTHONIOENCODING=utf-8 CHAIR_5=1 CHAIR_6=1 CHAIR_TRIANGLES=14000 CHAIR_DEB=14 CHAIR_TEXTURE= CHAIR_RIDES=0 CHAIR_VAISSEAUX=0
export CHAIR_CRETE_COUL="${CHAIR_CRETE_COUL:-0}"
uv run -q chair6.py "$N" "$F" | cut -c1-300
[ "${CHAIR_IT_DEB:-0}" = "1" ] || export CHAIR_SANS_DEBATTEMENT=1
"$B" -b --factory-startup --disable-autoexec --python "$R/chair_pose.py" -- "$R" "$N" 2>&1 | grep -E "^(TRIANGLES|DEBATTEMENT)|Error|Traceback" | cut -c1-400
[ "${CHAIR_IT_RENDU:-1}" = "0" ] && exit 0
MIASMA_OEIL_POSE_34=0:0 MIASMA_CHAIR="$R/chair/$N/bourrelet_$N.blend" MIASMA_OEIL_NOM="$N" MIASMA_OEIL_PREFIXE="${CHAIR_IT_PREFIXE:-chair6_it}" \
  MIASMA_OEIL_VUES="${CHAIR_IT_VUES:-face}" MIASMA_OEIL_POSES="${CHAIR_IT_POSES:-centre:0:0}" MIASMA_OEIL_DIST=20 MIASMA_OEIL_FOCALE="${CHAIR_IT_FOCALE:-300}" \
  MIASMA_OEIL_RES="${CHAIR_IT_RES:-400}" MIASMA_OEIL_ECH="${CHAIR_IT_ECH:-48}" \
  "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|SCLERE|Error|Traceback"
