# /// script
# requires-python = ">=3.10"
# ///
"""Tableau Markdown de l'étape A10 (#694) : par image, épaisseur mesurée des avant-bras (pixels des rendus
d'identification, fraction de la largeur d'écran) avant / après, part d'écran des bras et de l'arme après, pour la vue
dynamique et la vue fixe. Usage : uv run tableau_a10.py <dossier_avant> <dossier_apres> <i0> <i1>"""
import json
import os
import sys


# Cette méthode permet d'écrire le tableau d'une piste lorsqu'on rédige le compte rendu.
def tableau(avant, apres, piste, i0, i1):
    a = json.load(open(os.path.join(avant, f"bras_{piste}.json")))
    b = json.load(open(os.path.join(apres, f"bras_{piste}.json")))
    lignes = [f"**{piste}**", "", "| Image | Droit avant | Droit après | Gauche avant | Gauche après | Bras (écran) après |"
              " Arme (écran) après |", "|---|---|---|---|---|---|---|"]
    for k in sorted(a):
        if i0 <= int(k) <= i1:
            x, y = a[k], b[k]
            lignes.append(f"| {int(k)} | {x['epaisseur_droit']:.3f} | {y['epaisseur_droit']:.3f} | {x['epaisseur_gauche']:.3f}"
                          f" | {y['epaisseur_gauche']:.3f} | {y['bras_droit'] + y['bras_gauche']:.3f} | {y['arme']:.3f} |")
    mx = {n: max(max(v["epaisseur_droit"], v["epaisseur_gauche"]) for v in d.values()) for n, d in (("avant", a), ("après", b))}
    bras = {n: max(v["bras_droit"] + v["bras_gauche"] for v in d.values()) for n, d in (("avant", a), ("après", b))}
    lignes += ["", f"Sur toute la piste : épaisseur max {mx['avant']:.3f} avant, {mx['après']:.3f} après ; part d'écran"
               f" des bras max {bras['avant']:.3f} avant, {bras['après']:.3f} après.", ""]
    return "\n".join(lignes)


if __name__ == "__main__":
    avant, apres, i0, i1 = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
    print("\n".join(tableau(avant, apres, p, i0, i1) for p in ("FinaleDyn", "FinaleFixe")))
