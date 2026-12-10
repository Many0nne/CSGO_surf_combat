#!/usr/bin/env bash
# Cette méthode permet de rendre et d'assembler, une seule fois, les livrables de l'étape 5 de la chair (#694) : gros
# plans (face, rasant), arme au 3/4, puis planches (gros plan, arme, coupes) et mesures. À lancer après
# chair5_iteration.sh G_E1 et G_E2. bash chair5_livrables.sh [gp,arme,planches]
set -e
cd "$(dirname "$0")"
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
export PYTHONIOENCODING=utf-8 CHAIR_5=1
QUOI="${1:-gp,arme,planches}"
for V in G_E1 G_E2; do
  C="$R/chair/$V/bourrelet_$V.blend"
  if [[ "$QUOI" == *gp* ]]; then
    MIASMA_OEIL_POSE_34=0:0 MIASMA_CHAIR="$C" MIASMA_OEIL_NOM="$V" MIASMA_OEIL_PREFIXE=chair5 MIASMA_OEIL_VUES=face,rasant \
      MIASMA_OEIL_POSES=centre:0:0 MIASMA_OEIL_DIST=20 MIASMA_OEIL_FOCALE=300 MIASMA_OEIL_RES=800 MIASMA_OEIL_ECH=96 \
      "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|Traceback"
  fi
  if [[ "$QUOI" == *arme* ]]; then
    MIASMA_CHAIR="$C" MIASMA_NOM="chair5_${V}_34" "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" A 2>&1 | grep -E "RENDU|Traceback"
  fi
done
if [[ "$QUOI" == *planches* ]]; then
  CHAIR_GRIS_TOUS=1 CHAIR_SORTIE=chair5_gros_plan.png uv run -q chair_planches.py gp chair5 G_E1 G_E2
  ZOOM_BAS=1 uv run -q oeil_planches3.py arme chair5_arme_34.png chair5_G_E1_34=E1 chair5_G_E2_34=E2
  uv run -q chair5_planches.py profil F_B G_E1 G_E2
  uv run -q chair5_mesures.py chair5_mesures.json chair4:F_B chair5:G_E1 chair5:G_E2 > /dev/null
fi
echo LIVRABLES_FINIS
