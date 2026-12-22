# Économie : dollars et gemmes, packs Robux, objets aléatoires payants

Règles d'argent réel du jeu (#395). Stockage des soldes, contrat de `InventoryStore.transact` et achat d'une caisse :
`docs/architecture.md` (« Monnaies », « Achat d'une caisse »). Interface : `docs/ui.md` (« Dollars », « Packs de gemmes »).

## Deux monnaies : dollars gagnés, gemmes payantes (#736, 15/12/2026)

Remplacent les crédits (#391 à #744). Décisions de l'utilisateur :

- **Dollars ($)** : gagnés en jouant (manche jouée, kills, victoire, place ; missions du jour #731).
  **Jamais vendus en Robux** : une caisse payée en dollars n'est donc pas un objet aléatoire payant.
- **Gemmes** : achetées en packs Robux (les anciens Developer Products de crédits), gagnées rarement plus tard (#728,
  #731). Elles paient les caisses premium et les objets choisis sans tirage (tenues ; plus tard vitrine, effets).
- **Deux gammes de caisses**, plus de double prix : **basiques en dollars** (`ShopCatalog.BASIC_PRICE` = 20 000 $,
  environ une par manche, peu de très bons skins) et **premium en gemmes** (`PREMIUM_PRICE` = 100 gemmes = 99 R$, les
  meilleurs skins, objet aléatoire payant). Gamme d'une caisse : champ `range` (`ShopCatalog.currencyOf`,
  `isPaidRandom`). Contenu et chances des deux gammes : « Caisses de saison » ci-dessous (#730).
- **Doublon remboursé en dollars**, en part du prix d'une caisse **basique** (20 / 40 / 70 / 100 % de 20 000 $ =
  4 000 / 8 000 / 14 000 / 20 000 $), même pour une caisse premium : un doublon premium ne rend jamais plus qu'une caisse
  basique, sinon payer des gemmes deviendrait le moyen le plus rapide d'avoir des dollars.
- **Crédits achetés convertis en gemmes, gagnés non convertis** : un enregistrement de crédits (schéma 3) se relit avec
  `purchased` ÷ 5 gemmes (`WalletRules.legacyGems`, arrondi au supérieur, taux des packs), 0 $, reçus et marques gardés ;
  les crédits `earned` sont perdus (décision : pas de conversion de ce qui a été gagné). La conversion non nulle est
  journalisée au chargement (`InventoryStore`). Il se réécrit en schéma 4 sans les anciens champs
  (`WalletRules.isWritable` ne l'accepte que si ses compteurs `earned` et `purchased` sont valides ; toute autre forme
  coupe la sauvegarde). À la
  publication, arrêter les serveurs en cours (« Shut Down All Servers ») : un serveur d'avant refuse un enregistrement
  réécrit en 4 (sauvegarde coupée chez lui, sans l'écraser).
- **Plus de plafond par jour** (piste rejetée : `DAILY_CAP` de #394, « Gains du jour », « PLAFOND DU JOUR ATTEINT »).
  Les rendements décroissants dans la manche et le plafond de manche suffisent à ce que farmer ne paie pas ; 3 h de jeu
  rapportent trois fois 1 h, voulu.
- Interrupteurs séparés : `EconomyRules.EARNING_ENABLED` (gains, solde au menu, « +N $ » : **actifs**) et
  `SHOP_ENABLED` (shop, packs, caisse des trois missions : coupés de #744 à #730, **actifs** depuis #730). Les tenues ont
  leur propre interrupteur, toujours coupé (`InventoryRules.OUTFITS_ENABLED`, #704).
- Developer Products inchangés sur le dashboard (noms « N crédits » gardés dans `GemPacks.PACKS.name`) : à renommer avec
  l'utilisateur quand le shop revient.

### Barème en dollars (`EconomyRules`, variante A de la simulation)

| Gain | Montant |
|---|---|
| Manche jouée (règle anti-AFK #401 inchangée) | 5 000 $ |
| n-ième kill de joueur de la manche | 2 500 $ × 0,9^(n−1) (2 500, 2 250, 2 030…) |
| n-ième kill de bot de la manche | 500 $ × 0,85^(n−1) (500, 430, 360… ~3 300 $ au plus, 0 dès le 30e) |
| Victoire | 10 000 $ × min(humains adverses, 3) / 3, **jamais moins de 5 000 $** (part seul contre des bots) |
| Place | 1 500 $ par humain fini derrière soi (3 au plus) ; les bots ne comptent pas |
| Plafond | 40 000 $ par manche ; chaque gain arrondi à 10 $ |

Kills de joueurs et de bots ont chacun leur rang, remis à 1 à chaque manche (`DollarGains`). Place : classement de fin
de manche (`ScoreRules.compare`, scores passés par `RoundManager` à `onRoundEnd`) ; égalité parfaite non comptée.
- **Manche tenue par `UserId`** : un joueur qui quitte puis revient dans la même manche reprend son rang de kill et ses
  gains (ni décroissance ni plafond remis à zéro) ; la manche est oubliée à `onRoundEnd`.
- **Humains inactifs non comptés** : pour la victoire et la place, seuls comptent les humains dont la manche est jouée
  (`EconomyRules.played`) ; des alts AFK n'ajoutent ni victoire pleine ni place.
- **Victoire contre un seul humain** : jamais sous la part contre des bots (`WIN_VS_BOTS_SHARE`), sinon gagner contre un
  humain paierait moins que contre des bots.

### Simulation (`tools/economy/simulate_dollars.luau`)

`lune run tools/economy/simulate_dollars.luau` : 20 000 manches tirées par scénario (kills en loi de Poisson), calculées
avec les vraies règles (`EconomyRules`). **Kills par manche supposés, non mesurés** (les docs ne mesurent que les bots,
#298 : 5 bots font ~120 kills en 300 s) : seul contre des bots 12 kills (moyen) ou 30 (expert), partie faible 2 joueurs +
3 bots, partie moyenne (4 humains + 4 bots) 6 joueurs + 5 bots, très bonne partie 15 + 8 et 60 % de victoires. Manche
de ~325 s (300 s + bandeau, vote, clip) : 11 manches/h ; joueur régulier 1 h/jour.

| Scénario | $/manche | Manches par caisse basique | $/h | Caisses basiques/sem. (1 h/j) | Manches au plafond |
|---|---|---|---|---|---|
| AFK | 0 | — | 0 | 0 | 0 % |
| Seul contre des bots, moyen | 8 792 | 2,3 | 96 709 | 34 | 0 % |
| Seul contre des bots, expert | 12 285 | 1,6 | 135 131 | 47 | 0 % |
| Partie faible | 11 456 | 1,7 | 126 021 | 44 | 0 % |
| Partie moyenne | 21 819 | 0,9 | 240 007 | 84 | 0 % |
| Très bonne partie | 35 937 | 0,6 | 395 312 | 138 | 40 % |

Cibles de l'utilisateur tenues : partie moyenne ≈ 1 caisse basique par manche, très bonne ≈ 2, seul contre des bots ≈ 1
toutes les 2 manches, AFK 0. Pistes rejetées à l'étape du barème : B (paliers : marches visibles, 6e kill de bot qui
tombe de moitié), C (saturation exponentielle sur le score : calculée en fin de manche seulement, casse le crédit
immédiat des kills, et laissait un farmeur de bots expert au-dessus d'une partie faible contre des joueurs). Refaire la
simulation avant de changer le barème ou le prix de la caisse basique.

### Gemmes

Packs : 100 / 220 / 480 / 1 000 gemmes à 99 / 199 / 399 / 799 R$ (crédits d'avant ÷ 5, mêmes bonus), pack retiré à
499 R$ : 600 gemmes. Une gemme vaut ~1 R$. Caisse premium 100 gemmes ; tenues 500 (exceptionnelles) et 1 000
(légendaire). Gemmes gratuites (hors #736) : ~35 à 50 par semaine visées, pour une caisse premium toutes les 2 à 3
semaines.

### Piège : un playtest Studio écrit dans les vraies DataStores

En Play, Studio a accès aux DataStores de l'expérience publiée (même si un `GetAsync` en mode Edit répond « Access
forbidden ») : un gain, un achat ou une fin de manche réécrit l'enregistrement `PlayerInventory_v1` **du compte qui
teste**, et `StatsStore` compte ses manches. Après un relèvement de schéma (4 pour #736), les serveurs en ligne d'avant
refusent alors cet enregistrement (sauvegarde coupée pour ce compte) jusqu'à la publication.

Méthode suivie pour #736 (contexte Server, avant tout gain) :

1. Lire l'enregistrement : `DataStoreService:GetDataStore("PlayerInventory_v1"):GetAsync(tostring(userId))`, le garder
   en JSON (`HttpService:JSONEncode`) dans un attribut de `workspace` et dans un fichier local.
2. Faire le test, puis relire l'enregistrement écrit (c'est aussi une vérification de la relève de schéma sur un vrai
   enregistrement).
3. Avant d'arrêter le Play, sans nouveau gain en attente : `SetAsync` de la sauvegarde décodée, puis comparer champ par
   champ avec la sauvegarde (une comparaison du JSON réencodé échoue sur l'ordre des clés).
4. Arrêter, relancer le Play et relire : l'enregistrement doit être celui d'origine (un profil sans changement n'est
   pas réécrit au départ).

Les statistiques (`StatsStore`) ne sont pas restaurées par cette méthode.

## Caisses de saison (#730, 21/12/2026)

Remplacent les quatre caisses « une arme, une série » (AWP et M9, séries 1 et 2) et la direction FILM de #631
(abandonnée). Décisions de l'utilisateur (15 et 21/12/2026) :

- **Une saison = une caisse basique et une caisse premium**, qui mélangent les armes (AWP et M9 baïonnette). Le tirage
  choisit la rareté selon les chances de la caisse (`odds`), puis un skin de cette rareté parmi toutes les armes de la
  saison, à parts égales ; la révélation montre l'arme tirée.
- **Pas de durée ni d'horloge** : la saison 1 reste en vente jusqu'à ce qu'une saison 2 soit prête. Données :
  `ShopCatalog.SEASONS` (id, numéro du pochoir, ordre des armes, skins par arme puis rareté) et deux entrées de `CRATES`
  qui y renvoient (`season`). Ajouter une saison = une entrée de `SEASONS`, ses deux caisses dans `CRATES`, celles de la
  saison d'avant déplacées dans `OFF_SALE` ; la liste de l'ancienne saison reste (`rarityOf` la lit pour qui en
  possède les skins). Pas de rotation automatique.
- **Rareté d'un skin inchangée** : la saison 1 reprend les 40 skins des quatre caisses et les 7 de la réserve
  (LOGOGRAMME, REMORQUEUR, REQUIEM, MOSAÏQUE ; SPHINX, HÔTE, ZONE), chacun à sa rareté d'avant (relevé figé dans
  `tests/specs/ShopCatalog.spec.luau`) : un doublon rend toujours ce qu'il rendait.
- La caisse d'effets de tir reste hors vente (`OFF_SALE`).

| Caisse (saison 1) | Prix | Contenu | Chances commun / rare / exceptionnel / légendaire |
|---|---|---|---|
| Basique `crate.season1.basic` | 20 000 $ | 41 skins : 17 / 14 / 10 / **0** | 80 / 17 / 3 / **0** % |
| Premium `crate.season1.premium` | 100 gemmes | 47 skins : 17 / 14 / 10 / 6 | 72 / 20 / 6 / 2 % |

Par arme : AWP 9 communs, 6 rares, 6 exceptionnels, 3 légendaires ; M9 8, 8, 4, 3. Par skin (premium) : 4,24 / 1,43 /
0,6 / **0,33 %** ; un légendaire précis passe de 2 % (caisse d'une arme, 1 légendaire) à 2 % / 6. Le shop affiche les
chances **par rareté** (`ShopCatalog.rarityChances`, somme exacte 100 %), pas par skin.

### Simulation des caisses (`tools/economy/simulate_crates.luau`)

`lune run tools/economy/simulate_crates.luau` (~7 min) : 4 000 joueurs par objectif, graine 730, tirés avec les vraies
règles (`ShopCatalog.draw`, `refund`). Chaque joueur part de zéro et ouvre une seule gamme jusqu'à son objectif ; un
doublon est remboursé en dollars. Coût net en dollars = débits − remboursements ; en manches : divisé par les 21 819 $
d'une partie moyenne (« Barème en dollars »). Un remboursement premium n'est pas déduit des gemmes.

| Objectif | Ouvertures (moy. / médiane / 9 sur 10) | Coût brut | Rendu en $ | Coût net | Manches moyennes |
|---|---|---|---|---|---|
| Basique : un exceptionnel précis | 334 / 237 / 772 | 6 671 670 $ | 1 431 352 $ | 5 240 318 $ | 240 |
| Basique : un exceptionnel quelconque | 34 / 23 / 77 | 672 980 $ | 79 648 $ | 593 332 $ | 27 |
| Basique : tous les rares | 270 / 253 / 408 | 5 402 345 $ | 1 090 099 $ | 4 312 247 $ | 198 |
| Basique : collection complète (41) | 982 / 905 / 1 510 | 19 630 195 $ | 4 566 532 $ | 15 063 664 $ | 690 |
| Premium : un légendaire précis | 287 / 204 / 651 | 28 710 gemmes | 1 333 466 $ | — | — |
| Premium : un légendaire quelconque | 49 / 34 / 111 | 4 871 gemmes | 134 980 $ | — | — |
| Premium : collection complète (47) | 805 / 726 / 1 269 | 80 458 gemmes | 4 163 775 $ | — | — |

Rendu moyen d'une ouverture quand tout est déjà possédé : basique 4 980 $ (24,9 % de son prix), premium 5 720 $ (28,6 %
d'une basique).

- Comparaison avec les caisses par arme (#554, 10 skins, 72 / 20 / 6 / 2) : un légendaire précis demandait ~50
  ouvertures (5 000 gemmes, ~50 €) ; il en faut ~290 (~29 000 gemmes, ~290 €). Un légendaire quelconque reste à ~50
  ouvertures. Effet attendu de la décision (un légendaire précis à 2 % / 6), signalé à l'utilisateur.
- **Choix validé par l'utilisateur (21/12/2026)** : la premium garde 72 / 20 / 6 / 2, soit 0,33 % par légendaire précis
  (simulation : ~287 ouvertures et ~28 700 gemmes en moyenne, 651 pour 9 joueurs sur 10 ; un légendaire quelconque en
  ~49 ouvertures). Piste écartée : monter le légendaire à 3 % en premium.
- Refaire la simulation avant de changer chances, remboursements, prix ou contenu d'une saison.

## Niveau de compte (#728, barème validé le 21/12/2026)

Principe validé le 15/12/2026 : séparer **progresser** (XP sans plafond) et **gagner de la monnaie** (dollars, plafonnés
par manche). Le niveau ne donne aucun avantage de jeu (dégâts, armement, plafonds de dollars inchangés). Décisions de
l'utilisateur (21/12/2026, sur les recommandations de la simulation ci-dessous) :

- **Barème** d'XP ci-dessous, **courbe B** (400 + 40 XP par niveau, sans plafond).
- **Caisse de palier** : basique tous les 5 niveaux, **premium à la place aux multiples de 25**.
- **Remise** : la caisse est gardée (`progress.crates`) et s'ouvre au shop avec la roulette existante (bouton OUVRIR
  GRATUITEMENT) ; l'écran de fin de manche n'affiche que le passage de niveau et la caisse à ouvrir.
- **Titres** : 1 RECRUE, 10 SURFEUR, 20 TIREUR, 30 VÉTÉRAN, 40 ÉLITE, 50 AS, 75 MAÎTRE, 100 LÉGENDE (traduits en
  anglais). Pas de bordure de nom.
- **Niveau visible des autres** : dans le classement Tab seulement, discret ; pas dans le kill feed ni sur l'écran de
  fin.
- **Bots** : manche jouée 100 XP, kills de bots à moitié, pas d'XP de place sans un autre vrai joueur (bots exclus du
  classement qui sert à la place, réutilisé par #729).

**Règle : l'XP et le niveau ne se vendent jamais** (ni Robux, ni gemmes, ni boost d'XP payant) : sinon la caisse de
palier redevient un objet aléatoire payant (voir « Objet aléatoire payant ? » ci-dessous).

### Sources d'XP

| Source | XP | Note |
|---|---|---|
| Manche jouée | 100 | même règle que les dollars (`EconomyRules.played`, #401) : AFK = 0 XP, rien d'autre n'est compté |
| n-ième kill de joueur de la manche | 20 × 0,9^(n−1) | même décroissance que les dollars |
| n-ième kill de bot de la manche | 10 × 0,85^(n−1) | moitié d'un kill de joueur, ~67 XP au plus par manche |
| Place | 25 par humain fini derrière soi (7 au plus, serveur de 8) | seuls les humains dont la manche est jouée comptent (comme `DollarGains.standingOf`) : 0 sans un autre vrai joueur ; la victoire est comprise dans la place |
| Prime de mise à prix (#825) | 100 par joueur mis à prix abattu, 50 par bot, × 0,5^(n−1) pour la n-ième prime du même tueur dans la manche | en plus du kill ; joueurs et bots partagent le même rang (100, 50, 25… ; un bot en 2e prime vaut 25) ; remise à zéro à chaque manche ; payée avec la manche (`DollarGains.onBounty`, `LevelRules.roundXp`), ni dollars ni gemmes. **Pas comprise dans la simulation** ci-dessous |
| Missions du jour (#731) | 100 par mission facile ou d'adresse récupérée | 200 par jour au plus ; versée en récupérant la récompense, pas avec la manche ; simulée dans « Missions du jour » |

**Pas de plafond d'XP**, ni par manche ni par jour : une manche jouée rapporte toujours, même quand les dollars de la
manche sont au plafond (`ROUND_CAP`). Les kills sont décroissants dans la manche, ce qui suffit à ce que farmer des bots
ne paie pas plus qu'une partie contre des joueurs.

XP moyenne par manche (simulation ci-dessous) : AFK 0 ; seul contre des bots 155 (moyen) à 164 (expert) ; partie
faible 173 ; partie moyenne 264 ; très bonne partie 371.

### Courbe : XP pour passer du niveau n à n + 1 (retenue : B)

| Courbe | Coût du niveau n → n + 1 | XP cumulée niv. 5 / 10 / 20 / 50 / 100 | Verdict |
|---|---|---|---|
| A géométrique +10 %/niveau | 400 × 1,1^(n−1) | 1 850 / 5 430 / 20 460 / 422 900 / 50 millions | **mur** : au niveau 50 un niveau coûte ~15 h de jeu |
| **B linéaire +40 XP/niveau** | 400 + 40 (n−1) | 1 840 / 5 040 / 14 440 / 66 640 / 233 640 | pente douce sans mur : niveau 100 → 101 ≈ 16 manches (1,5 h) |
| C linéaire plafonnée | min(400 + 40 (n−1), 2 000) | 1 840 / 5 040 / 14 440 / 65 200 / 165 200 | rythme constant (~8 manches par niveau) : trop de caisses aux gros joueurs |

Manches pour atteindre un niveau (on commence au niveau 1 ; heures à 11 manches/h). Joueur mixte = 20 % de parties
faibles, 60 % moyennes, 20 % très bonnes ; occasionnel = 40 % faibles, 40 % moyennes, 20 % seul contre des bots.

| Profil | Courbe | Niv. 2 | Niv. 5 | Niv. 10 | Niv. 20 | Niv. 50 | Niv. 100 |
|---|---|---|---|---|---|---|---|
| Occasionnel | A | 2 | 10 (0,9 h) | 27 | 100 (9 h) | jamais en 1 an | jamais |
| Occasionnel | **B** | 2 | 10 (0,9 h) | 25 (2,3 h) | 71 (6,4 h) | 325 (30 h) | > 1 an à 1 h/sem. |
| Occasionnel | C | 2 | 10 | 25 | 71 | 318 | > 1 an à 1 h/sem. |
| Mixte (1 h ou 3 h par jour) | A | 2 | 7 (0,7 h) | 21 | 77 (7 h) | 1 585 (144 h) | jamais en 1 an |
| Mixte | **B** | 2 | 7 (0,7 h) | 19 (1,8 h) | 55 (5 h) | 250 (23 h) | 876 (80 h) |
| Mixte | C | 2 | 7 | 19 | 55 | 245 | 619 (56 h) |
| Farmeur de bots (expert) | A | 3 | 12 (1,1 h) | 34 | 125 | 2 580 | jamais en 1 an |
| Farmeur de bots | **B** | 3 | 12 (1,1 h) | 31 (2,8 h) | 89 (8 h) | 407 (37 h) | 1 425 (130 h) |
| Farmeur de bots | C | 3 | 12 | 31 | 89 | 398 | 1 008 |

En calendrier, courbe B : occasionnel (1 h/semaine) niveau 5 dès la 1re heure, 14 en 4 semaines, 68 en un an ;
quotidien (1 h/jour) 24 la 1re semaine, 102 en 12 semaines, 222 en un an ; régulier (3 h/jour) 47 la 1re semaine, 391
en un an. Cibles du brief tenues : 1er niveau en 2 manches, niveau 5 (première caisse) en 7 à 10 manches.

### Paliers

- **Caisse gratuite tous les 5 niveaux** : **basique** aux niveaux 5, 10, 15, 20…, **premium** aux multiples de 25 (à la
  place de la basique), de la saison en vente (`ShopCatalog.CRATES`, gamme `range`). Ouverte au shop : même tirage,
  même roulette et même remboursement d'un doublon en dollars qu'un achat, sans débit.
- **Titre** : le plus haut atteint parmi ceux de la liste (`LevelRules.TITLES`), sous le niveau dans la barre du menu
  et sur l'écran de fin de manche.
- **Plafond des caisses de palier** : pas de plafond explicite, la courbe le fait (un palier coûte 5 niveaux, jamais
  atteints en une manche après le niveau 5). Garde-fou du format : 999 caisses en attente par gamme. Une caisse n'est
  donnée qu'une fois par niveau (`progress.rewarded`, plus haut niveau récompensé), même si la courbe change.

### Impact sur l'économie (`tools/economy/simulate_levels.luau`)

`lune run tools/economy/simulate_levels.luau` (~4 min) : 400 joueurs par profil sur 52 semaines, graine 728, manches
types de `simulate_dollars.luau` (kills en loi de Poisson, **non mesurés**), dollars avec les vraies règles
(`EconomyRules`). Le barème d'XP et les trois courbes comparées sont écrits dans le script : le barème et la courbe B y
sont les mêmes que `LevelRules` ; changer l'un, c'est changer l'autre et refaire la simulation.

Le repère du brief (« ~500 crédits, ~1 € » et plafond de 250 crédits par jour) date d'avant #736 : il n'y a plus de
crédits ni de plafond du jour. Comparaison faite avec les deux gammes d'aujourd'hui :

| Profil (1 an, courbe B) | Caisses de palier | dont multiples de 25 | Basiques payables avec les dollars gagnés | Gemmes par semaine si premium aux multiples de 25 |
|---|---|---|---|---|
| Occasionnel (1 h/semaine) | 13 | 2 | 431 | ~4 |
| Quotidien (1 h/jour) | 44 | 8 | 4 516 | ~15 |
| Régulier (3 h/jour) | 78 | 15 | 13 553 | ~29 |
| Farmeur de bots (3 h/jour) | 61 | 12 | 7 388 | ~23 |
| Script qui contourne #401 (24 h/24) | 136 | 27 | 24 024 | ~52 |

- **Caisse de palier basique** (20 000 $) : 0,6 à 3 % des caisses basiques qu'un joueur paie déjà avec ses dollars
  selon le profil ; sans effet sur l'économie, mais une récompense faible (≈ une manche de dollars).
- **Caisse de palier premium tous les 5 niveaux** (100 gemmes ≈ 1 €) : 44 à 78 par an pour un joueur assidu, soit 85 à
  150 gemmes gratuites par semaine, 2 à 4 fois le budget de gemmes gratuites (~35 à 50 par semaine, toutes sources,
  missions #731 comprises) : **déconseillé**.
- **Premium aux seuls multiples de 25** : 4 à 29 gemmes par semaine selon le profil, sous le budget, avec de la place
  pour #731. Le pire cas est un script qui contourne #401 24 h/24 : ~27 caisses premium par an (~27 €) par compte.
- Courbe C avec premium aux multiples de 25 : 64 caisses premium par an pour un joueur à 3 h/jour, 192 pour le script :
  rejetée. Courbe A : 7 à 16 caisses par an, presque toutes dans le premier mois, puis plus rien (mur) : rejetée.

### Objet aléatoire payant ? (`PaidRandomPolicy`)

**Non, tant que l'XP ne s'achète pas.** Doc Roblox
([Paid random items](https://create.roblox.com/docs/production/monetization/paid-random-items), mise à jour le
18/12/2026, relue le 21/12/2026) :

- « If your game offers randomized virtual rewards in exchange for completing an action that does not involve the
  payment of Robux or other in-game currency, you aren't required to disclose the odds. »
- Parmi les traitements admis pour un joueur restreint : « Offering an unpaid, earnable path to acquiring the random
  item — Mystery eggs are granted for free at milestones of gameplay ».
- Limite : « If a sequence of paid purchases ends in a random item, the entire sequence is a paid random item, even if
  the final item is described as free. » Donc **jamais de boost d'XP ni de niveau vendu** (Robux ou gemmes) : sinon la
  caisse de palier redevient un objet payant.

Une caisse de palier, basique ou premium, peut donc être donnée et ouverte par un joueur restreint
(`ArePaidRandomItemsRestricted`), sans passer par le blocage `region`.

### Risques

- Kills par manche et manches par heure supposés (comme #736), non mesurés : refaire la simulation avec les analytics.
- Script qui contourne #401 (limite connue, « Manche jouée ») : niveaux et caisses de palier sans jouer ; borné par la
  courbe B (~27 premium par an), à surveiller avec l'événement de passage de niveau.
- Paliers rapides au début (régulier : 9 caisses la 1re semaine) : voulu pour l'accroche, peu coûteux en basiques.
- Missions du jour (#731) : 200 XP par jour au plus, simulées (« Missions du jour ») : paliers à peine rapprochés.

### Code et enregistrement

- Règles pures : `src/shared/LevelRules.luau` (barème, courbe, paliers, titres, format `progress`, crédit d'une manche,
  caisse retirée, jauge) ; serveur : `src/server/LevelService.luau` ; bilan de manche mesuré par `DollarGains.onRoundEnd`
  (manche jouée #401, kills de joueurs et de bots, humains battus dont la manche est jouée), même au plafond de dollars.
  L'XP ne dépend d'aucune déclaration du client. Rien sur un serveur d'entraînement. Le suivi des kills et du temps en
  vie (`EconomyRules.canTrack`) ne dépend pas de `EARNING_ENABLED` : gains en dollars coupés, l'XP continue. Une erreur
  en créditant les dollars d'un joueur (`pcall` par joueur) ne prive personne de son bilan. Une caisse de palier qui
  tomberait au-delà de 999 caisses en attente est différée (palier non marqué récompensé), jamais perdue. `RoundXp`
  n'est pas publié si le joueur est déjà réapparu dans la manche suivante (écriture lente) : l'XP est stockée, mais
  l'écran de fin d'après ne la rejoue pas.
- **Enregistrement** : clé `progress` de `PlayerInventory_v1` (`xp` totale, `rewarded`, `crates.basic`,
  `crates.premium`, `rounds` : clés des 20 dernières manches créditées), **schéma 5** (`InventoryRules.SCHEMA_VERSION`).
  Un enregistrement 4 se relit avec la progression de départ et se réécrit en 5. Une progression mal formée coupe la
  sauvegarde (jamais écrasée). **Publication : « Shut Down All Servers »**, sinon un serveur d'avant refuse les
  enregistrements réécrits en 5 (sauvegarde coupée chez lui) au lieu d'effacer la progression.
- **Idempotence** : chaque fin de manche a une clé (id du serveur + numéro de manche) ; l'opération de la transaction
  (`LevelRules.applyRound`) refuse une clé déjà dans `rounds` (`duplicate`) : une fin de manche rejouée, deux serveurs
  ou un nouvel essai après une écriture passée mais signalée en échec ne créditent qu'une fois. Une écriture en échec
  est retentée 3 fois (5 s d'écart) tant que le joueur est là.
- **Caisse de palier** : remote `OpenTierCrate` (id de la caisse affichée au shop) → `LevelService.openTierCrate` (une
  ouverture en vol par joueur, comme un achat ; coupée avec le shop, `disabled`) : refus `none` sans caisse de cette
  gamme, puis tirage serveur et une transaction qui retire la caisse (`LevelRules.takeCrate`, relue sur le stocké : une
  caisse ouverte sur un autre serveur entre-temps est refusée `none`) et donne le skin ou rembourse le doublon en
  dollars. `PaidRandomPolicy` n'est pas consulté : caisse gagnée, pas payée.
- Attributs informatifs du Player : `AccountXp`, `AccountLevel` (classement Tab des autres), `TierCratesBasic`,
  `TierCratesPremium` (publiés avec les soldes), `RoundXp` (XP de la dernière manche, posé après l'écriture, effacé à
  l'apparition dans une manche active).
- **Studio** : attribut Player `DebugXp` (nombre, contexte serveur) crédité par la vraie transaction (clé de debug),
  puis remis à nil ; lignes `[LevelService]`. Sans accès aux API : progression de session, jamais écrite. Un playtest
  écrit dans la vraie DataStore (piège ci-dessus, « Un playtest Studio écrit dans les vraies DataStores ») : le
  compte qui teste passe en schéma 5 ; restaurer la sauvegarde avant d'arrêter (fait pour la vérification du
  21/12/2026).
- Tests : `tests/specs/LevelRules.spec.luau` (barème, AFK, place sans autre vrai joueur, XP au-delà du plafond de dollars,
  courbe, paliers, titres, format, idempotence, jauge), `tests/specs/InventoryRules.spec.luau` (« niveau de compte,
  schéma 5 » : migration depuis 4, fusion, refus), `tests/specs/DollarGains.spec.luau` (« bilan de manche »),
  `tests/specs/WalletStore.spec.luau` (« Niveau de compte » : écriture, sessions et serveurs, AFK, manche rejouée, deux
  serveurs, écriture en échec ou passée signalée en échec, caisse au niveau 5 et 25, ouverture, doublon, autre
  serveur, joueur restreint).

## Interrupteur du shop (#744, coupé du 15/12/2026 au 21/12/2026 ; rallumé par #730)

**Actif depuis #730** (`EconomyRules.SHOP_ENABLED = true`, `src/shared/EconomyRules.luau`) : onglet SHOP, les deux
caisses de saison, caisse des trois missions, packs de gemmes (`ProcessReceipt`), effets de tir résolus. Les tenues restent
coupées par leur propre interrupteur (`InventoryRules.OUTFITS_ENABLED`, #704). Le blocage régional des caisses premium
(`PaidRandomPolicy`) est actif : vérifié dans Studio le 21/12/2026 (`DebugPaidRandomRestricted`, achat premium refusé
`region` avant tout tirage, soldes inchangés, pastille INDISPONIBLE DANS TA RÉGION).

Les gains en dollars, le solde au menu et le « +N $ » de fin de manche ont leur propre interrupteur, actif
(`EARNING_ENABLED`, voir « Deux monnaies »). Remettre `SHOP_ENABLED = false` coupe à nouveau, comme pendant #744 :

- **Remotes refusés `disabled`**, sans écriture ni analytics : `BuyCrate` et `BuyOutfit` (`PurchaseRemote.connect`, avant
  l'achat et `onBought`), `BuyCreditPack` (`ReceiptService.promptFor`,
  aucun prompt Robux ouvert). L'ouverture de test `OpenCrate` (admin et Studio, gratuite, sans débit) n'est pas
  coupée ; elle n'a plus de bouton.
- **`ProcessReceipt` inchangé** : un reçu déjà payé (prompt d'avant, achat par l'onglet Store de la page du jeu) est
  traité normalement, jamais laissé en attente avec les Robux du joueur. Désactiver aussi les Developer Products sur le
  dashboard pour ne plus les vendre sur la page du jeu (à faire à la main, pas fait par #744).
- **Effets de tir ignorés** (ils viennent des caisses) : `InventoryRules.resolveEquipped` n'en résout aucun (effet
  équipé gardé dans les données, rayon ordinaire pour tous, bots compris, y compris chez les autres clients via
  `ShotEffectRules.styleOfPlayer`) et `equipEffect` refuse `disabled` (hors `SUSPECT_REFUSALS`, rien dans le journal
  anti-triche). Pas d'onglet EFFET à l'équipement.
- Soldes : attributs `Dollars` (affiché au menu) et `Gems` (pas affiché) publiés par le serveur.
- Côté client : voir `docs/ui.md`, « Shop masqué » (état coupé). Tenues : interrupteur à part (`InventoryRules.OUTFITS_ENABLED`, #704).
- Funnels `Shop`, `Tenues` et `PacksRobux` (`docs/analytics.md`) : plus aucune étape émise tant que c'est coupé ; les
  funnels Onboarding, Session et Tutoriel ne passent pas par le shop.
- Tests : `tests/specs/EconomyRules.spec.luau` (interrupteur livré allumé, gains actifs shop coupé),
  `DollarGains.spec.luau` (gains coupés), `PurchaseRemote.spec.luau`, `WalletStore.spec.luau` (« Shop coupé »),
  `InventoryRules.spec.luau` et `LightningRules.spec.luau` (effets masqués) coupent l'interrupteur sur leur exemplaire
  des règles pour garder le cas coupé testé.

Réactivé par #730 (21/12/2026). Reste à faire à la main sur le dashboard : réactiver les Developer Products s'ils
avaient été désactivés pendant #744, et les renommer en gemmes (« Deux monnaies »).

## Solde de départ

Un nouveau joueur commence à 0 $ et 0 gemme (`WalletRules.STARTING_BALANCE`). Avant #736 : 0 crédit depuis #616 (les
250 offerts à l'arrivée, #396, passaient par la récompense du jour, devenue une mission) ; piste rejetée alors : une caisse ouverte dès
l'arrivée, le joueur devant d'abord jouer avec le couteau de base.

## Missions du jour (#731, 22/12/2026)

Remplacent la récompense du jour (#616), devenue la mission « Se connecter ». Trois missions par **jour UTC**
(`EconomyRules.day`), les mêmes pour tous les joueurs :

| Mission | Objectifs possibles | Récompense |
|---|---|---|
| Se connecter | toujours faite | 10 000 $ |
| Facile (une par jour) | jouer 2 rounds ; 10 kills ; 2 kills au couteau ; finir dans le top 3 | 5 000 $ + 100 XP |
| Adresse (une par jour) | 3 kills en l'air ; 1 kill à plus de 150 U/S ; 2 headshots à l'AWP ; 3 kills sans mourir | 5 000 $ + 100 XP |
| Les trois récupérées | — | 1 caisse basique de la saison en vente (`progress.crates.basic`, ouverte au shop comme une caisse de palier) |

- **Tirage** (`MissionRules.ofDay`) : calculé à partir du jour seul, donc identique sur tous les serveurs et chez le client.
  Chaque mission sort une fois par cycle de 4 jours, jamais deux jours de suite. Modifier une réserve change le tirage
  du jour même.
- **Les bots comptent** partout (kills, place au classement).
- **Récompense à récupérer** (RÉCUPÉRER, remote `ClaimMission`). **Finie mais pas récupérée à minuit : versée
  d'office** (`missions.owed`) à la connexion suivante, au passage de minuit ou avec la récompense suivante ; minuit
  UTC tombe en pleine soirée en Amérique, et un joueur qui enchaîne les rounds ne repasse pas par le menu. « Se
  connecter » est versée aussi si une autre mission a avancé ce jour-là ; un jour où le joueur n'a fait que passer sans
  cliquer est perdu, comme avant. Piège : le versement d'office enregistre le jour en cours sans que le joueur ait joué ;
  `MissionRules.advance` exige donc une avancée, sinon « Se connecter » serait versée à chaque visite suivante.
- Pas de remplacement d'une mission (version suivante) ; missions de la semaine : #841.
- Interrupteurs : missions coupées avec les gains (`EARNING_ENABLED`) ; caisse des trois coupée avec le shop
  (`SHOP_ENABLED`), les dollars et l'XP restent. Rien sur un serveur d'entraînement (ni avancée, ni récompense).
- Choix d'origine de la récompense du jour, toujours valables : en plus des gains en jouant, montant fixe, pas de série
  de jours consécutifs (rien à perdre en ratant un jour).

### Ce que le serveur mesure

Rien n'est déclaré par le client : il n'envoie que l'id de la mission à récupérer.

- **Kill crédité** (`RoundManager`, rappel `onKill` → `MissionService.onKill`) : manche active, mort comptée.
- **En l'air** : sonde de sol du mouvement sur la dernière position acceptée (`FootstepService.isAirborne`). Une rampe de
  surf n'est pas un sol : **un kill en surf compte**. Une échelle aussi (cas toléré).
- **Vitesse** : horizontale, sur les 0,3 dernières secondes de positions acceptées (`HighlightService.horizontalSpeed`),
  strictement plus de 150 (`MissionRules.FAST_SPEED`, 250 au départ, abaissé le 22/12/2026). **Unité : studs/s, ce que le compteur du HUD affiche en « U/S »**, pas l'unité Source (une
  course = 30, pas 250). Mesuré dans Studio en courant : 22,5 sur le client, 23 sur le serveur. Piège : une téléportation
  (sortie de prison) donnait 1 904 U/S ; un saut impossible dans la fenêtre annule la vitesse
  (`HighlightClipRules.TRACK_JUMP_SPEED`).
- **Kill direct seulement** pour « en l'air » et la vitesse : dernier coup de moins de 0,5 s. Une victime qui tombe dans le
  vide après un coup compte comme kill, sans ces deux critères.
- **Kills sans mourir** : série de la mise à prix (`BountyRules`), remise à zéro à la mort et à chaque manche ; la meilleure
  série du jour est gardée, pas la somme.
- **Rounds et top 3** : bilan de `DollarGains.onRoundEnd`, manche jouée au sens de #401 (**un AFK n'avance pas**).

### Enregistrement

- Clé `missions` de `PlayerInventory_v1` : `day` (jour des compteurs), `counts`, `claimed`, `owed` (dû des jours passés),
  **schéma 6**. « Se connecter » garde la marque de la récompense du jour, `wallet.rewardDay` : le jour de la publication,
  un joueur qui l'a déjà prise ne la touche pas deux fois (vérifié dans Studio sur un enregistrement de schéma 5).
  Un enregistrement 5 se relit avec des missions neuves. **Publication : « Shut Down All Servers »**, sinon un serveur
  d'avant refuse les enregistrements réécrits en 6 (sauvegarde coupée chez lui).
- **Avancée** : dans les lots numérotés des gains en dollars (`WalletRules.Batch.missions`), écrits 6 s après, au départ et
  à l'arrêt du serveur. Pas d'écriture de plus, lot renvoyé pas recompté, deux serveurs additionnés.
- **Récompense** : une transaction (`MissionRules.pay`) décidée sur l'enregistrement stocké : refus `claimed`,
  `unfinished`, `unknown` ; un double clic est répondu `busy`. Dollars, XP (caisses de palier comprises) et caisse
  dans la même écriture.
- Attribut informatif `Missions` du Player (`MissionRules.encode`, relu par `MissionRules.view`), avancée en attente
  comprise.
- **Studio** : attribut Player `DebugMission` (contexte serveur) = `"reset"`, `"<id>"` ou `"<id>:<n>"` (avancer une
  mission du jour), `"claim:<id>"` ; lignes `[MissionService]` (faits de chaque kill, avancée, paiement). Un playtest
  écrit dans la vraie DataStore (piège ci-dessus) : sauvegarder et restaurer l'enregistrement.
- Tests : `tests/specs/MissionRules.spec.luau`, `tests/specs/WalletStore.spec.luau` (« Missions du jour »),
  `tests/specs/InventoryRules.spec.luau` (« schéma 6 »).

### Simulation

`lune run tools/economy/simulate_dollars.luau` (seconde table) et `simulate_levels.luau`, avec `tools/economy/missions.luau`.
**Hypothèses non mesurées** : 10 % des kills au couteau, 30 % en l'air, 5 % à plus de 150 U/S, 15 % de têtes à l'AWP. Par
jour joué, la caisse comptée à 20 000 $ :

| Scénario | Rounds par jour | $ | XP | Caisses | Ajout aux dollars du jour |
|---|---|---|---|---|---|
| AFK | tous | 10 000 | 0 | 0 | — (comme avant #731) |
| Seul contre des bots, moyen | 3 / 11 | 19 371 / 19 998 | 187 / 200 | 0,88 / 1 | +140 % / +41 % |
| Partie faible | 3 / 11 | 16 534 / 19 442 | 131 / 189 | 0,42 / 0,89 | +72 % / +29 % |
| Partie moyenne | 3 / 11 | 19 188 / 19 995 | 184 / 200 | 0,85 / 1 | +55 % / +17 % |
| Très bonne partie | 3 / 11 | 19 945 / 20 000 | 199 / 200 | 0,99 / 1 | +37 % / +10 % |
| Borne haute (tout fini) | — | 20 000 | 200 | 1 | ne dépend pas des hypothèses |

Le « + » comprend les 10 000 $ de connexion, qui existaient déjà. Niveaux (courbe B, un an, avec / sans missions) :

| Profil | Niveau 5 | Niveau 20 | Niveau 100 | Caisses de palier par an | dont premium | Caisses de missions par an |
|---|---|---|---|---|---|---|
| Occasionnel (1 h/semaine) | 8 / 10 rounds | 65 / 71 | > 1 an | 14 / 13 | 2 / 2 | 52 |
| Quotidien (1 h/jour) | 7 / 7 | 51 / 55 | 820 / 876 | 46 / 44 | 9 / 8 | 364 |
| Régulier (3 h/jour) | 7 / 7 | 53 / 55 | 857 / 876 | 79 / 78 | 15 / 15 | 364 |
| Farmeur de bots (3 h/jour) | 10 / 12 | 85 / 89 | 1 374 / 1 425 | 62 / 61 | 12 / 12 | 364 |
| Script qui contourne #401 (24 h/24) | — | — | — | 137 / 136 | 27 / 27 | 0 |

**Cibles tenues** : barème par manche inchangé, niveau 2 en 2 rounds, niveau 5 en 7 à 10, caisses premium gratuites
inchangées à une par an près. Effet voulu : les missions pèsent lourd pour une session courte, peu pour un gros joueur.
Aucune gemme donnée.

## Fragments de caisse (#729, barème validé le 22/12/2026)

Chaque manche jouée contre de vrais joueurs rapporte des **fragments** selon la place ; **10 fragments = 1 caisse basique**
de la saison en vente. Décisions de l'utilisateur (22/12/2026) : tout le monde gagne, en dégressif ; plafond par jour ;
minimum de vrais joueurs ; en plus du niveau de compte (#728) et des missions (#731). Aucune gemme, aucune caisse premium.
**Barème retenu : B (4 / 3 / 2 / 1, 40 fragments par jour), minimum de 2 vrais joueurs.** Affichage : `docs/ui.md`,
« Fragments de caisse ».

### Règles (`FragmentRules`)

- **Place parmi les vrais joueurs** : les bots et les AFK ne sont ni classés ni comptés. À égalité parfaite, même place.
  Sans kill, part des dernières places (deux comptes à 0 kill seraient sinon tous les deux premiers).
- **Minimum de vrais joueurs** (`MIN_PLAYERS`, soi compris) : manches jouées au sens de #401. En dessous, 0 fragment pour
  tous. Un adversaire parti avant la fin compte encore s'il avait joué : son abandon ne prive pas les autres.
- **Arrivé en cours de manche** : même règle que les dollars et l'XP (un kill, ou 120 s en vie avec une activité réelle) ; sa
  place est naturellement basse. **Parti avant la fin ou revenu au menu** : rien. **AFK** : rien.
- **Plafond par jour UTC** (`DAILY_CAP`), tenu sur l'enregistrement stocké, donc commun à tous les serveurs. Les fragments
  non convertis se gardent d'un jour à l'autre. Au plafond, dollars, XP et missions continuent.
- **Caisse gagnée** : ajoutée aux caisses basiques en attente (`progress.crates.basic`), comme une caisse de palier ou de
  missions, et ouverte au shop par le même bouton (`OpenTierCrate`). Elle prend la saison en vente **à l'ouverture**. Doublon :
  remboursé en dollars comme à l'achat (`ShopCatalog.refund`).
- Shop coupé (`SHOP_ENABLED`) : pas de fragments. Entraînement : rien.

### Barèmes comparés

`lune run tools/economy/simulate_fragments.luau [A|B|C]` (~30 s par barème, trois processus en parallèle) : 40 joueurs par
profil sur 12 semaines, graine 729, vraies règles. **Kills, places et nombre de vrais joueurs par manche supposés, non
mesurés.** Moyen (1 h/jour) et intensif (3 h/jour) : 20 % de manches à 2 vrais joueurs, 60 % à 4 (place au hasard), 20 % de
très bonnes manches à 4. Minimum de 2 vrais joueurs :

| | A | **B (retenu)** | C |
|---|---|---|---|
| Fragments 1er / 2e / 3e / suivants | 3 / 2 / 1 / 1 | **4 / 3 / 2 / 1** | 6 / 4 / 3 / 2 |
| Plafond par jour | 20 (2 caisses) | **40 (4 caisses)** | 60 (6 caisses) |
| Moyen : caisses de fragments par jour / semaine | 2,0 / 13,8 | **3,2 / 22,6** | 4,8 / 33,3 |
| Moyen : toutes caisses gratuites par semaine | 22,6 | **31,3** | 42,0 |
| Moyen : ajout aux caisses payables en dollars | 15 % | **24 %** | 36 % |
| Moyen : jours au plafond | 89 % | **1 %** | 1 % |
| Intensif : caisses de fragments par jour / semaine | 2 / 14 | **4 / 28** | 6 / 42 |
| Intensif : toutes caisses gratuites par semaine | 24,1 | **38,1** | 52,1 |
| Intensif : ajout aux caisses payables en dollars | 5 % | **10 %** | 16 % |
| Intensif : plafond atteint après | 10 manches (~55 min) | **14 manches (~1 h 15)** | 14 manches (~1 h 15) |

« Toutes caisses gratuites » = fragments + niveau de compte (moyen 1,4 basique et 0,3 premium par semaine, intensif 2,5 et
0,6, moyenne des 12 premières semaines) + missions (7). Repère : les dollars paient déjà ~94 caisses basiques par semaine au
joueur moyen et ~268 à l'intensif.

Autres profils, barème B (caisses de fragments par semaine) :

| Profil | Minimum 2 | Minimum 3 |
|---|---|---|
| Occasionnel (1 h/semaine) | 2,6 | 1,1 |
| Moyen | 22,6 | 17,1 |
| Intensif | 28 | 28 |
| Serveurs pleins (8 vrais joueurs, place au hasard, 1 h/jour) | 13,5 | 13,5 |
| Serveurs à 2 vrais joueurs (1 h/jour) | 26,7 | **0** |
| Farmeur de bots seul (3 h/jour) | **0** | **0** |
| Deux comptes qui jouent ensemble (3 h/jour) | 28 | 0 |

- **B retenu** : A est au plafond presque chaque jour après une heure, le mur que #734 veut supprimer ; C double presque
  les caisses gratuites du joueur moyen et dévalue celle des missions.
- **Minimum de 2 retenu** : 3 priverait de tout les serveurs peu remplis. Le risque (un second compte actif) est borné par
  le plafond : 4 caisses basiques par jour, ~10 % de ce que ce joueur gagne déjà en dollars, sans gemme.

### Objet aléatoire payant ?

**Non**, pour la même raison que la caisse de palier (« Objet aléatoire payant ? » du niveau de compte) : gagnée en jouant,
sans Robux ni monnaie dépensée ; `PaidRandomPolicy` n'est pas consulté. **Ne jamais vendre de fragments**, de multiplicateur
ni de relèvement du plafond : la caisse deviendrait un objet aléatoire payant.

### Code et enregistrement

- `DollarGains.onRoundEnd` mesure `place` et `players` ; `LevelService.onRoundEnd` calcule les fragments
  (`FragmentRules.roundGain`) et les écrit **dans la transaction de l'XP** (`LevelRules.applyRound`) : aucune écriture de
  plus, et la clé de manche empêche de les compter deux fois. Rien n'attend cette écriture dans le cycle des manches.
- `progress.fragments` (`count`, `day`, `today`), **schéma 7**. Un enregistrement 6 se relit sans fragment. Mal formés : la
  sauvegarde est coupée, jamais écrasée. **Publication : « Shut Down All Servers »**, sinon un serveur d'avant refuse les
  enregistrements réécrits en 7.
- 999 caisses en attente : les fragments sont gardés et convertis plus tard.
- Tests : `tests/specs/FragmentRules.spec.luau`, et les cas #729 de `LevelRules`, `DollarGains`, `InventoryRules` et
  `WalletStore` (farm de bots, plafond entre deux serveurs, jour suivant, écriture signalée en échec, ouverture, doublon).

## Barème des crédits (#554, historique)

Avant #736, prix et chances en crédits. Correspondance : **1 gemme = 5 crédits** (pack de base : 500 crédits, puis
100 gemmes, à 99 R$). Les repères en euros ci-dessous restent valables pour les gemmes (caisse premium 100 gemmes ≈
1 €) ; le barème en dollars est dans « Deux monnaies ».

Point d'ancrage de tous les prix : **1 crédit ≈ 0,2 R$ ≈ 0,2 centime d'euro** (pack de base 500 crédits à 99 R$, gros
packs jusqu'à ~6 crédits par R$). Un prix en crédits se décide d'après ce qu'il coûte en euros et en jours de jeu.

Argent réel (relu le 18/11/2026) :

- Le joueur paie 100 R$ ~1,25 € (pack Roblox de 400 R$ à 4,99 € dans l'app) à ~1 € (gros packs, site web).
- Sur un Developer Product, Roblox garde 30 % ; les 70 % restants s'échangent au DevEx à 0,0038 $ par Robux (0,0054 $
  pour un joueur américain de 18 ans et plus vérifié). **Pour 100 R$ dépensés, le jeu reçoit ~0,27 $** : ÷4 à ÷5 par
  rapport à ce que paie le joueur. Premier retrait à 30 000 R$ gagnés (~43 000 R$ dépensés par les joueurs).

Repères de prix :

| Objet | Prix | En € | En jouant (500/jour depuis #616 : récompense + plafond) |
|---|---|---|---|
| Une caisse | 500 cr | ~1 € (cohérent avec Roblox, sous une clé CS:GO à 2,49 $) | 1 jour |
| Tenue commune / rare / exceptionnelle / légendaire (achat direct, #521) | 750 / 1 500 / 2 500 / 5 000 cr | 1,5 / 3 / 5 / 10 € | 2 / 3 / 5 / 10 jours |

Une tenue s'achète directement, sans hasard : c'est aussi le seul achat possible pour un joueur à qui les caisses sont
bloquées (`PaidRandomPolicy`). Elle peut donc coûter bien moins qu'un skin de même rareté obtenu en caisse.

**Chances des caisses : 72 / 20 / 6 / 2 % (#554).** Simulation de 20 000 joueurs (caisse à 500, composition 4 / 3 / 2 / 1,
doublons remboursés 20 / 40 / 70 / 100 %), coût net = débits moins remboursements (~22 % rendus) :

| Objectif | 80 / 16 / 3,2 / 0,8 (avant) | 72 / 20 / 6 / 2 |
|---|---|---|
| Le légendaire | 124 ouvertures, 48 200 cr (~90 €, 193 jours) | 50 ouvertures, 19 500 cr (~35 €, 78 jours) |
| Un exceptionnel précis | 63, 24 800 cr | 33, 13 300 cr |
| Les 3 rares | 34, 14 100 cr | 28, 11 400 cr |
| Caisse complète | 162, 62 800 cr | 76, 29 200 cr |

- Objectif : un légendaire moyen à 30–40 € (~18 000 à 24 000 crédits). Avant, ~90 € en moyenne (180 € pour un joueur
  sur 10) pour un jeu à deux armes et un public jeune : la plupart abandonnaient avant, et le jeu touchait ~21 $.
- Pistes rejetées : la pyramide CS (0,8 %), trop chère ; 80 / 15 / 3,5 / 1,5 (légendaire ~45 €), car un exceptionnel
  précis (1,75 %) y tombait presque aussi souvent que le légendaire (1,5 %) ; 66 / 24 / 8 / 2, où la caisse complète ne
  coûte plus que ~25 000 crédits.
- Contrainte de la composition 4 / 3 / 2 / 1 : un légendaire abordable impose des écarts faibles entre raretés (par skin
  18 / 6,67 / 3 / 2). Pour un légendaire plus rare sans renchérir la caisse, il faudrait une garantie (légendaire assuré
  après N ouvertures), non retenue pour l'instant.
- Refaire la simulation avant de changer chances, remboursements ou composition (script Python d'une trentaine de lignes :
  tirage pondéré, remboursement d'un skin déjà possédé, arrêt quand l'objectif est atteint ; remplacé depuis #730 par
  `tools/economy/simulate_crates.luau`, « Caisses de saison »). Depuis #736 le
  remboursement est en dollars, sur le prix d'une caisse basique : les coûts nets en gemmes ne déduisent plus rien.

## Manche jouée : activité réelle (#401)

Barème des gains en jouant : « Deux monnaies » (#736 : une manche jouée rapporte 5 000 $ ; +15 crédits du temps
de #401). Avant #401, 120 s en vie suffisaient sans kill : un joueur immobile que les bots ne tuaient pas
atteignait le plafond du jour (250) en ~17 manches sans jouer.

- Règle (`EconomyRules.played`) : au moins un kill, **ou** `PLAYED_ALIVE_SECONDS` (120 s) cumulées en vie dans la
  manche **et** une activité réelle (`EconomyRules.isActive`) : une portée d'au moins `PLAYED_MIN_REACH` studs, ou
  `PLAYED_MIN_HITS` (1) touche. Avec un kill, rien ne change.
- Tout est mesuré par le serveur, jamais déclaré par le client (`DollarGains.onMove`, `onHit`) :
  - **portée** : plus grand écart horizontal au point d'apparition de chaque vie, additionné sur les vies de la
    manche (un joueur actif souvent tué la cumule).
    L'écart est la **somme des seuls pas propres** (vecteurs `to - from` reçus de `CharacterSync.setMoveListener`,
    paquet accepté **sans signalement** : seau de distance, noclip, vol, y compris en journal seul), pas une
    différence de positions absolues : un pas signalé, une téléportation (`CharacterSync.teleport`) ou le saut entre
    deux vies ne sont jamais ajoutés, même par le paquet propre qui suit. Pas une distance de chemin non plus : un
    aller-retour de quelques studs répété (script, tremblement sur une pente) ne la fait pas monter. Hauteur ignorée
    (chute, saut sur place) ;
  - **touche** : tir ou coup de mêlée validé par le `Validator` **et** qui a fait des dégâts (`applyHit` non nil : pas
    un corps, pas une cible sous ForceField). Un tir dans le vide ne compte pas : sinon un seul tir en l'air par
    manche suffirait à un AFK ;
  - seulement pendant une vie dans une manche active, avec le personnage de cette vie : rien au menu, mort, pendant la
    bannière de fin, ni pour un paquet tardif d'un ancien personnage.
- Limite connue : un script qui déplace le personnage loin de son point d'apparition passe (5 000 $ par manche, plus
  de plafond du jour depuis #736 : à surveiller dans les analytics, source `Gameplay`).
- Studio : la ligne `[DollarGains] fin de manche …` donne kills (joueurs, bots), temps en vie, portée (studs), touches,
  victoire, humains et humains battus, gain et total de la manche.
- Tests : `tests/specs/EconomyRules.spec.luau` (règle, seuil, écart horizontal), `tests/specs/DollarGains.spec.luau`
  (« activité réelle » : AFK immobile ou qui tourne sur place non crédité, aller-retour non crédité, actif par portée
  ou touche crédité, kill comme avant, origine reprise à chaque vie et portée additionnée, pas signalé non compté, hors vie et hors manche
  ignorés).

Mesures (Studio, map jouée, `[CreditGains]` avant #736, montants en crédits) :

| Scénario (150 s en vie, aucun kill ni touche) | Portée | Avant #401 | Après #401 |
|---|---|---|---|
| Surf : piste enregistrée `Dizzy` rejouée (`PerfRun`, 137 s, bots passifs) | 538 studs | +15 | +15 |
| Immobile (rejeu interrompu, bots passifs) | 0 stud | +15 | +0 |

- Mesure du 16/11/2026, Studio, map `Dizzy`, manche de 150 s (`RoundDuration`). « Avant » se déduit de la même ligne
  `[CreditGains]` (150 s en vie suffisaient) : la règle de `main` n'a pas été rejouée à part.
- La portée d'un surf reste modeste : la map fait ~560 × 600 studs, et un surf revient souvent près de son départ.
  Pendant ce rejeu honnête, l'anti-vol (journal seul) a signalé une vingtaine de paquets : ces pas sont exclus,
  la portée réelle est un peu plus grande. D'où **`PLAYED_MIN_REACH` = 150** : ~3,5 fois sous le surf mesuré, loin
  au-dessus de l'immobile (0 : sans paquet de position différent, rien ne s'ajoute, tourner sur place ne change que
  le cap).
- Un joueur qui campe à moins de 150 studs de son apparition sans toucher personne pendant toute la manche ne gagne
  plus la manche jouée : cas assumé, il n'est pas distinguable d'un AFK par ces mesures.

## Packs de gemmes (Developer Products)

- Config : `src/shared/GemPacks.luau` (`PACKS` : id du pack, `productId`, gemmes, prix affiché, nom du produit).
  En vente (#555, gemmes depuis #736) : 100 gemmes à 99 R$, 220 à 199 R$ (+10 % par R$), 480 à 399 R$ (+20 %), 1 000 à
  799 R$ (+25 %) ; les mêmes Developer Products vendaient 500 / 1 100 / 2 400 / 5 000 crédits. Prix calés sur les packs
  de Robux : le plus acheté fait 400 R$, il paie un pack à 399 mais pas un à 499.
- **Developer Products créés** (dashboard Creator, expérience > Monetization > Developer Products, noms pas encore
  renommés en gemmes) : 500 crédits
  `3732001755`, 1 100 crédits `3732001894`, 2 400 crédits `3733000372`, 5 000 crédits `3733000397` ; retiré : 3 000
  crédits à 499 R$ `3732001987`. Le prix réel est celui du dashboard ; `robux` n'est que l'affichage, à garder égal (un
  changement de prix se fait aux deux endroits).
- **Retirer un pack de la vente** : `retired = true` dans `GemPacks.PACKS`, jamais le supprimer. Il disparaît de la
  fenêtre (`GemPacks.onSale`) et son prompt est refusé (`unknown`), mais ses reçus (en attente, ou achat hors du jeu
  par l'onglet Store) restent accordés. Le désactiver aussi sur le dashboard une fois la version publiée.
- Fenêtre des packs : quatre colonnes de 180 px espacées de 20 remplissent `MenuPage.BlockWidth` (780). Un cinquième
  pack demande de revoir la mise en page.
- Nouveau pack : créer d'abord le produit sur le dashboard, puis l'ajouter à `GemPacks.PACKS`. Un pack qui garde un
  id provisoire (3 950 001 à 3 950 003, `GemPacks.isReady`) masque « + GEMMES » et fait refuser le prompt
  (`unavailable`) hors de Studio ; un test vérifie que la config livrée n'en a plus.
- **Affichage (#409)** : le client lit `PriceInRobux` par `GetProductInfo` (pcall, en différé, un appel réussi par
  produit gardé en cache) ; en attendant ou en cas d'échec, `robux` de la config (`GemPacks.displayRobux`). Les gemmes
  accordées restent celles de la config. Le prompt Robux ouvert plus de `PROMPT_TIMEOUT` (120 s) garde les prix inactifs
  jusqu'à `PromptProductPurchaseFinished` : le délai de secours ne rend les prix que si le serveur n'a jamais confirmé
  l'ouverture du prompt (`PurchaseGuard`), ou après `PROMPT_FINAL_TIMEOUT` (30 min) si Roblox n'a jamais signalé sa fin. Limite : un prompt jamais confirmé puis terminé très tard, pour le même
  produit qu'un achat relancé depuis, termine ce dernier avant l'heure (la fin n'a pas d'id d'achat).
- Prompt refusé (`full`) si le pack ferait dépasser `WalletRules.MAX_BALANCE` en gemmes : elles seraient écrêtées.
- Ne jamais retirer de la config un produit déjà vendu : ses reçus en attente ne seraient plus jamais accordés.
- Gemmes achetées : solde `gems` du portefeuille ; jamais converties en dollars, ni l'inverse.

## Reçus : `ProcessReceipt` (`src/server/ReceiptService.luau`, règles pures `ReceiptRules.luau`)

Ce que dit Roblox (doc de `MarketplaceService.ProcessReceipt`, relue le 15/11/2026) :

- un seul callback, posé une fois par un seul script serveur, pour tous les produits ;
- il est rappelé pour un reçu non résolu **seulement** au prochain achat du joueur ou à sa prochaine connexion
  (« ProcessReceipt has no time-based retry mechanism »), et peut tourner sur deux serveurs en même temps ;
- pas de délai imposé à un callback qui attend (« no timeout for yielded callbacks ») ;
- « Unresolved developer product purchases are not removed or refunded after the escrow period expires » : un reçu
  laissé en `NotProcessedYet` garde les Robux du joueur sans rien lui donner, indéfiniment ;
- un produit peut s'acheter hors du jeu (onglet Store de la page de l'expérience).

Règles du jeu :

- `PurchaseGranted` seulement après la `InventoryStore.transact` réussie qui ajoute les gemmes du pack **et**
  inscrit le PurchaseId dans `wallet.receipts`, dans la même `UpdateAsync`. PurchaseId déjà inscrit : `PurchaseGranted`
  sans rien ajouter (rejeu de Roblox, deux serveurs, écriture passée mais signalée en échec).
- `NotProcessedYet` : produit inconnu, PurchaseId invalide (vide, plus de `WalletRules.MAX_RECEIPT_LENGTH`), joueur
  absent, inventaire pas chargé (attendu 30 s : le reçu arrive souvent pendant la connexion, et Roblox ne le
  rejouerait qu'à la suivante) ou pas sauvegardable, écriture en échec.
- Solde de gemmes au plafond (`WalletRules.MAX_BALANCE`) : gemmes écrêtées et reçu accordé, jamais laissé en attente (Robux pris
  sans rien donner). Le prompt est déjà refusé près du plafond ; ce cas demande un solde monté entre le prompt et le reçu.
- Le journal note un joueur restreint d'après le cache de `PaidRandomPolicy` seulement : un reçu n'attend jamais
  PolicyService.
- Une écriture en échec est retentée dans le callback (3 transactions espacées de 5 s, tant que le joueur est là) : sans
  risque, le PurchaseId rend chaque tour idempotent, et Roblox ne rejouerait pas le reçu avant longtemps.
- Le thread qui appelle `transact` n'est jamais annulé (cf. pièges de `transact`).
- Chaque reçu est journalisé, préfixe `[Receipts]` : `PurchaseGranted` (accordé, accordé après une écriture rejouée,
  déjà traité) en sortie normale, `NotProcessedYet` avec son motif en avertissement.
- **Taille de `receipts` : `WalletRules.MAX_RECEIPTS` = 100.** Un reçu n'est rejoué que s'il est resté non résolu, et
  Roblox le rappelle au prochain achat (« after a successful purchase ») ou à la prochaine connexion du joueur. Pour
  qu'il soit crédité deux fois, il faudrait que 100 autres reçus du même joueur soient écrits entre l'écriture du
  premier et son rejeu, alors que chacun de ces achats déclenche lui-même le rejeu. 100 PurchaseId font ~4 Ko, loin de
  la limite de 4 Mo d'une clé. Inchangée par #395, donc pas de relèvement de `InventoryRules.SCHEMA_VERSION`.
- Studio : le prompt de Roblox ne se clique pas depuis le MCP, et un `require` depuis le MCP charge une autre instance
  du module. Pour un reçu simulé passé par le vrai traitement : attribut Player `DebugReceipt` = `"pack.500|test-1"`
  (contexte serveur), puis la console (`[Receipts]` et `[DebugReceipt] … → PurchaseGranted`). Rejouer la même valeur
  montre le reçu déjà traité. Sans accès aux API, poser d'abord `DebugGems` ou `DebugDollars` (portefeuille de
  session), sinon le reçu reste `NotProcessedYet` (profil pas sauvegardable).
- Tests : `tests/specs/ReceiptRules.spec.luau` (opération, décision), `tests/specs/WalletStore.spec.luau` « Reçus Robux »
  (même reçu rejoué, écriture en échec puis rejouée, écriture passée signalée en échec, joueur absent ou parti, produit
  inconnu, reçu à la connexion, chargement en échec, deux serveurs, joueur restreint).

## Objets aléatoires payants (`src/server/PaidRandomPolicy.luau`)

Les caisses **premium** en sont : elles se paient en gemmes, et les gemmes s'achètent en Robux. Les caisses **basiques**
(#736) se paient en dollars, jamais vendus : ce ne sont pas des objets aléatoires payants, ouvrables par tous
(`ShopCatalog.isPaidRandom`, testé dans `WalletStore.spec.luau` « Achat de caisse »). Ce que dit Roblox
([Paid random items](https://create.roblox.com/docs/production/monetization/paid-random-items), relu le 15/11/2026) :

- « This includes random items purchased with paid in-game currency. »
- « When ArePaidRandomItemsRestricted is true, the user cannot interact with paid random item generators » ; pour ces
  joueurs, l'un des traitements : « Offering an unpaid, earnable path to acquiring the random item », « Removing or
  hiding the paid random item from the game », « Blocking the purchase of the paid random item with an error
  message »…
- Chances : « Odds must be displayed as a probability percentage », « the probability percentages of all final outcomes
  must sum to exactly 100% », montrées avant de dépenser la monnaie (« before they spend the in-game currency »).

**Choix : caisses premium bloquées pour un joueur restreint** (« INDISPONIBLE DANS TA RÉGION »). La doc ne traite pas d'une
monnaie à la fois gagnable et achetable : son exemple de chemin gratuit est un objet donné en jouant (« Mystery eggs
are granted for free at milestones of gameplay »), pas une monnaie dont une partie a été payée, et la seule réponse
sur ce cas dans le fil du DevForum (« Clarifying requirements for paid random items », pas d'un employé de Roblox) le
range dans les objets payants. Dans le doute, le brief de #395 demandait le blocage. Depuis #736 la question ne se pose
plus : la monnaie gagnable (dollars) et la monnaie achetable (gemmes) sont séparées, et seule la caisse payée en
gemmes est bloquée.

- Restriction lue par `PolicyService:GetPolicyInfoForPlayerAsync` (champ `ArePaidRandomItemsRestricted`), dans un
  `pcall`, demandée à l'arrivée du joueur et mise en cache pour la session. **Appel en échec ou réponse sans le champ
  = restreint** ; un échec est redemandé d'office 30 s plus tard (le client, qui masque alors les achats, ne rappelle
  plus le serveur : sans cela, une panne passagère à l'arrivée bloquait le joueur toute la session).
- Côté serveur : `BuyCrate` d'une caisse premium refusé `region` avant tout tirage (`CrateService`) ; prompt d'un pack refusé `region`
  (`ReceiptService.promptFor`, le prompt est ouvert par le serveur).
- Côté client (attribut informatif `PaidRandomRestricted`, absent tant que la réponse n'est pas arrivée) : « + GEMMES »
  masqué (absent compris), ACHETER inactif avec l'étiquette « INDISPONIBLE DANS TA RÉGION » (true seulement).
- **Reçu d'un joueur restreint : accordé** (choix de l'utilisateur, #395) et signalé dans le journal. Il ne peut venir
  que d'un achat hors du jeu ou d'un client modifié ; le refuser garderait ses Robux sans remboursement, et ses gemmes
  ne mènent à aucun objet aléatoire puisque les caisses premium lui sont bloquées.
- L'ouverture de test (admin et Studio, gratuite) n'est pas un objet payant : non bloquée.
- Studio : attribut Player `DebugPaidRandomRestricted` (true/false, contexte serveur) remplace la réponse de
  PolicyService ; nil la redemande.
- `IsPaidItemTradingAllowed` : sans objet, il n'y a pas d'échange entre joueurs. À brancher avec un futur échange.

**Remboursement d'un doublon** (`CratePurchaseRules`, #736) : toujours en dollars, quelle que soit la monnaie payée.
Avant #736 (#395), il revenait au compteur d'où venait le prix pour ne jamais convertir des crédits achetés en crédits
gagnés ; avec deux monnaies séparées, des gemmes ne rendent que des dollars, bornés au prix d'une caisse basique.

**Chances affichées** (vue détail du shop, #393, `ShopCatalog.chances`) : en pour cent, deux décimales au plus (centièmes,
#430), somme exactement 100 % (plus fort reste), visibles avant ACHETER. Caisses actuelles : 72 / 20 / 6 / 2 % par
rareté (#554, choix ci-dessous dans « Barème »), partagés entre les skins (18 % par commun, 6,67 / 6,67 / 6,66 % pour
trois RARE, 3 % par exceptionnel). Piège : avec des chances qui ne
tombent pas juste au centième, le plus fort reste décale un affichage d'au plus 0,01 point, et une chance sous 0,005 %
s'afficherait « 0 % » ; Roblox demande alors plus de
décimales (quatre de plus que le premier chiffre non nul) ou la mention « Probabilities are rounded… ».

## Tenues de personnage : achat direct (#543)

Les tenues (#521) se vendent au portant du shop, **sans tirage** : le joueur choisit la tenue qu'il paie, au prix
affiché (`price` dans `InventoryRules.ITEMS`). Ce n'est donc pas un objet aléatoire payant : pas de chances à
afficher, pas de blocage pour un joueur restreint (`PaidRandomPolicy` n'est pas consulté). Payée dans la monnaie du
catalogue (`currency` de l'item, gemmes par défaut depuis #736 : crédits d'avant ÷ 5).

- Toute tenue du catalogue qui a un prix est en vente (`OutfitPurchaseRules.order`) ; une tenue sans prix est
  refusée `unavailable` (réservée, par exemple à l'admin). Aucune tenue n'est écrite en dur dans l'achat.
- Le prix se règle par tenue, dans le catalogue seulement (MERCURE, exceptionnelle : 500 gemmes) : ni le serveur ni le
  client n'en gardent de copie.
- Pas de doublon possible, donc pas de remboursement : une tenue déjà possédée est refusée avant l'écriture (session),
  ou trouvée par l'opération dans l'enregistrement stocké (achetée sur un autre serveur) : rien de débité, mais
  l'enregistrement est réécrit tel quel pour que la session apprenne qu'elle la possède.
- Code : `src/server/OutfitService.luau`, `src/server/OutfitPurchaseRules.luau` ; détail dans `docs/architecture.md`
  (« Achat d'une tenue »).
- Piège : si une tenue devait un jour se gagner au hasard (caisse de tenues), elle redevient un objet aléatoire payant
  et suit la section « Objets aléatoires payants » (blocage `region`, chances à 100 %).
