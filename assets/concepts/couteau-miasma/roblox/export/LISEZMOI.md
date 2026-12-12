# MIASMA : paquet d'export Roblox (#694)

Rien n'est publié. Ce dossier contient tout ce qu'il faut pour monter l'épée dans Roblox :

- 10 MeshParts, une matière chacune, 25 996 triangles en tout ;
- longueur de l'arme : 7,74 studs (1 unité Blender = 1 stud).

## Contenu

| Fichier | Rôle |
|---|---|
| `<Piece>.fbx` | Un maillage par MeshPart, exporté par `tools/export_mesh_fbx.py` (rotation de 180° déjà compensée). Origine au centre de la boîte, sauf `OeilIris` et `OeilCornee` : origine au centre de la sphère (pivot de la pupille). |
| `<Piece>_Couleur.png`, `_Normales.png`, `_Rugosite.png` | Cartes 1024 de la `SurfaceAppearance` (normales OpenGL, vert vers le haut). |
| `OeilGlobe_Couleur.png`, `OeilIris_Couleur.png` | Œil : couleur seule (rugosité constante, voir `miasma.json`). |
| `miasma.json` | Pour chaque pièce : triangles, taille, origine et `PivotOffset` en coordonnées Roblox, cartes, propriétés conseillées. Contient aussi les repères `PriseBasse`, `PriseHaute`, `Pointe`, `OeilCentre`, `PivotOeil`, le débattement de la pupille et l'échelle. |
| `miasma_export.blend` | La scène dont sortent les FBX, pour réexporter une pièce. |

Pièces : `LameFace`, `LameDos`, `LameBords`, `Chair`, `VeinesManche`, `Bande` (bande de cuir et âme jointes), `Pommeau`, `OeilGlobe`, `OeilIris`, `OeilCornee`.

## Assembler le Model, dans cet ordre

1. **Maillages.** Publier chaque FBX en `Model` (`docs/assets.md`, « Publier un asset », point Mesh), puis `insert_asset` en mode Edit. Chaque Model inséré donne une MeshPart : la renommer comme sa pièce.
2. **Placement.** Dans un `Model` « Miasma » :
   - poser chaque MeshPart à `CFrame.new(origine_roblox)`, avec l'orientation identité, relativement au repère de l'arme. Les positions sont celles de `miasma.json`.
   - `OeilIris` et `OeilCornee` : Roblox recentre la pièce sur sa boîte. Poser `Position = centre_boite_roblox`, puis `PivotOffset = CFrame.new(pivot_offset_roblox)` pour que le pivot tombe au centre de la sphère.
3. **Cartes.** Publier chaque PNG en `Decal` et prendre l'id de l'image contenue (`docs/ui.md`). Mettre une `SurfaceAppearance` par MeshPart avec `ColorMap`, `NormalMap` et `RoughnessMap`. Pas de `MetalnessMap` : aucun métal.
4. **Propriétés particulières :**
   - `Bande` : `DoubleSided = true` (feuille de cuir dont le dessous se voit sous les rabats et aux croisements).
   - `OeilGlobe` : `ColorMap` seule ; rugosité 0,18 (pas de carte).
   - `OeilIris` : `ColorMap` seule, `AlphaMode = Transparency` (le bord de l'iris est découpé par l'alpha) ; rugosité 0,45.
   - `OeilCornee`, à comparer en jeu :
     - A : `Material = Glass`, `Transparency` ≈ 0,6, `Reflectance` ≈ 0,4 ;
     - B : pièce supprimée.

     L'iris n'a pas de reflet peint.
5. **Soudures.** Une pièce porte le Motor6D du viewmodel (le manche : `Bande`, comme le `Handle` du Ka-Bar). Toutes les autres lui sont soudées par `WeldConstraint`.
   - Exception : `OeilIris` et `OeilCornee` se soudent l'une à l'autre, puis à la lame par un joint orientable autour de leur pivot (pupille mobile).
   - Débattement sans contact avec la chair : 17° (`debattement_pupille_deg`).

## Repères

`miasma.json` → `reperes` :

| Repère | Rôle |
|---|---|
| `PriseBasse`, `PriseHaute` | Prises de la main sur le manche |
| `Pointe` | Bout de la lame |
| `OeilCentre` | Centre de la face de l'œil |
| `PivotOeil` | Centre de la sphère, enfoncée de 0,08 sous `OeilCentre` |

Axes : Roblox (x, y, z) = Blender (x, z, -y). La pointe est vers -Y Roblox, la face de l'œil vers +Z Roblox.

## Reste à faire après la publication

Voir `docs/assets.md`, « Ajouter un couteau » :

- viewmodel (copie de M9, pièce `Handle`) ;
- animations ;
- Tool et entrée du catalogue d'inventaire ;
- `WeaponConfig` et `ThirdPerson.Grip` ;
- `WeaponProfile` ;
- `verify_place`.

Comparer en jeu la cornée A et la cornée B. Vérifier dans Studio le sens du vert des normales, comme le demande `docs/assets.md`.
