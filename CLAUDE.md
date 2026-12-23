# CSGO

## Overview

Projet Rojo qui synchronise une expérience Roblox depuis l'arborescence `src/`.

## Où trouver quoi

Lire le document du domaine avant de travailler dessus, et seulement celui-là.

| Sujet | Document |
|---|---|
| Où se trouve un comportement, rôle de chaque fichier | `docs/architecture.md` |
| Modifier ou ajouter une arme (`.rbxm`), skin, aperçu three.js, publier un asset ou un mesh | `docs/assets.md` |
| Créer ou modifier un écran, direction artistique, captures de référence (`docs/ui/captures/`) | `docs/ui.md` |
| Créer ou modifier une animation d'arme | `docs/animations.md` |
| Modifier la map (générateur, export, règles des rampes) | `docs/maps.md` |
| Bots : plan de navigation, suivi de chemin, debug `DebugBots`/`DebugNav` | `docs/bots.md` |
| Saccades, performance, overlay F3, fuites mémoire, sonde `FrameProbe` | `docs/performance.md` |
| Anti-triche : menaces, validations serveur des remotes, plan | `docs/anticheat.md` |
| Chat : interface, limites serveur, journal des messages (webhook), commandes admin `/mute` `/kick` | `docs/moderation.md` |
| Argent réel : packs Robux, `ProcessReceipt`, objets aléatoires payants (`PolicyService`) | `docs/economie.md` |
| Analytics : funnels, économie, départs et blocages (`AnalyticsService`, Creator Hub) | `docs/analytics.md` |
| Page du jeu : miniatures, vidéo, mise en ligne et test A/B dans le Creator Hub | `docs/promo.md` |
| Retours d'expérience datés (historique, le document du domaine prime) | `docs/notes/` |

## Labels des issues

Toute issue créée (y compris un problème noté hors périmètre) porte **1 type, 1 ou 2 scopes et 1 priorité** :

- `type:` `bug`, `feature`, `refactor`, `docs`, `question` (analyse sans changement prévu, pas de scope ni de priorité obligatoires).
- `scope:` `movement`, `weapons`, `animation`, `map`, `ui`, `gameplay` (rounds, spawn, mort, score), `bots`, `anticheat`, `perf`, `audio`, `player-data` (stats, inventaire, rôles), `tooling` (worktrees, CI, outils).
- `priority:` `high` (cassé ou bloquant pour jouer), `medium` (prochaines tâches), `low` (finition, confort).
- `status:` optionnel : `blocked` (attend une autre issue ou PR), `needs-ref` (vidéo ou son de référence à obtenir d'abord).

Pas de labels sur les PR : elles renvoient à leur issue par `Closes #<n>`.

## Capitaliser

Quand une tâche révèle un piège, une règle ou une piste rejetée qui resservira, l'ajouter dans la même PR au document du domaine (créer `docs/<domaine>.md` si le sujet revient et n'a pas de document). N'ajouter à ce fichier qu'une règle utile à presque toutes les tâches. Si le code contredit une doc, corriger la doc.

## Workflow d'une tâche (feature, bug…)

1. Créer le worktree et démarrer son serveur Rojo : `.\scripts\csgo-worktree.ps1 <feature|fix>/<n>-<slug>` (le thread T3
   courant est inscrit comme propriétaire pour le nettoyage). Travailler uniquement dans ce worktree.
2. Implémenter, puis `bash tools/check.sh` dans le worktree. Vérifier en jeu via le MCP Studio si le changement le demande,
   en réservant Studio d'abord (voir « Studio et Blender partagés ») et en le libérant dès la vérification finie.
3. Besoin d'un avis de l'utilisateur (gameplay, rendu, UI) : lui donner le port Rojo du worktree (`34872+N`), la procédure
   de connexion Studio ci-dessous, et le scénario à suivre (étapes, ce qu'il faut observer). Attendre son retour.
4. Fonctionnement vérifié (et validé par l'utilisateur si l'étape 3 s'appliquait) : commit, push, `gh pr create --base main`
   avec `Closes #<n>` dans la description si une issue est liée.
5. Merger soi-même, sans attendre d'ordre (règle propre à ce dépôt, elle remplace le « pas de merge sans ordre explicite »
   des consignes globales) : une fois la CI verte, `gh pr merge <n> --merge`. Si l'étape 3 s'appliquait, ne merger qu'après
   le retour positif de l'utilisateur. CI rouge : corriger, ne pas merger. Puis fermer le thread (settle via
   `t3_thread_organize`). Exception : un thread délégué par un relecteur (voir « Délégation ») ne merge jamais, c'est le
   relecteur qui merge.
6. Le nettoyage automatique arrête Rojo une fois le thread fermé, et supprime le worktree et la branche locale une fois la
   PR mergée (à la main : `.\scripts\csgo-worktree.ps1 <branche> -Remove`).

Rubrique « Trouvé » du compte rendu : chaque point qui mérite une tâche à part (bug, amélioration, dette, outillage)
devient une issue, créée sans demander et labellisée selon « Labels des issues ». Chercher d'abord une issue ouverte qui
le couvre (`gh issue list --search "<mots-clés>"`) et la compléter plutôt que d'en créer une en double. Le compte rendu
donne le numéro de chaque issue ; seules les remarques mineures, sans suite à donner, restent de simples mentions.

L'utilisateur est le client : il juge ce qui se voit en jeu (gameplay, rendu, UI, périmètre d'une feature) et ne relit pas
le code. Les choix techniques (structure, refactor, tests, outillage, doc) se tranchent sans lui être soumis ; les comptes
rendus décrivent ce qui change en jeu et comment le tester. Une action destructive (suppression de données, force-push,
modification hors du dépôt) se confirme toujours avec lui.

## Périmètre et vérification

- **Mouvement :** ne pas modifier le système de mouvement (`MovementConfig`, physique du surf, bhop, air strafe) hors
  d'une issue qui le demande. Un effet de bord constaté se signale, il ne se corrige pas en passant.
- **Mesurer avant de promettre :** tout effet de gameplay annoncé (vitesse, dégâts, cadence, hauteur, temps) se mesure
  avant et après le changement (test Lune, `DebugPlaytest`, sortie console), et les deux valeurs figurent dans le compte
  rendu ou la PR. Sans mesure, écrire « non mesuré », jamais « corrigé ».
- **Comparer avant de montrer :** un rendu (modèle, skin, animation, écran) se compare soi-même à la référence, au même
  cadrage et au même FOV, avant d'être montré à l'utilisateur. Lister les écarts constatés ; ne pas lui déléguer cette
  première comparaison.
- **Relevé de référence complet, trous remontés :** avant de construire d'après une référence, la relever sur toute la
  plage visible, pas sur quelques images. Toute image restée « indéterminée » ou « peu sûre » devient une question
  fermée posée à l'utilisateur (gros plan, lectures A / B) avant de construire : sinon la variante extrapole, et on
  lui annonce « conforme à la référence » ce qui n'a pas été mesuré. Un compte rendu dit ce qui est mesuré et ce qui
  ne l'est pas.

## Délégation

Pour déléguer des tâches de ce dépôt (`/delegate`, `/triage`), suivre aussi le skill de projet `delegation-csgo`
(`.claude/skills/delegation-csgo/SKILL.md`) : tâches classées selon leur besoin de Studio, au plus 2 en parallèle.

**Implémentation : le thread de discussion relit, un délégué produit.** Le thread avec lequel l'utilisateur parle d'une
implémentation ne la code pas lui-même : il tranche les décisions avec l'utilisateur, délègue la production à un autre
thread, puis juge le résultat avec un regard extérieur. But : ne plus partir sur une interprétation qui n'est pas la
bonne, ou s'arrêter sur un résultat moyen, sans que personne ne le confronte à la demande.

- **Brief** : la demande dans les mots de l'utilisateur, les décisions prises, les références (et ce qu'il faut en
  retenir), les critères visibles de réussite, et des **étapes de livraison** : le délégué s'arrête à chacune (statut
  `A_RELIRE`) avec captures, mesures et variantes A/B/C, et ne publie aucun asset ni ne merge.
- **Relecture à chaque étape** : comparer le livrable à la demande et aux références, point par point, avec un avis franc.
  Pas au niveau : renvoyer au délégué (`t3_thread_send`) des retours précis et chiffrés, sans montrer l'étape à
  l'utilisateur. Au niveau : la montrer à l'utilisateur (captures, vidéo, scénario de test, lettres à choisir), puis
  transmettre son retour au délégué.
- **Plafond de passes par délégué** : un même délégué reçoit au plus **3 passes** (livraison initiale + 2 renvois de
  retours). Au-delà, ou dès que son fil devient lourd (comptes rendus à rallonge, compactages), ne plus lui renvoyer
  d'envoi : lancer un **thread neuf** (`t3_thread_launch`) dans le même worktree, avec un brief autonome et court
  (décisions acquises, état de la branche et fichiers utiles, ce qui reste, retours à appliquer), puis arrêter l'ancien.
  Raison : un fil qui empile les passes accumule du contexte, coûte cher et force l'utilisateur à compacter.
  Le relecteur applique la même discipline : il garde ses comptes rendus courts et ne recopie pas les captures ni les
  sorties dans son fil.
- **Merge** : par le relecteur, une fois la dernière étape validée par l'utilisateur et la CI verte.

## Worktrees (travail en parallèle)

Une branche = un worktree `worktrees/csgo-<slug>/` (slug = branche avec `/` → `-`) = un `rojo serve` sur son propre port.
Script idempotent, à relancer au début de chaque tâche (PowerShell, depuis la racine du checkout principal) :

```powershell
.\scripts\csgo-worktree.ps1 feature/x             # crée/réutilise, lance rojo serve, vérifie [OK (200)]
.\scripts\csgo-worktree.ps1 fix/y -Base feature/x # nouvelle branche depuis une autre base (défaut : main)
.\scripts\csgo-worktree.ps1 feature/x -NoUp       # sans démarrer Rojo
.\scripts\csgo-worktree.ps1 feature/x -Stop       # arrête Rojo
.\scripts\csgo-worktree.ps1 feature/x -Remove     # arrête Rojo, supprime le worktree (branche gardée)
```

- Ports par slot N : checkout principal = slot 0 = `34872` (`rojo serve` lancé à la main), worktrees `34872+N` (34873, 34874…).
- Port, pid et journal du serveur d'un worktree : `worktrees/.run/<slug>.port|.pid|.log` (hors du worktree, rien de versionné).
- Le script écrit `.claude/settings.local.json` dans le worktree (exclu de git) : la session peut écrire dans
  `worktrees/.briefs` (compte rendu du brief) et `%TEMP%` malgré `blockWritesOutsideWorkingDirectories`. Les réglages
  déjà présents dans ce fichier sont conservés.
- Connecter Studio à un worktree (le plugin Rojo ne se connecte qu'en mode **Edit** ; en Play il renvoie
  `Http requests can only be executed by game server`) :
  1. Studio en mode Edit (arrêter le playtest s'il tourne), Disconnect dans le plugin Rojo s'il est connecté ailleurs.
  2. Plugin Rojo : saisir le port du worktree (affiché par le script), Connect.
  3. Pour revenir au checkout principal : Disconnect, port `34872`, Connect.
- Lancer `bash tools/check.sh`, `rojo build` et `lune run …` depuis le worktree concerné.
- Nettoyage auto (registre `worktrees/.owners.json`) : `scripts/csgo-worktree-cleanup.ps1` arrête Rojo quand les threads T3
  du worktree ne sont plus actifs (settled, archivés), et supprime le worktree quand la PR de la branche est mergée
  (ou fermée sans merge) et que tout est poussé ; la branche locale est aussi supprimée si la PR est mergée. Une session
  qui tient le verrou Studio de la branche, inscrite ou non (relecteur, thread lancé dans un worktree existant), garde
  son Rojo tant que son thread est actif ou qu'elle a écrit son transcript depuis moins de 30 min ; elle ne retient pas
  un worktree dont la PR est close (#718). Fermer ou archiver un thread ne supprime jamais rien à lui seul. Tâche
  planifiée (toutes les 10 min, à réinstaller sur un nouveau poste) : `scripts/install-cleanup-task.ps1`. À chaque passage, elle avance aussi le checkout principal sur `origin/main`
  (fast-forward, seulement s'il est sur `main` sans modification). Une modification non commitée laissée dans le checkout
  principal bloque cette avance, et la tâche tourne alors avec d'anciens scripts : la raison est dans
  `worktrees/.cleanup.log` (`MAJ main SAUTEE`, #811).
- Tests de limites des scripts (bac à sable jetable dans `%TEMP%`, faux `gh`/T3/Rojo, ~10 min, Windows seulement, hors CI) :
  `Import-Module Pester -RequiredVersion 3.4.0; Invoke-Pester tests/scripts`. À lancer après toute modification de
  `scripts/csgo-worktree*.ps1` ; un cas limite découvert devient un test dans `tests/scripts/worktree.Tests.ps1`.
  Plus court (~5 min) : un `Invoke-Pester tests/scripts -TestName '<Describe>*'` par processus, en parallèle.
  Ces scripts doivent aussi marcher sous Windows PowerShell 5.1 (`powershell -File`) : pas d'option propre à pwsh 7 (#835).

## Studio et Blender partagés

Une seule fenêtre Studio sert tous les worktrees (elle ne suit qu'un serveur Rojo à la fois) : les tâches se la relaient
par un verrou, `worktrees/.run/studio.lock`. Faire d'abord tout ce qui se passe de Studio (code, `check.sh`, tests Lune,
`rojo build`, Blender sans interface), puis ne garder Studio que le temps de la vérification :

```powershell
.\scripts\csgo-worktree.ps1 <branche> -AcquireStudio                # réserve, ou code 2 avec le détenteur
.\scripts\csgo-worktree.ps1 <branche> -AcquireStudio -WaitStudio 20 # attend jusqu'à 20 min
.\scripts\csgo-worktree.ps1 <branche> -ReleaseStudio                # libère (aussi fait par -Stop et -Remove)
.\scripts\csgo-worktree.ps1 <branche> -StudioStatus                 # détenteur et port auquel Studio est connecté
```

- Réserver avant toute action Studio (MCP, connexion du plugin, demande de test à l'utilisateur), libérer juste après.
  Code 2 : continuer le travail sans Studio et réessayer plus tard, ou attendre avec `-WaitStudio`. Ne jamais déconnecter
  Studio d'un autre worktree sans le verrou.
- Avec le plugin Rojo « CSGO autoconnect » (`tools/rojo-plugin/README.md`, `install.ps1` une fois par poste), la
  réservation connecte Studio au worktree toute seule (patch accepté sans clic), et la libération le renvoie sur `34872`.
  Sinon (plugin officiel, Studio en Play), la réservation indique s'il faut faire Disconnect et le port à saisir.
  Il ne suit que la place publiée de CSGO (ouverte depuis Roblox, pas un `.rbxlx` local) : cf. son README.
- Le verrou retient les sessions qui l'ont pris pour sa branche (et leurs threads T3) : tant que l'une d'elles
  travaille (thread actif, ou transcript écrit depuis moins de 30 min), le nettoyage n'arrête pas son Rojo et une autre
  branche ne le reprend pas. Il est repris d'office si son worktree est supprimé ou son Rojo arrêté, ou si ni ces
  sessions ni les threads inscrits de la branche ne sont plus actifs : un agent qui s'arrête sans libérer ne bloque pas
  les autres. Une session seule à le tenir peut le déplacer sur une autre branche.
- Une tâche qui attend l'avis de l'utilisateur garde le verrou jusqu'à son retour : regrouper ces demandes.
- Blender : la session avec interface (MCP `blender`) est unique et sert une tâche à la fois. Les traitements par
  script passent par `blender -b --factory-startup` (un processus par commande, parallélisable), cf. `docs/maps.md` et
  `docs/animations.md`. Blender n'est pas dans le PATH : dans les commandes des docs, `blender` désigne
  `"/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"` (bash).

## Rojo Mapping

- `src/shared` -> `ReplicatedStorage/Shared`
- `src/server` -> `ServerScriptService/Server`
- `src/client` -> `StarterPlayerScripts/Client`
- `src/first` -> `ReplicatedFirst` (écran de chargement, cf. `docs/ui.md`)
- `assets/rbx/ViewModels/<Nom>.rbxm` -> `ReplicatedStorage/ViewModels/<Nom>` (viewmodels FPS, aussi clonés pour l'arme 3P)
- `assets/rbx/Tools/<Nom>.rbxm` -> `ReplicatedStorage/Tools/<Nom>` (Tools des armes, attribut `ViewmodelName` ; donnés par le serveur selon l'inventaire, `StarterPack` vide, cf. `InventoryStore`)
- `assets/rbx/Skins/<Viewmodel>/<skin>.model.json` -> `ReplicatedStorage/Skins/<Viewmodel>/<skin>` (SurfaceAppearance des skins d'arme, générées par `tools/skins/make_rbx.py`, cf. `docs/assets.md`)
- `assets/rbx/Maps/<Nom>.rbxm` -> `Workspace/Maps/<Nom>` (une map par fichier, générées par `tools/map/build_*.luau`, une par round en rotation : `GameConfig.MAP_ROTATION`, cf. `docs/maps.md`)
- `assets/rbx/Materials/<Nom>.rbxm` -> `MaterialService/<Nom>` (MaterialVariant des maps, cf. `docs/maps.md`)
- `assets/rbx/Props/<Nom>.rbxm` -> `ReplicatedStorage/Props/<Nom>` (modèles de décor clonés par le jeu : caisse du shop, cf. `docs/assets.md`)

## Viewmodels et Tools (.rbxm)

Procédures complètes (export, ajout d'une arme, publication Open Cloud) : `docs/assets.md`. L'essentiel :

- Les viewmodels et les Tools sont des `.rbxm` versionnés (Git LFS) et synchronisés par Rojo. Toute modification faite dans Studio est perdue si elle n'est pas réexportée, et une instance ajoutée à la main y est supprimée à la connexion.
- **Ne jamais réécrire un `.rbxm` pendant que Studio est connecté à ce serveur Rojo** (export, `git checkout`, `git pull`…) : les `Model` perdent leur `PrimaryPart` et une instance créée à la main peut se retrouver en double.
- **Réparation : Disconnect puis Connect, et accepter le patch de rattrapage.** Ne pas sauvegarder la place avant.

## Interface et direction artistique

Avant de créer ou modifier un écran, lire `docs/ui.md` : direction « Ligne de mire », pistes rejetées, construction du menu, pièges
et écrans restant à refaire. L'essentiel : l'interface est faite de la matière du jeu, et une idée 3D se prototype dans le moteur.

## Animations de viewmodel

Avant de créer ou modifier une animation d'arme, lire `docs/animations.md` (méthode, outils, pièges). L'essentiel :

- Partir d'une vidéo de référence fournie par l'utilisateur et ne pas itérer sur des descriptions.
- Faire valider les poses, puis le mouvement avec une vidéo côte à côte (`tools/anim/side_by_side.py`), **avant de publier**,
  même si l'utilisateur demande de finir. Des images fixes justes ne garantissent pas un mouvement juste.
- Rendre dans Studio au FOV du jeu (90°) et juger le cadrage en 16:9, pas dans Blender avec un volume à la place de l'arme.

## Notes

- Garder `default.project.json` synchronisé avec l'arborescence `src/` (mappings Rojo).
- Consigne de lecture : pour les revues de code, analyses ou demandes de modification, ne lire que les fichiers strictement concernés par l'étape ou la demande.
- Évitez d'analyser ou d'indexer l'ensemble du dépôt sauf si la tâche l'exige explicitement. Quand vous consultez des fichiers, précisez lesquels dans votre message ou votre PR.

## Common Commands

```bash
rojo serve                  # checkout principal, port 34872 (worktrees : scripts/csgo-worktree.ps1)
rojo build -o "CSGO.rbxlx"
bash tools/check.sh         # selene + stylua --check + luau-lsp analyze sur src/, puis tests Lune
lune run tests/run.luau     # tests unitaires seuls
bash tools/check.sh --fix   # idem, en appliquant le formatage StyLua
```

## Outillage qualité

- Outils gérés par Rokit (`rokit.toml`) : `rojo`, `stylua`, `selene`, `luau-lsp`, `lune`. Binaires dans `~/.rokit/bin` ; installer avec `rokit install`.
- Configs : `stylua.toml` (tabs, guillemets doubles, 120 colonnes), `selene.toml` (std roblox, règles par défaut), `.luaurc` (mode `nonstrict`).
- Les fichiers de constantes (`CameraConfig`, `GameConfig`, `MovementConfig`) sont exclus de StyLua via `-- stylua: ignore` pour garder l'alignement en colonnes : respecter cet alignement à la main quand on les modifie.
- Après toute modification de code `.luau`, lancer `bash tools/check.sh` et ne pas introduire de nouvel avertissement.
  Lire sa sortie complète : jamais de `grep`, `tail`, `head` ni filtre par mot-clé (une erreur luau-lsp ou StyLua masquée
  ainsi n'est vue qu'en CI). Seul le code de sortie et la sortie entière font foi.
- Tests unitaires (Lune, hors Roblox) dans `tests/specs/*.spec.luau` : chaque spec retourne `function(T, Loader)`. `Loader.new({ Players = mock }, { task = fake }?):require("src/...")` charge un module de `src/` en simulant `game:GetService`, `WaitForChild` et le `require` d'Instances Rojo (pas `script`), avec des globales simulées en option ; les services non simulés lèvent une erreur. Seuls les modules sans raycast/`workspace` sont testables (physique pure, `Validator`, `RoundManager`). Ajouter un test pour toute correction de bug physique.
- Git LFS : les binaires d'assets (`*.blend`, `*.fbx`, `*.obj`, images, sons) sont suivis par LFS via `.gitattributes`. Installer `git lfs` puis `git lfs install` avant de cloner. Un nouveau format binaire doit être ajouté à `.gitattributes` avant son premier commit. Les `.rbxm` de `assets/rbx/` sont aussi en LFS (le checkout de la CI utilise `lfs: true`).
- CI GitHub Actions (`.github/workflows/ci.yml`) : sur chaque PR et push sur `main`, lance `tools/check.sh`, `rojo build`, puis `tools/rbxm/verify_place.luau`. Les définitions de types luau-lsp sont téléchargées pour la version déclarée dans `rokit.toml`.

## Roblox Studio MCP

- Le serveur MCP `Roblox_Studio` (officiel, intégré à Studio) est configuré en scope local. Studio doit être ouvert avec "Enable Studio as MCP server" activé.
- **Ne jamais modifier de scripts via le MCP** (`multi_edit`, `execute_luau` qui écrit dans `Source`, etc.) : la synchro Rojo va uniquement des fichiers vers Studio, toute modification de script faite dans Studio sera écrasée ou perdue. Le code se modifie exclusivement dans `src/`.
- Usages du MCP : inspecter la scène (`search_game_tree`, `inspect_instance`), construire la map et les objets du workspace (rampes de surf, spawns, décor), chercher et insérer des assets, playtester (`start_stop_play`, simulation d'input, `get_console_output`, `screen_capture`) pour vérifier un comportement.
- **Appels MCP courts :** ne jamais attendre dans un `execute_luau` (boucle, `task.wait` long) : un appel qui attend peut
  rester bloqué des heures et figer Studio pour tous les worktrees. Lancer l'action (`task.spawn`), puis lire le résultat
  par un appel suivant (`get_console_output`).
- **Piloter le jeu par attributs ou remotes** (`DebugPlaytest`, `DebugBots`, `DebugInGameMenu`) : un `require` depuis le
  MCP charge une autre instance des modules (un `GameStateController.requestPlay` n'agit pas sur le vrai client). Lancer
  une partie par le helper `DebugPlaytest`, pas par `RequestSpawn:FireServer()` : sinon le client reste sur le menu,
  envoie des positions non physiques (faux positifs anti-triche) et bloque l'input simulé.
- Les éléments créés dans le workspace via le MCP ne sont pas dans `src/` : penser à sauvegarder la place dans Studio.
- Helper de playtest (Studio uniquement, inactif hors Studio) : vérifie en une commande l'équipement, l'attaque, le son et les dégâts d'une arme. Playtest lancé, en contexte `Server` (`execute_luau`), avec un nom d'outil ou un numéro de slot (ordre alphabétique) :
  ```lua
  game.Players:GetPlayers()[1]:SetAttribute("DebugPlaytest", "AWP")
  ```
  Puis `get_console_output`, lignes préfixées `[DebugPlaytest]` : un `PASS`/`FAIL` par étape (SPAWN, EQUIP, TARGET, AIM, VIEWMODEL, ATTACK, SOUND, DAMAGE, STILL_EQUIPPED) et un `RESULT` final. `VIEWMODEL` échoue si le viewmodel n'est pas devant la caméra ou si son modèle source est abîmé (`PrimaryPart` absent, enfant en double, joint cassé). L'attribut revient à nil en fin de run. La cible `DebugDummy` reste en jeu jusqu'au run suivant.
