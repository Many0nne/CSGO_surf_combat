# aperçu rapide A5 : $1 = nom de l'essai
OUT=C:/Users/tbarillon/AppData/Local/Temp/miasma_a5/$1
mkdir -p $OUT
PYTHONIOENCODING=utf-8 uv run motion.py specs_a5.py $OUT > /dev/null
uv run --with numpy python -c "
import json; p=json.load(open(r'$OUT/poses.json')); json.dump(p[::3],open(r'$OUT/sub.json','w'))"
(cd ../../../.. && "/c/Program Files/Blender Foundation/Blender 5.2/blender.exe" -b --factory-startup assets/concepts/couteau-miasma/roblox/export/miasma_export.blend --python assets/concepts/couteau-miasma/anim/blender_poses.py -- "$OUT/sub.json" "$OUT/img" > /dev/null 2>&1)
uv run board.py $OUT/img $OUT/board.jpg 5 "A5 $1" $(for i in 00 03 06 09 12 15 18 21 24 27 30 33 36 39 42; do echo "ClicGauche_00$i=$i"; done) | tail -1
