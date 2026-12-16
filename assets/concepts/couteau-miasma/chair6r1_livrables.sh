#!/usr/bin/env bash
# Cette méthode permet de rendre et d'assembler, une seule fois, les livrables de l'étape 6 reprise 1 (#694) : pose de N
# avec débattement (géométrie figée de G_E1, réglages chair6r1_reglages.sh), gros plans (face, rasant ; pupille en haut
# à 14°), arme au 3/4, puis planches (gros plan image | M1 | N, arme image | E1 | N, œil) et mesures.
set -e
cd "$(dirname "$0")"
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
export PYTHONIOENCODING=utf-8 CHAIR_5=1 CHAIR_6=1
source chair6r1_reglages.sh
CHAIR_IT_DEB=1 CHAIR_IT_RENDU=0 bash chair6_iteration.sh H_N 1
C="$R/chair/H_N/bourrelet_H_N.blend"
MIASMA_OEIL_POSE_34=0:0 MIASMA_CHAIR="$C" MIASMA_OEIL_NOM=H_N MIASMA_OEIL_PREFIXE=chair6 MIASMA_OEIL_VUES=face,rasant \
  MIASMA_OEIL_POSES=centre:0:0 MIASMA_OEIL_DIST=20 MIASMA_OEIL_FOCALE=300 MIASMA_OEIL_RES=800 MIASMA_OEIL_ECH=96 \
  "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|Traceback"
MIASMA_OEIL_POSE_34=0:0 MIASMA_CHAIR="$C" MIASMA_OEIL_NOM=H_N MIASMA_OEIL_PREFIXE=chair6 MIASMA_OEIL_VUES=face \
  MIASMA_OEIL_POSES=haut:-14:0 MIASMA_OEIL_DIST=20 MIASMA_OEIL_FOCALE=300 MIASMA_OEIL_RES=800 MIASMA_OEIL_ECH=96 \
  "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|Traceback"
MIASMA_CHAIR="$C" MIASMA_NOM="chair6_H_N_34" "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" A 2>&1 | grep -E "RENDU|Traceback"
CHAIR_GRIS_TOUS=1 CHAIR_SORTIE=chair6r1_gros_plan.png uv run -q chair_planches.py gp chair6 H_M1 H_N
ZOOM_BAS=1 uv run -q oeil_planches3.py arme chair6r1_arme_34.png chair5_G_E1_34=E1 chair6_H_N_34=N
uv run -q chair6_planches.py oeil_r1
uv run -q chair6_mesures.py chair6r1_mesures.json chair6:H_M1 chair6:H_N > /dev/null
echo LIVRABLES_FINIS
