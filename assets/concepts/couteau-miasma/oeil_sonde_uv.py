# Cette méthode permet de relever, pour un objet d'un .blend candidat, l'angle de chaque sommet depuis l'axe de la
# pupille contre sa distance UV au centre (projection azimutale ?) lorsqu'on recompose une texture de globe.
# blender -b --factory-startup --disable-autoexec <fichier.blend> --python oeil_sonde_uv.py -- <objet> <axe ex. -Y>
import math
import sys

import bpy
from mathutils import Vector

objet, axe = sys.argv[sys.argv.index("--") + 1 :][:2]
o = bpy.data.objects[objet]
dg = bpy.context.evaluated_depsgraph_get()
ev = o.evaluated_get(dg)
me = ev.to_mesh()
pts = [ev.matrix_world @ v.co for v in me.vertices]
mn = Vector([min(p[i] for p in pts) for i in range(3)])
mx = Vector([max(p[i] for p in pts) for i in range(3)])
centre = (mn + mx) / 2
av = Vector((0, 0, 0))
av["XYZ".index(axe[1])] = 1 if axe[0] == "+" else -1
r_globe = max((p - centre).length for p in pts)
print("CENTRE", tuple(round(c, 5) for c in centre), "R", round(r_globe, 5), "uv actif rendu",
      [u.name for u in me.uv_layers if u.active_render])
for uvl in me.uv_layers:
    lignes = []
    for p in me.polygons:
        for li in p.loop_indices:
            co = ev.matrix_world @ me.vertices[me.loops[li].vertex_index].co
            d = (co - centre).normalized()
            theta = math.degrees(math.acos(max(-1, min(1, d.dot(av)))))
            uv = uvl.data[li].uv
            ruv = math.hypot(uv.x - 0.5, uv.y - 0.5)
            lignes.append((theta, ruv, uv.x, uv.y, d))
    lignes.sort()
    print("UV", uvl.name)
    for k in range(0, len(lignes), max(1, len(lignes) // 25)):
        t, r, u, v, d = lignes[k]
        print(f"   theta={t:6.1f} r_uv={r:.4f} uv=({u:.3f},{v:.3f}) dir=({d.x:+.2f},{d.y:+.2f},{d.z:+.2f})")
ev.to_mesh_clear()
