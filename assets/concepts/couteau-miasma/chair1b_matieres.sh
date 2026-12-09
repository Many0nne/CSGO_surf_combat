#!/usr/bin/env bash
# Cette méthode permet de rendre la paupière <nom> avec les variantes de matière M1, M2, M3 (étape 1B reprise 2) :
# pose sans débattement, gros plan de face (chair1br2t_) et zoom ×3 (chair1br2z_).
#   M1 : procédural, rides espacées, petits vaisseaux ; M2 : procédural, rides plus nombreuses et profondes ;
#   M3 : peau lisse « Skin » (BlenderKit) à faible dose sous les rides.
# Rides : environ 60 (M1, M3) ou 90 (M2) sur le tour, espacement très irrégulier, interrompues par plages.
# bash chair1b_matieres.sh <nom> [M1 M2 M3]
set -e
cd "$(dirname "$0")"
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
N="$1"; shift
export PYTHONIOENCODING=utf-8 CHAIR_TRIANGLES="${CHAIR_TRIANGLES:-4450}"
for M in "${@:-M1 M2 M3}"; do
  case "$M" in
    M1) V="CHAIR_TEXTURE= CHAIR_RIDES=0.9 CHAIR_RIDES_PROF=0.8 CHAIR_VAISSEAUX=0.8 CHAIR_RIDES_N=60 CHAIR_RIDES_SEUIL=0.5" ;;
    M2) V="CHAIR_TEXTURE= CHAIR_RIDES=1.3 CHAIR_RIDES_PROF=1.0 CHAIR_VAISSEAUX=1.0 CHAIR_RIDES_N=90 CHAIR_RIDES_SEUIL=0.42" ;;
    M3) V="CHAIR_TEXTURE=$R/chair/textures/S1_a01766bc CHAIR_TEX_TUILE=0.35 CHAIR_TEX_FORCE=0.35 CHAIR_TEX_NORMALES=0.4 CHAIR_TEX_ETIRE=1 CHAIR_RIDES=0.9 CHAIR_RIDES_PROF=0.8 CHAIR_VAISSEAUX=0.8 CHAIR_RIDES_N=60 CHAIR_RIDES_SEUIL=0.5" ;;
  esac
  env $V CHAIR_SORTIE_NOM="${N}${M}" CHAIR_SANS_DEBATTEMENT=1 \
    "$B" -b --factory-startup --disable-autoexec --python "$R/chair_pose.py" -- "$R" "$N" 2>&1 | grep -E "Error|Traceback" || true
  C="$R/chair/$N/bourrelet_${N}${M}.blend"
  for z in "chair1br2t 300" "chair1br2z 900"; do
    set -- $z
    MIASMA_OEIL_POSE_34=0:0 MIASMA_CHAIR="$C" MIASMA_OEIL_NOM="${N}${M}" MIASMA_OEIL_PREFIXE=$1 MIASMA_OEIL_VUES=face \
      MIASMA_OEIL_POSES=centre:0:0 MIASMA_OEIL_DIST=20 MIASMA_OEIL_FOCALE=$2 MIASMA_OEIL_RES=500 MIASMA_OEIL_ECH=64 \
      "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|Traceback"
  done
done
