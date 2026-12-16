# Bots

Spec et décisions : issue #133 (découpage en 9 étapes). Identité joueur/bot, apparition et mouvement serveur :
`docs/architecture.md` (« Participants, joueurs et bots », « Bots »). Ce document décrit la navigation (#140) et ce
qu'il faut savoir pour la modifier.

## Plan de navigation (#140)

Construit **automatiquement au démarrage du serveur** dans la vraie collision de chaque map (`NavBuilder`, appelé par
`NavPlan.build` depuis `MapRotation`), sans rien placer à la main : il marche pour une future map sans travail. Un plan
par map, gardé : la map jouée d'abord, puis les autres, prêtées à `Workspace.Maps` le temps de leur construction ; les
bots suivent le plan de la map jouée (`NavPlan.setActive`, rotation des maps #594, cf. `docs/maps.md`).

1. **Cases** : une colonne tous les `NAV_GRID` studs (4). Un rayon descend du haut de la map, puis repart sous chaque
   surface touchée (24 au plus par colonne) ; une surface marchable (`SURF_NORMAL_Y`) devient une case si une boîte de
   corps (`NAV_BODY_*`) y tient sans rien toucher (`GetPartsInPart`, murs d'air compris).
2. **Arêtes**, vers les 8 colonnes voisines :
   - marche : boîte du corps balayée (`Blockcast`) d'une case à l'autre, dans les deux sens ;
   - rebord : depuis une case vers la plus haute case plus basse qu'une marche d'une colonne qu'elle ne rejoint pas à
     pied. Trajet en L (avancer au-dessus du vide, puis descendre) : descente dans ce sens, et saut dans l'autre si le
     rebord fait au plus `NAV_JUMP_UP_MAX` (5 studs, sommet du saut à 6,6) ;
   - échelle : une arête du pied (devant le volume de `Maps.Map.Ladders`) au haut (derrière l'acrotère), à sens unique
     (on redescend par une descente) ;
   - rampe de surf : une arête par rampe et par sens, de la case d'entrée à la case de sortie, trajet simulé (cf.
     « Rampes de surf (#142) »).
   - circuit enregistré (#696) : une arête par run d'un joueur rangé dans les données de la map, rejoué comme une rampe
     (cf. « Circuits enregistrés (#696) »).
3. **Cases gardées** : la plus grande composante fortement connexe atteignable depuis un point de `GroundSpawns`
   (`NavRules.mainComponent` : on y va et on en revient). Sur Dizzy et Radoub, c'est celle de l'apparition elle-même
   (journal `[Nav]` : « N gardées dont N de l'apparition ») ; sur Ski2, la salle d'apparition ne se quitte que par un
   circuit sans retour, et la composante gardée est la boucle des circuits. Écarte les dessus de murs et les fonds sans
   sortie. Calculée après les rampes et les circuits : une corniche qu'on ne rejoint que par une rampe, et d'où l'on
   revient par l'autre sens, en fait partie.
   **Zones à éviter** (#595) : une case dans un volume du dossier `NavAvoid` de la map (`MapGeometry.NAV_AVOID`,
   pièces invisibles sans collision posées par le générateur : sous la coque du navire de Radoub) reste dans le plan et
   dans les cases gardées (un bot tombé dedans y trouve sa case de départ), mais n'a **aucun point de passage** (jamais
   une destination) et coûte `NAV_AVOID_COST` de plus à l'arrivée (`NavRules.addAvoidCosts`) : un chemin ne la traverse
   que s'il en part, et en sort par le plus court. Orange dans `DebugNav = "cases"`. Rien ne change pour les joueurs.
   Un volume dont l'attribut `NoWaypoint` (`MapGeometry.NO_WAYPOINT`) est vrai retire seulement les points de passage,
   sans surcoût : les fentes des échelles de Radoub, où les bots allaient se poster (couloir en cul-de-sac bien couvert)
   alors qu'elles ne servent qu'à remonter.
4. **Points de passage** : cases regroupées par carré de `NAV_WAYPOINT_SIZE` studs et par étage (cases reliées à pied
   dans le carré), petites zones fondues dans leur voisine. Note fixe : vue (nombre de points visibles à hauteur des
   yeux, critère principal), hauteur, couvert (8 rayons), bonus de type (`rampe` : entrée ou sortie d'une arête de
   rampe à moins de `NAV_RAMP_DIST`, `echelle`, `escalier`, `fosse`, `couloir`, `piece`). Les murs d'air et les
   grillages `passbullets` ne bloquent ni la vue ni le couvert (`MapGeometry.castThrough`, cf. `docs/maps.md`
   « Murs d'air et balles », #292).

Mesure sur Dizzy (09/11/2026) : 40 841 cases (29 319 gardées), 1 056 points, 294 000 arêtes de marche, 9 250
descentes, 4 500 sauts, 2 échelles ; **7,8 s** au démarrage (cases 4,0, marche 1,1, rebords 0,3, vue 2,1) avec
`NAV_BUILD_BUDGET` = 8 ms par frame ; **~45 Mo** de mémoire Lua serveur. Les bots attendent sur place que le plan soit
prêt.

## Rampes de surf (#142)

Décision 3 de #133 : une rampe est un raccourci emprunté seulement s'il rapproche le bot de sa destination. Le surf
n'est **pas simulé par bot** : le trajet est **calculé une fois au démarrage** avec la vraie physique, puis rejoué.
Règles pures dans `RampRules` (et `NavRules.rampCost`), simulation dans `RampSim`, réglages `RAMP_*` de `BotConfig`.
- **Rampes** (`NavBuilder.findRamps`) : pièces `Part` en bloc (`Shape = Block`, pas de `WedgePart`), `CanCollide`, des dossiers `RAMPS_FOLDER` (`Ramps`, à toute profondeur) dont
  une face est dans la plage du surf (`SURF_NORMAL_MIN` à `SURF_NORMAL_Y`) et fait au moins `RAMP_MIN_AREA` studs² ;
  repère `RampRules.frameOf` (u le long de la rampe, v vers le haut de la pente, n la normale), une seule par rampe
  (`sameRamp`). Map sans rampe : aucune arête, rien d'autre ne change. `RAMP_ENABLED = false` les coupe toutes.
- **Entrée** : cases à moins de `RAMP_ENTRY_DIST` au-delà du bout de départ dont le sol tombe sur la face
  (`entryTarget` : point visé à `RAMP_ENTRY_INSET` du bout, `RAMP_ENTRY_RISE` au-dessus du sol). `RAMP_TRIES` cases
  essayées (`pickEntries` : les plus proches du point de passage, écartées de `RAMP_TRY_SPACING`).
- **Simulation** (`RampSim.simulate`, `CharacterMotor` du joueur sur un corps hors du Workspace, ticks de 64 Hz) :
  course vers le **point de passage** (`approachPoint` : au-delà du bout, devant la face) puis vers le point visé,
  saut près du point de passage ou au bord du vide ; sur la rampe, **appui vers la rampe** (direction horizontale
  opposée à la normale) : le glissement le garde sur la face et il y **monte doucement** à ~30 studs/s, comme un
  joueur ; au-delà du bout d'arrivée (ou décroché), case où il retomberait (`pickLanding` ; une case de bord,
  sans ses 8 voisines à pied, comptée `RAMP_EDGE_PENALTY` studs plus loin), rejointe en l'air
  (`landingVelocity`, `steer` à `RAMP_AIR_STEER`). Réussite : atterri à moins de `RAMP_LAND_RADIUS` d'une case, freiné
  jusqu'à sa vitesse de course sans en sortir (`RAMP_SETTLE_TIME` au plus : le bot rejoue ce freinage et repart à
  vitesse de course), assez de rampe parcourue (`RAMP_MIN_TRAVEL`), sous `RAMP_MAX_TIME` et `RAMP_MAX_SPEED`
  (`accept`). Échec immédiat s'il retombe avant la rampe (saut trop court). Le plus court trajet réussi devient
  l'arête ; `[Nav] rampe i, sens d : entrée → sortie, durée, vitesse` dans la console, ou la raison de chaque échec.
  La simulation rend la main à chaque tick quand la tranche `NAV_BUILD_BUDGET` est écoulée.
- **Voisins** : une arête de rampe ne relie pas deux points de passage dans `waypointEdges` (l'enquête fouille les
  points voisins, pas le bout d'une rampe à 150 studs).
- **Coût** : `NavRules.rampCost` = durée × `RUN_SPEED` + `RAMP_COST_EXTRA` (risque), lu par l'A* dans
  `graph.rampCost` au lieu de la longueur : une rampe n'est prise que si elle raccourcit le chemin.
- **Parcours** : arrivé au sol à moins de `RAMP_START_DIST` de la case d'entrée (`canStart`), `BotNavigator` renvoie
  l'intention `ride` ; `BotMotion` rejoue le trajet (`RampRules.sample` : pieds et vitesse à l'instant t), l'écart de
  départ résorbé en `RAMP_BLEND_TIME` (`blend`), regard et tir comme ailleurs, animation de surf. À la fin, il est
  posé sur la case de sortie avec sa vitesse horizontale et le chemin reprend (`rideFinished`) ; si sa destination a
  changé pendant le trajet, il repart de la case où il a atterri (comme après une chute).
- **Anti-triche** : la position d'un bot passe par `CharacterSync.relayBot`, sans validation (pas de `[CheatLog]`
  possible) ; le trajet reste quand même sous `RAMP_MAX_SPEED` (200, sous `MAX_SPEED_SERVER` = 450) comme un joueur.

**Sur Dizzy**, les deux rampes relient la plateforme du haut de l'escalier de la fosse (Y 70, bout fermé) à une
**corniche en cul-de-sac** au bout ouvert (Y 70, X 1722-1738 côté T, X 2259-2277 côté CT), qu'on ne rejoint pas
autrement : 4 arêtes (2 par rampe), la corniche entre dans les cases gardées (29 555 au lieu de 29 319, 1 068 points
au lieu de 1 056). Ce ne sont donc pas des raccourcis entre deux zones de la map, mais le seul chemin vers ces
corniches. Mesure (11/11/2026, Studio) :

| Rampe, sens | Entrée → sortie | Durée | Vitesse au plus |
|---|---|---|---|
| T, vers la corniche | (1874, 70, −409) → (1722, 71, −389) | 5,5 s | 72 studs/s |
| T, vers la plateforme | (1726, 71, −389) → (1886, 71, −393) | 6,4 s | 64 studs/s |
| CT, vers la corniche | (2126, 70, −113) → (2278, 71, −129) | 5,4 s | 72 studs/s |
| CT, vers la plateforme | (2274, 71, −129) → (2114, 71, −129) | 6,3 s | 65 studs/s |

Construction : 1,0 à 1,2 s de plus au démarrage (24 simulations).

**Entrées de côté (#595, flancs de Radoub).** Les flancs ont leurs bouts fermés (quai de tête, bateau-porte, fentes
des échelles) et sont trop longs (250 à 300 studs par tronçon) pour être traversés depuis un bout à la vitesse de course :
aucun trajet par l'entrée habituelle. Quand une rampe n'en donne aucun dans un sens, le plan essaie des **entrées de
côté** (`RampRules.sideEntry`) : case du quai juste derrière le bord haut de la face (`RAMP_SIDE_DIST`), saut depuis la
crête vers un point de la face `RAMP_SIDE_LEAD` plus loin et `RAMP_SIDE_DROP` plus bas, surf **en strafant** le long de
la rampe (`RampRules.recoveryWish`, même geste que le surf de récupération) jusqu'au fond. Critères propres :
`RAMP_SIDE_TRAVEL` studs parcourus le long de la rampe (au lieu de 60 % de sa longueur), freinage `RAMP_SIDE_SETTLE`.
Essayées seulement après l'entrée habituelle : Dizzy garde ses 4 trajets, inchangés. Sur Radoub (07/12/2026) :
8 trajets (un par tronçon et par sens), 2,6-2,7 s, 126 studs/s au plus, du quai au fond de la forme ; 14 trajets pris
en ~3 min avec 6 bots. Effet de jeu : la forme devient un passage, ~30 % du temps des bots y est passé (17,6 % avant).

**Vagues (#595, surf « sinusoïdal »).** Depuis les mêmes entrées de côté, le plan simule aussi une **vague** : plongée
jusqu'à `RAMP_WAVE_DEPTHS` sous la crête (appui vers la rampe), puis remontée en strafant vers le haut de la pente
(`RampRules.waveDesired`, `RAMP_WAVE_ANGLE`, gain jusqu'à `RAMP_WAVE_SPEED`) jusqu'à repasser la crête et retomber sur
le quai ; gardée seulement si le bot retombe à la hauteur de son départ. Demande de l'utilisateur (07/12/2026) : les
bots descendaient trop au fond, il voulait qu'ils surfent comme un joueur, en prenant de la vitesse puis en remontant.
Coûts (`NavRules.rampCost(…, kind)`) : une vague ne coûte que `RAMP_WAVE_COST` de sa durée en studs de course (moins
que la marche le long du quai), une descente jusqu'au fond `RAMP_DIVE_COST` de plus. Sur Radoub : 8 vagues (2,5 à
3,7 s, 60 à 87 studs/s au plus, 72 à 124 studs le long du flanc) et 8 descentes.

**L'A* ne voit pas une rampe moins chère que sa longueur.** Une vague coûte ~56 pour 124 studs à vol d'oiseau :
l'heuristique (distance × `NAV_PATH_WEIGHT`) la surestime, et la case d'entrée, à 3 cases du trajet direct, n'est jamais
développée (vérifié aussi avec un poids de 1,5). `NavRules.spliceRamps`, appelé sur chaque chemin trouvé
(`BotNavigator._plan`), remplace un tronçon par une rampe dont l'entrée et la sortie sont à moins de `NAV_SPLICE_STEPS`
pas à pied du chemin, si le détour coûte moins (une exploration par bout de rampe proche, coûts cumulés du chemin) :
2 à 4 ms par chemin sur Radoub, A* compris. Debug Studio : `ServerStorage.NavDebugQuery:Invoke("rampes")` (arêtes et
coûts) et `:Invoke("chemin", depuis, vers)` (chemin dans le plan joué, arêtes non marchées) depuis le MCP ; un `require`
depuis le MCP charge une autre instance des modules, et le `_G` du MCP n'est pas celui du jeu.

**Surf de récupération (#595).** Un bot en l'air sur une face de surf hors trajet rejoué (tombé, poussé, bhop raté)
n'attend plus d'atterrir : `BotMotion` appuie vers la rampe et avance le long d'elle (`RampRules.recoveryWish`,
`RAMP_RECOVER_INWARD`), dans le sens de sa vitesse, ou vers le pied d'échelle le plus proche s'il est presque à l'arrêt
(`recoverySign`, `exitSign`, `NavPlan.ladderFeet`). Le chemin reprend où il atterrit. Mesure (Radoub, 241 s) : 12 à
50 studs du plan parcourus le long du flanc (glissade droit vers le bas avant), 82 à 130 studs/s en arrivant en bas,
3 sorties sur 9 dans une fente d'échelle. `RAMP_RECOVER = false` le coupe.

## Circuits enregistrés (#696)

Sur Ski2, les rails sont des peaux de facettes et les boosts, pads et l'ascenseur ne sont pas des arêtes : sans aide, le
plan ne gardait que la salle d'apparition (112 cases) et les bots s'y entre-tuaient. Décision de l'utilisateur : les
bots **rejouent des runs de joueur**. Un circuit est une arête de rampe (`NavRules.RAMP`, `plan.rampPaths`) dont le
trajet (`RampRules.Trajectory`, champ `circuit` = nom) vient d'un run au lieu d'une simulation : marche jusqu'à la case
d'entrée, rejeu par `BotMotion` (départ résorbé, regard et tir, animation de surf), `rideFinished`, coût et greffe
`spliceRamps` sont ceux des rampes. Les boosts, pads et l'ascenseur traversés sont dans le trajet enregistré.
- **Données** : `src/server/bots/circuits/<Map>.luau` (côté serveur, non répliqué), `{ name, data }` par circuit,
  `data` = points « x,y,z,état » (pieds, au centième, **par rapport au pivot de la map** : un circuit suit la map si
  elle bouge ; 64 par seconde, cadence du rejeu ; état 0 sol, 1 air, 2 surf). Règles pures : `CircuitRules` (rognage,
  vérification, rattachement, coût). Une map sans fichier ne change pas ; `CIRCUIT_ENABLED = false` les coupe toutes.
- **Plan** (`NavBuilder`) : chargés après les rampes et avant les cases gardées. Départ et arrivée rattachés à la case
  la plus proche (`CIRCUIT_END_RADIUS` à l'horizontale, `CIRCUIT_END_DY` en hauteur) ; pour une même paire de cases, le
  plus court gagne. Console : `[Nav] circuit <nom> : entrée → sortie, durée, vitesse`, ou `… écarté : raison`.
- **Coût** : `max(durée × RUN_SPEED, distance à vol d'oiseau) + CIRCUIT_COST_EXTRA`. Plancher à la longueur : un
  circuit à 300 studs/s coûterait 10 fois moins que sa longueur et l'A* ne développerait pas sa case d'entrée (même
  piège que les vagues de Radoub).
- **Fin du trajet** : vitesse horizontale rendue au bot bornée à sa vitesse de course (le joueur se pose parfois à
  100-200 studs/s ; un bot rendu à cette vitesse glisserait au-delà d'une plateforme étroite).
- **Sens unique**, pas d'inversion automatique.

**Deux sources de runs.**
- **Parties F8** (`MatchRecorder`, #582), jouées sur la map dans le jeu publié — c'est ce que l'utilisateur fournit.
  `lune run tools/bots/matchrec_circuits.luau <plan.txt> src/server/bots/circuits/<Map>.luau <journal> …` réécrit le
  fichier et affiche le bilan (candidats, écartés et raisons, circuits gardés, composantes gardées avant/après,
  plateformes encore sans aller ou sans retour). Méthode (`tools/bots/MatchCircuits`, testé) : piste de caméra du joueur
  (racine à 30 Hz), pieds = racine − 4,76 (mesuré sur les relevés posés), tronçons coupés aux trous et aux morts puis
  rééchantillonnés à 64 Hz ; contact = pieds sur une case du plan **d'une vraie plateforme** (`isLanding` : composante
  d'au moins 20 cases, 5 colonnes voisines sur 8 à la même hauteur) ; un circuit va du dernier contact d'un séjour sur
  une composante au contact le plus lent du séjour suivant ; gardé s'il part d'une composante que les bots atteignent
  (gardée, d'apparition, ou atteinte par le plan et les circuits déjà gardés), au plus 2 par paire de composantes.
  `<plan.txt>` : plan réduit exporté de Studio (playtest sur la map) :
  `ServerStorage.NavDebugQuery:Invoke("export", 34999, "envoyer")` pendant que `lune run tools/bots/plan_receive.luau
  <plan.txt>` écoute (port 34999). Celui de Ski2 : `worktrees/.briefs/696/plan_ski2.txt` (hors dépôt).
- **Enregistreur F7** (Studio) : attribut joueur `DebugCircuit` = nom, F7 lance, F7 arrête (debout au milieu d'une
  plateforme au départ et à l'arrivée). Le serveur (`CircuitRecorder`) rogne, vérifie (départ sur une case gardée ou
  l'arrivée d'un circuit déjà accepté ; arrivée sur une case du plan) et range l'entrée dans
  `ServerStorage.BotCircuitRecords.<Map>.<nom>` (`_tous` les cumule) : à lire avant d'arrêter le playtest et à
  recopier dans le fichier de la map. Bandeau « ACCEPTÉ … » en vert ou « REFUSÉ : raison » en rouge.

**Ski2** (13/12/2026, 2 parties F8 de l'utilisateur, 211 et 297 s) : 45 tronçons, 35 circuits (1,3 à 34 s, 153 à
302 studs/s), 530 Ko de données. Cases gardées **112 → 3 487** ; plateformes gardées : toit de la salle, palier et
fond du puits nord, sommet de la tour nord, couloir est (pied de l'ascenseur), palier de l'ascenseur, pads,
plateforme centrale Y 123. Pas encore couverts (runs à enregistrer) : grand sol du sud-est (Y 32), ouest sous le grand
rail, centre sous la première rampe, sud-ouest (aller seulement). Plan construit en 6,3 s (6,5 s sans circuit).
Mesure (Studio, 5 bots passifs envers le joueur, 180 s ; « sans circuit » = `CIRCUIT_ENABLED = false`, même plan que
`main` sur Ski2 : la salle d'apparition n'a aucune arête sortante) :

| | Sans circuit (= `main`) | Avec circuits |
|---|---|---|
| Temps des bots hors de la salle d'apparition | 0 % | 95 % |
| Bots encore dans la salle 10 s après leur apparition | 22 (sur 76 vies) | 0 (sur 26 ; sortie en 3,1 s au plus) |
| Destinations atteintes | 179 (dans la salle) | 61 |
| Circuits finis | — | 51 (13 circuits différents) ; ~52 % du temps des bots en circuit |
| Morts par chute en circuit ou dans les 3 s qui suivent | — | 0 (9 morts en trajet, toutes par tir) |
| Arêtes ratées | 0 | 0 |

Dizzy et Radoub : aucun fichier de circuits ; 29 555 et 28 481 cases gardées, égales à la composante de l'apparition
(ancienne règle).

## Suivi de chemin

`BotNavigator` (un par bot vivant) : destination tirée au hasard parmi les points (la note dynamique et les états
viennent avec #141), chemin A* de case en case (`NavRules.findPath`, coût pondéré par type d'arête), puis à chaque tick :
- cible = la case la plus lointaine qu'on rejoint en ligne droite (`NavRules.lookAhead`, arêtes de marche seulement) ;
- saut quand le rebord (milieu de l'arête) est à moins de `vitesse × NAV_JUMP_LEAD_TIME` + rayon ; en l'air, il ne vise
  sa cible que sur une arête de saut, de descente ou d'échelle (sinon pas d'air control hors bunny hop, cf. ci-dessous ;
  le surf n'est pas simulé). Descente visée depuis #142 : sans elle, un bot qui sautait du toit sur la corniche T de
  Dizzy (35 studs plus bas, 16 de large) gardait sa vitesse de course et la dépassait, dans le vide ;
- échelle : dans le volume, vitesse de `LadderRules.climbVelocity` en poussant vers le mur, comme le joueur ;
- gêne : sans se rapprocher de sa cible pendant `NAV_STUCK_TIME`, nouveau chemin ; après `NAV_MAX_REPATH` essais sur
  la même case, l'arête est écartée `NAV_BAN_TIME` s pour ce bot (warn `[Nav] arête … ratée`) et il change de
  destination ; tombé sous le trajet, il repart de là où il est.

Mesure (5 bots, 2 min 30) : 33 destinations atteintes, 0 arête ratée, 23 descentes, 9 sauts, 13 échelles franchis.

**La recherche de chemin est étalée sur plusieurs ticks (#145).** Sur Dizzy (29 000 cases), un A* complet coûtait
80 à 150 ms dans Studio : un pic de frame serveur à chaque nouvelle destination. `NavRules.newSearch` rend une recherche
reprenable (`run(budget)` : `"running"`, `"found"` ou `"none"`), que `BotNavigator._plan` fait avancer de
`NAV_SEARCH_BUDGET` cases par tick ; le bot attend sur place tant qu'elle court (de 1 à quelques ticks en général).
`NAV_PATH_WEIGHT` (2) pondère l'heuristique : bien moins de cases explorées, pour un chemin au plus 2 fois plus long
que l'optimal. `NavRules.findPath` reste la version d'une traite (tests, outils). Ne pas rappeler `findPath` depuis
le jeu : il fige la frame.

## Bunny hop et air strafe (#151)

Réglages `BHOP_*` de `BotConfig`, règles pures dans `BotRules` (strafe, vitesse visée) et `NavRules` (largeur,
portion de marche, avancée, virages). Le bot ne cherche pas de lignes droites : comme un joueur, il **tourne en
l'air** en strafant, et ne ralentit que pour les virages trop serrés pour sa vitesse.
- **Largeur de passage** (`NavRules.clearance`, au démarrage) : pas de marche jusqu'à la case de bord la plus proche
  (bord = moins de 8 voisines à pied : mur ou vide à côté). Les cases de bord coûtent plus à la recherche de chemin
  (`NAV_BORDER_COST`) : les chemins passent au milieu des passages au lieu de raser les murs.
- **Portion de marche** (`walkStretchEnd`) : jusqu'au prochain saut, échelle, descente de rebord ou à la destination
  (pentes et marches se survolent). Une série commence (tirage `BHOP_CHANCE` par portion) s'il reste au moins
  `BHOP_MIN_RUN` studs, et ressaute à chaque atterrissage, sans friction, tant que le saut suivant tient dans ce qui
  reste (`keepBhopping`). Sinon atterrissage normal. `BotNavigator:setBhopAllowed(false)` la coupe (états de #141).
- **Avancée** : en l'air, les cases passent selon l'avancée le long du chemin (`advanceAlong`, hauteur ignorée).
- **Poursuite** : il vise le point du chemin à `vitesse × BHOP_LOOK_TIME` devant (`pointAlong`), décalé de
  ±`BHOP_ZIGZAG_ANGLE` d'un saut à l'autre.
- **Vitesse visée** (`bhopTargetSpeed`) : au plus `BHOP_MAX_SPEED`, la vitesse des virages à `vitesse ×
  BHOP_BRAKE_TIME` devant (`cornerSpeed` : rayon mesuré sur `BHOP_CURVE_CELLS` cases, agrandi d'une part de la
  largeur, vitesse `√(2·L·R/dt) × BHOP_TURN_SAFETY`, `BHOP_NARROW_SPEED` le long d'un bord), et assez lente pour que
  la fin du saut et le suivant tiennent dans la portion. `BotRules.airStrafe` la tient : gain sous la vitesse visée,
  **freinage en l'air** au-dessus (viser à l'opposé de la vitesse retire jusqu'à `AIR_ACCEL·w·dt` par tick, `w` dosé
  pour perdre juste l'excès), plané ou virage sans gain (angle `acos(−L/|v|)`) à la vitesse visée.
- **Regard** : suit la vitesse (comme la caméra d'un joueur qui strafe), à `NAV_TURN_RATE`.
- Imperfections : `BHOP_STRAFE_NOISE` (écart à l'angle optimal), `BHOP_MISS_CHANCE` (saut en retard, avec friction).

Mesure sur Dizzy (09/11/2026, 5 bots, ~12 min) : 109 séries, 639 sauts (~6 par série), 90 studs/s au plus d'après
le bilan (pointes à ~100 mesurées par position), 67 destinations, 2 arêtes ratées (3 en 2 min 30 bhop coupé : arêtes
connues du plan, dont la marche en (1930, 69, −184)). Ce qui borne la vitesse visée : fin de portion ~55 %, plafond
~16 %, virages ~14 %, bord ~9 % ; les destinations tirées au hasard sont proches, les états de #141 changeront ça.
Une chute hors de la map (Y −94) vue une fois, non reproduite en 7 min 30 de capture.

## Comportement (#141)

`BotBrain` (un par bot vivant, appelé avant `BotMotion` à chaque Heartbeat), règles pures dans `BotBehaviorRules`,
réglages dans `BotConfig` (section « Comportement »). Il commande le suivi de chemin (`chooseDestination`,
`onArrive`, `setDestination`) et le regard de `BotMotion` (`gaze`).
- **Perception** (tous les `PERCEPTION_INTERVAL`) : un autre participant en vie est vu s'il est dans `VIEW_FOV` (100°)
  autour du regard, à moins de `VIEW_RANGE`, et si un rayon des yeux vers sa tête ou son torse n'est coupé que par
  lui (murs d'air et grillages ignorés, comme par son tir : `MapGeometry.bulletTransparent`, #292). Cible : un humain à moins de `HUMAN_PREF_RANGE` plutôt qu'un bot, puis la plus
  proche (cf. « Combat »).
- **Ouïe** : `BotManager.hearShot` (appelé par `relayShot` d'`init.server` pour un tir au fusil d'un joueur accepté par
  le serveur, remote `ShotFired`, #156 ; et par `BotBrain` pour les tirs des bots). Un coup de couteau ne s'entend pas,
  ni un tir écarté du relais (cadence, equip : cf. `docs/anticheat.md` « Relais des tirs »). À moins de `HEARING_RADIUS` (200), position faussée d'au plus `HEARING_FUZZ` (20 %) de la distance.
  Pas (#146) : `BotManager.hearFootstep` (appelé par `FootstepService` pour chaque pas ou atterrissage d'un joueur
  ou d'un bot), même tri à la portée des pas des joueurs (`FootstepRules.RANGE`, 140) ; compté dans « tirs entendus »
  du bilan `[Bots]`.
- **Mémoire** : dernière position vue ou entendue par cible, oubliée après `MEMORY_TIME`.
- **États** (`nextState`) : combattre (cible vue) > se replacer (après un kill, ou touché sous `REPLACE_HEALTH` en
  combat) > enquêter (contact pas encore fouillé : dernière position, puis `INVESTIGATE_POINTS` points voisins) >
  chercher (note dynamique : note fixe, passage récent, autres bots, distance, hasard ; à l'arrivée, angle tenu avec
  `HOLD_CHANCE`, regard vers un point visible lointain, liste `visible` des points calculée par `NavBuilder`).
- **Biais vers les humains** : sans contact depuis `BIAS_DELAY` (15 s), bonus aux points proches d'une zone décalée
  de `BIAS_SPREAD` autour de l'humain le plus proche.
- **Combat sans poursuite** (choix de l'utilisateur) : le bot garde sa destination et son bhop. Il se tourne vers la
  cible (`COMBAT_TURN_RATE`), tire après `REACTION_TIME` + `COMBAT_AIM_TIME` (cf. « Combat »), puis rend son regard
  à sa course pendant `COMBAT_COOLDOWN`. En l'air, la visée coupe le gain d'air strafe mais pas le cap : virage sans gain
  vers son chemin (`BotRules.aimingAirStrafe`, #595). Sans air control du tout, il filait tout droit et tombait du quai
  de Radoub dans la forme (13 chutes sur 14 en combat avant ; 8 en 241 s après, contre 14 en 205 s).

Mesure (09/11/2026, 5 bots + 1 joueur immobile, 2 min) : 24 combats, 7 enquêtes, 281 sauts de bhop, 0 arête ratée.

## Combat (#143)

Règles pures dans `BotCombatRules`, armes dans `BotArsenal` (une par bot vivant), réglages dans `BotConfig` (section
« Combat » : c'est là que se règle la difficulté, un seul niveau).
- **Jamais d'arrêt** (choix de l'utilisateur) : en l'air comme au sol, le bot se tourne vers la cible, tire et reprend
  sa trajectoire, comme un joueur. Pas de pas de côté ni de poursuite ajoutés pour le duel.
- **Tir** : seulement sur une cible vue à ce regard (champ de vision et ligne de vue de #141), après `REACTION_TIME` +
  `COMBAT_AIM_TIME`, une fois son **cap réel** à moins de `FIRE_YAW_TOLERANCE` de la cible (le regard tourne à
  `COMBAT_TURN_RATE`, jamais de visée instantanée), et à moins de `FIRE_RANGE`. Le rayon part des yeux selon ce cap
  (`aimDirection`), visé au haut du torse, écarté dans un cône de `spread` (`scatter`).
- **Dispersion** : `AIM_SPREAD` + `AIM_SPREAD_SPEED` × vitesse de la cible (estimée entre deux regards, la racine
  étant ancrée), plafonnée à `AIM_SPREAD_MAX`. **Aucun malus selon la vitesse du bot**, ni en l'air ni en bhop :
  un joueur n'en a pas (choix de l'utilisateur).
- **Validation** : la touche passe par `Validator.authorizeHitscan` / `authorizeMelee` (arme en main, portée,
  cadence) puis le même `applyHit` qu'un joueur (`deps.hitscan`, `deps.melee` de `BotManager`) : dégâts par zone,
  kill feed, mort, ragdoll, caméra du tué. Le hitmarker n'est envoyé qu'à un tireur joueur. Chaque tir au fusil passe
  aussi par le relais des joueurs (`relayShot`, `onFire` de `BotArsenal`) : son chez les joueurs et recul de l'arme 3P
  (#215), jamais refusé ni inscrit au registre pour un bot (`BotArsenal` tient sa cadence, `docs/anticheat.md` « Tirs comptés et
  touches rattachées »). Le coup de couteau pose son recul 3P dans `BotArsenal.fire`.
- **Armes** : AWP en main, couteau dans le sac `BotBag` du bot, rangé hors du Workspace (`ReplicatedStorage.BotBags`, #607 :
  répliqué une fois, sortir une arme n'est qu'un changement de parent). Couteau sorti sous `KNIFE_RANGE`, fusil
  repris au-delà de `KNIFE_DROP_RANGE`. Temps de sortie et cadence de `WeaponConfig` (ni chargeur ni rechargement : un bot tire sans
  limite de balles) ; vitesse de course selon l'arme (`BotMotion:setWeapon`).
- **Coup de couteau** (#706) : pas les conditions du tir à l'AWP. Cap toléré = largeur du corps de la cible vue à sa
  distance (`BotCombatRules.yawTolerance`, `KNIFE_BODY_RADIUS`, comme `ShotRules.MELEE_BODY_RADIUS` des joueurs) au lieu
  des 2° de `FIRE_YAW_TOLERANCE` ; coup dès `REACTION_TIME` passé, regard gardé sur la cible, sans `COMBAT_AIM_TIME` ni
  la pause `COMBAT_COOLDOWN` (pensée pour la cadence de l'AWP) : la cadence de l'arme espace les coups
  (`combatGaze(…, melee)`). Piège : en bhop, un contact sous `KNIFE_RANGE` dure en général moins d'une seconde, souvent
  moins que la sortie du couteau (`EquipTime` 0,8 s, celle du joueur, non modifiée) ; avant #706, 60 % des frames
  couteau en main étaient retenues par la visée ou la pause de l'AWP, et la moitié des essais par le cap à 2°.
  Restent au contact : cible passée hors du champ de vision (`VIEW_FOV`) et couteau pas encore sorti.

Mesure #706 (16/12/2026, Studio, Dizzy, 4 bots passifs envers le joueur, tous renvoyés toutes les 1,5 s vers le même
point par `DebugBotsGoto`, compteurs temporaires) : avant, 10 sorties de couteau, 2 coups (dont une fenêtre de 25 s à
3 sorties et 0 coup) ; après, 8 sorties, 4 coups sur 175 s. Le nombre de contacts varie beaucoup d'une fenêtre à
l'autre (2 à 7 sorties par 100 s) : écart à confirmer sur plus de rounds. Le « 0 coup » de l'issue valait pour un round :
le code d'avant frappait parfois (bilan `[Bots]` : 1 et 2 coups hors fenêtres de mesure).
- **Délai de grâce** : `SpawnManager.place` pose l'attribut serveur `SpawnedAt` (os.clock) sur tout personnage ; un
  bot ne tire pas sur un participant apparu depuis moins de `SPAWN_GRACE` (4 s). Depuis #288, tout
  personnage est aussi protégé `GameConfig.SPAWN_PROTECTION` (2 s, `ForceField`) jusqu'à son premier tir : la grâce
  des bots reste plus longue et couvre aussi un joueur qui tire tôt.
  Son temps de réaction et de visée ne court qu'à partir de la fin de ce délai (`BotCombatRules.reactionStart`,
  #298) : il peut se tourner vers la cible pendant la grâce, mais le tir part au plus tôt `REACTION_TIME` +
  `COMBAT_AIM_TIME` après sa fin. Une cible qui réapparaît (nouveau `SpawnedAt`) est traitée comme une nouvelle cible.
- **Cible** : un humain hors délai de grâce à moins de `HUMAN_PREF_RANGE` passe avant un bot ; au-delà, ou
  pendant sa grâce, la cible la plus proche l'emporte (`pickTarget` de #141, borné par #298). La cible déjà visée
  est comptée `HUMAN_PREF_MARGIN` studs plus proche (seuil et distances) : sans cette marge, un humain au seuil, ou
  deux cibles à distances presque égales, faisaient changer de cible à chaque regard, et chaque changement relance le
  temps de réaction (le bot ne tirait plus). Les bots se tirent dessus. `graceHolds` du bilan compte les frames
  (Heartbeat) où un bot vise une cible encore dans sa grâce.

Mesure #298 (13/11/2026, Studio, 5 bots, un round de 300 s par cas, joueur seul humain) :

| Cas | Vies | Mortes entre 4,0 et 4,5 s | Vie moyenne | Tirs / touches / kills | `graceHolds` | Kills bot→joueur / bot→bot | Tueur à plus de 100 studs |
|---|---|---|---|---|---|---|---|
| Avant, immobile | 26 | 10 (38 %) | 7,9 s | 287 / 135 / 115 | 7 755 (tirs retenus) | 26 / 82 | non relevé |
| Après (a318ecc), immobile | 28 | 0 | 7,8 s | 234 / 130 / 115 | 0 (tirs retenus) | 28 / 89 | non relevé |
| Après (final), immobile | 31 | 0 | 7,2 s | 251 / 132 / 120 | 12 078 (frames de visée) | 31 / 94 | 5 sur 31 |
| Avant, mobile | 25 | 8 (32 %) | 9,4 s | 255 / 127 / 112 | 5 572 (tirs retenus) | 24 / 90 | 7 sur 24 |
| Après (a318ecc), mobile | 21 | 0 | 11,7 s | 275 / 115 / 100 | 0 (tirs retenus) | 21 / 83 | 2 sur 21 |
| Après (final), mobile | 21 | 0 | 10,9 s | 257 / 134 / 118 | 12 462 (frames de visée) | 21 / 100 | 3 sur 21 |

« a318ecc » : réaction après la grâce et seuil seuls ; « final » : avec la marge `HUMAN_PREF_MARGIN` et la perte de
préférence pendant la grâce. `graceHolds` a changé de sens entre les deux (tirs retenus, puis frames de visée).
Joueur mobile : allers-retours avant/arrière avec strafes et sauts (input simulé), sans visée ni tir.

Lecture : la mort à la fin exacte de la grâce disparaît (0 vie entre 4,0 et 4,5 s, contre 32 à 38 %), mais un
joueur **immobile** vu dès son apparition meurt toujours, `REACTION_TIME` + `COMBAT_AIM_TIME` plus tard (11 vies
sur 31 entre 4,87 et 4,98 s) : la grâce ne protège pas d'un bot qui regarde déjà le point d'apparition, c'est le
rôle de la protection côté joueur (#288). La vie moyenne ne change guère (un round par cas : l'écart est dans le
bruit). La part des kills sur le joueur reste proche de 1 sur 5 (une cible parmi cinq) avant comme après : la
convergence des 5 bots sur le joueur n'apparaît pas dans ce chiffre. Seuil de 100 studs : la plupart des kills sur
le joueur partent de moins de 100 studs (médiane ~50) ; au-delà, l'humain n'est plus qu'une cible parmi d'autres.

Mesure (09/11/2026, 5 bots + 1 joueur immobile au sol, 1 min) : 40 tirs, 23 touches, 22 kills (le joueur immobile
est tué environ toutes les 7 s une fois son délai de grâce passé), 0 coup de couteau (les bots ne poursuivent pas).

## Population (#144)

Règles pures dans `BotPopulationRules`, appliquées par `BotManager` (`adjustPopulation`, toutes les
`POPULATION_INTERVAL` s). Réglages `TARGET_POPULATION` (8, #369), `MAX_BOTS` (7), `POPULATION_DUEL_TIME` (4 s).
- **Bots voulus** = `TARGET_POPULATION` − joueurs connectés, borné à `MAX_BOTS` ; aucun sans joueur. Ils apparaissent
  dès que le round est actif (un joueur a cliqué Play).
- **Retrait** à l'arrivée d'un joueur, **un bot par passage** : d'abord un bot hors du jeu (mort), sinon le vivant le plus
  longtemps sans contact avec une cible. Jamais un bot « en duel » (état combattre, ou contact depuis moins de
  `POPULATION_DUEL_TIME` s) : si tous le sont, le retrait est reporté au passage suivant. `lastContact` compte aussi un
  tir entendu, donc un bot qui vient d'entendre un tir est protégé quelques secondes (prudent, pas gênant).
- Noms : liste fixe `BotConfig.NAMES`, premier nom libre (préfixe `BOT` ajouté à l'affichage par `ParticipantRules`).
- **Tenues** (#521, #547, `BotRules.outfitTable`) : fixées par nom, calculées depuis le catalogue (rien à tenir à jour
  quand une tenue s'ajoute). Un nom sur deux reste en origine (2e, 4e…), donc le premier bot est habillé. Les autres
  prennent tour à tour la tenue au plus fort `poids / (portées + 1)` (`OUTFIT_WEIGHTS` par rareté). À égalité, la plus
  rare passe, ce qui laisse voir une légendaire quand il y a peu de tenues. Il y a au plus `OUTFIT_LEGENDARY_MAX`
  légendaires. Écarté : le hachage du nom modulo le nombre de tenues, qui redistribuait tout à chaque tenue ajoutée et
  ne laissait parfois aucun bot en origine.
- **DebugPlaytest** : `BotManager.setPaused(true)` pendant un run retire tous les bots (forcé, même en duel), rétablis
  à la fin (compteur, plusieurs runs possibles).

## Debug (Studio)

- `workspace:SetAttribute("DebugBots", 5)` : fixe le nombre de bots (un round doit être actif : un joueur a demandé à
  apparaître). `"+"` / `"-"` : un de plus / de moins (l'attribut est remplacé par le nombre obtenu), `0` : aucun,
  `nil` ou `"auto"` : retour à la population automatique. Un nombre fixé retire sans attendre la fin des duels.
- `workspace:SetAttribute("DebugBotsFreeze", true)` : fige les bots (ni mouvement ni tir), `false` ou `nil` les relâche. Valable
  aussi pour les bots ajoutés ensuite (`DebugBots`, population automatique) : `BotManager.add` lit l'attribut à la création.
- `workspace:SetAttribute("DebugBotsPassive", true)` : les bots se déplacent normalement mais ne tirent jamais sur un
  humain (`holdFire` de `BotCombatRules.canFire`, lu à chaque tir) ; les humains ne sont plus des cibles (`BotBrain._perceive`), ils combattent les autres bots ; une cible humaine déjà choisie reste sans tir (`holdFire`) jusqu'à ce qu'elle soit perdue. `false` ou
  `nil` rétablit le tir. S'applique aux bots présents et ajoutés ensuite. Pour observer les déplacements sans être tué.
  Seule commande de bots active aussi dans le jeu publié (console F9 > Server du créateur ; un attribut de workspace
  ne se règle que côté serveur) : enregistrer un parcours de mesure sans mourir (#379, `docs/performance.md`).
- `workspace:SetAttribute("DebugBotsGoto", Vector3.new(x, y, z))` : tous les bots vont au point de passage le plus
  proche (corniches de Dizzy : `(1730, 70.5, -350)` côté T, `(2268, 70.5, -170)` côté CT, plateformes
  `(1895, 70.5, -412)` et `(2110, 70.5, -115)`). Ordre prioritaire (`BotNavigator.pinDestination`) : enquête et repli
  ne le changent pas ; le comportement reprend la main à l'arrivée, ou si la destination devient injoignable (arête
  écartée). Remettre `nil` avant de renvoyer au même endroit (même valeur : pas de signal).
- `workspace:SetAttribute("DebugNav", true)` : points (couleur du rouge au vert et étiquette = numéro, type, note),
  arêtes entre points (gris marche, bleu descente, orange saut, vert échelle ; trait court = sens unique), trajet
  simulé de chaque arête de rampe en violet et trajet de chaque circuit enregistré en cyan (boule à l'entrée), chemin
  restant de chaque bot en jaune, au-dessus de chaque bot son état, sa destination et sa cible (blanc chercher,
  jaune enquêter, rouge combattre, bleu se replacer), trait rouge vers la cible en combat. `"cases"` : en plus chaque case (vert gardée, rouge écartée), lourd (~40 000 pièces).
- Console : `[Nav] Dizzy : …` à la fin de la construction (durée par phase), `[Nav] bilan` et `[Bots] bilan`
  (combats, tirs, touches et kills, coups de couteau, visées retenues par le délai de grâce, tirs entendus, enquêtes,
  replis, angles tenus, destinations biaisées) toutes les 30 s. Avec des circuits (#696) : `[Nav] circuits empruntés :
  nom n, …` et `[Nav] morts pendant un trajet rejoué ou juste après : n, dont n chutes` (warn par mort, position).
  Pendant un trajet rejoué, la racine du bot porte l'attribut `NavRide` (nom du circuit, ou `"rampe"`) : mesures depuis
  le MCP (temps en circuit, bots sortis de la salle).
- `ServerStorage.NavDebugQuery:Invoke("plateformes")` : groupes de cases non gardées (20 et plus), centre, hauteur,
  aller et retour depuis les cases gardées ; `:Invoke("export", n)` : page n du plan réduit (cases, composantes,
  arêtes entre composantes), `:Invoke("export", port, "envoyer")` : tout le plan en HTTP vers localhost:`port` (le MCP
  n'a pas le droit au HTTP, le script du jeu si ; cf. « Circuits enregistrés »).
- `workspace:SetAttribute("PerfServer", true)` : sonde de coût du serveur, une ligne `[Perf] SRV` toutes les 10 s
  (méthode et lecture : `docs/performance.md`).
- Le playtest démarre sans round : le lancer par le helper `DebugPlaytest` (joueur apparu par le vrai client, round
  lancé ; les bots sont retirés pendant le run et rétablis à la fin), pas par `RequestSpawn:FireServer()` : le client
  resterait sur le menu et enverrait des positions non physiques (cf. `CLAUDE.md`, piège du `require` depuis le MCP :
  `docs/architecture.md`).

## Pièges

- **Un état de debug doit aussi s'appliquer à la création.** Un attribut Studio qui ne touche que les bots présents au
  changement (`applyDebugFreeze`) laisse les bots ajoutés ensuite (population automatique, `DebugBots`) agir
  normalement : un bot « figé » a ainsi tué le joueur (#244). `BotManager.add` initialise `frozen` depuis l'attribut,
  et le mode passif est une valeur lue à chaque tir, donc sans état par bot.
- **Un rebord bas n'est pas une marche.** `NavRules.stepKind` classe en « marche » toute différence de hauteur
  inférieure à `walkRise` (marche + pente de 46° sur la distance : 5,3 studs sur 4), donc aussi un rebord vertical de
  4 studs, que le balayage refuse ensuite. Les rebords sont donc cherchés dans une passe à part, sur toute colonne non
  rejointe à pied ; sans elle, le plan n'avait aucune arête de saut.
- Le temps affiché est surtout de l'attente entre frames : le calcul est découpé par tranches de `NAV_BUILD_BUDGET`.
  Le monter raccourcit la construction mais charge les frames serveur du début de partie.
- Les dessus des murs d'air (escaliers) sont de vraies cases : c'est là que marchent les joueurs.
- **Murs d'air : `Geometry.Clips`, pas `Clips`.** Le générateur range les murs d'air sous `Geometry` ; jusqu'à #292,
  `BotManager` et `NavBuilder` les cherchaient à la racine de la map (`nil`) : la vue des bots, les notes de vue et de
  couvert s'arrêtaient sur 666 murs invisibles. Murs d'air : `MapGeometry.clips` ; noms des dossiers de map lus par
  le code dans `MapGeometry`, contrôlés par `tools/rbxm/verify_place.luau` en CI.
- **Air strafe : alterner pendant le saut, pas d'un saut à l'autre.** Avec `AIR_SPEED_CAP` = 6, un strafe à 90°
  tourne la vitesse d'environ 11° par tick à 30 studs/s : tenir un côté tout un saut fait une spirale. Le côté suit
  l'écart au cap à chaque tick, et le zigzag visible vient du cap visé décalé d'un saut à l'autre.
- **La fenêtre de gain est étroite** : le strafe ne fait gagner que si |v|·cos θ < L, soit ±asin(L/|v|) autour de 90°
  (±11° à 30, ±8° à 45). Au-delà il freine. Un bruit d'angle en degrés fixes (15°) faisait perdre de la vitesse :
  `BHOP_STRAFE_NOISE` est une part de cette fenêtre.
- **Pas de lignes droites.** Première version : bhop seulement si le saut suivant tenait dans une ligne droite du
  chemin, sinon atterrissage avec friction. Les chemins A* en grille zigzaguent et Dizzy a peu de longues lignes :
  ~2 sauts par série, 43 studs/s au plus. Le strafe fait tourner en gagnant de la vitesse (rayon ≈ |v|²·dt / L,
  26 studs à 100), et le freinage en l'air est presque instantané : suivre le chemin courbe à une vitesse réglée par
  ses virages suffit. Une portion qui s'arrêtait à chaque montée de plus d'une marche bridait encore les séries.
- **Une cible qui sort du champ n'est pas perdue.** En rendant son regard à sa course après un tir, le bot sort sa
  cible de son champ : la lâcher aussitôt relançait le temps de réaction et une enquête sur sa dernière position à
  chaque tir (45 combats et 44 enquêtes en 30 s, une poursuite de fait). Elle reste en tête `TARGET_KEEP_TIME`
  (regard vers sa dernière position vue, pas de tir sans la revoir), et une cible perdue n'est fouillée qu'avec
  `LOST_CHASE_CHANCE` ; un tir entendu l'est toujours.
- Gain par saut : environ 36 × 44 ticks ≈ 1 600 de |v|² en strafe parfait, donc 6 sauts de 30 à 100, pas 3.
- **Tests Lune : `Vector3` est en simple précision.** Un angle recalculé par `acos` d'un produit scalaire d'unitaires
  s'écarte de ~1e-5° de la valeur exacte : comparer les angles à 1e-3 près, pas à 1e-6.
- **Simulation de rampe et personnages présents.** `RampSim` utilise le `CharacterMotor` du joueur, dont les requêtes
  n'excluent que le corps simulé : un joueur ou un bot debout sur une entrée de rampe pendant la construction du plan
  (les premières secondes du serveur) peut gêner un essai. Les `RAMP_TRIES` essais par sens limitent le risque ; si une
  arête manque au démarrage (`[Nav] rampe … : aucun trajet`), relancer le serveur.
- **Une corniche gardée ouvre aussi ses autres accès.** Rendre une corniche joignable par une rampe (et d'où l'on
  revient) rend aussi utilisables les descentes qui y mènent (toit → corniche de Dizzy, 35 studs). Sans air control sur
  les descentes, le bot gardait sa vitesse de course et dépassait la corniche (16 studs de large) : la descente vise
  désormais sa case en l'air, comme un saut.
- **Haut d'échelle : atteint les pieds dessus, pas avant (#595).** `LadderRules.climbVelocity` ne donne que de la
  vitesse verticale : le bot ne passe le rebord qu'en visant la case du haut en l'air, une fois sorti du volume. Avec la
  tolérance des marches (`NAV_REACH_DY`, 3 studs), une case du haut collée au mur était « atteinte » les pieds encore
  0,6 stud sous le rebord : le bot passait à la case suivante (marche, sans air control), arrêtait de grimper et
  retombait, en boucle (puits d'une variante d'échelle de Radoub : 4 chutes de suite). Sur une arête d'échelle, la case n'est atteinte qu'à
  `NAV_LADDER_TOP_DY` (0,5) sous elle (`NavRules.reached(foot, point, kind)`). Après correction : sortie du puits en 4,4 s.
- **Dessus d'un garde-corps : une case.** Un garde-corps de 3 studs du plan (4,2) se franchit d'un saut : son dessus
  est une case, voire un point de passage. Autour d'un trou (trappe d'une variante de Radoub, #595), un bot y montait
  puis retombait dedans : couvrir le dessus d'un volume `NavAvoid` (cf. « Zones à éviter »).
- **Circuit : une crête de rail n'est pas une plateforme (#696).** Premier découpage des parties F8 : tout contact avec
  une case comptait, y compris 3 cases de crête de rail effleurées en surfant ((-253, 106, 3556) sur Ski2). Deux
  circuits y arrivaient : posé là à faible vitesse, le bot glissait et tombait (3 chutes en 30 s, 5 bots).
  Un bout de circuit doit être sur une vraie plateforme (`MatchCircuits.isLanding`) ; 8 voisines sur 8 exigées
  écartait trop de bords (24 circuits au lieu de 35, pads et puits perdus), 5 sur 8 suffit.
- **Joueur posé ≠ vitesse verticale nulle.** Les sommets de saut du bhop (6,6 studs au-dessus du sol) et le surf à plat
  le long d'un rail ont aussi une vitesse verticale nulle : le contact se juge contre les cases du plan, pas contre la
  trajectoire seule. Le joueur ne s'arrête presque jamais : couper « entre deux arrêts » n'aurait gardé que la salle,
  les pads et le toit.
- **Salle d'apparition sans retour.** On ne revient dans la salle de Ski2 qu'en réapparaissant : la composante
  fortement connexe de l'apparition y restait la salle seule, quels que soient les circuits, d'où
  `NavRules.mainComponent`. Les bots qui y apparaissent en sortent par un circuit (case de départ hors des cases
  gardées : `nearestCell` ne filtre pas) ; la salle n'a plus de point de passage.
- **Atterrir au milieu, pas sur le rebord.** La première version visait la case la plus proche du point de chute : sur
  Dizzy, le rebord extérieur de la corniche CT (X 2278, 1 stud de large au-dessus du vide). Le bot y arrivait à sa
  vitesse de course vers l'extérieur et, le trajet fini, la friction ne l'arrêtait qu'au-delà : 2 chutes sur 4
  passages. `pickLanding` pénalise désormais les cases de bord (`RAMP_EDGE_PENALTY`) sans les interdire : une
  corniche étroite sous le point de chute reste préférée à un sol intérieur bien plus bas.
