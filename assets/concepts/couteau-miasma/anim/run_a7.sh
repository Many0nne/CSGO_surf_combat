# aperçu Blender d'A7 (une image sur deux de la piste Attaque1, planche) : $1 = nom de l'essai
OUT=C:/Users/tbarillon/AppData/Local/Temp/miasma_a7/$1
mkdir -p $OUT
PYTHONIOENCODING=utf-8 uv run motion.py specs_a7.py $OUT > /dev/null
uv run --with numpy python -c "
import json; p=json.load(open(r'$OUT/poses.json')); json.dump([x for x in p if int(x['name'][-4:])%2==0],open(r'$OUT/sub.json','w'))"
(cd ../../../.. && "/c/Program Files/Blender Foundation/Blender 5.2/blender.exe" -b --factory-startup assets/concepts/couteau-miasma/roblox/export/miasma_export.blend --python assets/concepts/couteau-miasma/anim/blender_poses.py -- "$OUT/sub.json" "$OUT/img" > /dev/null 2>&1)
uv run board.py $OUT/img $OUT/board.jpg 8 "A7 $1" $(for i in $(seq 0 2 62); do printf "Attaque1_%04d=%02d " $i $i; done) | tail -1
