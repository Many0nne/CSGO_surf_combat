# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Mouvement des pistes MIASMA (#694, A3) : clés de l'arme → images à 30 i/s, bras résolus image par image, pupille.

L'arme d'abord : chaque clé pose l'arme en 6 degrés de liberté (centre des prises H, direction de la lame, face) ; la
position est interpolée par PCHIP (monotone, sans dépassement entre deux clés), l'orientation par PCHIP sur le vecteur de
rotation relatif au repos (continuité de signe forcée), les épaules et le côté du pli des coudes aussi. Les bras sont
ensuite résolus à chaque image sur les prises (IK de ThinArms), puis la pupille : hors attaque elle regarde le joueur
(la caméra), pendant une attaque elle se jette vers la cible (poids `regard`) et revient en retard sur la lame.

Contrôles (motion_report) : vitesse de la pointe et vitesse angulaire de l'arme par image, images de frappe, part de la
récupération, vitesse nulle au milieu d'un geste, sauts d'orientation, rotation de l'avant-bras par image, angle
avant-bras / manche, défauts `check`, angle demandé à la pupille.

Usage : uv run motion.py <specs_a3.py> <dossier_sortie> [piste ...]
"""

import importlib.util
import json
import math
import os
import sys

import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.spatial.transform import Rotation

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pose_lib as pl  # noqa: E402

FPS = 30


# Cette méthode permet de résoudre une clé (face « gaze » comprise) en matrice d'arme, rotation et bras lorsqu'on
# prépare l'interpolation d'une piste.
def solve_key(spec):
    f = spec.get("f", "gaze")
    scale = spec.get("scale", 1.0)
    if isinstance(f, str):
        f = pl.gaze_face(spec["H"], spec["b"], scale, spec.get("roll", 0.0))
    elif spec.get("roll"):
        f = pl.roll_face(spec["b"], f, spec["roll"])
    M = pl.weapon_matrix(spec["H"], spec["b"], f, scale)
    pose = pl.build_pose({**spec, "f": f})
    R = M[:3, :3] / scale
    return {"M": M, "R": R, "H": np.asarray(spec["H"], float), "scale": scale, "arms": pose["arms"]}


# Cette méthode permet d'interpoler une suite de valeurs (temps, vecteurs) par PCHIP lorsqu'on échantillonne une piste.
def pchip(ts, values, t):
    values = np.asarray(values, dtype=float)
    if len(ts) == 1:
        return np.repeat(values[:1], len(t), axis=0)
    return PchipInterpolator(ts, values, axis=0)(t)


# Cette méthode permet d'interpoler les orientations des clés (rotations relatives à la première) sans retournement :
# chaque vecteur de rotation est pris au plus près du précédent avant l'interpolation.
def interp_rotations(ts, Rs, t):
    ref = Rotation.from_matrix(Rs[0])
    vecs = []
    for R in Rs:
        v = (ref.inv() * Rotation.from_matrix(R)).as_rotvec()
        if vecs:
            n = np.linalg.norm(v)
            if n > 1e-9:
                alt = v - v / n * 2 * math.pi  # même rotation, autre représentant
                if np.linalg.norm(alt - vecs[-1]) < np.linalg.norm(v - vecs[-1]):
                    v = alt
        vecs.append(v)
    out = pchip(ts, vecs, t)
    return [(ref * Rotation.from_rotvec(v)).as_matrix() for v in out]


# Cette méthode permet de calculer la rotation de la pupille (repère de l'arme, neutre recentré) qui regarde une direction
# de l'espace caméra, bornée au débattement ; renvoie la rotation à appliquer au joint et l'angle demandé.
def pupil_toward(R, eye_cam, direction_cam):
    want = pl.unit(R.T @ direction_cam)
    axis = np.cross(pl.IRIS_GAZE0, want)
    ang = math.atan2(np.linalg.norm(axis), pl.IRIS_GAZE0.dot(want))
    asked = math.degrees(ang)
    lim = min(ang, math.radians(pl.PUPIL_MAX))
    if np.linalg.norm(axis) < 1e-9:
        P = np.eye(3)
    else:
        P = Rotation.from_rotvec(pl.unit(axis) * lim).as_matrix()
    return P @ pl.R0, asked


# Cette méthode permet de calculer la transformation du corps (inclinaison autour de l'axe de visée, autour d'un pivot
# sous la caméra, tangage autour d'un pivot près de la caméra, puis translation) lorsqu'une image A4 fait suivre le
# coup à tout le viewmodel (bras, épaules, arme) ; corps = (roulis, dx, dy, dz[, tangage]).
def body_transform(corps):
    roll, dx, dy, dz = corps[:4]
    pitch = corps[4] if len(corps) > 4 else 0.0
    pivot = np.array([0.0, -2.0, -1.0])
    Rz = Rotation.from_euler("z", roll, degrees=True).as_matrix()
    # tangage (A4 bis) : tout le viewmodel tourne autour d'un pivot près de la caméra, comme la tête qui plonge
    # (positif : ce qui est devant et bas remonte dans l'image) ou se cambre (négatif : ce qui est au-dessus descend)
    pivot_p = np.array([0.0, 0.0, 0.5])
    Rx = Rotation.from_euler("x", pitch, degrees=True).as_matrix()
    T = np.eye(4)
    T[:3, :3] = Rx @ Rz
    T[:3, 3] = Rx @ (pivot - Rz @ pivot - pivot_p) + pivot_p + np.array([dx, dy, dz])
    return T


# Cette méthode permet de construire une piste donnée image par image (A4 : une clé à chaque image, aucune pose
# fabriquée par interpolation) : centre des prises, orientation et corps de chaque image ; bras résolus sur les épaules
# nominales entraînées par le corps, pupille selon la règle de regard.
def build_frames_track(track):
    scale = track.get("scale", 1.0)
    grips = track["grips"]
    regard = track.get("regard", lambda tt: 0.0)
    cible = np.asarray(track.get("cible", [0, 0, -6]), dtype=float)
    gm = (pl.GRIP["Right"] + pl.GRIP["Left"]) / 2
    frames = []
    for i, fr in enumerate(track["frames"]):
        t = i / FPS
        R = np.asarray(fr["R"], dtype=float)
        T = body_transform(fr.get("corps", (0, 0, 0, 0)))
        V = np.eye(4)
        if fr.get("vue") is not None:
            # A6 : la vue tourne avec le buste (lacet, roulis en degrés) ; le viewmodel est donné dans le monde, on le
            # ramène dans l'espace de la caméra tournée, et le rendu tourne la caméra (studio_poses.luau, champ « vue »)
            # (lacet, roulis[, tangage]) en degrés ; A7 ajoute le tangage (la vue plonge ou se relève)
            yaw, roll, pitch = (list(fr["vue"]) + [0.0])[:3]
            V[:3, :3] = Rotation.from_euler("yxz", [yaw, pitch, roll], degrees=True).as_matrix()
            if not track.get("vue_camera"):  # A7 : viewmodel donné dans l'espace de la caméra, la vue ne fait que tourner le décor
                T = np.linalg.inv(V) @ T
        M = np.eye(4)
        M[:3, :3] = R * scale
        M[:3, 3] = np.asarray(fr["H"], dtype=float) - scale * R @ gm
        M = T @ M
        Rw = M[:3, :3] / scale
        arms = {}
        for side in ("Right", "Left"):
            wrist = pl.apply(M, grips[side])
            sh = T[:3, :3] @ np.asarray(fr.get("epaules", track.get("epaules", pl.SHOULDER))[side], float) + T[:3, 3]
            if track.get("avant_bras_lame") is not None:
                # A5 variante : l'avant-bras prolonge la lame (vers le pommeau), mélangé à la direction de l'épaule
                sh0 = T[:3, :3] @ pl.SHOULDER[side] + T[:3, 3]
                fdir = pl.unit(track["avant_bras_lame"] * Rw[:, 1] + pl.unit(sh0 - wrist))
                arm = pl.solve_arm(side, wrist, sh0, pl.POLE[side], fdir)
            elif track.get("bras_tendus"):
                # A5 : bras tendus par le poids de l'arme, épaule tirée vers le poignet (coude presque droit)
                arm = pl.solve_arm_tendu(side, wrist, sh, track["bras_tendus"])
            else:
                # H2 : « poles » d'une image (direction des coudes), sinon celle du rig
                pole = np.asarray(fr["poles"][side], float) if fr.get("poles") else pl.POLE[side]
                arm = pl.solve_arm(side, wrist, sh, pole)
                # H1 : « coudes_visibles » garde les épaules données même si un coude entre dans le cadre (bras levés
                # au-dessus de la tête) ; sinon, recherche d'une épaule sans défaut
                if pl.check_arm(arm) and not track.get("coudes_visibles"):
                    arm = pl.search_shoulder(side, wrist) or arm
            arms[side] = arm
        eye = pl.apply(M, pl.REP["PivotOeil"])
        w = float(np.clip(regard(t), 0, 1))
        d = pl.unit((1 - w) * pl.unit(-eye) + w * pl.unit(cible - eye))
        P, asked = pupil_toward(Rw, eye, d)
        frames.append({"t": t, "M": M, "R": Rw, "vue": V, "arms": arms, "pupil": P, "asked": asked, "w": w,
                       "corps": T[:3, 3].copy(), "H": M[:3, :3] @ gm + M[:3, 3],
                       "corps_rot": math.degrees(Rotation.from_matrix(T[:3, :3]).magnitude())})
    return frames


# Cette méthode permet de mesurer, image par image, si la lame tranche avec le fil (A4) : angle entre la vitesse du
# centre de la lame et le plan de la lame (0 = la lame avance dans son plan), fil en tête (la vitesse va vers le bord
# -X), vitesse de la pointe et des mains (studs/s), déplacement du corps.
def tranche_report(frames, fil_sign=-1.0):
    centre = np.array([0.0, -2.9, 0.0])
    rows = []
    for i in range(1, len(frames)):
        a, b = frames[i - 1], frames[i]
        c0, c1 = pl.apply(a["M"], centre), pl.apply(b["M"], centre)
        v = (c1 - c0) * FPS
        sp = float(np.linalg.norm(v))
        R = b["R"]
        if sp > 1e-6:
            ang = math.degrees(math.asin(min(1.0, abs(v.dot(R[:, 2])) / sp)))
            fil = bool(v.dot(fil_sign * R[:, 0]) > 0)
        else:
            ang, fil = 0.0, True
        tip = float(np.linalg.norm(pl.apply(b["M"], pl.REP["Pointe"]) - pl.apply(a["M"], pl.REP["Pointe"])) * FPS)
        hands = float(np.linalg.norm(b.get("H", c1) - a.get("H", c0)) * FPS)
        rows.append({"image": i, "v_centre": round(sp, 1), "angle_plan": round(ang, 1), "fil_en_tete": fil,
                     "v_pointe": round(tip, 1), "v_mains": round(hands, 1),
                     "corps": [round(float(x), 3) for x in b.get("corps", np.zeros(3))],
                     "corps_rot_deg": round(float(b.get("corps_rot", 0.0)), 1)})
    return rows


# Cette méthode permet de construire toutes les images d'une piste (arme, bras, pupille) à partir de ses clés.
def build_track(track):
    if "frames" in track:
        return build_frames_track(track)
    keys = track["keys"]
    ts = np.array([k["t"] for k in keys])
    n = int(round(track["duree"] * FPS)) + 1
    t = np.arange(n) / FPS
    solved = [solve_key(k) for k in keys]
    H = pchip(ts, [s["H"] for s in solved], t)
    Rs = interp_rotations(ts, [s["R"] for s in solved], t)
    scale = keys[0].get("scale", 1.0)
    shoulders, poles, grips = {}, {}, {}
    for side in ("Right", "Left"):
        sh = []
        for s in solved:
            a = s["arms"].get(side)
            sh.append(a["shoulder"] if a else pl.SHOULDER[side])
        shoulders[side] = pchip(ts, sh, t)
        poles[side] = np.repeat(pl.POLE[side][None, :], n, axis=0)
        grips[side] = pchip(ts, [k.get("grip_" + side, pl.GRIP[side]) for k in keys], t)
    hide = {side: pchip(ts, [1.0 if k.get("hide_" + side) else 0.0 for k in keys], t) for side in ("Right", "Left")}
    extra = {side: pchip(ts, [k.get("decal_" + side, [0, 0, 0]) for k in keys], t) for side in ("Right", "Left")}
    regard = track.get("regard", lambda tt: 0.0)
    cible = np.asarray(track.get("cible", [0, 0, -6]), dtype=float)
    frames = []
    for i in range(n):
        R = Rs[i]
        gm = (pl.GRIP["Right"] + pl.GRIP["Left"]) / 2
        M = np.eye(4)
        M[:3, :3] = R * scale
        M[:3, 3] = H[i] - scale * R @ gm
        if "respiration" in track:
            amp, per = track["respiration"]
            M[:3, 3] += np.array([0, amp * math.sin(2 * math.pi * t[i] / per), 0])
        arms = {}
        for side in ("Right", "Left"):
            if hide[side][i] > 0.5:
                continue
            wrist = pl.apply(M, grips[side][i]) + extra[side][i]
            arms[side] = pl.solve_arm(side, wrist, shoulders[side][i], poles[side][i])
        eye = pl.apply(M, pl.REP["PivotOeil"])
        to_cam = pl.unit(-eye)
        to_target = pl.unit(cible - eye)
        w = float(np.clip(regard(t[i]), 0, 1))
        d = pl.unit((1 - w) * to_cam + w * to_target)
        P, asked = pupil_toward(R, eye, d)
        frames.append({"t": float(t[i]), "M": M, "R": R, "arms": arms, "pupil": P, "asked": asked, "w": w})
    return frames


# Cette méthode permet de mesurer le profil du geste et les défauts image par image lorsqu'on contrôle une piste avant
# tout rendu (équivalent de dump_frames.py pour ce rig de poses).
def motion_report(name, frames):
    tip = np.array([pl.apply(f["M"], pl.REP["Pointe"]) for f in frames])
    speed = np.r_[0, np.linalg.norm(np.diff(tip, axis=0), axis=1) * FPS]
    ang = [0.0]
    for a, b in zip(frames, frames[1:]):
        ang.append(math.degrees(Rotation.from_matrix(a["R"].T @ b["R"]).magnitude()))
    peak = int(np.argmax(speed))
    fast = [i for i, s in enumerate(speed) if s > 0.5 * speed[peak]]
    start = next((i for i, s in enumerate(speed) if s > 0.1 * speed[peak]), 0)
    stalls = [i for i in range(start, peak) if speed[i] < 0.1 * speed[peak]]
    end_fast = fast[-1] if fast else peak
    recov = (frames[-1]["t"] - frames[end_fast]["t"]) / max(frames[-1]["t"], 1e-9)
    defects, twist, wrist = [], [], []
    prev_lower = {}
    for i, f in enumerate(frames):
        for side, arm in f["arms"].items():
            d = pl.check_arm(arm)
            if d:
                defects.append((i, d))
            lower = pl.arm_parts(arm)["lower"][0][:3, :3]
            if side in prev_lower:
                twist.append(math.degrees(Rotation.from_matrix(prev_lower[side].T @ lower).magnitude()))
            prev_lower[side] = lower
            handle = f["R"][:, 1]
            wrist.append(math.degrees(math.acos(np.clip(abs(pl.unit(arm["elbow"] - arm["wrist"]).dot(handle)), -1, 1))))
    # déplacement de la pointe entre images consécutives (studs), pour vérifier qu'un arrêt « vit »
    step = [round(float(np.linalg.norm(tip[i] - tip[i - 1])), 3) for i in range(1, len(tip))]
    widths = [w for f in frames for a in f["arms"].values() for w in [pl.apparent_width(a)] if w]
    rep = {
        "piste": name,
        "images": len(frames),
        "pic_pointe_studs_s": round(float(speed[peak]), 1),
        "image_pic": peak,
        "images_frappe": fast,
        "depart_image": start,
        "arret_avant_pic": stalls,
        "recuperation_part": round(recov, 2),
        "rotation_arme_max_deg_image": round(max(ang), 1),
        "sauts_orientation_90": [i for i, a in enumerate(ang) if a > 90],
        "rotation_avant_bras_max_deg_image": round(max(twist), 1) if twist else 0,
        "angle_avant_bras_manche_min_max": [round(min(wrist), 0), round(max(wrist), 0)] if wrist else None,
        "defauts_check": defects,
        "avant_bras_max": round(max(widths), 3) if widths else None,
        "pupille_demandee_max_deg": round(max(f["asked"] for f in frames), 1),
        "deplacement_pointe_5_12": step[4:12] if len(step) >= 12 else step,
        "pupille_bornee_images": [i for i, f in enumerate(frames) if f["asked"] > pl.PUPIL_MAX],
    }
    return rep


# Cette méthode permet de sérialiser les images d'une piste au format des poses (studio_poses.luau, blender_poses.py).
def to_json(name, frames):
    out = []
    for i, f in enumerate(frames):
        arms = {}
        for side, arm in f["arms"].items():
            parts = pl.arm_parts(arm)
            arms[side] = {
                "upper": parts["upper"][0].tolist(),
                "upper_len": float(parts["upper"][1]),
                "lower": parts["lower"][0].tolist(),
                "lower_len": float(parts["lower"][1]),
            }
        out.append({"name": f"{name}_{i:04d}", "cam": None, "M": f["M"].tolist(), "pupil": f["pupil"].tolist(),
                    "arms": arms, "meta": {"track": name, "t": f["t"]}, "checks": {"defects": []},
                    "vue": f["vue"].tolist() if f.get("vue") is not None else None})
    return out


# Cette méthode permet de charger les pistes d'un fichier de spécifications (dict PISTES) lorsqu'on lance le calcul.
def load(path):
    spec = importlib.util.spec_from_file_location("specs", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod.PISTES


if __name__ == "__main__":
    specs, out = sys.argv[1], sys.argv[2]
    only = set(sys.argv[3:])
    os.makedirs(out, exist_ok=True)
    reports, poses = [], []
    for name, track in load(specs).items():
        if only and name not in only:
            continue
        frames = build_track(track)
        reports.append(motion_report(name, frames))
        if "frames" in track:
            reports[-1]["tranche"] = tranche_report(frames)
        poses += to_json(name, frames)
        print(json.dumps(reports[-1], ensure_ascii=False))
    json.dump(poses, open(os.path.join(out, "poses.json"), "w", encoding="utf-8"))
    json.dump(reports, open(os.path.join(out, "rapport.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
