# aperçu Blender rapide d'A6 (une image sur trois de chaque piste, planche par piste) : $1 = nom de l'essai
OUT=C:/Users/tbarillon/AppData/Local/Temp/miasma_a6/$1
mkdir -p $OUT
PYTHONIOENCODING=utf-8 uv run motion.py specs_a6.py $OUT > /dev/null
uv run --with numpy python -c "
import json; p=json.load(open(r'$OUT/poses.json')); json.dump([x for x in p if int(x['name'][-4:])%3==0],open(r'$OUT/sub.json','w'))"
(cd ../../../.. && "/c/Program Files/Blender Foundation/Blender 5.2/blender.exe" -b --factory-startup assets/concepts/couteau-miasma/roblox/export/miasma_export.blend --python assets/concepts/couteau-miasma/anim/blender_poses.py -- "$OUT/sub.json" "$OUT/img" > /dev/null 2>&1)
for T in VueTourneA2 VueFixeMainsBasses BrasTendusVueFixe; do
uv run board.py $OUT/img $OUT/board_$T.jpg 5 "A6 $1 $T" $(for i in 00 03 06 09 12 15 18 21 24 27 30 33 36 39 42; do echo "${T}_00$i=$i"; done) | tail -1
done
