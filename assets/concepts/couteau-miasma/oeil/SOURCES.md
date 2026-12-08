# Œil du couteau MIASMA (#694) : sources des candidats

Recherche du 2026-12-08. Chaque candidat est rangé dans `candidats/<lettre>/` avec sa fiche d'API (`fiche_blenderkit.json`).
Téléchargements par l'API publique de BlenderKit (fichiers gratuits, sans compte), via `../oeil_blenderkit.py`.
Les fichiers ont été ouverts dans Blender avec `--disable-autoexec` (aucun script exécuté ; aucun n'en contient).

## Licences

- **BlenderKit Royalty Free** (<https://www.blenderkit.com/docs/licenses/>) : usage commercial autorisé, **sans
  attribution** ; œuvres dérivées vendables (un jeu en est une) ; interdit de revendre ou redistribuer l'asset tel quel
  ou modifié comme modèle 3D (pack d'assets, marketplace). Compatible avec l'intégration dans le jeu.
- **CC0 1.0** (<https://creativecommons.org/publicdomain/zero/1.0/>) : aucune restriction, aucune attribution.

## Candidats téléchargés

Triangles : maillage de base (sans subdivision), puis entre parenthèses avec la subdivision du fichier.

| | Modèle (auteur) | Licence | Commercial | Attribution | Triangles | Textures | Iris séparé | Cornée |
|---|---|---|---|---|---|---|---|---|
| A | [Realistic Purple Demon Eye](https://www.blenderkit.com/asset-gallery-detail/3ae08d57-c244-4b8a-ba7d-c4346cf805fc/) (Adam McAnderson) | BlenderKit Royalty Free | oui | non | 2 152 (122 k) : sclère 800, iris 392, cornée 960 | version 1K : iris couleur + normales (le fichier `Demon_Eye_01-diffuse` est en fait la carte de normales) + rugosité, sclère couleur + normales, 1024² (4K disponibles) | **oui** (disque plat) ; pupille en fente **peinte** dans la texture | oui (verre, sphère complète) |
| B | [Eyeball](https://www.blenderkit.com/asset-gallery-detail/02893239-c74c-45da-81c9-c572b5877da1/) (Ken Xie) | BlenderKit Royalty Free | oui | non | 2 260 : globe 1 172, enveloppe 1 088 | couleur 1250² ; carte de normales **absente** du fichier (débranchée pour le rendu) | non (iris peint sur le globe) | oui (enveloppe « water ») |
| C | [Eye - brown](https://www.blenderkit.com/asset-gallery-detail/f79fb498-6036-4a74-b41e-d8565510efc8/) (Joachim Bornemann) | BlenderKit Royalty Free | oui | non | 540 (8 736) | iris 403², sclère couleur/relief/masque 815×408 | non (un maillage, 2 matériaux : séparable par matériau) | oui (même maillage, transparente) |
| D | [Real Blue Eye](https://www.blenderkit.com/asset-gallery-detail/ae99691a-7c8f-40e4-abde-af122cf58aa1/) (Salman Ramezani) | BlenderKit Royalty Free | oui | non | 8 256 : globe 1 920, iris 2 640, double « Shrink » 2 640, cornée 1 056 | 3 × 1024² (iris couleur, normales) | **oui** (calotte, clés de forme taille d'iris/vaisseaux) | oui (calotte séparée) |
| E | [Realistic Rigged Procedural Eye](https://www.blenderkit.com/asset-gallery-detail/ca6e5bde-ac2e-4a81-8c61-0031b037fa02/) (Joshua Jennings) | BlenderKit Royalty Free | oui | non | 2 110 (8 440) : globe 1 726, cornée 384 | **aucune** : matière procédurale à cuire en 1024 ; couleurs d'iris, limbe, sclère et vaisseaux réglables dans le groupe `Eyeball` ; pilotes (drivers) dans le groupe | non (un globe ; clés de forme pupille, dilatation, fente…) | oui (calotte séparée) |
| F | [Eyeball](https://www.blenderkit.com/asset-gallery-detail/a78c313c-7535-42d0-b96a-47c9c82402c6/) (Twiin Studios) | CC0 | oui | non | 1 376 (91 k) : globe/cornée 1 024, iris 352 | iris cuit 1024², sclère procédurale unie | **oui** (disque) | oui (le globe est la cornée) |

## Vus mais non téléchargeables sans compte (Sketchfab, téléchargement réservé aux comptes connectés)

À télécharger par l'utilisateur s'il le souhaite (format « glTF » ou « Original »), puis à déposer dans
`candidats/<lettre>/` ; tous en **CC-BY 4.0** (<https://creativecommons.org/licenses/by/4.0/>) : usage commercial oui,
**attribution obligatoire** (crédit dans la description du jeu).

| Modèle (auteur) | Triangles | Pourquoi il vaudrait le détour |
|---|---|---|
| [Blue Eyeball (Free)](https://sketchfab.com/3d-models/blue-eyeball-free-18915d2f17a2431fbefeb3eaf4411f16) (Tom Hodes) | 1 296 | sclère rosée **très veinée**, assombrie au bord : la plus proche de la référence ; léger |
| [Realistic Human Eye](https://sketchfab.com/3d-models/realistic-human-eye-417cbd1aac554ea189966250b784ab6f) (Alexander Antipov) | 9 280 | vaisseaux et bord rougi, iris fibreux ; à alléger |
| [Free 3D Eye Model](https://sketchfab.com/3d-models/free-3d-eye-model-b2e0231d007a4e62943e3079ca1ecf9b) (Johana-PS) | 3 968 | **iris violet** à fibres radiales (sclère peu visible sur la vignette, pupille grande) |
| [Eyeball - Photorealistic](https://sketchfab.com/3d-models/eyeball-photorealistic-5c4565daf20e488fad8e0e4335c5c60a) (TrentPierce) | 10 582 | sclère injectée de sang (plus que la référence) |

Écartés : `monster_eye` (CC BY-ND, dérivés interdits), Blend Swap (compte requis ; « Free Eyeballs + Fake Caustics »
de polygio, CC0, serait aussi à voir), Poly Pizza / OpenGameArt (yeux low-poly stylisés), Poly Haven (aucun œil).
