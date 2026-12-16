#!/usr/bin/env bash
# Cette méthode permet de produire les livrables de la reprise 8 de la jonction (#694) après jonction8_chair.sh et
# jonction8_manche.py : scène (arme + chair J8<V> + veines du manche), rendus en gris puis en couleur, planches A | B et
# mesures. bash jonction8_livrables.sh [A,B] [wb,co]
set -e
cd "$(dirname "$0")"
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
export PYTHONIOENCODING=utf-8 CHAIR_5=1
for V in ${1//,/ }; do
  N="$V"; [[ "$V" == J* ]] || N="J8$V"
  MIASMA_CHAIR="$R/chair/$N/bourrelet_$N.blend" MIASMA_MANCHE="$R/jonction/J3/manche.json" \
    MIASMA_SCLERE="$R/chair/H_N/oeil_sclere.png" MIASMA_SORTIE_BLEND="$R/jonction/$N/base.blend" \
    "$B" -b --factory-startup --python "$R/matiere_blender.py" -- "$R" scene 2>&1 | grep -E "MANCHE|SCLERE|FIN|Traceback"
  "$B" -b --factory-startup --python "$R/jonction8_scene.py" -- "$R" "$V" 2>&1 | grep -E "SCENE|FIBRES|Traceback"
  for M in ${2//,/ }; do
    "$B" -b --factory-startup --python "$R/jonction8_rendu.py" -- "$R" "$V" "$M" oeilmanche,ramif,pointe,34,34z,dos,profil 2>&1 | grep -E "RENDU|FIN|Traceback"
  done
done
uv run -q jonction8_planches.py
uv run -q jonction8_mesures.py > /dev/null
echo LIVRABLES_J8_FINIS
