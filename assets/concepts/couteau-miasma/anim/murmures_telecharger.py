# /// script
# requires-python = ">=3.10"
# dependencies = ["requests", "imageio-ffmpeg", "numpy"]
# ///
"""Murmures de l'Inspect MIASMA (#694, I1) : télécharge les candidats retenus par l'API Open Cloud asset-delivery (clé du
projet, variable ROBLOX_OPEN_CLOUD_KEY), les convertit en mp3 d'écoute et mesure leur durée et leur niveau.

Usage : uv run murmures_telecharger.py <recherche.json> <dossier> <id> [<id> ...]
"""

import json
import os
import subprocess
import sys

import imageio_ffmpeg
import numpy as np
import requests

FFMPEG = imageio_ffmpeg.get_ffmpeg_exe()


# Cette méthode permet de télécharger les octets d'un asset audio par l'API Open Cloud.
def telecharger(asset_id, chemin):
    h = {"x-api-key": os.environ["ROBLOX_OPEN_CLOUD_KEY"]}
    r = requests.get(f"https://apis.roblox.com/asset-delivery-api/v1/assetId/{asset_id}", headers=h, timeout=30)
    r.raise_for_status()
    b = requests.get(r.json()["location"], timeout=60)
    b.raise_for_status()
    open(chemin, "wb").write(b.content)


# Cette méthode permet de décoder un fichier audio en PCM mono 22 050 Hz lorsqu'on mesure durée et niveau.
def pcm(chemin):
    out = subprocess.run([FFMPEG, "-v", "error", "-i", chemin, "-f", "s16le", "-ac", "1", "-ar", "22050", "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(out, dtype=np.int16).astype(float) / 32768


if __name__ == "__main__":
    liste = {x["id"]: x for x in json.load(open(sys.argv[1], encoding="utf-8"))}
    out = sys.argv[2]
    os.makedirs(out, exist_ok=True)
    infos = []
    for s in sys.argv[3:]:
        i = int(s)
        brut = os.path.join(out, f"{i}.brut")
        telecharger(i, brut)
        mp3 = os.path.join(out, f"{i}.mp3")
        subprocess.run([FFMPEG, "-v", "error", "-y", "-i", brut, "-ac", "2", "-b:a", "160k", mp3], check=True)
        x = pcm(brut)
        os.remove(brut)
        env = np.convolve(np.abs(x), np.ones(2205) / 2205, mode="same")
        actif = env > 0.1 * env.max()
        info = {**liste.get(i, {"id": i}), "duree_mesuree_s": round(len(x) / 22050, 2),
                "crete_dbfs": round(20 * np.log10(np.abs(x).max() + 1e-9), 1),
                "rms_dbfs": round(20 * np.log10(np.sqrt((x**2).mean()) + 1e-9), 1),
                "part_active": round(float(actif.mean()), 2), "fichier": os.path.basename(mp3)}
        infos.append(info)
        print(json.dumps(info, ensure_ascii=False))
    json.dump(infos, open(os.path.join(out, "candidats.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
