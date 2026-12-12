"""Bibliothèque de poses du viewmodel MIASMA (#694, animations, étape A2) : espace caméra Roblox (X à droite, Y en haut,
-Z devant, FOV 90° vertical, 16:9), arme posée par son manche, deux bras fins résolus comme tools/anim/ThinArms.luau.

Repère de l'arme (miasma.json, Roblox) : origine = haut de la lame au milieu du manche, +Y vers le pommeau, pointe vers -Y,
face de l'œil vers +Z. Une pose = centre des prises (H), direction de la lame (b, du manche vers la pointe), direction
approximative de la face de l'œil (f), échelle de l'arme, prises de chaque main le long du manche, épaules facultatives.
"""

import json
import math
import os

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
MIASMA = json.load(open(os.path.join(HERE, "..", "roblox", "export", "miasma.json"), encoding="utf-8"))

ASPECT = 16 / 9
NEAR = 0.1
WIDTH = 0.85
ROUND = 0.08
UPPER, LOWER, HAND = 1.5, 2.9, 0.2
SHOULDER = {"Right": np.array([1.0, -1.5, 0.9]), "Left": np.array([-0.5, -1.7, -0.2])}
POLE = {"Right": np.array([0.7, -1.0, 0.3]), "Left": np.array([-0.7, -1.0, 0.3])}
MAX_REACH, MIN_REACH = 0.9, 0.35

REP = {k: np.array(v["roblox"], dtype=float) for k, v in MIASMA["reperes"].items()}
# Prises du viewmodel (repère de l'arme, Roblox) : main droite contre la lame, main gauche contre le pommeau, écartées de 1,26 (0,94 à l'échelle 0,75) : plus d'une
# section de bras (0,85) pour que les deux bouts d'avant-bras ne se fondent pas (les repères PriseBasse / PriseHaute ne
# sont qu'à 0,53 l'un de l'autre).
GRIP = {"Right": np.array([0.0, 0.12, 0.0]), "Left": np.array([0.0, 1.38, 0.0])}
# Regard modélisé de l'iris : centroïde de l'iris depuis PivotOeil, mesuré sur le maillage (oeil_debattement.py), 33°
# hors de la face. Depuis A3, le neutre de la pupille est recentré sur l'axe de la face (+Z de l'arme) par la rotation
# R0 du joint ; les poses expriment le regard par rapport à ce neutre, et le débattement mesuré est de ±35°.
IRIS_MODEL = np.array([-0.55, 0.044, 0.834]) / np.linalg.norm([-0.55, 0.044, 0.834])
IRIS_GAZE0 = np.array([0.0, 0.0, 1.0])
PUPIL_MAX = 35.0


# Cette méthode permet de calculer la rotation 3x3 qui amène une direction sur une autre (plus court chemin) lorsqu'on
# recentre ou oriente la pupille.
def rot_between(a, b):
    a, b = np.asarray(a, dtype=float) / np.linalg.norm(a), np.asarray(b, dtype=float) / np.linalg.norm(b)
    axis = np.cross(a, b)
    s, c = np.linalg.norm(axis), float(a.dot(b))
    if s < 1e-9:
        return np.eye(3)
    k = axis / s
    K = np.array([[0, -k[2], k[1]], [k[2], 0, -k[0]], [-k[1], k[0], 0]])
    return np.eye(3) + s * K + (1 - c) * K @ K


R0 = rot_between(IRIS_MODEL, IRIS_GAZE0)  # neutre recentré, appliqué avant toute rotation de regard


# Cette méthode permet de normaliser un vecteur lorsqu'on construit un repère.
def unit(v):
    v = np.asarray(v, dtype=float)
    return v / np.linalg.norm(v)


# Cette méthode permet de projeter un point de l'espace caméra sur l'écran (u, v dans 0..1, origine en haut à gauche)
# lorsqu'on mesure un cadrage ; renvoie aussi s'il est devant la caméra et dans l'image.
def project(p):
    depth = -p[2]
    if depth < NEAR:
        return 0.0, 0.0, False
    nx = p[0] / (depth * ASPECT)
    ny = p[1] / depth
    return float((nx + 1) / 2), float((1 - ny) / 2), bool(abs(nx) <= 1 and abs(ny) <= 1)


# Cette méthode permet de construire la matrice 4x4 de l'arme (repère arme → caméra) lorsqu'une pose donne le centre des
# prises, la direction de la lame, la face de l'œil et l'échelle.
def weapon_matrix(H, b, f, scale=1.0, grip_mid=None):
    yax = -unit(b)
    f = np.asarray(f, dtype=float)
    zax = unit(f - yax * f.dot(yax))
    xax = np.cross(yax, zax)
    R = np.column_stack([xax, yax, zax])
    gm = grip_mid if grip_mid is not None else (GRIP["Right"] + GRIP["Left"]) / 2
    t = np.asarray(H, dtype=float) - scale * R @ gm
    M = np.eye(4)
    M[:3, :3] = R * scale
    M[:3, 3] = t
    return M


# Cette méthode permet d'appliquer une matrice 4x4 à un point lorsqu'on passe du repère de l'arme à la caméra.
def apply(M, p):
    return M[:3, :3] @ np.asarray(p, dtype=float) + M[:3, 3]


# Cette méthode permet de placer le coude d'un bras à deux os lorsque l'épaule, le poignet et le côté du pli sont connus.
def elbow_of(shoulder, wrist, pole):
    to = wrist - shoulder
    d = np.linalg.norm(to)
    dr = to / d
    a = (UPPER**2 - LOWER**2 + d * d) / (2 * d)
    h = math.sqrt(max(UPPER**2 - a * a, 0.0))
    side = pole - dr * pole.dot(dr)
    if np.linalg.norm(side) < 1e-4:
        side = np.cross(dr, [0, 1, 0])
    return shoulder + dr * a + unit(side) * h


# Cette méthode permet de résoudre un bras dont le poignet doit tenir `wrist` lorsque l'épaule nominale est trop loin :
# l'épaule avance vers le poignet jusqu'à l'allonge maximale (comme follow_shoulder), sans monter ; renvoie le bras.
def solve_arm(side, wrist, shoulder=None, pole=None, forearm_dir=None):
    shoulder = np.array(SHOULDER[side] if shoulder is None else shoulder, dtype=float)
    pole = np.array(POLE[side] if pole is None else pole, dtype=float)
    wrist = np.asarray(wrist, dtype=float)
    nominal = shoulder.copy()
    if forearm_dir is not None:
        # avant-bras imposé (direction du poignet vers le coude) : le coude est au bout, l'épaule au point à 1,5 du coude
        # le plus proche de l'épaule nominale
        elbow = wrist + unit(forearm_dir) * LOWER
        shoulder = elbow + unit(nominal - elbow) * UPPER
    else:
        L = (UPPER + LOWER) * MAX_REACH
        to = wrist - shoulder
        d = np.linalg.norm(to)
        if d > L:
            shoulder = wrist - to / d * L
            if shoulder[1] > nominal[1]:
                shoulder[1] = nominal[1]
        elbow = elbow_of(shoulder, wrist, pole)
    reach = np.linalg.norm(wrist - shoulder) / (UPPER + LOWER)
    return {
        "side": side,
        "shoulder": shoulder,
        "elbow": elbow,
        "wrist": wrist,
        "reach": reach,
        "shoulder_shift": float(np.linalg.norm(shoulder - nominal)),
    }


# Cette méthode permet de résoudre un bras tendu (A5, arme lourde) : l'épaule est placée à l'allonge `reach` du
# poignet, dans la direction de l'épaule nominale, pour que le coude reste presque droit quelle que soit la pose.
def solve_arm_tendu(side, wrist, shoulder, reach=0.975, pole=None):
    wrist = np.asarray(wrist, dtype=float)
    nominal = np.asarray(shoulder, dtype=float)
    pole = np.array(POLE[side] if pole is None else pole, dtype=float)
    sh = wrist + unit(nominal - wrist) * (UPPER + LOWER) * reach
    elbow = elbow_of(sh, wrist, pole)
    return {"side": side, "shoulder": sh, "elbow": elbow, "wrist": wrist, "reach": reach, "tendu": True,
            "shoulder_shift": float(np.linalg.norm(sh - nominal))}


# Cette méthode permet de mesurer l'angle du coude (180° = bras droit) lorsqu'on contrôle que les bras restent tendus.
def elbow_angle(arm):
    a, b = arm["shoulder"] - arm["elbow"], arm["wrist"] - arm["elbow"]
    return math.degrees(math.acos(np.clip(a.dot(b) / (np.linalg.norm(a) * np.linalg.norm(b)), -1, 1)))


# Cette méthode permet de construire le repère d'un segment (Y vers le corps, X = axe du pli) comme ThinArms.frameOf
# lorsqu'on exporte les pièces d'un bras.
def frame_of(center, toward_body, bend):
    y = unit(toward_body)
    x = unit(bend - y * bend.dot(y))
    z = np.cross(x, y)
    M = np.eye(4)
    M[:3, :3] = np.column_stack([x, y, z])
    M[:3, 3] = center
    return M


# Cette méthode permet de calculer les pièces (bras, avant-bras) d'un bras résolu lorsqu'on rend la pose.
def arm_parts(arm):
    s, e, w = arm["shoulder"], arm["elbow"], arm["wrist"]
    bend = np.cross(e - s, w - e)
    if np.linalg.norm(bend) < 1e-4:
        bend = np.cross(POLE[arm["side"]], w - s)
    up_dir = unit(s - e)
    lo_dir = unit(e - w)
    up_bottom = e - up_dir * WIDTH / 2
    lo_top = e + lo_dir * WIDTH / 2
    return {
        "upper": (frame_of((s + up_bottom) / 2, up_dir, bend), np.linalg.norm(s - up_bottom)),
        "lower": (frame_of((w + lo_top) / 2, lo_dir, bend), np.linalg.norm(lo_top - w)),
    }


# Cette méthode permet de dire si un point d'une boîte est à l'écran (points le long des arêtes) lorsqu'on contrôle
# que le coude et le bras restent hors champ.
def box_on_screen(M, hx, hy, hz):
    corners = [apply(M, [sx * hx, sy * hy, sz * hz]) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
    for i in range(8):
        for j in range(i + 1, 8):
            if (i ^ j) in (1, 2, 4):
                for k in range(25):
                    if project(corners[i] + (corners[j] - corners[i]) * k / 24)[2]:
                        return True
    return False


# Cette méthode permet de vérifier un bras (allonge, coude et bras hors champ, distance à la caméra) lorsqu'on valide une
# pose ; renvoie la liste des défauts, comme ThinArms.check.
def check_arm(arm):
    out = []
    # A5 : pour l'arme lourde, le bras tendu est la pose voulue (contrôle neutralisé par arm["tendu"])
    if arm["reach"] > MAX_REACH + 1e-6 and not arm.get("tendu"):
        out.append(f"{arm['side']} : bras tendu ({arm['reach']:.2f})")
    if arm["reach"] < MIN_REACH:
        out.append(f"{arm['side']} : bras replié ({arm['reach']:.2f})")
    parts = arm_parts(arm)
    half = WIDTH / 2
    Mu, lu = parts["upper"]
    if box_on_screen(Mu, half, lu / 2, half):
        out.append(f"{arm['side']} : bras (épaule → coude) visible")
    cap = parts["lower"][0].copy()
    cap[:3, 3] = arm["elbow"]
    if box_on_screen(cap, half, half, half):
        out.append(f"{arm['side']} : coude visible")

    def cam_dist(a, b):
        ab = b - a
        t = np.clip(-a.dot(ab) / max(ab.dot(ab), 1e-9), 0, 1)
        return np.linalg.norm(a + ab * t)

    clear = min(cam_dist(arm["wrist"], arm["elbow"]), cam_dist(arm["elbow"], arm["shoulder"]))
    if clear < half * math.sqrt(2) + NEAR:
        out.append(f"{arm['side']} : bras contre la caméra ({clear:.2f})")
    return out


# Cette méthode permet de mesurer la largeur apparente de l'avant-bras (fraction de la largeur d'écran) comme
# ThinArms.apparentWidth lorsqu'on contrôle qu'il ne forme pas un bloc ; None si le poignet est hors champ.
def apparent_width(arm):
    if not project(arm["wrist"])[2]:
        return None
    last = 0.0
    for i in range(201):
        t = i / 200
        if not project(arm["wrist"] + (arm["elbow"] - arm["wrist"]) * t)[2]:
            break
        last = t
    mid = arm["wrist"] + (arm["elbow"] - arm["wrist"]) * last / 2
    M = arm_parts(arm)["lower"][0]
    R = M[:3, :3]

    def px(p):
        u, v, _ = project(p)
        return np.array([u * 1280, v * 720])

    axis = unit(px(mid + R[:, 1] * 0.01) - px(mid))
    normal = np.array([-axis[1], axis[0]])
    inner = WIDTH / 2 - ROUND
    vals = []
    for sx in (-1, 1):
        for sz in (-1, 1):
            for k in range(9):
                a = k / 8 * math.pi / 2
                p = mid + R[:, 0] * sx * (inner + ROUND * math.cos(a)) + R[:, 2] * sz * (inner + ROUND * math.sin(a))
                vals.append(px(p).dot(normal))
    return (max(vals) - min(vals)) / 1280


# Cette méthode permet de tourner la pupille (iris + cornée, autour de PivotOeil) vers une cible de l'espace caméra
# lorsqu'une pose demande que l'œil regarde le joueur ou ailleurs ; angle borné au débattement (35°), compté depuis le
# neutre recentré. Renvoie la rotation 3x3 dans le repère de l'arme (à composer avec R0) et l'angle demandé.
def pupil_rotation(M, target_cam=None, offset_deg=None):
    R = M[:3, :3] / np.linalg.norm(M[:3, 0])
    if offset_deg is not None:
        yaw, pitch = map(math.radians, offset_deg)
        cy, sy, cp, sp = math.cos(yaw), math.sin(yaw), math.cos(pitch), math.sin(pitch)
        Ry = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
        Rx = np.array([[1, 0, 0], [0, cp, -sp], [0, sp, cp]])
        return Ry @ Rx, math.degrees(math.acos(np.clip((Ry @ Rx)[2, 2], -1, 1)))
    pivot_cam = apply(M, REP["PivotOeil"])
    want = unit(R.T @ (np.asarray(target_cam, dtype=float) - pivot_cam))
    g0 = IRIS_GAZE0
    axis = np.cross(g0, want)
    ang = math.atan2(np.linalg.norm(axis), g0.dot(want))
    asked = math.degrees(ang)
    if np.linalg.norm(axis) < 1e-9:
        return np.eye(3), 0.0
    ang = min(ang, math.radians(PUPIL_MAX))
    k = unit(axis)
    K = np.array([[0, -k[2], k[1]], [k[2], 0, -k[0]], [-k[1], k[0], 0]])
    return np.eye(3) + math.sin(ang) * K + (1 - math.cos(ang)) * K @ K, asked


# Cette méthode permet de tourner la face de l'œil autour de l'axe de la lame d'un angle donné (degrés) lorsqu'une
# variante ne diffère que par le roulis.
def roll_face(b, f, deg):
    y = -unit(b)
    f = unit(np.asarray(f, dtype=float) - y * np.dot(f, y))
    x = np.cross(y, f)
    a = math.radians(deg)
    return f * math.cos(a) + x * math.sin(a)


# Cette méthode permet de choisir le roulis de la lame autour de son axe qui tourne le regard de l'œil au repos
# (IRIS_GAZE0, 33° hors de la face) au plus près de la caméra, lorsqu'une pose veut l'œil tourné vers le joueur ;
# `roll` (degrés) décale ensuite ce roulis.
def gaze_face(H, b, scale, roll):
    y = -unit(b)
    ref = np.array([0.0, 0.0, 1.0]) if abs(y[2]) < 0.9 else np.array([1.0, 0.0, 0.0])
    z1 = unit(ref - y * ref.dot(y))
    x1 = np.cross(y, z1)
    best, best_f = -2, z1
    for k in range(360):
        a = math.radians(k)
        f = z1 * math.cos(a) + x1 * math.sin(a)
        M = weapon_matrix(H, b, f, scale)
        R = M[:3, :3] / scale
        eye = apply(M, REP["PivotOeil"])
        score = (R @ IRIS_GAZE0).dot(unit(-eye))
        if score > best:
            best, best_f = score, f
    return roll_face(b, best_f, roll) if roll else best_f


# Cette méthode permet de chercher, quand l'épaule nominale donne un coude ou un bras à l'écran, la plus petite
# avancée ou montée de l'épaule (et l'orientation du pli) qui tient la pose sans défaut ; avant-bras le moins large.
def search_shoulder(side, wrist):
    nominal = SHOULDER[side]
    best = None
    sx = 1 if side == "Right" else -1
    for dy in np.arange(0, 1.51, 0.5):
        for dx in np.arange(-2.5, 1.01, 0.5):
            for dz in np.arange(-0.75, 0.76, 0.5):
                sh = nominal + np.array([sx * dx, dy, dz])
                for pole in (POLE[side], np.array([sx * 1.0, 0.0, 0.3]), np.array([sx * 1.0, 0.5, 0.0])):
                    arm = solve_arm(side, wrist, sh, pole)
                    arm["shoulder_shift"] = float(np.linalg.norm(sh - nominal))
                    if check_arm(arm):
                        continue
                    w = apparent_width(arm) or 0.0
                    cost = arm["shoulder_shift"] + 20 * max(0.0, w - 0.13)
                    if best is None or cost < best[0]:
                        best = (cost, arm)
    return best[1] if best else None


# Cette méthode permet de calculer une pose complète (arme, bras, pupille, contrôles) lorsqu'on rend une planche ;
# `spec` = dict avec H, b, f, scale, et en option shoulders, poles, forearm dirs, gaze.
def build_pose(spec):
    f = spec.get("f", "gaze")
    if isinstance(f, str):
        f = gaze_face(spec["H"], spec["b"], spec.get("scale", 1.0), spec.get("roll", 0.0))
    elif spec.get("roll"):
        f = roll_face(spec["b"], f, spec["roll"])
    M = weapon_matrix(spec["H"], spec["b"], f, spec.get("scale", 1.0))
    arms = {}
    for side in ("Right", "Left"):
        if spec.get("hide_" + side):
            continue
        wrist = apply(M, spec.get("grip_" + side, GRIP[side]))
        arm = solve_arm(
            side,
            wrist,
            (spec.get("shoulders") or {}).get(side),
            (spec.get("poles") or {}).get(side),
            (spec.get("forearm") or {}).get(side),
        )
        if check_arm(arm) and not spec.get("shoulders"):
            arm = search_shoulder(side, wrist) or arm
        arms[side] = arm
    gaze = spec.get("gaze", "camera")
    if gaze == "camera":
        P, asked = pupil_rotation(M, target_cam=[0, 0, 0])
    elif isinstance(gaze, (list, tuple)) and len(gaze) == 2:
        P, asked = pupil_rotation(M, offset_deg=gaze)
    else:
        P, asked = pupil_rotation(M, target_cam=gaze)
    defects = []
    widths = {}
    for side, arm in arms.items():
        defects += check_arm(arm)
        widths[side] = apparent_width(arm)
    R = M[:3, :3] / spec.get("scale", 1.0)
    face_cam = unit(R[:, 2])
    eye = apply(M, REP["OeilCentre"])
    to_cam = unit(-eye)
    return {
        "M": M,
        "arms": arms,
        "pupil": P @ R0,
        "pupil_asked_deg": asked,
        "defects": defects,
        "arm_width": widths,
        "eye_uv": project(eye),
        "eye_facing": float(face_cam.dot(to_cam)),  # 1 = œil face à la caméra, < 0 = face cachée
        "tip_uv": project(apply(M, REP["Pointe"])),
        "grip_uv": {s: project(a["wrist"]) for s, a in arms.items()},
    }


# Cette méthode permet de sérialiser une pose calculée (matrices en listes) lorsqu'on l'envoie à Blender ou à Studio.
def to_json(name, spec, pose):
    arms = {}
    for side, arm in pose["arms"].items():
        parts = arm_parts(arm)
        arms[side] = {
            "upper": parts["upper"][0].tolist(),
            "upper_len": float(parts["upper"][1]),
            "lower": parts["lower"][0].tolist(),
            "lower_len": float(parts["lower"][1]),
            "shoulder_shift": arm["shoulder_shift"],
            "reach": float(arm["reach"]),
        }
    cam = None
    if spec.get("cam_view"):
        # caméra externe : regarde le milieu des deux poignets depuis un décalage (espace caméra du jeu)
        target = sum(a["wrist"] for a in pose["arms"].values()) / max(len(pose["arms"]), 1)
        eye = target + np.asarray(spec["cam_view"], dtype=float)
        back = unit(eye - target)
        right = unit(np.cross([0, 0, -1] if abs(back[1]) > 0.8 else [0, 1, 0], back))
        up = np.cross(back, right)
        C = np.eye(4)
        C[:3, :3] = np.column_stack([right, up, back])
        C[:3, 3] = eye
        cam = C.tolist()
    return {
        "name": name,
        "cam": cam,
        "M": pose["M"].tolist(),
        "scale": spec.get("scale", 1.0),
        "pupil": pose["pupil"].tolist(),
        "arms": arms,
        "meta": {k: v for k, v in spec.items() if k in ("track", "t", "label", "source", "note")},
        "checks": {
            "defects": pose["defects"],
            "arm_width": pose["arm_width"],
            "eye_uv": pose["eye_uv"],
            "eye_facing": pose["eye_facing"],
            "tip_uv": pose["tip_uv"],
            "pupil_asked_deg": pose["pupil_asked_deg"],
        },
    }
