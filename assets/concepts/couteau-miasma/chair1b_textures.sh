#!/usr/bin/env bash
# Cette méthode permet de rendre la paupière <nom> avec chaque texture candidate (dossier chair/textures/<T>_*) :
# pose sans débattement, gros plan de face (chair1bt_) et zoom ×3 (chair1bz_, focale 900).
# bash chair1b_textures.sh <nom> P1 P2 ...  (variables : CHAIR_TEX_*)
set -e
cd "$(dirname "$0")"
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
N="$1"; shift
export PYTHONIOENCODING=utf-8 CHAIR_TRIANGLES="${CHAIR_TRIANGLES:-3950}"
export CHAIR_TEX_TUILE="${CHAIR_TEX_TUILE:-0.4}" CHAIR_TEX_NORMALES="${CHAIR_TEX_NORMALES:-1.2}" CHAIR_TEX_FORCE="${CHAIR_TEX_FORCE:-0.6}" CHAIR_TEX_ETIRE="${CHAIR_TEX_ETIRE:-1}"
for T in "$@"; do
  D=$(ls -d chair/textures/${T}_*/ | head -1)
  CHAIR_TEXTURE="$R/$D" CHAIR_SORTIE_NOM="${N}${T}" CHAIR_SANS_DEBATTEMENT=1 \
    "$B" -b --factory-startup --disable-autoexec --python "$R/chair_pose.py" -- "$R" "$N" 2>&1 | grep -E "Error|Traceback" || true
  C="$R/chair/$N/bourrelet_${N}${T}.blend"
  for z in "chair1bt 300 500" "chair1bz 900 500"; do
    set -- $z
    MIASMA_OEIL_POSE_34=0:0 MIASMA_CHAIR="$C" MIASMA_OEIL_NOM="${N}${T}" MIASMA_OEIL_PREFIXE=$1 MIASMA_OEIL_VUES=face \
      MIASMA_OEIL_POSES=centre:0:0 MIASMA_OEIL_DIST=20 MIASMA_OEIL_FOCALE=$2 MIASMA_OEIL_RES=$3 MIASMA_OEIL_ECH=64 \
      "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|Traceback"
  done
done
