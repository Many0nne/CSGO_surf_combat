# Source du modèle de karambit (#695)

- Modèle : « Karambit knife », CGTrader :
  https://www.cgtrader.com/free-3d-models/industrial/tool/karambit-knife-1b708be7-3dc1-4923-bf9c-cb4065462276
- Licence : CGTrader **Royalty Free**, relevée sur la page du modèle le 2026-12-09 ; elle autorise l'usage en jeu.
- Récupéré le 2026-12-09 : `Format.fbx`, `Format.obj`, `Format.3ds`, `Textures.zip` (cartes PBR 2048²). L'archive ne
  contient ni texte de licence ni nom d'auteur.

## Ce qui a été modifié

Seulement :
- l'**échelle** (même longueur hors tout que notre modèle précédent : 17,63 cm) ;
- l'**orientation** (repère du jeu, inclinaison de -14° autour du trou de l'anneau) ;
- le **décimage** (lame et panneaux striés en réduction planaire, corps et anneau en Decimate Collapse, plots gardés) ;
- la **découpe** en quatre pièces (`Blade`, `Frame`, `Handle`, `HandleStuds`) ;
- les cartes : réduites en 1024² et 8 bits (`textures_cgtrader/`), sans changer leurs valeurs.

La forme, les détails et les matières ne sont pas retouchés. Scripts : `cgtrader_import.py`, `cgtrader_lod.py`,
`export_cgtrader.py`, `cgtrader_maps.py`.
