#!/usr/bin/env bash
# Cette méthode permet de rendre et d'assembler les livrables de l'étape 4 de la chair (#694), un Blender à la fois :
# gros plans (face, rasant), arme au 3/4, vue de face du bas (bouts), puis planches et mesures. À lancer après
# chair4_iteration.sh F_A et F_B (géométrie à jour). bash chair4_livrables.sh [gp,arme,bas,planches]
set -e
cd "$(dirname "$0")"
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
export PYTHONIOENCODING=utf-8
QUOI="${1:-gp,arme,bas,planches}"
for V in F_A F_B; do
  C="$R/chair/$V/bourrelet_$V.blend"
  if [[ "$QUOI" == *gp* ]]; then
    MIASMA_OEIL_POSE_34=0:0 MIASMA_CHAIR="$C" MIASMA_OEIL_NOM="$V" MIASMA_OEIL_PREFIXE=chair4 MIASMA_OEIL_VUES=face,rasant \
      MIASMA_OEIL_POSES=centre:0:0 MIASMA_OEIL_DIST=20 MIASMA_OEIL_FOCALE=300 MIASMA_OEIL_RES=800 MIASMA_OEIL_ECH=96 \
      "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|Traceback"
  fi
  if [[ "$QUOI" == *arme* ]]; then
    MIASMA_CHAIR="$C" MIASMA_NOM="chair4_${V}_34" "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" A 2>&1 | grep -E "RENDU|Traceback"
  fi
  if [[ "$QUOI" == *bas* ]]; then  # bas de la lame, de face : 1,3 stud de large centré sur (0,1, −2,05), 1 px = 0,001 stud
    MIASMA_OEIL_POSE_34=0:0 MIASMA_CHAIR="$C" MIASMA_OEIL_NOM="$V" MIASMA_OEIL_PREFIXE=chair4bas MIASMA_OEIL_VUES=face \
      MIASMA_OEIL_POSES=centre:0:0 MIASMA_OEIL_DIST=20 MIASMA_OEIL_FOCALE=553.85 MIASMA_OEIL_DECAL=0.1,0,-2.05 MIASMA_OEIL_RES=1300 MIASMA_OEIL_ECH=64 \
      "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" oeil 2>&1 | grep -E "RENDU|Traceback"
  fi
done
if [[ "$QUOI" == *planches* ]]; then
  CHAIR_GRIS_TOUS=1 CHAIR_SORTIE=chair4_gros_plan.png uv run -q chair_planches.py gp chair4 F_A F_B
  ZOOM_BAS=1 uv run -q oeil_planches3.py arme chair4_arme_34.png chair4_F_A_34=A chair4_F_B_34=B
  uv run -q chair4_planches.py bouts chair4bas F_A F_B
  uv run -q chair4_mesures.py chair4 F_A F_B > /dev/null
fi
echo LIVRABLES_FINIS
