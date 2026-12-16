#!/usr/bin/env bash
# Cette méthode permet de produire, une seule fois, les livrables de l'étape 2 de la jonction (#694) : souche A et B
# (volume, mesures), rendus Workbench et Cycles, planches. bash jonction2_livrables.sh [A,B]
set -e
cd "$(dirname "$0")"
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
export PYTHONIOENCODING=utf-8
for V in ${1//,/ }; do
  uv run -q jonction2_souche.py "$V" | grep -E "MAILLAGE"
  for M in wb cy; do
    "$B" -b --factory-startup --python "$R/jonction2_rendu.py" -- "$R" "$V" "$M" 2>&1 | grep -E "RACINES|FIN|Traceback"
  done
  uv run -q jonction2_planches.py "$V"
done
echo LIVRABLES_FINIS
