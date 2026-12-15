#!/usr/bin/env bash
# Cette méthode permet de rendre les livrables de l'étape 1 de la chair (#694), un Blender à la fois : gros plans finaux
# (face, rasant), poses de la pupille au débattement retenu, arme au 3/4. À lancer après chair_iteration.sh P et M.
# bash chair_livrables.sh [gp,poses,arme]
set -e
cd "$(dirname "$0")"
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
export PYTHONIOENCODING=utf-8
QUOI="${1:-gp,poses,arme}"
for V in P M; do
  C="$R/chair/$V/bourrelet_$V.blend"
  if [[ "$QUOI" == *gp* ]]; then
    MIASMA_OEIL_POSE_34=0:0 MIASMA_CHAIR="$C" MIASMA_OEIL_NOM="$V" MIASMA_OEIL_PREFIXE="${CHAIR_PREF:-chair1}" MIASMA_OEIL_VUES=face,rasant \
      MIASMA_OEIL_POSES=centre:0:0 MIASMA_OEIL_DIST=20 MIASMA_OEIL_FOCALE=300 MIASMA_OEIL_RES=600 MIASMA_OEIL_ECH=96 \
      "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|Traceback"
  fi
  if [[ "$QUOI" == *poses* ]]; then
    D=$(uv run -q --with numpy python -c "import json;print(json.load(open('chair/$V/pose.json',encoding='utf-8'))['debattement_retenu'])")
    DG=$(uv run -q python -c "print(round($D*0.7071,2))")
    MIASMA_OEIL_POSE_34=0:0 MIASMA_CHAIR="$C" MIASMA_OEIL_NOM="$V" MIASMA_OEIL_PREFIXE="${CHAIR_PREF:-chair1}p" MIASMA_OEIL_VUES=face \
      MIASMA_OEIL_POSES="centre:0:0,haut:-$D:0,bas:$D:0,gauche:0:-$D,droite:0:$D,diag:-$DG:$DG" \
      MIASMA_OEIL_DIST=20 MIASMA_OEIL_FOCALE=300 MIASMA_OEIL_RES=400 MIASMA_OEIL_ECH=48 \
      "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|Traceback"
  fi
  if [[ "$QUOI" == *arme* ]]; then
    MIASMA_CHAIR="$C" MIASMA_NOM="${CHAIR_PREF:-chair1}_${V}_34" "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" A 2>&1 | grep -E "RENDU|Traceback"
  fi
done
echo LIVRABLES_FINIS
