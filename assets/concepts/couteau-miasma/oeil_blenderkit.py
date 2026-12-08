# /// script
# dependencies = ["pillow", "requests"]
# ///
# Cette méthode permet d'interroger l'API publique BlenderKit (modèles gratuits) et de télécharger vignettes ou
# fichiers lorsqu'on compare des candidats d'œil : `vignettes <id8>...` ou `fichier <id8> <type> <dossier>`.
import io
import json
import sys
import uuid
from pathlib import Path

import requests
from PIL import Image, ImageDraw

API = "https://www.blenderkit.com/api/v1/search/"
REQUETES = ["eyeball", "realistic eye", "human eye", "eye ball", "eye", "demon eye", "eye brown"]


# Cette méthode permet de rassembler les modèles gratuits trouvés par plusieurs requêtes, indexés par préfixe d'id.
def catalogue():
    vus = {}
    for q in REQUETES:
        r = requests.get(API, params={"query": f"{q} is_free:true asset_type:model", "page_size": 60}, timeout=60)
        for a in r.json().get("results", []):
            vus[a["id"][:8]] = a
    return vus


# Cette méthode permet de résoudre l'URL signée d'un fichier gratuit lorsqu'on veut le télécharger.
def url_signee(download_url):
    r = requests.get(download_url, params={"scene_uuid": str(uuid.uuid4())}, timeout=60)
    r.raise_for_status()
    return r.json()["filePath"]


# Cette méthode permet de composer une planche de vignettes étiquetées lorsqu'on trie les candidats.
def vignettes(ids, sortie):
    cat = catalogue()
    ims = []
    for i in ids:
        a = cat[i]
        im = Image.open(io.BytesIO(requests.get(a["thumbnailMiddleUrl"], timeout=60).content)).convert("RGB")
        im = im.resize((360, 360))
        ImageDraw.Draw(im).text((6, 6), f"{i} {a['name'][:30]}", fill=(255, 255, 0))
        ims.append(im)
    w = 4
    planche = Image.new("RGB", (360 * w, 360 * ((len(ims) + w - 1) // w)))
    for k, im in enumerate(ims):
        planche.paste(im, ((k % w) * 360, (k // w) * 360))
    planche.save(sortie)
    print(sortie)


# Cette méthode permet de télécharger un fichier d'un modèle (blend, gltf, resolution_1K…) et sa fiche JSON.
def fichier(i, type_, dossier):
    a = catalogue()[i]
    d = Path(dossier)
    d.mkdir(parents=True, exist_ok=True)
    (d / "fiche_blenderkit.json").write_text(json.dumps(a, indent=1, ensure_ascii=False), encoding="utf-8")
    f = next(f for f in a["files"] if f["fileType"] == type_)
    url = url_signee(f["downloadUrl"])
    nom = Path(url.split("?")[0]).name
    with requests.get(url, stream=True, timeout=600) as r:
        r.raise_for_status()
        with open(d / nom, "wb") as out:
            for bloc in r.iter_content(1 << 20):
                out.write(bloc)
    print(d / nom, (d / nom).stat().st_size)


if __name__ == "__main__":
    if sys.argv[1] == "vignettes":
        vignettes(sys.argv[3:], sys.argv[2])
    elif sys.argv[1] == "fichier":
        fichier(sys.argv[2], sys.argv[3], sys.argv[4])
    elif sys.argv[1] == "liste":
        for k, a in sorted(catalogue().items()):
            p = a["dictParameters"]
            types = ",".join(f["fileType"] for f in a["files"])
            print(k, "|", a["name"][:36], "|", a["license"], "|", p.get("faceCount"), "|",
                  p.get("textureResolutionMax"), "|", p.get("procedural"), "|", a["author"]["fullName"], "|", types)
