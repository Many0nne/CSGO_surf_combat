# Maps

Référence pour modifier une map ou en construire une autre. Maps du jeu, jouées tour à tour (une par round, #594) :
**Dizzy** (réplique de ar_dizzy) et **Radoub** (map inventée, #593, habillée en #596) ; **Ski2** (#649,
maquette grise, dernière de la rotation). Les maps de surf **Le Huit**
(#636) et **Le Col** (#646) ont été retirées par #649 (sections gardées plus bas pour leurs mesures) ; avant elles,
l'Arène et la ville ensablée : leurs leçons sont dans « Maps retirées ».

## Choisir la map jouée (rotation, #594)

Chaque map est un `.rbxm` de `assets/rbx/Maps`, toutes synchronisées par Rojo dans `Workspace.Maps` (on les édite là
dans Studio). En jeu :

- **Ordre** : `GameConfig.MAP_ROTATION`, une map par round. Depuis #721 les joueurs votent pour la suivante (cf.
  « Vote de la map suivante ») ; la rotation fixe est la **map par défaut quand personne ne vote** (et sert de tirage
  et donne l'ordre des vignettes). Actuellement : `Dizzy`, `Radoub`, `Ski2` (Ski2 passé en dernier à la demande de l'utilisateur ; Dizzy ouvre le serveur). Une map présente mais absente de la liste passe après les autres ; une
  map de la liste absente est sautée (`MapSelection.nextInRotation`, testée).
- **Au démarrage** (`MapRotation.init`, appelé par `init.server` avant les premières apparitions) : la première map reste
  dans `Workspace.Maps`, les autres sont rangées dans `ReplicatedStorage.MapStore` (`MapSelection.setup`). Attributs de
  `Workspace.Maps` : `ActiveMap` (map jouée) et `NextMap` (map du round suivant).
- **Fin de round** : le bandeau de fin porte le vote de la map suivante (#721) puis annonce « PROCHAINE MAP », puis le clip de la partie est rejoué **dans la map
  de la manche** ; `RoundManager` appelle `beforeIdle` à la fin de ce résultat, juste avant le retour à idle qui
  autorise les apparitions, et `MapRotation` échange alors les maps : la première apparition se fait sur la nouvelle.
  Piste rejetée : échanger pendant le bandeau (1 s après son apparition) faisait jouer le clip dans le vide. Un serveur d'entraînement (manche sans fin) ne tourne jamais. À l'arrivée dans une
  manche sur une map pas encore annoncée, le HUD affiche son nom 2,5 s (`RoundHUD.showMapTitle`, `HUDRules.mapTitle`).
- **Lire la map** : toujours par `MapSelection` (`current`/`currentName` sans attendre, `waitForActive` pour une copie
  faite une fois comme le décor du menu, `observe` pour tout ce qui relève le contenu de la map : volumes de mort
  `KillZone`, géométrie anti-triche `CharacterSync`, murs d'air des bots, boosts et échelles du client), jamais par un
  nom en dur ni par un cache gardé d'un round à l'autre. `MapSelection.find` trouve aussi une map rangée (lecteur de
  démo).
- **Plans des bots** : un par map, gardé (`NavPlan.build`, `NavPlan.setActive`). La map jouée d'abord (dans
  `Workspace.Maps`), puis chaque autre map sur une **copie** rangée dans un `WorldModel` de `ServerStorage` (`NavWorld`,
  #605) : rien n'est répliqué aux clients, la map rangée ne bouge pas. Copie et destruction sont étalées sur plusieurs
  frames (`SlicedWork.cloneInto`, repère `map copie`), et toutes les requêtes du plan (rayons, `GetPartsInPart`, et la
  simulation des rampes par `CharacterMotor`) passent par le monde de la map (paramètre `world`, Workspace par défaut).
  Un changement de map ne fait jamais attendre les bots, sauf au tout premier round si le plan suivant n'est pas fini.
  Piste rejetée : **prêter** la map à `Workspace.Maps` le temps du calcul (#594) : deux changements de parent répliqués
  à tous les clients en pleine manche (une image client de 170 à 250 ms chacun, cf. tableau ci-dessous), et la map
  prêtée était rendue et solide chez eux pendant ~13 s.
- **Préparé à l'avance** (#605) : tout ce qui se relève une fois par map se garde par map (la map rangée n'est pas
  détruite) et se calcule dès que la map est jouée **ou annoncée** (`MapSelection.observeNext`, attribut `NextMap`),
  en tâche de fond : liste des murs d'air et grillages des tirs (`MapGeometry.prepare`, client et serveur), boîte de la
  map des zones de mort (`init.server`). Le premier tir sur une nouvelle map ne parcourt plus ses ~20 000 pièces.
  Exception, Studio seulement : `DebugMap` posé hors round change la map sans l'annoncer, la liste est alors calculée
  d'une traite (serveur au changement, client au premier tir) ; ne pas mesurer un gel de premier tir par ce chemin.
- **Forcer une map dans Studio** : attribut `DebugMap` de `Workspace` (nom d'une map), en contexte Server pendant le
  playtest : `workspace:SetAttribute("DebugMap", "Radoub")`. Hors round (menu), la map change tout de suite ; pendant un
  round, elle est annoncée pour le suivant. Tant qu'il est posé, la rotation reste sur cette map ; le retirer
  (`nil`) la relance. Ignoré hors Studio. Rounds courts pour voir la rotation : attribut `RoundDuration` (secondes).
  **DebugMap prime sur le vote** : tant qu'il est posé, aucun vote ne s'ouvre (`MapVoteRules.shouldOpen`) et
  `MapRotation.setNext` ignore une gagnante.

## Vote de la map suivante (#721)

- **Où et quand** : sur le bandeau de fin de manche, à la place de l'ancien « PROCHAINE MAP » seul. Le bandeau dure
  jusqu'à `GameConfig.MAP_VOTE_DURATION` (10 s), se ferme plus tôt quand chaque joueur humain en jeu a voté (ou est
  parti), puis montre la gagnante `GameConfig.MAP_VOTE_REVEAL` (1,5 s) avant le clip de la partie. Sans vote
  (`RESULT_DURATION`, 6 s), le bandeau est comme avant. Le clip annonce la gagnante (« PROCHAINE MAP · SKI2 ») et
  l'échange de map reste dans `MapRotation.onRoundEnded`, après le clip.
- **Règles** : `MapVoteRules` (partagé serveur/client, testé : `tests/specs/MapVoteRules.spec.luau`) : ouverture
  (`shouldOpen` : au moins 2 maps, un joueur humain, pas de `DebugMap`), vote changeable (`cast`), joueur parti
  (`removeVoter`), fermeture anticipée (`allVoted`), dépouillement (`counts`), **égalité tranchée au hasard** entre
  les maps à égalité (`close`, RNG injectable), **aucun vote → map de la rotation** (`MapSelection.nextInRotation`),
  lecture des messages réseau (`readOpening`, `readMessage`). Les 3 maps sont toujours proposées, y compris celle
  qu'on vient de jouer ; les bots ne votent pas.
- **Serveur** : `src/server/MapVote.luau`. Remote `MapVote` (`NetworkProtocol.Names.MAP_VOTE`) : `RemoteGuard`
  (chaîne ≤ 40, 3/s, rafale 8), puis vote ouvert, joueur attendu et map proposée (`MapVoteRules.cast`).
  `RoundManager` ouvre le vote avec `RoundResult` (champ `vote`), attend sa fin puis le clip seul
  (`HighlightClipRules.clipPhase`) ; la gagnante est publiée dans `NextMap` (`MapRotation.setNext`). Pas de vote sur
  un serveur d'entraînement (manche sans fin). Sortie `[MapVote]` : ouverture, fermeture (durée, raison), gagnante.
- **Client** : `MapVotePanel` dans le bandeau (`RoundHUD`), cf. `docs/ui.md`. Le client suit le message de fermeture
  du serveur, pas un minuteur local (filet : durée + 2 s).
- **Mesuré (Studio, playtest solo, 10 s / 1,5 s)** : sans vote, fermeture à 10,05 et 10,02 s, bandeau fermé à 11,88 et
  11,73 s, map suivante chargée (Radoub, puis Ski2, ordre de la rotation) ; 1 joueur qui vote Ski2 à ~7,5 s : fermeture
  à 7,52 s (« tous ont voté »), bandeau fermé à 9,05 s, Ski2 chargée. Bandeau = fermeture du vote + 1,5 s + ~0,2 s de
  réseau (avant : 6 s fixes). **Non vérifié en jeu** : vote encore ouvert à 2 joueurs et égalité (le MCP ne lance qu'un
  playtest solo), couverts par les tests Lune seulement (200 tirages réels : les 3 maps sortent).
- **Vignettes** : `assets/ui/maps/<Map>.png` (480 × 270, LFS), vue aérienne de chaque map, publiées en Decal
  (`tools/publish_asset.sh`, cf. `docs/assets.md`). Id de l'image (pas du Decal) dans
  `LoadingRules.THUMBNAILS` (`src/first`, lu aussi par `MapVotePanel` et la page de chargement) : Dizzy `136917848458924` (Decal 101988178960608), Radoub `71843602386314` (Decal
  88483088663529), Ski2 `101461123030398` (Decal 135544857653739). **Les refaire** (map modifiée ou nouvelle map) :
  en Studio (Edit), caméra en plongée sur la zone jouable, FOV 40° ; masquer les autres maps (`LocalTransparencyModifier`
  = 1 sur leurs pièces, sans sauvegarder la place : en Edit les 3 maps sont dans `Workspace.Maps` et du décor d'une
  autre apparaît en fond) ; baisser la brume le temps de la capture (`Atmosphere.Density` 0,33 → 0,08, `Haze` 1,2 →
  0,3, sinon tout est délavé vu d'en haut) puis remettre les valeurs ; recadrer en 16:9. Cadrages retenus : Dizzy en
  trois-quarts en diagonale depuis un coin (la grue ne coupe plus l'image), Radoub en trois-quarts depuis le sud
  (forme du chantier et hangar bleu), Ski2 en vue de dessus (tracé des rampes ; la map est presque carrée, elle
  n'occupe que ~53 % de la largeur en 16:9, contre ~80 % pour les deux autres). Les cadres jaunes de Ski2 sont les
  néons des boosts (`BoostFx`), visibles en jeu : gardés. Une map sans vignette garde un fond sombre avec son nom.
  Ajouter une map = l'ajouter à `MAP_ROTATION`, sa vignette, et son id dans `LoadingRules.THUMBNAILS`.

Coût mesuré (20/11/2026, Studio, playtest solo : client et serveur dans le même processus, fenêtre bridée par
Studio, 40 à 68 ms par image au repos ; Dizzy 19 939 pièces ; Radoub habillée (#596) 6 725 pièces, maquette 406) :

| Mesure | Radoub habillée | Radoub maquette |
|---|---|---|
| Plan de Dizzy (au démarrage) | 25,5 s | 25,0 à 53,8 s (7,8 s en jeu le 09/11, cf. `docs/bots.md`) |
| Plan de Radoub (pendant le 1er round) | 12,7 s (45 089 cases) | 3,6 à 13,5 s |
| Échange côté serveur (`[MapRotation]`) | 139 ms (→ Radoub), 91 ms (→ Dizzy) | 47 à 310 ms |
| Pic client Dizzy → Radoub | une image de 182 ms (repos 40 ms) | 233 ms (repos 68 ms) |
| Pic client Radoub → Dizzy | une image de 170 ms | 255 ms |
| Piste rejetée : maps rangées dans `ServerStorage` | non refait | Dizzy remise : une image de 1 249 ms, 7 images > 100 ms |

D'où `ReplicatedStorage.MapStore` : les clients gardent les maps rangées en mémoire (pas de réplication au changement),
mais ni rendu ni collision. La saccade restante (0,2 s environ) tombe entre la fin du clip et l'apparition (volets de
transition), pas en jeu. Non mesuré sur un vrai client en ligne (réseau, machine modeste).

Plans sur copie (#605, mesure du 25/11/2026, Studio, playtest solo, fenêtre bridée : 67 ms par image au repos, pire
image au repos 141 ms côté client, 144 ms côté serveur) :

| Mesure | Avant : map prêtée à `Workspace.Maps` | Après : copie dans `NavWorld` |
|---|---|---|
| Map vue par le client pendant le calcul | Radoub ajoutée à `Workspace.Maps` (rendue, solide) | `Workspace.Maps` = `[Dizzy]` de bout en bout |
| Pire image client | 185 ms (au prêt) | 158 ms (= pire image pendant le plan de Dizzy, 160 ms) |
| Pire frame serveur | 258 ms (78 ms de prêt, 70 ms de rangement) | 119 ms (copie de Radoub : 1,4 s, 23 frames) |
| Plan de Radoub (empreinte `NavRules.fingerprint`) | `bd16143a`, 45 089 cases | `bd16143a`, 45 089 cases |
| Plan de Dizzy (au cas où DebugMap ouvre sur Radoub) | `0f33baae`, 41 191 cases, 4 trajets de rampe | `0f33baae` |

Contrôle d'identité refait à la main (mode Edit, `execute_luau`) : construire la même map dans le Workspace puis sur
une copie (`SlicedWork.cloneInto` dans un `WorldModel`), et comparer `NavRules.fingerprint` des deux plans.
`WorldModel` hors du Workspace : rayons, `Blockcast`, `Spherecast` et `GetPartsInPart` y marchent (la sonde de
`GetPartsInPart` doit être rangée dans le même monde, d'où une sonde `PenProbe` par monde dans `WallSlide`).

## Dizzy (map par défaut)

Toit d'un gratte-ciel au-dessus des nuages, reproduit d'après `ar_dizzy` (CS:GO, port CS2 `ar_dizzy.vpk` de ModDB) :
pièces, escaliers, mât central, deux grandes rampes de surf dans les fosses d'angle. Habillage à nous (béton, enduit
blanc cassé à bande bleu clair, tôle ondulée, acier, fût de tour aux fenêtres allumées, mer de nuages au
crépuscule). Jouable à pied, apparition au sol (36 points : 24 `info_player_*` de l'original, attribut `Team` T ou
CT, et 12 points ajoutés en 4 zones, `Team` = `FFA`, cf. « Points d'apparition »), pas de boosts, mouvement et gravité
du jeu inchangés.

- **Échelle** : 10 studs par mètre en plan, 7 en hauteur (`H_SCALE`, `V_SCALE` de `extract_dizzy.py`), environ
  560 × 600 studs, toit à Y = 0. Rampes de surf à ~62° (69° dans l'original). Une v1 à 5 et 3,5 studs par mètre
  (~310 × 330) a été jugée trop petite.
- **Mort** : `KillHeight` = haut du `trigger_hurt` de l'original (−89 studs). Le fût et les nuages sont sans collision.
- **Décalage** : la map est posée à (2000, 0, 0) pour ne pas se superposer à une autre map en mode Edit.
- **Murs d'air gardés** (`playerclip`, deux `func_brush` à rendu désactivé) : pièces invisibles, `CanQuery` vrai. Ils
  font partie du jeu : pentes invisibles à 20-25° sur les escaliers (contremarches de 0,41 m = 2,9 studs, au-delà de
  `STEPUP_HEIGHT`), bords fermés.
- **Murs d'air et balles** (#292, décision de l'utilisateur) : les murs d'air (`Geometry.Clips`) et les boîtes des
  grillages `passbullets_chainlink` arrêtent le mouvement (`CanCollide` et `CanQuery` inchangés) mais **pas les
  balles** : un mur invisible qui arrête une balle est incompréhensible. Les rayons de tir et de vue les écartent
  par `src/shared/MapGeometry.luau` (`bulletTransparent` en exclusion, `castThrough` en inclusion) : tir du joueur
  (`HitscanSystem`), ligne de vue du serveur (`isShotObstructed` d'`init.server`), tir et vue des bots, notes du plan.
  Un nouveau rayon de tir passe par ce module. Reste à aligner : le tracé des tirs des autres (`ShotEffects`,
  cosmétique). La mêlée n'est pas un tir : le couteau du client (`MeleeHitDetection`) et sa ligne de vue serveur
  (`isMeleeObstructed`) gardent les murs d'air et les grillages. Les poteaux (`chainlink`, boîtes de 0,95 × 0,51 ×
  22,8, rhabillées en tube visible) arrêtent toujours les balles. Dossiers lus par le code
  (`MapGeometry.REQUIRED_FOLDERS` : `Geometry.Clips`, `Geometry.Ramps`, `GroundSpawns`, `Ladders`) : leur absence fait
  échouer `verify_place` (CI).
  **Piste rejetée : une liste d'inclusion « toute la map sauf eux ».** Les grillages sont dans `Geometry.Decor` avec
  tout le décor : la liste compte 1 416 entrées sur Dizzy et chaque raycast passe de 5 à 43 µs (mesuré en Studio le
  2026-11-13, 2 000 segments) ; la phase vue du plan des bots est montée à 34,7 s. Garder `Include { map }` et relancer
  le rayon juste derrière une pièce traversée (`castThrough`).

### Relevé du plan (sans trou)

Le plan `tools/map/dizzy_layout.json` est produit par `tools/map/extract_dizzy.py` : ne pas l'éditer à la main. Sources
hors dépôt (propriété de Valve, dépôt public) : `worktrees/.archive/ar_dizzy.1/ar_dizzy.vpk`, extraction et Source 2
Viewer dans `worktrees/.tools`. Le dépôt ne contient que des cotes et des pièces, ni maillage ni texture de Valve.

1. Extraire (une fois) avec Source 2 Viewer (`worktrees/.tools/vrf/Source2Viewer-CLI.exe`) dans
   `worktrees/.tools/dizzy_out` : `-f maps/ar_dizzy/world_physics.vmdl_c --gltf_export_format glb -d` (collision du
   monde) et `--vpk_filepath maps/ar_dizzy/entities/ -o .../ents --gltf_export_format glb -d` (entités et brushes).
2. Relever : `blender -b --factory-startup --python tools/map/extract_dizzy.py -- ../.tools/dizzy_out tools/map/dizzy_layout.json`
   (Blender sans interface, ~10 s ; ne pas le lancer dans la session Blender de l'utilisateur, le calcul la fige).
3. Vérifier : `blender -b --factory-startup --python tools/map/verify_dizzy.py -- ../.tools/dizzy_out tools/map/dizzy_layout.json`.
   Mêmes rayons (~500 000, verticaux et horizontaux) tirés dans la collision d'origine et dans les pièces relevées ;
   liste les trous et les surplus groupés, avec la pièce responsable. État au relevé : 6 groupes de 3-4 rayons, sur une
   seule ligne (fente d'un angle rentrant, déjà là avant les règles de bord), 0,7 % de rayons en surplus (décor approché
   par sa boîte).
   Scintillement : `tools/map/zfight_dizzy.py` (mêmes arguments, puis la tolérance), cf. « Scintillement » ci-dessous.
4. Générer : `lune run tools/map/build_dizzy.luau` (sans Studio, plugin Rojo déconnecté de ce serveur) écrit
   `assets/rbx/Maps/Dizzy.rbxm`. Puis `rojo build default.project.json -o CSGO.rbxlx && lune run tools/rbxm/verify_place.luau`.
   Le générateur mesure les rampes de surf et refuse d'écrire la map s'il reste un rebord (cf. « Rampes de surf :
   surface continue ») ; même mesure à la main : `lune run tools/map/verify_ramps.luau`.

Méthode et pièges (pour ne pas les redécouvrir) :
- **La collision du monde n'est pas faite de blocs** : c'est un maillage fermé (le toit d'un seul tenant), sols et murs
  en surfaces. La v1 le relevait par rayons verticaux tous les 0,5 m : murs fins et bords ratés, d'où ses trous. Seul le
  petit décor est en blocs convexes.
- **Chaque face plane devient une dalle** collée à la face, épaissie vers l'intérieur (moitié de l'épaisseur locale au
  plus, pour que les deux faces d'un mur fin ne se chevauchent pas). Sols, plafonds et pentes sont retirés de `EPS`
  (0,03 stud) sous leur face ; les murs sont posés sur leur face et gardent les arêtes saillantes (cf. « Scintillement »).
  Rectangles quand le plan s'y prête, sinon deux `WedgePart` par triangle. Couverture sans trou par construction.
- **Jonctions en T** : un sommet posé au milieu de l'arête du voisin, partout. Regrouper les triangles par plan, pas
  par arête commune (sinon chaque triangle est isolé : 65 000 pièces). Une couverture en rectangles n'est acceptée que
  si son aire égale celle des triangles, contrôlée par morceau source : un contrôle par triangle refuse deux
  demi-rectangles qui forment un rectangle exact (40 000 coins).
- **Solides qui se recouvrent** : la collision d'origine superpose des solides (moulure de 2,85 studs encastrée dans
  un mur, gaine dans un plafond) dont les faces sont dans le même plan. Relevées morceau par morceau, elles donnaient deux
  dalles sur la même surface, qui scintillaient (bandes horizontales sur les façades, ~8 000 paires visibles). Les faces
  sont donc regroupées par plan sur toute la map, en amas de triangles qui se touchent (`plane_groups`), et l'union de
  l'amas est couverte une seule fois ; les triangles identiques sont écartés (faces confondues visibles : 19 600 →
  14 000 studs²). Sans effet visible notable : ce n'était pas la cause principale du scintillement (ci-dessous).
- **Décor** : un bloc devient sa boîte orientée s'il est petit (< 8 studs, tuyaux) ou la remplit à 60 % ; jamais un mur
  d'air. Exiger la convexité ou 85 % doublait le nombre de pièces pour un gain faible. Axes de la boîte : écarter les
  résidus de projection (float32), sinon les axes ne sont plus orthonormés et la boîte part à 100 studs.
- **Repère** : Blender x = y source, y = −x source (pouces × 0,0254), vérifié par raycast (les spawns tombent tous
  0,406 m au-dessus d'un sol). Roblox (X, Y, Z) = (x·10, (z − 198)·7, −y·10).
- Écartés : boîte de ciel (`physics_sky`), échelles, fût sous 190 m (remplacé par le décor du générateur).
- Environ 14 000 pièces ancrées, dont ~10 000 coins, surtout aux plafonds.

### Scintillement (résolu le 05/11/2026)

Dizzy scintillait à distance : bandes sombres dentelées sur les façades, rayures sur les rebords. Mesure de référence
(`zfight_dizzy.py`, TOL 0,1) : 245 000 studs² de faces superposées avant, 33 000 après, dont la moitié entre murs (même
couleur, invisible). Quatre causes, chacune traitée par une règle de `extract_dizzy.py` :

1. **Tranche aux arêtes saillantes** (la principale) : la tranche d'une dalle de sol ou de plafond tombait dans le plan
   du mur voisin, 0,03 stud devant lui et dans une autre couleur. Le mur garde maintenant le coin : posé sur sa face
   (sans `EPS`), il monte jusqu'au plan du sol ; le sol ou le plafond recule de l'épaisseur de la dalle du mur moins
   `EDGE_OVERLAP` (`edge_shift`, épaisseur lue dans l'index `WallSlabs`, la plus mince du bord). Arêtes mur/mur et angles
   rentrants : rien ne bouge. Conséquence visible : le haut d'un rebord prend la couleur du mur sur l'épaisseur du mur.
2. **Ailettes** : un dessus ou dessous encadré par deux murs, qui reculerait jusqu'à disparaître, est écarté quand les
   tranches des murs le couvrent (`covered_by_walls`) ; sinon il est gardé tel quel (scintillement résiduel).
3. **Plaques minces** (< `THIN`, 0,35 stud) : la face cachée de la dalle du dessous restait à quelques centièmes de la
   face du dessus et scintillait (jusqu'à 2 400 studs² par plaque, toits métalliques). Seule la dalle du dessus est
   gardée (`thin_below`) : le dessous prend la couleur du sol.
4. **Faces enfouies** dans un autre solide (solides d'origine qui se recouvrent) : invisibles, mais la tranche de leur
   dalle affleurait dans un sol. Écartées quand le devant de la face est dans un solide (`buried`, ~2 000 dalles).

Les « détails » des façades qui disparaissent avec le scintillement étaient pour l'essentiel ces tranches : les rebords
et moulures restent en relief (collision comprise), mais leur face avant est un mur, de la couleur du mur. Les redonner
à voir est un travail d'habillage (teinte propre aux murs de faible hauteur, par exemple), pas de relevé.

Pièges rencontrés :
- un recul qui laisse un jour, même de 0,05 stud, au dos du mur ouvre une fente sur le vide (vue d'en haut) : la dalle
  reculée passe sous le mur (`EDGE_OVERLAP`) ;
- l'index des murs doit tester un `WedgePart` sur sa moitié de boîte, sinon un bord croit avoir un mur sous lui ;
- prendre l'épaisseur du mur le plus épais le long d'un bord ouvre un trou au-dessus des parties plus minces ;
- `verify_dizzy.py` (grille de 1 stud) ne voit une fente de quelques centièmes que si un rayon tombe dedans : relancer
  après chaque changement de règle de bord et comparer au relevé précédent.

Restes connus : environ 10 000 studs² de paires de couleurs différentes (plaques de toit dont le mur ne longe qu'une
partie du bord : recul annulé pour ne pas ouvrir de trou ; une face enfouie non reconnue en (2257, 42, -393)) ; trous :
6 groupes sur la ligne (42…62, 71, -309), fente déjà présente avant (3 groupes).

Mesurer : `tools/map/zfight_dizzy.py` (faces de même sens dans le même plan à TOL près, qui se recouvrent et sont vues
depuis l'air ; 0,005 : faces confondues, 0,1 : aussi les tranches proches). Diagnostiquer en jeu : `ViewportPointToRay`
+ `Raycast` depuis la vue fautive (MCP Studio, mode Edit) donne la pièce touchée et sa position au centième.

| Essai | Résultat | Statut |
|---|---|---|
| `EPS` 0,03 → 0,15 (retrait adaptatif sur les murs fins) | Rien de visible ; élargit les fentes des angles rentrants | Rejeté |
| `SmoothPlastic` sur murs et plafonds, ombres coupées sur les dalles fines et les plafonds | Rien de visible | Rejeté |
| Ombres globales coupées (test) | Rien : ce n'est pas l'éclairage, malgré le soleil rasant (`ClockTime` 17,9) | Rejeté |
| Faces confondues fusionnées par plan (`plane_groups`) | Rien de visible, mais vraie correction (doublons, 9 → 3 groupes de trous) | Gardé |
| Une couleur pour sols, murs et plafonds (test Studio) | Plus de bandes, mais map vide visuellement | Rejeté (DA) |
| Bords décalés à toutes les arêtes (saillante : recul de 0,18 ; rentrante : avance de 0,08) | Plus de scintillement, mais détails des façades effacés et fentes claires aux angles rentrants | Rejeté |
| Recul ciblé : seul le sol ou plafond recule derrière la dalle du mur, mur sans `EPS` ; ailettes, plaques minces et faces enfouies écartées | Plus de scintillement visible (validé en jeu) ; façades unies | Gardé |

### Rampes de surf : surface continue (#136)

Les deux grandes rampes (T vers (1805, 47, -414), CT vers (2195, 47, -107), 130 × 104 studs, 62°) avaient un rebord sur
leurs bouts latéraux : le joueur qui les longeait s'arrêtait net. Origine, identique sur les deux rampes (relevé, pas
habillage ni retouche) :
- **bandes de rive** d'ar_dizzy : dalles d'acier de 1,5 et 4,6 studs de large à chaque bout, 0,17 et 0,34 stud plus
  hautes que la dalle principale. Un mur d'air (`playerclip` d'origine) couvre toute la rampe au niveau des rives : c'est
  lui la surface de glisse, l'acier du milieu est 0,34 plus bas (rebord visible) ;
- **tranche des murs** : les murs sont posés sur leur face sans retrait (règle anti-scintillement), alors que les dalles
  de pente et les murs d'air sont retirés de `EPS` (0,03) : la tranche des murs des bouts et des marches des rives
  dépasse de 0,03 stud sur 1,5 à 2,6 studs de large. Le mouvement fait des `Blockcast` avec une peau de 0,015 stud :
  0,03 suffit à arrêter le surfeur ;
- **angles aigus** du bas et du haut de la pente : une dalle de plafond (dessous de la rampe) ou de mur (dos de la crête)
  épaissie vers l'intérieur perce la pente sur 1 à 2 studs (+0,5 à +0,8).

Correctif : règle du générateur (`tools/map/RampEdges.luau`, appliquée après les retouches, testée), pas une retouche
par coordonnées. Par rampe : une **peau** d'acier d'un seul tenant (0,6 stud) couvre toute l'emprise au niveau des
rives ; toute autre pièce qui entre dans la peau est rognée à son dos, découpe exacte en coins (section perpendiculaire
à la longueur de la rampe). Le mur d'air d'origine, d'un seul tenant, reste. Une pièce qui monterait à plus de 1,5 stud
au-dessus de la surface (`MAX_RISE`, plus haut rebord rogné sur Dizzy : 0,99) traverse la rampe : la génération
s'arrête au lieu de la rogner. Mesure (`RampCheck`, rayons le long de la normale tous les 0,25 stud en longueur et
0,5 en pente, collision puis rendu, tolérance 0,02 stud ; signale rebords, creux et trous) :

| Rampe | Avant (collision / rendu) | Après |
|---|---|---|
| T | +0,52 et creux de 0,28, sur 1 140 studs² / +0,86 sur 2 120 studs² | 0,000 / 0,000, aucun trou |
| CT | +0,79 et creux de 0,28, sur 1 000 studs² / +1,13 sur 2 030 studs² | 0,000 / 0,000, aucun trou |

En jeu, lancé à 40 studs/s le long de chaque rampe vers chaque bout, en haut et en bas de la pente : vitesse constante
jusqu'au vide (bout ouvert) ou jusqu'au mur de la fosse (bout fermé, x 1870 et 2130 : mur relevé, pas un rebord),
hauteur au-dessus de la pente constante. Aucune pièce décorative n'est posée sur les rampes.

Pièges :
- **le joueur s'enfonce d'environ 0,3 stud** en atterrissant sur une rampe (mouvement, mesuré en jeu sur la rampe CT) :
  une face cachée juste sous la surface l'arrête. Première version rejetée : acier remonté au niveau des rives et seules
  les pièces qui dépassaient rognées ; la surface était plate, mais le joueur lancé en haut de la rampe CT s'arrêtait à
  8 studs du bout sur la tranche d'un mur enfoui (marche d'origine des rives). D'où la peau de 0,6 stud sans aucune
  face en travers dessous. Toute rampe de surf doit en être là ;
- une pièce qui dépasse sans être extrudée dans la longueur de la rampe n'est pas rognée : la mesure arrête alors la
  génération (bilan pièce par pièce). Le mur qui remonte après la crête de la rampe CT entre de quelques centièmes dans
  l'emprise (angle rentrant, parallèle au surf) : les rayons du bord sont tirés à 0,05 stud de l'arête ;
- un relevé neuf (`extract_dizzy.py`, Blender 5.2.3) ne redonne pas le `dizzy_layout.json` versionné (14 606 pièces
  au lieu de 14 019) : ne pas corriger les rampes en relançant le relevé sans comparer toute la map.

### Points d'apparition (#329)

`SpawnPointRules` choisit un point à plus de `SPAWN_SAFE_RADIUS` des ennemis et hors de leur vue ; avec les deux seules
grappes de 12 points (bases T et CT), il retombait vite au hasard. Quatre zones de 3 points ont été ajoutées
(`FFA_SPAWNS` de `build_dizzy.luau`), décrites côté T et recopiées côté CT par le demi-tour de la map :

| Zone | Où | Sol (y) | Regard |
|---|---|---|---|
| `BalconSud` / `BalconNord` | balcons des bouts de la map, entre les climatiseurs (x 1961,5 / 2038,5) | 48,10 | vers la sortie du balcon (−X / +X) |
| `ToitT` / `ToitCT` | toits à y 96 côté T / côté CT (x ~1760 / ~2240, z ~−256 / ~−264) | 96,11 | vers la sortie du toit (+X / −X) |

Attributs : `Team` = `FFA` (ni `SpawnPointRules` ni `SpawnManager` ne le lisent), `Zone` = nom de la zone. Les points
sont posés par le générateur, pas par `SPAWNS` d'`extract_dizzy.py` : un relevé neuf ne redonne pas le plan versionné
(cf. « Rampes de surf »). Regard horizontal vers la sortie : vers le centre de la map, on avait un mur proche devant
soi (décision de l'utilisateur). **Le regard n'est que dans le repère du point** : `SpawnManager.place` pose la racine
par `CFrame.new(position)` et ignore l'orientation des points, T et CT compris (à corriger dans `SpawnManager`, hors
#329). Le générateur refuse d'écrire la map si deux zones se voient (`SpawnSight.check`).

**Capacité (#369, parties de 8) :** 36 points, mais **6 zones seulement** à plus de `SPAWN_SAFE_RADIUS` (100 studs)
les unes des autres (les deux bases, chacune d'un seul tenant à 100 studs, et les quatre zones de 3 points). Mesure en
jeu (distance de l'apparu à l'ennemi vivant le plus proche) : à 6 participants, 42 apparitions en cours de round, aucune
sous 100 studs ; à 8, 54 apparitions, aucune sous 100 studs en cours de round, mais **4 des 8 placements du début de
round à 49 studs** (8 participants placés d'un coup pour 6 zones). Plus de zones éloignées serait la seule correction.

Méthode de placement (à refaire pour une autre map) :
1. Candidats : points des dessus de `Floors` tous les 5 studs, avec le dégagement du corps et un sol sous les épaules,
   à plus de 100 studs des bases et hors de vue de tous leurs points.
2. Amas de candidats contigus au même niveau, matrice de vue entre amas, paires symétriques sans vue entre elles.
3. **Accessibilité aller et retour** depuis les bases : le plan des bots (`NavBuilder`) ne garde que la composante
   fortement connexe du premier point d'apparition ; un point dans un cul-de-sac laisse un bot coincé. Test hors Studio
   par un graphe 2,5D (colonnes de 2 studs, marche à 2,2 studs au plus, descentes, échelles, rayons de passage du corps
   entre colonnes, **aucun saut**). Pièges rencontrés : une version qui acceptait les sauts de 5 studs passait sur un
   mur de 5,7 par une moulure ; sans rayon entre colonnes, un mur fin tombait entre deux colonnes. Les deux faisaient
   sortir d'un bâtiment fermé (pièces à y 69, signalées par l'utilisateur sur la planche). Écartés aussi : les
   corniches extérieures (x 1730 et 2268, y 71, vide aux deux bouts), les toits les plus hauts, la fosse sud, et la paire
   à y 42 au bord de la fosse (les deux côtés se voient à travers). Fosse centrale accessible et cachée, mais c'est là
   qu'on se bat : non retenue.
4. Planche de dessus (Workbench, caméra à 3 000 studs, FOV 12°, quasi orthographique) et vues à hauteur d'œil soumises
   à l'utilisateur avant la génération.

Contrôle : `lune run tools/map/spawn_sight.luau` (`tools/map/SpawnSight.luau`, testé) teste chaque paire de points de
zones différentes (attribut `Zone`, sinon `Team`), yeux à yeux selon `SpawnPointRules.blocksSight` (murs d'air et
grillages transparents), code de sortie 1 si une paire se voit ou si aucune n'est testée. Il est prudent : il ne
compte comme obstacles que les blocs et les coins (pas les cylindres, boules ni maillages), et `SpawnManager.isVisible`
cherche `Clips` à la racine de la map, si bien qu'en jeu les murs d'air de Dizzy (`Geometry.Clips`) arrêtent aussi le
regard (écart à corriger dans `SpawnManager`) ; « 0 visible » ici reste vrai en jeu. État : 36 points, 486 paires,
0 visible. Hauteur :
`SpawnCheck` (CI), pieds à 0,764 stud du sol sur les 36 points.

Mesure en jeu (Studio, 14/11/2026, joueur et 5 bots passifs envers lui, un bot tué toutes les 3,5 s pendant 24
cycles, zone de chaque réapparition relevée côté serveur ; « avant » = mêmes conditions, points FFA retirés le temps de
la mesure) : avant, 44 réapparitions, CT 31, T 13 (2 zones) ; après, 35 réapparitions, BalconNord 9, ToitT 9,
BalconSud 8, CT 7, ToitCT 2, T 0 (5 zones sur 6). Plan des bots : 29 555 cases gardées, aucune arête ratée.

### Corriger un détail de Dizzy

La géométrie est régénérée en entier depuis le relevé : **une retouche faite dans Studio est perdue** (Rojo la supprime
à la connexion, la régénération l'écrase), et `dizzy_layout.json` est réécrit à chaque relevé. Selon le cas :
- **détail à un endroit** (fente, mur d'air gênant, bloc à ajouter ou à déplacer, teinte d'une salle) : une ligne dans
  `tools/map/dizzy_patches.luau`, voir ci-dessous. Ne demande que Lune (pas les sources de Valve) ;
- habillage d'un rôle (sols, murs, rampes, plafonds, décor) : tables `LOOK` et `DECOR` de `build_dizzy.luau` ;
- règle de relevé (échelle, épaisseur, simplification du décor) : constantes de `extract_dizzy.py`, puis relever,
  vérifier, générer (sources de Valve nécessaires, sur le poste qui les a).

**Retouches locales** (`tools/map/dizzy_patches.luau`, appliquées par `tools/map/DizzyPatches.luau`, testé) : une liste
de retouches appliquées dans l'ordre après le plan relevé, qui survivent à la régénération et à un nouveau relevé.
1. Repérer l'endroit dans Studio (Rojo connecté au worktree) : sélectionner la pièce, lire sa `Position`, ou poser le
   personnage dessus en playtest. Coordonnées du monde telles quelles (la map est décalée de 2000 en X).
2. Ajouter la retouche, avec un `why` qui dit pourquoi :
   - `remove` : retire les pièces dont le centre est dans une zone (`zone = { center, size }`), avec `folder` pour viser
     un seul dossier (`Clips` pour un mur d'air, `Floors`, `Walls`, `Ceilings`, `Ramps`, `Decor`) ;
   - `add` : ajoute une `Part` ou une `WedgePart` (`position`, `size`, `rotation` en degrés, `look` = rôle ou
     `decor:<groupe>`, `clip` pour un mur d'air) ;
   - `restyle` : rhabille les pièces d'une zone (`look`) ;
   - `group` (remove, restyle) : ne vise que les blocs de décor d'un groupe source (attribut `Group` : `metal`,
     `stucco`…), pour rhabiller une structure sans les objets posés dessous.
   **Toujours un `folder` quand la zone touche un mur d'air** : `restyle` sans dossier rend visible le `Clip` rhabillé
   (piège rencontré sur les planches de la fosse : 10 murs d'air pris dans la zone). Comparer le nombre de pièces
   affiché par la génération à celui attendu.
3. Plugin Rojo déconnecté, `lune run tools/map/build_dizzy.luau` (affiche le nombre de pièces touchées par chaque
   retouche), puis reconnecter et accepter le patch.
Une zone qui ne contient aucune pièce arrête la génération (coordonnées fausses, ou pièce disparue après un nouveau
relevé : revoir la retouche). Une pièce issue d'une retouche porte l'attribut `Patch` (son `why`), visible dans Studio.
Lecture de la position hors moteur : `CFrame.Position` (dans Lune, `Position` n'existe pas sur une pièce posée par
`CFrame`).

### Habillage détaillé (`tools/map/DizzyDressing.luau`)

Là où le relevé ne donne qu'une boîte ou un trou, l'objet est construit pièce par pièce par `DizzyDressing.build`
(dossier `Dressing` de la map), appelé par `build_dizzy.luau` après les retouches. Chaque objet est décrit une fois côté
T (tables `AIR_HANDLERS`, `GARAGES`, `WINDOWS`, `LAMPS`, coordonnées du plan relevé sans le décalage) et recopié côté CT
par `mirror` : la map est symétrique par un demi-tour autour de (0, -260,1).

- **Groupes de climatisation** (6 : deux par balcon de bord, un par toit haut) : remplacent les caissons relevés en
  boîtes empilées (retirés par `dizzy_patches.luau`). Même emprise (38 × 18) et même hauteur de caisson ; châssis sur
  longerons, portes de visite, grille d'aspiration, deux ventilateurs carénés, coffret électrique, tuyaux frigorifiques.
- **Extracteurs d'air « champignon »** (deux par estrade d'angle, une estrade par camp, au bord de la map) : remplacent
  les boîtes tournées relevées. Fût rond cerclé, bande d'aspiration à lames, chapeau en dôme.
- **Portes de garage** (une par camp) : auvent en tôle à tirants, deux lampes dessous, conduits et câble sur la façade.
- **Murs du milieu** (façades de part et d'autre de la fosse centrale) : les deux baies par mur, relevées comme des
  trous (tableau de 2 studs), sont vitrées (vitre, cadre à meneaux, appui) ; trois lampes murales sous les baies.
- **Bois** (retouches `restyle`, habillages `plywood`, `planks`, `timber` de `LOOK`) : plateau en contreplaqué et
  charpente des rampes sur pilotis, planches posées sur la fosse centrale. Les rampes de surf restent en acier.

- **Échelles** (une par camp, mur du bout des rampes sur pilotis) : relevées en boîtes (crinoline en morceaux de sol et
  de plafond, décollée du mur) et coiffées de murs d'air qui bloquaient la tête ; retirées par `dizzy_patches.luau` et
  reconstruites (`LADDERS` : rails, barreaux, pattes, crosses par-dessus l'acrotère, arceaux scellés au mur). Grimpables
  par un volume invisible de `Maps.Map.Ladders` (cf. « Ce que le code attend de la map »).
- **Objets rhabillés sur place** (`REDRESS`) : une boîte du relevé (repérée par zone, groupe source et volume) devient
  invisible mais garde sa collision, et reçoit un habillage sans collision : sacs de sable en rangs croisés (`stucco`),
  caisses en bois, parpaings, piles de plaques de plâtre, cales. Sert aux deux chantiers des étages et aux sacs sous la
  rampe CT. Une zone vide arrête la génération, comme une retouche.

- **Grue** (#166, unique, au bord nord) : socle en barricade de contreplaqué (`CRANE` : quatre faces de 4 × 3 panneaux,
  joints sombres, vis le long des chants, cornières et lisses en bois) ; mât en treillis jaune (membrures, entretoises,
  diagonales en zigzag), plateforme, flèche jusqu'au chariot relevé, contre-flèche lestée, cabine, pylône et tirants,
  câbles de levage jusqu'à la charge relevée. Le bloc du mât reste (invisible) pour la collision.
- **Bardage** (`CLADDING`) : pans de tôle ondulée (nervures tous les ~1,6 stud, bande de couleur, couvertine,
  cornières) sur tout le bloc garage + bâtiment du milieu : façade du garage éclairé, volume de l'échelle, mur de la
  zone de stockage, et depuis #189 la façade du milieu sur la fosse et le pan sud derrière le stockage. Un pan est un
  rectangle sur le nu du mur ; `holes` y laisse des ouvertures (baies de `WINDOWS` avec leur appui, bordées d'un cadre ;
  encoche sous la bande d'acier relevée en haut de la façade du milieu), découpées par `DizzyDressing.minus` en
  rectangles disjoints (jamais deux plaques l'une sur l'autre). Teinte (`CLAD_STYLE`, #189) : `white`, tôle blanc cassé
  à bande bleu clair de 3 à 9 studs au-dessus du bas du pan, comme les murs peints (retenu sur planche) ; `grey`, tôle
  grise à bande basse ocre de la hauteur `band` du pan (lot #166). Les lampes de la façade du milieu sont avancées sur
  les nervures.
- **Façades peintes** (#189) : tout l'enduit des murs relevés est blanc cassé (`PLASTER` de `build_dizzy.luau`,
  murets, acrotères et fût de la tour compris). Bande bleu clair (`BANDS`, `FACADE_BLUE`) sur les bâtiments non bardés
  (toit haut, cabane du bord sud, abri à porte unique), 3 à 9 studs au-dessus de leur sol : les dalles de mur relevées
  dont le centre est dans l'emprise sont **découpées** à la hauteur de la bande (`paintBands`), aucune plaque posée
  devant (pas de faces confondues, collision identique). Les coins (`WedgePart`) ne sont pas découpés : petites
  coupures possibles dans la bande là où le mur est fait de triangles (abri à porte surtout). Une emprise qui ne coupe
  aucun mur arrête la génération.
- **Porte** (`DOORS`) : double porte (bâti, vantaux à oculus, poignées, plaques de propreté, seuil, plaque jaune,
  lampe) sur l'aplat sombre relevé près de la rampe sur pilotis. Côté T, le relevé n'a que le vantail (pas d'aplat) :
  zone élargie en conséquence. Depuis #189, même porte sur l'aplat de la façade est du toit haut (1885, 115, -323),
  côté T seulement (`unique`) : aplat, vantail et seuil relevés cachés par `REDRESS`. Repère 0,28 devant le nu du mur
  (et non sur la face de l'aplat, 0,49 devant ici), pour que la plaque et la lampe touchent le mur.
- **Groupes du toit du garage** (`ROOF_UNITS`) : caisson blanc, ventilateur sur le dessus, capot à lames qui dépasse
  au-dessus de la façade, sur le socle relevé (gardé).
- **Zone de stockage** (chantiers des étages, contre le mur en tôle) : deux bobines de câble empilées à la place de la
  bobine relevée (environ 740 faces par côté, rendues invisibles), palette debout et palette au sol chargée de seaux
  (`BUCKETS`), sacs de ciment sur palette à la place des sacs de sable (`cement`). Piège : la bobine relevée a des faces
  jusqu'à 10 studs de son axe, dont des pentes rangées dans `Ramps` ; une zone carrée de 11 studs en laissait la moitié
  (restes beiges vus en jeu). Zone ronde (`zone.radius`) et `maxVolume` pour épargner le mur et les parpaings. Côté CT,
  elle n'est pas le symétrique exact du côté T (2 studs d'écart) : `REELS` donne une bobine par côté, pas `mirror`.

- **Fosse centrale** (#187, unique, sous la pergola) : fûts rouges cerclés à la place des cubes relevés (`barrel`, groupe
  `rock` de plus de 300 studs³, plus le fût isolé `metal_barrel`), parpaings creux (`hollowblock` : alvéoles ouvertes
  dans l'axe de la dimension moyenne, le bloc relevé peut être couché ou debout), piles de contreplaqué cerclées de
  feuillards (`plystack` ; une planche debout du relevé devient la tranche d'une pile), palettes et chevrons en bois.
  Six baladeuses sous cage (`PIT_LAMPS`, fil en guirlande sous les deux poutres longitudinales, SpotLight sans ombre).
- **Charge de la grue** (#187) : fagot de poutrelles en H sur deux rangs, cales en bois, deux élingues ceinturées et
  quatre brins jusqu'à la moufle (`CRANE.bundle` = boîte relevée, gardée invisible pour la collision). La moufle a été
  remontée (`CRANE.load` 98,55 → 125) pour que les brins tombent à ~45°.
- **Clôtures grillagées** (#187, groupes `passbullets_chainlink` et `chainlink`) : poteaux et lisses en tube
  galvanisé, grillage en losanges rendu par une `Texture` sur les deux faces d'un panneau invisible (`Transparency` 1 :
  la texture reste affichée). La boîte relevée garde sa collision. Image : `tools/map/chainlink.py` →
  `tools/map/chainlink.png`, publiée en Decal, id de l'image dans `DizzyDressing.CHAINLINK`. La planche Blender ne
  montre pas le grillage (pièce invisible) : le juger dans Studio.

Rhabillages sans habillage (`kind = "hide"` de `REDRESS`) : la boîte devient invisible et garde sa collision, l'objet
est construit à part (grue, porte, groupes du toit, bobines). `folders` vise d'autres dossiers que `Decor` (la bobine
relevée est faite de murs, sols et plafonds) ; sans `group`, toutes les pièces visibles dont le centre est dans la zone
sont prises : garder la zone serrée (le mur voisin y entrerait). Contrôle : la colonne `collide` de `audit_map` ne doit
pas bouger, sauf dans `Geometry/Walls` du fait des bandes (chaque dalle découpée compte trois pièces, même union).

Ombres : un objet plaqué contre un mur (bardage, barricade, porte) a l'ombre coupée (`flat`), elle se confond avec
celle du mur ; idem pour les barres fines du treillis. Sans ça, le lot #166 ajoutait 17 % de pièces qui projettent une
ombre (+3 % avec). Lot #189 (`audit_map`, avant/après) : 18 614 → 19 927 pièces (+7 %, surtout les nervures du bardage
blanc, coupées en trois par la bande), 2 074 → 2 135 pièces qui projettent une ombre (+3 %, murs découpés), une
lumière de plus (porte du toit haut).

Repérer les façades à habiller : les vues à hauteur d'œil de la planche (spawn, fosse, toits) disent mieux quels murs
se voient en jeu qu'un relevé des dalles par le calcul (murs fins en double face, flancs de la tour qui descendent
jusqu'au pied du toit) ; puis lire les cotes exactes des dalles de `Walls` (nu = centre ± demi-épaisseur) dans le
`dump_parts`.

#### Planche Blender d'un habillage

Avant d'intégrer un habillage dans Roblox, le faire valider sur une planche rendue depuis les points de vue des
captures de l'utilisateur, avec exactement les pièces du générateur :
1. `lune run tools/map/build_dizzy.luau` (plugin Rojo déconnecté de ce serveur), puis
   `lune run tools/map/dump_parts.luau -- <sortie.json> [x y z rayon]` (pièces visibles du `.rbxm` et leurs SpotLight ; blocs, coins, cylindres et boules seulement, les autres formes sont
   signalées et sautées au rendu).
2. Écrire les vues (`[{ "name", "position", "target", "fov"?, "res"?, "percent"? }]`, coordonnées du monde, FOV
   vertical 90 par défaut comme le jeu), puis
   `blender -b --factory-startup --python tools/map/render_dizzy.py -- <pièces.json> <vues.json> <dossier>`.
   Par défaut Workbench : couleurs des pièces, ombres dans la direction du soleil du jeu, ~1 s par vue. EEVEE
   (`DIZZY_EEVEE=1`, éclairage du crépuscule) prend 5 minutes par vue sur la carte graphique intégrée du poste (plus de
   30 min pour une planche de 7 vues, jugé trop long) : ne s'en servir que pour une image finale isolée. Les tuiles de
   la map à plus de `radius` studs de la caméra (300 par défaut) ne sont pas rendues. Pièce fermée (salle du shop,
   `docs/ui.md`) : `DIZZY_AMBIENT=0.12` baisse l'ambiance du crépuscule, qui sinon baigne tout ; `DIZZY_SPOT_GAIN`
   multiplie la puissance des SpotLight.
3. Retrouver un point de vue d'une capture : la hauteur d'œil est à ~5 studs au-dessus du sol, le FOV vertical est 90 ;
   comparer la vue rapide à la capture et ajuster.
La planche n'a ni les textures des matières Roblox ni l'Atmosphere : elle juge la composition, pas le rendu final.

Repères : `DizzyDressing.aim(pos, look)`, jamais `CFrame.lookAt`. Sous Lune, `lookAt` a renvoyé un repère retourné
pour une visée vers +Z (auvent du garage enfoncé dans le mur, alors que les fenêtres visées vers ±X étaient justes) et
un repère invalide pour un tube vertical (pièce rejetée à y = -1 000 000). Contrôle : aucune pièce de `Dressing` hors
de la map, aucune derrière le nu du mur qu'elle habille.

Collision : seuls les volumes porteurs (caisson, châssis et viroles des groupes, fût et chapeau des extracteurs) la gardent ; tout le reste est sans
collision ni requête. Lumières : `SpotLight` sans ombre (19 au total).

Aperçu dans Studio sans reconnecter Rojo : le MCP refuse `HttpService` vers `localhost` (liste blanche de l'assistant),
donc pas de `loadstring` d'un fichier servi en local depuis `execute_luau` ; il faut envoyer le code lui-même. Les
captures (`screen_capture`) sont blanches tant que la fenêtre Studio n'est pas au premier plan.

## Radoub (#593, habillage #596)

Map inventée (pas une reprise) : chantier naval sur une presqu'île au crépuscule, jouée en rotation avec Dizzy (#594).
Un navire en construction est posé en trois tronçons au fond d'une forme de radoub ; les deux flancs de la forme sont
les rampes de surf, face à face, et la coque passe entre elles. Choisie sur maquettes (`docs/maps/plans-radoub.html`, three.js, à l'échelle) parmi trois plans.

- **Générateur** : `lune run tools/map/build_radoub.luau` (plugin Rojo déconnecté de ce serveur) écrit
  `assets/rbx/Maps/Radoub.rbxm`, environ 6 700 pièces (400 de maquette, le reste d'habillage). Plan écrit en dur (pas de relevé). Outils communs avec Dizzy
  (soleil, ombres, points d'apparition) : `tools/map/MapBuild.luau`.
- **Échelle ×1,4** (`SCALE`, retour du 20/11/2026 : trop encombrée pour prendre de la vitesse en bhop) : le plan et
  l'habillage sont écrits à l'échelle 1, puis `scaleMap` agrandit toute la map (positions, tailles, portée des lampes,
  plafonnée à 60) autour du centre posé, y = 0 compris : les pentes de surf gardent leur angle, la map fait environ
  870 × 700 studs, quais à y 84, flancs de 84 de haut. Gardés en vraie grandeur : points d'apparition (face basse remise
  à `SPAWN_SKIN` du sol agrandi), haut des volumes de mort à 4 studs au-dessus de l'eau (`KILL_ABOVE_SEA / SCALE` dans
  le plan), `KillHeight` (−56), garde-corps du portique à 3,5 (`GANTRY.railH`). Toutes les cotes ci-dessous sont celles
  du plan, avant l'échelle.
- **Repère** : le plan est écrit X ouest → est, Z nord → sud, quais à y 60, fond à y 0, mer à y 42 ; il est posé en jeu
  **tourné d'un demi-tour** autour de (236, 0, 220) puis décalé de (−2000, 0, 0) (`PLACE`). Point du plan (x, y, z) →
  monde (−1528 − x, y, 440 − z). Raison : le soleil du jeu est à 1,4° au-dessus de l'horizon, à l'ouest-nord-ouest ;
  le hangar de 90 studs qui ferme le côté terre, posé à l'ouest, mettait toute la map à l'ombre (26 pièces gardaient une
  ombre sur 400). Tourné, le soleil se couche sur la mer au bout de la forme. **Règle pour toute map : rien de haut entre
  le soleil (ouest-nord-ouest) et la zone de jeu.**
- **Cotes (repère du plan)** : forme X 60..460, Z 150..310 ; flancs à 55°, 60 de haut, 42 en plan (nord X 74..460, sud
  X 60..460) ; rampe d'accès à pied (32°) le long de la tête de forme, X 60..74, du quai nord au fond ; bateau-porte X
  460..472 (passage à hauteur de quai) ; navire X 95..442 (tronçons 95..200, 215..315, 330..410, étrave), pont à
  y 44,5 ; portique roulant, poutre praticable à y 112 (échelle dans chaque pied) ; ateliers (Z 25..110) et magasins
  (Z 350..435) creux, salle des pompes, local du bateau-porte.
- **Mer = mort** : volumes invisibles `KillVolumes` (cf. « Ce que le code attend de la map »), haut à 4 studs au-dessus
  de l'eau (la position testée est la racine, 4,77 au-dessus des pieds : on meurt les pieds dans l'eau). Vérifié en
  Studio : mer → mort ; quai, pont, fond de la forme (sous le niveau de la mer), saut au-dessus de l'eau → rien.
  `KillHeight` −40 en secours.
- **Points d'apparition** : 6 zones de 3 points à l'intérieur des bâtiments, `Team` = `FFA`, `Zone` = nom du bâtiment.
  135 paires, 0 vue (`SpawnSight`) ; pieds à 0,76 stud du sol (`SpawnCheck`).
- **Rampes** : `RampEdges` + `RampCheck` comme Dizzy, 0,000 d'écart sur les deux flancs (collision et rendu).
- **Bots** : plan de navigation de 44 793 cases (28 481 gardées, 1 558 à éviter sous la coque), 1 038 points (aucun
  dans les fentes, `NoWaypoint`), 5 échelles, 10 à 20 s au démarrage selon la charge de Studio (07/12/2026, #595).
  Trajets de surf (entrées de côté, les bouts fermés et la longueur des flancs empêchant l'entrée habituelle) : par
  tronçon de flanc et par sens, une **vague** (plongée puis remontée sur le quai, la plus prise) et une descente jusqu'au
  fond (chère, pour descendre exprès) ; cf. `docs/bots.md`, « Entrées de côté » et « Vagues ».
- **Sortir de la forme (#595)** : rampe à pied de la tête, échelle du bateau-porte (Z plan 248, `GATE_LADDER_Z` : en
  Z 230 son haut débouchait sous la passerelle vers l'étrave, on y restait coincé), et une échelle au milieu de chaque
  flanc (X plan 280, `FLANK_LADDER_X`) au fond d'une fente verticale de 6 studs du plan sur toute la hauteur : chaque
  flanc est coupé en deux rampes (`RampCheck` 0,000 sur les quatre). Choix de l'utilisateur (07/12/2026) contre une
  variante sans coupure (fosse au pied du flanc, tunnel sous la pente, puits et trappe sur le quai) : surf intact mais
  sortie invisible depuis le fond.
- **Sous la coque** : volumes `NavAvoid` (un par tronçon et l'étrave, de y −1 au bas de la coque) : les bots n'y vont
  pas et ne la traversent pas, rien ne change pour les joueurs (cf. `docs/bots.md`).

Pièges rencontrés :
- **Passerelles au-dessus d'un flanc** (maquette : quai → pont en travers du surf) : près de la crête, la passerelle
  est à moins d'une hauteur de corps de la pente (le surfeur s'y cogne) et dans le volume que `RampCheck` mesure (8 studs
  au-dessus du plan), qui la compterait comme un rebord. Passerelles posées aux deux bouts de la forme (tête → poupe,
  bateau-porte → étrave), hors des flancs.
- **Vues par les portes** : 7 paires de points d'apparition se voyaient d'un bâtiment à l'autre à travers les grandes
  portes, par-dessus la forme et le pont. Chaque porte a un écran intérieur (`SCREEN_GAP` derrière, `SCREEN_OVERLAP` de
  chaque côté) qu'on contourne.
- **Pièces de plus de 2048 studs** (#685) : Roblox borne chaque côté d'une pièce à 2048 et la rogne autour de son
  centre au chargement (le `.rbxm` garde la taille d'origine, `dump_parts` ne le voit pas). Agrandies, les nappes de mer
  (jusqu'à 5 600 × 2 702), leurs volumes de mort et la rive d'en face perdaient leurs bords : plus d'eau au ras de la
  presqu'île. `splitOversized` découpe en dalles toute pièce trop grande après `scaleMap`. Dizzy : #686. Même piège pour
  toute pièce construite par le jeu : la piste de 1200 du tutoriel (#702) perdait son sol au départ ; `TutorialLayout`
  la découpe en tronçons de 1000 (test : aucune pièce au-delà de 2048).
- **Coin couché** (étrave en plan) : le côté haut d'un `WedgePart` est son +Z local ; pour un triangle horizontal
  extrudé verticalement, local X vertical = Y × Z (`bowHalf`), vérifié sur la planche Blender.
- **Planche Blender** : `MAP=assets/rbx/Maps/Radoub.rbxm lune run tools/map/dump_parts.luau -- <sortie.json>`, puis
  `render_dizzy.py` comme pour Dizzy (coordonnées du monde, cf. la conversion ci-dessus).

À trancher ou tester avec l'utilisateur : sortie d'un flanc par un saut sur le pont (même hauteur, 35 à 45 studs de
côté, non mesuré), bouts fermés des flancs, temps de parcours d'un flanc (2,9 s à 140 studs/s, calculé, non mesuré).
### Habillage de Radoub (#596, `tools/map/RadoubDressing.luau`)

Direction : chantier naval **récent et propre** (références : formes Damen à Rotterdam, halls Meyer Werft, Chantiers de
l'Atlantique ; salle des pompes de la forme Thompson à Belfast pour l'unique bâtiment ancien). Teintes unies, pas de
matière rouillée ni de matière Brick (rejetée le 20/11/2026). Palette : blanc cassé, bleu chantier (38, 86, 146), jaune
sécurité, acier sombre ; coque bleu marine / liston noir / carène rouge.

`build_radoub.luau` pose la maquette (collisions) et note les objets à habiller (`HALLS` avec leur `style`, `SECTIONS`,
`HATCHES`, `GANTRY`, `CONTAINERS`, `PLATES`) ; `RadoubDressing.build` pose le dossier `Dressing` par-dessus :
- **Façades** par style : `atelier` (bardage à joints horizontaux, poteaux tous les ~11, ruban de fenêtres sur les longs
  pans, filet et bandeau bleus, numéro peint 01/02), `magasin` (béton préfabriqué à joints, fenêtres de bureaux une travée
  sur deux, panneau bleu au numéro 03/04), `pompes` (brique, socle et corniche de pierre, pilastres, fenêtres cintrées et
  oculus, cheminée), `local` (bardage, ruban vitré). Une façade = repère (X le long du mur vu du dehors, Z sortant) +
  liste de trous ; bandes et éléments verticaux sont découpés autour des trous (`hstrip`, `vstrip`). Revers des fenêtres
  et plinthe sur la face intérieure (w négatif = dans l'épaisseur du mur).
- **Hangar** (face est, 500 × 90) : bardage nervuré, bandeau bleu au numéro 05, grande porte bleue à quatre vantaux.
- **Navire** : soudures, liston blanc, numéros de tronçons, échelles de tirant d'eau, coupes des tronçons en primaire
  (ponts et couples), château vitré, cheminée bleue, mât, canots orange, bittes, guindeau, hélice et safran, deux
  échafaudages entre les tronçons.
- **Portique** : pieds en deux poteaux sur bogie (porteurs), deux poutres-caissons et passerelle en caillebotis (dessus
  inchangé à y 112), contreventements, roues, panneau « 300 », damiers, cabine suspendue, palan au-dessus du pont.
- **Quais** : couronnement et liseré jaune le long de la forme et des bords de mer, joints de dalles, rails sur longrine,
  défenses côté mer, bittes, quatre mâts d'éclairage, conteneurs détaillés, lits de tôles, bobines, cabane de chantier,
  palettes, profilés, bouteilles de gaz ; intérieurs (pont roulant, fermes, lampes, rayonnages, motopompes).
- **Fond de décor** (sans collision ni ombre) : rive d'en face (portiques à conteneurs, piles, entrepôts éclairés,
  cheminée rayée, cuves), digue et phare au nord.

Collision ajoutée par l'habillage (volumes porteurs seulement) : acrotères et groupes de toiture, bittes, mâts, cabane,
palettes, bobines, profilés, rayonnages, motopompes, tins de bouchain sous la coque, hélice et safran, bittes et manches
à air du pont, **garde-corps de la passerelle du portique** (main courante à 3,5 : on tire par-dessus ; coupé au débouché
des échelles, sinon on reste coincé dessous). Garde-corps des passerelles d'accès au navire : plan de collision
invisible inchangé, barres en décor.

Voies de course (retour du 20/11/2026) : le petit décor au sol est collé aux bâtiments ou aux angles (mâts d'éclairage
aux quatre coins, piles de tôles entre les bâtiments, cabane contre le hangar, salle des pompes reculée à X −20..35
du plan, `PUMP_X0`, soit 25 studs du plan jusqu'à la tête de forme au lieu de 5), une bitte tous les 80 studs du plan le
long de la forme : de longues lignes droites restent libres sur les quais.

Coût du rendu (`audit_map`) : ombres coupées en plus de `cullShadows` sur toute pièce linéaire ou petite (deuxième
dimension < 3 studs ou plus grande < 5, après l'échelle) : rails, poteaux, garde-corps, acrotères, bittes traînaient de
longues ombres fines au soleil rasant. Mer opaque (quatre nappes translucides de plusieurs millions de studs² avant).
Une SpotLight sur deux seulement dans les ateliers, une sur trois dans les magasins, une seule par grande porte (l'autre
lampe n'a que son verre lumineux).

| | maquette #593 | habillage (1re version) | habillage ×1,4 optimisé |
|---|---|---|---|
| pièces | 406 | 6 781 | 6 728 |
| pièces qui projettent une ombre | 92 | 262 | 92 |
| SpotLight (sans ombre) | 0 | 44 | 33 |
| pièces translucides | 4 | 4 | 0 |

`RampCheck` 0,000 sur les deux flancs ; 0 vue entre zones d'apparition ; pieds à 0,764-0,765 stud du sol. FPS en jeu :
non mesuré.

Pièges :
- **Couches au sol** (liserés, joints, longrines posés sur le quai) : hauteurs toutes différentes (joints 0,04,
  couronnement 0,07, liseré 0,10, longrine 0,12), sinon deux plaques de couleurs différentes se croisent au même niveau
  et scintillent.
- **Fenêtre cintrée** : disque de verre derrière la vitre rectangulaire (0,10 contre 0,15) ; à la même profondeur, la
  moitié basse du disque scintille contre la vitre.
- **Décor près des flancs** : rien en saillie sur le bateau-porte au-dessus des pentes de surf (raidisseurs limités à la
  partie entre les pieds des flancs, z 196-264), sinon `RampCheck` le compterait comme un rebord.
- **Planche** : `python -I tools/map/radoub_views.py <vues.json> [noms]` écrit les vues de jeu (quai, fond, poupe, étrave, portique, intérieurs…) dans le repère du plan, converties dans le monde, pour `render_dizzy.py`.

## Ski2 (#649, maquette grise)

Objectif (choix de l'utilisateur du 03/12/2026) : **recopier une arène de surf combat classique**, map
communautaire du moteur Source, comme Dizzy l'est de ar_dizzy : géométrie de l'original, adaptée à nos règles, habillage à nous. État : la
géométrie de référence est relevée et vérifiée (modèle three.js ci-dessous) ; la map Roblox en est générée (maquette
grise, « Construction dans Roblox », finitions #657 : rampes reconstruites en peau de l'union, éléments hors parcours
retirés, boosts visibles, échelles dessinées, map décalée), l'habillage reste à faire. La
première version (PR #652, avant ce relevé) a été retirée : voir « Piste rejetée ».

### Modèle de référence

- **`docs/maps/ski2.html`** : modèle three.js autonome (ouvrir dans un navigateur). Un solide par brush de l'original,
  calques (solides, petits solides < 3 studs, échelles, rampes tournantes, entités, eau, boosts, téléporteurs, salles
  hors arène, boîte de ciel, apparitions), vues (3D, dessus, sud, est, œil d'une apparition), couleur par type de
  face (surf en bleu) ou par hauteur, **clic sur un solide** : identifiant, rôle, taille, pente, matières.
- **`tools/map/ski2_brushes.json`** : le relevé, source unique de la reconstruction. Studs, repère Roblox, Y = 0 au fond
  de la boîte de ciel, X et Z centrés sur elle. Par brush : `id`, `role` (`solid`, `ladder`, `rotating`, `entity`,
  `illusionary`, `water`, `trigger`, `sky`), `where` (`arena` ou `outside`), `verts`, `faces` (indices dans l'ordre,
  normale sortante `n`, matière `m`), `surf` (indices des faces surfables), `surfSlope`. Plus `entities`
  (apparitions, téléporteurs et leurs arrivées, `trigger_push`, `func_rotating`…, avec boîtes `min`/`max`) et `box`.

Chaîne (sources hors dépôt dans `worktrees/.archive/`, propriété de leurs auteurs, dépôt public) : le `.bsp` Source
v21 de la map ; une version antérieure (`.bsp` v20) sert de contrôle.

1. `python -I tools/map/ski2_brushes.py <map.bsp> tools/map/ski2_brushes.json`
   (~1 s) : lit les lumps `brushes`/`brushsides`/`planes` (un solide = intersection des demi-espaces de ses côtés,
   côtés de biseau écartés), rattache chaque brush à son entité par l'arbre BSP du modèle, lit les matières
   (texinfo → texdata → table des noms) et les entités.
2. `python -I tools/map/ski2_view.py tools/map/ski2_brushes.json docs/maps/ski2.html` : régénère la page depuis
   `tools/map/ski2_view.template.html` (données incluses ; `--embed` : variante de hauteur fixe pour un cadre).
3. Contrôle visuel : `blender -b --factory-startup --python tools/map/ski2_render.py -- tools/map/ski2_brushes.json
   tools/map/ski2_views.json <dossier>` (Workbench, secondes). `css_tour` reprend la pose `cl_showpos` d'une capture
   publiée de la version de contrôle (`pos -3021.26 1707.83 -1243.91`, `ang 5.07 -62.31`, 90° horizontal en 4:3 = 73,74° vertical) ;
   `vol_csgo` cadre comme la vue aérienne de la page de téléchargement ; `dessus` est orthographique.

Vérifié le 03/12/2026 : le relevé de la **version de contrôle** rendu sous la pose de sa capture la reproduit au pixel près
(tour, porte, pilier, rails en T, prisme montant, courbe, sol à rebord) : la lecture des brushes et le repère sont
justes. La version relevée (v21) rendue sous le même angle diffère là où le porteur a modifié la map (courbe du haut cassée en
deux, un bloc de plus en haut à droite), et sa vue aérienne correspond à celle de la page de téléchargement (salle
d'apparition et petite salle devant, haute tour et sa rampe, grand C, tour centrale, longs rails, dalles flottantes).
Les deux versions partagent le même repère à une dizaine d'unités près.

### Cotes (version v21, 0,12 stud par unité Source)

- **Échelle uniforme** 0,12 stud par unité Source (échelle du relevé #646) : les pentes de l'original sont gardées.
  Boîte de ciel (intérieur) : **996 × 916 studs, 546 de haut**.
- **Solides de l'arène** : 1 575 brushes, dont 527 portent une face de surf (pente arrondie à 5° : 50° pour 180 d'entre eux,
  55 à 85° pour les autres ; 23 sont à 85°, au-delà des 84° surfables du jeu) et 231 font moins de 3 studs dans toutes leurs dimensions (lettres « T1 T2 J CT » de la
  salle d'apparition, bandes du drapeau de la tour, rebords : du décor, pas des parasites). Plus bas solide à Y −5.
- **Formes** (solides, échelles, rampes tournantes, entités de l'arène) : 990 **boîtes** (une `Part` chacune, toute
  orientation) ; 27 prismes à section en triangle rectangle (une `WedgePart`) ; 24 prismes à section triangle
  quelconque (deux `WedgePart`, coupe par la hauteur) ; 325 prismes droits à section polygonale (4 à 12 côtés : la
  section se découpe en triangles, chaque triangle en une ou deux `WedgePart`, exact) ; **278 « autres »** (troncs,
  segments biseautés) dont **250 portent une face de surf** : ce sont les segments des rails courbes (U, quarts de
  cercle, grand C). Aucun ne se traduit en une seule pièce Roblox.
- **Apparitions** : 64 (32 T, 32 CT) à Y 230,5, dans la salle d'apparition (cellules « T1 T2 J CT »).
- **Échelles** : 7 brushes `ladder` (dont la haute échelle de la tour de l'ascenseur).
- **Boosts** (`trigger_push`, 10, tous dans l'arène ; vitesse Source × 0,12) : 1 **ascenseur** vertical (pushdir
  `-90 0 0`, 120 studs/s, colonne de 383 studs dans la haute tour, centre (439, 236, -30)) ; 9 pushes horizontaux de
  96 à 240 studs/s (`pushdir` « tangage lacet roulis » Source : direction Source (cos lacet cos tangage, sin lacet cos
  tangage, −sin tangage), puis repère Roblox (x, z, −y)). Le port CS2 de la map les avait perdus.
- **Rampes tournantes** (`func_rotating`) : 12 dans l'arène (6 à 360 °/s, 6 à 540 °/s), 4 dans la prison.
- **Téléporteurs** : 36 (33 dans l'arène), dont le fond de la boîte (Y 0) qui envoie en prison, et 32 arrivées.
- **Hors de la boîte de ciel** : prison et salles secrètes (60 brushes).

### Construction dans Roblox (#649, finitions #657)

Générateur : `lune run tools/map/build_ski2.luau` (sans Studio, plugin Rojo déconnecté de ce serveur, ~10 s) lit
`tools/map/ski2_brushes.json` et écrit `assets/rbx/Maps/Ski2.rbxm` : 834 brushes gardés → ~16 700 pièces (#672), posées
**décalées de (0, 0, 3 600)** (attribut `SourceOffset` de la map ; Radoub et sa mer s'étendent jusqu'en Z 2 768, Dizzy
jusqu'en Z 1 240 : posée à l'origine (#649), Ski2 recouvrait la mer de Radoub en mode Edit et la dalle de sable du
Terrain en jeu, cf. « Pièges »). Coordonnées du relevé = coordonnées de la map moins `SourceOffset`.
Maquette grise : **les rails d'une teinte** (toutes les faces d'un brush de surf, plus les tronçons sans face de surf
pris entre deux pièces de rail : segments presque verticaux d'une boucle), **la structure d'une autre** (béton gris),
les boosts par leur visuel (`BoostFx`). Les pièces de surf portent l'attribut `Form` (`box`, `prism`, `skin`) lu par la
sonde.

**Brushes gardés** (`Ski2Brushes.kept`, liste et raisons affichées à chaque génération) : solides de l'arène, moins
- les finitions : moins de 3 studs dans toutes leurs dimensions (231), ou moins de 0,3 stud d'épaisseur et de 3 de large
  (500 : **barreaux et montants des échelles d'origine, en solides**, traits des lettres « BONUS », « T1 T2 »…) ;
  les plaques minces (parapets de la salle d'apparition, toits) restent ;
- les éléments sans rôle chez nous : plateforme flottante du téléporteur secret (263-268, mur est, Y 262), rampe isolée
  de l'angle nord-ouest (567-569), plaquettes de part et d'autre de la fin de la première rampe (968, 969), bloc posé
  en travers de la crête au départ de la première rampe (269, dépassait de 7,5 studs : le « mur qui dépasse »),
  inscription « locked » de la prison, boutons, croix de la machine à soins ;
- les murs, la porte, les rebords et la corniche de la prison (275, 276, 277, 1721, 451, 965-967) : remplacés par des
  barreaux (#743, « Prison » ci-dessous) ;
- le faux mur du passage de la tour du milieu (`func_brush` 1757) et les quatre bandes `func_illusionary` des faces de
  la tour (devant les échelles) : plus de dossier `Fake`.
La prison (boîte au-dessus de la salle d'apparition) garde son sol d'origine ; ses murs sont des barreaux (#743).

**Conversion :**
- **Boîte** → une `Part` ; **prisme droit exact** → section découpée en éventail, chaque triangle en un ou deux
  `WedgePart` (`Ridge.triangleWedges`). Exact veut dire : chaque sommet du chapeau, extrudé le long de sa normale,
  retombe à moins de 0,01 stud d'un sommet de la face opposée (`PRISM_TOL`). La seule tolérance d'angle (`PERP`, 0,1°)
  décalait l'autre bout des longs prismes de quelques centièmes (marches de 0,047 sur le rail du push sud-ouest).
- **Autre solide** (troncs et segments biseautés des rails courbes, prismes non exacts, et tout prisme qui s'enfonce de
  plus de 0,05 stud dans l'un d'eux) → **peau de l'union** (`tools/map/BrushSkin.luau`, testé) : chaque face n'est posée
  que là où elle est à l'air, c'est-à-dire moins la partie qui est dans un autre solide gardé (découpe exacte en
  polygones convexes ; deux faces confondues de même sens : celle du plus petit identifiant reste ; de sens opposé :
  aucune). Facettes de 0,6 stud vers l'intérieur pour le surf et les dessus marchables, de 0,1 pour les murs et les
  dessous (une facette épaisse de mur passerait sous la face de surf voisine). Le long d'une arête vive de l'union
  (crête), une facette épaisse dépasserait en biseau au-dessus de la face voisine : le bord devient une bande de 0,01
  stud, en retrait de l'arête, et le cran est comblé par un coin posé le long de l'arête (#672, « Lamelles des arêtes
  vives » ci-dessous). Options de mise au point : `--debug` (attributs `Brush` et `Face` sur chaque pièce, lus par
  `ski2_walkable`), `--out <fichier>` (map de contrôle, jamais commitée).
- **Pourquoi l'union** (piste « coque par brush » de #649 rejetée) : les rails sont faits de brushes qui se chevauchent
  (la première rampe : six tronçons de pentes différentes qui se recouvrent sur ~10 studs) ou se touchent. Posé brush
  par brush, chaque coque gardait ses faces de bout et ses facettes recouvertes par le voisin, juste sous la surface ou
  dépassant au-dessus : 40 706 rayons sur un rebord et 45 878 sur une pièce enfouie (contrôle ci-dessous, avant).
- Écartés : boîte de ciel, déclencheurs, eau, salles hors arène, et les 12 brushes « tournants » de l'arène (pivots
  invisibles de 1,4 stud au-dessus des pads, pas des rampes).
- **Échelles** : volume `Ladders` devant le mur (côté libre trouvé en testant les solides, `LookVector` = normale
  sortante), et une échelle dessinée dans `LadderDecor` (deux montants, barreaux tous les 1,2 stud, sans collision ni
  requête, comme celles de Radoub). `Geometry.Clips` vide (lu par le code, aucun mur d'air dans l'original).

**Adapté aux règles du jeu :**
- **Fond** : `KillHeight` 16 (racine), soit les pieds dans les anciens téléporteurs vers la prison (Y 0 à 12,7) ; plus
  bas sol marchable : 18,6 (puits nord, ses quatre échelles remontent à 236). **Sous `KillHeight`, on va en prison au
  lieu de mourir** (#743, comme les téléporteurs du fond de l'original) : section « Prison » ci-dessous.
- **Pushes horizontaux (8, hors tour)** → `Portal` à `BOOST_SPEED` (200 studs/s, #679), volume épaissi à 6 studs (un
  push de 0,6 stud serait traversé entre deux ticks). Plus de direction ni de vitesse d'origine (selon le push, jusqu'à 240) : le joueur
  est amené à 200 studs/s horizontaux dans le sens où il va déjà, gardé s'il est plus rapide, verticale intacte ; le
  boost se prend donc dans les deux sens. Avant #679 c'étaient des `Launcher` (direction et vitesse imposées, #656).
- **Passage de la tour du milieu** (push de 96 studs/s vers +Z dans un portail de 54 × 116, recouvert dans l'original
  d'un faux mur) → **portique** (`TowerPortal`, `Portal`, `TargetSpeed` 150, 14 studs d'épaisseur) : vitesse
  horizontale amenée à 150 si elle est en dessous, gardée au-dessus, verticale intacte. **Exception à #679** (150 au
  lieu de 200, choix de l'utilisateur) : à 96 (le push d'origine) on se pose sur le rail en losange au nord ; à 200,
  depuis l'arrêt ou à 100 studs/s vers +Z, on passe au-dessus de tout et on tombe sous `KillHeight` (z 490 à 560,
  mesuré le 05/12/2026). **Atterrissage à 150 non mesuré.**
  Un portique pousse dans le sens où va déjà le joueur (`LookVector` seulement s'il est presque arrêté) : qui traverse
  le passage vers le sud à moins de 150 studs/s repart vers le sud à 150 (non mesuré, `Probe.portal` ne teste que +Z).
- **Visuels des boosts** (`BoostFx`, or lumineux sans collision ni requête, comme les boosts de l'ancienne Arène) :
  chaque push et le portique ont un cadre sur leur face d'entrée et un flux de particules (plus de chevrons depuis
  #679 : ils se prennent dans les deux sens) ; l'ascenseur et les geysers des pads, un anneau au sol et une colonne translucide ; les lanceurs, une
  flèche de chevrons vers leur direction de départ. Plus de dalle verte sur les pads.
- **Ascenseur** (push vertical continu de 120 studs/s sur 383 studs) → `Geyser` au pied qui monte les pieds à
  `LIFT_APEX` (426, sous le plafond du puits à 433,4 tête comprise) + lanceur `LiftExit` au sommet (0, 15, 60) par
  l'ouverture +Z sur le palier (418). Sans lui, un geyser ne laisse qu'une demi-seconde au sommet : le contrôle en
  l'air ne suffit pas pour sortir, on retombe au pied (mesuré).
- **Pads de téléport** (plateforme ouest, Y 92 au fond de fosses de 12 studs : on y tombe depuis les rampes) →
  lanceurs vers le toit de la salle d'apparition ou le sommet de la tour nord (`PADS`). Arc calculé depuis le bord de
  la fosse ; dégagement vérifié contre les brushes et les volumes de push. Trois pads (`twoStage`) dont l'arc direct
  touchait le pilier du complexe d'apparition ou traversait un push quand on tombe à 10 studs du centre : geyser
  vertical dans la fosse puis second lanceur au-dessus du pad (pieds 292 à 302).
- **Apparitions** : les 64 de l'original, pieds posés sur le sol par rayon, regard vers +Z (lacet Source 270°), zones T
  et CT (deux cellules de la salle séparées par un pilier, ouvertes sur la map) ; `SpawnSight` : 1 024 paires,
  0 visible. `SpawnManager` ne lit que la position du point : le joueur apparaît toujours tourné vers −Z.
- Pas de téléporteurs, de salles secrètes ni de pickups d'armes (suite : #651). La prison est en jeu depuis #743.
- **Bots** (#696) : les rails, boosts, pads et l'ascenseur ne sont pas des arêtes du plan ; les bots y circulent par
  des **circuits enregistrés** (runs de l'utilisateur, `src/server/bots/circuits/Ski2.luau`), cf. `docs/bots.md`
  « Circuits enregistrés ». Si la map change, réexporter le plan et relancer `tools/bots/matchrec_circuits.luau`
  (rejeu sans collision : un circuit qui traverse une zone modifiée passerait au travers).

**Mesures (03/12/2026, Studio, `tools/map/ski2_probe.luau`)** :
- Surf, 300 studs/s le long de la face, sans appui, jusqu'à la sortie de la rampe : prismes (rails droits) 12 essais,
  898 studs surfés, 2 accrocs ; coques (rails courbes) 12 essais, 1 197 studs, 1 accroc ; perte d'énergie médiane
  nulle. Seules 14 pièces de surf sont des boîtes : aucune touchée par le tirage.
- Pads : 30 chutes sur 30 posées (chaque pad, centre et quatre coins de la fosse), en 2,8 à 4,8 s.
- Ascenseur : du pied au palier du haut en 2,95 s.
- Non mesuré : les pushes en situation (joueur qui les traverse en surfant), un tour complet de la map.

**Contrôle des rampes sans Studio (#657)** : `lune run tools/map/ski2_check.luau [map.rbxm] [--tous] [--releve]
[--rails R1,R2]` (~1 min 30, `tools/map/SurfaceCheck.luau`, testé) compare les pièces aux faces de surf du relevé, sur
une grille de 0,5 stud (1,55 million de rayons) : trous et rebords (premier contact à plus de 0,05 stud de la face),
pièce non surf entrée dans l'épaisseur de la peau de surf et qui s'arrête à moins de 1 stud dans le sens du surf (face
en travers à moins de 0,6 stud sous la surface), marches et fentes aux jointures entre brushes (hauteur de part et
d'autre du bord, droites prolongées). `--tous` : tous les solides (générateur de #649) ; `--releve` : les rayons dans
les brushes eux-mêmes (ce que la source impose). Bilan global puis par rail (`R<plus petit identifiant>`).

| Défauts (rayons ou mesures) | #649 (avant) | #657 (après) | Relevé lui-même |
|---|---|---|---|
| Trous | 143 | 27 | 0 |
| Rebords | 31 139 | 23 | 23 |
| Pièces en travers sous la surface | 32 101 | 1 363 | 0 |
| Marches aux jointures (> 0,02) | 1 062 (pire 0,37) | 198 (pire 0,55) | 184 (pire 0,24) |
| Fentes aux jointures | 74 | 10 | 0 |
| Première rampe (R253) : rebords / en travers / marches | 3 811 / 3 717 / 85 | 5 / 0 / 33 | 5 / 0 / 30 |
| Deuxième rampe (R767) : rebords / en travers / marches | 1 641 / 576 / 20 | 0 / 0 / 0 | 0 / 0 / 0 |

Restes : les 23 rebords et les 5 de la première rampe sont dans le relevé (départ de la rampe sous le bord du sol de la
salle d'apparition, 1,2 stud de dégagement ; faces de bout presque verticales du grand rail ouest, marquées « surf »
par leur pente) ; 1 075 des pièces en travers sont sous le grand rail ouest (R986), dont la plaque de base est si mince
que son dessous passe 0,43 à 0,55 stud sous le biseau surfable de ses bords (hors de portée des 0,33 où l'on s'enfonce) ;
les marches restantes sont celles du relevé (palier du sommet de l'ascenseur 0,24, crête de la première rampe 0,02 à
0,03) ; les 27 trous sont des coutures de coins à Z ≈ 3 970 (flottants simples), le premier contact reste au niveau de
la face le long de la normale.

**Mesures (04/12/2026, Studio, sonde `Probe.firstRamps`, `Probe.surf`, `Probe.portal`)** : accroc = tick qui perd plus de
2 % de l'énergie ½v² + g·(h − KillHeight) au contact d'une face de surf (monter une pente ralentit sans en perdre).
- Première rampe, 14 passages vers le nord sur une grille des deux faces, 1,5 s : à 150 studs/s, **7 accrocs avant**
  (vers z −65 à −53 : tronçons qui se chevauchent), pire perte d'énergie −125 % (arrêt net) → **0 accroc après**, pire
  +0,1 % ; à 250 studs/s, **3 avant** (z −235, départ sous la salle : le bloc 269) → **0 après**, pire −0,2 %.
- Deuxième rampe (face sud du rail en Y), 27 passages vers l'est et vers l'ouest à 150 studs/s : 0 accroc, énergie
  −2,2 % et −2,5 % (médianes). La rampe fait face au surfeur qui sort de la première : y arriver de face à 100 studs/s
  coupe la vitesse (pente de 53°, géométrie de l'original), ce n'est pas un rebord.
- Tirage sur tous les rails (graine 649, 16 passages par forme, 250 studs/s, 3 s) : avant prismes 22 accrocs sur
  912 studs, coques 8 sur 1 067 ; après prismes 45 sur 1 237, peau 13 sur 1 241. Les accrocs des prismes sont aux
  raccords droite → courbe (dalle en travers près de l'apparition vers x −133, même départ : 28 accrocs avant comme
  après ; rail sud vers x 300) : perte de vitesse des virages en segments (cf. « Pièges », mouvement), pas une marche.
- Passage de la tour : avant (lanceur 96) : 0, 100 et 300 studs/s → 96, posé sur le rail en losange (z 354 à 359) ;
  après (portique 96) : à l'arrêt 96, posé z 354 ; à 60 → 96, posé z 316 ; à 100 → 100, posé z 332 ; à 300 → 300 (plus
  de ralentissement), passe au-dessus de tout et tombe hors de l'arène (plus de parois de ciel). À 250 (premier essai),
  même chose depuis l'arrêt.
- Boosts à 200 (#679, 05/12/2026, simulation au centre de chaque volume, un tick) : les 8 pushes horizontaux, lâchés à
  100 studs/s vers +X, −X, +Z et −Z, sortent à 200,0 studs/s dans le même sens (produit scalaire 1,000) ; à 300 ils
  restent à 300. Avant : lanceurs imposant, dans une seule direction, la vitesse du relevé (jusqu'à 240 studs/s, non rejouée).
  Tour à 200 (essai écarté, voir « Passage de la tour ») : arrêt et 100 vers +Z → tombe sous `KillHeight` (z 560 et
  490) ; 60 vers +Z → posé sur une rampe (z 364) ; 100 vers −Z → posé (z 167). Non mesuré : un tour de map en surf.
- Échelles (playtest, W ou S vers le mur 1,5 s) : échelle du puits de la tour (±X) 29,2 studs ; échelle du toit de la
  tour (±Z) 28,6 studs.
- Non mesurable ici : le temps de frame (Studio en arrière-plan bridé à ~66 ms, identique map masquée ou non).

**Pièges :**
- **Sonde qui fige Studio** : un tick du mouvement coûte plusieurs dizaines de ms sur 8 400 pièces ; 40 passages par
  forme sans `task.wait` ont figé Studio plus de 25 min (il a fallu tuer le processus). La sonde cède la main tous les
  16 ticks et entre deux essais : la lancer en tâche et lire `get_console_output`.
- **Tester un lanceur depuis le bon point** : lâcher le joueur au centre du volume part 9 studs plus bas qu'en jeu
  (on entre dans le volume en tombant dans la fosse) et fausse l'arc. Lâcher au-dessus de la fosse, depuis plusieurs
  points.
- **Ne pas masquer une map synchronisée par Rojo** (la déplacer hors de `Workspace.Maps` pour une capture) : Rojo
  suit ces instances.
- **`CFrame.lookAt` sous Lune** : faux pour une direction ±Z (`LookVector` retourné) et invalide à la verticale (la
  pièce part à Y −1 000 000 dans Roblox). #649 l'utilisait : le push de la tour, les deux échelles ±Z (volume collé au
  mauvais côté) et les apparitions en souffraient. `MapBuild.aim(pos, look)` partout (règle déjà notée pour Dizzy,
  « Repères »).
- **Map décalée et précision** : les normales du relevé ont 5 décimales ; un point reconstruit en coordonnées absolues
  (Z 3 600) à partir d'elles s'écarte de la face de plusieurs dixièmes. Calculer dans le repère de la face (origine au
  premier sommet, axes orthonormés), comme `BrushSkin.frame` et `SurfaceCheck`.
- **Prisme « presque » droit** : la tolérance d'angle seule ne suffit pas, vérifier que le chapeau extrudé retombe sur
  la face opposée (`PRISM_TOL`), sinon l'autre bout d'un long prisme dérive.
- **Échelles d'origine en solides** : barreaux (0,24 × 0,48 × 7) et montants sont des brushes solides, en plus du brush
  `ladder` ; ils doublaient l'échelle dessinée et accrochaient. Retirés avec les lettres (`Ski2Brushes.isSliver`).
- **Plateforme marron sous la map** : du **Terrain** (sable, 540 × 364 studs, Y −2 à 14, centré sur l'origine), reste
  de l'ancienne Arène (retirée par 999ed2db sans vider les voxels), sauvegardé dans la place, pas dans le dépôt.
  Ski2 posée à l'origine était juste au-dessus ; décalée en Z 3 600, plus rien dessous. Le sable reste dans la place.
- **Contrôle par rayons ≠ surf** : la sonde reste le juge (leçon de #649) ; le contrôle trouve les rebords, trous et
  pièces enfouies, pas une pente qui fait face au surfeur ni la perte des virages en segments.
- **Sonde sur 20 000 pièces** : `get_console_output` ne répond plus (journal trop long) ; ranger le bilan dans `_G` et
  le relire par un `execute_luau` suivant. Pour mesurer l'ancienne version, une copie de son `.rbxm` sous un autre nom
  dans `assets/rbx/Maps/` (posée avant de connecter Studio, jamais commitée) est servie par Rojo à côté de la nouvelle.

### Prison (#743)

Demande de l'utilisateur : pour quelqu'un qui apprend à surfer, la chute faisait beaucoup de morts ; dans l'original, le
fond envoie dans une prison à barreaux. Décisions (ne pas rediscuter sans lui) : timer de 10 s lancé par le premier
prisonnier, pas relancé par les suivants ; pas de tir ni de couteau dedans, on tire dedans depuis dehors ; à
l'ouverture, **les cinq faces** s'escamotent (l'est donne sur le vide : on y retombe en prison, voulu), on sort à pied,
elles reviennent 4 s plus tard, nouveau décompte si quelqu'un est resté ; Ski2 seulement.

**Géométrie** (`tools/map/Ski2Prison.luau`, appelé par `build_ski2.luau`, testé par `tests/specs/Ski2Prison.spec.luau`) :
- Boîte d'origine : intérieur x −55,2 à 24,7, z −272,6 à −234,0 (80 × 38,6 studs), sol plein Y 297,2 (brushes 4 et
  1695), 42,6 studs au-dessus du toit de la salle d'apparition. Sous chaque face : sud, le toit (Y 254,6) ; nord, la
  première rampe (100 à 135 studs plus bas) ; ouest, la rampe de surf 533 (31 plus bas) ; est, le vide.
- 233 pièces dans `Geometry.Prison` : barreaux ronds acier sombre (0,32 stud, tous les 1,6), traverses basses (0,6, une
  marche) et hautes, poteaux d'angle, plafond en barreaux nord-sud et deux plats, volume `Cell`, 20 points `Arrivals`
  (destinations d'origine `jailed1` à `jailed20`, regard au nord), attribut `BotExit` (sortie des bots, vers le sud).
- **Barreaux : arrêtent les corps, laissent passer balles et vue.** Les barreaux sont du décor (`CanCollide` et
  `CanQuery` faux). Chaque face a un panneau invisible `Blocker` (`CanCollide`, `CanQuery`, `Group = prison_bars`) :
  le mouvement s'y arrête, les rayons de tir et de vue l'écartent (`MapGeometry.PASSBULLETS_GROUPS`, même règle que
  les grillages de Dizzy, « Murs d'air et balles »). Le cadre arrête les balles. Prouvé par rayons dans Studio : tir du
  joueur et ligne de vue du serveur traversent murs et plafond, rayon et balayage du corps s'arrêtent sur `Blocker`.
- Faces `Walls.<North|South|East|West|Ceiling>` (Model, attribut `Opens`) : chaque barreau (et plat) porte sa pose
  ouverte (`OpenSize`, `OpenOffset`, relatifs, indépendants du décalage de la map) : rentré dans sa traverse (murs :
  basse ; plafond : haute sud, plats : haute ouest). Rien ne dépasse sous le sol.
- Vues (étude du 15/12/2026, 11 218 points où l'on se tient) : 21 % voient l'intérieur, presque tous de loin (250 studs
  et plus, au nord) ; à moins de 200 studs, la rampe ouest et quelques rampes à 130-150 studs ; le toit de la salle
  d'apparition ne voit rien (sol de la cellule 42 studs au-dessus). L'utilisateur a gardé ce placement et le sol plein.

**Mécanique** (`src/shared/PrisonRules.luau` testé, `src/server/PrisonService.luau`, `src/client/systems/game/PrisonClient.luau`,
`src/client/ui/PrisonHUD.luau`) : une map qui a `Geometry.Prison` envoie en prison ; sans, la chute tue.
- Les deux chemins de la chute (hauteur de mort, règle du vide) passent par `KillZone.kill`, détourné vers
  `PrisonService.jail` : téléport serveur (`CharacterSync.teleport` pour un joueur, `BotManager.teleport` pour un bot)
  sur le point d'arrivée le plus loin des prisonniers ; ni mort, ni point perdu, ni journal anti-triche.
- Boucle du serveur (0,1 s) : prisonniers = racine dans `Cell` (attribut `Jailed` sur le personnage) ; état publié sur
  `Prison` (`State`, `OpenAt`, `CloseAt`) ; panneaux coupés à l'ouverture. Le serveur ne touche jamais aux barreaux :
  chaque client les anime (vague le long de la face, 0,5 s par barreau, 0,3 s de décalage).
- Prisonnier : décompte au-dessus du viseur (cadenas, chiffres, barre ambre ; cadenas ouvert ambre à l'ouverture), tir
  et couteau refusés au client (sens interdit sur le viseur) et au serveur (`relayShot`, touches, coups, pose ; bots
  compris), sans journal.
- Bots : direction de marche imposée vers `BotExit` à l'ouverture (ils sortent sur le toit et reprennent leur chemin),
  replacés au sol s'ils sont encore dedans à la fermeture.
- **Mesures (15/12/2026, Studio, 2 bots)** : décompte réel 10,02 à 10,12 s (9 cycles), ouverture 4,01 à 4,12 s ; 2ᵉ
  entrée à 4,02 s sans relance (ouverture 10,08 s après la 1ʳᵉ) ; fermeture avec un prisonnier → nouveau décompte ; 20
  clics simulés en prison, aucun tir parti ; tir envoyé à la main au serveur depuis la cage refusé ; kill d'un bot
  prisonnier par le joueur à travers le plafond (AWP, tête) ; 7 chutes naturelles de bots en ~6 min, toutes en prison et
  sorties ; 0 ligne `CheatLog` sur 14 envois.
- **Mesurer dans Studio** : attribut Workspace `DebugPrison` = `drop:<nom>` (lâché au-dessus du vide à l'est de la cage :
  vrai chemin de la chute) ou `above:<nom>` (posé sur le toit de la cage) ; journal `[Prison]` dans la console (décompte,
  ouverture, sorties, tirs refusés). Viser et tirer depuis le MCP : commandes `aim` et `attack` du remote
  `DebugPlaytest` envoyées au client (contexte Server), pas un `require` (autre instance).
- **Sons** (#746, `PrisonClient`) : « Jail Cell Door 1 (SFX) » de Pro Sound Effects (`rbxassetid://9114884923`)
  découpé par `PlaybackRegion` : claquement (0,25 à 1,0 s) au début de la vague d'ouverture, cliquetis et choc (1,3 à
  2,2 s) recalés pour que le choc tombe quand les barreaux arrivent en butée. Joués en 3D au centre de `Cell` (pleins
  jusqu'à 45 studs, coupés à 300), canal général (`SoundChannels.general` : les dossiers des maps ne sont pas suivis).
  Choisi sans référence ni écoute de l'utilisateur, d'après l'enveloppe mesurée (commentaire en tête de `PrisonClient`).
- Hors périmètre : les 4 rampes tournantes de la prison d'origine.

### Coutures et crête des rails (#667, mouvement)

Retour de l'utilisateur : on se cogne en surfant Ski2, surtout sur la première rampe. Mesuré à la sonde
(`Probe.joints` et `Probe.crest` de `ski2_probe.luau`, table des creux générée par `ski2_smooth_stats.luau --lua` de la
branche #663, commit e3ce9c45), deux écarts suspects comparés au code de Source :

**Coutures (corrigé).** Deux pièces d'une même face ne sont jamais à fleur (0,0002 à 0,0005 stud). Le balayage
(`WallSlide`, sous-pas `slideOnce`) s'arrêtait à `SKIN` (0,015) du contact **le long du mouvement** : un surfeur presque
parallèle à la face finissait à `SKIN` × cosinus, soit 0,0001 stud environ, et la boîte touchait l'arête de la pièce
suivante. Le `Blockcast` rend alors une normale d'arête contre arête marchable (Y de 0,70 à 0,997, ex. (0 ; 0,73 ;
-0,68) sur une face de normale (0,78 ; 0,63 ; 0)) : `passSeam` ne vérifiait que les normales non marchables, et la clip
contre cette normale relançait le surfeur en l'air (13 à 81 % de l'énergie en un tick). Source s'arrête à
`DIST_EPSILON` du plan **le long de sa normale** (`CM_ClipBoxToBrush` : `f = (d1 - DIST_EPSILON) / (d1 - d2)`, d1 et
d2 mesurés le long de la normale) : un surfeur y reste à 1/32 d'unité au-dessus de la face et ne voit pas une marche
plus basse. Correctifs :
- `SweepStop.distance` dans `slideOnce` : même règle, marge `SKIN` le long de la normale du plan de clip, et temps du
  sous-pas consommé à proportion de la distance parcourue (`time_left -= time_left * fraction` de Source). Quand la
  normale de clip a été corrigée (fausse normale d'arête remplacée par la face lue), l'arrêt reste le long du
  mouvement : la clip ne rendrait pas la vitesse parallèle à la fausse normale et un contact rasant bloquerait chaque
  rebond (point de revue, ajusté après la dernière mesure en Studio : non remesuré) ;
- dans `passSeam`, une normale marchable passe par la vérification des jointures quand deux rayons fins lisent une rampe
  de surf sous le contact et juste devant (même plan ou pli de moins de 20°, `SurfSeam.edgeInSurf`) : couture ou pli
  concave. Un vrai sol, une lèvre ou une crête (la face devant plonge) gardent la clip de Source.

**Crête (pas de changement).** Dans Source, le joueur se pose sur l'arête d'une crête : le compilateur ajoute à chaque
brush des plans de biseau (`AddBrushBevels`, `utils/vbsp/map.cpp` du SDK 2013 : plans axiaux et, pour chaque arête non
axiale, les plans `CrossProduct(arête, axe)` derrière lesquels tout le brush se trouve), une trace de boîte les teste
comme les autres faces (`CM_ClipBoxToBrush` de Quake 2, dont dérive le moteur de Source : seuls les rayons fins les
ignorent), et `CategorizePosition` (`game/shared/gamemovement.cpp`) pose le joueur dès que le plan touché a une normale
Z ≥ 0,7 (`TryTouchGround`, puis `TryTouchGroundInQuadrants`). Sur la crête d'un rail, le biseau a la pente de la ligne
de crête (16 à 39° sur la première rampe) : marchable. Chez nous, la sphère de `GroundDetection` touche la crête et rend
une normale du même ordre (mesuré : 23 à 45°, Y 0,71 à 0,92) : même prise de sol, même frottement, vitesse
verticale annulée comme dans Source. Écart restant, dans l'autre sens : la boîte de Source se pose sur toute sa
largeur au-dessus de la crête, notre sphère seulement près de son centre (non mesuré, déduit du code) ; l'aligner
poserait le joueur plus souvent sur les crêtes.

**Mesures (04/12/2026, Studio, map Ski2 de `main`, modules de `main` et du correctif chargés dans la même session)**.
`Probe.joints` : 46 creux, un passage dans chaque sens, sans appui ; « couture » = pire tick à plus de 12 % de
l'énergie cinétique de départ, « pli » = de 1 à 12 %.

| Série (92 passages) | Coutures avant → après | Plis avant → après | Sans accroc avant → après |
|---|---|---|---|
| 250 studs/s, en travers | 7 → 0 | 38 → 40 | 47 → 52 |
| 150 studs/s, en travers | 3 → 0 | 44 → 44 | 45 → 48 |
| 250 studs/s, biais +1 | 14 → 0 | 29 → 34 | 49 → 58 |
| 250 studs/s, biais −1 | 8 → 0 | 32 → 34 | 52 → 58 |
| Total (368) | 32 → 0 | 143 → 152 | 193 → 216 |

Passage par passage : aucun passage net ou à pli n'a de pire tick plus mauvais ; les 9 plis en plus sont d'anciennes
coutures ramenées sous 12 % (20 coutures devenues plis, 12 devenues nettes, 11 plis devenus nets). Pire tick maximal
par série : 54, 38, 70 et 81 % → 11, 11, 8 et 8 %.

`Probe.crest` (première rampe, touche de côté tenue vers la rampe, 230 ticks). Reproduction du commentaire de #667
(départ 28 studs au-dessus du creux (-29, 165, -215)) :

| Départ | Pertes de plus de 3 studs/s avant → après | Ticks au sol avant → après |
|---|---|---|
| 130 studs/s | 2 (pose sur la crête, -13 et -12) → 4 (pose sur la crête, -14, -12, -11 et -10) | 2 → 4 |
| 200 studs/s | 3 (deux arêtes de couture -23 et -8, une pose sur la face -15) → 2 (-89 deux fois : arrivée de face sur la deuxième rampe, plus loin, cf. #657) | 0 → 0 |

Un seul départ dépend du hasard du point où l'on touche la crête : grille de 15 départs (130, 165 et 200 studs/s ;
20 à 36 studs au-dessus du creux) : pertes de plus de 3 studs/s 56 → 41, ticks au sol 31 → 30, départs qui se posent
sur la crête 12 → 10. Plus aucune perte d'arête de couture ; il reste les poses sur la crête (comportement de Source,
ci-dessus) et l'arrivée de face sur la deuxième rampe.

Non-régression (passages tirés au hasard sur toutes les faces de surf, graine 667, sans appui, 3 s ; accroc = tick qui
perd plus de 2 %) : à 250 studs/s, Dizzy 4 → 1 accroc (40 passages), Radoub 30 → 29 (34 passages, des réceptions au
sol en bas des flancs), Ski2 18 → 19 (40 passages : un surfeur qui s'envolait se pose maintenant sur le sol de la salle
d'apparition) ; à 40 studs/s, Dizzy 22 → 22 et Radoub 28 → 28. Non mesuré : un vrai joueur en playtest, le bhop en jeu
(tests Lune du bhop et de l'air strafe inchangés).

**Pièges :**
- **Marge le long du mouvement** : une marge de balayage prise le long du déplacement ne protège rien quand le
  déplacement est presque parallèle à la face. Le balayage de `resolve` s'arrête à `SKIN` le long de la normale touchée
  (`SweepStop.distance`) ; `commitMove`, qui ne fait que vérifier le déplacement depuis le dernier point sûr, garde
  l'ancienne marge.
- **Normale marchable ≠ sol** : un `Blockcast` contre une arête rend des normales marchables qui ne sont celles d'aucune
  face ; lire la face par un rayon fin avant de s'en servir.
- **Sonde : comparer les modules dans la même session** : copier `ReplicatedStorage.Shared.movement` dans
  `ServerStorage` tant qu'il est celui de `main` (avant de modifier le code), puis `_G.Ski2ProbeMovement = <copie>`
  avant de coller la sonde.
- **Sonde : une ancienne version du mouvement sans toucher à `src/`** (#672) : extraire le dossier d'un commit
  (`git archive <commit> src/shared/movement | tar -x -C <tmp>`), le construire en modèle (`rojo build` d'un projet
  `{"tree":{"$className":"Folder","movement":{"$path":"src/shared/movement"}}}`, avec un `rokit.toml` copié à côté) et
  poser le `.rbxm` dans `assets/rbx/Props/_tmp_<Nom>.rbxm` (servi en `ReplicatedStorage.Props._tmp_<Nom>` ; les
  fichiers `_tmp_*.rbxm` de `assets/rbx` sont ignorés par git, nommer de même la copie de l'ancienne map) ; la sonde
  elle-même peut y être servie en ModuleScript (fonction qui charge `Probe`, appelée deux fois avec et sans
  `_G.Ski2ProbeMovement`) plutôt que collée.

### Lamelles des arêtes vives (#672, génération)

Retour de l'utilisateur après #667 : de petits rebords en lignes sur les rails, sur lesquels on peut se tenir debout.
Relevé par `tools/map/ski2_walkable.luau` (rayons verticaux, premier contact marchable, hauteur au-dessus de la pièce
suivante et **au-dessus du relevé**, c'est-à-dire du dessus de l'union des brushes gardés le long du même rayon).

**Cause.** Une pièce Roblox a des côtés perpendiculaires à sa face. La peau (`BrushSkin.slabs`) posait le long de chaque
arête vive une bande de 0,03 stud collée à l'arête : quand l'arête est aiguë (mur vertical et face de surf de 50 à
55° : crête de 35 à 40°), le côté de la bande dépasse de la face voisine. Sur un mur vertical, ce côté est horizontal :
34 lamelles `Walls/wall` de 0,03 de large, 0,02 à 0,04 au-dessus du surf, jusqu'à 272 studs de long (crêtes des lèvres
de la première rampe, y 121,6 ; rail sud y 32,3 ; rails à y 87, 92,8, 122,6, 245). Le même côté, sur la bande de la face
de surf, débordait au-delà du mur (normale de 0,77, marchable : 19 débords « hors relevé »). Ce n'est pas la jonction
des brushes empilés (corps et lèvre se couvrent exactement) mais l'arête libre de la lèvre ; #669 n'y change rien.
Deux autres écarts trouvés en route :
- **Coins en float32** : les `Vector3` de Lune sont en simple précision ; `Ridge.triangleWedges` calculait la hauteur
  d'un triangle long et étroit (272 × 0,07) à 4·10⁻⁴ rad près de la perpendiculaire, et le coin, aux axes non
  orthogonaux, dérivait de 0,035 stud à son autre bout. Hauteur redressée perpendiculaire au grand côté (testé).
- **Cœur épais** : la largeur de bande essayée par points (5 témoins par bord, marge 0,01) laissait encore un cœur de
  0,6 dépasser de 0,035 sur la crête de la première rampe (brush 982).

**Règle (`BrushSkin.edgeCuts`, `slabs`, `notch`).** Le dessous d'une facette d'épaisseur e sous le point x de la face
est x − e·n ; il sort du plan k du brush quand n_k·x > d_k − e·|n_k·n|, pour tout plan à angle aigu avec la face
(n_k·n < 0). Chaque facette est découpée par ces demi-plans (exact, polygones convexes), sauf quand la partie coupée est
dans un voisin qui prolonge la face (jointure, testée par points nettement hors du plan, au pas de 0,1, à plusieurs
profondeurs sur le côté de la facette, en ignorant le brush lui-même : ses plans arrondis s'écartent de quelques
millièmes de ses sommets). Une arête découverte pour la bande l'est aussi pour le cœur. Cœur : largeur essayée comme avant (#657) **et**
découpe exacte ; bande (0,01) : découpe exacte, donc en retrait de l'arête de 0,01·cotan(angle) ; le cran est comblé
par un `WedgePart` posé le long de l'arête (section en triangle rectangle : la face, l'épaisseur de la bande et
l'hypoténuse dans le plan voisin), aux axes pris de la face (un coin calculé depuis un triangle de quelques millièmes
dériverait de plusieurs dixièmes sur 190 studs). Tests : `tests/specs/BrushSkin.spec.luau` (« arêtes vives »),
`tests/specs/Ridge.spec.luau`.

**Mesures sans Studio (04/12/2026)**, `ski2_walkable` (map entière : `-300 520 -460 460 0.5`, première rampe : défaut,
pas de 0,25) :

| Contacts marchables | Avant | Après |
|---|---|---|
| Pièces minces (`Walls`, `Ramps`) au-dessus du relevé (> 0,005) | 32 (lamelles 0,006 à 0,040) | 0 |
| Pièces en débord, hors relevé (côté de bande au-delà d'une arête) | 21 | 3 (bords de prismes exacts épais, `PRISM_TOL`) |
| Première rampe : pièces au-dessus du relevé | 3 (2 lamelles de 64 studs, 0,036 et 0,040 ; un cœur, 0,035) | 0 |
| Pièces épaisses au-dessus du relevé | 4 (dont un cœur de peau, brush 982, 0,035) | 3 (dessus de prismes exacts, 0,006 à 0,016, inchangés : `PRISM_TOL`) |

Les vrais sols et paliers restent : `Floors` et dessus plats de brushes de surf, tous à la hauteur du relevé (écart
≤ 0,005). Rayons verticaux sur toute la map, ancienne contre nouvelle (3 021 081 rayons) : 0 rayon plus haut sauf un
ancien trou comblé (dessus du brush 852, 97 rayons, +0,43) ; 503 rayons plus bas, de 0,005 à 0,04 (les lamelles
retirées), 3 plus bas de plusieurs studs (débords retirés au-dessus d'un vide) ; 214 rayons ne touchent plus rien
(débords au-delà d'un bord de rail).

`ski2_check` (mêmes définitions qu'au tableau de #657) :

| Défauts | Avant (#667) | Après (#672) |
|---|---|---|
| Trous | 27 | 0 |
| Rebords | 23 | 23 (ceux du relevé) |
| Pièces en travers sous la surface (dont à moins de 0,35, l'enfoncement du joueur) | 1 363 (320) | 827 (322) |
| Marches aux jointures (> 0,02) | 198 (pire 0,55) | 188 (pire 1,29) |
| Fentes aux jointures | 10 | 5 |
| Première rampe (R253) : rebords / en travers / marches / fentes | 5 / 0 / 33 / 1 | 5 / 0 / 30 / 0 |

Pire marche 1,29 (et 1,10, 0,84) : mesures de jointure faites depuis l'intérieur d'un solide ou au bord d'un rail ; la
surface vue de l'extérieur y est identique dans les deux maps à 0,01 près (grille de 11 × 11 rayons au pas de 0,05,
vérifié). Une variante à cœur entièrement exact (sans largeur essayée) donnait 0 trou mais 2 957 pièces en travers : le
cœur de surf, plus large, chevauchait la facette du mur voisin, ce que le contrôle compte comme enfoui (piste écartée).

**Mesures Studio (04/12/2026, `ski2_probe.luau`, sonde servie en ModuleScript)** — `Probe.joints`, 46 creux, 4 séries
de 92 passages ; « couture » = pire tick à plus de 12 % de l'énergie cinétique de départ, « pli » = de 1 à 12 % :

| Map × mouvement | 250 en travers | 150 en travers | 250 biais +1 | 250 biais −1 | Total coutures / plis |
|---|---|---|---|---|---|
| Ancienne map × mouvement d'avant #670 (d084b8bf) | 7 / 38 | 3 / 44 | 14 / 29 | 8 / 32 | **32 / 143** |
| Ancienne map × mouvement actuel | 0 / 40 | 0 / 44 | 0 / 34 | 0 / 34 | **0 / 152** |
| Nouvelle map × mouvement d'avant #670 | 7 / 38 | 3 / 45 | 13 / 29 | 9 / 31 | **32 / 143** |
| Nouvelle map × mouvement actuel | 0 / 40 | 0 / 44 | 0 / 34 | 0 / 34 | **0 / 152** |

**Corriger seulement les dépassements aurait-il suffi contre les accrocs de #667 ? Non.** Avec l'ancien mouvement, la
nouvelle map garde ses 32 coutures (mêmes passages, pire tick identique : 54, 38, 70 et 81 %) : les accrocs de #667 venaient des coutures entre pièces d'une même face (arrêt
du balayage le long du mouvement, corrigé dans le mouvement par #670), pas des lamelles. Les lamelles sont un défaut à
part : un endroit où l'on reste debout, que le mouvement ne pouvait pas corriger (ce sont de vraies faces marchables).

`Probe.crest` (première rampe, creux 24, touche de côté tenue, 230 ticks, grille de 15 départs : 130, 165 et 200
studs/s ; 20 à 36 studs au-dessus du creux), mouvement actuel : pertes de plus de 3 studs/s **41 → 33**, ticks au sol
**30 → 22**, départs qui se posent sur la crête **10 → 9** (le départ à 130 studs/s, 28 studs, ne se pose plus). Les
poses restantes sont celles de la crête (comportement de Source, « Coutures et crête des rails »).

Passages au hasard (`Probe.surf`, graine 649, 16 par forme, 250 studs/s, appui vers la face, 3 s ; accroc = tick qui
perd plus de 5 % de vitesse), mouvement actuel : prismes 1 → 2 accrocs (0,08 → 0,16 / 100 studs ; le nouveau, −5,6 %
en (77, 95, 418), non expliqué : mêmes pièces au point à l'affichage, mais les prismes exacts sont reconstruits par le
correctif de `Ridge`), peau 2 → 1 (0,14 → 0,07 / 100 studs). Pièces en travers à moins de 0,35 : 320 → 322, non
localisé (les mêmes sols en tête de liste, quelques rayons de plus).
Non mesuré : un vrai joueur en playtest (cf. avis de l'utilisateur), Dizzy et Radoub (non touchées).

**Pièges :**
- **Un côté de pièce dépasse toujours d'une arête aiguë** : épaisseur ou largeur réduites ne suffisent pas, la facette
  doit partir en retrait de l'arête (découpe par les plans voisins décalés de l'épaisseur).
- **Ne pas tester « strictement dedans »** : une marge négative (−0,0005) sur le test point-dans-l'union met en retrait
  les jointures entre brushes (plans arrondis du relevé) : 4 195 trous et 733 fentes. Tester la couverture par les seuls
  voisins, sur des points nettement hors du plan.
- **Points témoins aux coins** : 5 points par bord, ou un pas de 0,5, ratent ou accusent un voisin qui ne couvre qu'un
  bout du bord (bords « sans bande » : 3 675 trous) ; la découpe par plans n'a pas ce défaut.
- **Float32** : tout axe de pièce calculé depuis la différence de deux points proches (millièmes) loin de l'origine est
  faux de 10⁻³ rad ; prendre les axes de la face (unitaires, exacts) et ne calculer en points que les positions.

### Piste rejetée : relever la collision maillée du port CS2 (première version, 03/12/2026)

La première version partait d'un port CS2 de la map (`.vpk`) : collision `world_physics` relevée face
par face par la machinerie de `extract_dizzy.py`, puis générée en 5 525 pièces. Jugée **injouable** en ligne par
l'utilisateur : blocs imbriqués dans les rampes, murs dans les rampes, éléments parasites partout. Cause : cette
collision n'est pas faite des solides du mappeur mais d'un maillage recousu par le portage (705 morceaux, dont 130 non
convexes et 149 ouverts ; seuls 76 portent une face de surf). Les règles de Dizzy (bloc de décor réduit à sa boîte
orientée s'il la remplit à 60 %, dalles épaissies vers un intérieur mal défini) y fabriquent des blocs dans les rails.
La vérification par rayons (437 046 rayons, aucun trou) ne le voyait pas : elle compare le premier impact vu de
l'extérieur, pas ce qui dépasse à l'intérieur d'une rampe ni ce qui gêne le surf. Leçon : partir des brushes d'un
`.bsp` Source quand la map en a un, et juger une map de surf sur un passage en surf, pas sur une mesure de couverture.
Le port CS2 avait aussi perdu les 10 `trigger_push` et ajouté une boîte de murs d'air autour de l'arène.

## Le Huit (#636, retiré)

**Retirée par #649** (03/12/2026, l'utilisateur voulait une arène de surf combat classique) : générateur, sonde et
`.rbxm` sont dans l'historique git (PR #647 et avant). Section gardée pour ses mesures et ses pistes rejetées.

Map de surf combat choisie sur la maquette `docs/maps/plans-surf.html` (onglet A, `buildA`) : une seule rampe-arête
fermée en huit au-dessus du vide, surfable des deux côtés, qui monte aux deux bouts (y 330) et plonge en se croisant au
centre (y 205 puis y 115, 90 studs d'écart). Grise : aucun habillage, la direction artistique vient après le surf.
**État (02/12/2026) : publiée pour un test en ligne par l'utilisateur, en tête de rotation.** Les accrocs aux arêtes
entre pièces (ci-dessous) sont corrigés dans le mouvement par #637.

- **Générateur** : `lune run tools/map/build_huit.luau` (plugin Rojo déconnecté de ce serveur) écrit
  `assets/rbx/Maps/Huit.rbxm`, ~4 850 pièces, ~2 min (dont 1,7 million de rayons de `RidgeCheck`). Plan en dur, outils
  communs `MapBuild.luau`. Variables d'environnement pour les mesures : `HUIT_FACET` (longueur des facettes, 8 par
  défaut), `HUIT_NAME` (nom de la map et du fichier : une variante `HuitF16` se pose à côté, au même endroit ; ignorée
  par git, Rojo la synchronise et la rotation l'ajoute dans Studio : la supprimer après la mesure).
- **Repère** : celui de la maquette, map à l'origine (Dizzy en X 2000, Radoub en X -2400..-1100). Crête : t de 0 à 2π,
  x = 650 cos t, z = 760 sin t cos t, y = 245 + 85 cos 2t + 45 sin t ; bout est t = 0, croisement haut π/2, bout ouest
  π, croisement bas 3π/2. Le sens +t est celui « des descentes » (trous dans les descentes). Boucle de 4 387 studs (la
  maquette annonçait ~3 500 : sa CatmullRom est paramétrée par point de passage).
- **Arête** (`tools/map/Ridge.luau`, testé) : section en triangle, deux faces à 57°, 40 de haut (26 de demi-largeur),
  perpendiculaire horizontale à la tangente. Surface = maillage de triangles qui partagent leurs sommets (deux par
  facette et par face), chaque triangle posé en deux `WedgePart` de 0,6 d'épaisseur vers l'intérieur ; dessous fermé
  par une plaque cachée par tronçon ; faces de bout aux trous, dont la matière va du côté où elle ne dépasse pas.
- **Contrôle** (`tools/map/RidgeCheck.luau`, testé) : l'équivalent de `RampCheck` pour une rampe faite de facettes
  (`RampCheck` suppose une grande dalle plane). Rayons le long de la normale de chaque triangle, jusqu'à 0,05 stud des
  jointures, en collision et en rendu ; la génération s'arrête au moindre rebord, creux ou trou. État : 2 112 facettes,
  0,000 stud, aucun trou (variantes 4 et 16 studs aussi).
- **Biseau de crête** : à la crête (angle de 66°), la tranche de chaque face dépasse de l'autre (jusqu'à 0,24 stud, sur
  0,66 le long de la pente pour 0,6 d'épaisseur) : un petit biseau marchable qui longe la crête. Écarté de la mesure.
- **Trous** : 85 studs de crête, centrés sur ceux de la maquette (u 0,2025 et 0,7025). Écart : les bornes de la maquette
  ([0,19 ; 0,215], [0,69 ; 0,715]) font ~139 studs, son texte dit ~85.
- **Portiques** : `Kind = Portal`, `TargetSpeed = 300` (studs/s horizontaux, amène le joueur à 300 s'il est en dessous, ne change rien au-dessus, #642) aux croisements, 72 studs de large (pied + 10), de 5 sous le pied à 10
  au-dessus de la crête, 16 d'épaisseur ; repère visible sans collision (deux montants, une traverse).
- **Plateformes** : arène (y 20, 170 × 120, couverts de 8 de haut, deux cabines, deux lanceurs), îles (±390, 0, y 170,
  cabine et un lanceur chacune), perchoirs (±710, 0, y 360). Écarts : perchoirs rapprochés de 25 studs (au bord de la
  maquette, un joueur qui marche hors du bord arrivait 3,5 studs au-dessus du pied de la face à -119 studs/s : il
  glissait hors de l'arête ; ici, contact mesuré 4 studs sous la crête) ; porte des cabines de perchoir sur le côté
  (vers l'arête, les deux portes se voyaient d'un bout à l'autre) ; un lanceur par île (sans lui, une île est un
  cul-de-sac : l'arête est ~300 studs plus loin et plus haut).
- **Lanceurs** : vitesse calculée par le générateur pour culminer 3 studs au-dessus d'un point de la face tournée vers
  eux, 6 studs sous la crête (réception douce). Mesurés (sans appui en l'air) : arène ouest et est, îles ouest et est
  touchent l'arête 1,7 à 2 studs sous la crête, à 179, 192, 94 et 78 studs/s le long de la crête. Depuis l'intérieur
  d'une boucle on arrive forcément en travers (67° pour les îles) : il faut réorienter sa vitesse en l'air.
- **Mort** : `KillHeight` 0 (sous l'arène, plus bas sol de la map ; plus bas pied d'arête y 75). Vérifié en jeu :
  marcher hors d'une île → `Mort [chute]`.
- **Points d'apparition** : 6 cabines fermées de 3 points (`Team` FFA, `Zone` = cabine), 135 paires, 0 vue ; pieds à
  0,764 du sol.
- **Bots** : plan calculé sur une copie en 1,9 s (13 298 cases, 1 175 gardées, 0 rampe : les facettes font moins de
  `RAMP_MIN_AREA`), aucune erreur. Ils se battent dans la composante du premier point d'apparition.

### Mesures du surf (02/12/2026, Studio)

Sonde `tools/map/huit_probe.luau` (à coller dans `execute_luau`, mode Edit) : le mouvement du jeu (`CharacterMotor`,
ticks de 64 Hz, boosts comme `BoostSystem`) piloté par un surfeur automatique sur une copie de la map dans un
`WorldModel`. Un **accroc** = un tick qui perd plus de 5 % de vitesse.

| Surface | Distance avant le 1er accroc (médiane, 52 essais) | Perte par accroc |
|---|---|---|
| Facettes de 4 studs, à 150 / 250 studs/s | 7 / 15 studs | 39 / 38 % |
| Facettes de 8 studs | 9 / 11 studs | 37 / 34 % |
| Facettes de 16 studs | 60 / 12 studs | 34 / 30 % |
| Témoin : rampe droite, dalle d'un seul tenant (250, 10 essais) | aucun accroc sur 1 257 studs | — |
| Témoin : même rampe droite plane, coupée en facettes de 8 en coins (aucun pli) | 90 accrocs sur 154 studs | — |

Sans perte, le tour se ferait ainsi (sens +t, 150 studs/s au bout est, calcul du générateur) : 224 avant le croisement
haut, 284 après le boost, 230 au bout ouest, 317 → 377 au croisement bas, 307 au bout est ; trous franchis à 215 et
309. Mesuré : depuis le perchoir ouest, contact 4 studs sous la crête à 32 studs/s, puis le surfeur reste entre 1 et
3 studs/s pendant 24 s (les accrocs mangent ce que la pente lui donne) ; tour complet impossible, non mesuré.

**Cause** (trace `MOVE_DEBUG` de `WallSlide`) : en surf, le balayage du personnage (`Blockcast` d'une boîte alignée sur
les axes, `slideOnce`) touche l'arête de la pièce suivante et Roblox rend la normale d'un contact arête contre arête
(ex. (0,94 ; 0,33 ; 0,00), composante nulle le long d'une arête de la boîte) au lieu de celle de la face. La correction
« d'arête » de `slideOnce` ne vaut que pour une face marchable (Y ≥ 0,7) : en surf (Y 0,54), la vitesse est clippée
contre cette fausse normale. Ce ne sont pas les plis : une surface plane faite de plusieurs pièces accroche autant. La
longueur des facettes n'y change rien, et aucune construction en pièces séparées n'y échappe : corrigé dans le
mouvement par #637 (ci-dessous).

**Correctif #637** (`WallSlide.passSeam`, règles pures dans `movement/SurfSeam.luau`, testées) : quand le `Blockcast`
rend une normale non marchable qui n'est pas celle de la rampe en cours (ou qu'aucune rampe n'est en cours :
atterrissage), un rayon fin lit la face sous le contact ; si c'est une rampe de surf qui prolonge la rampe (pli < 20°),
le même balayage est relancé 0,1 / 0,3 / 0,6 stud au-dessus de la face. Libre ou touché plus loin : c'était une arête,
on passe au-dessus avec la normale de la face ; touché à la même distance : vrai obstacle, traitement Source inchangé.
Même vérification au recollage (`resolve`) et dans `commitMove`. Mesures avant/après dans la même session
(`Probe.compare("Huit")`, interrupteur `WallSlide.seamFix`), 02/12/2026 :

| Mesure | Avant | Après |
|---|---|---|
| Témoin dalle unique (250 studs/s, 10 essais) | 0 accroc sur 1 257 studs | 0 accroc sur 1 257 studs |
| Témoin facettes planes de 8 studs | 90 accrocs sur 154 studs | 0 accroc sur 1 257 studs |
| Huit, 150 studs/s (52 essais d'1 s) | 11 sans accroc, médiane 9 studs, perte 37 % | 51 sans accroc (le dernier : bord du trou 2) |
| Huit, 250 studs/s | 15 sans accroc, médiane 11 studs, perte 34 % | 52 sans accroc (101 studs parcourus en médiane) |
| Énergie ½v² + g·h, 250 studs/s depuis t 1,36, face +1 / −1 | −37 % / −45 % de ½v0² en 1,1 s | −1,8 % / −6,9 % en 3,7 s, 0 accroc |

L'essai d'énergie s'arrête quand le surfeur automatique quitte la rampe (t ≈ 2,4, après le croisement haut, à
255-273 studs/s) : son pilotage ne tient pas la courbe, le demi-tour complet n'est pas mesuré. Non-régression
(`Probe.regress`, 150 points tirés sur la map, avant/après) : Dizzy et Radoub, sols (bhop, murs) 272/272 essais
identiques, surf 27/28 identiques, aucun plus lent ; Huit, 6 essais finissent plus lents parce qu'ils ne décrochent
plus et vont percuter une face de bout de trou plus loin (vérifié).

- **Relevé non recollé de force** : après un relevé, le joueur reste jusqu'au tick suivant 0,1 stud au-dessus de la
  face (témoin en facettes ; 0,35 au plus sur le Huit). Le recoller dans le même tick (essai de revue) clippait la
  vitesse aux plis convexes : 46/52 essais sans accroc au lieu de 51/52 à 150 studs/s. Rejeté.
- **Coût** : 0,11 à 0,14 ms par tick de mouvement sur le Huit avec le correctif, 0,08 à 0,12 sans (Studio, sonde).
- **Mur au bout haut d'une rampe** : le relevé s'éloigne du mur, qui passait pour une arête (2e revue). Un rayon tiré
  le long de la face, 0,1 stud au-dessus, refuse le passage s'il touche un vrai mur. `Probe.wallTop()` : le surfeur
  s'arrête contre le mur avant comme après (vitesse vers le mur 0), dalle unique identique.

- **Piège de mesure, cache de `require` de Studio** : dans `execute_luau` (et la barre de commande), un module déjà
  requis garde son ancien code même après une synchro Rojo. Les premières mesures « après » de #637 tournaient avec
  l'ancien `WallSlide` et donnaient les chiffres « avant ». `huit_probe.luau` charge donc le mouvement depuis une copie
  fraîche du dossier `movement`, et les modules du mouvement se requièrent entre eux par `script.Parent` (un chemin
  absolu `ReplicatedStorage.Shared.movement.X` reprendrait la version en cache).

## Maps de surf de référence (#646)

Relevé du 02/12/2026, pour construire une map de surf combat sur les principes des classiques de CS sans en copier
une. Mesures lues dans les `.bsp` publiés (CS:S de GameBanana pour greatriver et kitsune, v19-v20 ; CS:GO de
GameBanana pour 10x_reloaded, v21 ; mesa de Momentum Mod, v20 compressé ; le v25 de Momentum n'est pas lu) par
`tools/map/bsp_measure.py` (faces visibles
du monde, entités ; aucune géométrie reprise) : `python -I tools/map/bsp_measure.py <map.bsp> <relevé.json>`. Échelle :
0,12 stud par unité Source. Une « face » de surf = un côté de rampe dont la normale a une composante verticale entre
0,08 et 0,7 (pente de 45,6 à 85,4°, filtre de `bsp_measure.py` ; une rampe en prisme compte deux faces). Longueurs et hauteurs des faces : médiane / 9e décile / max.

| | surf_greatriver | surf_10x_reloaded | surf_mesa | surf_kitsune | **Le Huit** |
|---|---|---|---|---|---|
| Type | arène en couloir | arène ouverte | linéaire (étapes) | linéaire (8 étapes) | boucle unique |
| Emprise (studs) | 180 × 810 | ~1 900 × 1 450 (centre), 2 670 × 2 450 | 3 870 × 3 730 | 3 750 × 3 760 | 1 350 × 810 |
| Dénivelé jouable | ~500 | ~900 | ~2 900 | ~3 100 | 75 → 360 |
| Faces de surf | 33 | 94 | 115 | 211 | 2 (une arête) |
| Longueur des faces | 128 / 164 / 198 | 164 / 353 / 729 | 92 / 503 / 1 488 | 126 / 694 / 1 540 | 4 387 d'un tenant |
| Hauteur des faces | 64 / 160 / 190 | 116 / 209 / 469 | 63 / 152 / 576 | 58 / 205 / 235 | 40 |
| Angle (médiane, 10-90 %) | 58° (55-67) | 59° (51-74) | 65° (51-77) | 52° (50-75) | 57° |
| Plateformes | plateforme de spawn centrale, tour haute, paliers | tour de spawn (y 386), pyramide centrale, plateformes de snipers | salles de début d'étape | salle de spawn, une salle par étape | arène, 2 îles, 2 perchoirs |
| Boosts | pushes faibles 26-66 (relance sur les plats), ascenseur 120 | pushes 48-300, ascenseurs 180 | un push de 420 | pushes de départ 210-240 | 2 portiques (300), 6 lanceurs |
| Une descente à 300 studs/s | ~700 studs, ~2,3 s | ~1 800 studs, ~6 s | parcours de plusieurs minutes | idem | un tour : 4 387 studs, 14,6 s |
| Remonter après une chute | eau → téléport en haut | sol → prison ; téléporteurs vers la tour | téléport au début de l'étape | idem | lanceurs (arène, îles) ; sous l'arène : rien |
| Lignes de vue | rampes doublées côte à côte : duels à moins de 60 studs | champ ouvert, tirs à longue distance | couloirs fermés : peu de combat | idem | arêtes éloignées, peu de croisements |

Les maps les plus jouées en « surf combat » sont de deux familles : des **arènes** (greatriver, 10x) faites pour
ça, et des **parcours linéaires** (mesa, kitsune) joués aussi en combat mais dont le plan (couloirs fermés, étapes
téléportées) ne sert pas de modèle ; on n'en retient que les cotes de rampes.

**Principes communs retenus :**
1. **Compact** : une arène de combat tient dans 800-850 studs de côté, un couloir peut faire 180 de large
   (greatriver) ; au-delà (10x), c'est un champ de tir à distance. Le Huit (1 350 × 810, 4 387 studs de boucle) est à
   l'échelle d'un parcours linéaire, pas d'une arène.
2. **Rampes courtes et nombreuses** : faces de 100 à 160 studs en médiane, rarement plus de 350 ; une seule rampe
   signature longue par map (un U de ~600 studs, 207 de haut). Pentes de 53 à 59°, faces de 40 à 120 de haut.
3. **Le cycle** : apparition en hauteur, descente en surf de 2 à 6 s, combat, puis remontée. Le jeu ne tourne pas sur
   une boucle à parcourir, il tourne sur des descentes courtes et des remontées rapides.
4. **Une remontée partout** : chaque sol bas a un ascenseur (push vertical) ou un téléporteur ; une chute dans le
   fond renvoie en haut ou en prison (chez nous : mort, #636, donc les sols doivent tous avoir leur remontée).
5. **Des trous plutôt que des jointures** : les rampes sont des pièces séparées par des vols courts ; une courbe est
   faite de blocs droits écartés (arcs de 10x, blocs de ~70 studs), une descente de paliers décalés (greatriver).
6. **Combat croisé** : rampes doublées ou parallèles parcourues en sens opposés, rampes qui passent au-dessus d'un sol
   de combat, plateformes à des hauteurs différentes qui se voient.
7. **Boosts modestes** au départ des rampes (150 à 240 studs/s), ascenseurs rapides (120 à 480).

## Le Col (#646, retiré)

**Retirée par #649** (03/12/2026, l'utilisateur voulait une arène de surf combat classique) : générateur, sonde et
`.rbxm` sont dans l'historique git (PR #647 et avant). Section gardée pour ses mesures et ses pistes rejetées.

Map de surf combat construite sur les principes relevés dans « Maps de surf de référence » (ci-dessus), plan à nous :
deux U verticaux face à face qu'on surfe en va-et-vient, deux cascades de rampes droites qui
descendent des sommets et passent au-dessus de la cour en sens opposés (greatriver), une cour de combat, des lanceurs
qui remontent de chaque sol. Grise : aucun habillage. Plan d'abord validé en boucle (droites et demi-tours, planches
Blender), puis changé en U après mesure (ci-dessous, « Pistes rejetées »), choix de l'utilisateur du 03/12/2026.

- **Générateur** : `lune run tools/map/build_col.luau` (plugin Rojo déconnecté de ce serveur) écrit
  `assets/rbx/Maps/Col.rbxm`, ~2 100 pièces, ~45 s. Plan en dur, cotes en tête du fichier ; `SCALE` agrandit les
  rampes et la place des sommets et balcons, pas la cour ni les cabines : verrouillé à 1 (assert) tant que ce n'est pas
  repris. Cotes
  utiles à la sonde posées en attributs de la map (`UHalf`, `URim`, `DeckX`…). Map posée en `OFFSET` (0, 0, 1400) : à
  l'écart du Huit (origine) en mode Edit.
- **Cotes** (repère du plan, X est, Z sud ; symétrie par demi-tour) : emprise ~650 × 500, vide (mort) sous y 0
  (`KillHeight` 0). Arête commune : 40 de haut, faces à 57°.
  - U (nord z -160, sud z 160) : crête droite en plan de x -300 à 300, y = 70 + 290·(x / 300)² (bord y 360, fond y 70,
    pente de crête 63° aux bouts) ; portique `TargetSpeed` 200 au fond.
  - Cascades : par sommet, deux rampes droites dans l'axe (z 30 ouest, -30 est) : 105 de long (crête 205) puis 110
    (crête 165), trou de 20 ; les deux secondes marches passent côte à côte au-dessus de la cour, en sens opposés.
  - Sommets (apparition) : 40 × 50 à y 255 en (∓215, ±100), entre la 1re marche de la cascade (bord côté cour) et la
    face intérieure d'un U (bord opposé) ; cour 220 × 140 à y 50 (couverts le long des bords, bande centrale libre z -40..40
    sur 220 de long pour le bhop ; cabines, disques des lanceurs et couverts entre z ±42 et ±70) ; balcons 90 × 40 à y 110 derrière les U.
- **Rampes** : chaque face d'une rampe droite (cascades) est **un seul `WedgePart` plein** (côté haut au +Z local
  contre l'axe de l'arête), aucune pièce dessous. Les U sont en facettes (`Ridge.luau`, comme le Huit) : plis de moins
  de 2° en travers, dans le plan vertical ; dessous fermé par une plaque relevée dans l'arête, comme le Huit.
- **Contrôle** : `RidgeCheck` sur toutes les faces (cascades comprises) : 896 triangles, 0,000 stud, aucun trou.
  `verify_ramps` (`RampCheck`) ne s'applique pas : il ne mesure que des rampes en dalle (Dizzy, Radoub), comme pour le
  Huit.
- **Limite de vitesse des U** : le portique ne fait que relever la vitesse ; un joueur arrivé au fond à plus de
  √(2g·290) ≈ 252 studs/s passe le bord et tombe. Bord à 360, plus haut que tout point de départ (sommets 255) : la
  chute depuis un sommet donne ~200 au fond, il faut gagner ~50 studs/s à l'air strafe pour sortir (avec un bord à 300,
  ~25 suffisaient : revue de code). Mesuré : lancé au fond à 200, 230, 250, 270 → reste dans le U ; 290 → sort.
  Piste rejetée : murs d'air au-delà des bouts (à 5 studs, plus près ils entrent dans les rayons de `RidgeCheck`) : ils
  rattrapent une fois, puis le joueur tombe dans la fente.
- **Portiques** : repère orienté le long de la crête (LookVector +X), comme le Huit : un joueur glissé droit au fond,
  presque à l'arrêt à l'horizontale, est poussé le long du U et non en travers (dans le vide).
- **Remontées** : les sommets ne s'atteignent qu'en y apparaissant (on s'y laisse tomber sur une cascade ou un U) ; cour : 4 lanceurs (face intérieure des deux U à
  x ∓150, vol 1,4 s ; bout de la 1re marche des cascades côté cour, 2,7 s, trajectoire haute qui culmine 40 au-dessus
  et retombe sur la face, disque dans la bande des couverts, hors de la bande libre et de l'axe des portes ; rasante,
  elle accrochait le coin de la 2e marche, et vers le milieu de la marche elle passait sous la face) ; balcons : un lanceur vers la face extérieure de
  leur U à x ∓200 (1,2 s). Vitesse calculée pour culminer 3 studs (40 pour les cascades) au-dessus du point visé.
- **Points d'apparition** : 6 cabines fermées de 3 points (2 sommets, 2 cour, 2 balcons), 135 paires, 0 vue ; pieds
  à 0,764 du sol. Playtest : le serveur ouvre sur le Col, apparition dans une cabine de la cour.

### Mesures (03/12/2026, Studio, sonde `tools/map/col_probe.luau`)

Mouvement du jeu sur une copie de la map (même méthode que `huit_probe.luau`), surfeur qui tient sa hauteur en
appuyant vers la rampe **en travers du U seulement** (un appui qui suit la normale de la face la retient en amont : la
normale penche le long de la pente du U).

| Mesure | Résultat |
|---|---|
| Va-et-vient (lâché sans vitesse à x -260, 10 sous la crête, U nord face intérieure, U sud face extérieure) | au fond 217, 211, 207 puis 200 studs/s (portique), demi-tours à y 280, 280, 267, 256 ; stable sur 20 s, jamais de sortie |
| Lancé au fond à 200 / 230 / 250 / 270 / 290 studs/s | reste dans le U (demi-tours à y 236, 279, 315, 352) / sort au 1er bout à 290 |
| Traversée réelle sans portique (lâché à x -250 ou -150) | énergie -3,3 à -4,6 % par traversée ; aucune perte de plus de 5 % en un tick au-dessus de 35 studs/s (seulement au demi-tour, décélération normale) |
| Accrocs, essais courts posés sur la face (`freePath`, 2 U × 2 faces × 20 points) | 29/80 à 150 et 44/80 à 220 sans perte > 5 % : pertes aux tout premiers ticks après la pose (vitesse posée le long de la face sur une pente de U), absentes des traversées réelles ; à reprendre si un joueur signale un accroc |
| Lanceurs (sans appui en l'air) | les 6 touchent la face visée (cour → U 1,52 s, cour → cascades 2,72 s, balcons → U 1,48 s) |
| Sortie des sommets (marche vers chaque bord) | 4/4 sur une face : 1re marche de la cascade (84 studs/s) ou face intérieure d'un U (67-93 studs/s) |
| Portique, joueur tombé droit au fond (vitesse horizontale nulle) | poussé à 200 le long du U (+X) |

Vitesse : ~253 studs/s au fond en partant du bord, sans perte ; ~200 en partant d'un sommet ; 200 avec le portique. Pas 300 : un portique à 300 au
fond ferait remonter de 409 studs et sortir du U par le bout. Plus de vitesse demanderait des U plus profonds.

### Pistes rejetées (mesurées)

- **Boucle à demi-tours de rayon 160** (plan validé en premier) : le surfeur remonte la face intérieure de chaque
  virage et décolle (cf. « Règles de construction », virage de surf : rayon minimal).
- **Virages relevés** (face intérieure à 78°, raccord de 32 studs) : 19/32 passages de raccord sans accroc, décollage à
  l'entrée et à la sortie. Une plaque de dessous relevée dans l'arête perçait la face à 78° (+1,26 stud).
- **Trous** au milieu d'une droite (chute contre la face de bout suivante) et au sommet d'une courbe (vol droit pendant
  que la rampe tourne).
- **Piège de mesure** : `MapRules` chargé par `require` depuis `ReplicatedStorage.Shared` dans `execute_luau` gardait la
  version d'avant #642 (le portique ajoutait 120 studs/s) ; la sonde charge tout `Shared` depuis une copie fraîche.

## Maps retirées (leçons)

L'Arène (#71, anneau de dunes surfables face à face façon surf_japan, au-dessus du vide) et, avant elle, la ville
ensablée (#69, ville moderne à moitié engloutie par le sable) ont été retirées avec leurs générateurs, leurs matières
(`ArenaFacade`, `ArenaCliff`), le mesh des virages et le sable en Terrain (`DuneField`, `MapTerrain`). Récupérables dans
l'historique git (PR de retrait de l'Arène). Les mécaniques génériques restent : boosts, mort par chute (voir « Ce que
le code attend de la map ») ; le lancement depuis le soleil a été retiré par #288.

- **Échelle** : la ville à ~1 000 × 1 100 studs était trop grande (à 8 on ne se croise pas) ; ~450 × 450 studs pour
  6 à 10 joueurs.
- **Plan** : une avenue droite bordée de blocs alignés est trop répétitive ; des rampes courtes et isolées ne
  permettent pas d'accumuler de la vitesse (d'où l'anneau de l'Arène, ~1 300 studs de rampe sans interruption).
- **Rampes en raccourcis, pas en passage obligé** dans une map où l'on se bat à pied.
- **Sable** : une texture générée (sable ondulé) a été jugée horrible, la matière Sand de Roblox est restée ; des
  bosses en calottes de sphère font trop « Roblox ». Le relief en Terrain suit exactement la surface visible (un mesh
  Blender aurait une collision approchée). Le sable ne doit jamais dépasser de la surface d'une rampe.
- **Pistes de plan gardées de côté** : « La Digue » et « L'Échangeur », maquettes dans
  `docs/maps/plans-arene-digue-echangeur.html`. « Le Canyon » (#634, 02/12/2026) : gorge à rivière mortelle, deux
  étages de rampes droites face à face, aiguilles accessibles seulement en surf, maquette dans
  `docs/maps/plans-canyon.html`. Jugée bonne mais trop proche des maps à rampes droites : l'utilisateur voulait pour la
  map surf des rampes courbes qui montent et descendent, du temps en l'air et de la vitesse (300 studs/s et plus).

## Matières (MaterialVariant)

Dizzy n'en utilise pas ; `assets/rbx/Materials` reste versionné vide (`.gitkeep`) pour une future map.

- Générées dans Studio par le MCP (`generate_material`, une description par matière). Chaque génération donne
  4 variantes rangées dans un dossier de `MaterialService` : les comparer sur un mur d'échantillons, garder la
  meilleure à la racine de `MaterialService` sous son nom définitif, supprimer le reste. Les textures sont hébergées par
  Roblox, rien à publier.
- Versionnées dans `assets/rbx/Materials/<Nom>.rbxm` (Rojo : `MaterialService`), exportées par `studio_export.luau`
  (`lune run tools/rbxm/receive.luau`, `lune run tools/map/serve.luau`, puis dans Studio
  `return loadstring(game:GetService("HttpService"):GetAsync("http://localhost:34992/studio_export.luau"))()`, cf.
  `docs/assets.md`). Une MaterialVariant ajoutée à la main sans être exportée est supprimée à la connexion Rojo.
- Piège : `rojo serve` ignore un dossier `$path` créé après son démarrage. Il sert alors un `MaterialService` vide et,
  à chaque connexion, retire les matières de Studio sans les recréer. Relancer le serveur
  (`csgo-worktree.ps1 <branche> -Stop`, puis sans option). D'où le `.gitkeep`.
- La couleur de la pièce ne teinte presque pas une MaterialVariant : la teinte vient de la texture (et de la lumière
  du crépuscule). Pour changer la couleur, régénérer la matière.
- `verify_place.luau` échoue si une pièce de la map pointe vers une MaterialVariant absente (sinon elle retombe en
  silence sur sa matière de base), ou si une matière n'a pas de texture.

Rojo gère `Workspace.Maps` : un objet posé à la main dans une map est supprimé à la connexion s'il n'est pas dans son
`.rbxm`. Ne jamais réécrire un `.rbxm` de map pendant que Studio est connecté à ce serveur Rojo.

## Ce que le code attend de la map

- `Maps.Map.Ladders` : volumes invisibles (aucune collision ni requête), `LookVector` = normale sortante du mur. Dans
  le volume (marge `CHAR_RADIUS`), `MovementController` remplace la physique par `LadderRules.climbVelocity` : avancer
  monte (regard baissé : descend), reculer descend, de côté on glisse le long, saut = poussée hors du mur
  à toute hauteur (front montant d'Espace lu directement, pas `CoyoteJump` qui n'autorise un saut qu'au sol ou en
  fenêtre coyote, #293) (`LADDER_*` de `MovementConfig`). Le volume doit dépasser le haut du mur d'environ une hauteur de corps, sinon on
  reste coincé sous l'acrotère ; aucun mur d'air ne doit avancer devant le mur à la hauteur de la grimpe.
- `Maps.Map.GroundSpawns` : points d'apparition (parties, la racine est posée 5 studs au-dessus du centre du point),
  seuls utilisés depuis #288 (lancement depuis le soleil retiré). Le générateur met la face basse du point au niveau
  du sol (Dizzy : +0,029 stud) : pieds du rig (4,765 studs sous la racine) à 0,76 stud du sol à l'apparition. Contrôle
  (#328) : `tools/map/SpawnCheck.luau` tire un rayon vertical depuis la racine sur les pièces `CanQuery`, et
  `verify_place.luau` (CI) échoue si les pieds sont sous le sol ou à plus de 1,5 stud au-dessus, si le point est dans
  un volume ou au-dessus du vide. Un rig plus grand ou plus petit : mettre à jour `SpawnCheck.ROOT_TO_FEET`.
  `SpawnManager` choisit un point à plus de `SPAWN_SAFE_RADIUS` et hors de vue des ennemis vivants (`SpawnPointRules`) :
  prévoir des points dans plusieurs zones éloignées et sans vue entre elles, sinon le choix retombe au hasard
  (`tools/map/spawn_sight.luau`), et accessibles aller et retour depuis les autres (plan des bots, cf. « Points
  d'apparition (#329) »).
- `Maps.Map.KillVolumes` (#593) : volumes invisibles (`CanCollide`, `CanQuery`, `CanTouch` faux, contrôlé par
  `verify_place`) où l'on meurt, ex. la mer de Radoub. Le serveur (`KillZone`) les relève au démarrage et teste la
  position de la racine de chaque position acceptée (`MapRules.isInKillVolume`), en plus de `KillHeight`.
- `Maps.Map.Boosts` : volumes invisibles (`CanCollide`, `CanQuery`, `CanTouch` faux), attribut `Kind` :
  `Geyser` / `Launcher` avec `Velocity` (Vector3 imposé), `Portal` avec `TargetSpeed` (studs/s horizontaux visés : amené à cette vitesse s'il est en dessous, inchangé au-dessus ;
  verticale intacte ; plafonné à 420), `Cooldown`
  optionnel. Le client teste sa position dans la boîte (marge `CHAR_RADIUS`) à chaque frame : un portique doit être
  assez épais (14 studs) pour ne pas être traversé entre deux ticks (64 Hz) au plafond horizontal de 420 studs/s.
  Les vitesses imposées (geyser, lanceur) sont ramenées sans avertissement à `MAX_SPEED_SERVER` (450
  studs/s, norme 3D) au plus (`MapRules.imposedVelocity`), puis l'horizontale à 420 par le
  client : un lanceur réglé au-delà rate son point de chute (`docs/anticheat.md` « D1 »). Le visuel est à part
  (`BoostFx`).
- Attribut `KillHeight` sur `Maps.Map` : mort sous cette hauteur (absent : pas de mort par chute), testée par le
  serveur (`KillZone`) sur chaque position acceptée par `CharacterSync` (#75), plus la règle du vide pour un joueur
  silencieux. Avant #75, le serveur ne voyait pas la position des joueurs (racine ancrée) et ne tuait jamais personne.
- `Maps.Map.Geometry.Prison` (facultatif, #743, Ski2) : la chute envoie en prison au lieu de tuer (section « Prison »
  de Ski2 : `Cell`, `Arrivals`, `Walls.<face>` avec `Opens`, `Blocker` et poses ouvertes, `BotExit` ; noms dans
  `PrisonRules`).
- La lumière est dans `default.project.json` (Lighting + Atmosphere), reprise telle quelle par l'accueil du menu (`MenuScene`, #253) :
  `ClockTime` 17.9 et latitude 0. Jugée un peu sombre le 06/11/2026 : éclaircie par
  les ambiances (`OutdoorAmbient` 122,110,130, `Ambient` 74,69,88), `Brightness` 3.6 et `ExposureCompensation` 0.35,
  sans toucher à l'heure ni à l'Atmosphere.

## Règles de construction

- **Pentes** : surfable entre 46° et 84° (`MovementConfig.SURF_NORMAL_Y`, `SURF_NORMAL_MIN`), marchable en dessous,
  mur au-delà. Viser 50-62° pour le surf, 30-40° pour une pente qu'on monte à pied.
- **Une rampe de surf est longue à l'horizontale, avec la pente en travers.** On surfe le long de la rampe, pas dans
  le sens de la pente. Piste rejetée : une tour penchée sur sa longueur (sommet en l'air) n'offre que sa largeur
  (~30 studs) dans le sens du surf. Une tour tombée se pose à l'horizontale, roulée sur son axe : une face à ~55°
  (surf, arêtes ambrées), la face voisine à ~35° (on y monte à pied).
- **Virage de surf : rayon minimal** (#646, mesuré) : sur la face intérieure d'une rampe courbe, la seule force vers le
  centre est la réaction de la face ; le virage ne se tient qu'à v² = g·R·tan(pente). Avec les faces à 57° et la
  gravité du jeu (110), R ≈ v² / 170 : **530 studs à 300 studs/s**, 340 à 240, 150 à 160. Plus vite, le surfeur remonte
  la face jusqu'à la crête et décolle ; sur la face extérieure, aucun virage ne tient (il faut se réorienter en l'air).
  C'est ce qui rend le Huit si grand, et c'est pourquoi les maps classiques n'ont pas de virage à pleine vitesse sur
  une rampe (changement de direction en l'air entre deux rampes, ou U verticaux). Essais rejetés sur le Col : demi-tours
  de rayon 160 à 57° (décollage dans chaque virage) ; relevés à 78° raccordés aux droites sur 32 studs (plis en travers
  du raccord : 19/32 passages sans accroc, décollage à l'entrée et à la sortie). Un profil convexe (bosse) fait aussi
  décoller quand v² × courbure du profil dépasse g.
- **Trou entre deux rampes** : sur un plat (crêtes à la même hauteur), le surfeur tombe pendant le vol (un demi-stud
  sur 30 studs à 300 studs/s) et bute contre la face de bout de la rampe suivante ; la rampe d'arrivée doit être plus
  basse de quelques studs (le trou n'est alors franchissable que dans un sens) ou le départ doit monter.
- **Talus** : `WedgePart` dont le côté haut est le +Z local (vérifié par raycast).
- **Murs invisibles** : `CanQuery` doit rester vrai. Le mouvement est fait maison et détecte les collisions par
  raycast : un mur ignoré par les requêtes ne bloque pas le joueur.
- **Sol** : la `Baseplate` a été retirée du projet. Son dessus à y = 0 coïncidait avec le sol de la ville et
  scintillait.

- **Ombres : décidées par le générateur, pas à la main.** `build_dizzy.luau` coupe `CastShadow` à la fin de la
  génération (#88) :
  - sur toute pièce de moins de 2 studs dans toutes ses dimensions (`SMALL_SHADOW`), dont l'ombre est minuscule ;
  - sur toute pièce entièrement dans l'ombre d'autres pièces opaques (`tools/map/ShadowCulling.luau`). Son ombre tombe
    déjà dans celle de ses masques, donc rien ne change à l'image. Avec un soleil à 1,4° au-dessus de l'horizon, c'est
    le cas de la plupart des pièces : il reste 1 949 pièces qui projettent une ombre, sur 15 300.
  
  Le calcul suit la direction du soleil `SUN` de `build_dizzy.luau`, relevée dans Studio (`Lighting:GetSunDirection()`)
  pour `ClockTime` 17,9 et `GeographicLatitude` 0. Si l'heure change (`default.project.json`), il faut la
  relever de nouveau : le générateur refuse de tourner tant que `default.project.json` ne correspond plus. Seules les
  boîtes et les coins opaques servent de masque : un cylindre ou une boule, approchés par leur boîte, masqueraient trop.
  Une pièce ajoutée à la main dans Studio ne passe pas par ce calcul.
- **Nuages** : deux nappes translucides (quatre avant #88). Chaque nappe se dessine sur tout l'écran quand on regarde
  vers le bas, d'où un coût GPU par nappe ; l'opacité cumulée est gardée.

## Pièges

- **Map rangée ≠ map détruite** (#594) : une map rangée dans `ReplicatedStorage.MapStore` garde ses pièces, avec un
  `Parent` non nul. Un test `part.Parent` ou `map.Parent` ne dit donc plus si une map ou un volume est joué : suivre
  la map par `MapSelection.observe` et refaire les listes à chaque changement.
- **Régénérer une map : vérifier que Studio est déconnecté** (#595). `-ReleaseStudio` ne renvoie Studio sur `34872`
  que si le Rojo du checkout principal tourne ; sinon Studio reste connecté au worktree (`-StudioStatus` : « connecté
  au(x) port(s) Rojo : 348xx »). Arrêter le Rojo du worktree (`-Stop`) avant `lune run tools/map/build_*.luau`, puis
  le relancer et réserver Studio (patch de rattrapage accepté par le plugin).
- **Événements différés** : `workspace:SetAttribute("DebugMap", …)` n'agit qu'à la fin du cycle (signaux en mode
  différé) ; relire `ActiveMap`/`NextMap` dans un appel suivant, pas dans le même `execute_luau`.

- **Captures en mode Edit** (`screen_capture`) : un viewport entièrement blanc, même sur une scène connue, vient de la
  fenêtre Studio réduite ou en arrière-plan. La mettre au premier plan.
- **Brume** : l'Atmosphere du crépuscule (densité 0.33) noie les vues aériennes ; pour juger un plan d'en haut, la
  vue au sol et à hauteur de toit est plus parlante qu'une vue de dessus.
- **Caméras de capture** : une caméra posée au hasard tombe souvent dans un bloc. Calculer les positions dans le
  repère du plan du générateur.

- **Virages en segments** : avec le ClipVelocity Source, chaque jointure entre deux WedgePart retire ≈ 1 - cos de
  l'angle entre segments, soit une perte en 1/N ; mesuré sur l'Arène à 36 segments par demi-tour : -14 % d'énergie
  sur un virage (#71). Correction possible plus tard, dans le mouvement : entre deux facettes de surf presque
  parallèles, réorienter la vitesse au lieu de la clipper (essai : -0,2 %). Mesure : sans perte, l'énergie
  (½v² + g·h) reste constante. Visuel lisse possible en mesh sans collision (`CanQuery` faux) par-dessus des
  segments de collision invisibles ; un recouvrement coplanaire entre mesh et rampe droite scintille.
  - **Pistes rejetées sans toucher au mouvement** : plus de segments (72 : instable, de -5 % à l'arrêt ; 144 : -90 %),
    tranches de collision en mesh (CollisionFidelity Hull, de 36 à 144 : le surfeur s'arrête dans tous les cas ;
    l'enveloppe flotte ~0,6 stud au-dessus de la vraie surface). Seule la correction du mouvement supprime la perte.
  - **Cause mesurée sur le Huit (#636)** : le `Blockcast` du personnage touche l'arête de la pièce suivante et rend la
    normale d'un contact arête contre arête, que `WallSlide` prenait pour la face (cf. « Le Huit », mesures). Corrigé
    par #637 : une rampe faite de pièces jointives se surfe comme une dalle unique (0 accroc sur le témoin en
    facettes). **Règle** : toute normale de `Blockcast` qui sert à clipper une vitesse en surf se vérifie par un rayon
    fin sur la face (`SurfSeam`) ; un nouveau balayage du mouvement (step-up, recollage, sonde) suit la même règle.
    Normales marchables comprises (#667 : sur Ski2, les arêtes de coutures rendaient Y 0,70 à 0,997), et l'arrêt se
    fait à `SKIN` le long de la normale (`SweepStop`, `DIST_EPSILON` de Source), cf. « Coutures et crête des rails ».
- **Muret plus bas que le centre du corps** (bord de Dizzy derrière les extracteurs, 3,6 studs) : la sonde de sol (sphère
  partie du centre du corps) accrochait son arête, prise pour un sol trop pentu, et le joueur passait en l'air à chaque
  frame, collé au muret au lieu de le longer. Un contact plus haut que `STEPUP_HEIGHT` au-dessus des pieds est ignoré et
  la sonde relancée depuis la hauteur de marche (`GroundDetection`, `PhysicsUtils.isSideContact`).
- **Rebord en bout de rampe** : un écart de plus de quelques dixièmes entre la fin d'une rampe et le dessus du mur
  voisin accroche le joueur ; le raccorder par une planche (retouche `add`) plutôt que de toucher au mur relevé.
- **Rebord sur une rampe de surf** : quelques centièmes de marche en travers du surf suffisent à arrêter le joueur, et
  il s'enfonce d'environ 0,3 stud à l'atterrissage. Sur une rampe de surf : une seule pièce en surface, aucune face en
  travers à moins de 0,6 stud dessous (`RampEdges`, cf. « Rampes de surf : surface continue »).
- **Décor sans collision** : toute pièce décorative (arêtes néon, bandes, colonnes de geyser) doit avoir `CanQuery`
  faux, sinon les raycasts du mouvement la prennent pour un mur ou une rampe.

## Reste à faire

- Plus tard : supprimer la perte de vitesse restante dans les virages (correction du mouvement, voir les pièges).
- Son et effet au déclenchement d'un boost.
