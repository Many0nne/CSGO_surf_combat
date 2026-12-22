# Sources des modèles de karambit (#695)

## Modèle en jeu (publié le 2026-12-22)

- Modèle : « Karambit CS:GO », par **Davidgnl7** (https://sketchfab.com/Davidgnl7), Sketchfab :
  https://sketchfab.com/3d-models/karambit-csgo-1b42d1dbfd294e9a8aface062adf5f50
- Licence : **CC BY 4.0** (https://creativecommons.org/licenses/by/4.0/), relevée dans les métadonnées du GLB
  (`asset.extras`). Usage commercial autorisé ; crédit obligatoire (auteur, lien, licence, mention des modifications).
- Droits confirmés par l'utilisateur, avec créditation. Crédité dans le jeu : INFOS > CRÉDITS.
- Fourni par l'utilisateur le 2026-12-22 : `karambit_csgo.glb` (13 938 triangles, UV, aucune texture), non versionné,
  sha256 `1d2976e9647d7e87f4bf53d46e2d0b97f9b0e2df9c49b35402d5b0d4f60f348e`.
- Modifications : échelle et orientation (repère du jeu), découpe en quatre pièces (`Blade`, `Frame`, `Handle`,
  `HandleStuds`), nouveau dépliage UV, arêtes de la lame rendues franches (normales). Aucun sommet déplacé l'un par
  rapport à l'autre, aucune réduction.
- Textures (`textures_csgo/`) : peintes par script pour ce projet, d'après l'aspect d'origine ; aucune image de Valve ni
  du site de référence n'y est reprise. Le marquage de la lame est le nôtre (`make_marking.py`).
- Scripts : `csgo_import.py`, `csgo_textures.py`, `csgo_render.py` (planche), `csgo_preview.py` et `.luau` (Studio),
  `export_csgo.py` et `csgo_install.luau` (publication). Ids : `texture_ids_csgo.json`.

## Ancien modèle (en jeu jusqu'au 2026-12-22)

- Modèle : « Karambit knife », CGTrader :
  https://www.cgtrader.com/free-3d-models/industrial/tool/karambit-knife-1b708be7-3dc1-4923-bf9c-cb4065462276
- Licence : CGTrader **Royalty Free**, relevée sur la page du modèle le 2026-12-09 ; elle autorise l'usage en jeu.
- Récupéré le 2026-12-09 : `Format.fbx`, `Format.obj`, `Format.3ds`, `Textures.zip` (cartes PBR 2048²). L'archive ne
  contient ni texte de licence ni nom d'auteur.

### Ce qui a été modifié

Seulement :
- l'**échelle** (même longueur hors tout que notre modèle précédent : 17,63 cm) ;
- l'**orientation** (repère du jeu, inclinaison de -14° autour du trou de l'anneau) ;
- le **décimage** (lame et panneaux striés en réduction planaire, corps et anneau en Decimate Collapse, plots gardés) ;
- la **découpe** en quatre pièces (`Blade`, `Frame`, `Handle`, `HandleStuds`) ;
- les cartes : réduites en 1024² et 8 bits (`textures_cgtrader/`), sans changer leurs valeurs.

La forme, les détails et les matières ne sont pas retouchés. Scripts : `cgtrader_import.py`, `cgtrader_lod.py`,
`export_cgtrader.py`, `cgtrader_maps.py`.
