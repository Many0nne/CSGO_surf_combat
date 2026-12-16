
import bpy, bmesh, math
from mathutils import Vector
# Cette méthode permet de construire un emporte-pièce en amande (pointes aux deux bouts) traversant la souche de face,
# centré en (cx, cz), largeur w, hauteur h, incliné de ang degrés (positif : le haut penche vers +X).
def amande(nom, cx, cz, w, h, ang, y0=-0.42, y1=-0.095, n=48):
    bm=bmesh.new(); a=math.radians(ang); ring0=[]; ring1=[]
    for i in range(n):
        t=2*math.pi*i/n; s=math.cos(t); side=1 if math.sin(t)>=0 else -1
        lx=side*(w/2)*(1-s*s)**0.9; lz=s*h/2
        X=cx+lx*math.cos(a)+lz*math.sin(a); Z=cz-lx*math.sin(a)+lz*math.cos(a)
        ring0.append(bm.verts.new((X,y0,Z))); ring1.append(bm.verts.new((X,y1,Z)))
    bm.faces.new(ring0[::-1]); bm.faces.new(ring1)
    for i in range(n):
        j=(i+1)%n; bm.faces.new((ring0[i],ring0[j],ring1[j],ring1[i]))
    me=bpy.data.meshes.new(nom); bm.normal_update(); bm.to_mesh(me); bm.free()
    bm2=bmesh.new(); bm2.from_mesh(me); bmesh.ops.recalc_face_normals(bm2,faces=bm2.faces); bm2.to_mesh(me); bm2.free()
    ob=bpy.data.objects.new(nom,me); bpy.context.scene.collection.objects.link(ob); return ob
# Cette méthode permet de soustraire un emporte-pièce de la souche (booléen exact) puis de le supprimer.
def soustraire(ob):
    R=bpy.data.objects["Racines"]
    m=R.modifiers.new("b","BOOLEAN"); m.operation="DIFFERENCE"; m.solver="EXACT"; m.object=ob
    bpy.context.view_layer.objects.active=R
    with bpy.context.temp_override(object=R): bpy.ops.object.modifier_apply(modifier="b")
    bpy.data.objects.remove(ob)
