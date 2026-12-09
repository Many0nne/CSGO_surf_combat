# Chair du couteau MIASMA (#694) : sources des textures

Recherche du 2026-12-09 (`../chair_textures.py`) : matières **gratuites** BlenderKit (API publique, sans compte) et
ambientCG (CC0, aucune matière de chair pertinente trouvée). Chaque candidate est rangée dans `textures/<Tk>_<id8>/`
avec sa fiche d'API (`fiche_blenderkit.json`) ; le `.blend` a été ouvert avec `--disable-autoexec` (aucun script
exécuté), et `../chair_textures_extraire.py` en a sorti les images telles quelles dans `cartes/`.

## Licence

**BlenderKit Royalty Free** (<https://www.blenderkit.com/docs/licenses/>) : usage commercial autorisé, sans
attribution ; œuvres dérivées vendables (un jeu en est une) ; interdit de revendre ou redistribuer la texture telle
quelle (pack, marketplace). Même licence que l'iris et la cornée de l'œil (`../oeil/SOURCES.md`).

## Candidates (cartes 1024²)

| | Matière | Auteur | Licence | Cartes |
|---|---|---|---|---|
| T1 | [Flesh](https://www.blenderkit.com/asset-gallery-detail/3aade0d0-08a1-4f4c-91eb-e5cefe970572/) | Anand Vk | royalty_free | couleur, metal, normales, relief, rugosite |
| T2 | [Organic flesh](https://www.blenderkit.com/asset-gallery-detail/f3c20e15-9654-45ab-9189-249f1e6f4bad/) | Nikhil G krishnan | royalty_free | couleur, metal, normales, relief, rugosite |
| T3 | [Meat Muscle Tissue](https://www.blenderkit.com/asset-gallery-detail/c2889dee-88a8-406b-a43e-d3235556cabe/) | Sebastian Joseph | royalty_free | couleur, metal, normales, relief, rugosite |
| T4 | [Bloody Organ](https://www.blenderkit.com/asset-gallery-detail/7916ceec-55a4-4fc0-b4b0-b14a2876bd55/) | Textures Can | royalty_free | couleur, normales, relief, rugosite |
| T5 | [Skin Flesh 01](https://www.blenderkit.com/asset-gallery-detail/97264032-416b-4249-a914-8c71c1438a6d/) | Julio Sillet | royalty_free | autre_autre, couleur, metal, normales, rugosite |
| T6 | [Deep Red Meaty Flesh](https://www.blenderkit.com/asset-gallery-detail/f0629dda-ae21-4e0b-94b9-dc947b0344a2/) | Adam McAnderson | royalty_free | couleur, normales, relief |

Écartées : 3d-model.org (« Infected skin 62 50 / 62 49 », « Brain guts 58 25 », cités par l'utilisateur) : rediffusion
sans licence via des hébergeurs tiers, regardées seulement pour l'aspect visé. « Rotten Human Skin » (Dennis
Hafemann) : matière procédurale sans cartes, remplacée par T6. Rien de payant.

## Étape 1B : candidates pour la paupière (cartes 2048², même licence, même procédure)

| | Matière | Auteur | Licence | Cartes |
|---|---|---|---|---|
| P1 | [Skin Flesh 01](https://www.blenderkit.com/asset-gallery-detail/97264032-416b-4249-a914-8c71c1438a6d/) | Julio Sillet | royalty_free | 2048² |
| P2 | [Skin Zombie 01](https://www.blenderkit.com/asset-gallery-detail/5717f226-cc03-4f34-b39d-976841505088/) | Julio Sillet | royalty_free | 2048² |
| P3 | [Skin Zombie 03](https://www.blenderkit.com/asset-gallery-detail/d2820322-b6f6-4bbf-b49c-0ac8630fab94/) | Julio Sillet | royalty_free | 2048² |
| P4 | [Flesh](https://www.blenderkit.com/asset-gallery-detail/3aade0d0-08a1-4f4c-91eb-e5cefe970572/) | Anand Vk | royalty_free | 2048² |

Retenue : **P1** (Skin Flesh 01).

## Étape 2 : outil de racines essayé (piste R, non retenue)

| Asset | Auteur | Licence | Fichier |
|---|---|---|---|
| [Dynamically Roots Growth (Modifer)](https://www.blenderkit.com/asset-gallery-detail/78b6c158-8cc1-4431-9370-2685df0b9463/) | Dennis Hafemann | BlenderKit Royalty Free | `racines_bk/` (fiche ; .blend ouvert avec `--disable-autoexec`, aucun script ni pilote dedans) |

Modificateur Geometry Nodes (groupe « Dynamically Roots Growth Modifier », 159 nœuds). Sous Blender 5.2 en `-b`, ses
entrées se règlent par `md.properties.inputs.<Socket_n>.value`. Le mode « From Custom Objects » (départs et arrivées
imposés) ne produit aucune géométrie quels que soient les réglages essayés ; le mode par défaut fait pousser des racines
entre des sommets tirés au hasard de l'objet principal, donc sans lien avec le tracé de l'image. Non retenu ; le .blend
de l'outil n'est pas versionné.
