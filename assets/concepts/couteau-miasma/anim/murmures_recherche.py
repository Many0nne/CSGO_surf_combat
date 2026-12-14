# /// script
# requires-python = ">=3.10"
# dependencies = ["requests"]
# ///
"""Murmures de l'Inspect MIASMA (#694, I1) : recherche de chuchotements dans le Creator Store (API publique de la boîte
à outils, celle de Studio), effets sonores seulement, 1 à 20 s, gratuits ; liste triée par votes.

Usage : uv run murmures_recherche.py <sortie.json> [mot-clé ...]  (sans mot-clé : liste MOTS de I1)
"""

import json
import sys

import requests

URL = "https://apis.roblox.com/toolbox-service/v2/assets:search"
MOTS = ["whisper", "whispers", "whispering", "creepy whisper", "ghost whisper", "demonic whisper", "voices whisper",
        "evil whisper", "horror whispers", "whispering voices"]


# Cette méthode permet de lire une page de résultats audio pour un mot-clé.
def chercher(mot, jeton=None):
    p = {"searchCategoryType": "Audio", "query": mot, "maxPageSize": 50}
    if jeton:
        p["pageToken"] = jeton
    r = requests.get(URL, params=p, timeout=30)
    r.raise_for_status()
    return r.json()


if __name__ == "__main__":
    vus = {}
    for mot in sys.argv[2:] or MOTS:
        jeton = None
        for _ in range(2):
            res = chercher(mot, jeton)
            for a in res.get("creatorStoreAssets", []):
                asset = a.get("asset", {})
                if asset.get("audioType") != "SoundEffect":
                    continue
                dur = asset.get("durationSeconds") or 0
                if not 1 <= dur <= 20:
                    continue
                prix = a.get("creatorStoreProduct", {}).get("purchasePrice", {}).get("quantity", {})
                if prix.get("significand", 0):
                    continue
                v = a.get("voting", {})
                vus[asset["id"]] = {"id": asset["id"], "titre": asset.get("title") or asset.get("name"),
                                    "auteur": a.get("creator", {}).get("name"),
                                    "verifie": a.get("creator", {}).get("verified"), "duree_s": dur,
                                    "votes_pour": v.get("upVotes", 0), "votes_contre": v.get("downVotes", 0),
                                    "description": (asset.get("description") or "")[:120], "mot": mot}
            jeton = res.get("nextPageToken")
            if not jeton:
                break
    liste = sorted(vus.values(), key=lambda x: -x["votes_pour"])
    json.dump(liste, open(sys.argv[1], "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    for x in liste[:60]:
        print(f"{x['id']:>16}  {x['duree_s']:>5.1f}s  +{x['votes_pour']:<4} -{x['votes_contre']:<3} {x['auteur'][:22]:<22} {x['titre'][:60]}")
