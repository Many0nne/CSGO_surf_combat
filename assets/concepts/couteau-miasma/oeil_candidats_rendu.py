# Cette méthode permet de rendre un œil candidat de face et en 3/4, globe ramené à R = 1 et pupille vers la caméra,
# lorsqu'on compare les candidats au recadrage de la référence.
# blender -b --factory-startup --disable-autoexec --python oeil_candidats_rendu.py -- <dossier_script> <lettre> <fichier.blend>
import math
import os
import sys
import time

import bpy
from mathutils import Matrix, Vector

args = sys.argv[sys.argv.index("--") + 1 :]
RACINE, LETTRE, SOURCE = args[0], args[1], args[2]
SORTIE = os.path.join(RACINE, "controle")
TAILLE = int(os.environ.get("OEIL_RES", "480"))
ECH = int(os.environ.get("OEIL_ECH", "96"))
FRACTION = 0.82  # diamètre du globe / largeur du cadre, mesuré sur le recadrage ×4 (395 px sur 480)
COTE = float(os.environ.get("OEIL_COTE", "1"))  # 1 : lumière principale en haut à droite (reflet de la référence)


# Cette méthode permet de vider la scène d'usine lorsqu'on part d'un fichier propre.
def vider():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)


# Cette méthode permet d'ajouter au fichier courant tous les objets maillage et vides du .blend candidat (sans lumières
# ni caméras), et de neutraliser les images manquantes qui rendraient en magenta.
def importer():
    with bpy.data.libraries.load(SOURCE, link=False) as (src, dst):
        dst.objects = list(src.objects)
    objs = [o for o in dst.objects if o is not None and o.type in {"MESH", "EMPTY"}]
    for o in objs:
        bpy.context.scene.collection.objects.link(o)
    manquantes = []
    for m in bpy.data.materials:
        if not m.node_tree:
            continue
        for n in list(m.node_tree.nodes):
            if n.type == "TEX_IMAGE" and n.image and not n.image.packed_file and n.image.size[0] == 0:
                manquantes.append(f"{m.name}:{n.image.name}")
                for l in list(n.outputs[0].links):
                    m.node_tree.links.remove(l)
    return objs, manquantes


# Cette méthode permet de trouver l'axe de la pupille (côté le plus bombé de la boîte englobante) et le centre du globe
# lorsqu'on recadre un modèle d'orientation et d'échelle inconnues.
def repere(objs):
    pts = []
    dg = bpy.context.evaluated_depsgraph_get()
    for o in objs:
        if o.type != "MESH":
            continue
        ev = o.evaluated_get(dg)
        me = ev.to_mesh()
        pts += [ev.matrix_world @ v.co for v in me.vertices]
        ev.to_mesh_clear()
    mn = Vector([min(p[i] for p in pts) for i in range(3)])
    mx = Vector([max(p[i] for p in pts) for i in range(3)])
    dims = mx - mn
    force = os.environ.get("OEIL_AVANT")  # ex. "+Z", "-Y" : axe de la pupille donné à la main
    axe = "XYZ".index(force[1]) if force else max(range(3), key=lambda i: dims[i])
    autres = [i for i in range(3) if i != axe]
    r = max(dims[i] for i in autres) / 2
    centre = (mn + mx) / 2

    # Cette méthode permet de mesurer le rayon de la calotte à une profondeur fixe depuis un bout de l'axe : la cornée,
    # plus bombée, donne une calotte plus étroite que l'arrière du globe.
    def calotte(bout):
        prof = 0.15 * r
        sel = [p for p in pts if abs(p[axe] - bout) <= prof]
        return max(math.hypot(*(p[i] - centre[i] for i in autres)) for p in sel)

    if force:
        signe = 1 if force[0] == "+" else -1
    else:
        signe = 1 if calotte(mx[axe]) < calotte(mn[axe]) else -1
    centre[axe] = (mn[axe] + r) if signe > 0 else (mx[axe] - r)
    if os.environ.get("OEIL_DEMI") == "1":
        # demi-sphère posée (étape 2) : le centre de la sphère est sur la base plane, à l'opposé de la pupille
        centre[axe] = mn[axe] if signe > 0 else mx[axe]
    avant = Vector((0, 0, 0))
    avant[axe] = signe
    return centre, r, avant, dims


# Cette méthode permet de placer tous les objets sous un vide normalisé (centre à l'origine, R = 1, pupille vers −Y).
def normaliser(objs, centre, r, avant):
    pivot = bpy.data.objects.new("Normalise", None)
    bpy.context.scene.collection.objects.link(pivot)
    rot = avant.rotation_difference(Vector((0, -1, 0))).to_matrix().to_4x4()
    m = rot @ Matrix.Scale(1 / r, 4) @ Matrix.Translation(-centre)
    for o in objs:
        if o.parent is None:
            o.parent = pivot
    pivot.matrix_world = m


# Cette méthode permet de poser lumières, fond et caméra orthographique cadrant le globe comme sur le recadrage.
def eclairer():
    sc = bpy.context.scene
    w = sc.world or bpy.data.worlds.new("W")
    sc.world = w
    w.use_nodes = True
    bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[0].default_value = (0.09, 0.045, 0.04, 1)
    bg.inputs[1].default_value = 0.6

    # Cette méthode permet d'ajouter une lampe de surface orientée vers l'origine.
    def lampe(nom, pos, energie, taille, forme="RECTANGLE", tx=1.0):
        d = bpy.data.lights.new(nom, "AREA")
        d.energy = energie
        d.shape = forme
        d.size = taille
        d.size_y = taille * tx
        o = bpy.data.objects.new(nom, d)
        o.location = pos
        o.rotation_euler = (Vector((0, 0, 0)) - Vector(pos)).to_track_quat("-Z", "Y").to_euler()
        sc.collection.objects.link(o)

    lampe("Fenetre", (2.2 * COTE, -4.0, 2.6), 900, 1.0, tx=1.3)
    lampe("Remplissage", (-3.5 * COTE, -3.0, -0.5), 140, 3.0)
    lampe("Contre", (0.0, 3.0, 3.0), 120, 2.0)

    cam_d = bpy.data.cameras.new("Cam")
    cam_d.type = "ORTHO"
    cam_d.ortho_scale = 2 / FRACTION
    cam = bpy.data.objects.new("Cam", cam_d)
    sc.collection.objects.link(cam)
    sc.camera = cam
    sc.render.engine = "CYCLES"
    sc.cycles.samples = ECH
    sc.cycles.use_denoising = True
    sc.render.resolution_x = sc.render.resolution_y = TAILLE
    sc.render.film_transparent = False
    sc.view_settings.view_transform = "AgX"
    return cam


# Cette méthode permet de placer la caméra à une direction donnée (azimut, élévation en degrés) visant l'origine.
def viser(cam, az, el):
    a, e = math.radians(az), math.radians(el)
    pos = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e))) * 10
    cam.location = pos
    cam.rotation_euler = (-pos).to_track_quat("-Z", "Y").to_euler()


vider()
objs, manquantes = importer()
centre, r, avant, dims = repere(objs)
normaliser(objs, centre, r, avant)
cam = eclairer()
print(f"OEIL {LETTRE} r={r:.5f} avant={tuple(avant)} dims={tuple(round(d, 5) for d in dims)} manquantes={manquantes}")
for nom, az, el in (("face", 0, 0), ("34", -35, 15)):
    viser(cam, az, el)
    bpy.context.scene.render.filepath = os.path.join(SORTIE, f"oeil1_{LETTRE}_{nom}.png")
    t = time.time()
    bpy.ops.render.render(write_still=True)
    print(f"OEIL {LETTRE} {nom} {time.time() - t:.1f} s")
