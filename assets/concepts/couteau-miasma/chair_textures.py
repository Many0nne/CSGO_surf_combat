# /// script
# dependencies = ["pillow", "requests"]
# ///
# Chair, étape 1 reprise 3 (#694) : recherche de textures de chair sous licence propre (BlenderKit matières gratuites,
# ambientCG CC0) et téléchargement des candidates retenues, chacune dans son propre dossier vide.
#   uv run chair_textures.py cherche <sortie.png>          → planche de vignettes étiquetées + catalogue.json
#   uv run chair_textures.py blenderkit <id8> <dossier> [type]   → fichier d'une matière BlenderKit gratuite (+ fiche)
#   uv run chair_textures.py ambientcg <assetId> <dossier>       → zip 1K-PNG ambientCG (+ fiche)
import io
import json
import sys
import uuid
from pathlib import Path

import requests
from PIL import Image, ImageDraw

BK = "https://www.blenderkit.com/api/v1/search/"
ACG = "https://ambientcg.com/api/v2/full_json"
REQ_BK = ["flesh", "meat", "skin zombie", "brain", "muscle", "organic", "alien flesh", "mutant flesh", "intestine",
          "infected skin", "tissue", "gore", "wound", "raw meat"]
REQ_ACG = ["flesh", "meat", "skin", "organic", "brain"]
ICI = Path(__file__).parent
CAT = ICI / "chair" / "textures" / "catalogue.json"
UA = {"User-Agent": "texture-search/1.0"}


# Cette méthode permet de rassembler les matières gratuites BlenderKit et les textures ambientCG trouvées par mots-clés.
def catalogue():
    vus = {}
    for q in REQ_BK:
        r = requests.get(BK, params={"query": f"{q} is_free:true asset_type:material", "page_size": 40}, timeout=60, headers=UA)
        for a in r.json().get("results", []):
            vus["bk:" + a["id"][:8]] = {"source": "BlenderKit", "nom": a["name"], "auteur": (a.get("author") or {}).get("fullName"),
                                         "licence": a.get("license"), "vignette": a.get("thumbnailMiddleUrl"),
                                         "url": f"https://www.blenderkit.com/asset-gallery-detail/{a['id']}/", "id": a["id"],
                                         "fichiers": [f["fileType"] for f in a.get("files", [])]}
    for q in REQ_ACG:
        r = requests.get(ACG, params={"q": q, "type": "Material", "include": "imageData,downloadData", "limit": 40}, timeout=60, headers=UA)
        for a in r.json().get("foundAssets", []):
            im = (a.get("previewImage") or {})
            vus["acg:" + a["assetId"]] = {"source": "ambientCG", "nom": a.get("displayName") or a["assetId"], "auteur": "ambientCG",
                                          "licence": "CC0", "vignette": im.get("256-PNG") or im.get("128-PNG"),
                                          "url": f"https://ambientcg.com/view?id={a['assetId']}", "id": a["assetId"]}
    CAT.parent.mkdir(parents=True, exist_ok=True)
    CAT.write_text(json.dumps(vus, indent=1, ensure_ascii=False), encoding="utf-8")
    return vus


# Cette méthode permet de composer une planche de vignettes étiquetées lorsqu'on trie les candidates.
def planche(sortie):
    cat = catalogue()
    ims = []
    for k, a in cat.items():
        if not a.get("vignette"):
            continue
        try:
            im = Image.open(io.BytesIO(requests.get(a["vignette"], timeout=60, headers=UA).content)).convert("RGB").resize((200, 200))
        except Exception:
            continue
        d = ImageDraw.Draw(im)
        d.rectangle([0, 0, 200, 26], fill=(0, 0, 0))
        d.text((3, 2), k[:15], fill=(255, 255, 0))
        d.text((3, 13), a["nom"][:32], fill=(255, 255, 255))
        ims.append(im)
    w = 8
    pl = Image.new("RGB", (200 * w, 200 * ((len(ims) + w - 1) // w)))
    for i, im in enumerate(ims):
        pl.paste(im, ((i % w) * 200, (i // w) * 200))
    pl.save(sortie)
    print(sortie, len(ims), "vignettes")


# Cette méthode permet de télécharger un fichier d'une matière BlenderKit gratuite (URL signée) et sa fiche : la matière
# est retrouvée par son nom dans la recherche, puis par son identifiant complet.
def blenderkit(id8, dossier, type_="resolution_1K"):
    cat = json.loads(CAT.read_text(encoding="utf-8"))
    e = cat["bk:" + id8]
    r = requests.get(BK, params={"query": f"{e['nom']} is_free:true asset_type:material", "page_size": 40}, timeout=60, headers=UA)
    a = next(x for x in r.json()["results"] if x["id"] == e["id"])
    d = Path(dossier)
    d.mkdir(parents=True, exist_ok=True)
    (d / "fiche_blenderkit.json").write_text(json.dumps(a, indent=1, ensure_ascii=False), encoding="utf-8")
    f = next(f for f in a["files"] if f["fileType"] == type_)
    url = requests.get(f["downloadUrl"], params={"scene_uuid": str(uuid.uuid4())}, timeout=60, headers=UA).json()["filePath"]
    nom = d / Path(url.split("?")[0]).name
    nom.write_bytes(requests.get(url, timeout=300, headers=UA).content)
    print(nom, nom.stat().st_size)


# Cette méthode permet de télécharger le zip 1K-PNG d'une texture ambientCG et sa fiche.
def ambientcg(asset, dossier):
    r = requests.get(ACG, params={"id": asset, "include": "downloadData"}, timeout=60, headers=UA)
    a = r.json()["foundAssets"][0]
    d = Path(dossier)
    d.mkdir(parents=True, exist_ok=True)
    (d / "fiche_ambientcg.json").write_text(json.dumps(a, indent=1, ensure_ascii=False), encoding="utf-8")
    dl = next(x for x in a["downloadFolders"]["default"]["downloadFiletypeCategories"]["zip"]["downloads"] if x["attribute"] == "1K-PNG")
    nom = d / dl["fileName"]
    nom.write_bytes(requests.get(dl["downloadLink"], timeout=300, headers=UA).content)
    print(nom, nom.stat().st_size)


if __name__ == "__main__":
    {"cherche": lambda: planche(sys.argv[2]), "blenderkit": lambda: blenderkit(*sys.argv[2:]),
     "ambientcg": lambda: ambientcg(*sys.argv[2:4])}[sys.argv[1]]()
