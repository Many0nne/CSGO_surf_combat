#!/usr/bin/env bash
# Cette méthode permet de rendre le bourrelet <nom> avec chaque texture candidate (Tk) : pose sans calcul de débattement,
# gros plan de face (chair1r3t_<nom>T<k>_face_centre.png) et arme au 3/4 (chair1r3t_<nom>T<k>_34.png).
# bash chair_textures_rendu.sh <nom> T1 T2 ...   (variables : CHAIR_TEX_*, CHAIR_IT_RES, CHAIR_IT_ECH, CHAIR_34=0)
set -e
cd "$(dirname "$0")"
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
N="$1"; shift
export PYTHONIOENCODING=utf-8
for T in "$@"; do
  D=$(ls -d chair/textures/${T}_*/ | head -1)
  CHAIR_TEXTURE="$R/$D" CHAIR_SORTIE_NOM="${N}${T}${CHAIR_SUFFIXE}" CHAIR_SANS_DEBATTEMENT=1 \
    "$B" -b --factory-startup --disable-autoexec --python "$R/chair_pose.py" -- "$R" "$N" 2>&1 | grep -E "^TRIANGLES|Error|Traceback" || true
  C="$R/chair/$N/bourrelet_${N}${T}${CHAIR_SUFFIXE}.blend"
  MIASMA_OEIL_POSE_34=0:0 MIASMA_CHAIR="$C" MIASMA_OEIL_NOM="${N}${T}${CHAIR_SUFFIXE}" MIASMA_OEIL_PREFIXE=chair1r3t MIASMA_OEIL_VUES=face \
    MIASMA_OEIL_POSES=centre:0:0 MIASMA_OEIL_DIST=20 MIASMA_OEIL_FOCALE=300 MIASMA_OEIL_RES="${CHAIR_IT_RES:-500}" \
    MIASMA_OEIL_ECH="${CHAIR_IT_ECH:-64}" "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|Traceback"
  if [ "${CHAIR_34:-1}" = "1" ]; then
    MIASMA_CHAIR="$C" MIASMA_NOM="chair1r3t_${N}${T}${CHAIR_SUFFIXE}_34" MIASMA_ECH=64 MIASMA_RES=700 \
      "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" A 2>&1 | grep -E "RENDU|Traceback"
  fi
done
