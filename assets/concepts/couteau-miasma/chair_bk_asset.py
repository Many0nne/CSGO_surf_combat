# /// script
# dependencies = ["requests"]
# ///
# Chair, étape 2 (#694) : téléchargement d'un asset BlenderKit gratuit de n'importe quel type (modèle, groupe de nœuds),
# retrouvé par son nom et son identifiant, avec sa fiche, dans un dossier vide à lui.
#   uv run chair_bk_asset.py "<nom>" <id complet> <dossier> [type de fichier, défaut blend]
import json
import sys
import uuid
from pathlib import Path

import requests

BK = "https://www.blenderkit.com/api/v1/search/"
UA = {"User-Agent": "asset-search/1.0"}


# Cette méthode permet de retrouver l'asset par son nom (recherche gratuite) puis son identifiant, et d'en télécharger
# un fichier (URL signée) avec sa fiche JSON.
def telecharger(nom, ident, dossier, type_="blend"):
    a = None
    for q in (f"{nom} is_free:true", nom):
        r = requests.get(BK, params={"query": q, "page_size": 60}, timeout=60, headers=UA)
        a = next((x for x in r.json().get("results", []) if x["id"] == ident), None)
        if a:
            break
    if a is None:
        sys.exit(f"asset {ident} introuvable")
    d = Path(dossier)
    d.mkdir(parents=True, exist_ok=True)
    (d / "fiche_blenderkit.json").write_text(json.dumps(a, indent=1, ensure_ascii=False), encoding="utf-8")
    print("ASSET", a["name"], a.get("assetType"), a.get("license"), (a.get("author") or {}).get("fullName"), [f["fileType"] for f in a["files"]])
    f = next(f for f in a["files"] if f["fileType"] == type_)
    url = requests.get(f["downloadUrl"], params={"scene_uuid": str(uuid.uuid4())}, timeout=60, headers=UA).json()["filePath"]
    out = d / Path(url.split("?")[0]).name
    out.write_bytes(requests.get(url, timeout=300, headers=UA).content)
    print(out, out.stat().st_size)


if __name__ == "__main__":
    telecharger(*sys.argv[1:])
