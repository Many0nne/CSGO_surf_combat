"""Relève les entités de surf_ski_2 (port CS2) : apparitions, pushes, téléporteurs, dégâts, rampes mobiles.

Les clés du lump d'entités Source 2 sont des hachages MurmurHash2 (graine 0x31415926) : on compare aux hachages des
noms de clés connus. L'entrée est la sortie texte de Source2Viewer-CLI (`-b DATA`), qui donne les blocs en hexadécimal.

    python -I tools/map/ski2_ents.py <surf_ski_2.vpk> <Source2Viewer-CLI.exe> <sortie.json>

Cotes seules : rien de la géométrie de Valve n'entre dans le dépôt.
"""

import json
import re
import struct
import subprocess
import sys

SU = 0.12  # stud par unité Source (pouce), échelle du relevé #646

KEYS = [
    "classname", "targetname", "origin", "angles", "model", "target", "speed", "pushdir", "spawnflags",
    "teamnum", "filtername", "damage", "damagetype", "wait", "startdisabled", "rendermode", "renderamt",
    "hammeruniqueid", "parentname", "delay", "pushdirection", "physdamagescale", "maxspeed", "launchspeed",
    "landmark", "mins", "maxs", "scale", "rotation", "fanfriction", "volume", "radius", "message",
]


# Cette méthode permet de calculer le hachage d'un nom de clé lorsqu'on veut le retrouver dans un lump d'entités Source 2.
def murmur2(key, seed=0x31415926):
    data = key.encode("utf-8")
    m, r = 0x5BD1E995, 24
    length = len(data)
    h = (seed ^ length) & 0xFFFFFFFF
    i = 0
    while length >= 4:
        k = struct.unpack_from("<I", data, i)[0]
        k = (k * m) & 0xFFFFFFFF
        k ^= k >> r
        k = (k * m) & 0xFFFFFFFF
        h = (h * m) & 0xFFFFFFFF
        h ^= k
        i += 4
        length -= 4
    if length == 3:
        h ^= data[i + 2] << 16
    if length >= 2:
        h ^= data[i + 1] << 8
    if length >= 1:
        h ^= data[i]
        h = (h * m) & 0xFFFFFFFF
    h ^= h >> 13
    h = (h * m) & 0xFFFFFFFF
    h ^= h >> 15
    return h


HASHES = {murmur2(k): k for k in KEYS}


# Cette méthode permet de décoder un bloc de clés/valeurs d'entité lorsqu'on ne connaît que les types courants.
def decode(buf):
    out = {}
    if len(buf) < 12:
        return out
    pos = 12  # version, nombre de clés, réservé
    sizes = {0x01: 4, 0x06: 1, 0x09: 4, 0x14: 4, 0x1A: 8, 0x25: 4, 0x27: 4}
    while pos + 8 <= len(buf):
        h, t = struct.unpack_from("<II", buf, pos)
        pos += 8
        if t == 0x1E:  # chaîne terminée par zéro
            end = buf.find(b"\x00", pos)
            if end < 0:
                break
            val = buf[pos:end].decode("utf-8", "replace")
            pos = end + 1
        elif t in sizes:
            raw = buf[pos : pos + sizes[t]]
            pos += sizes[t]
            val = struct.unpack("<f", raw)[0] if t == 0x01 else raw.hex()
        else:
            break  # type inconnu : on s'arrête sur cette entité plutôt que de désaligner
        name = HASHES.get(h, "0x%08X" % h)
        out.setdefault(name, val)
    return out


# Cette méthode permet de passer une origine Source (pouces, "x y z") en studs lorsqu'on relève une entité.
def studs(text):
    try:
        v = [float(p) for p in str(text).replace(",", " ").split()]
    except ValueError:
        return None
    return [round(c * SU, 1) for c in v[:3]] if len(v) >= 3 else None


def main(vpk, cli, out):
    dump = subprocess.run(
        [cli, "-i", vpk, "-f", "maps/surf_ski_2/entities/", "-b", "DATA"],
        capture_output=True, text=True, errors="replace",
    ).stdout
    blocks = re.findall(r"m_keyValuesData\s*=\s*#\[(.*?)\]", dump, re.S)
    print("[ents] blocs :", len(blocks))
    ents = []
    for b in blocks:
        buf = bytes.fromhex("".join(b.split()))
        kv = decode(buf)
        if kv.get("classname"):
            ents.append(kv)
    by_class = {}
    for e in ents:
        by_class.setdefault(e["classname"], []).append(e)
    print("[ents] entités :", len(ents), "| classes :", len(by_class))
    for cls in sorted(by_class, key=lambda c: -len(by_class[c])):
        print("   %-28s %d" % (cls, len(by_class[cls])))

    keep = {
        c: [
            {k: v for k, v in e.items() if not k.startswith("0x")} | {"studs": studs(e.get("origin", ""))}
            for e in es
        ]
        for c, es in by_class.items()
    }
    with open(out, "w", encoding="utf-8") as fh:
        json.dump({"counts": {c: len(es) for c, es in by_class.items()}, "entities": keep}, fh, ensure_ascii=False, indent=1)
    print("[ents] écrit", out)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3])
