# Jonction (#694) reprise 7 : sillons creusés dans la souche depuis la session Blender (MCP), courbes dans
# sillons_souche.json, sillons_tronc.json, sillons_dos.json (coordonnées X, Z du monde).
import bpy, numpy as np
from mathutils import kdtree
# Cette méthode permet de lisser une polyligne posée à la main en courbe de Catmull-Rom (n points par segment).
def cr(pts,n=12):
    p=np.array(pts,float); p=np.vstack([2*p[0]-p[1],p,2*p[-1]-p[-2]]); out=[]
    for i in range(1,len(p)-2):
        p0,p1,p2,p3=p[i-1:i+3]
        for t in np.linspace(0,1,n,endpoint=False):
            out.append(0.5*((2*p1)+(-p0+p2)*t+(2*p0-5*p1+4*p2-p3)*t*t+(-p0+3*p1-3*p2+p3)*t**3))
    out.append(p[-2]); return np.array(out)
# Cette méthode permet de mesurer la distance de chaque point (X, Z) au segment AB.
def dseg(P,A,B):
    AB=B-A; t=np.clip(((P-A)@AB)/(AB@AB),0,1); return np.linalg.norm(P-(A+t[:,None]*AB),axis=1)
# Cette méthode permet de creuser des sillons le long de courbes (X, Z) posées sur la vue de face, profondeur 50 % du
# relief local, avec un bourrelet de crête de chaque côté, puis un lissage très léger limité au sillon.
def creuser(courbes, hw=0.0115, k=0.5, dmin=0.012, dmax=0.05, ymax=-0.08, tap=0.0, dos=False):
    R=bpy.data.objects["Racines"]; me=R.data
    V=np.array([v.co[:] for v in me.vertices]); N=np.array([v.normal[:] for v in me.vertices])
    x,y,z=V.T; rho=np.hypot(x,y)
    sy=-1.0 if dos else 1.0
    rel=np.clip(np.where(z<0.03,-sy*y-0.10,rho-0.168),0,0.12)
    front=(sy*N[:,1]<-0.3)&(sy*y<ymax)
    P=V[:,[0,2]]
    disp=np.zeros(len(V)); bump=np.zeros(len(V)); grp=np.zeros(len(V),bool); prof=[]
    for pts in courbes:
        pts=cr(pts); d=np.full(len(V),9.); tt=np.zeros(len(V))
        L=np.r_[0,np.cumsum(np.linalg.norm(np.diff(pts,axis=0),axis=1))]
        for i,(a,b) in enumerate(zip(pts[:-1],pts[1:])):
            di=dseg(P,a,b); AB=b-a; ti=np.clip(((P-a)@AB)/(AB@AB),0,1)
            better=di<d; d=np.where(better,di,d); tt=np.where(better,(L[i]+ti*(L[i+1]-L[i]))/L[-1],tt)
        e=np.clip(np.minimum(tt,1-tt)/max(tap,1e-6),0,1) if tap>0 else np.ones(len(V)); f=e*e*(3-2*e)
        hwv=hw*(0.35+0.65*f)
        m=front&(d<hwv); dep0=np.clip(k*rel,dmin,dmax)*f
        disp[m]=np.maximum(disp[m],dep0[m]*(1-(d[m]/hwv[m])**2))
        prof+=list(dep0[front&(d<0.3*hw)&(f>0.99)])
        mb=front&(d>=hwv)&(d<2.4*hwv)
        bump[mb]=np.maximum(bump[mb],0.22*dep0[mb]*np.sin(np.pi*(d[mb]-hwv[mb])/(1.4*hwv[mb])))
        grp|=front&(d<1.3*hwv)
    bump[disp>0]=0
    sel=np.nonzero((disp>0)|(bump>0))[0]
    kd=kdtree.KDTree(len(V))
    for i,c in enumerate(V): kd.insert(c,i)
    kd.balance()
    Ns=N.copy()
    for i in sel:
        acc=np.zeros(3)
        for co,j,dd in kd.find_range(V[i],0.018): acc+=N[j]
        Ns[i]=acc/np.linalg.norm(acc)
    V2=V-Ns*(disp-bump)[:,None]
    me.vertices.foreach_set("co",V2.ravel()); me.update()
    vg=R.vertex_groups.get("sillons_tmp") or R.vertex_groups.new(name="sillons_tmp")
    vg.remove(list(range(len(V))))
    vg.add([int(i) for i in np.nonzero(grp)[0]],1.0,"REPLACE")
    mo=R.modifiers.new("lap","LAPLACIANSMOOTH"); mo.vertex_group="sillons_tmp"; mo.lambda_factor=0.3; mo.iterations=2
    bpy.context.view_layer.objects.active=R
    with bpy.context.temp_override(object=R): bpy.ops.object.modifier_apply(modifier="lap")
    return float(np.median(prof)) if prof else 0.0
