# aperçu Blender et mesure des bras d'A10 : $1 = nom de l'essai (A10_CORRIGER=0 : épaules d'A9, relevé « avant »)
OUT=C:/Users/tbarillon/AppData/Local/Temp/miasma_a10/$1
mkdir -p $OUT
PYTHONIOENCODING=utf-8 uv run motion.py specs_a10.py $OUT > /dev/null
(cd ../../../.. && "/c/Program Files/Blender Foundation/Blender 5.2/blender.exe" -b --factory-startup assets/concepts/couteau-miasma/roblox/export/miasma_export.blend --python assets/concepts/couteau-miasma/anim/blender_poses.py -- "$OUT/poses.json" "$OUT/img" > /dev/null 2>&1)
for T in FinaleDyn FinaleFixe; do
uv run bras_id.py $OUT/img $T $OUT/bras_$T.json > /dev/null
uv run --with numpy python -c "
import json; r=json.load(open(r'$OUT/bras_$T.json'))
e=[(k,max(v['epaisseur_droit'],v['epaisseur_gauche']),v['bras_droit']+v['bras_gauche']) for k,v in r.items()]
print('$T', 'epaisseur max', max(x[1] for x in e), 'images > 0,16', [k for k,w,_ in e if w>0.16], 'bras max', round(max(x[2] for x in e),3))"
done
