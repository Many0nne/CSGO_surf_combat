# Source du modèle de balisong (#725)

- Modèle : « Butterfly Knife NOX Balisong | НОКС Балисонг », par **Frobin_G** (https://sketchfab.com/frobin), Sketchfab :
  https://sketchfab.com/3d-models/butterfly-knife-nox-balisong-e2b7ed11b1b443c69bb6b3d7ce9aeed8
- Licence : **CC BY 4.0** (https://creativecommons.org/licenses/by/4.0/), relevée sur la page du modèle et dans les
  métadonnées du GLB (`asset.extras`). Usage commercial autorisé ; crédit obligatoire (auteur, lien, licence, mention des
  modifications ci-dessous).
- Récupéré le 2026-12-14 : `e2b7ed11b1b443c69bb6b3d7ce9aeed8.glb` (12 Mo, non versionné) : 2 maillages regroupés par
  matériau (`07___Default` manches, clip et loquet, 5 732 triangles ; `03___Default` lame et goupilles, 966 triangles),
  2 matériaux, chacun 3 images 2048² (couleur JPEG, ORM glTF, normal map).
- Objet réel : couteau papillon NOX « Балисонг » 203-240405, design Alexandre Biryukov. Dimensions retenues : longueur
  hors tout ouvert **227 mm** (site NOX, noksknives.ru ; Arsenator https://arsenator.ru/product/balisong-203-240405/ ;
  knife-mag https://knife-mag.ru/shop/558/desc/nozh-babochka-balisong) ; lame 105 mm (89 mm de tranchant), épaisseur
  4,9 mm, largeur 18 mm, manche 115 mm (même sources).

## Ce qui a été modifié

Seulement :
- l'**échelle** : uniforme, 227 mm hors tout ouvert (le GLB mesurait 2,0 unités). Écarts du modèle à la fiche, gardés
  tels quels : lame hors des manches 102,6 mm (fiche 105), épaisseur de lame 3,9 mm (fiche 4,9), hauteur de lame au
  milieu 19,1 mm (fiche 18), manches 124 mm (fiche 115, pivot compris) ;
- l'**orientation** : repère du karambit (pointe +Y, dos +Z, épaisseur X) ; rotations des nœuds du GLB ignorées (pose de
  présentation Sketchfab) ;
- la **découpe** en quatre pièces (`Blade`, `SafeHandle`, `BiteHandle`, `Latch`) par îlots de géométrie, sans couper de
  face ; pas de décimage (6 698 triangles en tout) ;
- les **pivots** placés sur les vis Torx peintes en haut des plaquettes (le modèle n'a pas d'axe modélisé) ;
- les **marquages effacés** dans les cartes de la lame (couleur, rugosité, métal) : « СТАЛЬ 440 », chauve-souris et
  « НОКС », signature « A.Biryukov design », « БАЛИСОНГ », recouverts par le revêtement voisin de la même lame ;
- les cartes : réduites en 1024² et 8 bits (`textures/`), ORM glTF séparée en Rough (G) et Metal (B), occlusion (R)
  non reprise ; normal map gardée en convention OpenGL. Valeurs inchangées hors des zones effacées.

La forme, les détails et les matières ne sont pas retouchés. Scripts : `balisong_import.py` (pose, pièces, pivots,
contrôle de course), `balisong_maps.py` (cartes et effacement), `export_balisong.py` (FBX),
`balisong_boards.py` + `balisong_compose.py` (planches de relecture).
