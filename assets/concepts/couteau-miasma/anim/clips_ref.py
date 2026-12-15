# /// script
# requires-python = ">=3.10"
# dependencies = ["imageio-ffmpeg"]
# ///
"""Clips d'une référence découpée (#694, A7) : pour chaque animation (nom, début, fin), un clip passé à ×1 puis à ×0,25,
le nom et l'instant incrustés (filtre ffmpeg setpts, pas de drawtext : fontconfig absent sur ce poste, le titre est
dans le nom du fichier).

Usage : uv run clips_ref.py <video> <dossier_sortie> <nom:debut:fin> ...
"""

import os
import subprocess
import sys

import imageio_ffmpeg

FF = imageio_ffmpeg.get_ffmpeg_exe()


# Cette méthode permet d'écrire le clip d'une animation (×1 puis ×0,25 bout à bout) lorsqu'on découpe la référence.
def clip(video, out_dir, name, t0, t1):
    out = os.path.join(out_dir, f"{name}_{t0:.2f}-{t1:.2f}.mp4")
    flt = ("[0:v]split[a][b];[a]setpts=PTS-STARTPTS[x1];[b]setpts=4*(PTS-STARTPTS),fps=60[x4];"
           "[x1][x4]concat=n=2:v=1:a=0[v]")
    cmd = [FF, "-v", "error", "-y", "-ss", f"{t0:.3f}", "-t", f"{t1 - t0:.3f}", "-i", video, "-filter_complex", flt,
           "-map", "[v]", "-an", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "20", out]
    subprocess.run(cmd, check=True)
    print("OK", out)


if __name__ == "__main__":
    video, out_dir = sys.argv[1], sys.argv[2]
    os.makedirs(out_dir, exist_ok=True)
    for spec in sys.argv[3:]:
        name, a, b = spec.split(":")
        clip(video, out_dir, name, float(a), float(b))
