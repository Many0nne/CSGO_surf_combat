"""Écrit le modèle three.js de Ski2 (docs/maps/ski2.html) à partir du relevé des brushes.

    python -I tools/map/ski2_view.py tools/map/ski2_brushes.json docs/maps/ski2.html

La page est autonome (données incluses) : elle sert de référence à la reconstruction de Ski2 dans Roblox (calques,
cotes, sélection d'un brush pour lire son rôle, sa taille et sa matière). Rien n'y est inventé : chaque solide est un
brush du .bsp d'origine.
"""

import json
import re
import sys

TEMPLATE_MARK = "/*__DATA__*/null"
# Préfixe « maps/<nom de la map>/ » que le compilateur Source ajoute aux matières recopiées dans le .bsp.
MAP_PREFIX = re.compile(r"^maps/[^/]+/")


# Cette méthode permet d'alléger le relevé pour la page : sommets arrondis au centième, champs inutiles écartés.
def slim(data):
    out = {"box": data["box"], "frame": data["frame"], "brushes": [], "entities": data["entities"]}
    for b in data["brushes"]:
        out["brushes"].append({
            "id": b["id"],
            "role": b["role"],
            "where": b["where"],
            "cls": (b["entity"] or {}).get("classname"),
            "name": (b["entity"] or {}).get("targetname"),
            "speed": (b["entity"] or {}).get("maxspeed"),
            "v": [[round(c, 2) for c in p] for p in b["verts"]],
            "f": [[f["v"], [round(c, 3) for c in f["n"]], MAP_PREFIX.sub("", f["m"])] for f in b["faces"]],
            "surf": b["surf"],
            "slope": b["surfSlope"],
        })
    return out


# Cette méthode permet d'écrire la page (plein écran par défaut ; `embed` : hauteur fixe et fond transparent, pour un
# cadre d'aperçu qui refuse une page à 100 % de hauteur).
def main(src, out, embed=False):
    data = json.load(open(src, encoding="utf-8"))
    with open(__file__.replace("ski2_view.py", "ski2_view.template.html"), encoding="utf-8") as fh:
        page = fh.read()
    assert page.count(TEMPLATE_MARK) == 1, "marqueur de données absent du gabarit"
    if embed:
        for a, b in (("html, body { margin: 0; height: 100%; background: var(--bg);", "html, body { margin: 0;"),
                     ("#app { display: flex; height: 100%; }", "#app { display: flex; height: 760px; border-radius: 10px; overflow: hidden; background: var(--bg); }")):
            assert page.count(a) == 1, a
            page = page.replace(a, b)
    page = page.replace(TEMPLATE_MARK, json.dumps(slim(data), ensure_ascii=False, separators=(",", ":")))
    with open(out, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(page)
    print("[vue] écrit", out, "(%d Ko)" % (len(page.encode("utf-8")) // 1024))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], embed="--embed" in sys.argv[3:])
