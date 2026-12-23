# Assets : viewmodels, Tools, publication

Procédures détaillées pour modifier une arme et publier un asset. Les règles à ne jamais oublier sont résumées dans `CLAUDE.md`.

## Viewmodels et Tools (.rbxm)

Les viewmodels et les Tools sont versionnés en `.rbxm` binaires (Git LFS, `assets/rbx/**`) et synchronisés par Rojo :
une branche peut modifier une arme sans manipulation dans la place. Un fichier = une instance racine, nommée d'après le
fichier. Rojo gère `ReplicatedStorage.ViewModels`, `ReplicatedStorage.Tools` et `StarterPack` (vide depuis #267 : les
Tools sont donnés par le serveur selon l'inventaire, `InventoryStore`) : une instance ajoutée à la main dans Studio y est supprimée à la
connexion (patch de rattrapage du plugin, testé), et toute modification faite dans Studio est perdue si elle n'est pas
réexportée.

**Ne jamais réécrire un `.rbxm` pendant que Studio est connecté à ce serveur Rojo** (export, `git checkout`, `git pull`…).
Même à l'identique, Rojo envoie sur chaque `Model` du fichier un patch contenant `NeedsPivotMigration`, que le plugin ne peut
pas écrire : il remplace alors le `Model` par une copie venue de `/api/serialize`, qui n'a plus de `PrimaryPart` (Rojo 7.7.1).
Une instance créée à la main peut aussi se retrouver en double, avec un joint cassé : la pièce détachée tombe.
**Réparation : Disconnect puis Connect, et accepter le patch de rattrapage** (`PrimaryPart` rétablis, doublons retirés). Ne pas
sauvegarder la place avant.

Mettre à jour un `.rbxm` (après modification d'une arme dans Studio, ou pour ajouter une arme) :

0. Plugin Rojo : **Disconnect**, et rester déconnecté jusqu'à la fin de l'export.
1. Dans Studio (mode Edit), modifier ou ajouter l'instance sous `ReplicatedStorage.ViewModels` ou `ReplicatedStorage.Tools`
   (noms en `[A-Za-z0-9_-]`). Rojo n'écrit jamais vers les fichiers : la modification n'existe que dans Studio.
2. Depuis la racine du worktree : `lune run tools/rbxm/receive.luau` (serveur local, port fixe 34990, attend Studio ;
   un seul export à la fois, tous worktrees confondus).
3. Exécuter `tools/rbxm/studio_export.luau` dans Studio : via le MCP (`execute_luau`, contexte Edit, coller le contenu du
   fichier) ou la barre de commande (exige Game Settings > Security > *Allow HTTP Requests*). Il vérifie les noms (un
   fichier par instance, sans doublon) et que `ReplicatedStorage.Tools` ne contient que des Tools, sérialise (`SerializationService`)
   chaque viewmodel, chaque Tool, la map et ses matières (`MaterialService`, cf. `docs/maps.md`) et les envoie au
   serveur, qui écrit `assets/rbx/ViewModels/<Nom>.rbxm`, `assets/rbx/Tools/<Nom>.rbxm`, `assets/rbx/Maps/<Nom>.rbxm`
   et `assets/rbx/Materials/<Nom>.rbxm`, supprime les `.rbxm` qui n'existent plus dans la place, puis s'arrête. Si l'export
   échoue dans Studio, le serveur s'arrête en erreur sans rien supprimer.
   Export partiel : `lune run tools/rbxm/receive.luau Maps` et `ONLY = "Maps"` dans le script (seul ce dossier est
   écrit et nettoyé).
   Le MCP refuse l'envoi tant que `localhost:34990` n'est pas dans la liste HTTP autorisée de l'Assistant
   (« not in the Assistant HTTP allowlist », Studio > Assistant > Settings > MCP Permissions) : l'y ajouter une fois.
   Sans MCP : clic droit sur l'instance > *Save to File…* > `assets/rbx/<Dossier>/<Nom>.rbxm` (format binaire).
4. `rojo build default.project.json -o CSGO.rbxlx && lune run tools/rbxm/verify_place.luau` : relit la place produite,
   liste viewmodels et Tools (animations, sons, scripts, MeshParts, attributs), échoue si un viewmodel ou un Tool manque,
   si un `ViewmodelName` ne pointe vers aucun viewmodel, ou si une animation ou un mesh n'a pas d'id ; signale les Tools
   sans entrée dans `WeaponConfig.Weapons` (attribut `WeaponName`, sinon nom du Tool). Lancé aussi par la CI.
5. Reconnecter le plugin Rojo et accepter le patch de rattrapage, puis lancer le helper de playtest sur l'arme (étape `VIEWMODEL`).
6. Relire `git status` (l'export réécrit tous les fichiers) et commiter. Un `.rbxm` d'arme non modifiée peut différer de
   quelques octets d'un export à l'autre (constaté sur `AWP.rbxm` : 1 octet, ids identiques, cause inconnue).

Notes :
- Studio écrit les ids sous leurs noms récents (`AnimationContent`, `AudioContent`, `MeshContent`) : Lune 0.9 ne les
  expose pas tous ni ne relit tous les `.rbxm` de Studio (`Animation.Tags`), d'où la vérification sur la place XML
  produite par Rojo plutôt que sur les `.rbxm`.
- `MeshPart.MeshId` n'est pas modifiable par un plugin : Rojo 7.7 passe par son endpoint `/api/serialize` pour créer ces
  instances (testé en synchro live et à la reconnexion : aucun mesh vide).

Transition d'une place qui contient déjà ces instances (une fois, pour éviter les doublons et l'ancienne version) :
1. Studio en mode Edit, plugin Rojo déconnecté. Supprimer `ReplicatedStorage.ViewModels` (le dossier entier) et les Tools
   de `StarterPack` (`AWP`, `M9Bayonet` : une place d'avant #267 les y garde encore, le serveur les retire au démarrage
   avec un warn `[InventoryStore]`).
2. Connecter le plugin Rojo (port du checkout ou du worktree) : Rojo recrée le dossier et les Tools depuis `assets/rbx/`.
3. Vérifier qu'il y a un seul exemplaire de chaque, que les MeshParts sont visibles (pas de bloc gris) et qu'une arme
   s'équipe en playtest, puis sauvegarder la place (File > Save to Roblox).
   Si un MeshPart est vide : clic droit sur `ReplicatedStorage` > *Insert from File…* > le `.rbxm`, et le signaler.

## Effets du tir (flamme, rayon)

Code : `ShotEffects` (client), réglages et règles pures dans `ShotEffectRules` (testées). Une arme à distance porte sa
bouche de canon dans son viewmodel : l'Attachment `Barrel.ShootPart` (chemin `ShotEffectRules.MUZZLE_PATH`, à la sortie
du canon) et son `ParticleEmitter` `MuzzleEffect`, **désactivé** (`Enabled = false`) : le code l'allume par `Emit` à
chaque tir. Le modèle 3P clone les pièces du viewmodel (`WeaponThirdPerson`), il a donc la même bouche de canon, réduite
par `ScaleTo` avec le reste de l'arme.

- **Flamme :** forme, taille, couleur et durée sont celles du `MuzzleEffect` du `.rbxm` (texture 421803006, vie 0,1 s,
  `LockedToPart` pour suivre le recul). Seul le nombre de particules par tir est dans le code
  (`MUZZLE_EMIT_COUNT`) : elles naissent au même point, en ajouter rend la flamme plus opaque, pas plus grande.
- **Rayon :** `TRACER_WIDTH`, `TRACER_LIFETIME` (durée du fondu, courbe `tracerTransparency`), `TRACER_RGB`. Il part de la
  bouche du canon et finit au point d'impact du raycast de visée (le vide : portée `HITSCAN_RANGE`). Canon dans un mur
  (bouche au-delà de l'impact) ou rayon plus court que `TRACER_MIN_LENGTH` : pas de rayon. Le rayon reste fixe dans le
  monde : une caméra qui passe à moins de `HIDE_RADIUS` de lui (surf vers l'avant juste après le tir) le masque pour la
  frame. Le fondu passe par `FADE_STEPS` séquences précalculées (pas de `NumberSequence` créée par frame).
- **Chez les autres :** chaque `ShotFired` relayé par le serveur (joueurs et bots) allume la flamme du canon 3P du tireur
  et trace un rayon de ce canon au point que touche, chez le client, le rayon origine + direction relayées. Le tireur
  distant est dessiné en retard (interpolation) alors que l'origine relayée est à jour : comme dans CS, le rayon va du
  canon dessiné à l'impact réel, un peu de biais quand le tireur surfe vite. Seul un canon à plus de
  `MUZZLE_MAX_OFFSET` de l'origine (personnage pas à jour) fait partir le rayon de l'origine. La partie d'un rayon à
  moins de `NEAR_CAMERA` de notre caméra est retirée (`clipNearCamera` : tir qui nous touche, nous frôle, ou tireur
  collé à nous) : sinon le Beam, face à la caméra, couvre l'écran. Au plus `MAX_ACTIVE` rayons en même temps (au-delà,
  un tir relayé n'a que sa flamme) ; le tir local a toujours son rayon et compte parmi eux.
- **Effets de tir (#520, caisse d'effets #566) :** un effet est un item `effect` du catalogue (`InventoryRules.ITEMS` :
  nom, `appearance` listée dans la caisse, rareté, `shotEffect` = style joué, `inspiredBy` = skin du duo), obtenu par
  la caisse `crate.fx.serie1` (retirée de la vente le 18/11/2026 faute d'effets : rangée dans `ShopCatalog.OFF_SALE`,
  la remettre dans `CRATES` pour la revendre) et équipé dans l'emplacement `effect`, **indépendant du skin** (rien ne lie l'effet à
  l'arme ni au skin posé). Styles connus et interrupteurs : `ShotEffectRules.STYLES`. Le client lit l'effet du tir local
  dans `LocalInventory`, celui d'un tir relayé sur les attributs `EquippedItems` (effet en 4e champ, après la tenue) et
  `OwnedItems` du joueur tireur : rien de plus à envoyer, et les autres joueurs le voient. Les bots et le clip de la
  partie tirent le rayon ordinaire. Le son propre à un effet est prévu dans l'item (pas encore fait).
  Ajouter un effet : son item dans `InventoryRules.ITEMS`, son `appearance` dans la caisse (`ShopCatalog`), son style
  dans `STYLES` et `ShotEffects.show`, sa traduction de description (`Locale/en/Shop.luau`).
  **Méthode pour un nouvel effet (BALISE et CIRCUIT, 18/11/2026) :** un dossier de brief pour une IA externe (vidéos
  des effets existants filmés dans la démo de l'onglet EFFET, planche des skins AWP rendue par `render_views.py`,
  contraintes : lisible vu du tireur, ne cache pas la cible, 0,2 à 0,6 s, briques Roblox disponibles), l'utilisateur
  choisit sur les planches rapportées, puis chaque effet est comparé à sa planche, en vue du tireur et de côté, avant
  d'être montré. **Règle (utilisateur, 18/11/2026) : favoriser la 3D** (Parts néon ou modèle en volume, comme PAN ! et les
  cubes de CIRCUIT) pour tout élément qui doit se lire comme un objet ; un sprite plat « c'est moche ». Les sprites
  restent pour un éclat bref (étincelle) ou une marque d'impact, les Beams pour ce qui suit le rayon.
  Filmer la démo : enregistrer la fenêtre Studio à pleine résolution (`mss`), puis repérer les coupes entre les deux
  plans (écart moyen entre images > 20) pour retrouver les tirs. **Piège : le survol d'une carte se perd quand
  l'enregistrement met Studio au premier plan** (le vrai curseur remplace le curseur simulé) et la démo retombe sur
  l'effet équipé : équiper l'effet à filmer, puis remettre celui du joueur.
  - **TREMPE (`temper`) — mis de côté le 18/11/2026** (« du point de vue du joueur, c'est vraiment pas dingue » : vu du
    tireur, le ruban n'est qu'un court trait doré au bout du canon). Plus d'item ni de place dans la caisse, style
    désactivé dans `STYLES`, rendu gardé tel quel pour une reprise (#567) : repenser d'abord la vue du tireur. D'après une planche de concept faite par une IA externe sur brief (validée le 18/11/2026 :
    « ruban d'acier torsadé qui refroidit, écailles d'oxyde qui s'en détachent »). Ruban plus large (`TEMPER_WIDTH`) et
    plus long à s'effacer (`TEMPER_LIFETIME`), torsadé par une texture répétée qui défile (`TEMPER_RIBBON_IMAGE`, deux
    losanges à facettes inversées = une torsion, `TEMPER_TWIST_LENGTH`, `TEMPER_TWIST_SPEED`), couleurs de revenu de
    l'acier (`TEMPER_STOPS`, paille à la bouche → bronze → pourpre → bleu vers l'impact) recomposées à chaque frame :
    franges claires qui défilent, front qui ondule (`temperKeypoints`, 16 points, Roblox en accepte 20). Écailles
    (`TemperFlakes`, texture `TEMPER_FLAKE_IMAGE`) : un ParticleEmitter en volume par tiers du rayon, chaque tiers aux
    couleurs du ruban à cet endroit, qui refroidissent jusqu'au bleu-gris en tombant. Textures :
    `assets/effects/temper_textures.py`, publiées en Decal. **Piège : un Beam pose la hauteur de son image le long du
    rayon et sa largeur en travers.** La première texture, dessinée à plat (torsions côte à côte en x), donnait deux
    rangées de losanges, soit deux traits parallèles en jeu : le ruban est donc dessiné debout (64 x 512).
    **Piège : un Beam à `Segments = 1` n'interpole sa `ColorSequence` qu'entre ses deux bouts** (bleu → paille en passant
    par le gris, violet et bronze invisibles) : TREMPE en a 20 (`TEMPER_SEGMENTS`). `LightEmission` 0,25 : plus haut, les
    couleurs sont lavées vers le blanc ; teintes plus saturées que le skin, qu'un Beam plat rend plus pâles.
  - **Juger un effet du menu en capture :** il ne vit que 0,3 s. Depuis un `execute_luau` client, guetter dans
    `Terrain` le `Beam` `ShotTracer` allumé (`Enabled`, les rayons éteints restent en réserve depuis #606) (et dans
    `workspace.PanBurst` une copie hors de sa rangée, Y > -5000) du prochain tir de démonstration, en cloner une copie figée (transparence 0), figer les écailles (`TimeScale = 0` des émetteurs de
    `workspace.TemperFlakes`), capturer, puis tout détruire. Coordonnées de `user_mouse_input` : celles du viewport
    (sans la barre du haut, `GetMouseLocation` = y + 58) ; pour un bouton, passer plutôt son `instance_path`.
  - **PAN ! (`pan`) :** l'explosion de BD de la crosse du skin PAN !, en volume (rejet d'une version plate le
    18/11/2026 : « un petit modèle 3D, pas quelque chose à plat »). `assets/effects/pan_burst_3d.py` (Blender sans
    interface) reprend la fonction `burst` de `pan.py` et ses graines : plaque de contour noire, étoile rouge, cœur jaune
    en calques décalés en profondeur, « PAN ! » en relief (Impact, biseauté), cerne noir fait par le **biseau** de
    lettres noires (le `offset` de Blender soude les lettres en pavé), planche Workbench de face / trois quarts / profil.
    Publié en Model, inséré dans `ReplicatedStorage.Props.PanBurst` (5 MeshParts, couleurs du skin posées dans le
    `.rbxm`, face avant vers -Z, pivot au centre ; vérifié par `verify_place.luau`). `PanBurst` (client) en garde une
    réserve et recalcule chaque frame taille et place de chaque pièce : pop (`panFrame`), tourné de `PAN_TURN` au tir
    puis face à la caméra à la fin de la pose (`panTurn`, rend le relief visible), inclinaison tirée à chaque tir ; le
    rayon part du bord de l'explosion (`panTracerStart`). Chez le tireur : plus petite et plus près
    (`PAN_WIDTH_LOCAL`), absente à la lunette. **Exporter un seul prop sans réécrire les autres** (Studio connecté :
    réécrire `Crate.rbxm` est interdit) : `lune run tools/rbxm/receive.luau Props`, puis depuis Studio un POST du seul
    modèle sérialisé sur `/?path=assets/rbx/Props/<Nom>.rbxm` et un `/done` au corps autre que `OK` (export « partiel » :
    rien n'est supprimé, le serveur sort en code 1). Le modèle inséré porte un tag `Assistant:<guid>`, sauvé avec lui
    (sans effet, la caisse en a un aussi) : pour retirer la copie insérée à la main, ne pas filtrer sur ce tag.
  - **BALISE (`balise`, #567, validé le 18/11/2026) :** d'après une planche de concept faite par une IA externe
    (dossier de brief : vidéos des effets existants, planche des skins AWP, contraintes de lisibilité). Ruban de
    chantier (Beam texturé `BALISE_TAPE_IMAGE`, chevrons qui défilent) qui se déroule de la bouche à l'impact puis se
    rétracte vers l'impact (`baliseSpan` : les deux Attachments du rayon déplacés à chaque frame, pas de fondu) ;
    `BaliseMarks` : boucle zébrée qui tourne au canon (absente à la lunette) et trois chevrons qui s'ouvrent autour de
    l'impact à l'arrivée du ruban (ParticleEmitters en réserve, une particule chacun). Textures :
    `assets/effects/balise_textures.py`, publiées en Decal.
    **Piège : vu par le tireur, tout ce qui suit le rayon est en raccourci** (le canon est presque dans l'axe du
    regard : le ruban ne couvre qu'une cinquantaine de pixels). Un effet doit exister **au canon et à l'impact** pour
    le tireur ; c'est ce qui manquait à TREMPE.
    **Piège : une taille en studs à l'impact est minuscule de loin.** La marque d'impact suit la distance de la caméra
    (`baliseMarkSize`, angle constant, bornée) ; FOV vertical 90° sur ~760 px de haut : environ 8 px par degré, une
    marque de 0,05 × distance ne faisait que 24 px. `BALISE_MARK_ANGLE` 0,1.
    **Piège : couleurs sombres d'une texture (noir) = `LightEmission` 0** sur le Beam et les particules ; avec la lumière
    additive habituelle des rayons, le noir devient transparent. Le plan de côté de la démo (FOV 40°) grossit la
    marque deux fois plus qu'en partie : juger sa taille en 1re personne.
  - **CIRCUIT (`circuit`, #567, validé le 18/11/2026) :** remplace le rayon. Piste magenta presque droite à coudes de
    45° (`circuitPath`, Beams de piste et de halo par segment) construite depuis la bouche, impulsion claire qui la
    parcourt (`circuitProgress`), extinction de la bouche vers l'impact (`circuitFade`) ; étincelle en étoile au tir
    (sprite `CIRCUIT_FLASH_IMAGE`, `assets/effects/circuit_textures.py`) ; **composants en cube** (`CircuitCube` : douze
    arêtes néon et un cœur clair, Parts en matériau Neon recalculées à chaque frame, pop puis rotation qui montre le
    volume, `circuitCubeFrame`) au canon et à l'impact ; réseau de pistes fines qui pousse autour du cube d'impact
    (`circuitBranches`, Beams dans le plan de la caméra, carré au bout de chaque piste). Réserves : `CircuitTrace`
    (`CIRCUIT_MAX_ACTIVE` jeux de Beams, au-delà le rayon ordinaire) et `CircuitCube` (`CIRCUIT_CUBES`).
    Première version rejetée (« un peu simpliste ») : pastilles plates en sprite, piste qui zigzaguait sans arrêt
    (`CIRCUIT_RUN` { 4, 10 }), rien qui pousse à l'impact. Puis : « une sorte de composant 3D en cube, pas juste en 2D ».
    **Piège : le néon fleurit (bloom)** : vu de côté, le cube d'impact est une tache blanche les premiers 0,1 s avant de
    montrer ses arêtes.
  - **ÉCLAIR (`lightning`) :** un éclair (`LightningBolt`, forme et réglages dans `LightningRules`) à la
  place du rayon de balle, tronc brisé resserré au canon et à l'impact, branches et brindilles tirées à chaque tir,
  flash puis second flash puis fondu, lueur `PointLight`. Au-delà de `LightningRules.MAX_ACTIVE` éclairs en cours, le
  tir garde le rayon ordinaire. Purement visuel : trajectoire, dégâts et son inchangés.
  - **Lueur :** un Beam sans texture a des bords nets ; la lueur vient de couches superposées (`KINDS` : voile large
    très transparent, halo, cœur fin). Voile du tronc à plus de 0,6 stud : vu en enfilade (tir qui s'éloigne), chaque
    segment dessine un carré de lumière. Couleurs additives : un cœur blanc vire au jaune pâle sur le décor chaud de
    Dizzy, d'où un cœur teinté de vert.
  - **Coût :** chaque Beam coûte au tir (relier, allumer : quelques µs). Mesuré dans Studio (#520) : 2,3 à 4 ms par
    éclair avec une réserve commune et ~330 Beams, 1 à 2 ms avec une réserve par style (largeur et couleur posées à la
    création) et ~210 Beams. La réserve d'un éclair complet (`LightningRules.maxCounts`) est remplie au démarrage du
    client par lots (`LightningBolt.prewarm`), sinon le premier tir coûte ~6 ms. Ajouter du détail = plus de Beams :
    remesurer.
  - **Juger le rendu :** l'éclair ne dure que 0,25 s. Pour une capture, charger dans un `execute_luau` client
    `LightningRules` (le `require` du MCP a son propre exemplaire, le jeu n'est pas touché), y passer
    `LIFETIME` à 30, et appeler `spawn` d'une copie de `LightningBolt`. En mode Edit, un banc statique (Beams posés à
    la main d'après `LightningRules.build`) permet la vue de côté que la caméra du jeu interdit en Play ; poser
    `WorldPosition` d'un Attachment **après** l'avoir rattaché, sinon sa position est décalée de celle du parent.
- **Nouvelle arme à distance :** garder `Barrel.ShootPart.MuzzleEffect` dans son viewmodel (le copier de l'AWP), sinon
  elle tire sans flamme et son rayon part de l'œil.
- **Vérifier qu'un tir ne laisse rien :** les rayons sont une réserve permanente (#606) : `MAX_ACTIVE` jeux de deux
  `Attachment` et un `Beam` dans `Terrain`, tous nommés `ShotTracer`, créés au démarrage. Compter les `Beam` allumés
  (`Enabled`) : leur nombre revient à 0 après `TRACER_LIFETIME`, et le nombre total de `ShotTracer` ne grandit pas
  au-delà de la réserve (sauf tirs locaux au-delà de `MAX_ACTIVE` rayons en cours).
- **Mesures (#54, Studio) :** bouche du canon du viewmodel AWP à 8,5 studs de la caméra (un mur plus proche que ça :
  pas de rayon local) ; flamme 3P à 0,7 × la taille du viewmodel (`ScaleTo` réduit aussi les particules) ; créer un
  rayon coûte ~0,1 ms ; un tir relayé de bot donne un rayon qui part exactement du canon 3P.
- **Juger la flamme en capture :** elle vit 0,1 s et commence invisible (taille 0, transparence 1), donc la figer
  (`TimeScale = 0`) juste après l'`Emit` ne montre rien. Allonger plutôt `Lifetime` (par ex. 3 s, les courbes suivent),
  `Emit`, puis capturer avec `screen_capture` du MCP. La capture de fenêtre par `PrintWindow` (`capture_server.py`)
  montre bien le rayon, mais **pas les particules** : une flamme absente de ces images n'est pas une flamme absente.
- **Piloter un tir de test (MCP, contexte Server) :** le remote `DebugPlaytest` accepte les commandes du helper,
  `FireClient(player, id, "aim", { target = Vector3 })` puis `"attack", { tool = "AWP" }`. Un tir relayé de bot se
  simule par `ShotFired:FireClient(player, botCharacter, "AWP", origine, direction)` (vrai chemin de `ShotEffects`).

## Sons de l'AWP (#52, #488)

Les sons sont des `Sound` du dossier `Sounds` du viewmodel (`assets/rbx/ViewModels/AWP.rbxm`), joués par les marqueurs
`<Nom> Sound` des animations (`AnimationSoundSystem`). Le tir entendu par les autres joueurs réutilise le son `Shoot`
(`WeaponConfig.Weapons.AWP.RemoteShotSound`) : changer `Shoot` change les deux.

- **Tir (`Shoot`) :** « AWM/AWP FIRE » du Creator Store (`rbxassetid://6755643387`, son de Magmacow publié par
  Condecadence), 4,49 s, volume 0,5, validé à l'écoute en jeu (#488). Le critère « plus léger, peu de réverbération »
  de #52 était faux : l'AWP doit sonner **lourd**. Écartés à l'écoute : le Mosin-Nagant et le Kar98k (trop légers),
  « Heavy Sniper Fire 1 » (`87139385063956`) et « BARRETT .50CAL FIRE » (`6150717352`).
- **Chercher un son :** écarter les sons dont la description dit qu'ils viennent d'un autre jeu (CS, CoD, TF2…). Le MCP
  `search_asset` ne trouve rien avec plusieurs mots séparés par des espaces : chercher un mot (`sniper`, `barrett`,
  `awp`) avec `assetType = "Audio"` et `audioMaxDuration`.
- **Essayer un son :** changer `SoundId` de `ReplicatedStorage.ViewModels.AWP.Sounds.Shoot` en mode Edit (MCP), faire
  écouter, puis exporter (procédure « Mettre à jour un `.rbxm` » ci-dessus). En Play, le viewmodel déjà cloné sous la
  caméra garde l'ancien id : modifier aussi ses copies côté client (`workspace`, `Sound` nommés `Shoot`).
- **Export partiel `ViewModels` :** il réécrit aussi les viewmodels non modifiés (`Karambit.rbxm`, `M9Bayonet.rbxm`) avec
  quelques octets d'écart. Ne commiter que le viewmodel modifié.

## Douille éjectée (#237)

Code : `CasingEjection` (client), réglages et règles pures dans `CasingRules` (testées). Une arme qui éjecte porte sa
fenêtre d'éjection dans son viewmodel : l'Attachment `Handle.EjectPort` (chemin `CasingRules.PORT_PATH`), orientée
+X vers l'extérieur (côté droit de l'arme), +Y vers le haut, +Z vers l'arrière. Le modèle 3P clone les pièces du
viewmodel avec leurs enfants (`WeaponThirdPerson`) : il a la même fenêtre, réduite par `ScaleTo`.

- **Déclenchement 1P :** marqueur `Eject` de la piste `Shoot` (culasse en arrière, `docs/animations.md`), branché par
  `ViewmodelSystem.playAnimation`. Pas de douille si le viewmodel est masqué (lunette) à cet instant.
- **Chez les autres :** chaque `ShotFired` relayé (joueurs et bots) éjecte de l'arme 3P du tireur `CasingEjectDelay`
  plus tard (champ de l'arme dans `WeaponConfig`, instant du marqueur : l'arme 3P ne joue pas la piste ; sans ce champ,
  pas de douille 3P). L'état du client est revérifié à l'éjection (menu ouvert entre-temps : rien). La douille hérite
  du déplacement moyen de l'arme pendant ce délai (approximation ; un saut au-delà de `MAX_INHERITED_SPEED`, vitesse
  maximale d'un joueur plus une marge, est ignoré). Pas de douille pour un tireur à plus de `MAX_REMOTE_DISTANCE`.
- **Vol calculé :** arc balistique et rotation constante (`CasingRules.cframeAt`), dans le monde : la douille hérite de
  la vitesse du joueur (`MovementController.getVelocity`), comme dans CS. Forme : cylindre de laiton (`LENGTH`,
  `DIAMETER`, `COLOR_RGB`), à l'échelle de l'arme. Vitesse, dispersion, rotation, gravité et durée de vie dans
  `CasingRules`.
- **Pool :** au plus `POOL_SIZE` Parts ancrées, sans collision ni requête ni ombre, créées au premier besoin et
  réutilisées. Pool plein : une douille du joueur local prend la plus ancienne, celle d'un autre est abandonnée (elle
  ne chasse jamais celle qu'on voit devant soi). Dans `workspace` pendant le vol (pas sous la caméra : une caméra
  remplacée détruirait la pièce), `Parent = nil` ensuite. Pas de douille d'un tireur mort pendant le délai. Boucle
  `RenderStepped` (repère `douilles`) branchée seulement tant qu'une douille vole.
- **Échelle :** `CasingRules` est réglé dans le repère du viewmodel tel qu'il est stocké (échelle 1 en 1P). Ne pas
  lire `GetScale()` sur le viewmodel : il vaut 0,517 pour l'AWP (modèle mis à l'échelle à sa création), ce qui rendait
  la douille 1P deux fois trop petite et lente. Sur l'arme 3P (`Model` neuf passé par `ScaleTo`), `GetScale()` est
  bien l'échelle relative au viewmodel (0,7).
- **Vérifier qu'un tir ne laisse rien :** aucune pièce `ShotCasing` dans le `DataModel` après `LIFETIME`.
- **Nouvelle arme qui éjecte :** ajouter `Handle.EjectPort` à son viewmodel, le marqueur `Eject` à sa piste de tir et
  `CasingEjectDelay` (instant de ce marqueur) à son entrée de `WeaponConfig`.

## Publier un asset (Open Cloud)

Clé dans la variable d'environnement utilisateur `ROBLOX_OPEN_CLOUD_KEY` (scopes `asset:read` et `asset:write`). Créateur :
user 434916384, propriétaire de l'expérience.

```bash
bash tools/publish_asset.sh <fichier> <Animation|Model|Audio|Decal> <nom>    # écrit l'assetId sur la sortie standard
bash tools/anim/publish.sh <dossier> <prefixe> <Nom1> [Nom2 ...] # plusieurs animations, affiche Nom=id
```

- Animation : `.rbxm` ou `.rbxmx` contenant une KeyframeSequence. `rbxtemp://` est refusé en playtest : publier pour tester.
- Image d'interface : publier en `Decal`, puis prendre l'id de l'image contenue dans le Decal (voir `docs/ui.md`) : celui du Decal ne s'affiche pas.
  Sans Studio : `curl -H "x-api-key: $CLE" https://apis.roblox.com/asset-delivery-api/v1/assetId/<id du Decal>` renvoie
  une `location` ; le fichier qu'elle désigne (le Decal en XML) contient `id=<id de l'image>` (`curl --compressed`).
- Mesh : exporter avec `blender -b <scene.blend> --factory-startup --python tools/export_mesh_fbx.py -- <sortie.fbx>`, publier
  en `Model`, puis `insert_asset(assetId)` via le MCP Studio (mode Edit). On obtient un Model de MeshParts, sans import manuel.
- Axes : dans Blender, l'avant du modèle est +Y et le haut +Z ; Roblox reçoit `(x, z, -y)` et 1 unité Blender = 1 stud.
  `axis_forward` et `bake_space_transform` n'ont aucun effet : l'importeur Roblox donne toujours `(-x, z, y)` depuis un FBX
  brut (4 combinaisons testées). `export_mesh_fbx.py` compense donc par une rotation de 180° autour de Z.

## Caisse du shop (#332)

Source : `tools/shop/crate_model.py` (Blender sans interface). Une MeshPart par matière : `Interior`, `BodyPlanks`,
`BodyFrame`, `BodySteel`, `Rope`, et pour le couvercle (à ouvrir d'un bloc) `LidPlanks`, `LidFrame`, `LidSteel`,
`LidStripe` (bande de la collection). Origine au centre du dessous, avant vers -Y Blender (+Z Roblox), UV en
projection cubique (4 studs par unité). Couleurs et matières sont posées par le jeu (`CrateModel`, `CRATE_LOOK`), le
`.rbxm` ne porte que la géométrie ; `verify_place.luau` vérifie que les neuf pièces existent, et qu'il n'y a pas de
`LidStencil` dans le mesh.

**Pochoir du couvercle (#434)** : rien n'est écrit dans le mesh. `CrateModel` (`of`, à la place donnée par `src/shared/CrateStencil.luau`) ajoute à chaque caisse
de la vitrine et du socle une pièce invisible `LidStencil` (préfixe `Lid` : elle s'ouvre avec le couvercle) portant une
`SurfaceGui` à droite de la bande, en Oswald Bold couleur encre (24, 22, 20), éclairée comme le bois. Le texte vient de
`ShopCatalog.stencil` (testé) : code de série tiré de ce qui suit `crate.<arme>.` dans l'id, séparateurs retirés (`serie<n>` → `S<n>`, sinon
première et dernière lettre, `film` → `FM`), ou le champ facultatif `series` de la caisse, prioritaire (#454). Un test vérifie que
les caisses du catalogue ont des pochoirs distincts : en cas de collision (`foam` → `FM` comme `film`), donner un `series`
(« FO ») à la nouvelle caisse, jamais renommer un id déjà vendu (serveur, inventaires). Puis un tiret, puis le nom court de l'arme (`WEAPON_LABELS`, sinon l'id sans `weapon.` en
capitales). Une nouvelle caisse `crate.<arme>.<série>` reçoit donc son pochoir sans toucher au rendu. Sans série, le
pochoir est l'arme seule ; caisses de stock (racks, rangées vides) : pas de pochoir. Ne pas remettre de texte dans le
mesh : il serait le même sur toutes les caisses (l'ancien « S1-0332 » se lisait « série 1 » même sur les FILM).

**Place du pochoir (#456)** : `CrateStencil` (`AT`, `SIZE`, `INK_HEIGHT`) est la seule source des cotes, et deux contrôles
la relient au mesh. `crate_model.py` relit ces lignes (garder la forme `CrateStencil.AT = { a, b, c }`) et refuse
d'exporter si une pièce passe devant les lettres (bande, cornière, moraillon, cadre) ou si le pochoir flotte à plus de
`MAX_GAP` devant les planches. `verify_place.luau` compare les mêmes cotes aux boîtes des pièces de `Crate.rbxm`
(face avant de `LidPlanks`, bord droit de `LidStripe`) ; en Lune, le pivot se lit dans `WorldPivotData` (pas de
`GetPivot`). Caisse redessinée : régénérer, puis déplacer le pochoir dans `CrateStencil` si le générateur s'arrête.

1. `blender -b --factory-startup --python tools/shop/crate_model.py -- <sortie.fbx> [aperçu.png]`
2. `bash tools/publish_asset.sh <sortie.fbx> Model Crate` (id du Model).
3. Studio (réservé, connecté au worktree, mode Edit) : `insert_asset(<id>, parentPath = game.ReplicatedStorage.Props)`.
   L'insertion ajoute un `PackageLink` : le supprimer. Le pivot du Model arrive déjà au centre du dessous.
4. `lune run tools/rbxm/receive.luau Props`, puis `studio_export.luau` avec `ONLY = "Props"` ; détruire ensuite la caisse
   insérée à la main (Rojo la recrée depuis `assets/rbx/Props/Crate.rbxm`, sinon elle est en double).

Retirer une pièce sans changer le reste de la géométrie (#434) ne demande ni publication ni Studio. Lune ne relit pas le
`.rbxm` binaire (`MeshPart.Tags should be SharedString`), mais il relit la place XML de `rojo build` : y prendre
`ReplicatedStorage.Props.Crate`, détruire la pièce, puis `roblox.serializeModel({ crate })` vers `Crate.rbxm`. Comparer
ensuite toutes les propriétés des pièces restantes avant et après (même `MeshContent`, tailles, pivots), Studio
déconnecté de ce serveur Rojo.

## Couronne de mise à prix (#825)

Source : `assets/effects/bounty_crown.luau`, à exécuter dans Studio (mode Edit). Il assemble la couronne en Parts, puis la
**fusionne par couleur** (`UnionAsync`) : 114 pièces → 5 unions, plus `Base` (ancrée, dessous de la couronne) et `Volume`
(où naissent les éclats). **Aucune publication** : la géométrie des unions est dans le `.rbxm` (86 Ko), et Rojo la livre en
synchro live comme dans la place construite (vérifié). `verify_place.luau` contrôle les sept pièces.

1. `lune run tools/rbxm/receive.luau Props` (racine du worktree).
2. Copier le script dans `src/shared/__CrownGen.luau` le temps de la génération (Rojo en fait un ModuleScript), puis, en
   contexte `Edit` : `require(game.ReplicatedStorage.Shared.__CrownGen:Clone())`. Retirer la copie ensuite.
3. Le récepteur s'arrête sur « Export interrompu : partiel » : normal, seul `Crown.rbxm` est envoyé, rien n'est supprimé.
4. Comparer au rendu précédent (`KEEP_PARTS = true` garde la version en Parts dans `ReplicatedStorage.__CrownParts`, à
   supprimer après), de près, **de dessous** et de loin.

- **Pourquoi fusionner :** `Model:ScaleTo` coûtait 1,4 à 2,4 ms sur 114 pièces, jusqu'à 10 fois par seconde quand la
  distance change ; 0,09 à 0,13 ms sur la version fusionnée.
- **Piège : `UnionAsync` est refusé côté client** (« can only be called from the Server ») : impossible de fusionner au
  démarrage du jeu, d'où le `.rbxm`. Les unions se calculent à l'échelle 8 : à la taille 1, les pièces de quelques
  centièmes de stud sont trop petites.
- **Piège : faces à fleur.** Une doublure de même rayon intérieur que les bourrelets scintille, vue de dessous seulement.
- **`PrimaryPart` perdue** quand le `.rbxm` est réécrit pendant que Studio est connecté, et pas rétablie à la reconnexion :
  `BountyCrown.create` la repose d'après le nom de la pièce.

## Modèle d'arme procédural dans Blender (méthode du Ka-Bar, retiré en #703)

Sources retirées avec le Ka-Bar (#703), à relire dans l'historique git (`git show baf50b49:assets/kabar_knife/build_knife.py`) :
`build_knife.py` forme + UV, `make_textures.py` cartes PBR, `render_board.py` planche.
Dans Blender : `TEX_DIR` vers le dossier des textures, puis `exec` de `build_knife.py` **avant** `make_textures.py`
(le second réutilise les constantes du premier), puis `render_board.py`. Unité du modèle : le pouce (à recaler sur la M9 à
l'export). Trois objets, un par matériau (lame, ferrures, cuir), donc trois MeshParts et trois `SurfaceAppearance`.

- **Juger le matériau en aperçu matériau (`look`, `shading: material`), jamais en Workbench** : Workbench n'a aucun reflet et
  fait paraître n'importe quel métal en plastique. Se comparer à la M9 dans le même éclairage : `fetch_viewmodel.py` (section
  ci-dessous) donne son `.glb` et ses PNG, à importer dans Blender avec ses cartes branchées.
- **Valeurs PBR de la M9 à reprendre** : métal à 0 ou 1 (jamais 0,5), rugosité de 0,3 à 0,5 pour le métal, jamais 0,6 à 0,7.
  Le détail vient de stries fines étirées (brossage), pas de nuages à grande échelle (ça fait « vieille texture »).
- **Les PNG sont en sRGB direct** : une valeur de 0,07 est presque noire à l'écran, viser 0,25 à 0,4 pour de l'acier sombre.
- **Normales** : forces modérées. Un grain de cuir trop marqué (plis profonds, cellules larges) donne un crocodile ; relief de
  l'ordre de 0,006 en hauteur pour 1024 px. Sens des normales (Y vers le haut) à vérifier dans Studio.
- **Dépliage** : lame à plat par côté (moitié droite de la texture pour x >= 0, marquage d'un seul côté), pièces de révolution
  en cylindre (u = angle, v = y), garde et fonds plats en planaire dans la zone médiane de la texture (sinon stries radiales).

## Karambit : modèle CS:GO de Davidgnl7 (#695)

**Modèle en jeu depuis le 22/12/2026 : « Karambit CS:GO » de Davidgnl7, CC BY 4.0** (`assets/karambit_knife/SOURCE.md`),
crédité dans INFOS > CRÉDITS (`CREDITS` d'`InfosScreen`) : un modèle CC BY doit y citer titre, auteur, licence et
modification. Chaîne, dans `assets/karambit_knife/` : `csgo_import.py` (pose, découpe, UV), `csgo_textures.py` (cartes
peintes), `csgo_preview.py` / `.luau` (aperçu Studio sans publier), `export_csgo.py` (FBX), `csgo_install.luau` (viewmodel).

- **Publié** (créateur 434916384) : `Karambit_CSGO_Mesh` (Model, `Blade`, `Frame`, `Handle`, `HandleStuds`)
  `88519853502433` ; deux séries de cartes, `BLADE` (lame, anneau) et `GRIP` (manche), dans `texture_ids_csgo.json`.
- **Échelle comprise** : le mesh est publié à la taille du viewmodel (`Size = MeshSize`, pas de × 1,3 comme l'ancien).
- **Le manche n'a pas bougé** : pièces posées dans le repère de l'ancien `Handle`, `C1` du Motor6D `Handle`, pivots et `Grip`
  3P corrigés de l'écart entre les deux centres (0,018 stud). Les pistes publiées restent donc valables.
- **Aspect retenu : la passe 2** (lame sombre d'une seule matière). La lame plus claire de la passe 3 a été écartée.
- **`GetAssetFetchStatus` ne dit rien des cartes** : couleur, rugosité et métal restent à `None`, Roblox les charge en un
  paquet. Pour contrôler la première sortie d'une arme, `CaptureService:CaptureScreenshot` à l'apparition du viewmodel,
  puis les images dans des `ImageLabel`.

- **Brancher de nouvelles pistes** : `install_anims.luau` remplace les seules `Animation` du viewmodel (`docs/animations.md`).

## Karambit : ancien modèle CGTrader (#695)

**Modèle en jeu jusqu'au 22/12/2026 : le « Karambit knife » de CGTrader, licence Royalty Free** (source, licence et modifications :
`assets/karambit_knife/SOURCE.md`). Il est pris tel quel ; seuls l'échelle, l'orientation, le décimage et la découpe
changent. Chaîne : `cgtrader_import.py` (pose dans le repère du jeu), `cgtrader_lod.py` (réduction), `export_cgtrader.py`
(FBX), `cgtrader_maps.py` (cartes). Ids publiés : `assets/karambit_knife/texture_ids_cgtrader.json`.

- **Publié** (créateur 434916384, 2026-12-09) : `Karambit_CG_Mesh` (Model, 4 MeshParts `Handle`, `Blade`, `Frame`,
  `HandleStuds`) `129408120022401` ; une série de cartes pour les 4 pièces (atlas commun), Color `96670475351493`,
  Metal `72401066432069`, Normal `118237287803023` (convention OpenGL, vérifiée en jeu sous lampe rasante),
  Rough `90894189697166`.
- **Remplacer le mesh d'un viewmodel sans refaire la pose** : `MeshPart:ApplyMesh` (instance, joints et
  `SurfaceAppearance` gardés), `Size = MeshSize × 1,3` (échelle du couteau dans le viewmodel), positions relatives
  reprises du Model inséré (× 1,3), puis `Handle` décalé de l'écart entre la nouvelle et l'ancienne origine (axes :
  Blender (x, y, z) -> Roblox local (x, z, -y)) et `C1 = Handle⁻¹ · Part0 · C0`. **L'origine de l'ancien `Handle` est
  celle du mesh publié** (`CENTER_IN` de `fit_rest.py`), pas celle d'un modèle Blender plus récent jamais publié : la
  vérifier en prédisant la position relative d'une pièce existante (`Frame`) avant de décaler.
- **Ancien modèle par script (R1-R12, historique git)** : `build_karambit.py` formes + UV, `make_textures.py` cartes PBR,
  `render_materials.py` rendus Cycles avec la M9, `profile_fit.py` + `dump_tris.py` mesure du profil, `compose_board.py`
  planches. Son profil avait été recalé sur « Karambit knife » de k4p1 (Printables 622790, BSD) ; Printables donne les
  STL **sans compte** par son API GraphQL publique, Sketchfab, Thingiverse, Free3D, TurboSquid et CGTrader exigent un
  compte (pour CGTrader, l'utilisateur télécharge le fichier dans `Downloads`).
- **Mesure** : `blender -b --factory-startup --python assets/karambit_knife/dump_tris.py -- stl <ref.stl> <ref.npy> r` (ACP,
  mm -> pouces, `r` = retourné de 180° autour de X), idem `-- script assets/karambit_knife/build_karambit.py <notre.npy>`, puis
  `uv run assets/karambit_knife/profile_fit.py compare <ref.npy> <notre.npy> <planche.png>` : écart des contours dans les deux
  sens (max, moyenne, 95e centile en mm), points > 2 mm en jaune. Le repère du modèle **est** celui de la référence alignée.
- **Mise en place du modèle CGTrader** : `cgtrader_import.py` le pose dans le repère de l'ancien modèle (même longueur,
  trou de l'anneau sur `RING_C`, incliné de -14° pour superposer le manche), pour garder la pose de repos telle quelle.
- **Réduire un modèle acheté sans l'abîmer** (C2a, gros plans avant / après en lumière rasante) :
  - le Decimate Collapse déplace les sommets : bosse au milieu d'une lame plate, stries étirées, même à budget doublé ;
  - pour les surfaces planes par morceaux (lame, panneaux striés), utiliser la réduction planaire
    (`bmesh.ops.dissolve_limit`, 1-2°, `delimit={"UV"}`), qui ne bouge aucun sommet, puis trianguler ;
  - recopier les normales de l'original (DataTransfer `CUSTOM_NORMAL`) : `NEAREST_POLYNOR` sur une pièce planaire
    (`POLYINTERP_NEAREST` y laisse des reflets en traînée sur les rainures), `POLYINTERP_NEAREST` sur une pièce
    réduite par Collapse (`NEAREST_POLYNOR` y fait des plis).
- **Soie percée** : `build_slab(..., holes=[...])` loft le contour et chaque trou, puis `bmesh.ops.triangle_fill` bouche les faces
  planes en gérant le trou ; arêtes de ces faces marquées vives (sinon les longs triangles striaient l'ombrage).
- **Ancienne publication, remplacée** (créateur 434916384, 2026-12-08) : `Karambit_Mesh` (Model, 3 MeshParts) `72591875063755`, depuis
  `export_mesh.py` (studs, origine au centre des plaquettes). Images des `SurfaceAppearance` dans
  `assets/karambit_knife/texture_ids.json` (lame, soie, plaquettes × Color, Rough, Metal, Normal ; le Metal de la lame
  et de la soie est la même image), publiées par `tools/skins/publish_skin.py` sur un dossier `<x>/Karambit/Karambit_*.png`.
- **Viewmodel sans animations** (pose de repos provisoire) : clone d'un viewmodel à bras fins (`ViewModels.M9Bayonet`), dossier
  `Animations` vidé, le rig affiche sa pose statique (C0/C1). La caméra du jeu est la `HumanoidRootPart`
  (`PivotTo(cam.CFrame)`) : un aperçu fidèle = clone ancré, `PivotTo` sur une caméra `Scriptable` au FOV 90, capture
  recadrée au centre en 16:9 (viewport de Studio ≈ 2,4:1). La main de l'ancien Ka-Bar au repos était cachée dans le bout de
  l'avant-bras, à x 0,93 / y -0,71 en coordonnées écran ; une poignée courte y disparaît. Pour le karambit, le bras droit
  a été tourné autour de l'épaule (25,8°, `RightShoulder.C1` recalculé) pour amener le poing à x 0,44 / y -0,61 (réf.
  5:33). La Handle est posée dans le repère caméra, puis `C1 = Handle⁻¹ · RightHand · C0`.
- **Tester une arme hors équipement** sans toucher à la sauvegarde (l'équiper passe par le DataStore réel) : en playtest,
  une fois la partie lancée (le sac est vidé à l'apparition), cloner le Tool dans `Backpack`, puis `DebugPlaytest`.
- **Rendu 3D de Studio tout blanc** (Edit et playtest, interface 2D visible) : ni l'éclairage ni l'atmosphère n'y sont
  pour rien. Seul un redémarrage de Studio l'a corrigé (08/12/2026).
- **Lame dépliée en bande** : u = position le long de la lame, v = hauteur au-dessus du tranchant (même échelle partout) ; la
  texture lit `BLADE_PROFILE` pour placer la limite du biseau (40 % de la hauteur) sans projection.
- **Essayer des cartes sans publier** (`EditableImage` + `Content.fromObject` sur une `SurfaceAppearance`) : marche en
  mode Edit, refusé en playtest client (« EditableImage is not accessible », réglage Sécurité de l'expérience, non
  touché). Studio a un **budget mémoire** pour ces images : passé le budget, une nouvelle image se crée sans erreur mais
  ne s'affiche pas (la pièce garde l'ancien rendu). Les anciennes images restent vivantes via l'historique d'annulation :
  réécrire les pixels dans les images existantes plutôt qu'en créer, et `:Destroy()` celles qui ne servent plus.
  Peindre par lignes avec un `task.wait()` toutes les 8 lignes (256 px sans pause figent Studio).
- **Teinte de l'acier sous l'éclairage du jeu** : `Ambient` et `OutdoorAmbient` sont violets (B > R > G) ; un gris neutre
  sort rose-violet (saturation 0,22-0,26). Compensation dans la carte de couleur, sans toucher à l'éclairage :
  R × 0,92, G × 1, B × 0,86 → saturation 0,04-0,10 (gros plan, repos au crépuscule). Mesure : masque vert néon de la lame
  sur la même caméra, puis saturation HSV de la couleur moyenne et centiles de luminance (`assets/karambit_viewmodel/measure_blade.py`).
- **Matière retenue (R3)** : celle de la lame de la M9, mesurée sur ses cartes (`fetch_viewmodel.py`) : plat revêtu
  sombre (couleur 0,19, métal 0, rugosité 0,40), biseau du tranchant en acier brossé (0,53, métal 1, rugosité 0,32),
  rien d'autre de clair. La réf. au repos (5:33) a la lame sombre avec seul le tranchant clair ; le gros plan Inspect
  est éclairé et trompe. Pas de compensation de teinte : se comparer à la M9 posée à côté, même éclairage.
- **Pose de repos** (`fit_rest.py`, R4) : d'abord le couteau seul, calé sur tout ce qui se voit sur la réf. (centre et
  ergot de l'anneau, aspect de l'anneau ≈ 0,6, tranchant et dos de la lame, pointe), poids fort sur l'anneau et sur la
  lame. **L'anneau fixe l'axe du manche** : sans lui (R3), la lame se superpose en 2D mais le couteau est tourné
  autrement en 3D, et l'anneau finit dans le bras. Puis le bras, couteau figé : le manche traverse le bout de
  l'avant-bras, côté haut de la section (phalanges), bout à ≤ 0,45 stud de l'axe du manche. Contrôle d'occultation par
  rayons exacts contre la boîte de l'avant-bras (l'ancien `occlusion` de `build_poses.py` sous-estime).
- **Relief des faces du manche (R10-R11)** : faces bouchées par `mathutils.geometry.delaunay_2d_cdt` (contour figé + grille
  de points intérieurs, plus serrée là où le relief varie, + points posés de part et d'autre des bords des creux et des
  panneaux pour des arêtes nettes sans marches), puis chaque point décalé selon `relief(y, z)`. La subdivision d'arêtes
  des faces bouchées par `triangle_fill` donne des triangles effilés le long d'un dos cranté : à éviter. Un creux ne doit
  ni dépasser l'épaisseur des plaquettes moins celle de la soie (sinon la soie perce le fond), ni toucher le bord du
  manche (cassure). Contour vérifié sur la réf. de profil de l'utilisateur à < 1 % (`overlay.py` du brief R10).
- **Skin de la lame (R6)** : en plein jour au lieu de capture, la matière M9 telle quelle sort gris-bleu (saturation
  0,21, ambiance violette du jeu, le gris-bleu n'est pas une carte) ; couleur ×(1,07 ; 1,07 ; 0,845) et biseau de
  0,08 po : saturation 0,04, luminance p10/p50/p90 0,19/0,34/0,40 pour 0,19/0,32/0,55 sur la réf. 5:33. Le liseré rouge
  sur les faces tournées vers le bas vient du ciel orangé du jeu (il reste sans bras), pas d'une carte.
- **Lame et FOV (R5)** : notre profil colle au karambit CS:GO de RataMojada (recalé sur le manche : écart max 1,7 mm,
  même largeur de lame, même enroulement). Sur la réf. 5:33, la lame paraît moins enroulée qu'en jeu parce que CS:GO
  rend le viewmodel à ≈ 47-54° de FOV vertical, le jeu à 90° : au FOV de CS:GO, le même modèle tombe à ≤ 15 px de tous
  les relevés, à 90° la lame s'en écarte jusqu'à 29 px. Retoucher le profil pour la vue de repos le ferait diverger du
  modèle CS:GO partout ailleurs.
- **Bras fins et poing** : avec une section carrée à bout plat, couvrir tout le manche fait dépasser le bout du bras de
  160 à 235 px (sur 1920) au-dessus du couteau ; le gant de la réf. dépasse d'≈ 70 px. Limiter le dépassement à 80 px ne
  couvre que 72 à 76 % du manche (`fit_rest.py` : `KARAMBIT_ARM_ANGLE`, `KARAMBIT_MAX_OVER_PX`).
- **Captures de la tenue** : jamais dans le spawn de ski2 (trop sombre). Décor de capture : caméra à (16, 800, 3313),
  regard -Z, mur gris clair 400 × 300 à 40 studs devant, `ClockTime` 13.

## Balisong : modèle Sketchfab « NOX Balisong » (#725)

**Modèle de Frobin_G, licence CC BY 4.0** (crédit et modifications : `assets/balisong_knife/SOURCE.md` ; crédité dans INFOS > CRÉDITS,
liste `CREDITS` d'`InfosScreen`, #842 : tout asset CC BY ajouté au jeu y prend une entrée). Même démarche
que le karambit et l'OTF : pris tel quel, seuls l'échelle, l'orientation, la découpe et les cartes changent. Chaîne :
`balisong_import.py` (pose, pièces, pivots, contrôle de course ; bibliothèque des autres scripts), `balisong_maps.py`
(cartes, marquages effacés), `export_balisong.py` (FBX en studs), `balisong_boards.py` + `balisong_compose.py`
(planches). Le GLB source (12 Mo) n'est pas versionné : le copier hors du dépôt et passer son chemin aux scripts.

- **GLB regroupé par matériau, pas par pièce** : séparer les îlots **soudés** (arêtes communes + sommets confondus à
  1e-5 près ; sans la soudure, un manche se défait en ~90 îlots aux coutures UV), puis les ranger par position. Ici :
  2 gros îlots = les manches, un îlot de 140 faces au bout = le loquet, le reste (clip, vis, goupille du loquet) va au
  manche de son côté. Garder les asserts sur les comptes : un autre GLB doit faire échouer le script, pas le tromper.
- **Nœuds Sketchfab** : `Sketchfab_model` porte une rotation de présentation quelconque ; partir du maillage tel
  qu'importé (objets remis à l'identité), il est aligné sur les axes. Un second import dans la même scène renomme les
  matériaux (`07___Default.001`) : indexer par le nom sans suffixe.
- **`rotation_mode` QUATERNION** : l'importeur glTF le laisse sur les objets ; une copie aussi. `rotation_euler` est alors
  ignorée **sans erreur** (poses identiques, contrôle de collision faussement vide). Le passer en `XYZ`.
- **Pivots : ne pas prendre la première goupille venue.** Les goupilles modélisées en haut des manches sont des « zen
  pins » (butées, en face des cercles sombres peints sur le talon) ; les vraies vis de pivot ne sont que peintes (têtes
  Torx dans la carte de métal, relevées en UV puis placées en 3D, `uv_to_point`). Juger un axe sur la position
  **fermée** : avec les zen pins, la pointe dépassait de 7 mm et les manches se croisaient dès 30° ; avec les vis, aucune
  face croisée de 0 à 165°, pointe couverte de 12 mm, goupille d'arrêt de la lame posée sur le manche. La position
  fermée est le reflet de l'ouverte par rapport au pivot : une erreur de 0,1 mm sur l'axe la décale de 0,2 mm (le fil
  frôle le fond du canal) ; la hauteur des axes est reprise des zen pins, sur l'axe du manche.
- **Collisions sur des coques ouvertes double face** : `BVHTree.overlap` compte aussi les contacts rasants (lame posée
  dans le canal, manches fermés l'un contre l'autre), et un test « dedans / dehors » par la normale la plus proche donne
  des enfoncements fantômes. Juger par des **coupes** (intersection des triangles avec un plan, `section_segments`).
  Vérifier aussi que le test détecte un croisement provoqué (manche décalé de 0,3 po : 1 279 paires).
- **Manches** : chacun est un U qui enjambe l'épaisseur de la lame, ouvert vers l'extérieur une fois le couteau ouvert ;
  fermé, la lame loge dans les deux canaux. `BiteHandle` (côté fil, -Z) se ferme à +180° autour de +X, `SafeHandle` à
  -180° ; le loquet tourne avec `BiteHandle` et se retourne de 180° sur son axe pour verrouiller les manches fermés.
- **Marquages** : la gravure est dans la couleur, la rugosité et surtout le **métal** (lettres en acier nu sur le
  revêtement noir), pas dans la normal map ; relever les zones sur la carte de métal. Méthode de l'OTF (morceau voisin
  recopié sur toutes les cartes, niveau recalé) ; une zone du talon sans voisin libre reprend la face opposée au même
  endroit, une fois l'autre marquage effacé (ordre de `MARKS`).
- **Deux jeux de cartes** (`Balisong_Blade_*`, `Balisong_Handle_*`), pas d'atlas : chaque matériau remplit déjà son image
  2048 ; un atlas 1024 commun diviserait par deux la résolution de chacun pour 4 images de moins à publier.
- **Vue du tireur** (`planche_vue_tireur.png`) : poing approximatif (boîte) dont l'avant affleure l'avant du manche, même
  pose pour le balisong, le karambit et l'OTF (#722, FBX gardé dans `worktrees/.briefs/otf-e1/`) : lame hors du poing
  102,6 / 55,9 / 77,6 mm, avant du poing -> pointe 191 / 160 / 158 px (1920 × 1080).

### Balisong en jeu (#725 : admin seulement)

- **Publié** (créateur 434916384, 2026-12-15) : `Balisong_NOX_Mesh` (Model, 4 MeshParts `Blade`, `SafeHandle`,
  `BiteHandle`, `Latch`) `101946360410342` ; deux jeux de cartes, ids des images dans
  `assets/balisong_knife/texture_ids.json` (lame : Color `114811833172034`, Metal `90688491908402`, Normal
  `83874559843964`, Rough `107996425097223` ; manches et loquet : Color `137318890995783`, Metal `135972841078943`,
  Normal `129385890166007`, Rough `74709665882183`), publiées par `tools/skins/publish_skin.py` sur un dossier
  `<x>/Balisong/Balisong_*.png`.
- **Repère du Model inséré** : Blender (x, y, z) -> Roblox local **(x, z, -y)** : pointe à -Z, dos à +Y, épaisseur sur X
  (pas le (-x, z, y) annoncé par `export_balisong.py`, vérifié sur les positions relatives des pièces).
- **Montage** (viewmodel parti d'un clone de la M9 ; ses animations propres : `docs/animations.md`, « Balisong ») : la `Handle` est une `Part` **invisible** de 0,2 au
  milieu des deux pivots, repère du Model ; elle garde le Motor6D `Handle` (RightHand -> Handle) que les animations de la
  M9 pilotent, seul son `C1` change (`C1 = K⁻¹ · C1_M9`, `K = CFrame.new(0, 0, -0.72) · rot` dans le repère de l'ancienne
  Handle : pointe -Z -> +Z, tranchant -Y -> +X). Les pièces (× 1,3, attribut `KnifeScaled`) pendent à des Motor6D rangés
  dans un dossier **`KnifeJoints`** : Handle -> SafeHandle (manche tenu), SafeHandle -> Blade sur l'axe du pivot côté
  dos, Blade -> BiteHandle sur l'axe côté fil, BiteHandle -> Latch sur l'axe du loquet (`C0`/`C1` posés sur les axes,
  rotation nulle : une future animation n'a qu'à tourner le `Transform` autour de X). Le dossier évite que le 3P
  (`WeaponThirdPerson.buildModel`, qui clone les pièces enfants directes) et le ragdoll (`convertMotor`) ne récupèrent
  des joints qui pointent vers le modèle source.
- **Prise recalée** : sur l'axe de la M9, l'avant-bras fin couvre z ∈ [-1,90 ; -0,78] (repère de l'ancienne Handle) ;
  l'origine du balisong à -0,72 met l'avant du poing au pivot. Les manches (1,98 stud à × 1,3) vont jusqu'à -2,63 : leur
  queue sort de 0,73 stud de l'arrière du bras, visible quand l'animation montre le bras de dos (estoc, slash).
  Vu avec les pistes de la M9, remplacées le 22/12 par celles du balisong et leur prise, validées par l'utilisateur. Ne pas
  reculer le couteau : il recouvrirait le talon de la lame.
- **Taille : A retenue le 15/12** (taille réelle × 1,3, comme le karambit ; c'est l'échelle du `.rbxm`). La variante
  B (× 1,15 de plus) est rejetée par l'utilisateur : « avec B le manche est énorme ».
- **Mesure au repos** (FOV 90, même caméra, lame hors du poing le long de l'axe) : A 1,72 stud / 325 px en 1080p
  (B rejetée : 1,98 / 377 px), M9 2,64 / 504 px (garde comprise), karambit ≈ 0,9 / ≈ 225 px.
- **Piège : `PivotOffset` du FBX.** Les MeshParts d'un Model inséré gardent un `PivotOffset` au repère Blender ;
  `WeaponProfile.of` prête la pièce de référence comme `PrimaryPart`, la boîte suit alors ce pivot et la vignette sort
  de travers (balisong vertical). Remettre `PivotOffset = CFrame.new()` sur les pièces avant l'export du `.rbxm`.
- **Captures 1P en mode Edit** : clone ancré du viewmodel, `Animator:LoadAnimation` + `Play`, attendre `Length > 0`,
  `TimePosition` puis `AdjustSpeed(0)`, `Animator:StepAnimations(0.001)` ; capturer avec `camera_position` /
  `look_at_position` de `screen_capture` (sans eux, la capture prend la caméra de l'éditeur, pas `CurrentCamera`).
- **3P à l'écran** : le client ne pose pas la tenue `Melee` sur son propre personnage ; pour voir l'arme tenue, l'équiper
  à un bot figé (`DebugBotsFreeze`) en contexte serveur (`Humanoid:EquipTool`).

## AWP : modèle procédural (#403)

Source : `assets/awp/` (remplace `assets/sniper/Sniper.blend`, fusil générique à crosse en bois, qui ne sert plus qu'aux
anciens outils de `tools/skins/make_skins.py`). Skins de l'AWP : « Skins dessinés de l'AWP » ci-dessous. Tout se refait
sans interface :

```bash
blender -b --factory-startup --python assets/awp/build_awp.py -- <abs>/assets/awp/AWP.blend   # formes, UV, matériaux
blender -b assets/awp/AWP.blend --factory-startup --python tools/skins/bake_maps.py -- <cuisson>
uv run assets/awp/make_textures.py <cuisson> assets/awp/textures                             # cartes PBR d'origine
blender -b --factory-startup --python assets/awp/build_awp.py -- <abs>/assets/awp/AWP.blend   # rebranche les cartes
blender -b assets/awp/AWP.blend --factory-startup --python assets/awp/render_board.py -- <dossier> new
uv run assets/awp/compose_board.py <dossier> references/awp_reel/L115A3_sniper_rifle.jpg references/skins/AWP/Default/01-repos.png <planche.jpg>
```

- **Repère hérité de l'ancien modèle** : bouche vers -X, haut +Z, droite du tireur +Y, origine = `Joint` du viewmodel,
  1 unité = 1 stud en 1P. L'œilleton (X 1,42, axe à Z 0,5) et la bouche (X -5,45, Z 0) sont à la place de ceux de
  l'ancien : ce sont les deux points que suivent les pistes (`build_anims.py`, `EYE_REST`, `MUZZLE_REST`), le cadrage
  ne bouge pas. Pivots gardés : culasse (0,95 ; 0 ; 0), chargeur (0,29 ; 0 ; -0,45), détente (1,06 ; 0 ; -0,36).
- **Proportions** relevées sur une photo de profil (L115A3, Wikimedia Commons, `references/awp_reel/`, non versionné) :
  `X(px)`, `Z(py)` de `build_awp.py`. La planche superpose le modèle à la photo (vue 2) : un écart s'y voit tout de suite.
  Lunette montée 0,10 plus haut que sur la photo pour garder l'œilleton à Z 0,5. La lunette suit l'AWP de CS2 plutôt
  que la photo : tourelles basses (celle de la photo, 0,42 au-dessus de l'axe, rendait mal au repos) et oculaire
  resserré avant son évasement final. Toucher la géométrie déplace la boîte de l'arme qui normalise la cuisson : toutes
  les cartes changent un peu, les republier toutes.
- **Tube fermé derrière les verres** : `ScopeLens` est en Glass à 60 % de transparence ; un tube ouvert laisse voir le
  décor à travers la lunette. Le profil de la lunette se ferme par un fond noir juste derrière chaque verre.
- **Dépliage** : îlots en unités monde (faces planes à plat, pourtours en bandes, pièces de révolution en cylindre), coupés
  en tronçons de 1,5, rangés par un empaquetage déterministe. Métaux et lunette : une densité commune, 226 px/unité en
  1024, figée (`METAL_DENSITY`) depuis que le châssis, qui la fixait, a ses propres cartes. **Châssis (#624)** : crosse
  (`WOOD_STOCK`) et garde-main (`WOOD_GUARD`) ont chacun leur carte, dépliée par zones (`ZonedAtlas`, détails dans
  « Redéplier les UV d'un matériau » plus bas).
- **Booléens** (fenêtre d'éjection, évents du frein) : seulement sur une coque isolée, puis fusionner. Sur un maillage
  qui contient plusieurs coques qui se chevauchent (canon + frein, boîtier + rail), le booléen EXACT jette des pièces.
- `ob.dimensions` reste périmé après un `bmesh.to_mesh` tant que `view_layer.update()` n'a pas tourné.
- **Couleurs** (`make_textures.py`) : vert olive tirant sur le kaki, lunette peinte du même olive (comme l'AWP Default
  de CS2), bagues et tourelles noires moletées, culasse en acier nu. Le rendu Cycles de `render_views.py` délave l'olive
  sous sa lumière principale : juger en jeu.
- **Publication** : `export_mesh_fbx.py --no-turn` (repère des meshes de l'AWP), `publish_asset.sh … Model`, cartes par
  `tools/skins/publish_skin.py` sur un dossier `<x>/AWP/<PREFIXE>_<Carte>.png` (ids dans `assets/awp/texture_ids.json`).
- **Poser le modèle sur le viewmodel** (Studio, mode Edit, MCP) : `insert_asset` dans `ServerStorage`, puis pour chaque
  pièce `ApplyMesh`, `Size` du mesh inséré et `CFrame` = `Joint.Position + (cx, cz, -cy)` (centre de la boîte Blender)
  avec la rotation de l'ancienne pièce. Joints : désactiver les Motor6D de l'arme, garder leur repère de pivot monde
  `J = Part0.CFrame * C0`, puis `C0 = Part0⁻¹ J`, `C1 = Part1⁻¹ J` : les pistes publiées s'appliquent telles quelles.
  `Barrel.ShootPart` garde sa position monde ; `Handle.EjectPort` va sur la nouvelle fenêtre (X 0,22, côté +Y).
- **3P** : `ThirdPerson.Grip` est la Handle (centre du boîtier) dans le repère de la main : un déplacement du centre
  de la Handle se compense par `Grip * CFrame.new(0,7 · L(c_neuf - c_ancien))`, avec L = (-X, Z, Y) du repère Blender.
- **Rig d'animation** : `assets/awp/update_anim_rig.py` remplace les pièces de l'arme de `AWP_Viewmodel_Anims.blend`
  (origine au centre de chaque pièce, comme une MeshPart), sinon `frames_<Nom>.json` place les nouvelles pièces aux
  centres des anciennes.

## Aperçus three.js (skins, nouveaux modèles)

> Piste abandonnée pour créer un modèle ou un skin (essai jeté le 2026-11-10) : modéliser dans Blender (section ci-dessus). Les
> étapes de `fetch_viewmodel.py` restent utiles pour récupérer un modèle du jeu.

Tant qu'un élément n'est pas défini (skin, matière, nouvelle arme), on ne cherche ni dans le Blender ouvert ni dans
Studio : on montre à l'utilisateur une page three.js avec des variantes numérotées sur le vrai modèle, il répond par
numéro (« la 3 avec la lame de la 5 »), on refait la page. Ce n'est pas un outil qu'il manipule : il regarde et tourne le
modèle, les variantes sont produites par Claude.

**Règle : une variante est faite de PNG** (`Color`, `Rough`, `Metal`, `Normal`, les cartes de la `SurfaceAppearance`),
jamais d'un effet propre à three.js. C'est ce qui permet de publier telle quelle la version retenue. Le rendu three.js
(éclairage neutre, ACES) reste proche de Roblox sans être identique : la validation finale se fait en jeu.

1. **Le modèle en `.glb`**, hors du dépôt (`%TEMP%/preview/<arme>/`), avec un manifeste `.json` qui liste les textures
   actuelles de chaque matériau :
   - depuis la source Blender (l'AWP : `assets/sniper/Sniper.blend`) ; écrit aussi le dépliage UV de chaque matériau en
     SVG (`<sortie>_uv_<MATERIAU>.svg`), pour dessiner une texture qui tombe au bon endroit :
     ```bash
     blender -b assets/sniper/Sniper.blend --factory-startup --python tools/preview/export_glb.py -- "$TEMP/preview/awp/awp.glb" assets/sniper/textures
     ```
   - depuis le jeu, pour une arme sans source Blender (la M9, mesh du Creator Store) ou pour voir ce que le jeu affiche :
     lit la place construite par Rojo, télécharge meshs et cartes par Open Cloud (un matériau par pièce, nommé comme
     elle ; bras ignorés ; dépliage UV en SVG comme ci-dessus). La clé `ROBLOX_OPEN_CLOUD_KEY` doit avoir le scope `legacy-asset:manage` (Asset Delivery) ;
     sans lui : `Scope not authorized`. Meshs Roblox v2 à v7 lus, y compris compressés en Draco (cas des meshs publiés récemment ; normales recalculées).
     ```bash
     uv run tools/preview/fetch_viewmodel.py M9Bayonet "$TEMP/preview/m9/m9.glb"
     ```
2. **Les variantes** dans un `spec.json` (format en tête de `tools/preview/make_preview.py`) : chaque variante remplace,
   matériau par matériau, les cartes du manifeste par un PNG, une teinte (`"#rrggbb"`) ou un nombre (rugosité, métal).
   Les PNG des pistes vont à côté du spec, hors du dépôt.
3. **La page** : `uv run tools/preview/make_preview.py <spec.json> <sortie.html>`. Tout est dans le fichier (seul three.js
   vient de jsDelivr). Avec `"height": 560` et `"maxSize": 512` dans le spec, elle s'affiche dans la conversation
   (`html_render` de T3) ; sans, elle prend tout l'écran du navigateur. L'aperçu sans GPU de T3 (`html_preview`) dépasse
   son délai au-delà d'environ 3 Mo : réduire `maxSize` pour un contrôle.
4. **Version retenue** : voir « Skins d'arme (#268) » ci-dessous (la méthode des skins a changé : plus de three.js).

## Skins d'arme (#268)

Un skin est un item de l'inventaire (`InventoryRules.ITEMS` : `skin.<arme>.<nom>`, `name` affiché, `appearance`), choisi
à l'écran d'équipement et rendu partout où l'arme apparaît : 1re personne (`ViewmodelSystem`), arme vue par les autres
(`Weapon3PStash.equip` côté serveur, qui ressort de la réserve du personnage le modèle déjà construit par
`WeaponThirdPerson.build`, skin lu dans l'équipement du joueur), personnage de l'accueil (`MenuScene`),
grand rendu et cartes de l'écran d'équipement (`UIKit.weaponSilhouette`). Tous passent par `WeaponSkins.apply`.

**Un script de jeu ne peut pas écrire les cartes d'une `SurfaceAppearance`** (`ColorMapContent`… : sécurité plugin). Les
`SurfaceAppearance` d'un skin sont donc toutes faites : `assets/rbx/Skins/<Viewmodel>/<skin>.model.json` (Rojo :
`ReplicatedStorage.Skins.<Viewmodel>.<skin>`, une par pièce, nommée comme elle), et le jeu les clone sur les pièces de
l'arme clonée. Le skin d'origine reprend les `SurfaceAppearance` du viewmodel. Le viewmodel 1re personne est cloné une
fois par session (cache) : seules ses `SurfaceAppearance` changent quand le skin change.

Sources versionnées : `assets/skins/<skin>/<Viewmodel>/<PREFIXE>_<Carte>.png` (LFS, un dossier par arme) et
`assets/skins/<skin>/ids.json` (ids des images publiées). Pas de skin par défaut : ils viendront des caisses, l'admin a
tout le catalogue.

### Rendus du catalogue et planches de tri (#631)

`docs/skins/rendus/<awp|m9>_<appearance>.png` contient un rendu par skin, sans titre de caisse : l'AWP de profil
gauche, la M9 en vue `lame`, sur fond transparent recadré. Les rendus sont faits par Cycles (`render_views.py`), plus
clairs qu'en jeu. `tools/skins/catalog_boards.py` recompose les planches à partir de ces rendus et de `ShopCatalog` :
une planche par saison (armes mêlées), puis une par arme ayant une réserve, ou une planche par arme avec `--by-weapon`.
Le script lit le catalogue par Lune (`tools/skins/dump_catalog.luau`, Lune dans le PATH). Quand les saisons changent, il suffit de relancer `boards`, sans refaire de rendu. Après l'ajout d'un skin, lancer
`render`, qui ne rend que les skins sans rendu (`--only <app>` pour refaire un skin dont les cartes ont changé) :

```bash
uv run --with pillow tools/skins/catalog_boards.py render --glb "$TEMP/preview/m9/m9.glb"   # .glb : fetch_viewmodel.py
uv run --with pillow tools/skins/catalog_boards.py boards <dossier> [--by-weapon]
```

La vue `inventaire` de la M9 coupe la lame (pointe hors cadre), d'où la vue `lame`.

### Skins dessinés de l'AWP (#417)

Un skin AWP est **dessiné pour l'AWP seule**, pièce par pièce (pas un motif réappliquable sur une autre arme) : un script
par skin dans `assets/awp/skins/` (`balise`, `trempe`, `ciselure`, `pan`, `orage`, `circuit`, `maquis`, `mue`, et
`remorqueur` et `logogramme` de la série FILM, #433 et #436, les communs `epure`, `tartan`, `banche`, et ceux de la
série 2, `parquet`, `cannage`, `tole`, #482, ses rares `capiton`, `vitrail`, `laque`, #487, et l'exceptionnel
illustré `marqueterie`, #508, qui remplace VELOURS de #492 sous le même id `skin.awp.velours`, et l'exceptionnel
illustré `requiem`, #623, en réserve, puis `ardoise` et `irezumi`, #631, qui remplacent LOGOGRAMME et
REMORQUEUR dans la série 2, et le légendaire illustré `mosaique`, #771, en réserve), avec
une fonction `paint(maps, cv)`. Il part des cartes d'origine de `make_textures.py` (granité, moletage, vis, crasse) et
les repeint. Outils communs (`common.py`) :

- **Toile de profil** (`Canvas`) : on dessine avec PIL en coordonnées de la photo de profil (`px`, `py` de
  `build_awp.py`), une couche par encre (masque 0 à 1), puis `cv.sample(couche, m)` la lit sur chaque texel par sa
  position (x, z). Une paire de toiles (flanc gauche, flanc droit) : `cv.text` retourne le texte sur le flanc droit pour
  qu'il reste lisible des deux côtés. `cv.sample_at` lit la toile en des points donnés (couleur d'une écaille en son centre).
- **Contours de l'arme** : `outline("STOCK")` relit un contour de `build_awp.py` sans bpy ; `band` trace un filet
  intérieur qui suit le contour et le tour des trous (pontet, trou de pouce), `zone` donne la distance au bord pour
  limiter un motif à l'intérieur ; `halftone` pose une trame de points.
- **Encre** : `paint(m, opacité, couleur, rugosité, métal)` ; `chip` écaille la peinture sur les arêtes.

```bash
blender -b assets/awp/AWP.blend --factory-startup --python tools/skins/bake_maps.py -- <cuisson>   # une fois
uv run assets/awp/skins/paint.py <cuisson> <skin> <sortie> [--canvas <apercu.png>]
blender -b assets/awp/AWP.blend --factory-startup --python tools/skins/render_views.py -- awp <sortie> <sortie>
uv run --with pillow tools/skins/compose_board.py <planche.jpg> 2 "Profil gauche|<sortie>_profil.png" …
```

Puis copier les PNG dans `assets/skins/<skin>/AWP/`, publier et cataloguer (étapes 4 et 5 ci-dessous). Les polices des
marquages sont celles de Windows (`C:/Windows/Fonts`, Bahnschrift, Impact) : génération sur le poste, pas en CI.

- **La vue « profil » de `render_views.py` est le flanc gauche, celui qu'on voit en 1P** (caméra du côté -Y).
- **Comparer à la référence CS avant de montrer** : une première version de TREMPE (rose et violet) ressemblait au Fade,
  une d'ORAGE (violet à éclairs blancs) à Lightning Strike ; la palette a été changée pour rester original.
- **Raccord au joint garde-main / crosse** (`JOINT`, px 2430, retour utilisateur sur CIRCUIT, MUE et ORAGE) : le châssis
  est en deux pièces, et un motif qui atteint le joint doit le **traverser à la même hauteur** ou s'arrêter nettement
  avant, jamais s'arrêter dessus ni repartir décalé de l'autre côté. Défauts constatés : pistes terminées par une
  pastille au bord du garde-main et reprises plus bas sur la crosse, losanges rognés par une marge de 6 px de chaque
  côté du joint (zones calculées pièce par pièce), éclair qui finit dans le joint. Remèdes : tracer d'un seul trait à
  travers le joint, limiter un motif avec `zone(cv, chassis(), …)` (garde-main et crosse réunis), caler une chaîne
  pour qu'une jointure de motifs tombe sur `JOINT`, faire passer un éclair par un point imposé à mi-hauteur
  (`strike(…, via=…)`). Contrôler un zoom du joint sur les deux profils avant de montrer.
- **Rendus de planche** : passer à `paint.py` et `render_views.py` des chemins en barres obliques (`cygpath -m`). Avec
  des barres inverses, `"$W\$S"` donne le texte `$S` en bash, et tous les skins s'écrivent dans le même dossier : la
  planche montre alors d'anciens rendus.
- **Un filet de contour commence sur le congé** : les 7 premiers px photo (~0,02 unité) d'un filet `band(…, 0, d1)`
  tombent sur l'arrondi du bord ; un contour de BD lisible demande `d1` ≈ 22.
- **Un non-métal sombre prend un voile gris** (carbone de CIRCUIT, noir mat) : le poser en métal 1 avec une couleur sombre,
  comme une candy.
- **Écailles** : un Voronoï 3D donne des galets (crocodile) ; des écailles de serpent sont un quinconce de losanges
  relevés vers l'arrière, une couleur par écaille lue au centre (MUE).
- **Rendu en jeu plus sombre et plus chaud** que la planche Cycles : sous le crépuscule de la map, l'orange de BALISE vire
  au rouge et le blanc au gris lavande.
- **Une base métallique sombre tombe au noir en jeu** (salle du playtest) : à 0,10-0,16 de couleur de reflet, écailles
  de MUE, carbone de CIRCUIT et émeraude d'ORAGE ne se voyaient plus. Viser au moins ~0,2 sur le canal dominant (MUE
  0,32, ORAGE 0,38, CISELURE 0,28) et une rugosité de 0,2 à 0,4 ; la planche Cycles paraît alors trop claire, c'est voulu.
- **Un non-métal sombre tombe aussi au noir en jeu** (TARTAN) : un tissu à 0,25 sur le canal dominant, juste sur la planche
  Cycles, était presque noir en 1P ; il faut ~0,4 (vert 0,42, bleu 0,42, noir des séparations 0,07). À l'inverse, un
  béton à 0,56 paraît presque blanc dans Cycles mais gris moyen en jeu (BANCHE : 0,36 donnait un gris foncé). Pour un
  aplat clair ou sombre non métallique, juger en jeu, pas sur la planche.
- **Petits pores sombres = saleté en 1P** : un semis de pores à 0,7 de teinte (bullage du béton) se lisait comme des
  points noirs ; à 0,88 il reste une matière.
- **Communs (ÉPURE, TARTAN, BANCHE)** : un skin commun reste sobre et graphique (plan technique à cotes, tissu écossais
  au sett inventé, béton de coffrage à trous de banche en grille), tout en motifs réguliers calés sur `JOINT` (pas de
  quadrillage, carreau ou panneau rogné au joint). Ce qui doit se voir en 1P va sur l'avant de la crosse (cote, plaque
  de laiton, pochoir « C35/45 ») ; le reste (cartouche) sur l'arrière, pour l'écran d'équipement.
- **Communs de la série 2 (PARQUET, CANNAGE, TÔLE LARMÉE, #482)** : motif calculé texel par texel en coordonnées de
  profil (`mt_px`, `mt_py` ; sur les dessus et dessous, `y` à la place de `z`), calé sur `JOINT` et `TOP` (363), donc
  continu d'une pièce à l'autre. Bâtons rompus : en repère tourné de 45°, des lames 1 x N posées horizontales là où
  `(i - j) mod 2N < N` et verticales ailleurs pavent le plan, et les rangées de zigzag courent le long de l'arme.
  **Cannage** : un pas serré (34 px) faisait un panneau perforé, des trous noirs faisaient des pois ; il faut des
  mailles larges (56 px), un fond de trou brun sombre et surtout les **brins diagonaux en X sur chaque nœud**, qui
  coupent les coins des trous. **Tôle larmée** : à 30 px de pas, les larmes disparaissaient de profil (36 px) ; un rivet
  bombé se fond dans l'aluminium sans un liseré d'ombre à son pied.
- **Rares de la série 2 (CAPITON, VITRAIL, LAQUE, #487)** : matières d'intérieur plus précieuses que les communs
  (cuir capitonné, vitrail serti de plomb, laque à l'or). Le cuir bordeaux et les verres posés en **non-métal** prenaient
  le reflet du ciel : cuir rose, verres blancs de trois quarts. Le cuir posé en métal (« candy », rugosité 0,55)
  garde sa teinte. Les verres en métal, justes sur la planche, paraissaient éteints en jeu (ils ne renvoient que le ciel
  sombre du crépuscule) : verres non métalliques et couleur relevée (luminance moyenne 0,18 → 0,23). Mats (0,42), ils
  faisaient peinture : le verre se lit par des reflets nets (rugosité 0,10), un relief martelé qui les brise d'un verre
  à l'autre, et une **lueur** (carte facultative `<PREFIXE>_Emissive.png`, voir ci-dessous).
- **Lueur d'un skin (carte Emissive, #487)** : un skin peut poser `m.emissive` (0 à 1 par texel) ; `Maps.save` écrit
  alors `<PREFIXE>_Emissive.png`, `publish_skin.py` la publie et `make_rbx.py` la pose en `EmissiveMaskContent` (Rojo
  7.7 la synchronise, vérifié dans Studio). La lumière émise prend la couleur de `ColorMapContent`. `WeaponSkins.mapUris`
  la précharge avec les autres cartes. Rester discret (VITRAIL : 0,3 au pied des plombs, 0,65 au centre d'un verre) :
  plus fort, le verre fait néon.
- **Une carte publiée peut ne jamais s'afficher** : approuvée, servie par Asset Delivery et `Success` pour `PreloadAsync`,
  elle laisse pourtant toute la pièce grise (VITRAIL, #487 : la normale du châssis, et une couleur republiée identique
  au bit près à la précédente). Attendre n'y change rien. Isoler la carte fautive sur une AWP posée en mode Edit
  (clone de `ReplicatedStorage.ViewModels.AWP`, une `SurfaceAppearance` neuve par essai, `Content.fromUri`, puis
  `screen_capture` à caméra fixe), puis retirer sa seule entrée de `ids.json` et la republier ; une carte identique à
  une version qui s'affiche reprend l'ancien id. Changer les cartes d'une arme déjà en main pendant une partie ne
  recharge rien : tester en mode Edit ou relancer la partie.
- **Rojo ne remet pas à zéro une propriété retirée d'un `.model.json`** : un essai qui a posé `EmissiveMaskContent` ou
  `EmissiveStrength` reste dans Studio après restauration du fichier (lunette et canon de VITRAIL lumineux). Remettre
  la valeur à la main dans Studio ; le fichier versionné, lui, est propre. Une rosace en anneaux concentriques coupés de rayons faisait cible de fléchettes : des lobes
  circulaires qui se chevauchent (rosace gothique) se lisent comme une fleur. Des boutons de capiton lustrés brillaient
  comme des perles : boutons mats. Deux skins d'une même caisse ne doivent pas partager leur couleur dominante
  (CAPITON foncé en lie-de-vin face au rouge de LAQUE) : comparer les skins de la caisse côte à côte.
- **Skins illustrés (exceptionnels, légendaires ; MARQUETERIE, #492 puis #508)** : pour un vrai dessin (un sujet, une
  scène, comme Hyper Beast ou Neo-Noir), ni le code ni l'IA de Studio ne suffisent. Des formes en Bézier écrites à la
  main donnent du clip-art ; `generate_texture` de Studio (mode Quality) peint un vrai oiseau mais flou, sans contrôle
  de la composition, coupé au joint, et sur un maillage qu'il re-déplie lui-même. Ce qui marche (méthode retenue par
  l'utilisateur pour ces skins) : `gabarit.py` écrit la silhouette exacte du châssis (masque, version annotée avec la
  zone vue en 1P et la marge du cadre) ; on lui livre gabarit et brief (style, sujet entier dans la zone 1P, rien de
  coupé par les trous, pas de texte ni d'arme dessinée ; modèle : `art/marqueterie.brief.md`), il fait peindre
  l'illustration par un modèle d'image et la rapporte ; elle va dans `assets/awp/skins/art/<skin>.png` et
  `illustration.py` la recale (échelle et décalage par axe qui maximisent le recouvrement des silhouettes), prolonge ses
  couleurs au-delà de son bord puis la lit par texel. Matière tirée de la luminance : sombres en métal teinté (voile
  gris sinon), clairs en non-métal. La planche Cycles délave et brûle les tons clairs : juger en jeu.
  - **Direction (#508)** : la première version, VELOURS (affiche néon pour lumière noire, hibou, pleine lune, sapins),
    a été rejetée comme « AI slop » : néon arc-en-ciel, détail uniforme partout, sujet cliché. Ce qui a marché :
    imposer au modèle une **vraie technique d'artisan** (marqueterie École de Nancy) avec sa contrainte : palette fermée
    d'essences de bois, aplats découpés, détail par le seul fil du bois, pas de lueur ni de dégradé, au moins la moitié
    de la surface vide.
  - **Refus du modèle d'image** (« harcèlement, discrimination… ») : le mot « ebony » (et « black ebony ») ; puis le
    vocabulaire d'arme (rifle stock, trigger guard, muzzle). Le brief décrit désormais la silhouette comme « un panneau
    irrégulier » à deux ouvertures, sans un mot d'arme, et on ne joint que `gabarit_masque.png` (l'annoté porte du texte).
  - **Le modèle redessine la silhouette à sa façon** (recouvrement 0,83 au premier jet de MARQUETERIE, contre 0,94 pour
    VELOURS) : sous le sujet, il descend le bord inférieur, et le recalage coupe alors le sujet. Superposer le contour du
    gabarit sur l'image recalée avant tout, puis faire corriger l'image par le même modèle (joindre son image et le
    masque, dire quel bord est faux et réduire le sujet) : 0,88 au second jet, héron entier.
  - **Une lune blanche se lit comme un trou** à côté du trou de pouce : nacre assourdie et reflets amplifiés
    (`NACRE_LUM`, `NACRE_TINT` de `marqueterie.py`), non métallique.
  - **Résolution du flanc (REQUIEM, #623, puis #624)** : avant #624, le flanc gauche du châssis n'occupait que ~13 % de
    la carte WOOD commune (226 px/unité) ; les détails fins (dentelle, petites notes, feuilles) faisaient 1 à 2 texels
    et crénelaient de près. Depuis le redépliage #624, il a 440 px/unité sur la crosse et 667 sur le garde-main (une
    carte chacun). **L'image source est maintenant le plafond** : le gabarit (2520 px de large) vaut ~436 px/unité,
    mais les illustrations rapportées font ~2000 px de large (REQUIEM 2000, MARQUETERIE 1916), soit ~340 px/unité de
    vrai détail : le gain sur une illustration est de ~1,5x (340/226), pas 2x. Pour la suite, demander au modèle
    d'image une image d'au moins 2520 px (idéalement 3000+) ; garder des formes grosses et simples. Lisser l'image à la
    taille du texel avant de la lire (`illustration.filtered` puis `illustration.sample_filtered`, sortis de `requiem.py` en #631 ; depuis #624, une image filtrée par densité de flanc,
    `TEXELS` = 1,0 et 1,65 px du gabarit, et chaque texel lit la sienne d'après `m.den`) et ne pas la re-seuiller (un noir remplacé par un aplat au-delà d'un seuil net donne des bords en escalier).
  - **Matière ajoutée par-dessus l'illustration : rejetée (#623)** : grain de papier vergé (vergeures, fils de chaîne,
    fibres, jaunissement) et relief des découpes, calculés sur REQUIEM, « ne rendent pas très bien » en jeu ; garder
    les couleurs de l'image, ne donner une matière propre qu'à un élément isolé (or du médaillon, cachet de cire).
  - **Un papier noir en métal teinté fait tôle kaki** sous la lumière (REQUIEM) : un noir mat non métallique
    (rugosité ~0,9) reste noir en jeu, malgré le voile gris de la planche Cycles.
  - **Vue `detail` de `render_views.py`** : gros plan de l'avant de la crosse ; la planche Cycles y brûle l'ivoire,
    juger la matière en jeu (AWP clonée en mode Edit, voir plus bas).
  - **Communs illustrés aussi (#631)** : ARDOISE (commun, écailles d'ardoise) passe par la même méthode. Deux pistes
    de rare pour la M9 ont été rejetées sur l'image : GALUCHAT (grain uniforme de peau de raie, pâle et sans forme :
    « gravier », pointillés) et RONCE (loupe de noyer en miroir, rendu photo de bois : « ça colle pas sur une M9 »).
    Ce qui passe, même en commun : une forme lisible de loin et un contraste net. Une pierre sombre non métallique
    (ardoise) est éclaircie de 1,2 pour ne pas tomber au noir en jeu.
  - **Haute rareté : un dessin qui couvre tout, pas des vignettes (#631)** : PIETRA DURA (chardonneret, fleurs et
    papillon de pierres dures sur marbre noir), validé sur l'image, a été rejeté arme en main : « rien ne ressort », le
    noir éteint tout, et le dessin est « segmenté » (un motif par zone). La cause est dans les briefs : « au moins la
    moitié de la surface vide, un sujet principal et quelques éléments secondaires », hérité de MARQUETERIE. Pour un
    exceptionnel ou un légendaire, demander une composition continue façon Hyper Beast / Medusa, sans fond noir.
    Remplacé par IREZUMI (dragon de tatouage japonais qui traverse toute l'arme). Pièges rencontrés en route :
    - le modèle redessine la silhouette d'autant plus que le sujet remplit tout (0,80 au premier jet) : décrire la
      forme en coordonnées mesurées sur le gabarit (bandes, trous, point bas, ergot) et dire que le respect du contour
      prime sur l'intégrité des éléments, qui peuvent être coupés (0,95 ensuite) ;
    - une créature à pattes sans trajet imposé a des pattes posées là où il reste de la place, sans lien avec le corps
      (« IA slop ») : imposer le trajet du corps de la tête à la queue, le nombre de pattes et d'où chacune sort.
    - **Un dessin limité aux flancs fait « sticker »** (arme en main : cadre noir, dessus et dessous noirs), et des
      vagues de l'image répétées par le code sur le dessus et la lunette font « kaléidoscope » (rejeté : aucun lien avec
      le flanc). Méthode retenue : **maquette complète** donnée au modèle d'image (`gabarit_complet.py`). Le flanc noir
      est entouré d'une bande grise de 72 px (une demi-épaisseur) : dessus, dessous, bouts et parois des trous dépliés
      contre le bord qu'ils touchent ; un second gabarit porte la lunette déroulée (milieu de la bande = dessus du tube)
      et le flanc du chargeur. `irezumi.py` place chaque texel du châssis à sa place de profil, poussée vers l'extérieur
      selon sa normale d'autant qu'il s'éloigne du flanc ; le busc prolonge la bande au-dessus de la crosse. Pièges :
      le modèle traite la bande comme une partie de la face (la tête du dragon y déborde), et laisse les trous en blanc
      (parois peintes d'un indigo uni, sinon couleurs étirées et pâles) ; un busc lu au-delà de la bande se strie.
      **Consigne pour le prochain brief** (retour utilisateur) : le sujet principal (tête, fleur maîtresse) reste
      entier sur la face noire ; dans la bande grise ne passent que des éléments secondaires (vagues, écailles du
      dos, pétales qui débordent à peine), sinon le sujet est coupé et mal vu sur le dessus et le dessous.
  - **MOSAÏQUE (#771, légendaire, mosaïque byzantine au paon)**, deuxième skin complet, même chaîne (`mosaique.py`
    reprend le placement des texels d'`irezumi.py`) :
    - **Marge chiffrée dans le brief** (`art/mosaique.brief.md`) : boîtes en px du gabarit pour chaque élément (vase,
      paon, ligne de sol, traîne, rinceau), hauteur maximale du groupe, et une bande d'or uni de 30 px le long de tous
      les bords de la face noire, la bande grise entière en or uni. Recouvrement 0,996 dès le premier jet (0,80 puis
      0,95 pour IREZUMI), sujet entier sur la face. Seul débord : la ligne de sol, de quelques px dans la bande du dessous.
    - **Gemini rend 1493 px de large** (~1,69x moins que le gabarit de 2520), malgré la taille demandée : prévoir des
      formes grosses (tesselles de 18 à 24 px demandées, lisibles en jeu).
    - **Le modèle ajoute une rangée de tesselles sombres sur le bord extérieur** (cerne byzantin, 2 à 20 px du bord,
      aussi autour du trou octogonal et en cadre de la lunette et du chargeur), malgré « no frame, no border » : liseré
      sombre au milieu du dessus et du dessous. `mirror_edge` la remplace par le reflet de l'or juste à l'intérieur.
      Compter la profondeur depuis le contour du **gabarit** (les joints clairs de la rangée et les blancs intérieurs,
      anses du vase, font des trous dans le masque du dessin) et prendre la normale sur le gradient lissé de la distance
      signée (sur un bord en biais, le voisin extérieur le plus proche est latéral : le reflet relisait la rangée sombre).
    - **Faces de bout et de dessous du chargeur** : la projection de profil étire sa dernière rangée en rayures ; elles
      sont repliées vers l'intérieur du dessin, et le dessous lit des colonnes d'or uni (la tige de la plume repliée y
      faisait un losange vert).
    - **Or métallique** : seules les tesselles d'or (teinte 33-60°, saturation > 0,35, réunies en plages ≥ 20 000 px)
      passent en métal 1, rugosité 0,28 ; joints, cernes et motifs colorés restent mats (0,7). Un réglage discret
      (métal 0,6, rugosité 0,5) faisait peinture ocre sous le crépuscule.
    - **Vues `dessus`, `dessous`, `lunette`, `lunette_dessous`, `chargeur`** de `render_views.py` pour juger un skin
      complet ; les gros plans brûlent sous la lumière proche, les rendre avec `--exposure -1.5`.
  - **Essayer des cartes d'AWP en jeu sans les publier** (mode Edit seulement, l'`EditableImage` est refusée en
    playtest) : le MCP refuse le HTTP local (liste blanche de l'Assistant) et le plugin Rojo plante sur un
    `BinaryStringValue` (« Error in WebSocket packet handler »), même de 64 octets. Ce qui marche : chaque carte en
    base64 dans un `.txt` temporaire sous `assets/rbx/Props/` (Rojo en fait une `StringValue`, 4 Mo passent), décodée
    en Luau dans des `EditableImage` (`Content.fromObject`) posées sur un clone de `ViewModels.AWP`, puis fichiers
    supprimés. Normales du châssis plates : `NormalMapContent = Content.none`. Ne pas masquer les pièces par
    `find("Hand")` : `Handle` et `Handguard` disparaissent avec les mains.
- **Republier un skin corrigé** (si une seule carte change, retirer seulement son entrée, voir plus haut) : `publish_skin.py` saute les cartes déjà dans `ids.json` (reprise). Supprimer
  `ids.json` avant de republier des cartes modifiées, sinon le jeu garde les anciennes images.
- **Essayer tous les skins en jeu sans relancer de partie** : en playtest, AWP en main, cloner depuis le contexte Client
  les `SurfaceAppearance` de `ReplicatedStorage.Skins.AWP.<skin>` sur les pièces de `workspace.CurrentCamera.AWP` (ce
  que fait `WeaponSkins.apply`), puis `screen_capture`. Un skin jamais chargé reste gris 1 à 3 s : recapturer.

### Skins dessinés de la M9 (#420)

Même principe que pour l'AWP : un skin est **dessiné pour la M9 seule**, un script par skin dans `assets/m9/skins/`
(`emaille` pour ÉMAIL, `patrouille`, `artdeco`, `hote` et `sphinx` de la série FILM, #433 et #436, et les communs
`leurre`, `chantier`, `topo` et `ceramique`, #476, le rare `guilloche`, et ceux de la série 2, les communs `piedpoule`
et `tomette`, les rares `azulejo` et `nacre`, #495 (AZULEJO est passé commun et HÔTE rare dans la caisse M9 · SÉRIE 2), et les exceptionnels illustrés `chinoiserie` et `tapisserie`, #505, et les légendaires `cordoue`, #515, et `zone`,
#629, en réserve, puis les rares illustrés `damasse` et `domino`, #631, à la place de SPHINX et HÔTE dans la série 2),
avec une fonction `paint(kn)`. La M9 n'a pas de source Blender : on
part de ses cartes d'origine et de sa cuisson (`fetch_viewmodel.py` puis `bake_maps.py --glb`, étape 1 de « Fabriquer
un skin » ci-dessous). Outils communs (`common.py`) :

- **`Knife`** : les cartes d'origine en cours de peinture, les zones de `make_skins.Knife` (lame, biseau, garde, manche,
  pommeau) et une **toile de profil dans le repère du couteau** (t le long de l'axe, pointe à gauche ; h vers le dos, le
  tranchant en bas), 640 px par unité. `sil` est la lame vue de profil (trou et dents compris), `dist` la distance à son
  bord en unités : un filet qui suit le contour se trace par `(dist > d0) & (dist < d1)`, et passe tout seul autour du
  trou et des dents. `edges_at(t)` donne la hauteur du tranchant et du dos à une abscisse.
- **Dessin** : `line`, `poly`, `disc`, `text` (retourné sur la face droite pour rester lisible) en coordonnées (t, h),
  ou `put` d'un masque calculé sur `grid()` ; `sample` lit une couche sur les texels. **Encre** : `paint`, `tint_grip`
  (teinte du manche en gardant son quadrillage), `edge` (fil repoli).

```bash
uv run assets/m9/skins/paint.py <cuisson> <cartes_origine> <skin> assets/skins/<id>/M9Bayonet [--flat <profil.png>]
blender -b --factory-startup --python tools/skins/render_views.py -- m9 <dossier> <sortie> --glb <m9.glb> --samples 32
```

`--flat` écrit la couleur peinte vue de profil en quelques secondes : régler le dessin dessus, ne rendre la planche
qu'ensuite. Puis publier et cataloguer (étapes 4 et 5 de « Fabriquer un skin »).

- **Repères mesurés** : tranchant à h ≈ -0,21 et dos à ≈ 0,22 au talon, fond des dents ≈ 0,15, gouttière t -1,03 à
  -0,16 et h 0,02 à 0,13, trou vers t -1,25, ricasso t -0,15 à 0,25, pointe à t ≈ -2,1.
- **Un motif ordonné, pas un tracé au hasard** : SIDÉRITE (figures de Widmanstätten, lamelles croisées tirées au hasard)
  et FÊLURE (fissures kintsugi en marche aléatoire) ont été rejetés (« des griffures dans tous les sens »). ÉMAIL
  (écailles régulières cloisonnées) a plu tout de suite. Une bande ivoire large le long du tranchant d'ART DÉCO a été
  refusée aussi : préférer des lignes fines qui fuient vers la pointe.
- **Éviter les symboles connotés** : un éventail de rayons alternés depuis un demi-soleil (ART DÉCO, première version)
  rappelait le drapeau du Soleil levant ; remplacé par des arcs concentriques. Un point d'impact central sur une lame
  cassée rappelait IMPACT et faisait araignée.
- **Ne pas nommer un module de skin comme un module de la bibliothèque standard** : `email.py` masquait `email` et
  cassait `uv` ; d'où `emaille.py`.
- **Crête d'écaille fine** : à anneaux égaux, l'anneau extérieur (le plus visible) dominait et le champ virait au blanc ;
  bords d'anneaux à 0,32 / 0,55 / 0,85 / 1 du rayon.
- **Émail trop lisse** (rugosité 0,1) : reflet blanc du ciel sur toute la pointe dans la vue rapprochée ; 0,2 suffit.
- **Fil d'argent sur ivoire** : invisible en couleur (même clarté) ; découper l'ivoire par des fentes noires.
- **`--flat` ne montre pas tout le bas de la lame** : sur HÔTE, les côtes vers le tranchant manquaient dans la vue à plat
  alors que les cartes les portaient (même couleur que celles du haut, vérifié texel par texel). Juger un motif qui
  descend vers le tranchant sur un rendu `render_views.py`.
- **Arête de la gouttière à h ≈ 0,02** : le bord bas de la gouttière est une arête du mesh, visible comme un trait sombre ;
  un motif centré dessus (colonne de HÔTE) paraît coupé en deux. Placer un motif linéaire au-dessus ou en dessous.
- **Communs sobres (#476)** : un ou deux tons et un motif régulier (bandes dazzle, chevrons et pochoir, courbes de niveau,
  bicolore), pour que les rares et au-delà restent plus riches. Ils sont rangés dans M9 · SÉRIE 1 (le test du shop
  exige qu'un skin soit dans une caisse), comme les communs de l'AWP.
- **Rien ne tient le long du dos de la M9** : entre le haut de la gouttière (0,13) et le creux des dents (0,15) il reste
  0,015 unité ; une bande du dos ne se voit que sur les dents. Le grand biseau (`grind`) ne fait qu'un liseré de
  profil. Un bicolore se partage en hauteur (CÉRAMIQUE : le tiers côté tranchant, sur une ligne calée entre le tranchant
  et le dos lissé par-dessus les dents, `maximum_filter1d`).
- **Projeter des texels sur la toile** donne un semis clairsemé (texels ~3 fois moins denses que la toile) : un
  `binary_closing` ne comble pas un masque fin comme `grind`. Prendre plutôt une hauteur par colonne, puis lisser.
- **Courbes de niveau** (TOPO) : à largeur constante, écart au niveau divisé par la pente. Des sommets ronds font une
  cible ; des courbes allongées brunes sur fond sable font du bois : sommets en ellipses orientées reliés par un col, papier
  vert pâle et quadrillage bleu marqué.
- **Texte de la M9 à l'envers en 1P** : le couteau est tenu tranchant en haut, un texte posé droit sur la toile (dos en
  haut) se lit tête en bas (premières versions de PATROUILLE et de CHANTIER, corrigées en #478 et #476). `kn.text(...,
  angle=180)`, et la ligne qui doit paraître au-dessus se place côté tranchant (h plus bas). Retourner une pile de lignes
  la fait monter vers le dos : au talon, rien d'écrit au-dessus de h ≈ 0,10, les dents mordent le texte. Une vue
  `--flat` tournée de 180° (PIL `rotate(180)`) montre le sens de lecture en 1P ; contrôler ensuite dans le jeu.
- **Guilloché (GUILLOCHÉ)** : sillons espacés d'au moins ~6 texels (0,028 unité, la texture fait ~210 texels par
  unité sur la lame) et tracés en profil cosinus, pas en traits fins : plus serrés, ils crénellent. Émail translucide
  en métal (« candy ») assombri au fond du sillon. Le médaillon du talon en argent clair et brillant brûlait au blanc
  et sa rosace disparaissait : argent satiné, sillons sombres. Un motif du talon s'arrête après t -0,12 : l'arête de
  fin de gouttière (t -0,16) y fait une encoche. Émail grenat préféré au bleu nuit, trop proche d'ÉMAIL dans la caisse.
- **Rendus `render_views.py` brûlés au blanc** (vue `lame`, même PATROUILLE : lame claire face à la lumière principale) :
  `--exposure -1`.
- **Série 2 de la M9 (#495, matières d'intérieur comme la série 2 de l'AWP)** : PIED-DE-POULE et TOMETTE (communs),
  AZULEJO et NACRE (rares au dessin ; dans la caisse, AZULEJO a depuis échangé sa rareté avec HÔTE). Motifs calculés sur `kn.grid()` puis `kn.put`, valeurs par cellule (nuance d'une tomette,
  reflet d'une plaquette) lues par `kn.sample_array(…, order=0)`. Pièges vus en jeu :
  - **Le fil repoli couvre ~0,04 unité au-dessus du tranchant vu de profil** : une frise posée sur le bas de la lame
    disparaît sous l'acier de `kn.edge`. La commencer au-dessus (`FIL` d'`azulejo.py`). Le biseau, incliné, tasse aussi
    la frise en hauteur : une chaîne d'anneaux n'y laissait que des traits verticaux, des losanges pleins tiennent.
  - **Terre cuite** : (0,55 ; 0,22 ; 0,13), saumon sur la planche Cycles, tournait au rouge sang en jeu, et des
    hexagones de 0,062 de rayon faisaient peau de serpent. Ton plus clair et orangé (0,72 ; 0,34 ; 0,19), rayon 0,078.
  - **Émail blanc brillant** (rugosité 0,16) : il renvoie le ciel du crépuscule et vire au gris bleuté en 1P ; 0,3 le
    garde blanc.
  - **Nacre** : des stries droites et contrastées faisaient des rayures de berlingot. Stries ondulées et discrètes, et
    l'irisation portée surtout par une teinte qui glisse le long de la lame et un reflet propre à chaque plaquette.
- **Exceptionnels illustrés de la M9 (#505, CHINOISERIE et TAPISSERIE)** : même méthode que VELOURS (brief + gabarit,
  illustration d'un modèle d'image externe). `gabarit.py <cuisson> <cartes_origine> <dossier> [l h]` écrit la lame **telle
  que vue en 1P** : la face droite, tranchant en haut, soit la toile de profil retournée de haut en bas (pointe à gauche,
  dents en bas, garde à droite). `illustration.py` recale l'image (`tools/skins/art_fit.py`, commun avec l'AWP) et la lit
  sans distinction de face : à l'endroit en 1P, en miroir mais à l'endroit sur la face gauche. Vérifié avec une fausse
  illustration fléchée avant d'envoyer le brief. Le modèle d'image a rendu les deux skins sur une seule image (deux
  lames empilées) : découper chaque lame, le recalage ne dépend pas de la taille de l'image (recouvrement 0,96 et 0,95).
  Le sujet principal va entre le trou et la garde (zone vue en 1P), la bande du tranchant reste vide (fil en acier nu).
  Pièges vus en jeu :
  - **Un filet le long du contour couvre tout le biseau** : le biseau, fin de profil, est large en 1P ; un filet d'or
    posé sur toute la lame y faisait une bande orange le long du tranchant. Filet et rehauts sur le plat seulement
    (`kn.flat`).
  - **Fond sombre en métal teinté** : le bleu nuit de TAPISSERIE virait au noir en 1P ; éclaircir les sombres
    (`dark_gain` de `print_blade`, 1,6) avant de les poser en métal.
- **Légendaire illustré de la M9 (#515, CUIR DE CORDOUE)** : même méthode, brief écrit comme celui de MARQUETERIE
  (technique d'artisan réelle, palette fermée, « panneau à une ouverture et neuf encoches », aucun mot d'arme). La marche
  au-dessus des exceptionnels se fait sur le manche (cuir gaufré en losanges calculé autour de l'axe, un nombre entier
  de losanges par tour sinon une couture apparaît dessous) et sur la garde (or piqué au poinçon), sans seconde
  illustration. Le modèle d'image a redessiné la silhouette : trou décalé d'environ 20 px, pointe plus fine,
  recouvrement 0,908 avec la seule échelle et le seul décalage. `illustration.load(..., deform=True)` ajoute un recalage
  souple (`art_fit.refine` : « demons » sur les distances signées des deux silhouettes, déplacement lissé) qui a amené le
  trou, la pointe et les dents en place sans déformer le paon (0,978). Les skins déjà publiés gardent le recalage rigide
  (`deform` vaut faux par défaut).
- **Rares illustrés de la série 2 (#631, DAMASSÉ et DOMINO)** : même méthode, recalage souple (le modèle rétrécit les
  dents et redessine la pointe : 0,954 et 0,968 en rigide, 0,99 en souple). DAMASSÉ (lampas prune et lilas) en métal
  teinté comme TAPISSERIE ; DOMINO (papier dominoté écru, encre noire, pochoir vert) tout en papier mat non métallique.
  Une consigne « bande du tranchant vide » n'a pas été suivie par DAMASSÉ : le fil repoli coupe le haut des feuilles.
- **Légendaire illustré ZONE (#629, en réserve)** : linogravure quatre encres (hommage à un film de 1979, rien n'en est
  repris : fond de ruisseau, écrou rouillé et bande de gaze, carreaux, pièces, ressort, algues). Brief dans
  `art/zone.brief.md` (technique d'artisan, palette fermée, aucun mot d'arme, comme CORDOUE). Recalage **rigide**
  (0,988 ; `deform` donnait 0,994 sans différence visible sur la superposition des contours). Marche légendaire sur le
  manche (bandes de gaze en hélice), la garde (acier rouillé, ocre mesuré sur l'écrou de l'image) et le pommeau (acier
  noirci, arêtes repolies). Pièges :
  - **Le modèle d'image ne respecte pas la consigne de l'arête de gouttière** : le brief demandait de garder le trou de
    l'écrou et le nœud hors de la « ligne fine à mi-hauteur » ; il les a posés dessus, et l'arête (h ≈ 0,02) coupe le
    nœud et le trou de l'écrou sur le rendu. Contrôler la superposition gabarit/image à hauteur de l'arête **avant** de
    peindre, et refaire corriger l'image si un élément clé la croise ; une consigne écrite ne suffit pas.
  - **Hélice sans couture** : une phase `t / pas + angle / 2π` (une bande par tour) est continue sous le manche, où
    l'angle saute de 2π. Tout motif secondaire doit aussi y être continu : la trame de la gaze compte un nombre entier
    de fils sur un tour et dans la largeur d'une bande (lue sur la phase de la bande, pas sur `t`).
  - **Trame de gaze** : à 10 % de contraste, la trame (5 texels de pas) faisait papier quadrillé sur la planche ; 5 %
    suffit, l'ombre du chevauchement des bandes porte la lecture de l'enroulement.
  - **Image plus petite que demandé** : 2048 px de large au lieu des 2520 du gabarit ; le détail des tailles fines
    (vaguelettes, filets des carreaux) s'éclaircit à la densité de la lame (~210 texels par unité).

### Skins du karambit (#769, #827)

**À refaire sur le nouveau modèle (#695).** Tout ce qui suit (UV, gabarit, cartes) vaut pour l'ancien couteau CGTrader.
COUCHANT est peint sur son ancienne lame : retiré du catalogue (`InventoryRules`) et de la réserve (`ShopCatalog`), donc
non équipable ; ses fichiers restent (`assets/skins/couchant/Karambit/`, `assets/rbx/Skins/Karambit/couchant.model.json`).

**Règle (utilisateur) : un skin du karambit n'habille que la partie métal, la lame et l'anneau** (`Blade`, `Frame`). Le
manche (`Handle`, `HandleStuds`) garde toujours ses cartes d'origine : le skin ne les fournit pas, `WeaponSkins` remet
celles du viewmodel. Le test du catalogue refuse un skin qui habille le manche.
Chaîne dans `assets/karambit_knife/skins/` ; cartes d'un skin (`BLADE_*.png`) dans `assets/skins/<skin>/Karambit/`.

- **Toile du gabarit** (2520 x 1080) : deux éléments séparés, placés par `PLACE` de `common.py`. Lame 2036 x 874 px (1480 px
  de toile par unité), anneau 569 x 447 px (962). La lame est tournée de 27° pour que sa corde soit horizontale : à l'écran
  elle monte de 15° au repos et descend de 39° à l'Inspect. L'anneau n'est pas réduit davantage : à 1493 px de large
  (taille rendue par Gemini), l'image tomberait sous la finesse des cartes.
- **UV** : aucune face superposée, chaque côté a ses îlots. Dans l'atlas d'origine, la lame n'occupait que 6 % de la
  carte (268 texels par unité, contre 220 à 270 px d'écran par unité en 1080p). `Blade` et `Frame` sont redépliés sur
  leur propre carte : 562. Matière d'origine transposée (`BLADE_*.png`) : 0,15/255 d'écart moyen au rendu.
- **Dépôt public, modèle non redistribuable** : seuls les UV (`blade_uv.npz`) sont versionnés, pas le `.blend`.
  `build_skin_model.py` les repose sur le modèle reconstruit depuis la source CGTrader, et refuse une source différente.
- **Le joueur ne voit pas la même face au repos et à l'Inspect** (`view_1p.py`, pistes publiées rejouées) : au repos la
  face A (pointe à droite), pendant l'Inspect la face B (89 % des images, pointe à gauche). Le creux du tranchant est en
  haut dans les deux cas : un dessin lu à travers l'épaisseur est à l'endroit des deux côtés, en miroir sur la B. Donc
  **pas de texte**, et un sujet qui supporte le miroir.
- **Lisibilité** : au repos la lame ne fait que ~17 700 px en 1080p. Sur la toile, trait de 20 px et motif de 79 px au
  moins sur la lame (13 et 51 sur l'anneau). Le talon est caché par la garde (12 % de la lame) et par le bras (6 %) :
  sujet à droite de cette zone, chiffrée par `gabarit.py`.
- **Bande grise** (`Knife.band` : 33 px à la lame, 44 à l'anneau) : tranches et intérieur de l'anneau dépliés, à peindre
  dans la continuité, sinon le bord du dessin s'étire dessus.
- **Occultation à contrôler en jeu** : la première mesure donnait le manche visible à 91 % au repos (10 % en vrai). Le
  bras passe derrière la caméra, et le rendu écartait ses grands triangles ; `view_1p.py` maille donc les bras finement.
- **Logo gravé** : la carte de normales de la lame porte une petite marque « K » au talon, à effacer sous un dessin.
- **COUCHANT** (`couchant.py`, port de celui de la M9) : rampe entre x 361 et la pointe. Le mesh a deux biseaux (large
  sur la courbe extérieure, fin dans le creux), pris sur `|normale x|` près du contour (la gorge du talon n'en est pas un).
  Seul le biseau du creux est poli clair : le large, traité pareil, faisait une bande rose unie. Marbrage et veines de la M9
  (`SHADE_FLOOR`, `VEIN`), choix de l'utilisateur soleil dans le dos parmi trois niveaux de noir. Anneau : la recette du talon,
  un peu éclaircie (`RING_LIFT`), sinon presque noir en jeu.
- **Juger un skin au soleil** : face regardée éclairée, référence comprise (une référence à l'ombre fait ajouter du noir).
  En jeu, caméra dos au soleil (`CFrame.lookAt(p, p - Lighting:GetSunDirection())`). Sur planche, un métal poli ne renvoie
  le soleil que près de l'axe de vue : soleil large à ~10° de la caméra, HDRI `city`. La M9 se pose en mode Edit par sa
  propre piste (`Animator:StepAnimations`).
- **Comparer deux couteaux sur planche** : remettre la M9 dans le repère du karambit (x épaisseur, +y pointe) avant le
  rendu ; sinon leurs plats reflètent des parties différentes de l'HDRI et l'un paraît bien plus sombre.
- **Essai en jeu sans publier** (mode Edit) : meshs en `EditableMesh` (`CreateMeshPartAsync`), cartes en `EditableImage`
  compressées zstd + base64 dans des `.txt` temporaires de `assets/rbx/Props/`. `CreateSurfaceAppearanceAsync` refuse de
  mélanger image de test et carte publiée : pour cela, cloner la `SurfaceAppearance` et remplacer `ColorMapContent`.
- **Publié** (créateur 434916384, 2026-12-22) : `Karambit_CG_Blade_Mesh` (Model, `Blade` et `Frame` redépliés)
  `88891277052755`, posé par `MeshPart:ApplyMesh` sur le viewmodel (mêmes sommets, `Size`, `CFrame` et `PivotOffset`
  gardés) ; cartes dans `texture_ids_cgtrader.json` (`BLADE`), celles de COUCHANT dans `assets/skins/couchant/ids.json`.
  Le manche garde l'atlas `Karambit_CG`. Pour réexporter ce seul `.rbxm` sans toucher aux autres : modifier un clone
  hors des dossiers Rojo, l'envoyer à un `receive.luau` lancé dans un dossier temporaire et terminer par un `/done`
  différent de `OK` (rien n'est supprimé), puis copier le fichier, Studio libéré.
- **Blancs peints** : `art_fit.extend` prend tout blanc pour du papier et le bouche avec la couleur voisine ;
  `illustration.py` ne le fait qu'à moins de 12 px du bord, et rogne 4 px de bord adouci (liseré clair au dos sinon).
- **Mire** (`paint.py … mire`) : fausse illustration quadrillée, réduite à 1493 px et décalée comme par un modèle d'image,
  passée par toute la chaîne (erreur de recalage sous 1 px de toile). À relancer si la toile ou les UV changent.

```bash
blender -b --factory-startup --python assets/karambit_knife/skins/build_skin_model.py -- <source> <travail> 0 <lame.fbx> <k.glb>
blender -b --factory-startup --python tools/skins/bake_maps.py -- <cuisson> --glb <k.glb>
uv run assets/karambit_knife/skins/view_1p.py <k.glb> <rig.json> <vue.npz>        # rig.json : dump_rig.luau
uv run assets/karambit_knife/skins/gabarit.py <cuisson> <vue.npz> <dossier>
uv run assets/karambit_knife/skins/paint.py <cuisson> <skin> assets/skins/<skin>/Karambit [--flat <profil>]
blender -b --factory-startup --python tools/skins/render_views.py -- karambit <cartes> <sortie> --glb <k.glb>
```

### Série FILM (#433)

Une caisse par arme sur le thème du cinéma, ouverte par un **hommage** au film de science-fiction de 1979 : REMORQUEUR
(AWP, le vaisseau industriel de Ron Cobb : coque crème en plaques rivetées, pictogrammes à coins arrondis, écran vert) et
HÔTE (M9, la biomécanique de Giger : colonne vertébrale couleur os sur laque noir bleuté). Planche de références : à
refaire au besoin depuis Typeset in the Future (« Alien ») et Monster Legacy (galerie Alien 1979), non versionnée.

Deuxième vague (#436), choisie dans le top de films de l'utilisateur : LOGOGRAMME (AWP, *Arrival* : roche graphite
striée de fibres verticales comme la paroi du vaisseau, trois anneaux d'encre inventés, chargeur orange combinaison) et
SPHINX (M9, *Le Silence des agneaux* par son papillon : aile antérieure brun-noir sur la lame, aile postérieure ocre à
bandes noires le long du tranchant, thorax et sa tache en crâne au talon, abdomen annelé sur le manche). Références :
concept art du vaisseau (blog de Meinert Hansen), vfxblog (« The language of Arrival »), Acherontia atropos du Muséum de
Toulouse sur Wikimedia Commons. Pistes proposées et écartées : AQABA (*Lawrence d'Arabie*, poignard d'or ciselé), reportée ;
le chiffre du Zodiac (vrai tueur), les drames de guerre et les broderies osages (artisanat vivant), refusés d'office.

- **Hommage, pas de reprise** (décision utilisateur) : les caisses sont payantes et Roblox retire les contenus qui reprennent
  une licence. Ni nom du film, ni logo de la compagnie, ni pictogramme de Cobb ou tête de la créature recopiés : on
  reprend la grammaire (carré à coins arrondis, côtes répétées), avec des symboles et des noms dessinés pour le jeu.
- **Un autre film ne s'ajoute qu'après une recherche de DA** (planche de références validée) : l'utilisateur ne veut pas
  de films choisis à la hâte, dont la DA ne lui plairait pas.
- **Caisses FILM retirées (17/11/2026)** : avec la composition 4 / 3 / 2 / 1 et un skin par caisse, les quatre skins
  hommage ne remplissent pas une caisse par arme ; ils attendent dans `ShopCatalog.RESERVE` qu'il y en ait assez.
  Historique : les skins hommage étaient complétés par des skins de la série 1
  pour atteindre 6. Un skin repris garde sa rareté d'origine (`rarityOf` lit la première caisse qui le contient ; le test
  du shop l'exige). Chaque nouvel hommage prend la place d'un skin repris : LOGOGRAMME celle de MAQUIS, SPHINX celle de
  RELEVÉ (#436).
- **Logogramme qui se lit comme une lettre** : un renflement en bas de l'anneau, vrilles pendantes, faisait un « Q ».
  Les renflements se placent de côté (`RINGS` de `logogramme.py`).
- **Encre noire sur roche mate** : à rugosité 0,5 l'encre prenait le reflet du ciel et virait au blanc de trois quarts ;
  encre mate (0,95). Roche non métallique à 0,2 : presque noire en 1P dans le jeu (anneaux invisibles) ; à 0,3 elle
  paraît gris clair sur la planche mais juste en jeu. Un motif à voir en 1P va sur l'avant de la crosse (px ~2590) :
  le garde-main et l'arrière de la crosse sont hors champ.
- **Brun sombre de la M9 (SPHINX)** : posé en non-métal, l'aile et le thorax prenaient un voile gris d'acier terne ;
  en métal (« candy »), rugosité ~0,5 : à 0,45 le reflet de l'HDRI les faisait virer au cuivre.
- **Pommeau de la M9 trop petit pour un motif** : il ne fait que 0,095 unité le long de l'axe (t 1,5 à 1,595). Un motif
  figuratif (crâne de SPHINX) va sur le talon de lame (t -0,16 à 0,3), visible en 1P.
- **Crâne figuratif** : un crâne complet (nez, dents) faisait drapeau pirate ; la tache du papillon (calotte, deux
  orbites, bords flous) suffit.
- **Texte d'écran aligné à gauche sur les deux flancs** : `Canvas.text(anchor="lm")` aligne le flanc droit à droite du
  point donné, hors de l'écran. En chasse fixe (Consolas), compléter les lignes à la même longueur et les centrer.
- **Écran peint** : une dalle brillante (rugosité 0,18) reflétait le ciel et noyait le texte de trois quarts ; 0,4 et
  relief du granité retiré sous le cadre.

### Fabriquer un skin (motifs calculés : COUCHANT, RELEVÉ, RECUIT)

Tout est généré par script : motifs calculés sur la position 3D de chaque texel (continus d'une pièce à l'autre, quel
que soit le découpage UV) ou projetés depuis la vue de profil (livrée, texte), détail des cartes d'origine gardé.

1. **Cartes utilitaires** (une fois par arme, hors du dépôt) : position, normale, occlusion, arêtes et objet de chaque
   texel, à la résolution des textures. La M9 vient du jeu (`fetch_viewmodel.py`, section « Aperçus three.js »).
   ```bash
   blender -b --factory-startup --python tools/skins/bake_maps.py -- <sortie>/m9 --glb <m9.glb>
   ```
2. **Cartes PBR** : `uv run --with numpy --with pillow --with scipy tools/skins/make_skins.py <bake> <m9_orig> <sortie>
   [skin…]` (une fonction par skin et par arme dans le script : couchant, releve, recuit ; les fonctions AWP visaient
   l'ancien modèle `assets/sniper`, leurs skins AWP ont été retirés en #417 ; impact, strate et sillage, retirés en
   #420, sont remplacés par les skins dessinés de la M9 ci-dessus).
3. **Planche** : `tools/skins/render_views.py` (Cycles, HDRI de Blender, une vue par PNG, ~12 s par vue à 32
   échantillons) puis `tools/skins/compose_board.py`. Se comparer aux références `references/skins/` avant de montrer.
4. **Publier** : `uv run tools/skins/publish_skin.py assets/skins/<skin> <skin>` (Decals, puis id de l'image par Asset
   Delivery, ~5 s par carte, reprise possible), puis `uv run tools/skins/make_rbx.py assets/skins/<skin>`.
5. **Catalogue** : une ligne par arme dans `InventoryRules.ITEMS` (`appearance` = nom du fichier `.model.json`). Le test
   du catalogue vérifie que le fichier existe. Puis ranger le skin à sa rareté dans la réserve
   (`ShopCatalog.RESERVE`, par arme) en attendant la saison suivante, ou dans une saison (`ShopCatalog.SEASONS`,
   `skins`, #730) : le test du shop exige que tout skin soit dans l'une ou l'autre, une seule fois. Une saison déjà en
   vente ne change pas de contenu sans l'accord de l'utilisateur (chances par skin affichées). La rareté d'un skin ne
   change jamais une fois vendu (remboursement des doublons).
6. **Juger en jeu** (Studio, écran d'équipement) : l'éclairage du jeu change beaucoup le rendu des métaux.

Pour un aperçu sans code (avant d'avoir le catalogue) : `tools/skins/apply_skin_lua.py <ids.json | origine>` écrit le
Luau qui pose un skin sur les viewmodels de Studio (mode Edit) ; Disconnect/Connect de Rojo remet l'origine.

### Pièges

- **Juger la couleur en « Standard »**, pas en AgX : AgX fait virer un rouge vif au saumon.
- **Un bois ou une peinture sombre non métallique prend un voile gris** sous les reflets (Fresnel) et fait plastique :
  une peinture « candy » sombre se fait en métal (métal 1, couleur sombre saturée, rugosité basse).
- **Profondeur d'un Doppler** : fond presque noir marbré, nappes lumineuses saturées, rugosité 0,05 à 0,12. Des
  paillettes en points clairs font poussière : à éviter.
- **Courbes de niveau** : écart mesuré en unités monde (taille monde d'un pixel, propre à chaque îlot UV), pas en pixels
  UV ; les courbes trop serrées s'effacent (intermédiaires d'abord), sinon une pièce fine se couvre de rayures.
- **Livrée projetée de profil** : texte lisible des deux côtés en retournant la toile de la face +y ; placer le texte
  d'après la silhouette mesurée sur les cartes cuites (la crosse de l'AWP n'a que ~0,18 de hauteur de boîte à la poignée).
- **Densité de texture** : voir « Redéplier les UV d'un matériau » ci-dessous. Un réglage de `make_skins.py` exprimé en
  pixels (flou, épaisseur de trait, force du relief) change de taille dans le monde avec la densité : `PX_SCALE` le
  ramène à celle pour laquelle il a été choisi.
- **Toile de profil (livrées)** : `sample_side` la lit en bilinéaire, à ~400 px par unité (deux fois la crosse) ; au plus
  proche et à 200 px par unité, texte et filets se crénelaient. Skins dessinés de l'AWP : `SS` = 3 dans `common.py`
  (~1050 px par unité, #624) ; un réglage exprimé en pixels de toile s'écrit en px photo multipliés par `SS`.
- **Bois teinté (crosse de l'AWP)** : partir de la couleur et de la rugosité du bois d'origine. Des couleurs posées à
  plat virent au pastel sous le voile du vernis ; teinter en divisant canal par canal par la couleur moyenne fait virer
  au violet. Moduler la nouvelle teinte par la luminance d'origine (`mat.lum`) garde le grain et la saturation.
- **Laque noire brillante = chrome** sous l'HDRI : une peinture noire se fait satinée (rugosité ~0,38).
- **Biseau de la M9** : le masque `Knife.grind` couvre tout le grand biseau, pas seulement le fil. Un skin peint (laque,
  céramique) ne garde poli que le fil (`blade_height < 0.1` dans `grind`), sinon la lame paraît chromée.
- Sous l'éclairage du mode Edit (crépuscule), les skins métalliques paraissent bien plus sombres qu'en Blender.
- **Tester un skin en jeu** : le serveur refuse `EquipItem` pendant un round ; équiper depuis l'accueil (remote
  `ReplicatedStorage.EquipItem:FireServer(slot, armeId, skinId)` côté client, juste après le lancement du playtest), puis
  `DebugPlaytest`.
- **Préchargement (#333)** : un skin jamais affiché met 1 à 3 s à charger ses cartes (16 cartes de l'AWP : ~2,9 s à
  froid, 66 ms en cache, mesuré dans Studio ; 20 depuis que crosse et garde-main ont chacun les leurs, #624), l'arme paraît grise entre-temps. `SkinPreloader` (client) précharge les
  skins équipés au démarrage et à chaque changement d'équipement. `ContentProvider:PreloadAsync` ne lit **pas** les
  cartes d'une `SurfaceAppearance` (aucune requête) et échoue sur un id brut (`Asset type does not match`) ; passer
  chaque carte par un `ImageLabel` (un `Decal` marche aussi mais écrit deux avertissements par carte). Le rendu d'une
  arme ne remplit pas `GetAssetFetchStatus` : ce statut ne dit pas si l'arme affichée est texturée. Le cache persiste
  d'un playtest à l'autre dans une même session Studio : mesurer à froid sur un skin jamais chargé.
  **Autres joueurs (#342)** : `SkinPreloader` lit aussi `OwnedItems` / `EquippedItems` des autres `Player` (déjà présents,
  arrivants, changements), au plus 1 skin par emplacement (`SkinPreloadRules.skinsOf`, spec `SkinPreloadRules`), même
  passage par `ImageLabel` et même table `requested`. Mesure (Studio, 1 seul client) : `PreloadAsync` des 16 cartes
  d'un skin froid = 0,64 s (+100 Mo de `Memory`), mais le même appel sur un skin déjà demandé met encore 0,45 à
  0,60 s : ce chronomètre ne distingue pas le froid du chaud, il ne mesure donc pas le gris visible. Le gain du
  préchargement des autres joueurs n'est **pas mesuré** (il faut un 2e client : Test > Clients and Servers).
- Rojo (7.7) écrit bien `ColorMapContent`… d'une `SurfaceAppearance` depuis un `.model.json`, en build comme en synchro
  directe (vérifié dans Studio) : pas besoin de `.rbxm` pour les skins.
- Suites ouvertes : caisses (#332).

### Redéplier les UV d'un matériau (#335)

La crosse de l'AWP (`WOOD` : `Stock`, `Handguard`) n'occupait que 16 % de sa carte (longues bandes en diagonale, 111 px
par unité contre 250 à 300 pour les métaux) : les livrées y étaient floues. Redépliée : 55 %, 205 px par unité.

1. `blender -b assets/sniper/Sniper.blend --factory-startup --python tools/skins/repack_uv.py -- <sortie.blend>
   <corresp.npz> Stock,Handguard` : garde l'aplatissement d'origine, coupe en tronçons les îlots trop longs (le long de
   leur grand axe, coutures marquées), puis range tout à plat avec le packer de Blender. Chaque tronçon ne subit qu'une
   similitude. Le packer n'est pas déterministe d'un lancement à l'autre : garder ensemble le `.blend` et le `.npz` d'un
   même lancement. Le `.blend` réenregistré perd les données orphelines (Blender les retire à chaque enregistrement).
2. `uv run --with numpy --with pillow --with scipy tools/skins/remap_textures.py <corresp.npz> assets/sniper/textures
   <sortie> WOOD --check <aller-retour.png>` : transpose les cartes d'origine triangle par triangle et tourne la carte
   de normales avec son repère tangent. L'aller-retour (nouvelle carte reprojetée sur l'ancien dépliage) doit rester
   sous 1/255 : 0,25/255 en moyenne sur la crosse.
3. Recuire les cartes utilitaires (`bake_maps.py`), mettre à jour `PX_SCALE` dans `make_skins.py`, regénérer les skins
   (seules les cartes du matériau redéplié changent : les autres sortent identiques au bit près), comparer aux rendus
   d'avant (`render_views.py`, mêmes vues), puis republier : cartes d'origine, cartes des skins, mesh (`--only` de
   `export_mesh_fbx.py`), et poser mesh et cartes sur le viewmodel dans Studio avant de le réexporter.
- **Mesh d'une pièce de l'AWP** : exporter avec `--only <pièces> --no-turn`. Les meshes de l'AWP ont été publiés depuis
  un FBX brut ; avec la rotation habituelle d'`export_mesh_fbx.py`, la pièce arrive tournée de 180° (constaté : crosse à
  l'envers). Dans Studio (mode Edit, MCP) : `insert_asset` du Model dans `ServerStorage`, puis
  `vm.<Pièce>:ApplyMesh(modèle.<Pièce>)` : l'instance, ses `Motor6D`, sa taille et sa `SurfaceAppearance` sont gardés
  (taille et centre de masse identiques à 10⁻⁶ près si le repère est le bon).
- **Couper Rojo avant l'export sans clic** : ne pas utiliser `-Stop` ni `-ReleaseStudio` (Studio se reconnecte au checkout
  principal et le patch écrase les modifications faites dans Studio). Arrêter le processus `rojo` du worktree (le
  `.pid` de `worktrees/.run` est celui du `pwsh` parent : le tuer laisse `rojo` tourner), puis vérifier qu'aucune
  connexion TCP ne reste sur le port (`Get-NetTCPConnection -LocalPort <port>`), pas par une requête HTTP. Après
  l'export : relancer le script (Rojo) puis `-AcquireStudio`, qui reconnecte avec le patch de rattrapage.
- Référence : avant toute modification, regénérer les skins sur la cuisson actuelle et vérifier qu'ils sortent
  identiques aux PNG versionnés (écart 0 constaté). `make_skins.py` relit `assets/sniper/textures` pour chaque skin : ne
  pas remplacer ces cartes pendant qu'il tourne.

#### Châssis de l'AWP procédurale : une carte par pièce, dépliage par zones (#624)

Les skins illustrés crénelaient de près : le flanc gauche du châssis (vu en 1P) n'avait que 226 px par unité, sur une
carte partagée par crosse et garde-main. Géométrie inchangée (mêmes positions de sommets, mêmes tailles de MeshPart,
même nombre de triangles), seul le dépliage de `build_awp.py` change :

- **Une carte par pièce** : matériaux `WOOD_STOCK_PBR` (crosse) et `WOOD_GUARD_PBR` (garde-main), cartes
  `WOOD_STOCK_*.png` et `WOOD_GUARD_*.png`. Pour les skins, `maps["WOOD"]` reste un seul `Maps` (texels des deux cartes
  mis bout à bout, `CARDS` de `make_textures.py`) : aucun script de skin n'a changé de dessin, `Maps.save` écrit une
  série par carte. `make_rbx.py` suit `_parts` de `texture_ids.json` ; le jeu n'a pas changé (une `SurfaceAppearance`
  par pièce, préchargement sans doublon).
- **Zones** (`ZONE_DENSITY`, couche de faces `uv_zone` posée par `slab`, retirée après l'empaquetage) : flanc gauche
  et son congé 1, flanc droit, congé droit et dessus 0,6, dessous, tranches et intérieur des trous 0,3 (densités
  relatives). Les îlots sont séparés par zone, agrandis selon leur zone puis rangés au plus grand par un MaxRects
  déterministe (rotation de 90° permise).
- **Flancs coupés** (`STOCK_CUTS` = px 2895, `HANDGUARD_CUTS` = px 2066) : un flanc entier ne tient pas dans 1024 à la
  densité visée (crosse : 3,24 unités de long). La triangulation d'origine du flanc (`tessellate_polygon`) n'est faite
  que de cordes entre sommets du contour, souvent sur toute la longueur (292 triangles sur 686 de plus de 0,5 unité) :
  aucune coupe le long d'arêtes existantes n'aurait réduit les îlots. `slab(…, cuts=…)` coupe donc le contour par une
  corde presque verticale entre deux sommets du contour (`split_cap`) et triangule chaque morceau seul : mêmes sommets,
  même nombre de triangles, même surface plane ; une corde ne doit traverser ni trou ni zone vue en 1P (px 2440 à 2720).
  Les coutures se lisent mal : textures calculées en 3D, marges prolongées par le texel le plus proche.
- **Résultat mesuré** (`tools/skins/uv_report.py`, part de carte 1024 et px par unité) :

  | Zone | Crosse avant | Crosse après | Garde-main avant | Garde-main après |
  |---|---|---|---|---|
  | Flanc gauche | 8,7 % · 226 | 32,9 % · 439 | 3,3 % · 227 | 29,1 % · 669 |
  | Congé gauche | 1,5 % · 226 | 5,5 % · 439 | 0,7 % · 228 | 5,8 % · 673 |
  | Flanc droit | 8,7 % · 226 | 12,0 % · 265 | 3,3 % · 227 | 10,5 % · 401 |
  | Dessus | 4,7 % · 226 | 6,5 % · 264 | 2,8 % · 226 | 8,8 % · 401 |
  | Dessous | 4,6 % · 226 | 1,8 % · 141 | 2,8 % · 226 | 2,6 % · 215 |
  | Intérieur des trous | 3,6 % · 225 | 1,4 % · 140 | – | – |

  Gain linéaire sur le flanc gauche : 1,94x (crosse) et 2,95x (garde-main). Le garde-main plafonne sur ses bandes de
  pourtour (tronçons de 1,5 unité, ~1000 px à cette densité), pas sur son flanc.
- **Cuisson en float32** (`bake_maps.py`) : la position était en float16, soit un pas de ~0,005 unité sur l'AWP, deux
  texels à 440 px par unité (traits doublés en pointillés le long des bords). `Maps` la ramène au float16 pour les
  métaux et la lunette, dont les cartes restent ainsi identiques au bit près.
- **Densité par texel** : la cuisson écrit `den` (px par unité de chaque texel, tirée des triangles UV) ; le relief du
  châssis se convertit en normales avec elle (`make_textures.DENSITY["WOOD"]` = None). Les métaux gardent 226.
- **Cartes d'origine** : regénérées par `make_textures.py` sur la nouvelle cuisson (même peintre que les skins, grain
  au plein détail) plutôt que transposées. Contrôle par `remap_textures.py`, sur une correspondance écrite par
  `tools/skins/uv_correspondence.py` (par sommet et nature de face : `repack_uv.py` suppose les mêmes triangles, or
  les flancs ont été retriangulés) : aller-retour 0,07/255 (crosse) et 0,03/255 (garde-main) ; carte
  transposée et carte regénérée ne diffèrent que par le grain (couleur : 0,12/255 en moyenne).
- **Métaux non republiés** : la cuisson voit la nouvelle triangulation du châssis (rayons d'occlusion), un pixel d'une
  carte de métal de TREMPE en sortait décalé de 1/255. Seules les cartes `WOOD_STOCK` et `WOOD_GUARD` des skins sont
  remplacées : retirer l'entrée `WOOD` de chaque `ids.json`, `publish_skin.py` ne publie que ce qui manque.
- **Rendus « avant »** : `render_views.py` sur l'ancien `.blend` et les anciennes cartes. Une fois les `WOOD_*.png`
  retirés du dépôt, les relire depuis LFS (`git show HEAD:<chemin> | git lfs smudge`).
- Défaut d'origine, hors #624 : 82 triangles du flanc retournés sous le pontet (contour du pontet et bord de la crosse
  trop proches pour l'arrondi de 0,035).

## Tenues de personnage (#521)

Une tenue habille le rig R15 en blocs commun (`StarterCharacter`) sans en changer la forme : mêmes pièces, mêmes
tailles, même hitbox (tête comprise : boîte ramenée à la tête affichée par `HeadHitbox`, #539). Choix de l'utilisateur : on reste dans le style des blocs, la musculature est **dessinée** dans
les cartes (pas de corps réaliste, cf. pistes rejetées). Une tenue = un item `outfit.<nom>` de `InventoryRules.ITEMS`
(nom, `appearance`, `rarity`, `price`) et un dossier `assets/rbx/Outfits/<appearance>.rbxm`
(`ReplicatedStorage.Outfits.<appearance>`) : une `SurfaceAppearance` par pièce du rig, nommée comme elle, et en option
une `MeshPart` `Head` (coque de la tête : la tête du rig est une pièce à `SpecialMesh`, sans UV, qui ne prend pas de
`SurfaceAppearance`). `CharacterAppearance.dress` copie le tout (`verify_place.luau` vérifie les 14 cartes et que la
coque est sans collision, ni requête, ni contact, ni masse). Les bras des viewmodels portent les mêmes meshs que le rig
(ids 1699715541…) : les mêmes cartes s'y posent (`CharacterAppearance.dressArms`).

Fabrication (MERCURE, `assets/outfits/mercure/`) :

1. `uv run tools/outfits/r15_bake.py assets/outfits/mercure/mercure.py assets/outfits/mercure/maps` : télécharge les
   meshs du rig (Open Cloud), et pour chaque texel de l'atlas demande à la tenue son relief, sa couleur, son métal et
   sa rugosité, dans l'espace de la pièce en studs (avant = -Z, gauche = -X). Cinq atlas : Torso, LeftArm, RightArm
   (mêmes UV des deux côtés), LeftLeg, RightLeg. La normal map vient de la pente du relief (convention OpenGL). Une
   carte uniforme est écrite en 8 × 8.
2. `uv run tools/skins/publish_skin.py assets/outfits/mercure/maps/lisse mercure` (deux fichiers identiques ne sont
   publiés qu'une fois).
3. Studio : dossier `ReplicatedStorage.Outfits.<nom>` construit avec les ids de `ids.json` (et la coque insérée par
   `insert_asset`, PackageLink retiré), puis `lune run tools/rbxm/receive.luau Outfits` et `studio_export.luau` avec
   `ONLY = "Outfits"` ; détruire ensuite la copie faite à la main (Rojo recrée la sienne depuis le `.rbxm`).

Coque de la tête de MERCURE : le mesh de la tête classique de Roblox (`content/avatar/heads/head.mesh` de
l'installation de Studio, celui du `SpecialMesh` de type Head), à la taille où le rig l'affiche : 1,2 unité × 1,25
(échelle du `SpecialMesh`) × 1,588 (taille de la pièce) / 1,2, soit 1,98 × 1,99 × 1,98 studs
(tête affichée mesurée dans Studio le 18/11/2026 : 1,91 × 1,93 × 1,91, cf. `HeadHitbox`) (`assets/outfits/mercure/MercureHead.fbx`, publié en Model 92982065353684). Carte de couleur cuite dans Blender
(bandes du reflet selon la hauteur du point), sur un dépliage cylindrique refait (les UV d'origine de la tête,
faites pour le visage, envoient l'arrière sur un bord : bandes noires). **Piège :** une première coque dessinée à la main (cylindre arrondi
2,06 × 1,78) donnait une tête écrasée et élargie, refusée : partir du mesh d'origine. La tête du rig, cachée dessous,
reste la zone de headshot ; la coque n'arrête aucun tir (mesuré : rayon au centre de la tête → `Head`, rayon au-dessus
de la boîte de la tête → rien).

**Pièges :**

- **Roblox ne fait refléter au métal que le ciel.** Un chrome uni (métal 1, rugosité 0,1) sort rose pâle et mat sur la
  map (le ciel du couchant, sans le sol sombre) : aucun contraste. MERCURE peint donc son reflet dans la couleur
  (`shade` du module de tenue : ciel clair, ligne d'horizon nette, sol sombre, lus selon la normale en relief, vue de
  face) avec un tiers de métal seulement. Les reflets restent fixes quand on tourne autour : accepté par l'utilisateur.
  Vérifié le 18/11/2026 sur des sphères : métal PBR (SurfaceAppearance, matériaux Metal et Foil) = ciel très flou,
  gris rosé ; seule l'ancienne propriété `Reflectance` fait un vrai miroir (ciel, horizon, sol), mais elle est ignorée
  sous une SurfaceAppearance (plus de muscles) et, sur les faces plates des blocs, chaque face ne reflète qu'une
  direction (personnage brun foncé uni par face au couchant). Les deux montrés à l'utilisateur : reflet peint gardé.
- **Faces planes en métal = miroirs uniformes.** Bomber légèrement chaque face (`pillow`) casse l'effet « boîte ».
  Sur les jambes, bomber seulement en largeur : bombées aussi en hauteur, chaque pièce marquait une coupure au genou
  (rejeté par l'utilisateur, avec les muscles dessinés des jambes).
- **Muscles en plateaux = bulles.** Un relief à sommet plat se lit comme des boutons collés ; garder un sommet bombé
  (`muscle`) et des masses larges qui se touchent.
- **Studio garde l'échec d'une image tout juste publiée** (`AssetFetchStatus.Failure`), même une fois approuvée : il
  faut une autre id ou relancer Studio. Laisser une minute entre la publication et l'essai.
- **Le visage du rig est retiré, pas caché**, sous une coque : le clip de fin remet la transparence des Decals à 0.
- **Coude du viewmodel : faces superposées.** Avec l'AWP, le bras gauche est presque droit : les faces du bras et de
  l'avant-bras (mêmes largeurs, même pivot) se superposent presque au coude, et deux dessins différents s'y disputent
  l'affichage (scintillement, coupe en biais ; vu en jeu le 18/11/2026). Gris uni, c'était invisible. `dressArms`
  amincit donc de 4 % les bras (épaule au coude) d'un viewmodel habillé ; l'avant-bras passe devant, net. Pistes
  rejetées : effacer le dessin près du coude et donner aux bras de la 1re personne un chrome sans muscles (le chrome ne
  se lisait plus, refusé), le défaut venant de la superposition et pas du dessin. Pas de doigts dessinés sur les mains
  (jugés laids).

**Pistes rejetées :** corps humain réaliste (extension MPFB de Blender) calé sur les articulations du rig : jambes
courtes et épaules de gorille, le rig en blocs place hanches à 40 % et épaules très larges ; passer à un rig aux
proportions humaines : refusé (« on reste dans le style rig 15 ») ; traits d'encre façon comics sur les contours
(variante `encre`, gardée dans le module) : LISSE préférée ; tenues « métiers » (cordiste, jockey…) : pas assez
marquées ; série de corps changés en matière sur le pipeline de MERCURE (NÉOPRÈNE, PLÂTRE, BRONZE, PORCELAINE, CHITINE,
PR fermées) : la piste « matière » était une méprise, seul MERCURE la garde.

**Direction (18/11/2026) : des agents dans l'esprit de CS, en blocs.** Archétypes de soldats et d'équipements
(démineur, combinaison chimique, combattant du désert, maintien de l'ordre…), sans insigne, nom ni copie d'un agent
existant ; pas de tenue commune pour l'instant. Grosses épaulières et casques permis, en décor (hors collision et
balles). Chaque tenue a sa propre silhouette, validée sur une planche de concept avant toute fabrication :

1. Gabarit : `blender -b --factory-startup --python tools/outfits/gabarit_rig.py -- <dossier>` (rig nu de face,
   de trois quarts, de dos ; le script rend le chemin absolu, Blender résolvant sinon un chemin relatif depuis `C:\`) puis
   `uv run tools/outfits/gabarit_planche.py <dossier>` → `gabarit_rig.png` (1536 × 1024).
2. Brief : `assets/outfits/concepts/<tenue>.brief.md` (en anglais, à coller avec le gabarit dans un modèle d'image
   externe) : règles du corps en blocs (pas d'anatomie, pas de doigts, ajouts limités), palette fermée de 3 ou 4
   couleurs, une forme signature par tenue, ni texte ni insigne ni arme.
3. L'utilisateur rapporte la planche (`assets/outfits/concepts/<tenue>.png`) et la valide ; seulement ensuite,
   fabrication : volumes ajoutés modélisés dans Blender, matières cuites par `r15_bake.py`.

**Volumes ajoutés (DÉMINEUR, `assets/outfits/demineur/`)** : casque, col, épaulières, plastron et tablier sont des
MeshParts du dossier de la tenue, une par couleur et par pièce du rig qui la porte, sans texture (couleur, matière et
`Reflectance` posées sur la MeshPart). Attributs : `OutfitAttach` (pièce du rig), `OutfitOffset` (CFrame par rapport à
elle), `OutfitHidesHead` (casque fermé : la tête du rig est cachée, elle reste la hitbox). `CharacterAppearance.dress`
les soude au rig (`attachPiece`) sans collision, requête, contact ni masse ; `verify_place` contrôle ces attributs.
Mesuré le 18/11/2026 (rayons dans Studio) : rayon au centre de la tête → `Head` ; au-dessus de la tête (casque) et dans
une épaulière → rien ; masse du personnage inchangée (57,376 avec ou sans tenue). Les bras du viewmodel ne prennent que
les cartes (pas d'épaulière en 1re personne).

1. Cartes : `uv run tools/outfits/r15_bake.py assets/outfits/demineur/demineur.py assets/outfits/demineur/maps`.
   **Couleurs en linéaire** : r15_bake applique le gamma à l'écriture, une couleur relevée sur une planche (sRGB) se
   convertit d'abord (`srgb()` du module), sinon tout sort délavé (noir → gris moyen).
2. Volumes et aperçu : `uv run tools/outfits/rig_obj.py <dossier>` (rig en OBJ), puis
   `blender -b --factory-startup --python assets/outfits/demineur/demineur_meshes.py -- <dossier des OBJ> --fbx <sortie.fbx> --preview <dossier>`
   (écrit `pieces.json` : pièce, décalage = centre de la boîte du mesh, couleur, matière). Comparer l'aperçu à la planche.
3. `uv run tools/skins/publish_skin.py assets/outfits/demineur/maps/base demineur` et
   `bash tools/publish_asset.sh <sortie.fbx> Model DemineurPieces`.
4. Studio : `insert_asset`, puis dossier `Outfits.demineur` = SurfaceAppearance de MERCURE clonées avec les ids de
   `ids.json` + MeshParts insérées, avec les attributs et l'aspect de `pieces.json` ; export comme ci-dessus. L'export
   réécrit aussi `mercure.rbxm` (octets différents, même contenu) : le restaurer avec `git checkout`. Après l'export, la
   copie faite à la main et celle de Rojo coexistent sous le même nom : détruire les deux et reconnecter Studio
   (`-ReleaseStudio` puis `-AcquireStudio`) pour que Rojo recrée la sienne.

**ABRI (`assets/outfits/abri/`)** : même procédure. Les volumes (cagoule, masque, filtres, visière, sac) utilisent
`tools/outfits/mesh_kit.py`, les outils communs (primitives, booléens, coque de tête, pieces.json, FBX, aperçu) : une
nouvelle tenue part de `abri_meshes.py` plutôt que de recopier `demineur_meshes.py`. Une forme vue de face (visière,
masque) se découpe en intersectant une coque cylindrique (`arc_shell`) avec un pavé arrondi profond (`kit.intersect`).

Pièges vus sur ABRI (18/11/2026) :

- **Le dessus d'un membre partage ses UV avec le bas de sa face avant** (jambe : le dessus, caché dans la cuisse,
  recouvre le bas de l'avant du tibia dans l'atlas). Avant correction, la couleur du dessus écrasait les bottes de
  face. `r15_bake` écrit désormais les faces dessus/dessous en premier (DÉMINEUR et MERCURE recuites le 18/11/2026,
  #559, #551).
- **`publish_skin` ne republie pas une carte déjà listée dans `ids.json`** : après une nouvelle cuisson, supprimer
  `ids.json` pour publier les nouvelles cartes (sinon les anciennes ids restent, sans erreur).
- **Le `require` du MCP garde ses modules en cache** : un item ajouté au catalogue n'y est pas vu. Pour habiller un
  mannequin dans Studio, copier les SurfaceAppearance et souder les pièces à la main (comme `dress`).
**Recuire une tenue existante** (correctif de `r15_bake`, sans changer de pièce) :

1. Copier l'ancien dossier `maps/` hors du dépôt, recuire, puis comparer les atlas avant/après (écart amplifié) : seuls
   les défauts visés doivent bouger.
2. Supprimer `ids.json`, republier (`publish_skin.py`).
3. Studio connecté au worktree : changer directement les quatre cartes des `SurfaceAppearance` de la copie Rojo de
   `ReplicatedStorage.Outfits.<nom>` (`UpperTorso`/`LowerTorso` → atlas Torso, `<côté>UpperArm`/`LowerArm`/`Hand` →
   `<côté>Arm`, jambes et pieds → `<côté>Leg`), sans reconstruire le dossier, puis exporter `ONLY = "Outfits"`.
   Reconnecter Studio ensuite (`-ReleaseStudio`, `-AcquireStudio`).
4. Comparer en jeu sur deux mannequins (`StarterCharacter` cloné, SurfaceAppearance anciennes et nouvelles) au même
   cadrage.

Lune ne sait pas relire un `.rbxm` écrit par Studio (`Property Folder.Tags should be SharedString`) : la mise à jour des
ids passe donc par Studio.

- Plis du caoutchouc : un motif de sinus croisés sur toute la surface se lit comme des rayures diagonales ; garder des
  plis larges aux articulations, effacés sur une partie de la largeur, et un gonflement mou sans arête.

## Ajouter un couteau

Un couteau qui se joue comme la M9, avec un autre modèle et d'autres animations. Le comportement de mêlée est piloté par
la config (`IsMelee`), pas par le nom de l'arme ; seuls quelques endroits nomment la M9.

1. **Modèle** : chercher la forme par aperçus three.js (ci-dessus), puis le modéliser dans Blender par script avec des
   UV propres et les cartes PBR en PNG, publier (« Publier un asset » ci-dessus, point Mesh), `insert_asset`.
2. **Viewmodel** : copier `ViewModels.M9Bayonet` (bras, `FakeCamera`, `HumanoidRootPart`, Motor6D), remplacer la pièce
   `Handle` par le nouveau mesh, en gardant son nom (le 3P en a besoin) et ses joints. Réexporter.
3. **Animations** : `Equip`, `Shoot`, `Shoot2`, `Stab`, `Inspect` (noms lus par `WeaponConfig`), méthode de
   `docs/animations.md` à partir d'une vidéo de référence ; le rig de `assets/m9_viewmodel/` (`rig.json`,
   `build_viewmodel.py`) sert de base. Le coup part au marqueur `Stab Sound`.
4. **Tool** : copier `ReplicatedStorage.Tools.M9Bayonet`, attributs `ViewmodelName` (le nouveau viewmodel) et
   `WeaponName` (la nouvelle entrée de config). Puis l'item dans le catalogue de l'inventaire (`InventoryRules.ITEMS`,
   id stable `weapon.<nom>`, `tool` = nom du Tool) : sans lui, aucun joueur ne reçoit l'arme (admin compris), et dans
   `InventoryRules.DEFAULT_ITEMS` si tout joueur doit l'avoir (#267).
5. **Config** : une entrée dans `WeaponConfig.Weapons` (copier `M9Bayonet` : mêmes dégâts et cadences pour un couteau
   identique en jeu ; refaire `ThirdPerson.Grip` pour le nouveau mesh, `tools/anim/poses3p/`), et une poussée dans
   `DeathRules.PUSH_BY_WEAPON` (sinon `DEFAULT_PUSH`).
6. **Endroits qui nomment la M9**, à décider selon que le couteau la remplace ou s'y ajoute : `BotCombatRules.KNIFE`
   (couteau des bots, pris dans l'inventaire par défaut : la M9 depuis #703, le Ka-Bar de #267 à #703). L'accueil du menu prend tout seul les
   Tools possédés de `ReplicatedStorage.Tools` (`MenuScene`, attribut `WeaponName`) et tient un couteau le long du corps (`MenuPoses.Melee`, tenue M2, avec la prise du jeu). Une nouvelle arme à
   distance demande sa tenue de menu (`MenuPoses`, tenue M1 de `tools/anim/poses3p/poses.js`).
7. **Profil (vignettes, shop)** : une arme vendue au shop a une entrée dans `WeaponProfile.REFERENCES` (pièce dont les
   axes suivent l'arme, direction de la pointe et du haut dans son repère, mesurées dans Studio), exigée par le test
   `WeaponProfile` ; sans elle, vignette et aperçu peuvent montrer l'arme tournée de 180° (#429, `docs/ui.md`).
8. `rojo build` + `tools/rbxm/verify_place.luau` (signale un Tool sans entrée de config), puis le helper de playtest sur
   le nouveau Tool.

### Retour d'expérience : le Ka-Bar (3 MeshParts, retiré en #703)

Mesh et textures déjà publiés (créateur 434916384) : `KaBar_Mesh` (Model) `83975015198873` ; images des `SurfaceAppearance`
(`ColorMap`, `MetalnessMap`, `NormalMap`, `RoughnessMap`) : lame `124191312180866`, `74907094682910`, `94195951916794`,
`140077592249861` ; ferrures `118493701544171`, `97521279426765`, `139401042642764`, `117522299042669` ; manche
`133923595339041`, `97532613922522`, `73079325706533`, `87566334772377`. Le script `export_mesh.py` qui refaisait le FBX est dans l'historique git (`baf50b49:assets/kabar_viewmodel/`).

- **Un couteau en plusieurs matières = plusieurs MeshParts** : `Handle` (le manche, qui porte le Motor6D `Handle`) et des pièces
  soudées par `WeldConstraint` (`Blade`, `Fittings`). Le 3P clone toutes les pièces du viewmodel et les soude à `Handle`.
- **Repère après l'import FBX** : la pointe est à -Z local, l'épaisseur de la lame sur X, le dos sur +Y. Le repère de prise du script
  d'animation (+Z pointe, +X tranchant) se retrouve avec `Q = CFrame.fromMatrix(0, (0,-1,0), (-1,0,0))` : `Handle.CFrame = Hs * Q`
  et `C1 = Q⁻¹ * C1_script`. Le `Grip` 3P devient celui de la M9 recalé : `Grip_M9 * CFrame.new(0,0,-1.21) * Q`.
- **Le FBX exporte aussi le cube de la scène par défaut** (`--factory-startup`) : le supprimer avant l'export (fait dans `export_mesh.py`).
- **`insert_asset` d'un Model publié** rend les MeshParts à leur disposition d'origine (pièces à rotation identique) : on y lit les
  décalages relatifs avant d'assembler.
- **Pas d'export complet pendant que Rojo est connecté** : un petit serveur local qui n'écrit qu'un seul `.rbxm` (celui du viewmodel modifié) évite de réécrire
  les autres armes. Le MCP Studio n'autorise que `localhost:34990` (liste HTTP de l'Assistant) : y faire tourner aussi le serveur
  de capture des animations (`CAPTURE_PORT=34990`, voir `docs/animations.md`), pas le 34991 par défaut.
