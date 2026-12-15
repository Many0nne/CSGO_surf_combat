#!/usr/bin/env bash
# Cette méthode permet de rendre et d'assembler, une seule fois, les livrables de l'étape 6 de la chair (#694) : pose
# avec débattement (géométrie figée de G_E1), gros plans (face, rasant ; M1 aussi pupille en haut à 14°), arme au 3/4,
# puis planches (gros plan, arme, œil) et mesures. bash chair6_livrables.sh
set -e
cd "$(dirname "$0")"
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
export PYTHONIOENCODING=utf-8 CHAIR_5=1 CHAIR_6=1
for V in H_M1:1 H_M2:1.25; do
  N="${V%%:*}"
  CHAIR_IT_DEB=1 CHAIR_IT_RENDU=0 bash chair6_iteration.sh "$N" "${V##*:}"
  C="$R/chair/$N/bourrelet_$N.blend"
  MIASMA_OEIL_POSE_34=0:0 MIASMA_CHAIR="$C" MIASMA_OEIL_NOM="$N" MIASMA_OEIL_PREFIXE=chair6 MIASMA_OEIL_VUES=face,rasant \
    MIASMA_OEIL_POSES=centre:0:0 MIASMA_OEIL_DIST=20 MIASMA_OEIL_FOCALE=300 MIASMA_OEIL_RES=800 MIASMA_OEIL_ECH=96 \
    "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|Traceback"
  if [ "$N" = "H_M1" ]; then
    MIASMA_OEIL_POSE_34=0:0 MIASMA_CHAIR="$C" MIASMA_OEIL_NOM="$N" MIASMA_OEIL_PREFIXE=chair6 MIASMA_OEIL_VUES=face \
      MIASMA_OEIL_POSES=haut:-14:0 MIASMA_OEIL_DIST=20 MIASMA_OEIL_FOCALE=300 MIASMA_OEIL_RES=800 MIASMA_OEIL_ECH=96 \
      "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|Traceback"
  fi
  MIASMA_CHAIR="$C" MIASMA_NOM="chair6_${N}_34" "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" A 2>&1 | grep -E "RENDU|Traceback"
done
CHAIR_GRIS_TOUS=1 CHAIR_SORTIE=chair6_gros_plan.png uv run -q chair_planches.py gp chair6 H_M1 H_M2
ZOOM_BAS=1 uv run -q oeil_planches3.py arme chair6_arme_34.png chair6_H_M1_34=M1 chair6_H_M2_34=M2
uv run -q chair6_planches.py oeil
uv run -q chair6_mesures.py chair6_mesures.json chair5:G_E1 chair6:H_M1 chair6:H_M2 > /dev/null
echo LIVRABLES_FINIS
