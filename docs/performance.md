# Performance et saccades

## Les outils, et quand s'en servir

| Question | Outil |
|---|---|
| Le jeu tient-il ses FPS ? Est-ce le CPU, le GPU, la map ou nos scripts ? | overlay F3 (Studio et jeu publié) |
| Quel réglage de rendu coûte (ombres, Atmosphere, effets, translucides) ? | banc F4 (jeu publié de préférence) |
| Quelle frame saccade, et pourquoi ? | sonde `FrameProbe` (Studio) |
| Qu'est-ce qui coûte, à l'intérieur d'une frame lente ? | MicroProfiler (Ctrl+F6) : nos boucles y portent leur nom ; lu par le MCP : « Gel à la réapparition » |
| Où sont les lignes `[Perf]` d'une partie dans le jeu publié ? | journal `%LOCALAPPDATA%\Roblox\logs\*_Player_*_last.log` (« Gel à la réapparition ») |
| La mémoire grimpe-t-elle au fil des spawns et des rounds ? | relevés `[Perf] MEM` (console F9, client et serveur) |
| Combien la map coûte-t-elle (pièces, ombres, transparences) ? | `lune run tools/perf/audit_map.luau` (sans Studio) |
| Combien coûte le serveur (bots, round) ? Quelle frame serveur est lente ? | sonde serveur `PerfServer` (lignes `[Perf] SRV`, console F9 > Server) |
| Comment mesurer en mouvement (surf, bhop, combat), à parcours identique d'une version à l'autre ? | parcours rejoué (`PerfRecord` puis `PerfRun`, lignes `[Perf] RUN`) |
| Un écart entre deux versions est-il réel, ou du bruit ? | série de rejeux (`PerfRun = "Dizzy x5"`, ligne `[Perf] RUN … série`) |

Pour comparer deux postes : ouvrir l'overlay sur chacun et faire le même parcours dans le jeu publié, puis relever les
lignes `[Perf] BILAN` de la console F9 (onglet Log, filtre `[Perf]`). Le réglage graphique est dans la ligne : à
comparer à réglage égal (fixer la qualité à la main plutôt qu'« auto »).

## Overlay F3

`src/client/debug/PerfOverlay.luau`. Il s'ouvre et se ferme avec **F3** dans Studio, et dans le jeu publié pour le seul
créateur du jeu (`game.CreatorId`, jeu appartenant à un utilisateur ; un jeu de groupe ne l'a que dans Studio). Pour les
autres joueurs, rien n'est branché. Même effet par l'attribut joueur `PerfOverlay` (`true` ouvre, `false` ferme), utile
pour une mesure pilotée par le MCP Studio, dont la simulation de touches n'atteint pas le jeu :
`game.Players:GetPlayers()[1]:SetAttribute("PerfOverlay", true)` (contexte serveur, l'attribut est répliqué). Le texte est rafraîchi deux fois par seconde pour que l'overlay ne pèse pas sur la
mesure.

| Ligne | Lecture |
|---|---|
| `qualité`, résolution | réglage graphique du joueur (`auto` ou 1-10) et taille de la fenêtre |
| `FPS médian`, `p99`, `max` | sur les 600 dernières frames (environ 10 s) |
| `CPU rendu`, `GPU` | temps de préparation du rendu (CPU) et de dessin (GPU) d'une frame. Si le GPU dépasse 16 ms, c'est la scène qui limite (ombres, transparences, résolution) ; si c'est le CPU, ce sont les draw calls ou les scripts |
| `Heartbeat`, `Physique` | temps du pas Heartbeat (nos scripts compris) et de la simulation physique |
| `Draw calls`, `triangles` | scène et passe d'ombres séparées : une passe d'ombres proche de la scène signale des ombres à couper |
| `Instances`, `pièces` | totaux du jeu ; `mobiles` et `contacts` doivent rester proches de 0 (tout est ancré, le perso est déplacé par CFrame) |
| `Mémoire`, catégories | Mo par `Enum.DeveloperMemoryTag` (Lua, Instances, Textures, Pièces…). Le client publié ne suit pas la mémoire par catégorie (`Stats.MemoryTrackingEnabled` faux) : seul le total s'affiche. Lire une catégorie quand même écrit un warning par appel (22 000 en une session avant la correction) |
| `Scripts` | coût de nos boucles par frame (`PerfMarkers`) : ms/frame, appels/frame, max. **Plus d'un appel par frame pour une boucle signale une connexion branchée en double** (fuite au respawn, par exemple) |

Tant qu'il est ouvert, une ligne `[Perf] BILAN` résume toutes les 10 s FPS, p99, max, CPU/GPU, draw calls, mémoire, réglage
graphique et coût des scripts. À la fermeture, un dernier bilan est écrit.

## Sonde serveur `PerfServer` (#145)

`src/server/ServerPerf.luau`. Les repères `PerfMarkers` du serveur (`srv bots`, `srv round`…) ne sont chronométrés que
si `PerfMarkers.timing` est vrai ; l'overlay F3 ne le règle que sur le client. La sonde le règle sur le serveur :
`workspace:SetAttribute("PerfServer", true)` (`false` : dernier bilan puis arrêt). Toujours disponible, comme les
relevés mémoire du serveur : la console serveur n'est lisible que par les développeurs. Une ligne toutes les 10 s :

```
[Perf] SRV t=60s Heartbeat méd 28.2ms p99 57.9ms max 59.7ms | bots 5 (4 en jeu) | anti-triche 5 suivi(s) | mém … | scripts : srv bots 2.0ms×1.0 (max 7.8),
bots mouvement …, bots chemin …, bots cerveau …, srv round …
```

- `anti-triche N suivi(s)` : participants dont le `Validator` retient encore cadence, equip ou tirs récents
  (`Validator.trackedCount`). Il doit retomber quand les bots sont retirés (`DebugBots` à 0) : s'il ne redescend pas,
  une table indexée par participant fuit (#218, `docs/anticheat.md` « Retrait d'un participant »). Un `require` du
  Validator depuis `execute_luau` ne lit pas ces tables (autre instance des modules) : lire cette ligne.

- `Heartbeat méd/p99/max` : durée des frames serveur. Dans Studio, elle suit le client (même processus) : ne vaut que
  pour comparer deux versions.
- Repères des bots : `srv bots` (total) = `bots mouvement` (physique, **recherche de chemin comprise**) + `bots
  cerveau` (perception, état) + `bots préparation` (personnage suivant, pendant l'attente) + `bots apparition` (#607) ; `bots chemin` isole la recherche de chemin (appels par frame < 1 :
  une recherche étalée sur plusieurs ticks). `×N` = appels par frame, `(max …)` = pire appel en ms.
- Piège : le `max` dit ce qui fait la saccade, la moyenne non. Une moyenne de 2 ms cachait des pics de 150 ms.
- Méthode pour les bots : `workspace:SetAttribute("DebugBots", 5)`, la sonde, puis un run `DebugPlaytest` pour lancer
  la partie (le round démarre ; les bots, retirés pendant le run, reviennent à la fin), pas `RequestSpawn:FireServer()`
  (cf. `CLAUDE.md`) ; attendre 2 minutes de jeu après la fin du run.

## Coût de la population maximale de bots (#145, mesure du 2026-11-10)

Studio, Dizzy, 5 bots (`MAX_BOTS`), qualité 10, fenêtre de jeu 1291×647, joueur immobile, 2 min de jeu après
apparition, avec l'overlay F3 et la sonde `PerfServer`. Studio fait tourner client, serveur et éditeur dans un seul
processus : les chiffres en ms ne valent que pour comparer, le jugement final se fait dans le client publié.

| | Avant (A* complet) | Après (A* étalé, poids 2) |
|---|---|---|
| `srv bots` moyenne par frame | 2,0 à 4,5 ms | 1,8 à 3,5 ms |
| `srv bots` pire appel | 48 à 255 ms | 8 à 20 ms (28 ms à l'apparition des 5 bots) |
| `bots chemin` pire appel | 22 à 128 ms | 1,7 à 4 ms |
| `bots cerveau` moyenne / pire | 0,2 à 0,4 / 1 à 3 ms | idem |
| `Heartbeat` serveur méd / p99 | 28-34 / 59-107 ms | 27-38 / 55-81 ms |

- **Coût moyen des bots : environ 0,5 ms par bot et par frame** (mouvement 85 %, cerveau 12 %), soit 2 à 3,5 ms pour 5.
  La physique est celle du joueur (`CharacterMotor`, 64 Hz) : deux ticks par frame à 30 FPS, un à 60.
- Le `Heartbeat` serveur médian est le même **sans bot** en jeu (28,2 à 29 ms avant l'apparition) et avec 5 : les bots ne
  changent pas la cadence de Studio, qui est limitée par le rendu (GPU 23-30 ms dans cette petite fenêtre).
- **Pics corrigés** : à chaque nouvelle destination, `NavRules.findPath` explorait jusqu'aux 29 000 cases (80 à 150 ms
  dans Studio) ; voir `docs/bots.md` (« Suivi de chemin »). Le pic de 450 à 790 ms du `Heartbeat` à l'apparition du
  joueur est le chargement de son personnage (client), présent avant les bots.
- **Client** (overlay F3, avec 5 bots en jeu et leurs armes 3P) : `autres joueurs` 0,35 à 0,42 ms par frame, `armes 3P`
  0,25 à 0,40 ms, `tenue 3P` 0,15 à 0,2 ms (2 appels par frame : `PreAnimation` et `PreSimulation`, normal),
  `mouvement` 0,2 à 0,3 ms. Au total moins de 1,5 ms par frame pour les 5 bots, contre moins de 0,1 ms sans bot.
  FPS (34 à 35) et p99 (58 à 68 ms) identiques avec et sans bots dans Studio ; mémoire client stable (≈ +0 Mo entre
  les spawns, pas de fuite visible : Instances 73 086 à 73 287 d'un spawn à l'autre).
- Mémoire serveur : `Lua` autour de 30 à 45 Mo pendant les combats (apparitions et morts de bots), sans tendance.
- **Reste à faire dans le client publié** (le critère « aucune nouvelle saccade » ne se juge que là) : parcours de 2 à
  3 minutes avec 5 bots, overlay F3 ouvert, comparer `FPS médian`, `p99` et `max` des lignes `[Perf] BILAN` à ceux d'une
  partie sans bot (`DebugBots` = 0), même qualité fixée à la main.

### Passage à 7 bots (#369, mesure du 2026-11-15)

Studio, Dizzy, joueur immobile après un run `DebugPlaytest`, sonde `PerfServer`, même session : 2 min 20 à 5 bots
(`DebugBots` = 5), puis 2 min 20 à 7 (lignes de 10 s, hors la première de chaque palier, qui contient les apparitions).

| | 5 bots | 7 bots |
|---|---|---|
| `srv bots` moyenne par frame | 1,3 à 1,7 ms | 1,7 à 2,7 ms |
| `bots mouvement` / `bots cerveau` moyenne | 0,9 à 1,25 / 0,15 à 0,22 ms | 1,3 à 2,0 / 0,22 à 0,35 ms |
| `bots chemin` pire appel | 1,9 à 6,2 ms | 2,1 à 6,5 ms |
| `Heartbeat` serveur méd / p99 | 16,9 / 19 à 22 ms (une fois 38) | 16,9 / 19 à 25 ms |
| `Heartbeat` serveur max | 52 à 116 ms | 30 à 141 ms (une fois 282) |

- Coût moyen de 0,3 à 0,5 ms par bot : +0,6 à +1 ms par frame pour les 2 bots de plus, médiane du `Heartbeat`
  inchangée.
- Les pics du `max` (40 à 140 ms à 5 comme à 7 bots, 270 ms une fois à 7) viennent de `srv bots` **hors** de ses
  sous-repères (mouvement, chemin, cerveau tous sous 12 ms) : c'est l'apparition d'un bot (`BotManager`, construction
  du personnage), déjà là à 5 bots. Le coût d'une apparition ne change pas avec le nombre de bots, mais 7 bots meurent
  et réapparaissent plus souvent. Piste si ces pics gênent : préparer le personnage d'un bot à l'avance (réserve).

## Streaming désactivé (#88)

`Workspace.StreamingEnabled` vaut **false**, fixé dans `default.project.json` (avant, réglage de la place : activé, rayon
minimal 64 studs, `PauseOutsideLoadedArea`). Avec le streaming, le client ne charge la map qu'autour du personnage : en
surf rapide (200 studs/s et plus), il charge et décharge en continu pendant le mouvement, et le moteur peut mettre le
joueur en pause s'il sort de la zone chargée. Le gain se voit **dans Studio** (client, serveur et éditeur dans le même
processus) : en mouvement à qualité 10, p99 de 39 à 31 ms et max de 49-70 à 37 ms. Dans le client publié, le ressenti
n'a pas changé : le chargement n'y posait pas problème. Une map de la taille de Dizzy (16 000 pièces) se charge en
entier sans difficulté, et le mouvement (raycasts côté client) a besoin de toute la géométrie autour du joueur. Ne pas
le réactiver sans mesurer en mouvement, dans Studio et dans le client publié.

## Banc F4

`src/client/debug/PerfBench.luau`, mêmes droits que l'overlay (Studio, ou créateur du jeu publié). **F4** coupe les
leviers de rendu l'un après l'autre, sur le seul poste qui le lance :

- ombres du soleil ;
- `Atmosphere` ;
- effets actifs de `Lighting` (Bloom, SunRays…) ;
- pièces translucides de chaque dossier de la map (`LocalTransparencyModifier`).

Puis tout ensemble, et une référence de contrôle. Chaque phase dure 8 s (2 s de stabilisation, 6 s mesurées) et écrit
une ligne `[Perf] BANC` : GPU moyen (écart à la référence), p95, CPU moyen, durée médiane et p99 des frames. Tout est
rétabli à la fin ; rappuyer sur F4 annule après la phase en cours. Attribut joueur `PerfBench` = true : même effet,
pour un banc piloté par le MCP.

Conditions : **en jeu**, pas au menu (si le streaming était réactivé, la map n'y serait pas chargée : le banc le signale),
immobile, la fenêtre au premier plan du début à la fin. Une phase pendant laquelle la fenêtre a perdu le focus est
marquée `INVALIDE` : dans Studio, quitter la fenêtre pour écrire ailleurs suffit à fausser le banc (GPU à 0, 15 FPS).
Les écarts de moins de 2 ms entre phases sont du bruit, d'où la référence de contrôle en fin de banc.

## Parcours rejoué (#379)

Les mesures pilotées par le MCP se faisaient joueur immobile : la simulation de touches du MCP n'atteint pas le jeu.
Un parcours joué une fois à la main est enregistré, puis rejoué tel quel autant de fois que voulu, dans Studio ou dans
le client publié. Mêmes droits que l'overlay F3 (Studio, ou créateur du jeu publié).

**Principe.** Le mouvement ne lit ses commandes qu'à deux endroits : `InputModule` (touches, saut, accroupi, marche,
rechargement) et les angles de `FPSCamera`. Depuis le tick fixe (#96), les mêmes entrées par tick donnent la même
trajectoire, quel que soit le FPS. L'enregistreur note donc les entrées de chaque tick (1/64 s), pas des positions ; le
rejeu les réinjecte au début de chaque tick (`MovementController.setTickHook`), clavier et souris ignorés
(`InputModule.setVirtual`, `FPSCamera.setScripted`). La physique n'est pas touchée.

- Fichiers : `src/client/debug/PerfRecorder.luau`, `src/client/debug/PerfReplay.luau`, règles et format testés dans
  `src/shared/PerfRouteRules.luau`, pistes dans `src/client/debug/routes/<Nom>.luau`, extraction par
  `tools/perf/write_route.luau`.
- **Tir et visée tenus (#485)** : depuis #473, maintenir le clic répète le tir par `WeaponSystem` (Heartbeat), sans
  `Tool.Activated`. L'enregistreur note donc par tick `InputModule.isPointerHeld("fire"/"aim")` dans le masque des
  touches (bits 1024 et 2048), en plus des `Tool.Activated` (colonne `tirs`). Le rejeu les pose par la source
  virtuelle (`applyVirtual`) et appelle toujours `tool:Activate()` pour les `Tool.Activated` notés : un clic simple ne
  tire pas deux fois, `FireDelay` borne `WeaponSystem`. Une piste d'avant #485 n'a pas ces bits : rien n'est tenu, mais
  ses tirs tenus manquent (seul le premier est noté), à réenregistrer pour mesurer la charge des tirs.
- Une piste contient aussi un **point de contrôle par seconde** (position, vitesse), un à chaque réapparition
  (vitesse nulle : au premier tick du nouveau personnage, `getVelocity` rend encore celle du mort) et un à chaque saut
  de position de plus de `TELEPORT_JUMP` (16 studs) en un tick. Au rejeu, l'écart avec le point de contrôle est
  mesuré ; au-delà de `DRIFT_MAX` (4 studs), le joueur est replacé.
- Fidélité mesurée (15/11/2026, rejeu dans Studio, bots passifs) :
  - piste `Dizzy` actuelle (137 s, jouée dans le client publié avec `DebugBotsPassive`, aucune mort, jusqu'à
    176 studs/s) : écart moyen 0,45 puis 0,16 stud, 1 recalage sur deux rejeux ; 60 FPS, p99 26,3 puis 26,1 ms ;
  - première prise (232 s, bots qui tirent, 6 morts) : 18 recalages, écart moyen 11 studs. Les morts de la prise, les
    réapparitions mal marquées par l'ancien enregistreur et les pertes de vitesse d'un seul côté (contact avec un bot,
    tir reçu) font dériver. Entre deux de ces discontinuités, l'écart restait pourtant sous 0,05 stud.
  - Avec des bots qui tirent au rejeu, les morts du rejeu s'ajoutent (13 réapparitions sur un run de 232 s).
  Enregistrer donc avec `DebugBotsPassive`, et rejouer bots passifs pour comparer des versions entre elles.
- Replacement : le client demande au serveur (`PerfRouteTeleport`), qui pose la racine et repart la piste anti-triche
  de là, sans violation (`CharacterSync.teleport`, cf. `docs/anticheat.md`, D1). Le client attend la correction, puis
  reprend avec la vitesse du point de contrôle.
- Mort pendant le rejeu : à la réapparition, le rejeu reprend au point de contrôle suivant.

**Enregistrer** (dans le client publié de préférence : en playtest Studio, la souris traîne et le parcours est
pénible à jouer ; armer par F9 > Server, puis récupérer `%LOCALAPPDATA%\Roblox\logs\*_Player_*_last.log` sur le poste
qui a joué) :

1. Playtest lancé, partie lancée, bots à volonté (`workspace:SetAttribute("DebugBots", 5)`, Studio seulement). Pour
   ne pas mourir pendant la prise : `workspace:SetAttribute("DebugBotsPassive", true)` (Studio et jeu publié).
2. `game.Players:GetPlayers()[1]:SetAttribute("PerfRecord", "dizzy")` (contexte `Server` ou `Client`). Un bandeau
   « PARCOURS dizzy PRÊT · F7 ENREGISTRER » s'affiche.
3. F7, jouer le parcours (2 à 3 min : surf, bhop, combats, changements d'arme ; 5 min au plus), F7. La console écrit
   `[PerfRecord] STOP dizzy : … s, … ticks` et recopie la piste en lignes `[PerfRoute dizzy …]`.
4. Extraire, playtest arrêté ou non :
   `lune run tools/perf/write_route.luau "$LOCALAPPDATA/Roblox/logs" Dizzy [début_s] [fin_s]` (le dossier des
   journaux Roblox : la dernière prise complète de `dizzy` y est recollée), ou un fichier contenant la valeur de
   `Player.PerfRoutes.dizzy` (MCP, contexte `Client`) ou une copie de la console. L'outil écrit
   `src/client/debug/routes/Dizzy.luau`. La coupe recule le début au point de contrôle précédent.

Piège : c'est la prise **la plus récente** qui est recollée, même très courte (un double appui sur F7 fait une prise
de 1 s qui remplace la vraie). Pour en choisir une autre, ne garder que ses lignes, repérées par leur numéro de prise
(`[PerfRoute dizzy <numéro> i/n]`), dans un fichier passé à l'outil : `grep -a '\[PerfRoute dizzy <numéro> ' <journal>`.

F7 sert aussi à l'enregistreur des démos (`DebugClipRecorder`) : n'armer que l'un des deux.

Piège : le moteur marque F7 comme traitée (`gameProcessedEvent = true`) alors qu'aucune action du jeu n'y est liée
(constaté le 15/11/2026 dans un playtest Studio ; F3, F4 et les lettres arrivent non traitées). Un raccourci de debug ne
filtre donc pas sur `gameProcessed` : il écarte seulement la saisie de texte (`UserInputService:GetFocusedTextBox()`).

Piège : le journal de Studio coupe une ligne vers 950 caractères (la console de Studio la garde entière). Les lignes
`[PerfRoute …]` font donc 800 caractères de piste au plus (`PerfRouteRules.LOG_CHUNK`).

**Rejouer :**

- Studio (MCP, contexte `Server`) : `game.Players:GetPlayers()[1]:SetAttribute("PerfRun", "Dizzy")`. Le joueur est
  amené en partie s'il est au menu (chemin du bouton JOUER), replacé au départ, puis la piste joue. Pour relancer,
  changer la valeur (`"Dizzy 2"`) : seul le premier mot compte. `nil` interrompt.
- **Série** (#383) : `"Dizzy x5"` enchaîne 5 rejeux (20 au plus, 3 s de pause entre deux) et écrit à la fin une ligne
  `[Perf] RUN Dizzy série` : l'étendue de chaque valeur sur les rejeux valides. C'est la mesure du bruit, à refaire
  sur chaque version comparée. `nil` ou une nouvelle valeur interrompt la série et écrit l'étendue des rejeux finis.
  Pour relancer la même série, changer la suite (`"Dizzy x5 bis"`).
- Client publié : F9 > Server, `game.Players.<pseudo>:SetAttribute("PerfRun", "Dizzy")`, puis ne plus toucher
  clavier ni souris (ils sont ignorés jusqu'à la fin) et garder la fenêtre au premier plan.
- Pendant le rejeu, l'overlay F3 est ouvert (lignes `[Perf] BILAN`) ; la sonde serveur se règle à part.

**Lire le bilan** (#383). À la fin (ou à l'interruption), quatre lignes sur le run entier :

```
[Perf] RUN Dizzy fini 137/137s | FPS 51 p99 33.6ms max 55.7ms, 5 frames > 50ms | écart moy 0.27 max 8.47 studs
sur 136 contrôles, 2 recalages, 0 réapparitions | mém 2150 -> 2258 Mo
[Perf] RUN Dizzy rendu : CPU moy 16.7 max 52.5ms | GPU moy 17.7 max 54.0ms | draw moy 32 max 109, ombres moy 80
max 180 | tri moy 52k | qualité 10/10 1291x607 | 6594 frames
[Perf] RUN Dizzy scripts : total 1.133ms/frame | mouvement 0.359ms×1.0 (max 17.66), autres joueurs 0.310ms×1.0
(max 3.26), tenue 3P 0.170ms×2.0 (max 0.83), armes 3P 0.127ms×1.0 (max 0.76), …
[Perf] RUN Dizzy frames les plus lentes : t=4.1s 51ms (2242, 101, -260) ; t=19.9s 50ms (1853, 53, -250) ; …
```

- **Première ligne** : rythme sur les frames du rejeu, frames de plus de 50 ms, fidélité à la piste (écart aux points
  de contrôle, recalages, réapparitions) et mémoire totale du client. Beaucoup de recalages veulent dire que le rejeu
  ne suit plus la piste, et la charge mesurée n'est plus la même. Elle se termine par `| INVALIDE : …` si la fenêtre
  a perdu le focus pendant le run, ou si rien n'a été rendu (GPU nul : fenêtre en arrière-plan dès le départ) : ne
  rien conclure d'un tel run.
- **`rendu`** : CPU et GPU de rendu, draw calls (scène, passe d'ombres) et triangles relevés à chaque frame, moyenne et
  pire valeur ; réglage graphique et taille de la fenêtre, à tenir égaux d'une mesure à l'autre.
- **`scripts`** : coût de chaque repère `PerfMarkers` sur le run (ms par frame × appels par frame, pire appel), et leur
  total. **C'est la ligne qui compare deux versions dans Studio** : FPS, CPU et GPU y changent seuls (état lent,
  bilan #370).
- **`frames les plus lentes`** : les 8 pires frames, avec l'instant de la piste et la position du joueur (`(0, 0, 0)` :
  pas de personnage, le joueur est mort). Une frame lente au même instant d'un rejeu à l'autre vient du jeu ; ailleurs
  à chaque fois, c'est du bruit (Studio, bots).

Une série (`"Dizzy x5"`) ajoute l'étendue de chaque valeur sur ses rejeux valides :

```
[Perf] RUN Dizzy série : 5 rejeux finis, 5 valides | FPS 45 à 51 | p99 28.9 à 33.6 ms | max 52.1 à 398.3 ms | CPU 16.7
à 19.1 ms | GPU 17.7 à 19.3 ms | scripts total 1.063 à 1.152 ms/frame : mouvement 0.328 à 0.359, autres joueurs 0.294
à 0.318, tenue 3P 0.170 à 0.181, armes 3P 0.112 à 0.129, viewmodel 0.052 à 0.059, …
```

**Comparer deux versions.** Une série de 5 sur chacune, mêmes bots (`DebugBots`, `DebugBotsPassive`), même qualité,
même fenêtre. Un écart ne compte que si les deux étendues ne se recouvrent pas.

**Bruit mesuré le 2026-11-15** (Studio, Dizzy, 7 bots passifs, qualité 10, fenêtre 1291×607, série de 5 rejeux de
la branche de #383 partie de `main` à 99e0d52, Studio dans son état lent du début à la fin) :

| Valeur | Étendue sur 5 rejeux | Écart qui ne compte pas |
|---|---|---|
| Scripts, total | 1,063 à 1,152 ms par frame | moins de 0,1 ms (8 %) |
| `mouvement` | 0,328 à 0,359 ms | moins de 0,03 ms |
| `autres joueurs` | 0,294 à 0,318 ms | moins de 0,03 ms |
| `tenue 3P` | 0,170 à 0,181 ms | moins de 0,015 ms |
| `armes 3P` | 0,112 à 0,129 ms | moins de 0,02 ms |
| Draw calls scène / ombres (moyenne) | 32 à 33 / 78 à 84 | moins de 2 / moins de 6 |
| Triangles (moyenne) | 52 à 56k | moins de 4k |
| FPS médian, CPU et GPU de rendu | 45 à 51, 16,7 à 19,1 ms, 17,7 à 19,3 ms | ne comparent rien dans Studio (état lent) |
| p99 | 28,9 à 33,6 ms | moins de 5 ms |
| Frame la plus lente | 52 à 398 ms | ne compare rien (398 ms : une réapparition) |

- Les frames les plus lentes ne tombent pas au même endroit d'un rejeu à l'autre, sauf vers t=20 s (2 rejeux sur 5,
  45 à 72 ms) : dans Studio, elles viennent surtout du bruit. À refaire dans le client publié avant de chercher une
  cause dans le jeu.
- Le pire appel d'un repère varie beaucoup (`mouvement` : 1,7 à 17,7 ms) : un seul appel long suffit. À lire sur
  plusieurs rejeux, pas sur un.
- Avec `DebugBotsPassive`, les bots se battent entre eux (45 kills entre bots en 137 s) : leurs tirs, leurs morts et
  leurs réapparitions sont dans la charge mesurée. Seuls manquent les tirs reçus par le joueur et sa mort.
- Le joueur meurt quand même dans 2 rejeux sur 5 (une réapparition, cause non identifiée), et l'écart maximal prend
  toujours l'une de deux valeurs (8,47 ou 41,79 studs, comme dans #381) : la piste diverge au même endroit, de deux
  façons. Les points de contrôle rattrapent (1 à 3 recalages par rejeu).

**Protocole dans le client publié** (jamais lancé à ce jour : c'est là que la fluidité se juge). Jeu publié à jour,
en partie sur Dizzy, qualité 10 fixée à la main, plein écran 1080p :

1. F9 > Server : `workspace:SetAttribute("DebugBotsPassive", true)` puis `workspace:SetAttribute("PerfServer", true)`.
2. F9 > Server : `game.Players.<pseudo>:SetAttribute("PerfRun", "Dizzy x3")`. Fermer la console, ne plus toucher
   clavier ni souris, garder la fenêtre au premier plan pendant 7 min 30.
3. F9 > Log, filtre `[Perf] RUN` : relever les lignes des 3 rejeux et la ligne `série` (ou le fichier
   `%LOCALAPPDATA%\Roblox\logs\*_Player_*_last.log`). Onglet Server, filtre `[Perf] SRV` pour le serveur.
4. Attendu, d'après le bilan #88 (immobile) : 59 FPS, p99 vers 19 ms, GPU vers 8 ms, CPU de rendu vers 2 ms. Un p99
   ou un GPU nettement au-dessus en mouvement désigne ce que la mesure immobile ne voyait pas ; les frames les plus
   lentes qui reviennent au même instant dans les 3 rejeux disent où.
5. Qualité 1 à la main, puis `"Dizzy x3 bis"` (la valeur doit changer pour relancer) : même relevé.

**Limites :**

- Les bots ne sont pas déterministes : les combats, les morts et donc les réapparitions changent d'un rejeu à
  l'autre. Comparer plusieurs rejeux, pas un seul.
- Le buffer de saut (`CoyoteJump`) compte en temps réel (`tick()`), pas en ticks : un saut tamponné juste avant
  l'atterrissage peut différer au rejeu. Les points de contrôle rattrapent l'écart.
- Les angles de caméra changent à chaque tick (64 Hz), pas à chaque frame : au-delà de 64 FPS, la vue tourne par
  à-coups. Les alertes `ROTATION` de `FrameProbe` ne valent rien pendant un rejeu.
- Non rejoués : lunette et attaque secondaire (clic droit, lu par `WeaponSystem` directement). Le tir principal passe
  par `Tool:Activate()`, comme `DebugPlaytest`.

**Vérification du 2026-11-15** (Studio, Dizzy, piste synthétique de 8 s : marche, sauts, virage de 30 °/s, tirs et
changement d'arme) : deux rejeux donnent les mêmes positions au dix-millième de stud aux 8 relevés (une par seconde),
avec des frames différentes (p99 126 puis 69 ms, fenêtre sans le focus) et le second parti d'une réapparition. Un
point de contrôle volontairement faux déclenche un recalage (écart 55 studs) sans violation au journal anti-triche.

## Repères de scripts (`PerfMarkers`)

`src/shared/PerfMarkers.luau` : `PerfMarkers.wrap("nom", callback)` entoure un callback sans valeur de retour (Heartbeat,
RenderStepped, BindToRenderStep). Le repère est toujours posé (`debug.profilebegin`, coût négligeable si le profiler est
fermé), et il est chronométré seulement quand l'overlay est ouvert. Repères posés : `mouvement`, `caméra`, `viewmodel`,
`armes`, `armes 3P`, `tenue 3P` (sous `PreSimulation`), `menu 3D`, `curseur menu`, `autres joueurs`,
`touches`, `effets de tir`, `corps` (fondu des corps), `chat`, `caméra de mort` (client),
`srv round`, `srv bots` et ses sous-repères `bots mouvement`, `bots cerveau`, `bots chemin`, `bots préparation`,
`bots apparition` (#607) (serveur, sonde `PerfServer`). Toute nouvelle boucle par frame doit
passer par `wrap`. Les traitements d'un événement lourd portent aussi un repère (`wrap` accepte tout callback sans valeur
de retour ; appels par frame < 1) : `kill : corps` (`DeathRagdoll.spawn`), `kill : feed` (kill feed), `kill : scores`
(`RoundHUD.updateScores`). Le pire appel (`max`) de la ligne `[Perf] RUN … scripts` dit ce que coûte la frame du kill.

Piège (typage) : dans un module dont les fonctions s'appellent avant d'être définies (`RoundHUD.show` appelle
`RoundHUD.hideResult`, plus bas), une instruction ordinaire placée entre deux `function M.x` (comme
`local t = PerfMarkers.wrap(...)`) fait perdre à luau-lsp les fonctions définies après elle (`Key 'hideResult' not
found`). Déclarer la variable en haut et l'affecter après la dernière fonction.

Travaux longs étalés sur plusieurs frames (#605, `src/shared/SlicedWork.luau`) : `SlicedWork.slicer(nom, budget)` rend
la main (`task.wait`) une fois la tranche de la frame écoulée ; chaque tranche est repérée sous son nom dans le
MicroProfiler (repère refermé avant l'attente) et relevée par `PerfMarkers.record` (sonde serveur, overlay). Repères :
`nav plan` (construction d'un plan de bots, 8 ms par frame), `map copie` (copie et destruction d'une map rangée pour son
plan), `map géométrie` (liste des murs d'air et grillages d'une map, 1 ms par frame côté client comme serveur : `MapGeometry.PREPARE_BUDGET`). Repères
ponctuels : `srv échange map` (échange des maps entre deux rounds), `srv boîte map` (boîte d'une map, une fois par
map). Tout parcours d'une map entière (~20 000 pièces) passe par `SlicedWork.eachDescendant` (même ordre que
`GetDescendants`) avec un `step`, jamais par un `GetDescendants` d'une traite dans une frame de jeu.

Dans le MicroProfiler (Ctrl+F6, puis pause pour figer une frame lente), ces noms apparaissent sous `Heartbeat` ou
`RenderStep` (`mouvement`, `caméra` et `viewmodel` sont sous `RenderStep`, `tenue 3P` sous `PreAnimation` et
`PreSimulation`) : on voit si une frame lente vient de nos scripts ou du moteur (rendu, physique, GC).

## Gels de la rotation des maps (#605, mesure du 2026-11-25)

Studio, playtest solo (client et serveur dans le même processus, 67 ms par image au repos). Détail des plans des bots
dans `docs/maps.md` (« Plans sur copie »).

| Gel | Avant | Après |
|---|---|---|
| Map rangée prêtée au Workspace pour son plan (manche 1) | image client 185 ms, frame serveur 258 ms, map rendue chez les clients ~13 s | aucun pic au-dessus du repos (copie hors du Workspace, 1,4 s étalée) |
| Premier tir sur une nouvelle map (liste des murs d'air et grillages) | Dizzy 8,6 à 13,4 ms dans la frame du tir (Radoub 0,3 à 0,5 ms) | 2,9 µs (liste prête : 23 frames, tranche max 2,05 ms, dès que la map est jouée ou annoncée) |
| Boîte de la map à la première mort (zones Analytics) | `GetBoundingBox` dans la frame de la mort | faite au changement ou à l'annonce de la map (non chronométrée) |

Piège : un `pcall` autour d'un travail découpé (`task.wait` dedans) cède sans problème dans Roblox ; mais un repère
`debug.profilebegin` ouvert ne doit pas rester ouvert pendant l'attente, d'où `SlicedWork.slicer` qui le referme.

## Clip de la partie (#499, mesure du 2026-11-17)

Coût du clip de fin de partie pendant la manche (Studio, Dizzy, `PerfRun "Dizzy"` avec `DebugBots` 5 qui tirent, un
rejeu par ligne, alternés) :

| Version | FPS | p99 | CPU moy | scripts | dont `clip caméra` | Lua client |
|---|---|---|---|---|---|---|
| avant (8f76240) n°1 | 60 | 23,3 ms | 5,9 ms | 0,745 ms/frame | — | 9-12 Mo |
| après n°1 | 53 | 33,8 ms | 14,4 ms | 0,950 ms/frame | 0,017 ms | 8-12 Mo |
| après n°2 | 38 | 37,9 ms | 23,9 ms | 1,105 ms/frame | 0,020 ms | 8-12 Mo |
| avant n°2 (contrôle) | 50 | 35,1 ms | 16,1 ms | 0,956 ms/frame | — | 8-12 Mo |

Les deux versions se recouvrent : l'écart vient de l'état lent de Studio (voir « Bilan #370 »), pas du clip. Indices :
le contrôle « avant » n°2 est aussi lent que les « après », et des postes inchangés (mouvement 0,26 → 0,45 ms, plan de
navigation 11 → 22 s) varient autant. Coût propre mesuré : l'enregistreur de caméra (`clip caméra`) 0,02 ms/frame ; le
figeage d'un record côté serveur 1 à 14 ms, une fois par record (journal `[Highlight]`). Pistes et tirs du serveur
sont comptés dans le repère `srv historique`. Pendant la lecture (phase de résultat) : non mesuré à l'overlay.

### Clip de plusieurs kills, en plans (mesure du 2026-12-22)

Le clip montre toute la chaîne de kills, temps morts coupés ; l'historique passe de 10 à 85 s. Studio, Dizzy, 7 bots,
tireur humain, journal `[Highlight]` :

| Clip | Durée (réelle) | Taille | Pistes copiées (tranche la plus longue) | Caméra écrite |
|---|---|---|---|---|
| 3 kills (~ l'ancien maximum de 8 s) | 7,5 s (9,1 s) | 10,1 Ko | 2,1 ms (2,1 ms) | 0,6 ms |
| 4 kills | 9,3 s (12,2 s) | 12,7 Ko | 6,5 ms (3,4 ms) | 1,9 ms |
| 6 kills | 12,9 s (18,5 s) | 17,8 Ko | 2,9 ms (2,9 ms) | 0,8 ms |
| 7 kills | 14,8 s (21,6 s) | 21,0 Ko | 6,1 ms (3,4 ms) | 2,1 ms |
| 12 kills | 20,0 s (35,9 s) | 28,6 Ko | 3,9 ms (3,3 ms) | 1,1 ms |

- La copie des pistes cède la main au-delà de 3 ms par frame (`FREEZE_BUDGET`, repère « srv clip ») : la frame ne grandit
  pas avec la chaîne, seul le nombre de frames augmente. La première apparence copiée tombe dans la première tranche.
- Chaque record d'une chaîne ne demande au client que la caméra qui manque (au plus 4 s par kill, testé), pas tout le
  clip : le coût réseau par kill reste celui d'un clip simple. Le clip entier ne part qu'une fois, à la fin de la manche.
- Mémoire des tampons (calculée, non mesurée) : caméra du client 2 550 échantillons de 9 nombres (~0,4 Mo) ; piste serveur
  2 835 relevés par participant (~0,14 Mo), soit ~1,1 Mo à 8 participants.
- **Piège : une piste lue après la réapparition de la victime.** Le figeage relit des kills vieux de plusieurs secondes :
  la victime a déjà réapparu, et sa mort est un trou au milieu de la piste, plus son bout. `trackAt` tient la dernière
  position au début d'un trou comme en bout de piste, sinon le figurant disparaît juste avant de mourir.

## Frame du kill et premier usage des effets (#606, mesure du 2026-11-25)

Audit du client : des frames où beaucoup de travail tombe ensemble, au kill (corps, kill feed, scores) et au premier tir
d'un effet ou à la première tenue portée. Rien ne devait changer à l'écran.

**Règle : préchauffer les réserves.** Tout effet qui crée des Instances (Beams, Attachments, Parts, émetteurs, copies de
modèle) les prend dans une réserve remplie **au démarrage du client, en tâche de fond, par lots**
(`AssetPreload.created`, une frame cédée toutes les 60 Instances), à la taille maximale de l'effet (`MAX_ACTIVE` éclairs,
`CIRCUIT_MAX_ACTIVE` jeux, `PAN_MAX_ACTIVE` copies, `MAX_ACTIVE` rayons…), seulement pour les styles activés
(`ShotEffectRules.STYLES`) : environ 1 750 Instances au repos dans `Terrain` et `Workspace` (relevé Studio : 48 rayons,
1 050 éclair, 469 CIRCUIT, 113 cubes, PAN ! et BALISE), mémoire non mesurée. Un effet libéré s'éteint (`Enabled = false`, pièces rangées hors de vue) et retourne à sa
réserve ; un objet de la réserve repose **tous** ses réglages à chaque usage (un rayon peut avoir servi à un autre
style). Ses textures et meshes passent par `AssetPreload.images` / `AssetPreload.instances` (ImageLabel hors interface :
`PreloadAsync` échoue sur un id brut). Les réserves à tour de rôle (BALISE, TREMPE) gardent le même ordre d'usage que
remplies au fil des tirs. Les tenues (`ReplicatedStorage.Outfits`, cartes et meshes) sont toutes préchargées par
`SkinPreloader` (coût mémoire non mesuré ; 3 tenues au 2026-11-25 : si le catalogue grandit, ne précharger que les
tenues portées).

Mesures (Studio, Dizzy, 7 bots passifs, 21-23 FPS, banc déterministe : modules chargés à neuf depuis le MCP en contexte
`Client`, mêmes appels sur `main` + repères puis sur la branche, dans la même session ; médianes) :

| Poste | Avant | Après |
|---|---|---|
| Kill feed, une mort (4 lignes affichées) | 11,9 ms | 4,5 ms (1 ligne construite, 3 réutilisées) |
| `ScoreUpdate`, classement fermé (9 scores) | 6,7 ms | 0,05 ms (reconstruit à l'ouverture de Tab) |
| Corps (`DeathRagdoll.spawn`) | 8,0 / 11,6 / 10,4 ms | 11,7 / 11,3 / 10,1 ms : pas de gain mesurable |
| Premier PAN ! | 5,0 ms | 0,27 ms |
| Premier CIRCUIT | 4,7 ms | 1,7 ms |
| Premier BALISE | 0,5 ms | 0,24 ms |
| Éclairs n° 1 / 2 / 3 enchaînés | 2,3 / 7,8 / 5,7 ms | 1,5 / 1,5 / 3,6 ms |
| Instances créées au premier tir d'un effet, au tir d'un bot (rayon) | 36 à 350 (d'après le code), 3 par rayon (sonde) | 0 (sonde) |

- Corps : le passage de trois parcours des descendants à un seul ne se voit pas. Décomposition d'un corps (Studio) :
  clonage 3,6 ms, entrée dans le monde 2,5 ms, réglage des pièces 0,2 ms, le reste dans la création des ~60 contraintes
  (rotules, `NoCollisionConstraint`, soudures). Seule une copie préparée à l'avance l'allégerait (issue à part).
- Le corps clonait le tag `Weapon3P` de l'arme : `WeaponThirdPersonView` le suivait (pose par frame, recherche de ses
  articulations détruites toutes les 0,5 s). Tag retiré. **Piège :** en le suivant, il remettait la transparence locale
  de l'arme à 0 à chaque frame, donc l'arme du corps ne s'estompait pas avec lui ; pour un rendu identique, ses pièces
  restent hors du fondu.
- `SoundChannels` n'écoute plus `game.DescendantAdded` (du Lua pour chaque Instance créée, dont les ~6 800 à 20 000 pièces
  d'un échange de map) : services suivis en entier, `Workspace` et `ReplicatedStorage` enfant par enfant, sans `Maps` ni
  `MapStore` (aucun son dans les maps, vérifié sur la place construite).

Pièges de la mesure :

- **Signaux différés** : un compteur branché sur `DescendantAdded` autour d'un appel, dans le même script, lit 0 (le
  signal part après). Compter `#workspace:GetDescendants()` avant/après, ou par frame sur `Heartbeat`.
- `DebugPlaytest` tire sur une cible à 6 studs : trop près pour qu'un rayon ou un effet soit dessiné. Pour un effet,
  `ShotEffects.playDemo` d'une instance chargée à neuf (`init` d'abord pour ses réserves).
- **Figer un effet pour une capture** : `EffectClock.setScale(0)` est refusé (remis à 1). Ralentir avant de tirer
  (`setScale(0.02)`), attendre, puis `setScale(0.0001)` ; même graine (`math.randomseed`) avant et après : PAN !, CIRCUIT,
  BALISE retombent identiques à la capture (l'éclair tire sa forme d'un `Random.new()` non semé).
- Une instance du module chargée depuis le MCP a son propre dossier `Ragdolls` : chercher le corps par son nom.
- Le rejeu `PerfRun` d'une fenêtre sans focus (Studio à 6 FPS) ne compare rien : banc à appels fixes à la place.
- `lune` (`roblox.deserializeModel`) échoue sur les `.rbxm` à tags (`Folder.Tags`) : lire la place construite
  (`rojo build`, `roblox.deserializePlace`).

## Réplication des bots, armes 3P, clip et paquets de position (#607, mesure du 2026-11-27)

Passe sur ce que le serveur construit et réplique d'un coup. Rien ne change à l'écran ni dans le jeu (même bot, même
tenue, même AWP en tenue fusil sur les captures avant/après, 52 instances dans le modèle 3P des deux côtés).

| Changement | Où |
|---|---|
| **Bot préparé pendant son délai de réapparition** : rig habillé, groupe de collision, sac et modèle 3P du fusil construits dans `ReplicatedStorage.BotStaging` (déjà répliqués, ni rendus ni simulés), une préparation au plus par frame et toutes les `PREPARE_INTERVAL` (0,1 s). L'apparition n'est plus qu'un changement de parent, une par frame au plus | `BotManager` (`prepareBot`, `spawnBot`, repères `bots préparation`, `bots apparition`) |
| **Sac des bots hors du personnage** : `ReplicatedStorage.BotBags/BotBag`, détruit avec le personnage | `BotArsenal.prepare` |
| **Réserve des modèles 3P par personnage** : une arme rangée part dans `ReplicatedStorage.Weapon3PStash/<personnage>` (tag retiré), la ressortir n'est qu'un changement de parent ; 4 modèles gardés au plus par personnage | `Weapon3PStash`, `WeaponThirdPerson.build` / `mount` |
| **Clip** : apparences copiées une par frame en tâche de fond après le figeage (le clip n'attend pas les copies ; `take` fait d'un coup celles qui restent avant que la fin de manche ne détruise les personnages : rafale seulement pour un record figé dans les quelques frames avant la fin), figurants publiés un par frame et déplacés au lieu d'être copiés | `HighlightService` |
| **Positions des bots** : cadence réseau commune à tous les bots, un seul paquet par envoi (`CharacterSync.flushBots`, 8 bots au plus par paquet), envoyé même si un bot lève une erreur dans la frame | `BotManager.step`, `CharacterSync` (serveur et client), `CharacterSyncRules.batchSize` |
| **`AdjustSpeed`** seulement si la vitesse de lecture change de plus de 2 % (`CharacterAnimator.SPEED_TOLERANCE`) | `CharacterAnimator` |

Mesures (Studio, Dizzy, 7 bots passifs, un joueur, même session : `main` à 1aa23ce puis la branche, code échangé par
Rojo). Sonde client : instances **nouvelles** (jamais vues par le client) par frame, par `game.DescendantAdded` filtré
sur un ensemble des instances déjà vues ; un simple changement de parent ne compte pas.

| Poste | Avant | Après |
|---|---|---|
| Paquets de position reçus par le client | 136 par seconde, 1 position chacun | 19 à 20 par seconde, 6,2 positions chacun |
| Apparition d'un bot | ~220 instances neuves dans le Workspace, sur 3 frames | 0 (personnage déplacé depuis `BotStaging`) ; la préparation réplique ~200 à 250 instances dans `ReplicatedStorage`, 2 à 3 frames, pendant l'attente |
| Changements d'arme du joueur (AWP → couteau → AWP → couteau → AWP) | à chacun le modèle neuf : 10 (couteau) ou 54 (AWP) instances | 9 au premier couteau, puis 0 |
| Publication des figurants du clip (7 figurants) | 1 538 instances en 2 frames client (205 + 1 333) | une par frame serveur ; 4 frames client (216, 620, 437, 222) avec un client Studio à 20-30 FPS |
| Figeage d'un record côté serveur (`figé en`, POV compris) | 51,5 ms au premier record (8 copies dans la frame), puis 2,5 à 4,9 ms | 1,4 à 4,8 ms, copies à part (une par frame) |
| `bots préparation` / `bots apparition`, pire appel | (dans `srv bots` : 70 ms une fois, 11 à 43 ms) | 2,6 à 6,8 ms (31 ms une fois, Studio lent) / 2,9 à 28 ms (Studio lent) |
| `AdjustSpeed` | à chaque tick par personnage animé | non mesuré (appels non comptés) |

- Studio était dans son état lent (Heartbeat médian 17 à 42 ms selon le moment) : les ms ne comparent rien, les
  compteurs d'instances et de paquets si. Aucune violation `[CheatLog]` dans les deux sessions, `DebugPlaytest` 9/9.
- Client Studio à 20-30 FPS : une frame client reçoit plusieurs frames serveur, d'où des paquets d'instances regroupés
  côté client même quand le serveur les étale. Dans le client publié (60 FPS), l'étalement serveur se retrouve.
- **Écriture du `CFrame` de la racine gardée** (joueurs : `onClientPosition`, bots : `relayBot`). Elle se réplique en plus du
  remote, mais le serveur a besoin de la vraie position des pièces : rayons des bots (`BotArsenal.fire`, vue de
  `BotBrain`) qui touchent les pièces des personnages, `SpawnManager` (distance aux ennemis), `HighlightService`
  (`rootOf`), zone de mort (`deathZone`), `DebugPlaytest`. Le `Validator` rembobine sur l'historique
  (`CharacterSync.positionAt`), mais la partie touchée doit exister au bon endroit. Pas de moyen de poser un `CFrame` côté
  serveur sans le répliquer : écarté, les paquets des bots sont groupés à la place.
- **Envoi d'un record** (`HighlightRecorder`, jusqu'à 16 Ko environ 1 s après le kill) : un seul envoi par record, déjà
  différé : inchangé.
- **Construction de l'arme 3P par chaque client** (piste de l'issue) : écartée pour l'instant. Sept modules client lisent
  le modèle du personnage (`WeaponThirdPersonView`, `DeathRagdoll`, `HighlightPlayer`, `ShotEffects`, `CasingEjection`,
  `RemoteShotSounds`, `MatchReplay`), et les copies serveur (figurants du clip) devraient reconstruire l'arme elles
  aussi : risque de rendu différent trop grand pour le gain restant, la réserve supprimant déjà la reconstruction à chaque
  changement d'arme. Suivi dans #614.

Pièges :

- **Une table faible indexée par une Instance peut perdre son entrée** : Roblox peut recréer l'objet Lua d'une Instance
  que plus rien ne retient. La réserve garde ses modèles par références fortes, libérées à la destruction ou au départ
  du personnage (`Destroying`, `AncestryChanged` vers nil).
- **`Destroying` en signaux différés** : le gestionnaire tourne après la destruction, l'Instance n'est plus copiable.
  On ne s'en sert pas pour sauver une apparence au dernier moment.
- Un paquet groupé non fiable porte des références d'Instances : un personnage pas encore répliqué arrive `nil` et laisse
  un trou dans la liste. `CharacterSyncRules.batchSize` compte sur les positions, pas sur les personnages, et seule
  l'entrée trouée est ignorée.
- Une sonde `workspace.DescendantAdded` compte aussi un changement de parent (un personnage préparé qui entre dans le
  Workspace) : compter les instances jamais vues, pas les ajouts.

## Gel à la réapparition (#618, mesure du 2026-11-29)

Retour : « ça lag en qualité 10, presque plus en qualité 1 », médiane à 59 FPS. Journal du client publié (Dizzy,
1920×1080, qualités 10, 7, 5 et 1, 99 lignes `[Perf] BILAN`, deux bancs F4) :

- En temps normal le rendu tient à toutes les qualités : CPU de rendu 1 à 4 ms, GPU 3 à 15 ms, p99 19 à 25 ms. Banc F4
  en qualité 10 : aucun levier ne fait gagner, GPU 8,0 ms comme le banc #88 en Voxel. **L'éclairage Future n'est pas en
  cause** sur ce poste (première mesure dans le client publié, cf. « Éclairage : Future »).
- **19 des 22 pics de plus de 60 ms** (`max` du bilan) tombent dans les 10 s d'une réapparition (ligne
  `[Perf] MEM CLIENT … spawn`), à toutes les qualités : 72, 125, 135, 144, 204 ms. C'était le lag ressenti.
- Limiter les FPS n'y peut rien : un gel est une frame trop longue, pas un rythme irrégulier. Roblox propose sa propre
  limite (menu Échap) ; `UserGameSettings.FramerateCap` n'est pas écrivable par un script de jeu.

Cause (MicroProfiler dans Studio, frame de l'apparition) : `MainMenu.hide`, appelé par l'état `IN_ROUND` à chaque
réapparition alors que le menu est déjà masqué, remettait l'écran Équipement à zéro (`EquipmentScreen.reset` →
`rebuildGrid`) : 44 ms sur 104, environ 3 000 écritures de propriétés et 86 textes localisés. Corrigé : la remise à
zéro ne se fait plus que si le menu était affiché.

| Frame de l'apparition (Studio, état lent) | Avant | Après |
|---|---|---|
| état `IN_ROUND` | 44,4 ms (`spawn : menu` 44,0) | 0,7 ms |
| scripts client (`Script_Client`) | 38 à 50 ms | 4,2 ms |

Reste dans cette frame, hors de nos scripts : `RbxCharacterSounds` (sons par défaut des personnages de Roblox,
5 à 9,5 ms, dont le cri de mort et les pas) et `FacialAnimationStreaming` (4,9 ms). Le gain dans le client publié
reste à relever (`max` des lignes `[Perf] BILAN` autour des réapparitions).

Repères posés (`PerfMarkers.run`, traitement ponctuel sous un nom) : `état <ÉTAT>` (chaque transition de
`GameStateController`), `spawn : <étape>` (écrans masqués ou affichés à l'entrée en partie, caméra FPS, mouvement,
viewmodel, arme équipée, barre d'armes). `run` ne s'emploie que sur un traitement qui ne rend pas la main (pas de
`WaitForChild` ni d'attente dedans) : le repère resterait ouvert sur l'attente.

### Méthode : lire le MicroProfiler depuis le MCP

- Journal du client publié : `%LOCALAPPDATA%\Roblox\logs\*_Player_*_last.log`. Les `print` y sont (lignes
  `[FLog::CreatorOutput]`) : `grep -a "\[Perf\]"`. La console F9 ne permet pas de sélectionner le texte.
- Dans Studio, `require("@rbx/LibMP")` en contexte `Client` : `Control:EnableProfiler(true)`, puis
  `Control:CaptureToBufferSync()` déclenché par `task.delay` depuis un `CharacterAdded` (jamais d'attente dans l'appel MCP),
  le tampon gardé dans `_G`, et `Session.OpenFromBuffer` dans un appel suivant.
- Studio ne garde que **5 à 8 frames** (environ 11 Mo, client et serveur du même processus) : capturer 0,1 à 0,45 s après
  l'événement, en plusieurs tampons. La première capture après le démarrage d'un playtest revient vide : la refaire.
- Les noms des scripts ne sont pas fournis (`Script_Client` pour tout notre client) : seuls les repères
  `debug.profilebegin` (`PerfMarkers`) disent quel module coûte.

## Relevés mémoire (fuites)

`src/shared/MemoryTracker.luau` écrit une ligne `[Perf] MEM` à chaque événement du cycle de vie :

- client (Studio ou créateur) : démarrage, 3 s après chaque spawn, 3 s après chaque fin de round, ouverture de l'overlay ;
- serveur (toujours actif, la console serveur n'est lisible que par les développeurs) : démarrage, début de round (avant
  le premier personnage), fin de round (6 s après la destruction des personnages), 5 s après le départ d'un joueur.

Chaque ligne donne le total, l'écart depuis le relevé précédent et depuis le premier, le nombre d'Instances, le tas Lua et
les catégories qui ont le plus varié. Méthode : enchaîner une dizaine de morts et deux ou trois rounds. Une valeur qui
monte à chaque spawn sans jamais redescendre (Instances, `LuaHeap`, `Signals`) est une fuite ; une hausse unique au premier
spawn est un chargement (textures, sons).

### Mémoire serveur sur plusieurs rounds (#95)

Studio fausse la mémoire serveur : client, serveur et éditeur y partagent un seul processus. Un round y a donné +1 665
Instances et +270 Mo de `LuaHeap`. Il faut donc mesurer dans le jeu publié, et un round dure 5 min
(`GameConfig.ROUND_DURATION`). Pour enchaîner les rounds plus vite, l'attribut Workspace `RoundDuration` (en secondes,
10 au minimum, règle `PerfRules.roundDuration`) remplace cette durée à chaque démarrage de round. Sans l'attribut, rien
ne change.

1. Jeu publié, console F9 > Server, ligne de commande serveur : `workspace:SetAttribute("RoundDuration", 60)`.
2. Jouer trois ou quatre rounds, avec quelques morts par round. Ils s'enchaînent seuls après la bannière de fin (#300).
3. F9 > Server > Log, filtre `[Perf] MEM` : une ligne au début et une à la fin de chaque round.
4. Lire l'écart entre deux `début de round` consécutifs. S'il retombe près de zéro après le premier round, ce n'est
   pas une fuite : c'est le chargement du premier round. S'il est du même ordre à chaque round, c'est une fuite : la
   catégorie qui monte indique où chercher.
5. Remettre la durée normale : `workspace:SetAttribute("RoundDuration", nil)`. L'attribut disparaît de toute façon au
   redémarrage du serveur.

L'attribut est lu au démarrage du round : le régler pendant un round ne change que les rounds suivants.

Mesure du 2026-11-06 (Studio, Dizzy, un joueur, un round de 300 s puis trois de 60 s) : **pas de fuite**.

| Relevé serveur | Total | Instances | Écart Instances |
|---|---|---|---|
| #1 démarrage | 1 703 Mo | 76 454 | |
| #2 début de round 1 | 2 358 Mo | 78 115 | +1 661 |
| #3 fin de round 1 | 2 599 Mo | 78 120 | +5 |
| #4 début de round 2 | 2 607 Mo | 78 120 | 0 |
| #5 fin de round 2 | 2 607 Mo | 78 120 | 0 |
| #6 début de round 3 | 2 614 Mo | 78 120 | 0 |
| #7 fin de round 3 | 2 615 Mo | 78 120 | 0 |

- Les +1 661 Instances et +238 Mo de `LuaHeap` (l'écart cité dans #95) arrivent **avant le premier round** : entrée du
  joueur et chargement du client. Dans Studio, client et serveur partagent un processus : les catégories du serveur
  comptent aussi le client. Le round 1 ajoute encore 241 Mo (dont `LuaHeap` +73, `Internal` +59), une seule fois.
- Ensuite, Instances fixes à 78 120 et total qui varie de -0,5 à +8,4 Mo d'un relevé à l'autre, sans tendance : ce que
  le serveur crée pendant un round (personnages, armes 3P) est bien détruit.
- Studio ajoute une charge constante (éditeur, plugins, client), pas une croissance par round : une courbe plate dans
  Studio suffit à écarter une fuite par round. Le jeu publié reste nécessaire pour juger le niveau absolu de la mémoire.
- Reste à vérifier, si un doute revient : plusieurs joueurs et beaucoup de morts par round (relevés `départ de …`).

## Audit statique de la map

```bash
lune run tools/perf/audit_map.luau                              # Dizzy par défaut
lune run tools/perf/audit_map.luau assets/rbx/Maps/<Nom>.rbxm
```

Par dossier : pièces, coins (`WedgePart`), pièces qui projettent une ombre, translucides, invisibles, `CanCollide`,
`CanQuery`, `CanTouch`, ombres de petites pièces (moins de 2 studs) et de pièces invisibles, matières distinctes. Puis les
lumières (ombres, portée) et les plus grandes surfaces translucides. Le chiffre ne dit pas le coût : à confirmer par
l'overlay (draw calls d'ombres, GPU) avant et après une modification.

## Diagnostiquer une saccade

Une saccade a trois origines possibles, et chacune se corrige différemment. Il faut la classer avant de chercher :

| Type | Ce qu'on mesure | Où chercher |
|---|---|---|
| `HITCH` : frame lente | un `dt` nettement au-dessus de la médiane | MicroProfiler (Ctrl+F6), onglet Scripts de la console F9, `gcΔ` (GC) |
| `STUTTER` : frames régulières, déplacement irrégulier | une vitesse rendue isolée alors que le `dt` est normal | la `source` de la ligne (ci-dessous) |
| `ROTATION` : rotation irrégulière | un pic isolé de vitesse de yaw | entrée souris, `FPSCamera.setAngles` |

Toujours refaire le même parcours dans le client Roblox publié avant de conclure. Studio ajoute sa propre charge
(Explorer, Properties, synchro Rojo, Output).

## Sonde `FrameProbe` (Studio uniquement)

`src/client/debug/FrameProbe.luau` contient la mesure, et `src/shared/FrameProbeRules.luau` les règles, testées.
Pendant un playtest, dans la barre de commande (contexte serveur ou client) :

```lua
game.Players:GetPlayers()[1]:SetAttribute("FrameProbe", true)  -- false pour arrêter (affiche un dernier bilan)
```

La sonde ne parle que pour une frame anormale, avec au plus une ligne tous les 0,25 s par type (les suivantes sont
comptées et annoncées à la ligne suivante). Elle écrit aussi un `BILAN` toutes les 10 s (FPS médian, p99, max,
nombre d'anomalies par type). Chaque ligne indique le temps écoulé depuis l'activation (`t=`) : on peut ainsi la
rapprocher du moment où la saccade a été ressentie.

Pas besoin de garder le playtest ouvert pour lire le résultat : Studio écrit toute la sortie Output dans
`%LOCALAPPDATA%\Roblox\logs\*_Studio_*_last.log` (un fichier par session Studio). Un script Roblox ne peut pas écrire
de fichier lui-même. Pour extraire la session : `grep "\[FrameProbe\]" <fichier> | grep -v SetAttribute`.

Champs : `dt` (frame rendue), `steps` (ticks de mouvement depuis le rendu précédent : 0, 1 ou 2 à 60 FPS, c'est
normal), `simDt` (temps simulé pendant ces ticks), `disp` (déplacement affiché de la racine, interpolé), `vRendue`
(= `disp/dt`), `vSim` (vitesse du MovementController), `yaw` (degrés/s), `gcΔ` (mémoire Lua, une forte baisse signale
un passage du GC), `arme`.

Causes d'un `STUTTER` (`source=`) :

- `simulation` : la vitesse simulée elle-même fait un pic (collision, rampe, boost, `commitMove`).
- `position_hors_simulation` : la racine affichée a bougé autrement que `vSim × dt` (correction serveur, téléportation
  partielle, step-up ou éjection de `WallSlide`, ou interpolation cassée).
- `interpolation` : déplacement irrégulier qu'aucune des deux causes ci-dessus n'explique ; ne devrait pas apparaître.

Depuis le tick fixe (#96), le nombre de ticks par frame n'est plus une cause : l'affichage est interpolé au temps rendu.
Les anciennes causes `pas_physique_manquant`, `pas_physique_double` et `timing_rendu_vs_simulation` ont disparu.

Un pic isolé est une frame qui s'écarte de plus de 30 % de ses deux voisines, quand ces voisines s'accordent entre
elles à 15 % près. Une accélération progressive (surf, boost) n'est donc pas signalée. En dessous de 2 studs/s et de
20 °/s, rien n'est jugé.

## Rythme du mouvement (#88, #96)

Le perso est déplacé par script (racine ancrée), dans `MovementController`. Sa boucle tourne **sur le rendu, juste
avant la caméra** (`BindToRenderStep`, priorité `Camera - 1`). La physique avance par **ticks fixes de 1/64 s**
(`StepTiming`, comme Source) : à entrées égales, la trajectoire de surf est la même pour tous, quel que soit le FPS
(choix d'équité, #96). Chaque frame joue les ticks entiers contenus dans son temps (0, 1 ou plusieurs), puis pose la
racine **entre les deux derniers ticks**, au prorata du temps restant ; la caméra lit cette position dans la même frame.

- Coût : l'affichage a jusqu'à un tick (15,6 ms) de retard sur la simulation. La rotation de la caméra, elle, reste
  lue à chaque frame : seule la position est en retard.
- La simulation repart toujours de la position du dernier tick (`ownCFrame`), jamais de la position affichée ni de
  l'écho serveur. Toute téléportation client doit poser `ownCFrame` **et** `prevCFrame` (cf. `applyLaunch`), sinon la
  racine est interpolée depuis l'ancienne position pendant une frame.
- Avant (jusqu'au 06/11/2026), la boucle tournait sur `Heartbeat`. Son `dt` (de 14 à 21 ms) suit un autre chronomètre
  que le rendu, et le déplacement par image variait d'environ 30 % : plus d'un stud d'écart à 200 studs/s, d'où les
  saccades en surf rapide (54 `STUTTER` `timing_rendu_vs_heartbeat` sur 150 s, mesure du 03/11).
- Du 06/11 au tick fixe, la physique avançait au `dt` de chaque frame : un joueur à 144 FPS gagnait plus de vitesse en
  air strafe qu'un joueur à 60 FPS (l'air accelerate de Source dépend du pas). Pas d'ancien mode gardé activable.
- Une frame lente joue jusqu'à 13 ticks (0,2 s) ; au-delà (gel, fenêtre en arrière-plan), le retard est abandonné.
- Ne pas remettre d'interpolation de position dans `FPSCamera` : elle est déjà faite par `MovementController`.

## Ombres de la map (#88)

Les ombres du soleil sont le premier coût de rendu de Dizzy : la passe d'ombres faisait plus de draw calls que la scène,
et la qualité graphique au maximum faisait ramer (retour du 06/11/2026). Corrections :

- `CastShadow` coupé par le générateur (règle et calcul : `docs/maps.md`, « Règles de construction ») sur les petites
  pièces et sur les pièces dont l'ombre ne se voit pas. Pièces qui projettent une ombre : de 15 319 à 1 949.
  Contrôle indépendant sur 20 000 points pris au hasard sur les surfaces, entre les points d'échantillonnage du
  calcul : 1 point perd son ombre (un liseré), aucun n'en gagne.
- Réglage « Ombres » dans Réglages : coupe `Lighting.GlobalShadows` sur le poste du joueur, pour les petites machines.
  Comme les autres réglages, il n'est pas sauvegardé (`SettingsStore` est vide).
- Nuages : 2 nappes translucides au lieu de 4.
- Armes : ni le viewmodel (`ViewmodelSystem`) ni l'arme en 3e personne (`WeaponThirdPerson.attach`) ne projettent
  d'ombre. Leurs maillages faisaient **108 000 des 111 000 triangles de la passe d'ombres** (AWP en main, banc
  ci-dessous), pour une ombre qu'on ne voit pas. Tout nouveau modèle cloné près de la caméra doit couper `CastShadow`.

Banc du 06/11/2026 (Studio au premier plan, qualité 10, fenêtre 1291×647, 3 vues fixes, chaque levier coupé l'un après
l'autre) : triangles d'ombre de 111k à 3k en coupant les ombres des armes. Mais le temps par image (15 à 24 ms) ne bouge
avec **aucun** levier (armes, Bloom et SunRays, nuages, habillage masqué, toutes les ombres du soleil) : il varie plus
d'une mesure à l'autre que d'un réglage à l'autre. En playtest Studio, client et serveur tournent dans le même
processus, avec l'éditeur : ce n'est pas le rendu de la map qui limite. **Le gain réel ne se juge que dans le client
publié.**

Piège de mesure : **Studio ne rend presque rien quand sa fenêtre n'est pas au premier plan** (pas de passe d'ombres,
GPU à 0, peu de triangles). Une mesure pilotée par le MCP pendant qu'on travaille dans une autre fenêtre ne vaut rien
pour le rendu : mesurer Studio au premier plan, ou dans le client publié.

## Bilan #370 : passe du 2026-11-15 (Studio, Dizzy, 7 bots, qualité 10, fenêtre 1291×607)

Passe d'optimisation sans dégradation visuelle. Tout est mesuré dans Studio, piloté par le MCP, joueur immobile après
un run `DebugPlaytest` (la simulation de touches n'atteint pas le jeu : surf et combat du joueur non mesurés ; depuis
#379, voir « Parcours rejoué »).
**Rien n'est mesuré dans le client publié** : protocole en fin de section.

### Mesures de départ (main, 410f334)

| Poste | Mesure |
|---|---|
| Rendu, état rapide de Studio (avec ou sans bots) | 60 FPS, p99 18 à 28 ms, CPU de rendu 4,3 à 6,1 ms, GPU 9,3 à 14,1 ms |
| Rendu, état lent de Studio | 44 à 56 FPS, p99 37 à 51 ms, CPU de rendu 15,6 à 24,5 ms, GPU 14,8 à 23,1 ms |
| Scène | 18 à 31 draw calls, 16 (sans bots) à 98 draw calls d'ombres, 32 à 35k triangles |
| Scripts client, 7 bots | 0,85 à 1,2 ms par frame : `armes 3P` 0,25 à 0,32, `autres joueurs` 0,22 à 0,35, `tenue 3P` 0,15 à 0,21, `mouvement` 0,12 à 0,19, `viewmodel` 0,06 à 0,07, le reste sous 0,03 chacun (`touches` 0,02 ; la boucle `munitions`, 0,01, a disparu avec le compteur le 2026-12-06) |
| Scripts serveur, 7 bots | `srv bots` 0,9 à 3,9 ms par frame (`bots mouvement` 0,6 à 2,5, `bots cerveau` 0,1 à 0,5, `bots chemin` 0,1 à 0,7) |
| Pics serveur | `srv bots` pire appel 44 à 84 ms par relevé de 10 s (178 une fois) : l'apparition d'un bot |
| Plan de navigation | 12,6 à 14,3 s au démarrage du serveur, étalé (`NAV_BUILD_BUDGET` par frame), une fois par serveur |
| Mémoire | Instances serveur 84 379 puis +0 d'un round au suivant ; client 78 750 à 80 728 selon les corps et les bots en scène, sans tendance sur 11 min et deux rounds : pas de fuite relevée |
| Réseau | envoi du client 4,4 kbps (sa position, 20 Hz) ; réception non mesurée (Studio renvoie 0) : 7 bots à 20 Hz, soit 140 paquets de position par seconde |
| Map (`audit_map`) | 19 939 pièces, 2 141 projettent une ombre (0 de moins de 2 studs), 22 translucides, 14 372 `CanQuery`, 0 `CanTouch`, 19 lampes sans ombre |

### Postes de coût, du plus gros au plus petit

1. **Pics du serveur à chaque apparition** (40 à 180 ms) : seul poste qui dépassait une frame. Corrigé.
2. **Scripts client des autres personnages** (`armes 3P`, `autres joueurs`, `tenue 3P`) : 0,6 à 0,9 ms par frame à 7 bots,
   contre 0,2 ms pour tout le reste. `armes 3P` corrigé.
3. **Mouvement des bots côté serveur** : 0,15 à 0,25 ms par bot et par frame le plus souvent. C'est la physique du joueur
   (`CharacterMotor`) : non touché, le mouvement est hors périmètre.
4. **Rendu** : aucun levier mesurable dans Studio (ci-dessous), et le client publié tenait 59 FPS avec moitié de marge
   au bilan #88.

### Gains obtenus

| PR | Changement | Avant | Après |
|---|---|---|---|
| #376 | Rayon de vue des points d'apparition : map entière en inclusion et `MapGeometry.castThrough`, au lieu d'une liste de 12 015 pièces | 270 µs par rayon ; placement 6 à 25,6 ms ; `srv bots` pire appel 44 à 84 ms | 6,2 µs par rayon ; placement 1,2 à 2,8 ms ; `srv bots` pire appel 4,3 à 10,2 ms (16 à 19 ms quand les 7 bots apparaissent ensemble, contre 79) |
| #377 | Boucle `armes 3P` : modèles suivis par les signaux du tag, pièces relevées une fois, `C0` écrit seulement s'il change | 0,25 à 0,32 ms par frame | 0,10 à 0,12 ms par frame |

Aucun des deux ne change le rendu : mêmes résultats sur 1 260 rayons de vue, mêmes transparences et mêmes `C0` sur
les 9 armes en scène (contrôle par script, détail dans les PR).

### L'état lent de Studio ne vient pas du jeu

Studio passe de 60 FPS (CPU de rendu 5 ms) à 42-50 FPS (CPU de rendu 17 à 21 ms) en cours de session, puis revient.
Coupés un par un pendant l'état lent, 3 à 4 s chacun, avec un contrôle entre chaque (référence : 43 à 48 FPS) :

| Levier coupé | FPS |
|---|---|
| chacun des 10 `ScreenGui` du HUD | 40 à 50 |
| ombres des 7 bots (125 pièces) | 45 |
| ombres du soleil (`GlobalShadows`) | 48 |
| étiquettes des bots | 51 |
| bots figés (`DebugBotsFreeze`) | 42 |

Bots figés et scène immobile, le FPS a dérivé seul en 36 s : 42, 54, 58, 60, 44, 52, 55, 46. Retirer tous les bots a
ramené l'état rapide en 10 s, et les remettre a laissé 45 s d'état rapide avant le retour de l'état lent. La
fréquence du processeur n'était pas bridée pendant l'état lent (Core Ultra 5 125U, 347 % de sa fréquence nominale).
Cause non trouvée ; restent le circuit graphique intégré (budget thermique ou d'alimentation) et Studio lui-même.
Conséquences :

- un FPS, un CPU ou un GPU de rendu relevés dans Studio ne comparent pas deux versions : seuls les temps de nos
  scripts (`PerfMarkers`) et les compteurs (draw calls, triangles, instances) le font, à état égal ;
- le « gain » du streaming et les écarts du banc F4 relevés dans Studio (sections ci-dessous) sont à lire avec cette
  réserve.

### Pistes écartées

- **Ombres, Atmosphere, effets, translucides** : aucun gain mesurable (banc #88 dans le client publié, banc F4 et
  leviers ci-dessus dans Studio). Les couper serait une dégradation sans contrepartie.
- **Géométrie de la map** (fusions, faces cachées) : 18 à 31 draw calls et 35k triangles, rien à gagner.
- **`CanQuery`, `CanCollide`, `CanTouch` du décor** : déjà coupés (`Dressing` : 92 pièces sur 5 569 ; `CanTouch` : 0).
- **Boucles du HUD** (`munitions`, `touches`, non mesurées jusqu'ici ; `munitions` retirée le 2026-12-06) : 0,01 et 0,02 ms par frame. Repères posés,
  code inchangé.
- **Fuites** : aucune relevée (mémoire ci-dessus, aucun repère à plus d'un appel par frame hors `tenue 3P`, à 2 par
  construction).
- **Autres rayons** (vue et tirs des bots, tirs du joueur, mouvement) : 2,3 à 2,8 µs par rayon, listes de filtre de
  9 instances au plus.

### Pistes ouvertes, non appliquées

- **Réserve de personnages de bots** (fait, #607 : « Réplication des bots ») : après #376, une apparition coûte encore 3 à 7 ms au pire (copie du rig 0,8 à
  2,3 ms, mise en jeu 0,6 à 1,9 ms, placement 1,2 à 2,8 ms). Préparer le rig à l'avance gagnerait 1 à 2 ms par
  apparition. Faible.
- **`autres joueurs` et `tenue 3P`** (0,4 à 0,55 ms par frame à 7 bots) : le coût est celui des écritures de `CFrame`
  et de `Transform` par personnage. Ne plus écrire pour un personnage hors du champ de la caméra le réduirait, mais
  un personnage qui entre dans le champ aurait une frame de retard : à juger à l'œil, donc non appliqué.
- **Paquets de position des bots groupés** (fait, #607) : un paquet par tick pour tous les bots au lieu d'un par bot (140 par
  seconde à 7 bots). Gain en débit non mesurable dans Studio ; change le protocole (`CharacterSync`).
- **Plan de navigation précalculé** (12 à 14 s au démarrage du serveur, bots immobiles en attendant) : à calculer
  hors jeu et à charger. Ne coûte rien en partie.

### À mesurer dans le client publié

Une fois #376 et #377 fusionnées et le jeu publié, en partie sur Dizzy avec les bots, immobile, 1080p :

1. Qualité 10, fixée à la main. F3 (overlay) pendant 2 min : relever `FPS médian`, `p99`, `CPU rendu`, `GPU` et la
   ligne `Scripts` des lignes `[Perf] BILAN` (F9 > Log, filtre `[Perf]`). Attendu : `armes 3P` vers 0,1 ms ou moins.
2. F4 (banc), sans quitter la fenêtre : comparer la référence au bilan #88 (GPU 8,0 ms, p99 19 ms, éclairage Voxel).
   C'est la première mesure de l'éclairage Future dans le client publié.
3. Qualité 1, à la main : F3 pendant 1 min, mêmes relevés. Un script ne peut pas changer la qualité, y compris
   dans Studio (`lacking capability RobloxScript`).
4. F9 > Server : `workspace:SetAttribute("PerfServer", true)`, 2 min. Attendu : `srv bots` pire appel sous 20 ms.

## Mesure du 2026-11-06 (Studio, Dizzy, qualités 10, 5 et 1, après le passage du mouvement sur le rendu)

Ressenti inchangé par le passage du mouvement sur le rendu. Les saccades suivent la qualité graphique :

| Qualité | GPU | CPU rendu | p99 | Ressenti |
|---|---|---|---|---|
| 10/10 | 13,4 à 15 ms | 11 à 14,5 ms | 39 ms | lag, saccades en mouvement |
| 5/10 | 3 à 5 ms | 10 à 12,6 ms | 34 à 36 ms | moindre |
| 1/10 | 1,6 à 3 ms | 9 à 12 ms | 19 à 22 ms | quasi rien |

Ce sont de vraies frames perdues (CPU et GPU proches des 16,7 ms d'une frame), pas un déplacement irrégulier. La
géométrie n'y est pour rien : 16 à 32 draw calls, moins de 15k triangles. Dans Studio, le CPU de rendu est 3 à 4 fois
plus haut que dans le client publié (3 ms) : la qualité 10 reste à mesurer dans le client publié (banc F4). Banc dans
Studio à qualité 10 (MCP) : couper les ombres, l'Atmosphere ou les nuages ne fait rien gagner au-delà du bruit ; les
autres phases sont faussées par une perte de focus.

Streaming : voir « Streaming désactivé » plus haut. Une fois coupé, en mouvement à qualité 10 : p99 de 39 à 31 ms,
max de 49-70 à 37 ms, « bien mieux » au ressenti ; restent de petites pertes de frames (CPU et GPU de rendu vers 15 ms
dans Studio, proches des 16,7 ms d'une frame). Ces chiffres ne valent que pour Studio (mesure publiée ci-dessous).

## Éclairage : Future (`LightingStyle`, 2026-11-15)

`Lighting.Technology` n'existe plus (Unified Lighting, 2025) : Studio ne l'affiche plus et Rojo ne le synchronise pas
en direct (`Could not swap instances Lighting and Lighting`). Il est remplacé par deux propriétés, réglées dans
`default.project.json` :

| Ancien `Technology` | `LightingStyle` | `PrioritizeLightingQuality` |
|---|---|---|
| Voxel (réglage du jeu jusqu'au 15/11/2026) | `Soft` | false |
| ShadowMap | `Soft` | true |
| **Future (réglage actuel)** | **`Realistic`** | **true** |

`PrioritizeLightingQuality` choisit ce que Roblox réduit d'abord sur une machine qui peine (qualité d'éclairage ou
distance d'affichage) ; un script ne peut pas l'écrire. Pour comparer dans Studio : Properties > Lighting, à la main.

Banc F4 dans Studio, Dizzy, qualité 10, fenêtre 1291×607 :

| | GPU moy | CPU moy | frame médiane | p99 |
|---|---|---|---|---|
| Voxel, référence / contrôle | 17,9 / 17,2 | 17,8 / 17,5 | 20,0 / 19,6 | 39,4 / 22,6 |
| Future, référence et 6 phases suivantes | 9,6 à 11,4 | 5,3 à 6,2 | 16,7 | 18 à 25 |
| Future, contrôle | 18,3 | 19,1 | 21,3 | 43,3 |

- Pas de dégradation visible, mais **pas de gain mesuré** non plus (état lent de Studio : voir le bilan #370, « L'état
  lent de Studio ne vient pas du jeu ») : Studio alterne entre un état rapide (CPU de rendu 5
  à 6 ms) et un état lent (CPU 17 à 19 ms, GPU vers 18 ms), sans lien avec l'éclairage. Le run Voxel est resté dans
  l'état lent ; le run Future y est passé à sa dernière phase et a retrouvé les chiffres du Voxel. Un CPU de rendu
  multiplié par trois ne vient pas du type d'éclairage, qui pèse sur le GPU.
- Nos lampes sont le cas bon marché de Future : 19 SpotLight sur Dizzy, toutes sans ombre. Une lampe qui projette des
  ombres est ce qui coûte : banc avant et après en activer une.
- À faire dans le client publié (seul juge) : banc F4 en qualité 10 et 1080p, à comparer au Voxel du bilan #88 ci-dessous
  (GPU 8,0 ms, p99 19 ms), puis un tour en qualité basse pour voir l'éclairage réduit.
- Rendu : pas de différence visible sur Dizzy au premier essai. Le shop a été réglé à nouveau pour Future (#362,
  `docs/ui.md`, « Shop ») : trois lampes à ombres, coût non mesurable dans Studio (mesuré avec la suspension à 130°).

## Bilan #88 : banc F4 dans le client publié (2026-11-06, Dizzy, 1920×1080, qualité 10, écran 59 Hz)

| Phase | GPU moy | CPU moy | frame médiane | p99 |
|---|---|---|---|---|
| référence | 8,0 ms | 2,4 ms | 17,0 ms | 19,1 ms |
| sans ombres | 8,2 | 2,1 | 17,0 | 19 |
| sans Atmosphere | 7,8 | 2,1 | 16,9 | 19 |
| sans effets (SunRays, Bloom) | 8,2 | 2,1 | 16,9 | 19 |
| sans translucides (Geometry, Underside, Dressing) | 7,8 à 8,2 | 2,1 | 16,9 à 17,0 | 18,6 à 19,1 |
| tout coupé | 8,4 | 2,1 | 16,9 | 19 |
| référence (contrôle) | 7,9 | 2,2 | 16,9 | 19,3 |

- **Le client publié tient le rythme de l'écran (59 Hz) en qualité 10**, avec moitié de marge sur le GPU et 2 ms de
  CPU. Les pertes de frames restantes sont négligeables au ressenti.
- Aucun levier ne fait gagner plus de 0,4 ms, ce qui reste dans le bruit. Ombres, Atmosphere, effets, nuages et vitres
  ne coûtent rien de mesurable à cette résolution : ne pas les dégrader pour la performance.
- Les saccades et le lag ressentis venaient de Studio. Studio fait tourner client, serveur et éditeur dans un seul
  processus : son CPU de rendu monte à 9-15 ms au lieu de 2. Le streaming de la map pesait aussi. **Toujours juger la
  performance dans le client publié** ; Studio sert à comparer deux versions entre elles, pas à juger la fluidité.
- Avant/après sur la passe #88 (#90, #91, #92) :
  - pièces qui projettent une ombre : de 15 319 à 1 949 ;
  - triangles de la passe d'ombres, AWP en main : de 111k à 3k ;
  - fuite du Heartbeat de mouvement au respawn : corrigée ;
  - 22 000 warnings par session dans le client publié : supprimés ;
  - mouvement calé sur le rendu ;
  - streaming coupé ;
  - client publié en qualité 10 : 59 FPS médian, p99 19 ms.

## Mesure du 2026-11-06 (client publié, Dizzy, qualité auto, après #91)

Parcours au couteau et à l'AWP, overlay ouvert, 7 bilans de 10 s :

- 59 FPS médian (plafond à 60), p99 de 22 à 27 ms, max de 25 à 42 ms ; 73,6 ms au spawn.
- **Le rendu ne limite plus** : CPU de rendu 2,9 à 4,0 ms, GPU 5,9 à 15,0 ms, draw calls 20 à 31 (scène) et 12 à 98
  (ombres), triangles 10k à 70k.
- Nos scripts : `mouvement` 0,2 ms par frame, le reste moins de 0,05 ms.
- Mémoire client environ 1 540 Mo, stable entre les bilans. Serveur : +84 Mo et +683 Instances entre le démarrage et la
  première fin de round (un seul relevé ; suivi sur plusieurs rounds : pas de fuite, voir #95 plus haut).
- 22 000 warnings « Memory tracking is currently disabled » : l'overlay lisait les catégories de mémoire, que le client
  publié ne suit pas. Corrigé (`MemoryTracker.readTags`).

Conclusion : le GPU et la map ne sont plus en cause dans le client publié. La géométrie de la map (fusion des coins,
plafonds, faces jamais vues) n'est pas retouchée tant qu'une mesure ne la désigne pas. Le bilan en qualité 10
(ci-dessus) confirme que le client publié tient le rythme.

## Mesure du 2026-11-06 (Studio, Dizzy, fenêtre de jeu 1291×647, qualité auto, 5 morts, perso immobile)

Première mesure avec l'overlay, pilotée par le MCP. Le perso ne bouge pas, car la simulation de touches n'atteint pas
le jeu : surf et combat restent à mesurer à la main, dans le client publié.

- Rythme : 51 à 60 FPS médian, p99 de 24 à 47 ms. Les pics de 135 et 344 ms tombent sur les spawns (chargement du
  personnage et du viewmodel).
- **Le GPU limite, pas nos scripts** : GPU de 11 à 18 ms contre 4 à 5 ms de CPU de rendu, sur une petite fenêtre. En
  plein écran 1080p, le GPU dépasse probablement les 16 ms d'une frame à 60 FPS. Les draw calls de la passe d'ombres
  (15 à 78) dépassent ceux de la scène (13 à 33). Audit de la map : 15 300 pièces sur 16 000 projettent une ombre, dont
  6 300 de moins de 2 studs, et 4 nappes de nuages translucides de 3 000 × 3 000. Pistes à essayer en premier
  (#88) : `CastShadow` coupé sur les petites pièces et les plafonds, nappes de nuages.
- Nos boucles coûtent moins de 0,3 ms par frame au total (`mouvement` environ 0,1 ms, `menu 3D` 0,45 ms dans le menu).
- **Fuite confirmée** : `mouvement` passe à 2, puis 3,6, puis 4,9 appels par frame au fil des respawns. `MovementController.init`
  branche un nouveau Heartbeat à chaque spawn sans débrancher l'ancien (l'ancien sort tout de suite, car `hrp.Parent`
  vaut nil, mais garde en vie sa closure et l'ancien personnage). Le nombre d'Instances reste stable (71 625), donc les
  personnages sont bien détruits côté moteur. Le coût monte avec le nombre de morts dans une session (#77).
  Corrigé (#88) : la connexion est gardée et débranchée au spawn suivant.
- Mémoire client en Studio : de 1 650 à 2 150 Mo, dont l'essentiel en `Internal` et `LuaHeap` (Studio et plugins
  compris). Ce chiffre ne se compare qu'au client publié.

## Mesure du 2026-11-03 (Studio, carte ville, environ 150 s de jeu)

- 60 FPS médian, p99 entre 19 et 22 ms. 5 `HITCH` de 35 à 58 ms, sans passage du GC (`gcΔ` faible) : la performance
  n'est pas la cause principale.
- Cause dominante : 54 `STUTTER` signalés avec `timing_rendu_vs_heartbeat`. Le `dt` de Heartbeat (de 14 à 21 ms) varie
  indépendamment du `dt` rendu, et le perso avance de `vitesse × hbDt` à chaque image affichée. Le déplacement par
  image varie donc d'environ 30 %. C'est invisible à basse vitesse, mais à 200 studs/s cela fait plus d'un stud
  d'écart, d'où des saccades surtout en surf rapide, sans scénario reproductible.
- Cause secondaire : 13 `position_hors_simulation` au sol (déplacement 30 à 45 % supérieur à la vitesse simulée),
  probablement liés au step-up ou à la projection de pente.
- `ROTATION` : environ 3 alertes par seconde. Ce sont plus probablement les rapports de la souris répartis
  irrégulièrement entre les frames (souris 125 Hz à 60 FPS : 2 ou 3 rapports par frame) qu'un bug.

## Pièges connus

- **Une longue liste de filtre rend chaque rayon lent** (#370) : le coût d'un `workspace:Raycast` croît avec le nombre
  d'instances de `FilterDescendantsInstances`, pas avec la scène. Mesure sur Dizzy (1 260 rayons de 313 studs en
  moyenne entre les points d'apparition, serveur Studio) : 2,1 µs avec `{ map }` en inclusion, 2,3 à 2,8 µs sans
  filtre ou avec 9 instances en exclusion, **270 µs avec les 12 015 pièces opaques listées une à une**. Le choix du
  point d'apparition (`SpawnManager`, jusqu'à 36 points × 7 ennemis) coûtait ainsi 6 à 25 ms par apparition, et 80 ms
  quand les 7 bots apparaissaient dans la même frame. Règle : filtrer par un ancêtre (la map, un dossier), et écarter
  les pièces à traverser après coup avec `MapGeometry.castThrough` (6,2 µs par rayon, mêmes résultats sur les 1 260
  rayons).

- Interpoler la position de la caméra entre deux `Heartbeat` (ancien `FPSCamera.updateRoot`, supprimé) crée des
  saccades : `Heartbeat` tourne une fois par frame, pas à 60 Hz fixe, donc l'`alpha` basé sur `os.clock()` varie d'une
  frame à l'autre. Le mouvement tourne maintenant sur le rendu, l'interpolation n'a plus lieu d'être.
- Tronquer `dt` (ancien `math.min(dt, 1/30)`) fait voir un `HITCH` deux fois : l'image fige, puis le déplacement est
  trop court. Découper en pas (`StepTiming`).
- Un ressort ou un amortisseur intégré par frame (Euler semi-implicite avec `dt` brut) diverge quand `ω·dt` dépasse
  environ 0,83 : le balancement du viewmodel (`SWAY_SPEED` 18) est parti à 1 000 000 studs sous ~22 i/s, par exemple
  fenêtre Studio sans le focus (#304). Toute intégration par frame se découpe en pas de ≤ 1/40 s (`SpringRules.step`,
  un seul pas dès 40 i/s, donc rendu inchangé à 60) et se teste à 10 i/s. Tronquer `dt` ne suffit pas (cf. ci-dessus) :
  `SpringRules` ne plafonne qu'au-delà de 0,25 s.
