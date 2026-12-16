#!/usr/bin/env bash
# Cette méthode permet de construire la chair J4 (#694, jonction reprise 4 : langue) : chair de E1 (étape 5, CHAIR_ENFONCE 0,08)
# dont le couloir œil → manche est remplacé par l'élément continu (jonction4_axes.py), grille prolongée jusqu'au haut de
# la lame, carte de relief propre à la variante ; puis micro-veines et pose. bash jonction3_chair.sh
set -e
cd "$(dirname "$0")"
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
export PYTHONIOENCODING=utf-8 CHAIR_VEINES=1 CHAIR_4=1 CHAIR_5=1 CHAIR4_VAR=B CHAIR_ENFONCE=0.08 CHAIR_TRIANGLES=14000
export CHAIR_TEXTURE= CHAIR_RIDES=0 CHAIR_VAISSEAUX=0 CHAIR_V1=1.50 CHAIR_JONCTION="$R/jonction/J4/axes.json"
export CHAIR_RELIEF="$R/chair/J4/relief_face.png"
uv run -q jonction4_axes.py
uv run -q chair_paupiere.py J4 | grep -E "PAUPIERE|JONCTION" | cut -c1-300 || true
[ -f "$CHAIR_RELIEF" ] || "$B" -b --factory-startup --python "$R/chair4_relief.py" -- "$R" "$R/chair/J4" 2>&1 | grep -E "^RELIEF|Traceback"
uv run -q chair4_microveines.py J4 | grep -E "MICRO|Traceback" || true
"$B" -b --factory-startup --disable-autoexec --python "$R/chair_pose.py" -- "$R" J4 2>&1 | grep -E "^(TRIANGLES|DEBATTEMENT)|Traceback" | cut -c1-300
echo CHAIR_J4_FINIE
