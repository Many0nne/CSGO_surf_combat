# Analytics (#527)

Savoir à quelle étape les joueurs décrochent (ils quittent le jeu) ou restent bloqués, avec les tableaux de bord de
Roblox (`AnalyticsService`, Creator Hub), sans service externe. Le gameplay ne change pas d'après ces données dans la
même tâche : une issue par correction, une fois les premières données collectées.

## Architecture

| Rôle | Fichier |
|---|---|
| Seul appelant de `AnalyticsService` : état de chaque joueur, funnels, économie, événements | `src/server/analytics/Analytics.luau` |
| Constantes : écrans, étapes, noms d'événements et de champs, classes bornées (pur, testé) | `src/shared/AnalyticsRules.luau` |
| Écran courant du client, relevé toutes les 0,5 s, envoyé au changement | `src/client/systems/analytics/AnalyticsClient.luau` |
| Branchement (remote, rappels, morts, manches, départs) | `src/server/init.server.luau` |
| Tests (faux `AnalyticsService`, horloge simulée) | `tests/specs/Analytics.spec.luau` |

- **Le client ne décide rien.** Il signale seulement son écran (remote `AnalyticsScreen`, une valeur de
  `AnalyticsRules.SCREENS`, garde `RemoteGuard` : énumération, 3/s, rafale 6). Funnels, durées et événements sont tirés
  par le serveur de cet écran et de ce qu'il sait déjà (apparition, tirs acceptés, dégâts, morts, achats, reçus). Un
  client modifié ne peut que fausser ses propres étapes de menu, pas l'économie ni les étapes de partie.
- **Studio n'envoie rien** : `init.server` ne donne pas le service au module, qui écrit chaque envoi en console
  (`[Analytics] <joueur> funnel Session 2 Menu`, `[Analytics] <joueur> événement Mort = 1 [B3, chute]`…). Playtests et
  `DebugPlaytest` restent donc hors des tableaux de bord, et ces lignes servent à vérifier un branchement.
- **Jamais d'erreur dans le jeu** : chaque point d'entrée est sous `pcall` ; un appel refusé par `AnalyticsService`
  (limite de débit, argument) est signalé une fois par méthode (`[Analytics] LogFunnelStepEvent refusé : …`).
- **Cardinalité** : aucun identifiant libre ni position brute dans les champs. Valeurs possibles : écrans (13), zones de
  la map (16), causes de mort (3), classes de manches (5), ancienneté (3), ids de caisses, de tenues et de packs (quelques-uns).
  Trois champs au plus par événement (`CustomField01..03`).

## Écrans signalés par le client

`loading` (écran de chargement), `playing` (en partie : arrivée, vivant, mort ou bannière, précisé par le serveur),
`menu_home` (onglet INVENTAIRE ; page d'arrivée du menu jusqu'à l'étape Podium du lobby), `menu_shop`, `menu_infos`, `menu_learn`, `menu_settings`, `menu_feedback`, `menu_lobby` (lobby, #523 ; page d'arrivée du menu depuis l'étape Podium du lobby : comparer les durées et les départs avant / après avec prudence), `shop_detail` (détail d'une
caisse), `shop_outfit` (détail d'une tenue au portant, #543 ; plus émis depuis le retrait du portant, #792), `crate_opening` (roulette d'ouverture et écran de résultat, #792 ; avant : animation 3D dans la salle), `credit_packs` (fenêtre des packs Robux). Composés dans
`init.client` (`LoadingScreen.isCovering`, `GameStateController.getState`, `ShopScreen.analyticsScreen`,
`MainMenu.getPage`). Un écran tenu moins de 0,5 s peut ne pas être vu.

## Funnels

Une étape n'est envoyée qu'une fois par funnel (par session, par visite du shop). Les tableaux de bord comptent les
joueurs (ou sessions) qui ont atteint chaque étape : la chute d'une étape à la suivante montre où l'on décroche.

### Onboarding (`LogOnboardingFunnelStepEvent`)

Seulement pour un **nouveau joueur** : aucune statistique enregistrée au chargement (`StatsStore.isNewcomer`). Les étapes
atteintes avant la fin du chargement sont gardées puis envoyées dans l'ordre ; rien pour un habitué, ni si le
chargement échoue, ni sur un serveur d'entraînement. Un joueur dont la visite n'a rien enregistré dans ses
statistiques (ni kill ni mort comptés, aucune manche finie ; une mort par un bot ne compte pas, une chute oui) est encore
« nouveau » à sa visite suivante ; ses étapes déjà atteintes sont alors renvoyées.

| Étape | Nom | Émise par |
|---|---|---|
| 1 | Chargement terminé | premier écran autre que `loading` (`Analytics.screen`) |
| 2 | Menu affiché | premier écran du menu |
| 3 | Clic sur JOUER | passage d'un écran du menu à `playing` (l'enchaînement des manches reste en `playing`) ; depuis #523, JOUER ouvre le lobby (`menu_lobby`) : l'étape compte l'entrée en partie par LANCER |
| 4 | Premier spawn | personnage gardé (`onCharacterAdded`, `Analytics.spawned`) |
| 5 | Premier tir | `ShotFired` relayé, ou coup de couteau (`WeaponAction` Shoot) |
| 6 | Premier dégât infligé | touche qui fait baisser des PV (`onHitVerdict`) |
| 7 | Premier kill | tueur joueur d'une mort comptée (`onDeathCounted`) |
| 8 | Première mort | victime joueur d'une mort comptée |
| 9 | Première manche finie | `onRoundEnd` de `RoundManager`, joueur en jeu |
| 10 | Deuxième manche commencée | apparition après une manche finie |

### Session (`LogFunnelStepEvent`, funnel `Session`)

Un `funnelSessionId` par visite (GUID à l'arrivée).

| Étape | Nom | Émise par |
|---|---|---|
| 1 | Arrivée | `PlayerAdded` |
| 2 | Menu | premier écran du menu |
| 3 | En partie | première apparition |
| 4 | 1 manche jouée | première fin de manche |
| 5 | 3 manches jouées | troisième fin de manche |
| 6 | Retour au menu | `LeaveRound` (MENU PRINCIPAL du menu en partie) |
| 7 | Départ | `PlayerRemoving` |

### Tutoriel (funnel `Tutoriel`, #702)

Un `funnelSessionId` par passage dans le tutoriel (`Analytics.tutorialStep`) : première visite, ou REJOUER LE TUTORIEL
depuis APPRENDRE. Champ 1 : `first` ou `replay`, pour lire séparément les nouveaux joueurs. Une étape n'est envoyée
qu'une fois par passage (une chute qui relance l'étape ne la recompte pas).

| Étape | Nom | Émise par |
|---|---|---|
| 1 | Début | personnage du tutoriel chargé (`TutorialService.start`, après le chargement réussi) |
| 2 | Bhop réussi | `DONE` du bhop accepté par le serveur |
| 3 | Air strafe réussi | `DONE` du strafe |
| 4 | Surf réussi | `DONE` du surf, arrivée vérifiée côté serveur (marge 8 studs) |
| 5 | En partie | première apparition dans la manche après le tutoriel (`TutorialService.noteInGame`) |

La chute de 1 à 2, 3 ou 4 montre l'étape où les nouveaux joueurs abandonnent ; de 4 à 5, un échec de l'entrée en
manche.

### Shop (funnel `Shop`)

Une visite = entrée dans un écran du shop depuis un autre écran (onglet, détail, ouverture, packs) ; l'ouverture et le
retour au détail restent dans la visite.

| Étape | Nom | Émise par |
|---|---|---|
| 1 | Onglet SHOP | entrée dans le shop |
| 2 | Détail d'une caisse | écran `shop_detail` : depuis la page Shop Podium (#792), dès que le joueur choisit une caisse dans la colonne (la page s'ouvre déjà sur la première, comptée `menu_shop` ; un achat de la première sans autre choix saute cette étape) |
| 3 | ACHETER | toute demande `BuyCrate` traitée (refus compris : solde insuffisant, restreint…) |
| 4 | Caisse ouverte | achat réussi (`CrateService.init`, rappel `onBought`) |
| 5 | Skin équipé | `EquipItem` accepté d'un skin obtenu par une caisse achetée pendant la session (rappel de `InventoryStore.init`), compté dans la visite de l'achat |

### Tenues (funnel `Tenues`, #543)

Même `funnelSessionId` que la visite du shop en cours (une visite ouverte si l'achat arrive sans elle). Chaque étape
une fois par visite. L'étape 1 est la vue détail d'une tenue côté client (écran `shop_outfit`, compté comme écran du
shop). Vérifié en Studio le 18/11/2026 : étapes 1, 2 et 3 puis dépense 2 500 (Shop, outfit.mercure).

| Étape | Nom | Émise par |
|---|---|---|
| 1 | Détail d'une tenue | écran `shop_outfit` (vue détail d'une tenue ; plus émis depuis le retrait du portant, #792 : le funnel `Tenues` reste vide tant que les tenues ne reviennent pas) |
| 2 | ACHETER | toute demande `BuyOutfit` traitée (refus compris : déjà possédée, solde insuffisant…) |
| 3 | Tenue achetée | achat réussi (`OutfitService.init`, rappel `onBought`) |
| 4 | Tenue équipée | `EquipItem` accepté (emplacement `outfit`) d'une tenue achetée pendant la session, compté dans la visite de l'achat |

### Packs Robux (funnel `PacksRobux`)

Une visite = une ouverture de la fenêtre des packs. Champ 1 des étapes 2 et 3 : id du pack.

| Étape | Nom | Émise par |
|---|---|---|
| 1 | Packs affichés | écran `credit_packs` |
| 2 | Prompt d'achat | prompt Roblox ouvert par le serveur (`ReceiptService`, rappel `onPrompted`) |
| 3 | Reçu traité | gemmes d'un reçu écrites (`ReceiptService.handle`, rappel `onCredited` ; pas un reçu rejoué) |

## Économie (`LogEconomyEvent`, monnaies `Dollars` et `Gems`, #736)

Deux monnaies (`AnalyticsRules.CURRENCIES`) : `Dollars` (gagnés en jouant, remboursements, missions du jour) et
`Gems` (achetées en Robux). Avant #736, une seule monnaie `Credits`.

| Flux | Type de transaction | Objet (SKU) | Émis par |
|---|---|---|---|
| Source | `Gameplay` | `jeu` | dollars gagnés en jouant (kill, manche, victoire, place ; `DollarGains`, dépendance `credit` de `init.server`) |
| Source | `IAP` | id du pack | gemmes d'un reçu écrites |
| Source | `TimedReward` | `recompense_jour` | mission « Se connecter » récupérée (#731, `MissionService`) ; SKU de la récompense du jour qu'elle remplace (#616), pour garder la même série |
| Source | `TimedReward` | `mission_<id>` | mission facile ou d'adresse récupérée (#731 ; 8 ids) |
| Source | `TimedReward` | `mission_jours_passes` | missions finies un jour passé, versées d'office (#731) |
| Sink | `Shop` | id de la caisse | achat de caisse réussi (prix, dans la monnaie de la caisse : dollars basique, gemmes premium) |
| Source | `Shop` | id de la caisse | remboursement d'un doublon tiré (toujours en dollars) |
| Sink | `Shop` | id de la tenue | achat d'une tenue au portant réussi (prix dans sa monnaie, gemmes, #543) |
| Source | `Gameplay` | `caisse_palier` | doublon d'une caisse de palier du niveau de compte remboursé en dollars (#728, `LevelService`) ; un skin neuf n'émet rien |

Solde final : `WalletStore.balance` de la monnaie après l'opération (pour la dépense en dollars d'une caisse remboursée :
solde final moins le remboursement, le flux réel étant débit puis remboursement).

Ids de caisse depuis #730 : `crate.season1.basic` et `crate.season1.premium` (caisses de saison). Les anciens SKU
`crate.awp.serie1`, `crate.m9.serie1`, `crate.awp.serie2` et `crate.m9.serie2` ne sont plus émis ; comparer les périodes
par gamme (monnaie du flux), pas par id.

## Événements personnalisés (`LogCustomEvent`)

| Événement | Valeur | Champ 1 | Champ 2 | Champ 3 |
|---|---|---|---|---|
| `Depart` | durée de la session (s) | endroit au départ | manches jouées (`0`, `1`, `2-3`, `4-9`, `10+`) | ancienneté (`nouveau`, `habitue`, `inconnu`) |
| `TempsEcran` | temps sur l'écran quitté (s), ≥ 2 s, 100 par session au plus | écran (`partie_<phase>` en partie) | | |
| `MenuAvantJouer` | temps entre la première arrivée au menu et le premier clic sur JOUER (s), une fois | ancienneté | | |
| `MortsSansKill` | longueur de la série, aux paliers 3, 5 et 10 | ancienneté | | |
| `Mort` | 1 | zone de la map (`A1`…`D4`) | cause (`chute`, `bot`, `joueur`) | |
| `NiveauAtteint` (#728) | niveau de compte atteint, un événement par niveau franchi | caisse de palier gagnée (`basique`, `premium`, `aucune`) | classe du niveau (`2-4`, `5-9`, `10-19`, `20-49`, `50-99`, `100+`) | |
| `MissionCommencee` (#731) | 1 | id de la mission | genre (`facile`, `adresse`) | |
| `MissionTerminee` (#731) | 1 | id de la mission | genre | les trois du jour finies (`oui`, `non`) |

- **Endroit au départ** : l'écran du client, ou en partie `partie_arrivee` (apparition en cours, retour au menu),
  `partie_vivant`, `partie_mort`, `partie_resultat` (bannière de fin de manche).
- **Zone** : grille 4 × 4 de la boîte englobante (X, Z) de la map jouée, colonnes `A`→`D` selon X croissant, lignes
  `1`→`4` selon Z croissant (`AnalyticsRules.zone`). Position de la racine au moment de la mort : pour une chute, là où
  le joueur a quitté la map à peu près. Pour situer une zone : `AnalyticsRules.zone` sur une position relevée en jeu.
- Rien de `Mort` ni de `MortsSansKill` sur un serveur d'entraînement.
- **`NiveauAtteint`** (#728) : émis par `LevelService` (rappel `onLevelUp` de `init.server` → `Analytics.levelUp`) une
  fois l'XP de la manche **écrite** (pas sur un rejeu dont le résultat est inconnu), un événement par niveau franchi
  (les premiers niveaux peuvent tomber à plusieurs dans une manche). Rien sur un serveur d'entraînement. Vérifié dans
  Studio le 21/12/2026 (`DebugXp` = 5 100 : niveaux 2 à 10, `basique` aux niveaux 5 et 10). Sert à suivre la vitesse de
  progression réelle face à la simulation (`docs/economie.md`, « Niveau de compte ») et à repérer un compte qui monte
  trop vite (script qui contourne #401).
- **`MissionCommencee`, `MissionTerminee`** (#731) : première avancée du jour, puis objectif atteint (avant toute
  récupération), une fois par mission et par jour. « Se connecter » n'en émet pas (son flux d'économie suffit). Leur
  rapport, par id, dit quelle mission est trop dure ; il remplace les parts supposées de `tools/economy/missions.luau`.
  Vérifié dans Studio le 22/12/2026.

## Lire les tableaux de bord

Creator Hub → l'expérience → **Analytics** :

- **Funnels** : l'onboarding (où décrochent les nouveaux), puis les funnels récurrents `Session`, `Shop`, `Tenues`, `PacksRobux`
  (conversion d'une étape à l'autre).
- **Economy** : sources et puits de `Dollars` et de `Gems` par type de transaction et SKU.
- **Custom events** : `Depart` découpé par le champ 1 donne où l'on quitte le jeu (ex. beaucoup de `menu_home` avec
  `0` manche : bloqués au menu) ; `Mort` découpé par zone et cause montre la rampe où l'on tombe le plus ; `TempsEcran`
  et `MenuAvantJouer` donnent les temps moyens.

Les données apparaissent avec un délai (de l'ordre de quelques heures) et seulement depuis le jeu publié.

## Pièges

- Un nouvel écran du menu doit être ajouté à `AnalyticsRules.Screen` **et** à `SCREENS` (sinon la garde du remote le
  refuse comme malformé et le journalise en violation forte), puis à `AnalyticsRules.menuScreen` ou à
  `ShopScreen.analyticsScreen`.
- Ajouter un champ à un événement : trois au plus, et seulement des valeurs bornées (classes, pas de nombres bruts).
- Les étapes d'un funnel ne se renumérotent pas une fois publiées : les tableaux de bord mélangeraient deux définitions.
  Ajouter une étape en fin de funnel, ou créer un funnel nouveau.
