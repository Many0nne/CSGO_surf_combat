#!/usr/bin/env bash
# Cette méthode permet de construire la chair J8<V> (#694, jonction reprise 8) : chair de G_E1 (étape 5, CHAIR_ENFONCE
# 0,08) où la veine vers le manche (tube A ou trois veines B) et sa ramification sont faites par le même générateur que
# les veines (jonction8_axes.py → chair4.py), coupée au haut de la lame ; puis micro-veines et pose.
#   bash jonction8_chair.sh A|B
set -e
cd "$(dirname "$0")"
V="$1"
N="$V"; [[ "$V" == J* ]] || N="J8$V"  # « A » → J8A ; un nom complet (J9) tel quel
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
R="$(pwd -W)"
export PYTHONIOENCODING=utf-8 CHAIR_VEINES=1 CHAIR_4=1 CHAIR_5=1 CHAIR4_VAR=B CHAIR_ENFONCE=0.08 CHAIR_TRIANGLES=16000
export CHAIR_TEXTURE= CHAIR_RIDES=0 CHAIR_VAISSEAUX=0 CHAIR_V1=1.50 CHAIR_JONCTION="$R/jonction/$N/axes.json"
export CHAIR_RELIEF="$R/chair/$N/relief_face.png"
if [[ "$N" == J10* ]]; then uv run -q jonction10_axes.py; elif [[ "$N" == J9* ]]; then uv run -q jonction9_axes.py; else uv run -q jonction8_axes.py "$V"; fi
uv run -q chair_paupiere.py "$N" | grep -E "PAUPIERE|JONCTION" | cut -c1-300 || true
[ -f "$CHAIR_RELIEF" ] || "$B" -b --factory-startup --python "$R/chair4_relief.py" -- "$R" "$R/chair/$N" 2>&1 | grep -E "^RELIEF|Traceback"
uv run -q chair4_microveines.py "$N" | grep -E "MICRO|Traceback" || true
"$B" -b --factory-startup --disable-autoexec --python "$R/chair_pose.py" -- "$R" "$N" 2>&1 | grep -E "^(TRIANGLES|DEBATTEMENT)|Traceback" | cut -c1-300
echo "CHAIR_J8${V}_FINIE"
