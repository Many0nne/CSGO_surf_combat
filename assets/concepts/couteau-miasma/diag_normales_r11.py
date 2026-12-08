# Reprise 11 (#694) : diagnostic. Répartition des faces de la lame selon |normale Y| (aire par tranche) et lissage.
# blender -b miasma_matiere.blend --python diag_normales_r11.py
import bpy

ob = bpy.data.objects["Lame"]
me = ob.data
tranches = {}
lisses = 0
for p in me.polygons:
    ay = round(abs(p.normal.y), 2)
    cle = (ay, round(p.normal.z, 1))
    tranches[cle] = tranches.get(cle, 0.0) + p.area
    lisses += p.use_smooth
print("FACES", len(me.polygons), "LISSES", lisses)
for (ay, nz), aire in sorted(tranches.items()):
    if aire > 0.01:
        print(f"DIAG ay={ay:.2f} nz={nz:+.1f} aire={aire:.3f}")
