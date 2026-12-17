# Direction artistique de l'interface

Référence pour tout nouvel écran. La direction est appliquée à tous les écrans existants : accueil, Infos, Réglages, Feedback,
HUD de partie (vitesse, barre d'armes, timer, classement), réapparition et fin de round (#117).

## La direction : « Ligne de mire »

**Principe : l'interface est faite de la matière du jeu.** Le déclic est venu d'un exemple de jeu de samouraï, dont la roue
d'armes est faite d'encre, de sang et de vrais sabres. Ici, la matière est le canyon de rampes, l'AWP et le tir.

Ce que l'utilisateur a validé dans le menu principal :

- une vraie scène 3D dans le moteur, avec les assets du jeu, plutôt que des formes dessinées ;
- on choisit à la souris système ; rien ne se tire au menu (#130 : impacts sur les boutons et hitmarker partout retirés, jugés peu lisibles ; #253 : plus d'arme à tirer à l'accueil) ;
- la vitesse passe par le mouvement réel (surfeurs et traînées), pas par des effets graphiques posés sur une image ;
- un titrage en images usées : lettres penchées arrachées par le vent, éclats, impacts de balles.

Palette du menu : ciel bleu nuit, soleil blanc chaud, lignes ambrées, rampes brun chaud, silhouettes noires, texte os
(`243, 233, 220`), rouge d'impact (`C.HitRed`) pour ce qui est visé ou touché.

Le canyon au couchant est abandonné (il collait à l'ancienne map), puis la salle des miroirs (#112, rejetée en #253) :
l'accueil montre le **personnage du jeu en pose sur la map** (section « Menu : accueil sur la map » plus bas), avec
la palette du HUD.

## Charte de la refonte (#772)

Refonte UX/UI validée par l'utilisateur (charte, Inventaire et Shop), menée en 8 étapes, une PR chacune. Référence complète
pendant le chantier : `docs/ui/refonte/SPEC.md`, images `docs/ui/refonte/ecrans/` (1280 x 720), cotes exactes
`docs/ui/refonte/sources/*.dc.html`. En cas de doute : l'image, puis la source HTML, puis le texte. Les choix visuels sont
faits : ne pas les rediscuter, ne rien inventer ; un trou ou une contradiction se demande à l'utilisateur. À l'étape 8, ce
dossier est supprimé et cette section devient la seule référence.

**Avancement :** étape 1 faite (jetons dans `UITheme`, composants dans `UIKit`, règles pures dans `UIKitRules`) ;
étape 2 faite (décor teinté et Inventaire, section « Inventaire (#772) » ci-dessous) ; étape 3 faite (barre du haut,
Jouer, changements de page, déploiement et chargement : section « Jouer (#772, étape 3) ») ; étape 4 faite (Réglages,
Infos, Apprendre, Feedback : section « Réglages, Infos, Apprendre, Feedback (#772, étape 4) ») ; étape 5 faite (HUD,
classement, élimination, menu en partie : section « HUD, classement, élimination, menu en partie (#772, étape 5) ») ;
étape 6 faite (fin de round, vote, meilleure action, tutoriel, entraînement, tactile : section « Fin de round, vote,
meilleure action, tutoriel, entraînement, tactile (#772, étape 6) ») ; étape 7 faite (Shop, packs de gemmes, ouverture :
section « Shop et ouverture (#772, étape 7) »).
Les autres écrans suivent les règles de #308 (section suivante) jusqu'à leur étape.

### Règles qui remplacent celles de #308

| Avant (#308) | Maintenant |
|---|---|
| L'ambre dit « là où je suis » | L'ambre dit **« ce que tu dois faire »** (équiper, ouvrir, réclamer) ; l'os dit « là où tu es » |
| Oswald partout | Oswald (`Display`) pour les noms, chiffres et boutons ; **Titillium** (`Body`, `BodySemi`, `BodyBold`) pour le reste |
| Tout en capitales | Capitales pour les titres et les boutons seulement |
| Ombre portée de 3 px dans les menus | Aucune ombre de texte dans les menus ; gardée en partie (HUD) |
| Rouge d'impact au survol et pour « moi » dans les menus | Rouge **en partie seulement** (kills, chrono, vitesse max) ; « moi » = ligne en os plein |
| Filets et contours os | Aplats. Seul contour : l'anneau de la carte regardée (et l'anneau de focus manette) |
| Map et personnage derrière les menus | Décor de rampes gris teinté par la **rareté** du skin (Inventaire : skin regardé ; autres pages : sniper équipé) ; le personnage ne reste que dans Jouer |

Toujours valables : pas d'élément incliné (les losanges de rareté sont la seule rotation), pas de sang, pas de traînée de
vitesse, texte de 16 px au minimum, JOUER plus gros mais sans boîte, pas de clavier 2D, pas de panneau de score permanent,
jamais de `CanvasGroup` pour les fondus.

### Jetons (`src/shared/UITheme.luau`)

Couleurs (`Colors`) : `Accent` `#F2A900` (ce que tu dois faire), `AccentHover`, `AccentPress`, `Bone` `#F3E9DC` (là où tu
es, titres, texte), `TextSoft` `#CFCBC4` (texte secondaire, était 196, 200, 206), `Ground` `#15181C` (texte sur os et sur
ambre), `Night` `#16181D` (fond, sans violet), `Veil` `#0C0E12` (voiles et panneaux, remplace `Scrim`), `HitRed` `#E23A28`
(en partie seulement), `HitRedSoft` `#FF6A58` (petit texte rouge sur fond sombre), `NeutralTint` `#8A8F9C` (décor sans
skin). Fonds de carte : `CardLegendary` `#4C2226`, `CardExceptional` `#38244B`, `CardRare` `#22325A`, `CardCommon`
`#2E3239`, `CardOrigin` `#23262C` (skin d'origine). `Scrim` reste tant que des écrans non refaits s'en servent (ménage
à l'étape 8) ; `SunWhite` est retiré à l'étape 3 (volets en os).

Raretés (`Rarity`) : fond de carte et couleur des losanges, 8 x 8 px tournés de 45°, 4 px d'écart (`Layout.Diamond`,
`DiamondGap`) : légendaire 4 `#EB4B4B`, exceptionnel 3 `#AA46DC`, rare 2 `#4678E6`, commun 1 `#96A0AC`. Le nombre double
la couleur pour les daltoniens (`UIKitRules.DIAMONDS`). Les couleurs sont celles de `ShopCatalog.RARITIES` (test).

Transparences (`Surface`, `BackgroundTransparency`) : panneau et choix au repos `Veil` 0,40 (0,20 au survol) ; bouton
secondaire `Bone` 0,84 (0,74 survol, 0,90 appui) ; bouton indisponible `Bone` 0,92, texte os 0,55 ; option d'un réglage
au repos `Bone` 0,90 ; filet de 1 px entre deux lignes `Bone` 0,88 ; piste d'une barre `Bone` 0,78 (0,70 en partie) ;
piste du curseur 0,72 (sources `Composants` et `Reglages`, rgba .28) ; anneau de carte survolée `Bone` 0,55.

Texte (`TextSize`, roles, en px CSS des maquettes) : nom du skin, de la caisse ou de l'état `Name` 72 (68 à 72,
`NameHero` 88 pour un skin obtenu et le nom de la map), Display capitales ; titre d'une page à lire `PageTitle` 56 ;
bouton `Button` 24 ; chiffre mis en avant `Figure` 22 à `FigureMax` 34 ; JOUER dans la barre `PlayTab` 26 ; onglet, nom
de carte, libellé `Label` 18 (BodySemi ou BodyBold) ; phrase `Phrase` 18 à `PhraseMax` 20 (BodySemi) ; détail `Detail`
16, plancher. **Piège (mesuré à l'étape 2) : un px CSS n'est pas un `TextSize`.** À valeur égale, Roblox dessine Oswald
et Titillium à 0,70 de la taille CSS (IREZUMI en Oswald 700 : 165 px de large à `TextSize` 72, 233 px sur la maquette à
72 px ; « Skins », « Exceptionnel », « ÉQUIPÉ » : même rapport). Les jetons étaient donc les px CSS x 1,42 ; à
l'étape 3, les titres de Jouer et de Déploiement restaient 4 à 5 % moins larges que la maquette : **facteur 1,49**
(demande de l'utilisateur, 17/12 ; `UITheme.CssText`, fonction `css`) : `Detail` 24, `Label` 27, `Button` 36,
`PageTitle` 83, `NameMin` 100 (101 voulu), `Name` 100 (107 voulu).
Roblox plafonne `TextSize` à 100 : `NameHero` (125 voulu) reste à 100, une `UIScale` sur le texte sera à prévoir à
l'étape qui s'en sert. Les cotes de position et de taille des cadres, elles, restent 1 px CSS = 1 offset.

### Composants (`src/client/ui/UIKit.luau`, règles dans `UIKitRules`)

Image : `docs/ui/refonte/ecrans/Composants.png`. Tous rectangulaires, sans arrondi ni contour (seul rond : le bouton du
curseur). Chaque composant renvoie une table (`Instance` et ses setters) ; ses états viennent de `UIKit.bindStates` et
`UIKitRules` : indisponible prime sur l'appui, l'appui sur le survol. Appui = échelle 0,97 (`Motion.Press`), survol en
`Motion.Hover`. Focus manette : `UIKit.setFocusRing` pose `SelectionImageObject` = anneau os de 3 px à 3 px hors du
composant, l'écart rempli de `Night` comme la maquette. Les anciens `accentButton`, `ghostButton`, `tag`… restent pour
les écrans non refaits.

| Composant (`UIKit`) | Repos | Survol | Appui | Indisponible |
|---|---|---|---|---|
| `primaryButton`, 220 x 56, Display 24 | Accent, texte Ground | AccentHover | AccentPress, 0,97 | Bone à 0,92, texte Bone à 0,55 |
| `secondaryButton`, 220 x 56 | Bone à 0,84 | Bone à 0,74 | Bone à 0,90, 0,97 | comme ci-dessus |
| `skinCard`, 170 x 106 (5 par ligne, 12 px d'écart) | fond de rareté | anneau intérieur 3 px Bone à 0,55 | 0,97 | sans objet |
| `choice` (emplacement, catégorie, caisse), 48 px, BodyBold 18 | Veil à 0,40 | Veil à 0,20 | 0,97 | opacité 0,6 |
| `tabs` (onglets du haut, 44 px, 13 px de marge) et `filters` (36 px, 16 px, 20 px d'écart) | TextSoft | Bone | Bone | sans objet |

- **Actif** : carte regardée (`setWatched`) = anneau intérieur Bone plein. Choix actif (`setActive`) = aplat Bone, texte
  Ground. Onglet et filtre actifs (`setActive`) = trait Bone de 3 px sous le texte, qui glisse jusqu'au nouvel onglet
  (`Motion.Nav`).
- **Équipé** (`skinCard.setTag("equipped")`) : étiquette Bone en haut à droite, 22 px, coche 12 × 10 puis « Équipé » en
  BodyBold 16, texte Ground, 7 px de marge et 5 px entre les deux (`sources/Inventaire.dc.html`, la page validée ;
  `Composants.dc.html` montre le mot seul, il a tort). Possédé dans le shop (`"owned"`) : même étiquette en TextSoft,
  coche seule (`UIKit.checkIcon`).
- **Un seul grand bouton ambre par écran.** Exceptions : les packs de gemmes (quatre achats de même rang) et RÉCUPÉRER sur
  une mission finie.
- **Pastille** (`badge`, aussi `tabs.setBadge`) : ambre, 22 px de haut, nombre de choses à faire en BodyBold 18 ; masquée à
  zéro, bat en `Motion.Pop` (1,25 puis 1, comme le solde) quand le nombre change.
- **Réglage à choix** (`optionPicker`) : toutes les options côte à côte, 40 px de haut, 112 px au moins, 14 px de marge,
  2 px d'écart ; repos Bone à 0,90, choisie en aplat Bone à texte Ground. Remplace les flèches ‹ ›.
- **Curseur** (`slider`) : piste de 4 px, partie remplie Bone, bouton rond de 22 px, zone cliquable de 44 px, valeur à
  droite en Display 22 (56 px, 24 px après la piste). Clic ou glisser à la souris ou au doigt.
- **Touche** (`keyBox`) : boîte Bone de 40 px de large au moins, 36 de haut, BodyBold 18. En attente (`setWaiting`) :
  Accent avec « Appuie… ». Un refus (`refuse`) affiche son motif à la place pendant 1,5 s.
- **Barre de progression** (`progressBar`) : 4 px, piste Bone à 0,78 (0,70 en partie), partie remplie Bone.
- **Messages ponctuels** : ils remplacent la ligne sous le titre pendant 4 s, en Bone. Plus de bandeau sous les onglets
  (géré par la page, étape 3).
- **Zone cliquable** : 44 px au minimum (`UIKit.hitArea` agrandit la zone invisible d'un petit visuel, centrée sur lui).

Animations (`UITheme.Motion`) : survol `Hover` ; appui `Press`, échelle 0,97 ; changement de page : le contenu entre en
fondu avec 12 px de montée (`Enter`), l'ancien sort en `Exit`, barre du haut et décor immobiles ; trait d'onglet `Nav` ;
arme, nom et rareté d'un autre skin regardé : fondu croisé en `Color`, sans glissement ; pastille ou solde qui change :
`Pop` ; grille de cartes : apparition d'un bloc, sans décalage carte par carte. « Mouvement réduit » de Roblox
(`GuiService.ReducedMotionEnabled`, `UIKit.reducedMotion`) : fondus seulement (ni échelle d'appui, ni glissement du trait,
ni battement), et l'ouverture de caisse montre directement le résultat.

Échelle des menus refaits (`UIKitRules.menuScale`) : `min(hauteur / 720, largeur / 1280)`, entre 0,6 et 1,6 ; le bloc
de 1280 px est centré, le décor couvre l'écran ; sous 0,6 (`menuScrolls`), la zone principale défile verticalement et la
barre du haut reste fixe. Le HUD garde `scaledRoot`.

Décision pour l'Inventaire (étape 2, prise avec l'utilisateur) : les skins sont triés d'origine, équipé, puis par rareté
(du plus rare au plus courant), dans l'ordre du catalogue à rareté égale. Elle remplace « puis les plus récents » de la
section 7 de la spec.

## Inventaire (#772, étape 2)

Page d'arrivée du menu (`src/client/ui/InventoryScreen.luau`, règles pures `InventoryScreenRules`). Images de
référence : `docs/ui/refonte/ecrans/Inventaire.png`, `Inv-Skin.png`, `Inv-Couteau.png`, `Inv-SansSkin.png` ; cotes :
`sources/Inventaire.dc.html` (les trois autres ne font que l'appeler avec un autre état).

- **Décor** (`MenuDecor`) : image grise publiée `rbxassetid://78255567370244` (`assets/scene.png` de la refonte,
  1600 x 900), `ImageLabel` plein écran en `Crop`, fond `Night` tant qu'elle charge. **`ImageColor3` = teinte de la
  rareté du skin regardé** (`src/shared/RarityTints.luau`, `InventoryScreenRules.tint`) : légendaire rouge,
  exceptionnel violet, rare bleu, commun gris, d'origine `NeutralTint` ; transition `Motion.Tint` (0,4 s, Quad Out).
  **Décision de l'utilisateur (reprise de l'étape 2), elle remplace la SPEC section 4 et `assets/Teintes.luau`** : la
  teinte par skin (couleur dominante du rendu) donnait du bleu à Trempe, du jaune à Mosaïque (légendaires) et du gris à
  Remorqueur (exceptionnel), sans lien avec la rareté affichée. Chaque teinte garde la teinte (h) de la couleur des
  losanges, clarté 0,67 et saturation au plus 0,46 comme les anciennes (texte os lisible ; testé dans
  `InventoryScreenRules.spec`, ainsi qu'une teinte par rareté de `ShopCatalog.RARITIES`). Un nouveau skin n'a rien à
  ajouter : sa rareté suffit. **Les pages suivantes (Jouer, Réglages…) prendront la teinte de la rareté du sniper
  équipé** (`InventoryScreenRules.tint(skin équipé)`). Voile vitrine `Veil` vertical calé sur le bloc (0,45 en haut, 0
  de 90 à 270 px, 0,62 à 440, 0,82 en bas), prolongé à sa valeur de bord au-dessus et au-dessous. L'image est préchargée
  avec le menu : l'écran de chargement attend `MenuDecor.isReady()` en plus de la scène.
- **Bloc** (`UIKit.menuBlock`, `UIKitRules.menuLayout`) : 1280 x 720 à l'échelle `min(h / 720, w / 1280)` bornée
  0,6 - 1,6, centré ; descendu si son contenu (y = 84) passerait sous les boutons Roblox ; plus haut que la fenêtre
  (téléphone), la page défile. Le décor, lui, couvre tout l'écran (et le personnage du menu, qui tient le sniper
  équipé pour les autres pages).
- **Colonne de gauche** (x = 40, y = 96, 248 px) : emplacements « 1 Sniper » et « 2 Couteau » (`UIKit.choice` de
  116 px : numéro en boîte de 24 px, nom en BodyBold 16, rendu texturé de l'arme équipée, ligne « AWP **Irezumi** »).
  Actif en aplat os, texte Ground ; inactif en voile à 0,40, rendu à 0,9 d'opacité. Sous Couteau, quand il est actif,
  les modèles de couteau possédés (`InventoryScreenRules.models`, ordre de la maquette : M9 Bayonet, Karambit,
  Balisong, Miasma), choix de 46 px avec la silhouette plate de l'arme, 6 px d'écart. Touches des emplacements (1 et
  2 par défaut) et R1 / L1 changent d'emplacement.
- **Arme regardée** (zone principale x = 328, 912 px) : grand rendu texturé centré dans 912 x 240 à y = 84 (cadre
  agrandi de 8 % pour compenser la marge de `weaponSilhouette`), nom en Display 72 (y = 326), puis losanges, rareté et
  arme (« Exceptionnel AWP ») ; arme sans skin au catalogue (Karambit…) : son nom en grand et « D'origine ». Changer de
  carte : fondu croisé `Motion.Color` du rendu et du nom (deux couches qui se relaient), sans glissement. À droite,
  ÉQUIPER (`UIKit.primaryButton`, seul bouton ambre de la page) ou, déjà équipé, la coche et « ÉQUIPÉ » à sa place.
- **Grille** (y = 480 jusqu'au bas du bloc, défilante) : « Skins » puis les filtres à droite (à partir de 5 cartes :
  Tous, puis chaque rareté présente avec losanges et nombre ; `UIKit.filters`, 32 px, trait os sous tout le filtre
  actif). Cartes `UIKit.skinCard` de 172,8 x 100 (5 par ligne, 12 px d'écart). **Petits rendus** (cartes, emplacements :
  `weaponSilhouette` avec `small`) : une arme bien plus longue que le cadre (AWP, `UIKitRules.smallArtCrops`) est
  cadrée à la hauteur du cadre (166 x 49 à y = 22), crosse à 3 % du bord gauche et canon coupé à droite, comme la
  maquette ; une autre (M9, Karambit) tient entière. **Emplacements de la colonne : arme toujours entière**
  (`whole`, retour de l'utilisateur : le canon coupé de l'AWP gênait sur le skin équipé ; il l'accepte sur les cartes).
  **Karambit couché** comme les autres couteaux, anneau à gauche, lame à droite, croc vers le haut
  (`WeaponProfile.REFERENCES`, même face qu'avant) : debout, il ne remplissait pas les cadres larges. Éclairage de face, ambiant blanc : avec l'éclairage du grand rendu
  (ambiant 170), les petits rendus sortaient sombres et gris, les skins indiscernables (reprise 1 de l'étape 2). Aucun
  objet de plus par carte (25 rendus : 9,2 ms contre 9,7 à 11 ms avant, mesuré dans Studio). **Un clic regarde** la carte (anneau,
  teinte, fondu) ; **ÉQUIPER ou un double-clic** (deux activations à moins de 0,4 s) l'équipe : remote `EquipItem`,
  l'écran ne change qu'à la réponse du serveur. **Ordre (décision de l'utilisateur)** : d'origine, l'équipée, puis du
  plus rare au plus courant, ordre du catalogue à rareté égale (la sauvegarde n'a pas de date d'obtention). Un couteau
  sans autre skin : sa carte d'origine et « Pas encore d'autre skin pour ce couteau. »
- **Masqué à l'étape 2** (logique absente, SPEC section 1 : ne rien simuler) : tuile Caisses, pastille du nombre de
  caisses, états `Inv-Caisses` et `Inv-Vide` (#730, #731). Tenue et Effet restent masqués (`OUTFITS_ENABLED`,
  `SHOP_ENABLED`) ; s'ils reviennent, ils s'ajoutent en emplacements 3 et 4 de la colonne.
- **Barre du haut** de la refonte depuis l'étape 3 (section « Jouer »), titre « SURF FFA / COMBAT DE SURF » supprimé.
  L'Inventaire n'est plus la page d'arrivée : le menu s'ouvre sur Jouer. Le décor appartient au menu (`MainMenu`),
  l'Inventaire ne le teinte que quand il est la page ouverte (`InventoryScreen.setActive`), et il revient à son arrivée
  (Sniper, skin équipé) une fois sorti en fondu.
- **Netteté des rendus (retour « les skins sont flous », reprise de l'étape 2)** : grand rendu, emplacements et liste
  des modèles reçoivent un ciel neutre (`UIKit.addEnvironmentSky`, clone d'un seul `Sky` source) ; **les cartes de la
  grille n'en ont pas** (gain +4 % pour 1,7 à 2,7 ms par image avec les 33 viewports : pas rentable, décision du
  relecteur). Cause et mesures : « Pièges connus », `ViewportFrame` sans `Sky`. Ciel : côtés = image grise du décor
  (`MenuDecor.IMAGE`, sombre, garde les noirs), haut et bas = `rbxasset://textures/SurfacesDefault.png` (texture grise du
  moteur, claire, fait ressortir le relief) ; aucun asset à publier. Mesuré à 1280 x 720 : grand rendu Mosaïque
  laplacien 354 → 549 (+55 %), canon noir 14 → 34 neutre (B - R -1 ; le ciel de la map donnait +15 à +20, bleuté) ;
  emplacements : pas de gain mesurable à leur taille. Temps par image, Inventaire ouvert, 8 `Sky` : 25,2 et 27,1 ms
  contre 27,4 et 26,3 ms sans (Studio chargé, différence dans le bruit). Piste écartée : l'arme posée en 3D dans le monde
  devant la caméra du menu (pas plus nette que le `Sky`, décor à trouer, et la profondeur de champ du menu `MenuBlur`,
  foyer à 17 studs, floute une arme plus loin). Planches : `worktrees/.briefs/772-etape2/r1-netete-*`, `r2-*`.
- Écarts connus avec la maquette : pas d'ombre portée floue sous le grand rendu (pas de flou dans l'interface Roblox ;
  une copie nette décalée ferait un double contour) ; Karambit, Balisong et Miasma montrent leur vrai rendu là où la
  maquette, faute de rendu, dessinait une silhouette os.

## Règles communes à tous les écrans (#308)

Harmonisation faite en #308, à partir de l'écran d'équipement (disposition validée par l'utilisateur) : les autres écrans
avaient chacun leur écriture du même état. Un nouvel écran suit ces règles ; s'en écarter se décide avec l'utilisateur.
**Depuis #772, un écran refait suit la « Charte de la refonte » ci-dessus** : les règles marquées « remplacée » ne valent
plus que pour les écrans pas encore refaits.

- **Deux cadres, selon le rôle du personnage.** *Remplacée (#772) : décor de rampes teinté derrière les menus, le
  personnage ne reste que dans Jouer ; gabarit commun (barre du haut, colonne de gauche à x = 40, zone principale à
  x = 328), cf. `docs/ui/refonte/SPEC.md` section 6.* L'écran d'équipement tient à gauche, le personnage net à droite : il
  tient l'arme qu'on choisit. Les écrans secondaires (Réglages, Infos, Feedback, menu en partie, `MenuPage`) sont un
  bloc centré de 780 px sur un voile, sans panneau : titre, onglets en boîte, contenu, actions en bas au centre, sur la
  copie de la map (`MenuScene`, mode `map`, personnage centré derrière le bloc). **Piste rejetée (#308) : le cadre de l'équipement appliqué à tous les écrans.** Essayé dans le moteur, refusé
  par l'utilisateur : « comme il n'y a rien à droite c'est trop bizarre, dans tous les jeux ces éléments sont
  centrés » ; l'équipement est l'exception, pas la règle.
- **Ambre = « là où je suis »**. *Remplacée (#772) : l'ambre dit « ce que tu dois faire », l'os dit « là où tu es »
  (choix actif en aplat os, onglet actif souligné d'os).* Sous-onglets (catégories des Réglages et d'Infos, emplacements de l'équipement) : boîte
  ambrée pleine à texte sombre (`MenuShot.boxChoice`), une seule à la fois. Barre du menu : texte os vif souligné
  d'ambre. **Piste rejetée (#308) : les onglets du menu en boîtes** (onglet ouvert en boîte ambrée, JOUER en boîte
  os) : deux boîtes pleines côte à côte, de tailles et de couleurs différentes, l'utilisateur n'a pas aimé le rendu.
  JOUER reste en gros texte ; souligné seulement quand le lobby (#523) est ouvert (le soulignement veut dire « page ouverte »).
- **Rouge d'impact = « à moi » ou survolé** : *remplacée (#772) : rouge en partie seulement ; dans les menus, « moi » =
  ligne en os plein.* Arme équipée, ligne du joueur au classement et au kill feed, survol d'un
  choix. Jamais pour dire quelle page est ouverte.
- **Touche nommée dans un menu = boîte os à texte sombre** (`UIKit.tag`, `UIKit.keyHint` : aide de l'équipement,
  Infos > COMMANDES, menu en partie). Dans le HUD, les touches sont un mini-clavier 3D (`KeyDisplay`, #406).
- **Action principale d'un écran** (RETOUR, ENVOYER, REPRENDRE) : texte os vif, les autres en os atténué (`page.action`,
  `page.choice`), l'action principale en dernier (à droite).
- **Aucun texte sous 16 px** (`UITheme.TextSize.Min`), libellés ambrés compris (`UIKit.accentLabel`) : à 12 ou 14 px ils
  étaient illisibles une fois l'écran réduit (« COMBAT DE SURF », « FREE FOR ALL », « RANG », « MUNITIONS »,
  « RÉAPPARITION », étiquettes et aide de l'équipement).
- **Une seule famille de police, Oswald** : *remplacée (#772) : Oswald pour les noms, chiffres et boutons, Titillium
  (`Body`, `BodySemi`, `BodyBold`) pour le reste ; capitales pour les titres et les boutons seulement.* Gras pour les titres et les chiffres, medium pour les libellés, regular
  (`Fonts.DisplayText`) pour le texte courant (Infos, champ du Feedback, noms du classement). Titillium n'est plus
  utilisé par les écrans.
- **Filets** : os à 0,88 de transparence, partout (lignes des Réglages et des commandes). *Complétée (#772) : le filet
  de 1 px entre deux lignes reste, mais plus aucun contour : aplats ; seul contour, l'anneau de la carte regardée.*
- **Ombre décalée** : 3 px au plus sous 50 px de texte ; à 5 px, « CLASSEMENT » se lisait en double. *Remplacée
  (#772) : aucune ombre de texte dans les menus ; gardée en partie (2 px, 4 px pour la vitesse).*
- **Mêmes mots pour les mêmes chiffres** : KILLS, MORTS, K/M au classement comme sur la fiche de statistiques.
- **Rien de penché dans le HUD** : le compteur de vitesse est droit depuis #308 (il répondait au titrage penché de
  l'accueil, disparu en #117).

Piste écartée (#308) : le rapport « Industrial Competitive 2.0 » (PDF joint à l'issue, écrit sans accès au jeu) proposait
des panneaux graphite partout, le jaune pour la sélection, Barlow Condensed et Inter. L'utilisateur a gardé la palette
(os, ambre, rouge d'impact), Oswald et l'absence de panneau, et n'a repris que l'idée d'unifier les états. Les lots
fonctionnels du rapport (HUD, aides de touches, responsive) ont leurs propres issues.

## Ce qui a été rejeté, et pourquoi

Essais successifs (maquettes HTML sur la page privée « Surf FFA, direction Vitesse ») :

| Essai | Retour de l'utilisateur |
|---|---|
| Aplats outremer, jaune et rouge, grande diagonale | Trop vif, ne fait pas « vitesse », compteur de vitesse trop gros |
| Traînées et ombre sur le texte | Effet de vitesse bas de gamme, typo simpliste |
| Bandes qui s'étirent | Simple semblant de vitesse |
| Murs en perspective CSS | Ressemble à une transition PowerPoint |
| Carte de parcours | Correct, mais sans lien avec le jeu |
| Personnage 3e personne avec sniper | Écarté par Claude avant présentation : rig en blocs et arme minuscule, rendu ridicule |

**Conclusions :**

- Ne pas valider une DA sur des maquettes HTML plates : prototyper dans le moteur dès que l'idée repose sur de la 3D.
- Montrer et faire essayer plutôt que décrire : l'utilisateur n'a pas d'idée précise a priori, il réagit à ce qu'il voit.
- Pousser les idées loin, puis vérifier la lisibilité : le premier titrage était trop abîmé (« SURF » se lisait « URF »).
- Compteur de vitesse et autres éléments de HUD : discrets, ils ne doivent pas prendre une grosse partie de l'écran.
- Pour une scène inventée : composer d'abord une image (plans, échelle, silhouette) dans une planche de rendus Blender, la
  faire choisir, puis seulement la construire dans Roblox. Pour une scène prise dans la map : chercher le cadrage
  directement dans Studio (`screen_capture` avec position et visée), le personnage posé à la main.

## Comment c'est construit

- `src/client/ui/MainMenu.luau` : menu (titre du jeu, onglets, solde ; rien ne se tire). Sa page d'arrivée, l'onglet
  INVENTAIRE (ARMES jusqu'à #772), est l'Inventaire de la refonte (`InventoryScreen`, section « Inventaire (#772) »),
  qui remplace l'écran d'équipement de #280 / #308 et sa fiche de statistiques (`StatsCard`, à reprendre dans Jouer à
  l'étape 3). L'ancienne disposition (titre « ÉQUIPEMENT », onglets en boîte, grille de quatre colonnes, personnage
  au tiers droit qui tenait l'arme survolée, aide en bas) n'existe plus.
  Pistes rejetées de l'ancien écran d'équipement : liste en texte seul qui s'ouvre au clic sur un emplacement (premier rendu de #280, refusé :
  « quand il faut deviner quelque chose en UX c'est une mauvaise chose ») ; armes puis skins en deux temps avec retour
  « ‹ ARMES » ; emplacements à gauche et liste à droite du personnage (#280, remplacé en #308). **Libellés ambrés :
  16 px gras à ombre** (`UIKit.accentLabel`) ; à 13 px avec contour noir, l'utilisateur les trouvait illisibles (la
  taille plus que la couleur). Les onglets sont dans leur propre `ScreenGui` (`MenuTabs`, DisplayOrder 4), au-dessus des écrans
  secondaires, avec le titre du jeu (« SURF FFA », « COMBAT DE SURF »), affiché sur toutes les pages (#308). **Onglet
  ouvert en os vif souligné d'ambre** (#308) : avant, JOUER était le seul onglet marqué (plus gros, souligné de
  rouge) et l'onglet ouvert à peine plus clair, on ne savait pas sur quelle page on était. JOUER reste plus gros ;
  depuis #523 il ouvre une page (le lobby) et se souligne comme les autres quand elle est ouverte. Sous les onglets, un message ponctuel (`MainMenu.showNotice`, 5 s, rouge d'impact à ombre) explique un
  retour au menu imprévu, par exemple une apparition impossible (#219) ; rendu provisoire, pas encore validé.
- **Fiche de statistiques (#301, `src/client/ui/StatsCard.luau`)** : sur l'accueil (pas d'onglet en plus, choix de
  l'utilisateur), en bas à droite sous les pieds du personnage (#308 : la grille d'équipement occupe la gauche, la
  fiche prend la place des stats d'arme de la référence), sur un fond de coin (`cornerScrim` « BottomRight »). Cinq
  colonnes de 74 px séparées par des filets comme les onglets (~460 px en tout : à 84 px, la fiche mordait sur la
  4e colonne de la grille d'équipement, même en 16:9) : chiffre os à ombre (Oswald 28 px), libellé ambré dessous (KILLS,
  MORTS, K/M, ROUNDS, VICTOIRES). Lue dans l'attribut informatif `PlayerStats` du Player (`StatsRules.ATTRIBUTE`, posé
  par `StatsStore` une fois le stocké lu puis à chaque kill, mort et fin de manche ; jamais relu par le serveur, pas de
  remote). Attribut absent (chargement en cours, ou en échec : Studio sans accès aux API) : « — » partout
  (`HUDRules.STATS_UNKNOWN`), jamais des zéros présentés comme vrais. Mise en forme dans `HUDRules.statsView` (testée,
  client : le module partagé `StatsRules` ne garde que l'attribut) : ratio du classement (`formatKD`, sans mort il vaut
  les kills, sans décimale à partir de 100), compteurs en chiffres complets sous 10 000 (espace des milliers dès 1 000)
  puis abrégés et tronqués (« 12.3k », « 1.2M »). Les kills et morts face aux bots ne comptent pas
  (`ParticipantRules.killCountsInStats`) : la fiche ne suit donc pas le classement d'une manche jouée contre des bots.
- `src/client/ui/MenuPage.luau` : gabarit des écrans secondaires (Réglages, Infos, Feedback, menu en partie), sans
  panneau : bloc centré de 780 px (`page.block`, cotes exportées : `BlockWidth`, `PageTitleY`, `TabsY`, `ContentTop`,
  `ContentBottom`) sur le voile du classement. Choix de l'utilisateur en #117, confirmé en #308. Titre centré (Oswald
  gras 40 px à ombre), toujours affiché : au menu sous les onglets, en partie sous le timer du round, resté visible
  au-dessus du voile (#220). `page.tabs(titres, onSelect)` : onglets en boîte centrés sous le titre, renvoie de quoi
  marquer l'actif ; `page.action(texte, action)` : actions en bas au centre, dans l'ordre des appels ; `page.choice` :
  choix en texte, os atténué au repos, os vif une fois choisi (`setSelected`), rouge d'impact au survol.
  `MenuPage.followTopbar` et les cotes `Edge`, `TitleY`, `TitleSize` servent à la colonne de gauche de l'accueil.
- *Réglages, Infos, Apprendre et Feedback refaits à l'étape 4 de #772 (section « Réglages, Infos, Apprendre, Feedback ») :
  ils ne passent plus par `MenuPage`. Ancienne description, pour l'historique :* Réglages (`SettingsMenu.luau`) : catégories en onglets en boîte sous le titre (#308 ; avant, colonne à gauche avec
  barre ambrée sur l'active, disposition C de #117), lignes de 46 px sur toute la largeur du bloc (nom, contrôle,
  valeur os à ombre, filet). Place : 9 lignes au plus par catégorie avant les actions (`MenuPage.ContentBottom`), pas de
  défilement ; une section qui ne tient pas devient une catégorie (VISEUR, #251). Un curseur sans décimale donne des
  entiers (px du viseur) ; les autres gardent leur précision (ne pas arrondir : les sensibilités déjà sauvegardées
  changeraient au chargement). Contrôles : curseur (trace continue, poignée en pastille os, rouge au survol ; une barre segmentée ferait perdre
  la précision de la sensibilité) et choix fermé « ‹ VALEUR › ». RÉTABLIR remet la catégorie affichée à ses valeurs par
  défaut. Ajouter un réglage : une ligne dans `buildCategories` (avec son champ dans `PlayerSettings` pour qu'il soit
  conservé) ; une catégorie sans réglage n'est pas créée.
  TOUCHES (#100) : chaque ligne nomme l'action et la valeur donne le geste (choix de l'utilisateur : « Arme suivante :
  MOLETTE BAS », pas « Molette vers le haut : PRÉCÉDENTE »). « Arme suivante » (MOLETTE BAS par défaut) et « Arme
  précédente » (MOLETTE HAUT) portent le même réglage et se suivent ; AUCUNE coupe la molette. Les gestes de molette
  s'affichent en icônes (#254, `UIKit.mouseIcon`, option `icon` de `addPicker`) : souris dessinée en Frames (contour,
  molette pleine), chevron au-dessus (vers le haut) ou en dessous (vers le bas), en os à ombre de 1 px (à 2 ou 3 px le
  chevron se lit en double ; corps de 14x20 px : plus large, la souris passait pour un œuf) ; AUCUNE reste en texte. L'icône
  « clic molette » (`wheelClick`, sans chevron) existe mais ne sert pas : le clic molette n'est pas une touche proposée.
  L'aide de l'équipement et Infos > COMMANDES gardent « MOLETTE » en boîte. Puis une ligne par emplacement
  (#280 : « Arme 1 · AWP », « Arme 2 · KA BAR », nommées d'après l'arme équipée, renommées quand l'équipement arrive ou
  change). On clique sur la touche, elle affiche « APPUIE… », la
  touche suivante est prise ; Échap ou un clic ailleurs annule. Une touche d'un autre emplacement est échangée ; une
  touche du jeu (déplacement, R, F, P, F3/F4…) ou hors liste (Espace, Maj, Tab…) est refusée par un message en rouge
  d'impact sur la ligne. Seules les lettres, les chiffres du haut et les touches F sont proposées : libellés courts dans
  la barre d'armes. RÉTABLIR remet molette et touches ensemble.
- Menu en partie (`InGameMenu.luau`, #157) : *rendu refait à l'étape 5 de #772 (section « HUD, classement,
  élimination, menu en partie ») : plus de `MenuPage`, de titre « MENU » ni d'aide de touche ; le comportement
  ci-dessous reste.* La touche `PlayerSettings.MENU_KEY` (P, seule constante de cette touche :
  réservée pour la barre d'armes, rappelée dans Infos) ouvre en partie un écran `MenuPage` titré « MENU » : colonne
  centrée de choix en texte (taille 40) REPRENDRE (os vif), RÉGLAGES, puis MENU PRINCIPAL écarté ; aide en bas au
  centre, touche en boîte : « P REPRENDRE », puis « LA PARTIE CONTINUE ». RÉGLAGES remplace l'accueil par l'écran Réglages (présentation `modal`,
  même écran que celui du menu principal, sans copie) dont RETOUR revient à l'accueil du menu. P referme tout, Échap
  aussi (Roblox ouvre son menu par-dessus ; `GuiService.MenuOpened` ferme tout). Le jeu n'est pas en pause (FFA) : le
  menu est une surcouche, sur un voile noir à part (`InGameMenuBackdrop`, DisplayOrder 2, actif : il retient les clics
  pour qu'ils ne partent pas en tirs) qui reste posé quand les Réglages remplacent l'accueil. Tant qu'il est ouvert :
  souris libre (retenue même si `FPSCamera` la verrouille à une réapparition, la valeur voulue par le jeu est rendue à
  la fermeture), touches de jeu coupées (`InputModule.setSuspended`), barre d'armes inactive, crosshair et affichage
  des touches masqués. Disponible vivant ou mort (`InGameMenuRules.available` : `IN_ROUND`, `DEAD`), fermé
  ailleurs ; au menu principal, P ouvre ou ferme ses Réglages. Vues et routage de la touche : `InGameMenuRules`
  (testées). MENU PRINCIPAL : arme rangée, remote `LeaveRound` (le serveur retire le joueur du round, cf.
  `docs/architecture.md`), puis état `MENU` sans attendre la réponse.
- `src/client/ui/MenuShot.luau` : choix en texte à ombre décalée (`textChoice`, l'ombre s'estompe avec le choix
  désactivé) ; un clic déclenche l'action, sans tir. `locks` (exclusif) n'est plus utilisé : il n'était déjà plus transmis
  par `textChoice` depuis #308, et JOUER ouvre le lobby depuis #523 (LANCER se garde lui-même d'un double clic).
- `src/client/ui/MenuCursor.luau` : souris système réimposée à chaque image tant que le menu est ouvert.
- `src/client/systems/game/MenuScene.luau` : accueil sur la map (#253, section dédiée plus bas).
- `src/client/systems/game/MenuSceneRules.luau` : règles pures testées (`tests/specs/MenuSceneRules.spec.luau`).
- `src/client/ui/Transition.luau` : volets blancs ; JOUER les ferme aussitôt (#253 : plus d'explosion avant).
- `UIKit.shadowedText` : texte os doublé d'une ombre noire décalée, commun au HUD et au menu. `UIKit.accentLabel` : libellé
  ambré du menu (16 px gras, même ombre, sans contour, #280).
- CoreGui Roblox désactivés dans `init.client.luau` : `PlayerList`, `Backpack`, `Health` (#307 : la barre de vie native
  apparaissait au premier dégât, au-dessus du kill feed, et restait jusqu'au menu). Pas d'affichage de la vie dans le HUD
  pour l'instant (choix de l'utilisateur) ; s'il en faut un, le brancher sur `HUDRules.gameHudVisible`.
- `src/client/ui/Speedometer.luau` (*palier, « u/s » et remplissage passés à l'os à l'étape 5 de #772*) : compteur de vitesse, en bas à gauche : chiffres os droits de 72 px avec ombre noire décalée, alignés à droite d'une case fixe (le palier et l'unité ne bougent pas), nom du palier et « U/S » ambrés à droite, bande ambrée horizontale crantée aux seuils, tout passe au rouge d'impact au dernier palier (`HUDRules.speedTier`, `speedFill`). Sur un fond sombre sans bord : image de dégradé de coin (`tools/ui/make_corner_scrim.py`, `assets/ui/hud/`) teintée par `ImageColor3`. Jusqu'à #308 : piste « Titrage », chiffres de 92 px penchés de -6° et bande en biais (`UITheme.Layout.HudLean`, retiré).
- `src/client/ui/WeaponBar.luau` (*aspect refait à l'étape 5 de #772 : nom, numéro en boîte, plus de trait rouge ; voir
  cette section*) : barre d'armes en bas à droite ; remplace le Backpack Roblox
  (`CoreGuiType.Backpack` désactivé dans `init.client.luau`). Par arme : silhouette plate tirée des MeshParts de son viewmodel
  (bras exclus) dans un `ViewportFrame` blanc teinté par `ImageColor3`, nom et touche. L'arme en main est en os, avec son
  numéro et un trait en rouge d'impact, les autres sont grisées ; toute la barre (fond compris) disparaît 2,5 s après le dernier changement d'arme
  (`HUDRules.WEAPON_BAR_FADE_DELAY`). Deux emplacements depuis #280 (le sac ne contient que l'arme équipée de chacun),
  dans l'ordre `InventoryRules.SLOTS` : 1 · SNIPER, 2 · COUTEAU (`HUDRules.slotOrder`).
  Équipement : touches des emplacements (1 et 2 par défaut) et molette (vers le haut = arme précédente par défaut),
  réglables dans Réglages > TOUCHES (#100) ; toucher d'un emplacement, L1/R1 à la manette (fixes). La barre ignore
  touches et molette pendant que le menu en partie est ouvert (`InGameMenu.isOpen`, Réglages compris).
- **Compteur de munitions retiré (2026-12-06).** Le jeu n'a plus de balles ni de rechargement (seule la cadence limite les
  tirs) : `AmmoCounter` (#158, « chargeur / réserve » à gauche de la barre d'armes), `HUDRules.AMMO_BOX`,
  `HUDRules.formatReserve`, le bouton tactile `RECH.` et la touche R (`KeyBindings` `reload`, ligne « Recharger » de
  l'écran Infos) n'existent plus. Les captures `hud-awp*.png` de `docs/ui/captures/` datent d'avant et montrent encore le
  compteur. La barre d'armes et le compteur de vitesse n'ont plus de voisin à leur gauche.
- Réglage « Auto-bhop » (#255) : catégorie MOUVEMENT de `SettingsMenu` (une seule ligne, ACTIVÉ par défaut), `PlayerSettings.autoBhop`, lu à chaque tick par `MovementController` et passé à `BhopSystem` : sans respawn.
- Réglage « Conseils » (#291) : catégorie GÉNÉRAL de `SettingsMenu` (dans GRAPHISMES jusqu'à #518), ACTIVÉS par défaut, suivi par RÉTABLIR ; `PlayerSettings.deathTips` (absent d'un
  réglage sauvegardé = activés). Coupé, l'écran de mort d'un débutant n'affiche plus de conseil ; sans effet pour les autres.
- `src/client/ui/Crosshair.luau` (#195) : réglage « Visée simplifiée » (Réglages > VISEUR depuis #251, `PlayerSettings.simpleAim`, coupé par
  défaut). Par défaut, quatre traits fins os (longueur 9 px, épaisseur 2, écart 5) sans point central, doublés d'un contour
  noir de `OUTLINE` 1 px (`OUTLINE_TRANSPARENCY` 0,1) : sur fond blanc seul le contour se lit, sur sol ou mur sombre le trait os.
  **Viseur personnalisé (#251)** : catégorie VISEUR des Réglages, « Visée simplifiée » en tête (l'interrupteur), puis couleur
  (palette fermée `UITheme.CrosshairPalette` : os, blanc, ambre, rouge d'impact, vert, cyan ; libellé du choix dans sa
  couleur), longueur 2 à 20 px, épaisseur 1 à 6, écart central 0 à 15, point central, contour, opacité 0,20 à 1 (pas
  d'invisible). Bornes et défauts : `PlayerSettings.CROSSHAIR` (défauts = rendu d'origine), validés par `sanitize` (px
  entiers, couleur hors palette refusée). L'opacité vaut pour le trait et le contour. RÉTABLIR remet le style d'origine
  sans couper la visée simplifiée. Aperçu à droite des lignes de la catégorie, plus étroites que celles des autres catégories (#308 ; avant, sous la
  colonne des catégories, d'où #305), dans son conteneur : deux cases l'une sous l'autre (sable clair, sombre) où `Crosshair.draw`
  trace le viseur à sa taille réelle en px (le `UIScale` de l'écran est compensé par un `UIScale` inverse lu dans
  l'attribut `Scale` de `UIKit.scaledRoot`). En jeu, le crosshair se redessine dès que son style change (clé
  `Crosshair.styleKey`), sans respawn.
  Taille fixe en pixels, pas de `scaledRoot`. `ScreenGui` en `ScreenInsets.None` pour tomber sur le centre exact de la caméra,
  comme la lunette. Affichage = `HUDRules.crosshairVisible` appliquée à `HUDState` (voir « État du HUD ») : réglage actif, HUD de
  jeu visible (donc ni menu, ni mort, ni résultat), lunette absente et menu en partie fermé.
  Toutes les armes, couteau compris. Piste rejetée : point rouge central (criard, hors de la matière du HUD).
  Branches tracées par `Reticle.drawArms` (#222), comme le réticule de la lunette (`ScopeOverlay`) : quatre branches à
  `gap` px du centre, longueur en px ou en part du parent, contour de `outline.width` px par côté ; bouts ouverts
  (lunette) : couche plus large posée dessous, sur laquelle joue l'estompe `fade` ; crosshair (`pixelAligned`) : traits
  sur des px entiers (épaisseur impaire : un px de plus en bas ou à droite de l'axe, branches droite et basse décalées
  d'un px pour garder l'écart symétrique ; des demi-px seraient arrondis frame par frame et décolleraient le contour ;
  le `Root` du crosshair reste centré en part de l'écran : un `ScreenGui` désactivé garde une `AbsoluteSize` périmée,
  800x600, un centre calculé en px tombait hors du centre ; avec la mise à l'échelle d'affichage de Windows, un px
  d'interface n'est de toute façon pas un px physique), contour en cadre qui ferme les bouts, rien dessous (#251 : avec un contour dessous,
  baisser l'opacité assombrissait le trait au lieu de le rendre translucide). Point central `dot` en option. Limite connue : à opacité réduite et écart central
  inférieur à environ épaisseur / 2 + 2 px, branches, point et contours se superposent au centre et y paraissent plus
  opaques. Un nouveau réticule passe par là.
- `src/client/ui/KeyDisplay.luau` (#197) : réglage « Affichage des touches » (Réglages > GRAPHISMES, `PlayerSettings.keyDisplay`,
  trois valeurs `off` (défaut) / `simple` / `full`, validées par `sanitize`). Grille façon clavier en bas au centre (`BOTTOM_MARGIN`
  40 px, `scaledRoot`, entre le compteur de vitesse à gauche et la barre d'armes à droite) : touches de `KEY_SIZE` 40 px, `KEY_GAP` 4.
  **DA (#406, choix de l'utilisateur) : mini-clavier en vraie 3D, vu de face et plongeant.** `KeyDisplay.buildKeyboard` monte
  une petite scène dans un `ViewportFrame` (un stud = un pas de grille, caméra à champ de 2° très éloignée, donc quasi
  orthographique, plongée de 58°) : plaque `C.Scrim` translucide sous les touches (elle détache le clavier d'un sol clair),
  keycaps évasés en pièces (jupe assombrie, dessus plus clair et en retrait ; coins arrondis par deux pavés croisés et quatre
  cylindres debout), éclairés par la lumière du `ViewportFrame` (dessus clair, face avant plus sombre). Couleurs : touches os à
  libellé sombre (`CAP_KEY`), « modificateurs » Espace, Ctrl, Maj, M1, M2 en ambre (`CAP_MOD`) ; enfoncée, la touche descend
  dans la plaque (`CAP_PRESS`, moins que l'épaisseur de la plaque) et passe au rouge d'impact à libellé os (`CAP_DOWN`).
  **Piège : un `ViewportFrame` ne rend ni `SurfaceGui` ni texte.** Les libellés sont des `TextLabel` droits posés au-dessus,
  à la projection du centre du dessus de chaque touche (calcul de la caméra : champ vertical, rapport largeur / hauteur), et
  ils suivent la touche enfoncée. Emprise à l'écran : `HUDRules.keyDisplayFootprint` (point de vue `KEY_DISPLAY_VIEW`, partagé
  avec la scène), testée ; la taille des touches est celle de #229 (échelle 1), plaque en plus.
  Pistes rejetées (#406, en jeu) : clavier tourné en isométrique (vu de côté, lacet de 15 à 28°) : « ça rend pas bien », le bloc
  de droite remonte et penche ; variantes 2D proposées et non retenues : bloc extrudé oblique (épaisseur en bas à droite),
  profil bas à tranche avant seule. Avant #406 (#229) : keycaps 2D en relief façon vrai clavier (ombre portée, rebord sur les
  quatre côtés, dessus bombé en dégradé), jugés « vus du dessus avec tous les bords ».
  **Écran étroit (#247, retiré le 2026-12-06) :** la grille remontait au-dessus du compteur de munitions quand elle
  l'atteignait (`HUDRules.keyDisplayBottom`, `KEY_DISPLAY_CLEARANCE`, `AMMO_BOX`). Sans compteur, elle reste toujours à
  `KEY_DISPLAY_BOTTOM` (40 px) du bas, à toute taille d'écran, et n'a plus à être replacée au redimensionnement.
  Pistes rejetées (#229, captures en jeu) : grille de cases plates (fond `C.Scrim` translucide, case os pleine une fois enfoncée,
  rendu d'origine de #197, « overlay de stream ») ; lettres os à ombre sans cases avec trait rouge sous la touche enfoncée
  (« titrage », comme le timer) ; trait de bande sous chaque touche rempli d'ambre (« jauge », comme le compteur) ; directions en
  branches de crosshair (« réticule ») ; l'utilisateur voulait garder la grille du clavier, avec de la profondeur. Palettes de
  keycaps écartées : touches sombres à libellé os (relief invisible sur fond sombre) et deux tons sombre / os (plus proche de la
  référence, recommandée mais non retenue).
  `simple` : Z/Q/S/D et Espace en barre large dessous (pas d'accroupi) ; `full` : en plus, dans un bloc séparé
  à droite (M1, M2 / inspection / CTRL accroupi, MAJ marche lente ; la touche recharge a disparu le 2026-12-06 et l'inspection a pris sa case), pas les armes. La liste, la grille et la visibilité sont
  dans `HUDRules.keyDisplayEntries` / `keyDisplayVisible` (testées). Libellés : `LocalSettings.keyText` (disposition du clavier, AZERTY
  = Z Q S D), libellés fixes pour Espace, Ctrl, Maj et la souris. L'état vient de `UserInputService:IsKeyDown` /
  `IsMouseButtonPressed` à chaque Heartbeat (repeint seulement au changement). Les liaisons sont fixes et n'ont qu'une source (#224) :
  `src/shared/KeyBindings.luau` (action → noms d'`Enum.KeyCode`, `MOUSE` pour M1/M2 ; M2 lu par `WeaponSystem`, M1 reste
  `Tool.Activated`, fixé par Roblox ; tables gelées), lue par `InputModule` (`KEY_MAP`), par
  `HUDRules.keyDisplayEntries` (la grille `KEY_DISPLAY_LAYOUT` ne garde que la place et le libellé fixe de chaque action) et par
  les touches réservées de `PlayerSettings`. Une nouvelle action : sa liaison dans `KeyBindings`, sa case dans la grille (et dans `CAP_MODIFIERS` de `KeyDisplay` si sa touche est ambrée).
  Les cases suivent les touches physiques, pas l'action disponible : F et M2 s'enfoncent aussi avec une arme sans inspection
  ni lunette ; clavier ignoré pendant la saisie de texte (`GetFocusedTextBox`), pas de suivi du `gameProcessed` (piste non retenue,
  elle demandait un état par touche au lieu d'un sondage).
  Affichage (`HUDRules.keyDisplayVisible` appliquée à `HUDState`) : mode actif, HUD de jeu visible, menu en partie fermé ; la
  lunette ne le masque pas (les touches restent utiles). Mode actif : le réglage, ou `full` pour un débutant (#291,
  `HUDRules.keyDisplayMode`), le réglage sauvegardé restant intact.
  Vérifié en Studio avec `user_keyboard_input` (`keyDown` W/D/S/Espace/Ctrl/R passent en partie et enfoncent les touches) ; le clic de
  souris M1/M2 n'a pas été simulé. Coordonnées de clic des onglets du menu : y négatif (`AbsolutePosition` du bouton).
- `src/client/ui/RoundHUD.luau` (*timer, rang, classement de Tab, réapparition et nom de la map refaits à l'étape 5 de
  #772, section « HUD, classement, élimination, menu en partie » ; description d'origine ci-dessous, fin de round
  encore valable jusqu'à l'étape 6*) : timer et rang en haut au centre (chiffres os droits avec ombre, libellés ambrés, fondu
  sombre de bord (`cornerScrim` « Top »), timer en rouge d'impact sous 30 s) ; classement sous Tab : pas de panneau, voile sombre
  central qui s'efface vers les côtés, titre « CLASSEMENT » sur un filet ambre, colonnes KILLS / MORTS / K/M (les mots de la fiche de statistiques,
  #308), ligne du joueur
  sur une bande rouge d'impact **droite** (penchée, elle se lisait mal en face des colonnes).
  Menu en partie ouvert (#220, choix de l'utilisateur : la partie continue derrière) : le timer et son fondu (calque
  `TimerLayer`) passent dans un `ScreenGui` à part (`RoundTimerOverMenu`, DisplayOrder 4, au-dessus du voile 2 et de la
  page 3), selon `HUDRules.roundTimerOverMenu` ; le titre « MENU » / « RÉGLAGES » est dessous. Menu fermé, le calque
  revient dans `RoundHUD` en ZIndex 0, sous les voiles du classement et du résultat comme avant.
  Réapparition : la scène reste visible, désaturée (`ColorCorrectionEffect`), sans voile plein ; en bas au centre, sur
  un fondu de bord (`cornerScrim` « Bottom »), « ÉLIMINÉ » en rouge d'impact (le joueur a été touché), compte à rebours en gros
  chiffres os à ombre, libellé ambré « RÉAPPARITION ». Au-dessus du compte à rebours (#102) : « ÉLIMINÉ PAR », nom du
  tueur en os, arme en ambre suivie de l'icône du tir à la tête (18 px, voir kill feed) ; sans tueur, « ÉLIMINÉ » puis
  « CHUTE ». La caméra reste au lieu de la mort
  et pivote vers le tueur, marqué d'un losange et de « NOM · distance » en rouge d'impact (`DeathCamera`).
  Débutant (#291, conseils non coupés) : sous « RÉAPPARITION », une ligne de conseil en texte courant (Oswald regular,
  18 px, os), son thème en ambre (« SURF : », « BHOP : », « AIR STRAFE : »), plus large que le bloc (680 px) ; le
  bloc remonte d'autant et le fondu de bord s'agrandit (780x270 au lieu de 520x230). Rien de plus pour les autres.
- **Série de kills (#364)** : sous le timer et le rang (`RoundHUD.setStreak`, cadre `Streak` de `TimerAnchor`, même
  échelle du HUD), un crâne et le nombre de kills depuis la dernière mort, **sans mot** (choix de l'utilisateur : ni
  « SÉRIE » ni « TRIPLE KILL », la voix de l'annonceur dit déjà le palier). Crâne éclaté de trois quarts, vectorisé par
  l'utilisateur (`assets/ui/hud/crane_serie.svg`, source versionnée), 40 px, teint en os par `ImageColor3`, à ombre
  noire de 2 px ; chiffre Oswald gras 30 px à ombre de 3 px. Masqué sous le double kill (`KillStreakRules.view`,
  `MIN_SHOWN` 2, testée). **Selon la série** (testé) : os plein de 2 à 4 kills ; hachuré dès 5 ; nombre en rouge d'impact dès
  10. **Pas de sang** : les taches de sang derrière le crâne (dès 5, plus grandes à 10 et 15) ont été retirées le
  16/11/2026, contraires aux règles Roblox sur le gore (test `KillStreakRules.spec`). Ne pas en remettre, ni ailleurs
  dans l'interface. **Palier annoncé à la voix (2, 3, 4, 5, 10, 15), et lui seul** (en accord avec les sons, rien aux
  autres kills) : sans changer de taille, les éclats du hitmarker (`HitShards`) jaillissent en rouge d'impact autour du crâne
  (pointes à 21 px du centre, 12 px de long, tenus 0,6 s puis `Motion.Hit`), le crâne passe en rouge d'impact 1,2 s, le nombre aussi (en os s'il est déjà rouge), puis retour
  au repos.
  Images : `tools/ui/make_skull_icon.py` (crâne plein et hachuré depuis le SVG : les hachures de la référence, découpées
  dans le SVG, sont rebouchées par une fermeture en travers des bandes, puis le tracé en escalier est lissé ;
  `crane_serie.png` et `crane_serie_hachures.png`, Decals 80650103001496 et 77308507647947). Pistes rejetées : taches
  de sang (règles Roblox, voir plus haut) ; pulsation de taille (`UIScale` 1,45 → 1, l'utilisateur
  préférait ajouter des éléments) ; croix posée sur le crâne (elle cachait les orbites) ; cercle de visée et quatre
  branches de réticule qui s'y fermaient (retirés avec le crâne détaillé) ; crâne redessiné à la main en polygones
  PIL (trop loin de la référence : partir du SVG fourni). Hachures fines peu visibles à 40 px, gardées en l'état
  (choix de l'utilisateur). Images préchargées à l'init (`ContentProvider:PreloadAsync`) : chargée à sa première
  apparition, une image manquait au premier palier. Série comptée par `KillAnnouncer` (`onStreak`), remise à 0 à la
  mort et hors partie.
  Masqué sous le menu en partie (le titre « MENU » est juste dessous).
  Test sans tuer de bot : en contexte `Server`, `ReplicatedStorage.PlayerDied:FireAllClients({ victimId = -1,
  victimName = "Cible", victimIsBot = true, killerId = <UserId>, killerName = "x", killerIsBot = false, weapon = "AWP",
  headshot = false })` compte un kill du joueur (une ligne de kill feed en plus).
- **Hitmarker (#467, `src/client/ui/Hitmarker.luau`, dessin dans `HitShards.luau`)** : quatre éclats d'impact sur les
  diagonales (le réticule en croix de la lunette reste dégagé), pointe vers le centre, base cassée vers l'extérieur ;
  os à ombre noire de 1 px, comme le texte du HUD. À chaque touche confirmée, ils jaillissent de 4 px vers l'extérieur
  en s'estompant (`Motion.Hit`) ; tir à la tête en rouge d'impact ; kill : 1,35 fois plus grands, 7 px parcourus,
  tenus 0,2 s puis fondu de 0,35 s. Pointes à 5 px du centre, éclats de 15 px (repère 720 px) : rien au centre, pour
  la visée. Image `assets/ui/hud/eclat_hitmarker.png` (`tools/ui/make_hit_shard.py`, Decal 71617191362660), teinte
  par `ImageColor3`, préchargée à l'init. Même dessin autour du crâne de la série de kills. Remplace le X blanc à
  contour noir de #44, générique.
- **Effet de kill sur la victime (#727, `src/client/systems/game/KillEffect.luau`, règles dans `KillEffectRules`)** :
  vu du seul tueur, déclenché par `HIT_CONFIRM` (kill), dont le payload porte alors la victime et la position de sa
  mort ; rien n'est répliqué, le ragdoll vu de tous ne change pas. Dans la matière du crâne : une gerbe de 10 éclats
  néon en volume (`WedgePart`, 4 rouge d'impact, 6 os), en étoile dans le plan de l'écran, partie 1,2 stud devant le
  corps (derrière, il la cacherait de près), 0,45 s, restée au point de la mort. Le plan de l'étoile est celui de la
  caméra au moment du kill : un tueur qui surfe vite peut finir par la voir de biais, accepté (effet bref). Sa taille suit la distance
  (`burstScale`) pour garder ~12 % de la hauteur de l'écran (FOV 90°), de 0,15 (couteau) à 10 (300 studs) : à l'AWP à
  200 studs elle déborde nettement du hitmarker (une taille fixe y était invisible). Sang « non réaliste » seulement
  (classification) : ni flaque, ni tache, ni plaie. Réserve fixe de 3 gerbes remplie au démarrage en tâche de fond,
  reprise à tour de rôle (`pick`) : un kill ne crée aucune Instance (#608), 0,25 à 0,45 ms mesurés en Studio. Repères
  `kill : effet` et `effets de kill`.
  **Piste écartée pour l'instant (15/12) :** contour bref du corps (`Highlight` local rouge d'impact cerclé d'os, posé
  sur le ragdoll). Seul (V1), illisible à 200 studs (le corps y fait ~10 px sous le réticule) ; avec la gerbe (V3),
  jugé bien de près mais douteux de loin. Code complet (réserve de `Highlight`, `DeathRagdoll.corpseOf`, commutateur
  de variantes) au commit `12d8b023`, à reprendre si on y revient.
  **Piège de test :** un `Humanoid` mort ne revient pas à la vie en remettant `Health` à 1 (il retombe à 0) : pour
  enchaîner des kills sur la cible `DebugDummy`, relancer `DebugPlaytest` (cible neuve) ou tuer des bots figés.
- `src/client/ui/KillFeed.luau` (#102 ; *arme en silhouette, « BOT » atténué et icône de tête en os depuis l'étape 5 de
  #772*) : en haut à droite, sans fond, une ligne par mort (tueur et victime en os, arme
  en ambre plus petite), 4 lignes, 5 s chacune ; les lignes du joueur sont sur une bande rouge d'impact droite qui
  s'efface vers la gauche, comme sa ligne au classement. Affiché vivant ou mort (`HUDRules.killFeedVisible`), pas au
  menu ni au résultat. Le clip de la partie a son propre feed (#534), même rendu, sous la bande noire du haut : sans
  lui, un kill dont la victime est hors champ ne se voyait pas ; toutes ses lignes sont « à moi » (vue du tireur).
  **Tir à la tête (#365)** : une icône remplace le mot « TÊTE » après l'arme, dans le kill feed et sur l'écran de mort
  (pas au hitmarker, qui change seulement de couleur : une icône au centre gênerait la visée). Tête de profil tournée
  vers la gauche (vers le tueur), percée à la tempe, éclats projetés à l'arrière dans le sens de la ligne
  (`tools/ui/make_headshot_icon.py`, `assets/ui/hud/tete_headshot.png`, Decal 84172163666417, `UIKit.headshotIcon`),
  ambre comme l'arme (le rouge d'impact disparaîtrait sur la bande du joueur), à ombre noire, 20 px dans le feed.
  Le crâne est réservé à la série de kills. Une image ne passe pas dans un texte RichText : une ligne est une rangée
  de morceaux (`UIListLayout`), un texte à ombre par morceau, et la bande du joueur suit la largeur de la rangée.
  `HUDRules.killDetail` renvoie le libellé de l'arme et, à part, s'il faut l'icône (testé). Icône préchargée à l'init.
  Fin de round, vote de la map suivante (#295, #594, #721) : refaits à l'étape 6 de #772, voir la section « Fin de
  round, vote, meilleure action, tutoriel, entraînement, tactile ». Ordre et issue de la manche dans
  `src/shared/ScoreRules.luau`, communs au serveur. À l'arrivée dans une manche sur une map pas encore annoncée : nom
  de la map sous le timer, 2,5 s puis fondu (`RoundHUD.showMapTitle`, `HUDRules.mapTitle`, étape 5).
- `UIKit.cornerScrim` : fond de coin du HUD (`assets/ui/hud/scrim_coin.png`) dans les quatre orientations, par rotation ;
  `Top` / `Bottom` : fond centré sur un bord (`scrim_bord.png`, `make_corner_scrim.py --edge`), `size` = largeur totale.
  Rien n'est penché dans le HUD depuis #308 (le compteur de vitesse l'était, de -6°).
- Titrage en images usées (police Anton, `tools/ui/make_menu_type.py`) : abandonné en #117 au profit du texte Oswald à
  ombre partout ; script et images supprimés (dans l'historique git avant #117).

Pour une image d'interface (fond de coin…) : la publier, puis récupérer l'id de l'image :

```bash
bash tools/publish_asset.sh <image>.png Decal "SurfFFA_<nom>"
```

Puis, en playtest, contexte `Server` (`execute_luau`), lire l'id de l'image à mettre dans le code :

```lua
local model = game:GetService("InsertService"):LoadAsset(<id du Decal>)
return model:FindFirstChildWhichIsA("Decal", true).Texture
```

## Démos rejouées (écran Apprendre, #285)

**Où :** écran Apprendre (`LearnScreen`), onglet APPRENDRE du menu principal, juste avant JOUER (on apprend le geste,
puis on joue ; JOUER n'est plus pile au centre avec six onglets). Rien au premier lancement. Le lecteur 640x360 (16:9)
seul, sa légende en une ligne dessous depuis #772 étape 4 (avant, sur l'image) : l'ancien texte de SURFER (`surfLines`) expliquait le surf,
pas le bhop montré, il a été retiré (2026-11-14). Pas d'onglets : le contenu commence à leur hauteur. Page du menu comme Feedback, pas un état de jeu comme Infos ; le lecteur est libéré à RETOUR, à un autre onglet
et au départ en partie (`SPAWNING`, `IN_ROUND`).
- Déplacé d'Infos (onglet SURFER retiré, Infos s'ouvre sur COMMANDES) : Infos sert de référence, pas de tuto.
- L'écran de mort renvoie à la démo : les conseils BHOP et AIR STRAFE finissent par « Démo : APPRENDRE. »
  (`InfosRules.DEMO_POINTER`), en texte (souris verrouillée pendant la mort ; une mini-démo sur l'écran de mort coûterait
  la copie de la map à chaque mort). Mode entraînement (rejouer soi-même le geste) : voir plus bas, #345.

**Une seule démo : BHOP** (le geste montre aussi l'air strafe). Prise jouée par l'utilisateur avec l'auto-bhop (Espace tenu), Q/D en tournant la
souris du même côté, vitesse de 25 à 126 en 15 s. Surf et enchaînement abandonnés le 2026-11-14 : Dizzy n'a pas de
rampe assez longue pour une démo lisible (une rampe se traverse en 2 s environ). Ils pourront revenir avec une autre map :
le code reste générique (`InfosRules.demoClips` renvoie une liste ; à partir de deux démos, un sélecteur en choix de
texte apparaît, la démo choisie en os vif soulignée d'ambre, gardée d'une ouverture à l'autre : les onglets d'Infos sont
déjà en boîte ambrée juste au-dessus, deux boîtes pleines empilées disaient deux fois « là où je suis »). Piste écartée :
un bhop joué par entrées simulées (MCP) ; la prise humaine était déjà propre (98 % des virages dans le sens de la touche).

**Pas de vidéo :** un clip est une trajectoire enregistrée dans Studio puis rejouée dans le moteur.
- Données : `src/client/ui/DemoClips/<Nom>.luau` (aujourd'hui `Bhop`), un module qui renvoie le texte du
  clip. Format `DemoClipRules` : en-tête `CLIP 1 <hz> <map>`, puis une ligne d'entiers par échantillon (30 Hz) : écarts
  avec l'échantillon précédent de x, y, z de la racine, hauteur des yeux, lacet et tangage de la caméra (centièmes de
  stud ou de degré, écarts pris entre valeurs arrondies : pas de dérive), masque des touches (avant, gauche, arrière,
  droite, saut, accroupi), vitesse horizontale x 10. Environ 25 octets par échantillon, 9 Ko pour 12 s. Un module absent
  ou illisible affiche « CLIP À ENREGISTRER ».
- Souris : lue dans la rotation du lacet (degrés par seconde, lissée sur ± 2 échantillons), pas dans le delta brut de
  la souris : l'indicateur ne dépend pas de la sensibilité de celui qui a enregistré. Plein à 400°/s
  (`DemoClipRules.TURN_FULL`), rouge d'impact au-delà de 75 %.
- Lecteur (`DemoPlayer.luau`) : `ViewportFrame` contenant une copie des pièces visibles de la map (`Workspace.Maps.<map
  du clip>`) à moins de 450 studs des trajectoires de tous les clips, copiée sur plusieurs images à la première lecture
  (Dizzy : 16 365 pièces en 0,43 s dans Studio, quasiment toute la map), gardée tant que l'onglet est ouvert. Caméra du
  viewport au FOV du jeu (`CameraConfig.DEFAULT_FOV`), même composition lacet puis tangage que `FPSCamera`. Position et
  angles interpolés par Catmull-Rom entre échantillons (pas de saccade à 60 i/s), touches sans interpolation. Boucle avec
  fondu au noir de 0,35 s de part et d'autre du raccord, trait d'avancement os au bas du cadre (ambré avant #772 étape 6). Le personnage, la
  caméra et la map du joueur ne sont pas touchés.
- Par-dessus : légende (nom du geste, en os depuis #772 étape 6, geste en une ligne, `InfosRules.demoClips`, touches selon le clavier du
  joueur ; dans Apprendre, option `bare` depuis #772 étape 4 : la page l'écrit sous l'image), vitesse au style du compteur (`HUDRules.speedTier` / `speedFill`), touches en keycaps du HUD
  (`KeyDisplay.buildKeyboard`, mode simple : directions et saut, à 80 %), souris (icône et demi-barre du côté où elle tourne).
- Libération : `LearnScreen` détruit le lecteur (cadre, copie de la map, boucle de rendu) dès qu'on quitte l'écran
  (RETOUR, autre onglet, JOUER). La copie est détruite par lots de 2 000 pièces sur plusieurs images
  (`freeInBatches`, aussi pour une copie interrompue) : d'un coup, l'image de la fermeture montait à 131 ms (bilan F3).
  Mesuré après (image la plus longue sur 4 s autour de RETOUR, `Heartbeat`) : 37,5 ms, contre 18,7 ms sans rien
  toucher. Vérifié : 0 `ViewportFrame` et environ 17 500 Instances de moins après RETOUR.
- Éclairage du viewport (pas d'ombres portées ni de ciel dans un `ViewportFrame`) : `Ambient` (190, 178, 190),
  `LightColor` (255, 214, 170), `LightDirection` opposée au soleil de `Lighting`, ciel en dégradé sous le viewport. Avec
  l'éclairage par défaut (150, 146, 140), la scène était presque noire.
- Coût mesuré (Studio, qualité auto 1/10, menu principal, overlay F3, bilans de 10 s, repère `démo apprendre`) : lecteur
  ouvert CPU 3,9 à 4,6 ms, GPU 7,2 à 8,6 ms, boucle du lecteur 0,04 à 0,05 ms par image ; fermé CPU 3,7 ms, GPU 3,1 ms.
  Soit environ 4 à 5 ms de GPU tant que la démo est affichée, rien après. Copie du décor : 17 443 pièces en 0,30 s.
  Image la plus longue : 51 ms à l'ouverture ; fermeture : voir « Libération ».

**Refaire un clip :**
1. Studio réservé, playtest lancé, partie lancée (`DebugPlaytest`), bots retirés (`workspace:SetAttribute("DebugBots", 0)`).
2. Armer l'enregistreur (contexte `Server` ou `Client`) : `game.Players:GetPlayers()[1]:SetAttribute("DebugClipRecorder",
   "surf")` (`surf`, `bhop`, `strafe` ou `chain`). Un bandeau « CLIP surf PRÊT · F7 ENREGISTRER · F6 CLIP SUIVANT »
   s'affiche en haut, et dessous la liste des clips déjà pris (« PRIS : surf 14 s · bhop — … »). **F6** passe au clip
   suivant (surf, bhop, strafe, chain) : pas besoin de la barre de commande pour changer de clip.
3. Se placer, appuyer sur **F7**, jouer le geste (10 à 20 s ; arrêt d'office à 30 s), **F7** pour arrêter. La console
   écrit `[ClipRecorder] STOP surf : … s, … échantillons`. Recommencer autant que voulu : la dernière prise remplace la
   précédente. L'enregistreur ne fait que lire (racine, caméra, `KeyBindings`, `MovementController.getVelocity`).
4. Extraire (contexte `Client`, sans écrire de `Source`) : `return game.Players.LocalPlayer.DebugClips.surf.Value`, et
   enregistrer le texte rendu tel quel dans un fichier hors du dépôt (ex. `%TEMP%\surf.txt`). À la main : barre de
   commande de Studio en contexte client, `print(...)`, puis copier la sortie.
   **Piège (#285) :** `Player.DebugClips` disparaît à l'arrêt du playtest (6 prises perdues ainsi). Chaque prise est donc
   aussi recopiée dans la sortie de Studio, qui survit à l'arrêt : lignes `[ClipData <clip> <prise> <i>/<n>] …` (morceaux
   de 2 000 caractères, sans blanc). Si le playtest est arrêté, copier la sortie (ou `get_console_output`, qui rogne le
   début d'une longue sortie : extraire au plus tôt) dans un fichier : `write_clip` reconnaît ces lignes et recolle la
   dernière prise complète du clip demandé.
5. `lune run tools/clips/write_clip.luau %TEMP%\bhop.txt Bhop [début_s] [fin_s]` : valide le clip, garde au besoin la
   partie entre début et fin, et réécrit `src/client/ui/DemoClips/Bhop.luau` (CRLF, comme StyLua).
6. Arrêter le playtest (Rojo ne synchronise qu'en mode Edit), relancer, ouvrir APPRENDRE et vérifier la démo.

## Mode entraînement (#345)

Le joueur rejoue lui-même le geste de la démo, la démo sous les yeux.
- **Entrée :** action S'ENTRAÎNER de l'écran Apprendre, après RETOUR. Elle téléporte vers un serveur d'entraînement
  réservé pour ce seul joueur (#388 : un serveur neuf à chaque demande ; un serveur réservé vide s'éteint seul, et Roblox
  ne limite pas le nombre de serveurs). À l'arrivée, le joueur est mis en jeu tout de suite, comme JOUER.
- **Sur ce serveur :** map Dizzy, jeu libre (pas de point de départ ni de relance), ni bots ni stats (une chute ne
  compte pas), manche sans fin qui garde la réapparition. Le joueur a ses armes équipées et leurs skins (#388), pour les
  regarder ou bhoper avec : seul sur le serveur, il n'a personne à toucher.
- **Piste écartée (#388) :** un serveur partagé entre tous les joueurs (code d'accès commun en MemoryStore, #345) obligeait
  à retirer les armes pour qu'ils ne s'attaquent pas. Jouer ou s'entraîner entre amis passera par des parties privées. Pas de timer, de rang, de classement (Tab)
  ni de fil des kills.
- **Démo :** la même que l'écran Apprendre (`DemoPlayer`, option `compact` : nom du geste sans sa phrase), à 60 %
  (384 x 216 à 720 de haut), en haut à droite à la place du fil des kills ; le compteur de vitesse (bas à gauche) et les
  touches (bas au centre) du joueur restent dégagés. Elle tourne tant que le joueur est en partie, mort compris (la copie
  de la map n'est pas refaite à chaque réapparition), sous le menu en partie, et est libérée au retour au menu.
- **Masquable** (un joueur qui sait déjà bhoper n'en a pas besoin) : choix MASQUER LA DÉMO / AFFICHER LA DÉMO du menu en
  partie, entre RÉGLAGES et QUITTER L'ENTRAÎNEMENT (le menu reste ouvert après le clic), et ligne « Démo d'entraînement »
  de Réglages > GÉNÉRAL. Réglage sauvegardé `trainingDemo` (affichée par défaut) : chaque arrivée sur l'entraînement
  est une nouvelle session (téléportation), un choix gardé pour la session seulement serait perdu. Masquée, la démo est
  libérée (copie de la map comprise) ; réaffichée, la copie est refaite. Elle attend l'arrivée des réglages sauvegardés
  avant de s'afficher, sinon le défaut la montrait un instant à un joueur qui l'a masquée. Sous la démo, aligné sur son
  bord droit : touche en boîte et « Masquer la démo » (#772 étape 6, section de l'étape), masqué avec elle.
- **Aucun jugement du geste** (choix de l'utilisateur) : le joueur compare lui-même ses touches, sa souris et sa vitesse
  à celles de la démo. Pistes écartées : score d'essai (part des virages dans le bon sens, gain de vitesse), touches
  vertes ou rouges en direct, fantôme dans le monde, relance au point de départ par une touche, touche dédiée pour
  masquer la démo (le menu P suffit).
- **Sortie :** QUITTER L'ENTRAÎNEMENT remplace MENU PRINCIPAL dans le menu en partie (et S'ENTRAÎNER sur Apprendre) :
  retour au menu, puis téléportation vers un serveur public. Échec : message sous les onglets, le joueur reste au menu du
  serveur d'entraînement (JOUER y rejoue l'entraînement).
- **Studio :** pas de téléportation (message « TÉLÉPORTATION IMPOSSIBLE DANS STUDIO »). Pour voir un serveur
  d'entraînement, poser en mode Edit `workspace:SetAttribute("DebugTraining", true)` avant le playtest (lu au démarrage
  du serveur), et le retirer après. La téléportation ne se vérifie que dans le jeu publié.
- Coût mesuré (Studio, 2026-11-15) : copie du décor à l'apparition, 17 443 pièces en 2,46 s (contre 0,30 s depuis le
  menu : elle part en même temps que le chargement du personnage, sur plusieurs images). Coût par image non mesuré à
  part ; celui du lecteur d'Apprendre (4 à 5 ms de GPU) en donne l'ordre.

## Jouer (#772, étape 3)

Page d'arrivée du menu, au lancement et au retour d'une partie (`LobbyScreenRules.arrivalPage` ; serveur
d'entraînement : Inventaire, JOUER y lance directement). Code : `src/client/ui/LobbyScreen.luau`, règles pures
`LobbyScreenRules` (testées), barre du haut `MainMenu`, personnage `MenuScene` (mode `backdrop`). Images de référence :
`docs/ui/refonte/ecrans/Lobby.png` (hôte à deux), `Lobby-Solo.png`, `Lobby-Attente.png` (invité, onglet Hors ligne) ;
cotes et dégradés : `sources/Lobby.dc.html`. Comportement du groupe : `docs/architecture.md` « Lobby entre amis ».

- **Barre du haut** (SPEC section 6, `MainMenu`) : onglets `UIKit.tabs` à x = 268 du bloc (jamais sur les boutons
  Roblox, `UIKitRules.topBarPosition`), BodySemi TextSoft, JOUER en Display 26 sans boîte, trait os de 3 px qui glisse
  sous l'onglet ouvert (`Motion.Nav`). Shop masqué (`SHOP_ENABLED`), pastille de l'Inventaire masquée (#730). Solde
  dollars puis gemmes à droite, marge 40 (icônes `WalletRules`). Barre fixe quand la page défile (téléphone).
- **Changement de page** (toutes les pages du menu) : barre et décor immobiles, le contenu entre en fondu avec 12 px
  de montée (`Motion.Enter`) pendant que l'ancien sort (`Motion.Exit`, `UIKit.fadeOut`). Plus de RETOUR dans Jouer.
- **Décor** : un seul pour tout le menu (`MenuDecor`, construit par `MainMenu`), teinte de la rareté du **sniper
  équipé** sur Jouer (`InventoryScreenRules.tint`). Sur Jouer, le personnage passe devant le décor : l'image passe dans
  la scène 3D, sur une plaque face à la caméra (`MenuScene`, `SurfaceGui` sans lumière, même teinte par
  `MenuDecor.onTint`), et l'image d'interface s'efface. **La copie de la map n'est plus dans le workspace** sur Jouer
  et l'Inventaire (mode `backdrop`) : mesuré à l'overlay F3 (1280 x 720, qualité 10, Studio) : Inventaire 19 + 16 draw
  calls (ombres), 32 k triangles, 20 FPS avant, contre 9 + 12, 24 k, 60 FPS après ; Jouer (ancien lobby) 21 + 16, 36 k,
  35 à 45 FPS avant, contre 9 + 12, 24 k, 60 FPS. Les FPS de Studio sont bruités, les draw calls non. Depuis l'étape
  7, plus aucune page ne garde la copie de la map (le Shop était la dernière).
- **Dégradés propres à Jouer** (`Veil`) : haut 0,45 → 0 à 90 px, gauche 0,5 → 0 à 420 px, bas devant le personnage 0 à
  250, 0,8 à 400, 0,94 à 480 et au-delà. Chacun est **un seul cadre** qui part du bord de l'écran
  (`LobbyScreenRules.shadePoints`) : un prolongement posé bord à bord laissait un filet clair du décor à la jointure,
  un recouvrement d'un px un filet sombre ; celui du bas descend de 4 px sous l'écran (sinon sa dernière ligne de
  pixels laissait voir la rampe).
- **Personnage** : rendu 3D du jeu (éclairage du jeu, lumière de portrait), caméra fixe, cadré dans le bloc comme
  `Lobby.png` (`MenuSceneRules.LOBBY_FRAME` : haut de la tête à x = 848, y = 90, tête de 80 px ; FOV ouvert au-delà du
  bloc, `blockFov`). **Groupe en 3D (décision de l'utilisateur, 16/12)** : les membres présents dans le lobby, au plus
  3 en plus de toi, derrière toi, chacun 60 px à gauche, 29 px plus bas et 0,92 fois plus petit que le précédent
  (`lobbySlot`), avec leur sniper équipé, lu dans leurs attributs répliqués `OwnedItems` / `EquippedItems`
  (`MenuScene.sniperOf`, aucune donnée serveur ajoutée).
- **Colonne « Ton groupe »** (x = 40, y = 84, 248 px) : lignes de 72 px, photo de profil (`rbxthumb` AvatarHeadShot
  48 px, fond Night tant qu'elle charge), nom BodyBold 18 coupé par « … », état (`memberLabel` : « Toi, hôte »,
  « Toi », « Hôte », « Dans le lobby », « En partie », « Au menu »). Ta ligne en os plein, texte Ground ; hôte premier.
  « Invite un ami ci-dessous » (Veil à 0,35), puis « Quitter le groupe » en lien texte à plusieurs.
- **« Tes stats »** (`StatsCard`, x = 1060, y = 84, 180 px) : lignes de 34 px, libellé Titillium 16 TextSoft, chiffre
  Display 22 os.
- **Titre et phrase** (x = 328, y = 318) : tableau de la SPEC section 7, six états (`LobbyScreenRules.heading`), titre
  en capitales Display 68 (`LobbyScreenRules.upper` : accents et œ compris), nom de l'hôte coupé par « … » jusqu'à
  tenir (`fitName`). LANCER, bouton principal 220 x 56 calé sur le bas de la phrase, seul bouton ambre ; indisponible
  pour l'invité dont l'hôte est dans le lobby.
- **Amis** (y = 434) : « Amis » puis onglets « En ligne N » / « Hors ligne N » (trait os sous l'onglet ouvert). Statuts
  (décision du 16/12) : « Sur ce serveur » (Inviter), « En partie » (Rejoindre), « En ligne » (Inviter), « Hors ligne »
  (carte à 0,6 d'opacité, sans bouton) ; un ami déjà dans ton groupe n'apparaît pas. Cartes 5 par rangée (172,8 x 104,
  12 px d'écart), une rangée visible, défilement vertical au-delà. « Chargement des amis… », « Aucun ami à afficher »,
  « Liste d'amis indisponible ». Une invitation envoyée devient « Invitation envoyée ».
- **Messages ponctuels** (SPEC section 5) : action impossible (Studio, invitation refusée, serveur plein) = bouton en
  état indisponible, et au clic son motif remplace la phrase sous le titre pendant 4 s ; les messages du menu
  (`MainMenu.showNotice` : REJOINDRE impossible, ami absent à l'arrivée…) font de même sur Jouer. Plus de ligne de
  raisons sous la liste.
- **Bas de page vide** : missions du jour absentes (#731, décision du 16/12 : mise en page gardée, rien de simulé).
  Récompense du jour (`DailyRewardBlock`) inchangée, masquée tant que le shop l'est.
- **Déploiement et chargement** (`Transition`, `LoadingScreen`, cotes partagées `LoadingRules.LAYOUT`) : mêmes volets et
  durées, fond os, libellé Ground en Display 64 x 1,49, piste de 200 x 3 (Ground à 0,8) et segment de 56 px qui va et
  vient, bloc de 1280 x 720 mis à l'échelle comme les menus. `SunWhite` retiré.
- **Écarts connus** (captures `worktrees/.briefs/772-etape3/`) : titres en Display (« PRÊT EN SOLO »,
  « DÉPLOIEMENT ») 4 à 5 % moins larges que la maquette avec le facteur 1,42, d'où le passage à 1,49 ; avatars en photo au lieu des
  initiales colorées (voulu) ; onglets décalés vers la gauche faute de Shop et de pastille (voulu).
- Studio : `DebugFriends` (cf. `docs/architecture.md`) pour voir la liste remplie ; groupe à 2 avec l'onglet Test,
  « Clients and Servers », 2 joueurs (`DebugFriends` sur chacun, Rejoindre l'autre). Le MCP Studio ne lance pas de test
  à plusieurs : le groupe en 3D et les états « à deux » se vérifient à la main.

## Réglages, Infos, Apprendre, Feedback (#772, étape 4)

Pages à lire du menu. Images : `docs/ui/refonte/ecrans/Reglages.png`, `Reg-*.png`, `Jeu-Reglages.png`, `Infos*.png`,
`Apprendre.png`, `Feedback*.png` ; cotes : `sources/Reglages.dc.html`, `Infos.dc.html`, `Apprendre.dc.html`,
`Feedback.dc.html`. Captures et superpositions : `worktrees/.briefs/772-etape4/`.

- **Gabarit commun** (`src/client/ui/ReadingPage.luau`) : un ScreenGui par page sous la barre du haut, bloc de 1280 x
  720 (`UIKit.menuBlock`, même échelle et même défilement sur téléphone que l'Inventaire). Décor de `MainMenu` teinté
  par la rareté du **sniper équipé**, voile uniforme `Veil` à 0,62 (`MenuDecor.setVeil("reading")`), plus de copie de la
  map (mode `backdrop`). Colonne de gauche des catégories (`ReadingPage.column` : `UIKit.choice` de 48 px, 6 px d'écart,
  x = 40, y = 84, 248 px), titre en Display capitales 56 px CSS (x = 328, y = 84, ligne de 64 ; la catégorie en
  capitales, accents compris), boutons de bas de page à y = 632 (12 px d'écart). Pages simples (Apprendre, Feedback) :
  bloc à x = 320. Entrée en fondu avec 12 px de montée, sortie en fondu. **Plus de RETOUR ni d'ANNULER** : la barre du
  haut suffit.
- **Piège des cotes CSS :** une ligne de la maquette (`height: 54px; border-bottom: 1px`) mesure 55 px, filet compris
  (bordure hors de la hauteur) ; idem Infos (60 + 1). À 54 px, la 8e ligne de Viseur remontait de 8 px. Pas de 55
  (`SettingsRules.ROW_HEIGHT`) et 61.
- **Piège des filets à l'échelle < 1 :** un filet de 1 px vaut 0,8 px sur iPad et disparaissait une ligne sur deux ; et
  un `Offset` d'UDim2 est entier (1,25 retombe à 1). `ReadingPage.divider` arrondit `1 / échelle` au-dessus.
- **Réglages** (`SettingsMenu`, règles pures `SettingsRules`) : les 8 catégories d'avant, dans le même ordre, en casse de
  phrase. Lignes de 54 px + filet sur 912 px (732 dans Viseur), nom en BodySemi 18. Réglages à choix en **segments
  côte à côte** (`UIKit.optionPicker`, 40 px, 112 px au moins, 2 px d'écart), curseurs `UIKit.slider` (piste de 420 px,
  300 dans Viseur, valeur Display 22 à droite, **encore saisissable au clavier** comme avant : option `parse`), touches
  `UIKit.keyBox` (48 x 40, BodyBold 20 ; « Appuie… » en ambre ; un refus affiche son motif 1,5 s dans la boîte puis
  « Appuie… » revient, la saisie reste ouverte). Molette sur **une seule ligne** « Arme suivante à la molette » : Vers le
  bas (`previous`), Vers le haut (`next`), Aucune (`off`), même réglage `wheel`. Une ligne par arme équipée
  (« Arme 1 · AWP », nom de l'outil sans capitales forcées) puis « Masquer le HUD » ; la liste défile si elle dépasse.
  Couleur du viseur : six pastilles 44 x 32, la choisie entourée (Veil 3 px puis os 3 px). Aperçu à x = 1098 : « Aperçu »
  puis une case claire et une case sombre de 142 px (l'image `Reg-Viseur.png` en montre deux), viseur à sa taille
  réelle. Valeurs sans « % » (maquette). RÉTABLIR : catégorie ouverte seulement, jamais la langue ni la visée
  simplifiée. **RETOUR selon le mode** (`SettingsRules.showsBack`) : absent au menu (`page`), à gauche de RÉTABLIR en
  partie (`modal`, menu en partie), sous un voile `Veil` à 0,82 (`InGameMenu`), chrono visible au-dessus. Les lignes
  suivent aussi un réglage changé ailleurs (démo d'entraînement depuis le menu en partie).
- **Infos** (`InfosScreen`, `InfosRules.commandGrid`) : Commandes, Crédits, À propos. Deux colonnes de six cases, sans
  défilement, dans l'ordre de la maquette (`InfosRules.GRID_ORDER`) ; touches en casse de phrase (« Espace », « Ctrl »,
  « Maj », « Clic gauche ») toujours lues dans KeyBindings et les réglages ; « 1 – 2 » s'arrête à la dernière arme
  équipée. Molette coupée ou HUD sans touche : la case reste vide, la grille ne se décale pas. « Classement » seul tant
  que les missions (#731) n'existent pas. Phrase de pied dont « Réglages » (souligné) ouvre les Réglages
  (`MainMenu.select`). À propos : l'adresse du Discord dans un bloc voilé, en `TextBox` lecture seule, sélectionnable
  pour la copier.
- **Apprendre** (`LearnScreen`) : lecteur 640 x 360 inchangé (`DemoPlayer`, option `bare` : ni nom ni phrase sur
  l'image), puis dessous le nom du geste en Display 68 et sa phrase (« Garde Espace (auto-bhop)… »), S'ENTRAÎNER (seul
  bouton ambre, s'élargit pour « QUITTER L'ENTRAÎNEMENT ») et REJOUER LE TUTORIEL (280 px). Une seule démo, pas de
  sélecteur.
- **Feedback** (`FeedbackScreen`, `FeedbackRules`) : champ de 640 x 260, ENVOYER indisponible tant que le message n'a
  pas 10 caractères **sans les espaces de début et de fin** (une lettre accentuée compte pour un), « Encore {n}
  caractères » à gauche et « n / 500 » à droite sous le champ. Après l'envoi : « Merci, ton message est envoyé. » à la
  place de la phrase sous le titre pendant 4 s, champ vidé, on reste sur la page (texte de la refonte à la place de
  celui du serveur). Un refus du serveur (délai, 5 par semaine) s'affiche au même endroit 4 s. Limites du serveur
  inchangées (`FeedbackService`).
- **Écarts connus** : intérieur du lecteur d'Apprendre resté tel quel à cette étape (passé en os à l'étape 6) ; en partie, compteur de vitesse, fil des kills et chrono à
  l'ancien style (étape 5) ; barre du haut sans Shop ni pastille (voulu).
- **Mesures F3** (Studio, qualité 10) : Réglages au menu 22 + 16 draw calls, 37 k triangles, GPU 10,6 ms avant
  (1530 x 548) contre 9 + 12, 24 k, GPU 6,2 ms après (1280 x 720) ; en partie, Réglages ouverts : 60 FPS dans les
  deux cas, CPU 5,4 contre 4,9 à 6,0 ms, GPU 10,2 contre 7,1 à 7,4 ms.

## HUD, classement, élimination, menu en partie (#772, étape 5)

Images : `docs/ui/refonte/ecrans/Jeu-Hud.png`, `Jeu-Vitesse`, `Jeu-Lunette`, `Jeu-Titre`, `Jeu-Chat`, `Jeu-Classement`,
`Jeu-Elimine`, `Jeu-Chute`, `Jeu-Menu` ; cotes : `sources/<même nom>.dc.html`. Captures, superpositions à 50 % et
zooms : `worktrees/.briefs/772-etape5/`.

- **Règle des tailles de texte.** HUD de bord (chrono, rang, vitesse, fil des kills, barre d'armes, chat) : tailles du
  code, `scaledRoot` et échelle du HUD inchangés (SPEC section 6, « mêmes place et taille »). Mesuré dans Studio à
  1280 x 720, HUD à 100 % : ces textes sortent à **0,70 de la maquette** (chiffres du chrono 28 px contre 40, vitesse
  44 contre 60) ; les places concordent. **Décision de l'utilisateur (17/12) : garder ces tailles** (le HUD de bord
  ne passe pas à `UITheme.css`).
  Écrans plein cadre et écrans refaits : **règle des menus** (`UITheme.css`, px CSS x 1,49) : classement de Tab, menu
  en partie, écran de mort (mesuré à 0,65 de la maquette avec les px CSS pris pour des TextSize, corrigé) et nom de la
  map (88 px CSS = 131 voulu : `TextSize` 100 et une `UIScale` sur son cadre).
- **Chrono et rang** (`RoundHUD`) : bloc de 300 x 60 à y = 10, chrono de 120 px aligné à droite, filet os de 2 x 38 à
  0,55, rang de 120 px ; plus de « FREE FOR ALL » ni de « RANG ». Rang en ordinal (`HUDRules.ordinal`, testé :
  « 1er », « 2e » ; « 1st », « 2nd », « 3rd », « 11th »…) : chiffre Oswald 34, suffixe 20, « / 8 » Titillium 18
  `TextSoft`, en texte riche (`UIKit.richFont`, balise écrite en morceaux pour LocaleScan). Série de kills à y = 78.
- **Fil des kills** (`KillFeed`) : silhouette os de l'arme à la place de son nom, 58 px sniper, 44 px couteau
  (`HUDRules.feedSilhouetteWidth`, selon `InventoryRules.slotOfTool`), sans ombre ; rendu construit une fois par arme
  et taille puis cloné par ligne (`KillFeed.silhouette`, aussi pour l'écran de mort). Noms en Titillium gras 18,
  « BOT » en `TextSoft` demi-gras, icône de tête en os (`UIKit.headshotIcon`, paramètre `color`), « Chute » en os
  après la victime. Bande rouge des lignes du joueur gardée. Coût mesuré (F3, fil plein, une mort toutes les 1,2 s) :
  `kill : feed` 0,03 à 0,05 ms/frame contre 0,05 à 0,06 avant.
- **Barre d'armes** (`WeaponBar`) : ligne de 60 px (4 d'écart), de droite à gauche numéro en boîte de 28 x 28 au moins
  (élargie pour « F10 » ; en main os à texte Ground, au repos `Veil` à 0,30 à texte os), silhouette (170 px en main,
  99 au repos), nom de l'arme en main seulement (BodyBold 18, `HUDRules.weaponName` : « AWP », « M9 Bayonet ») ;
  arme au repos à 0,6 d'opacité ; plus de trait ni de numéro rouges. Masquage après 2,5 s inchangé.
- **Compteur de vitesse** : palier en os (Titillium gras 18), « u/s » en `TextSoft`, remplissage os ; rouge au palier
  MACH inchangé. Rien d'autre.
- **Classement de Tab** : écran à part `Leaderboard` (DisplayOrder 1), voile `Veil` à 0,22 (mesuré sur
  `Jeu-Menu.png` et `Jeu-Classement.png` : 78 % d'opacité), bloc de menu (`UIKit.menuBlock`) : titre « CLASSEMENT » à
  x = 328, y = 96, en-têtes « Rang / Joueur / Kills / Morts / K/M » (BodySemi 16, `TextSoft`, 32 px), lignes de 52 + 2
  px sur 912 (`Veil` à 0,4 ; ta ligne en os plein, texte Ground ; plus de bande rouge ni de rang 1 ambré). Plus de 9
  lignes : la liste défile et ta ligne est amenée dans la vue (`HUDRules.scoreboardFirstRow`, testé). Colonne de gauche
  vide (missions #731). **Tab tenu** : `HUDState.scoreboard` ; viseur, affichage des touches (`crosshairVisible`,
  `keyDisplayVisible`), vitesse, barre d'armes et fil (`HUDRules.edgeHidden`) masqués, chrono et rang passés
  au-dessus du voile (`roundTimerOverMenu`), chat gardé. Les mêmes lignes (`scoreRow`, hauteur en paramètre : 52 sous
  Tab, 32 en fin de round) servent à l'écran de fin, refait à l'étape 6.
- **Réapparition** : fondu de bord de 800 x 330 à 0,9 ; « Éliminé par » (`HitRedSoft`, Titillium gras), nom du tueur
  en capitales (`LobbyScreenRules.upper`), « BOT » plus petit en `TextSoft` devant un bot (décision de l'utilisateur
  du 17/12), silhouette de 96 px, nom de l'arme et icône de tête, décompte Display 72 (pulsation gardée). Chute :
  « Éliminé » et « CHUTE », sans détail. Conseil d'un débutant **à la place** de « Réapparition » : thème en gras os
  (« Bhop : »), mêmes phrases qu'avant (décision du 17/12), « Démo : Apprendre. », touches en casse de phrase
  (« Espace ») ; une phrase sur deux lignes fait remonter le bloc. `DeathCamera` inchangé.
- **Nom de la map** : « Map » en os (BodyBold 18) à y = 160, nom à 88 px CSS dessous, plus de trait ambre, fondu de
  bord `Top` de 800 x 190 à 0,6 derrière (la maquette dessine une ellipse, sans composant équivalent), 2,5 s.
- **Menu en partie** (`InGameMenu`) : écran à part en bloc de menu, « La partie continue » (BodySemi 18) puis une
  colonne à x = 480, y = 236 : REPRENDRE (bouton principal ambre), RÉGLAGES, MASQUER / AFFICHER LA DÉMO en
  entraînement (décision du 17/12), MENU PRINCIPAL, boutons de 320 x 56 (élargis pour un libellé plus long), 12 px
  d'écart ; voile `Veil` à 0,22 (0,82 sous les Réglages). Superposition à 50 % : identique à `Jeu-Menu.png`.
- **Prison** (`PrisonHUD`) : remplissage de la barre en os tant que la prison est fermée, ambre à l'ouverture.
- **Lunette** : inchangée.
- **Pièges.** Un texte riche coupé par `TextTruncate` (nom de 20 caractères trop large) effaçait tout le nom après
  « BOT » : « BOT » et le nom sont deux textes, le nom seul est coupé (`UISizeConstraint`). Une `UIScale` sur un cadre
  ancré en haut à gauche le décale en grandissant : cadre du décompte ancré au centre. Studio, simulateur d'appareil :
  un appareil créé en `Phone` perd 20 px de haut (barre d'état) et active le tactile ; créer les formats de bureau en
  `DeviceForm.Desktop`, avant de lancer le playtest. Réglages du compte de test changés pour une capture
  (`SAVE_SETTINGS`) : `SettingsStore` n'écrit que 10 s après (`SAVE_DELAY`), attendre avant d'arrêter le playtest.
- **Écarts connus** : textes du HUD de bord à 0,70 de la maquette (voulu, voir la règle) ; silhouettes plus fines que celles
  dessinées sur la maquette (vrais modèles) et sans ombre portée ; sur téléphone (échelle 0,6), la dernière ligne du
  classement touche le bas de l'écran ; MACH et défilement au-delà de 9 lignes non vérifiés en jeu.

## Fin de round, vote, meilleure action, tutoriel, entraînement, tactile (#772, étape 6)

Images : `docs/ui/refonte/ecrans/Fin.png`, `Fin-Choisie`, `Fin-Egalite`, `Fin-Victoire`, `Jeu-Action`, `Jeu-Tutoriel`,
`Jeu-Entrainement`, `Jeu-Tactile` ; cotes : `sources/Fin.dc.html` (les quatre `Fin*` sont un seul composant), `Jeu-*.dc.html`.
Captures, superpositions à 50 % avec grille : `worktrees/.briefs/772-etape6/`.

- **Règle des tailles** : écran de fin et légendes de la meilleure action (écrans plein cadre), tutoriel (bloc de
  lecture), aide de la démo d'entraînement et libellés des boutons tactiles (éléments nouveaux, sans taille de code à
  garder) à la règle des menus (`UITheme.css`). En TextSize = px CSS, l'aide de la démo sortait à 0,67 de la largeur de
  la maquette. HUD de bord (vitesse, fil, chrono) inchangé (étape 5).
- **Écran de fin** (`RoundHUD`, écran à part `RoundResult`, DisplayOrder 1) : voile `Veil` plein écran à 0,82, bloc de
  menu (`UIKit.menuBlock`, même échelle et même défilement sur téléphone que les menus). Titre Display 56 capitales à
  x = 328 suivi sur sa ligne de base du sous-titre 22/600 (`HUDRules.resultHeading`, testé) : « {nom} remporte le
  round », « Victoire / Tu remportes le round », « Égalité / {a} et {b}, {n} kills » (ex æquo relus avec
  `ScoreRules.compare` contre le premier, le serveur n'envoie que `tie` ; « a, b et c » / « a, b and c » par
  `HUDRules.joinNames`, testé ; ton nom avec « (toi) » comme dans le tableau), « Aucun vainqueur » seul. Nom du
  vainqueur coupé par « … » au-delà de 620 px. **Tous les joueurs** (`readRoundResult.rows`, plus de podium) : mêmes
  colonnes que Tab, en-têtes à y = 142, lignes de 32 + 2 px à partir de y = 174, 8 visibles puis défilement, ta ligne
  amenée dans la vue (`scoreboardFirstRow(…, RESULT_VISIBLE)`). Texte des lignes selon leur hauteur
  (`HUDRules.scoreRowText` : 22 / 20 sous Tab, 20 / 18 en fin de round). Chrono et rang masqués tant que l'écran de fin
  est affiché (Tab tenu : classement de l'étape 5, chrono au-dessus, comme avant).
- **Colonne « Ton round »** (x = 40, y = 96, 248 px, Veil 0,6) : place Oswald 84 (TextSize 100 et une `UIScale` sur la
  ligne) et ordinal en exposant 36 (`HUDRules.ordinal`), « sur {n} » (joueurs du tableau), Kills / Morts / K/M, encart
  « Gagné » (+N et icône des dollars) lu sur `RoundDollars` à son arrivée ; masqué sans gain, colonne masquée si tu
  n'es pas dans les scores. Calage relevé sur capture : la ligne de la place descend de 12 px (jambage d'Oswald), le
  titre de 8 px (`PLACE_SHIFT`, `RESULT_TITLE_NUDGE`).
- **Vote** (`MapVotePanel`, sous le tableau, x = 328, y = 460) : « Vote pour la prochaine map » 20/700 et décompte
  « 8 s » Oswald 24, barre de 4 px (piste os 0,18) qui se vide en `opening.duration` et tombe à 0 à la fermeture, cartes
  296 x 184 en une rangée (`MapVoteRules.cardSize`, testé : la largeur de 912 px partagée si le nombre de maps change),
  image `Crop` à 0,8 au repos et 1 au survol, bandeau de 48 px (Veil 0,8, nom et compteur Oswald 22). Ton vote :
  bandeau os, texte Ground. **Plus aucun contour** ; focus manette par `UIKit.setFocusRing`. Fermeture : « Prochaine
  map : {nom} », gagnante « CHOISIE » (capitales du bandeau), autres à 0,3. Sans vote : la ligne « Prochaine map :
  {nom} » seule, au même endroit (`MapVotePanel.showNext`).
- **Meilleure action** (`HighlightPlayer`) : bandes noires de 76 px (racine à l'échelle de l'écran), légendes à 40 px
  des bords et 6 du bas, libellé Titillium 16/600 TextSoft, nom Oswald 34 capitales os, sans ombre, « BOT » en
  TextSoft ; « Prochaine map » à droite seulement si `MapSelection.nextName()` existe. **Piège** : la racine du fil des
  kills suit en plus l'échelle du HUD, pas les bandes ; sa marge du haut est divisée par cette échelle (sinon, HUD à
  75 %, le fil mordait sur la bande).
- **Tutoriel** : titre « Étape 2/3 · Air strafe » Titillium gras 18 os, compteur « Vitesse 64 / 100 » Oswald 30 os,
  ombre de 2 px, casse de phrase (noms d'étape traduits par Locale, paramètres traduits à chaque changement de langue),
  fondu de bord `Top` (800 x 300) derrière le haut à la place de l'ellipse de la maquette. Flèches de souris en os ;
  cadre ambre des touches à presser gardé ; indice sur aplat Veil sans arrondi, mots en os. « RÉUSSI » en os (nom
  d'état, capitales gardées).
- **Entraînement** : démo à right 20, top 64 ; aide dessous (8 px), alignée à droite : touche en boîte os 28 x 28 puis
  « Masquer la démo » (clé distincte du bouton « MASQUER LA DÉMO » du menu en partie). Intérieur de la démo en os
  partout, Apprendre compris (décision du 17/12) : palier, barre de vitesse, barres de souris, trait d'avancement,
  « Souris » ; rouge au palier MACH et à la souris rapide gardé.
- **Tactile** (`TouchControls`) : places et diamètres inchangés ; disques `Veil` à 0,45 sans contour, Titillium gras os
  en casse de phrase (Tir, Saut, Accr., Visée, Arme, Menu, Scores, par Locale) ; appuyé : os plein, texte Ground, Tir
  compris (décision du 17/12 : tous sombres au repos) ; un bouton tenu quand les commandes se masquent repart au repos.
  Stick flottant inchangé (`STICK_RADIUS` 60, sous le pouce), aplat Veil et manette os. Compteur de vitesse en haut à
  gauche (`Speedometer`, haut du cadre à y = 83 pour un bloc de maquette à 96, fond de coin `TopLeft`). Clavier affiché
  masqué (`HUDRules.keyDisplayMode(…, device)`, testé, débutant compris). Fil des kills à la même hauteur, marge droite
  de 160 px (12 px à gauche de Scores, divisée par l'échelle du HUD comme ci-dessus).
- **Mesures F3** (Studio, qualité 10) : écran de fin avec vote, bilans de 10 s : avant (1530 x 548) 60 FPS, p99 25,3 ms,
  CPU 6,8 ms, GPU 9,5 ms ; après (1280 x 720) 60 FPS, p99 19,8 à 20,9 ms, CPU 3,0 à 3,1 ms, GPU 8,5 à 9,0 ms.
  Meilleure action : avant 60 FPS, p99 45 ms (échange de map compris), CPU 7,5, GPU 10,2 ; après 60 FPS, p99 20,8 ms,
  CPU 3,5, GPU 7,3. Tactile en partie (iPhone 13 simulé) : avant 59 FPS, p99 31,2 ms, CPU 8,1, GPU 4,9, UI 44 draw
  calls ; après 60 FPS, p99 19 à 23 ms, CPU 6,5 à 10,8, GPU 2,9 à 4,5, UI 36. Fenêtres différentes entre avant et
  après : comparer les ordres de grandeur.
- **Studio** : un `RoundResult` composé depuis le serveur (`ReplicatedStorage.RoundResult:FireClient`) montre chaque
  état au même cadrage ; le client l'ignore tant qu'il est déjà en `RESULT`. Bots retirés (`DebugBots` 0) sinon une mort
  fait réapparaître le joueur et efface `RoundDollars`. Le simulateur d'appareil refuse de changer d'appareil en jeu :
  une partie par format.
- **Écarts connus** : missions absentes (#731) ; touches du tutoriel plus grandes que la maquette (88 px cadre compris
  contre 72, taille d'origine : la spec dit « textes seulement ») ; légende « BHOP » encore affichée en haut de la démo
  d'entraînement (absente de la maquette) ; icône des dollars carrée (maquette 30 x 22) ; sous-titres 3 % moins larges ;
  sur téléphone, les cartes du vote sont sous le pli (la page défile, échelle 0,6) ; l'anneau fixe du stick de la
  maquette n'est pas repris (décision du 17/12).

## Shop et ouverture (#772, étape 7)

Remplace, pour le Shop, les sections « Shop : salle de présentation (#347) », « Achat d'une caisse (#393) » (côté écran),
« Portant des tenues (#543) » et « Packs de gemmes (#395, #736) », gardées comme historique jusqu'au ménage de l'étape 8.
Images : `docs/ui/refonte/ecrans/Shop.png`, `Shop-Skin`, `Shop-Manque`, `Shop-Gemmes` (`Shop-Dollars` n'est pas
reproductible : aucune caisse en dollars) ; cotes : `sources/Shop.dc.html` (les autres `Shop-*` l'appellent avec un
état). Captures, superpositions à 50 % avec grille : `worktrees/.briefs/772-etape7/`. Le shop reste masqué
(`SHOP_ENABLED` à false) : il se vérifie dans Studio avec l'attribut `DebugShopEnabled` (`docs/economie.md`).

- **Page vitrine** (`ShopScreen`, règles pures `ShopScreenRules`, gabarit `ReadingPage`) : plus de salle 3D, `ShopScene`,
  `OutfitShopPanel` et la copie de la map ne sont plus chargés (mode `backdrop` de `MenuScene`). Décor du menu (voile
  vitrine) teinté par la rareté du skin regardé, sinon du skin le plus rare de la caisse (décision de l'étape 2, pas
  `Teintes.luau`). Shop masqué : ni onglet ni page, rien n'est construit à l'écran.
- **Colonne** (x = 40, y = 84, 248 px) : un en-tête par monnaie **présente** (« Caisses en gemmes » ; « Caisses en
  dollars » apparaîtra seul si le catalogue en a), lignes `UIKit.choice` de 248 x 76, 8 px d'écart : nom en casse de
  phrase (« AWP · série 1 », maquette : l'arme garde ses capitales, `ShopScreenRules.crateLabel`), prix et icône de la
  monnaie, image de la caisse de 82 px (`ShopScreenRules.CRATE_IMAGES`, images publiées le 17/12). Ligne active en os
  plein. Ouverture de test (admin, Studio) : bouton secondaire de 248 px sous les caisses (à côté d'OUVRIR, elle
  chevauchait la ligne d'un skin regardé).
- **Caisse ou skin en grand** : image de la caisse de 312 x 212 à x = 628 ; un clic sur une carte montre le skin
  (`UIKit.weaponSilhouette` texturé dans 912 x 220 à y = 90 : AWP 860 px, M9 550 px, pointe à droite) et « ‹ Voir la
  caisse » (x = 328, y = 80) ; un second clic sur la carte ou ce lien revient à la caisse. Fondu croisé `Motion.Color`.
- **Nom** Display 68 (ligne de 74), bas à y = 402, coupé par « … » ; dessous « 1 skin au hasard parmi {n} » ou, pour un
  skin, losanges, rareté, « {x} de chance » et « Si doublon +{n} » avec la liasse (remboursement toujours en dollars).
- **Achat** à droite, calé sur le bas du nom : « Caisse {nom} » (16 px TextSoft), puis OUVRIR {prix} {icône} en ambre
  (220 px, contenu centré ; plus large seulement si le texte et 20 px de marge ne tiennent pas), seul bouton ambre de la
  page. Solde connu trop bas : « Il te manque N » non cliquable (os à 0,08, texte TextSoft 20, même règle avec 18 px).
  **Piège** : `AutomaticSize` avec une `UIPadding` faisait ces boutons de 256 à 260 px au lieu de 220 (superposition
  de l'étape 7 A) ; la largeur est calculée sur `AbsoluteContentSize` (`fitWidth`). Tout possédé ou joueur restreint : bouton indisponible de la charte, motif
  (« Tout obtenu », « Indisponible dans ta région ») à la place de « Caisse {nom} ». Rien de simulé (#730) : ni « Tu en
  as déjà N », ni OUVRIR LA TIENNE. Refus du serveur : message ponctuel à la place de la ligne sous le nom (4 s).
- **Contenu** (y = 426) : « Contenu n / total possédés », chances par rareté à droite (somme des chances de ses skins,
  rareté absente non listée) ; grille à y = 474, `UIKit.skinCard` 172,8 x 106 (nom à gauche, chance à droite : option
  `detail`), coche TextSoft des possédés, anneau os de la regardée, du plus rare au plus courant, deux rangées puis
  défilement. Une grille construite par caisse, gardée (10 rendus par caisse).
- **« + » du solde** (44 x 40, aplat du bouton secondaire, croix os) : sur la page Shop et les packs seulement
  (`MainMenu.setPacksButton`), joueur connu non restreint, vrais ids des produits ou Studio. L'ancien « + GEMMES » est
  retiré. Récompense du jour absente de la page Shop (logique inchangée).
- **Onglets resserrés sur petit écran (décision de l'utilisateur, 18/12)** : sur téléphone, les onglets sont poussés à
  droite par les boutons Roblox et la barre mordait sur le solde et le « + ». La marge de chaque côté d'un onglet
  (`UIKitRules.tabPadding`, testé) reste 13 tant que la barre tient avec 16 px d'écart avant le solde, sinon elle
  diminue jusqu'à un plancher de 4 ; rien n'est masqué ni passé à la ligne. Recalculée à chaque placement de la barre,
  changement du solde ou de langue (`MainMenu.fitTabs`, `TabBar.setPadding` / `textWidth`). Mesuré : PC 16:9 à 1280 et
  plus inchangé (13) ; iPhone 13 (844 x 390) 11, iPhone 7 (667 x 375) 6, sans chevauchement.
- **Ouverture** (`CrateReel`, règles pures `CrateReelRules`, testées ; SPEC 7.1, `sources/Ouverture.dc.html`) : écran
  à part (DisplayOrder 5, au-dessus de la barre du menu : la maquette n'a ni onglets ni solde) avec son propre décor
  (`MenuDecor`, sans voile vitrine). Défilement : teinte `NeutralTint`, voile Veil à 0,55, caisse de 150 x 102 à y = 96
  et son nom en Display 40 ; bande à y = 280 (196 px, Veil à 0,8, filets os à 0,25), 40 cartes de 220 x 168 au pas de
  232, gagnant (du serveur) en 35e, les 39 autres tirées par `ShopCatalog.draw` selon les vraies chances ; dégradés de
  bord de 260 px, repère os de 4 px cerné de Veil à 0,7 et ses triangles ; PASSER (secondaire) à y = 548. Mouvement :
  5,2 s en Quint Out de la carte 3 à 35 ± 0,35 (tirée au hasard, jamais sur une voisine), 0,7 s de pause, puis le
  résultat ; PASSER y va tout de suite ; mouvement réduit : le résultat directement. **Huit cadres recyclés** pour 40
  cartes (`CrateReelRules.slotOf`, `visible`) : les rendus (un par cadre et par skin) sont construits avant le départ,
  rien n'est créé pendant le défilement, et seuls huit rendus sont affichés. Résultat : décor teinté par la rareté
  gagnée, voile levé, dégradé Veil de 0 à 250 px jusqu'à 0,8 à 560 px ; arme en grand dans 1280 x 290 à y = 84 (AWP
  1060 px, M9 690 px, **pointe à droite** comme partout depuis #429, la maquette la montre à gauche) ; « Nouveau skin »
  (os), « Déjà possédé » (TextSoft) suivi de « +N » et de la liasse s'il y a un remboursement (achat ; l'ouverture de
  test n'en a pas), « Achat écrit » pour un achat rejoué (#400) ; nom en 88 px CSS (`TextSize` 100 et une `UIScale` de
  88 x 1,49 / 100 : `css(88)` est déjà plafonné à 100 et laissait le nom 25 % trop petit) ; rareté et arme (« AWP »,
  « M9 Bayonet ») ; ÉQUIPER (ambre, aussi sur un doublon ; remote `EquipItem`, puis la coche « ÉQUIPÉ » à la réponse du
  serveur) et CONTINUER, qui ramène au Shop. Pas d'OUVRIR LA SUIVANTE (pas de stock, #730). La scène 3D (`ShopScene`,
  `CrateOpening`) n'est plus chargée.
- **Mesures F3 de l'ouverture** (Studio, qualité 10, 1280 x 720 ; Studio lent ce jour-là : shop au repos à 50 FPS, CPU
  40 ms) : avant, scène 3D (`c074c95d`, shop forcé) FPS 17 médian, p99 99,8 ms, CPU 81,5 ms, GPU 39,6 ms, 34 + 193 draw
  calls (ombres), 109 k triangles (+ 521 k d'ombres) ; après, bande : FPS 47, p99 53,9 ms, CPU 49,1 ms, GPU 22,3 ms,
  9 + 12 draw calls, 24 k triangles, UI 113 draw calls, au niveau du shop au repos.
- **Packs de gemmes** (`CreditPackWindow`, page « GEMMES ») : bloc à x = 184 (912 px), dégradé `Veil` de 0 à 40 px
  jusqu'à 0,82 à 130 px, quatre cartes de 250 px (Veil à 0,85 : gemme de 64 px sans ombre, montant Display 48, prix en
  bouton ambre de 56 px, lu sur le Developer Product sinon dans `GemPacks`), note sur le paiement, RETOUR AU SHOP. Phrase
  « Tu peux aussi en gagner avec les missions du jour » retirée tant que #731 n'existe pas (sa ligne garde sa place : elle
  sert aux messages ponctuels).
- **Tenues** : absentes du nouveau Shop (`OUTFITS_ENABLED` coupé) ; si elles reviennent, c'est dans l'Inventaire
  (SPEC section 1), plus au shop.
- **Piège : fondu d'entrée et état d'un bouton.** `UIKit.fadeIn` relève les transparences au début du fondu et les remet
  à la fin : un bouton dont l'état change pendant ces 0,35 s (inventaire ou solde qui arrivent) finissait ambre à 0,92
  de transparence. Le Shop repeint ses boutons à la fin du fondu (`Control.refresh`).
- **Studio** : `DebugCrateOpening` (contexte Client) : `"open"` (onglet Shop, le clic simulé n'atteint pas la barre sur
  un téléphone simulé), `"crate:N"`, `"card:N"`, `"packs"`, et une ouverture jouée sans le serveur (rien n'est gagné)
  sur la caisse montrée : `"skin.awp.trempe|new"`, `"skin.m9bayonet.guilloche|dup|8000"`, `"…|replay"`.
  `DebugCrateOpeningTime = t` fige le défilement au temps `t` (captures), nil le relâche. ÉQUIPER sur une ouverture
  réelle change l'équipement sauvegardé du compte de test : le remettre après.

## Onglet TENUE de l'écran d'équipement (#521)

*Écran remplacé par l'Inventaire (#772) : tenues masquées (#704), elles y reviendront en emplacement 3 de la colonne,
avec le même composant (SPEC section 1) ; rien n'est encore construit. Description de l'ancien onglet :* troisième onglet de l'écran d'équipement (« 3 · TENUE »), après SNIPER et COUTEAU : carte D'ORIGINE puis tenues
possédées, chacune avec un portrait du buste habillé (`UIKit.outfitPortrait`) et sa rareté. Survoler une carte habille
le personnage de l'accueil (`MenuScene.previewOutfit`), cliquer l'équipe ; quitter l'onglet remet la tenue équipée.
Pas de rendu d'arme dans cet onglet. L'achat se fait au shop, sur le portant à vêtements (voir « Portant des tenues ») :
l'écran d'équipement ne montre que les tenues possédées, comme pour les armes.

## Règles des écrans secondaires

- Rien ne se tire (#130) : souris système, un clic agit tout de suite. Un curseur de réglage se place d'un clic, puis se glisse.
- Réglages en partie (menu en partie, touche P) : même écran, avec RETOUR, sur un voile `Veil` à 0,82 (#772, étape 4).
- Piste rejetée (#130) : un impact de balle laissé sur chaque élément cliqué, et le hitmarker comme curseur partout. Peu beau et peu lisible.

## Pièges connus

- **`ZIndexBehavior` d'un nouveau `ScreenGui` (#345) :** `Instance.new("ScreenGui")` (donc `UIKit.create`) est en
  `Global`. Le lecteur de démo et les écrans du jeu sont construits pour `Sibling` (enfants au-dessus du parent) : en
  `Global`, les libellés des keycaps et l'icône de la souris du `DemoPlayer` (ZIndex 1) passaient sous la vue (ZIndex 2)
  et disparaissaient, les touches restaient des pavés vides. Poser `ZIndexBehavior = Sibling` sur tout nouveau `ScreenGui`.

- **`ScrollingFrame` sous un `UIScale` (grille de l'équipement) :** `CanvasPosition` est en px écran, pas en unités du
  canevas : avec `CanvasSize` à 444 et l'échelle 0,84, `AbsoluteCanvasSize` vaut 374 et le défilement s'arrête à
  `AbsoluteCanvasSize.Y - AbsoluteWindowSize.Y` (115,9, mesuré en Studio), pas à 444 moins la hauteur visible. Un
  défilement posé par code prend donc son pas en px du canevas multiplié par `AbsoluteCanvasSize.Y / CanvasSize.Y.Offset`.
  Mesurer dans Studio (`CanvasPosition = Vector2.new(0, 1e4)` puis relire : le moteur ramène à la butée) plutôt que
  supposer. Les colonnes de l'accueil descendent sous la barre Roblox (`MenuPage.followTopbar`) et raccourcissent
  d'autant : un élément calé sur leur bas (`UDim2.new(…, 1, -n)`) s'arrête bien au-dessus de l'aide.

- **`ViewportFrame` sans `Sky` = pas d'éclairage d'environnement (#772) :** normal map et rugosité des
  `SurfaceAppearance` restent sans effet, le skin paraît plat et flou (doc Roblox : `EnvironmentSpecularScale` et
  `EnvironmentDiffuseScale` à 0 dans un viewport). Prouvé dans Studio : ni la résolution (arêtes aussi nettes qu'en 3D
  dans le monde) ni la distance à la caméra (arme à 4 956 ou 12 studs : +3 %) n'étaient en cause ; un `Sky` enfant du
  viewport donne +50 % de netteté, autant que l'arme posée dans le monde. Pièges du `Sky` : ses images se chargent en
  quelques secondes (une capture immédiate ne montre aucun effet) ; il se reflète dans les métaux (le ciel de la map
  bleuit les noirs, une image claire partout les grise à ~60/255). Ciel neutre prêt à l'emploi :
  `UIKit.addEnvironmentSky` (rendu d'arme de l'Inventaire, section « Inventaire »).

- **HUD de jeu visible seulement en partie (#105) :** un `ScreenGui` créé avec `ResetOnSpawn = false` reste affiché après la fin du
  round. Source unique : `HUDRules.gameHudVisible(état)`, appliquée par `applyGameHud` dans
  `GameStateController` (compteur de vitesse, barre d'armes, lunette). `RoundHUD` (appelé par `setState`) se masque déjà seul.
  Piège : `endRound()` détruit le personnage côté serveur sans que `CharacterRemoving` se déclenche (`Player.Character` reste
  référencé) : un élément qui ne suit que la vie du personnage reste affiché au menu (cas de `WeaponBar`). Tout nouvel élément du HUD de jeu doit brancher sur cette règle, pas sur un état à lui.
  `Speedometer.init()` tourne au premier spawn, après le premier `setVisible` : le module mémorise donc la visibilité.

- **État du HUD (#223) :** `src/client/ui/HUDState.luau` tient l'état client (posé par `applyGameHud`, d'où « HUD de jeu » et
  « mort »), le menu en partie ouvert (`InGameMenu`, Réglages compris) et la lunette affichée (`ScopeOverlay.setVisible`). Les
  éléments qui dépendent de plus que l'état client s'y abonnent (`HUDState.onChanged`, nouvel et ancien instantanés) et
  appliquent leur règle de `HUDRules`, testée avec un instantané (`crosshairVisible`, `keyDisplayVisible`, `roundTimerOverMenu`).
  Une nouvelle condition de masquage : un champ et son setter dans `HUDState`, puis la règle des éléments concernés ; pas de
  setter `setMenuOpen` / `setScoped` recopié dans chaque élément (supprimés de `Crosshair` et `KeyDisplay`). Compteur de
  vitesse, barre d'armes et kill feed ne dépendent que de l'état client et restent poussés par `applyGameHud`.

- **Touche du HUD :** `H` par défaut (`PlayerSettings.DEFAULT_HUD_KEY`, réglage `hudKey`, Réglages > TOUCHES > « Masquer le
  HUD », ligne COMMANDES de l'écran Infos) bascule `HUDState.hidden` (`ui/HudToggle.luau`). État de session, jamais
  sauvegardé : `HUDState.setGameState("MENU")` le remet à affiché dans le même instantané ; les manches qui s'enchaînent
  (RESULT → SPAWNING → IN_ROUND, sans menu) le gardent, et le timer réapparaît sur l'écran de fin. La touche est ignorée hors
  partie, menu en partie ouvert, saisie de texte ou entrée déjà traitée (`HUDRules.hudToggleAllowed`). Le masquage ne
  s'applique qu'en partie, vivant ou mort (`HUDRules.hudHidden`) : compteur de vitesse, barre d'armes, kill feed
  (`setHidden` de chacun, appelé par `GameStateController.applyHudHidden`), affichage des touches (`keyDisplayVisible`),
  timer, rang et série (`RoundHUD.applyTimerLayer`, le timer reste au-dessus du menu en partie ouvert). Jamais masqués :
  viseur, hitmarker, lunette, chat, écran de mort (compte à rebours compris), titre de la map en début de manche,
  bandeau et écran de fin de manche, classement (Tab), démo du coin sur le serveur d'entraînement, menus. Clavier
  seulement : pas de bouton de manette ni de commande tactile pour l'instant.
  Piège : la barre d'armes cachée doit toujours changer d'arme, `acceptsInput` lit donc `inService` (barre en service) et
  plus `gui.Enabled`. Le kill feed caché continue de se remplir.
- **Une touche = une action :** la touche du HUD ne peut pas être une touche d'arme (`slotKeys`) ni l'inverse. Réglages :
  refus « PRISE PAR LE HUD » (`PlayerSettings.assignKey(..., hudKey)`, raison `hud`) ou « PRISE PAR UNE ARME »
  (`assignHudKey`, raison `slot`). Serveur (`sanitize`) : `hudKey` absente, invalide ou déjà prise par une arme →
  `PlayerSettings.freeHudKey` (`H`, sinon la première lettre ou touche F libre) ; les touches d'armes ne bougent jamais (une
  sauvegarde d'avant le réglage peut avoir une arme sur `H`). `hudKey` n'est pas dans `RESERVED` (liste statique, la touche
  est réglable) : le conflit se teste par comparaison. Une nouvelle touche réglable : un `KeyBinding` de `SettingsMenu`
  (`id`, `current`, `assign`, `reset`) passé à `addKeyBinding`, et sa règle de conflit dans `PlayerSettings`.

- **Échelle du HUD (#250) :** réglage « Échelle du HUD » (Réglages > GRAPHISMES, `PlayerSettings.hudScale`, 50 à 100 %, défaut 100 %,
  pas d'agrandissement, validé par `sanitize`, facteur par `PlayerSettings.hudScaleFactor`). Une seule échelle pour les éléments de
  bord : compteur de vitesse, barre d'armes, affichage des touches, kill feed, timer et rang. Réticule, hitmarker,
  classement, réapparition et menus restent inchangés. Point d'application commun : `UIKit.scaledRoot(gui, true)` (racine « de bord » :
  `UIScale` = échelle de l'écran x échelle du HUD, `Size` = 1 / total, donc cadre toujours plein écran et éléments ancrés à leur
  bord ; l'attribut `Scale` vaut l'échelle totale) et `UIKit.setHudScale` / `onHudScale`,
  alimentés par `init.client`. Un nouvel élément de bord du HUD passe par `scaledRoot(gui, true)`. Piège : le timer vit dans un
  calque plein écran partagé avec le classement et qui change de `ScreenGui` (menu en partie) ; il porte donc son propre `UIScale`
  sur une ancre sans taille au milieu du bord haut (`TimerAnchor`), un `UIScale` sur le calque ferait dériver le timer.
  **Ordre d'application (#282) :** les racines de bord (et l'ancre du timer) naissent masquées (`UIKit.hideUntilHudShown`) ;
  `init.client` les affiche (`UIKit.showHud`) à l'arrivée des réglages sauvegardés, après avoir posé leur échelle, ou au bout
  de `HUDRules.HUD_SETTINGS_TIMEOUT` (3 s) à l'échelle courante. Le client n'attend pas `GetSettings` pour construire le HUD.
  **Plancher du texte (#282) :** à 50 % sur un petit écran, l'échelle totale descend à 0,375 et un texte de 12 px tombait à
  4,5 px. Les cadres rétrécissent toujours, mais chaque texte d'une racine de bord reste à `HUDRules.HUD_TEXT_FLOOR` (9 px
  réels) au moins (`UIKit.floorHudText`, taille voulue gardée dans l'attribut `HudTextBase`). 9 px reste sous le plus petit
  texte de bord à 100 % au plus petit écran (13 px x 0,75 = 9,75) : à 100 % rien ne change. Piège : un élément qui change la taille d'un de
  ces textes en direct passe par `UIKit.setHudTextSize`, sinon il échappe au plancher et l'ancienne taille revient au changement d'échelle suivant.

- **Libellé d'une touche (#100) :** `Enum.KeyCode` désigne la position sur un clavier QWERTY. Sur un clavier AZERTY,
  `KeyCode.Q` est la touche imprimée « A » : afficher `UserInputService:GetStringForKeyCode` (`LocalSettings.keyText`),
  sauf pour les chiffres du haut, qui donneraient « & » ou « é ».
- **Piloter le vrai jeu au MCP (#195) :** un `require` dans `execute_luau` (Client) charge une copie des modules : `requestPlay`,
  `LocalSettings.update` ou `getState` n'agissent pas sur le jeu qui tourne. Lire les `ScreenGui` de `PlayerGui` (leur `Enabled`
  est réel) et passer par l'interface (`user_mouse_input` en coordonnées d'écran, soit 0,8 fois celles de `screen_capture`) ou
  par `DebugPlaytest` pour lancer la partie. Les chemins `instance_path` avec accents (« RÉGLAGES ») ne se résolvent pas, et un
  nom en double (onglet et cadre « GRAPHISMES ») est ambigu : cliquer aux coordonnées. En partie, les touches P et 1 ne
  passent pas par le MCP, mais `keyDown` / `keyUp` de W, A, S, D, Espace, Ctrl, R sont lus par
  `UserInputService:IsKeyDown` (#197) ; passent aussi (constaté le 2026-11-12) : Tab maintenu (`keyDown`, classement),
  F3 (`keyPress`, overlay de performance) et le clic droit de la lunette (`mouseButtonDown` puis `mouseButtonUp` à
  150 ms, un clic par niveau de zoom) ; les onglets du menu se cliquent à l'`AbsolutePosition` du bouton, y négatif compris
  (`moveTo`, attendre, puis `mouseButtonClick`) ; équiper côté serveur (`Humanoid:EquipTool`). Les bots tuent le joueur en boucle :
  `workspace:SetAttribute("DebugBots", 0)` avant de tester.
- **Touche P au MCP (#157) :** `user_keyboard_input` ne fait pas passer P en partie (comme en #195). Pour ouvrir le menu
  en partie dans un playtest, attribut de debug Studio `DebugInGameMenu` sur le joueur (contexte `Server` ou `Client`) :
  `true` ouvre (en partie seulement), `false` ferme (`InGameMenu`, inactif hors Studio). Les choix se cliquent ensuite à
  l'`AbsolutePosition` des boutons.
- **Choix inertes en partie (#157) :** JOUER pose le verrou `MenuShot` (`locks`) qui bloque tous les choix en texte ;
  il n'était levé qu'au retour au menu (`MainMenu.show`), si bien que les choix des Réglages en partie ne répondaient
  pas. `MainMenu.hide` le lève désormais. Tout nouvel écran de partie fait de `MenuShot.textChoice` en dépend.
- **Écran Réglages piloté au MCP :** `user_mouse_input` prend ici les coordonnées de l'`AbsolutePosition` des boutons
  (`ScreenGui` en `IgnoreGuiInset`), et un refus de touche (affiché 1,5 s) se lit avec un relevé branché avant l'appui :
  deux appels MCP successifs prennent plus de temps que ça.
- **Id d'un Decal publié :** il ne s'affiche pas dans une `ImageLabel` (console : `Asset type does not match requested type`).
  Il faut l'id de l'image contenue dans le Decal (voir ci-dessus).
- **Distance d'affichage :** Roblox la réduit selon la charge, et le décor lointain disparaît d'un coup avec la map chargée.
  Un décor de menu construit loin de la map se juge donc map chargée.
- **Curseur :** `MenuCursor` réimpose `MouseIconEnabled` à chaque image, car les autres écrans le changent en s'ouvrant ou se fermant.
- **Barre de Roblox et `scaledRoot` (#306) :** la barre du haut (logo, menu, chat, micro, `GuiService.TopbarInset`,
  environ 58 px) garde sa taille en px réels, alors que `scaledRoot` réduit l'interface jusqu'à 0,75. Un élément posé
  « juste sous la barre » en px de maquette passe donc dessous dans une petite fenêtre. Dans les coins du haut, calculer
  la position avec `TopbarInset` et l'attribut `Scale` de la racine (`MenuSceneRules.topbarShift`, colonne de gauche de
  l'accueil). Ne pas mettre `ScreenInsets.TopbarSafeInsets` sur tout le `ScreenGui` : les onglets centrés et la scène
  descendraient aussi.
- **`AbsolutePosition` avec `IgnoreGuiInset` :** elle exclut la barre du haut, contrairement à `GetMouseLocation`. Préférer
  `MouseEnter`, `MouseLeave` et `Activated` à un test de zone maison.
- **Fondu dans deux directions** (fond qui s'efface vers le haut et vers la droite) : impossible avec des `UIGradient`.
  Un `UIGradient` sur un `CanvasGroup` est ignoré ; un seul gradient en biais laisse une arête ; des calques très transparents
  empilés font des bandes visibles. Utiliser une image de dégradé blanche teintée par `ImageColor3` (voir `make_corner_scrim.py`).
- **Fond centré : une seule image (#247).** Deux `cornerScrim` collés en miroir (bord à bord, ou 1 px de recouvrement)
  laissent un filet clair à leur jonction : l'arête de chaque image est lissée (sous-pixel, `UIScale` non entier), et deux
  arêtes à moitié couvertes ne refont pas un fond plein. Un recouvrement plus large assombrit la jonction à la place. Pour un
  fond au milieu d'un bord, une seule image symétrique (`cornerScrim` « Top » / « Bottom »).
- **Libellé posé sur la scène :** un texte ambré ou atténué sans fond se perd sur une rampe claire (cas du compteur de munitions, #247, aujourd'hui retiré).
  Tout texte du HUD hors d'un `cornerScrim` prend l'ombre noire décalée (`UIKit.shadowedText`) ; sous ~16 px, l'ombre
  double les lettres (essai à 1 et 2 px, captures #247) : contour noir `TextStroke` à la place, comme le crosshair.
- **Retourner une image :** un `ImageRectSize` négatif ne retourne pas l'image dans une `ImageLabel`. Tourner l'image
  (`UIKit.cornerScrim` : 90°, 180° ou -90° selon le coin, taille permutée pour les quarts de tour).
- **Tools des armes :** ils sont presque vides (l'arme visible vient du viewmodel). Pour dessiner une arme hors du jeu
  (icône, silhouette), cloner les MeshParts enfants directs de `ReplicatedStorage/ViewModels/<Nom>`, sans les bras :
  c'est ce que fait `UIKit.weaponSilhouette` (barre d'armes, écran d'équipement), à réutiliser.
- **`CanvasGroup` interdit (#155) :** Roblox le rend dans une texture dont la résolution baisse avec la qualité graphique
  (et la mémoire) : texte flou, illisible au minimum. Sa `GroupTransparency` est aussi ignorée dans ce rendu simple : le
  groupe reste affiché. Les écrans (classement, réapparition, résultat, Infos, Réglages) sont des `Frame` ;
  `UIKit.reveal` / `UIKit.fadeIn` animent la transparence de chaque enfant (fond, texte, image, `UIStroke`) à partir des
  valeurs relevées au lancement. Un élément ajouté pendant le fondu n'est pas animé. Vérifier toute nouvelle interface à
  la qualité graphique minimale et maximale. **Piège (#772, étape 3)** : `UIKit.fadeOut` annule ses tweens avant de
  remettre les transparences de repos. Remises au moment de la fin des tweens (`task.delay` de même durée), la
  dernière image du tween passait parfois après : tout restait transparent, et le fondu d'entrée suivant relevait ces
  valeurs comme repos (Jouer vide au retour des Réglages, une fois sur deux).
- **Polices :** aucune annonce officielle d'import de police trouvée (novembre 2026). Tout le texte est en polices
  Roblox (Oswald pour les titres et libellés, Titillium pour le texte courant).

## Prototyper dans le moteur

Pour vérifier la faisabilité d'une idée, pas pour chercher une composition (voir « Méthode » plus haut). Sans toucher aux fichiers ni à la place : pendant un playtest, `execute_luau` en contexte `Client` peut construire une scène
et une UI entières, et `screen_capture` montre le résultat avec l'UI. Tout disparaît à l'arrêt du playtest. Le code ainsi
lancé ne partage pas ses modules avec le jeu (un `require` donne une autre instance). En mode Edit, `screen_capture` rend
un viewport tout blanc quand la fenêtre Studio est réduite ou en arrière-plan : la mettre au premier plan. Seul Claude ne peut pas connecter le
plugin Rojo : l'utilisateur doit le faire pour tester un worktree.

Juger la lisibilité d'un élément du HUD (#229) : en contexte `Client`, poser une `Part` ancrée sans collision à 3 studs devant
la caméra, recalée à chaque `RenderStepped`, en `Neon` couleur sable (105, 100, 92) pour un fond clair proche des rampes,
en `SmoothPlastic` presque noir pour un fond sombre ; masquer côté client le mannequin `DebugDummy`. Un mur plus proche que 3
studs passe devant : s'en éloigner au clavier (`user_keyboard_input`). On ne peut pas téléporter le joueur depuis le MCP :
le mouvement est simulé côté client (`MovementController`) et réécrit la position de la racine à chaque tick, que le
changement vienne du serveur ou du client. Pour allumer des touches sans bouger, appuyer sur deux directions opposées.

## Captures de référence

`docs/ui/captures/` : une image par écran (menu, HUD, lunette, classement, réapparition, fin de round, menu en partie),
avec un index (`README.md` : écran, code, comment y arriver, ce qui manque). À citer dans une demande de modification,
et à refaire quand un écran change.

`screen_capture` du MCP ne rend l'image que dans la conversation (un JPG dans le dossier de résultats de l'outil, pas
dans le dépôt) : les PNG viennent de la capture de fenêtre de `tools/anim/capture_server.py`, recadrée par
`tools/ui/capture.py`. Studio réservé, playtest lancé, depuis le worktree (PowerShell) :

```powershell
$env:CAP_DIR = "$env:TEMP\csgo-ui-captures"; New-Item -ItemType Directory -Force "$env:CAP_DIR\raw"; Set-Content "$env:CAP_DIR\frames.json" '{}'
uv run tools/anim/capture_server.py "$env:CAP_DIR\raw" "$env:CAP_DIR\frames.json"   # en arrière-plan, port 34991
uv run tools/ui/capture.py place save; uv run tools/ui/capture.py place set 0 0 1655 1080   # viewport 16:9
curl.exe -s "http://127.0.0.1:34991/shot?name=_voile"; uv run tools/ui/capture.py rect _voile   # voile magenta posé, voir ci-dessous
curl.exe -s "http://127.0.0.1:34991/shot?name=menu-accueil"                           # une capture brute par écran
uv run tools/ui/capture.py crop docs/ui/captures menu-accueil                         # recadrage sur le viewport
uv run tools/ui/capture.py place restore; curl.exe -s "http://127.0.0.1:34991/quit"   # à la fin
```

- **Viewport en 16:9 :** il dépend de la disposition de Studio. Sur ce poste (1920x1080, échelle 125 %), une fenêtre
  de 1655x1080 donnait 1349x759 px, et 1633x1080 donne 1324x745 px avec la disposition du 2026-12-16 ; toujours
  vérifier, ajuster la largeur jusqu'à un ratio de 1,778 (affiché par `rect`).
- **Clics simulés :** les coordonnées de `user_mouse_input` sont celles d'`AbsolutePosition` (centre =
  `AbsolutePosition + AbsoluteSize / 2`), sans ajouter l'inset de la barre Roblox ; les onglets du haut ont donc un Y
  négatif (-24), et le clic passe quand même.
- **Rafales :** une boucle de `/shot` lancée en tâche de fond Bash (`run_in_background`), pas en `Start-Job`
  PowerShell (le job meurt avec l'appel). Juger les images en grand avant de les nommer : la planche de `sheet` est
  trop petite pour voir si la barre d'armes est affichée.
- **Repérer le viewport :** en contexte `Client`, poser un `ScreenGui` plein écran (`IgnoreGuiInset`, `ScreenInsets.None`,
  `DisplayOrder` 10000) avec un `Frame` magenta (255, 0, 255), capturer, lancer `rect`, puis le détruire.
- **Curseur :** le curseur simulé par `user_mouse_input` (une main jaune) apparaît dans l'image. Au menu, le garer en
  bas de l'écran (`moveTo` 540, 547) avant de capturer ; en partie, écarter les images où il traîne.
- **Éléments brefs** (barre d'armes 2,5 s, réapparition 2,5 s, fin de round 6 s, volets) : un appel MCP prend 5 à 10 s,
  trop pour viser une image. Lancer d'abord une rafale en arrière-plan (boucle de `/shot` toutes les 0,3 à 1 s), puis
  déclencher l'action, et choisir sur une planche (`capture.py sheet`). Une manche dure 5 min : le timer court pendant
  qu'on réfléchit.
- **Studio en arrière-plan tourne à ~15 i/s** (mesuré : 15,5 i/s, bots figés ou non ; `capture.py focus` dit qui a le
  focus). À cette cadence le viewmodel quitte l'écran dès que la caméra tourne, et n'y revient qu'au rééquipement
  (modèle retrouvé à un million de studs ; cause probable : le ressort du balancement de `ViewmodelSystem`, instable
  sous ~22 i/s, non vérifié par un test dédié). Pour un HUD avec l'arme : lancer la partie par le bouton JOUER et
  équiper côté serveur (`Humanoid:EquipTool`), caméra immobile. `DebugPlaytest` tourne la caméra (étape AIM) : l'arme
  disparaît juste après son run.
- **Écrans à déclencheur :** classement = `keyDown` Tab, capturer, `keyUp` ; lunette = clic droit ; menu en partie =
  attribut `DebugInGameMenu` (le remettre à `false` avant de le reposer à `true`) ; message d'apparition impossible =
  `workspace:SetAttribute("DebugSpawnFail", true)` (contexte `Server`) puis JOUER, il n'arrive qu'après 30 s
  (`SpawnRequestRules.GIVE_UP_AFTER`) ; réapparition = retirer `DebugBotsPassive` et attendre un bot.
- Les captures montrent les réglages enregistrés du compte qui joue : le préciser dans l'index.

## Menu : accueil sur la map (#253)

**Depuis #772 (étape 3), l'accueil n'existe plus** : le menu s'ouvre sur Jouer (section « Jouer »), où le personnage
est posé devant le décor teinté (mode `backdrop` de `MenuScene`). Ce qui suit ne vaut plus que pour le mode `map`,
derrière les écrans pas encore refaits (Réglages, Infos, Apprendre, Feedback) : personnage au centre sur la copie de
la map, jusqu'à leur étape.

**Choix de l'utilisateur** (référence : l'accueil de CS2, un personnage en pied dans une rue de la map) : le personnage
du jeu, de face et en grand au centre, tient l'arme choisie dans le menu, sur une copie de la map ; caméra à hauteur
d'homme. Copie figée et isolée plutôt que la vraie map en direct (pas d'affichage de la partie en cours) ; JOUER ferme
les volets tout de suite.

**Construction** (`MenuScene.luau`, tout local au client, construit à la première ouverture puis gardé hors du
workspace pendant la partie) :
- Plan par map dans `SHOTS` : pieds du personnage, son regard, distance et hauteurs de la caméra, décalage latéral.
  Dizzy : couloir du toit haut entre le grillage et le mur à bande bleue (au-dessus de la rampe ouest), regard vers le
  couchant, le couloir fuit derrière lui. Map sans plan : devant le premier point d'apparition au sol.
- Copie : pièces visibles de la map jouée dans le cône de la caméra (`MenuSceneRules.inView`) ou toutes proches,
  clonées sans physique ni requête (`CanQuery` coupé) et décalées de `OFFSET` (5 000 studs en Z). Sur Dizzy : 14 300
  pièces sur 17 500 visibles, car les murs cachent la map mais ne la retirent pas du cône. Copier toute la map visible
  coûte environ 0,2 s de clonage et 0,1 s d'ajout au workspace (mesuré en Studio) : on n'a pas filtré davantage.
- Personnage : `StarterCharacter` cloné, skin commun (`CharacterAppearance.apply`), sans script, racine ancrée. Arme :
  modèle 3P du jeu (`WeaponThirdPerson.attach`), sorti du rendu des armes 3P (tag retiré) pour garder la tenue du menu.
  Tenues (`MenuPoses.luau`, générées par `tools/anim/poses3p/export_pose.js`, tenues M1 et M2 de `poses.js`) : AWP en
  travers du torse, canon vers le haut à gauche du personnage, avec sa propre prise ; couteau le long du corps, lame
  vers le bas, avec la prise du jeu (même inclinaison que la garde C1). Articulations posées par `C0` (aucune piste ne
  tourne sur ce personnage), respiration de la taille (`breathAngle`).
- Armes : Tools possédés (#267, `LocalInventory`) de `ReplicatedStorage.Tools` (attribut `WeaponName`). L'écran
  d'équipement (#280, `MainMenu`) choisit l'arme tenue (`MenuScene.holdTool`) : survolée, sinon équipée de l'emplacement
  choisi ; la fiche suit. Les skins ne sont pas encore rendus sur le modèle (#268).
- Caméra : fixe, FOV vertical 40° en 16:9 (ouvert sur un écran plus étroit, `fitFov`), léger suivi du curseur
  (`aimAngles`), personnage au centre derrière le bloc de l'écran ouvert (le lacet `CHARACTER_YAW` de #308 et
  `setCentered` ont disparu avec l'accueil, #772). Flou du fond : `DepthOfFieldEffect` posé sous la caméra, en mode
  `map` seulement.
  À la fermeture, `MenuScene.stop` rend `CameraConfig.DEFAULT_FOV`, jamais un FOV capturé à l'ouverture (#352) : au
  premier menu la caméra vaut encore 70 (défaut Roblox), et `FPSCamera.init` peut passer avant `stop` (personnage
  arrivé complet avant la fin des volets), qui remettait alors 70 en partie. Mesure : en contexte `Client`, écouter
  `GetPropertyChangedSignal("FieldOfView")` sur `workspace.CurrentCamera` et imprimer les sauts, puis lancer
  `DebugPlaytest`.
- Éclairage : celui du jeu, plus une **lumière de portrait** (SpotLight chaud devant le personnage, du côté du soleil).
  Avec un soleil à 1,4° au-dessus de l'horizon, les bords du toit ombrent tout le couloir : sans elle le personnage
  est sombre. Piège : juste après le lancement, les ombres ne sont pas encore calculées et le personnage paraît au
  soleil ; juger l'éclairage après quelques secondes, ou tester l'ombre par rayons vers `Lighting:GetSunDirection()`
  (en ignorant les pièces invisibles, murs d'air compris).
- Sur la place partagée, `ReplicatedStorage.MenuMirrors` reste après le merge : Rojo ne supprime pas une instance qu'il
  ne gère plus. La supprimer à la main dans Studio une fois #253 mergée.

**Pistes écartées pour l'accueil :**

| Piste | Pourquoi |
|---|---|
| Salle des miroirs (#106, #112) : éclats pendus à des fils qui reconstituent l'image de l'arme, tir sur les éclats, explosion sur JOUER | Ne collait pas à la direction artistique (#253). Code, assets (`assets/rbx/Menu`), outils Blender (`tools/menu/`) et rendus (`docs/ui/menu-miroirs/`) retirés, dans l'historique git avant #253 |
| Silhouette en contre-jour sur le parapet, personnage surfant sur la rampe, contre-plongée depuis le vide | Captures proposées en #253 ; l'utilisateur voulait un personnage de face, en grand, à hauteur d'homme |
| Tenue fusil du jeu (épaulé) vue de face | Le canon pointe vers la caméra et la crosse cache le buste |
| Garde du couteau du jeu vue de face | Avant-bras levé vers la caméra : on croit qu'il salue |

## Shop masqué (#744)

**Masqué depuis le 15/12/2026**, en attendant la caisse de saison (#730) : interrupteur
`EconomyRules.SHOP_ENABLED = false` (`src/shared/EconomyRules.luau`). Coupé, le menu n'a plus d'onglet SHOP (ARMES ·
INFOS · APPRENDRE · JOUER · RÉGLAGES · FEEDBACK), ni récompense du jour, ni « + GEMMES » (inaccessibles avec le shop).
Le solde en dollars en haut à droite et le « +N $ » de fin de manche restent visibles depuis #736 (interrupteur
`EARNING_ENABLED`, voir « Dollars ») ; les gemmes ne s'affichent nulle part. Les tenues restent masquées par leur
propre interrupteur (`InventoryRules.OUTFITS_ENABLED`, #704 : pas d'onglet TENUE). L'onglet EFFET de l'équipement
est masqué par `SHOP_ENABLED` (les effets viennent des caisses) : l'équipement n'a plus que 1 · SNIPER et 2 · COUTEAU.
Le code des écrans (`ShopScreen`,
`ShopScene`, `CreditPackWindow`, `DailyRewardBlock`, `OutfitShopPanel`) reste en place, construit mais jamais ouvert.
Réactiver : `SHOP_ENABLED = true` (côté serveur aussi, cf. `docs/economie.md`). Les sections ci-dessous décrivent les
écrans tels qu'ils reviendront.

## Shop : salle de présentation (#347)

**Validé par l'utilisateur sur planche (14/11/2026), construit dans Roblox** (`ShopScene`, `ShopScreen`,
`ShopCatalog`, onglet SHOP entre ARMES et INFOS). Le shop se fait en deux étapes : la présentation des caisses (ici),
puis l'ouverture (#332 : animation 3D d'après les packs d'Apex Legends,
repli sur le défilement de CS:GO). Référence d'esprit pour la présentation : le shop de The Finals (le shop a son
propre décor, pas une grille de cartes neutres), sans capture précise.

![Salle de présentation validée](ui/shop/B_salle_eclairee_ui.png)

- **Salle dédiée, hors de la map**, faite de la matière de Dizzy : sol en béton à joints, mur du fond en tôle
  nervurée à bande basse ocre, murs latéraux en tôle, poutres en bois au plafond.
- **La caisse choisie** sur un socle (deux palettes, plateau d'acier larmé à liseré ambre), au tiers droit de l'image ;
  un liseré ambré lumineux au sol l'entoure (plateau de jeu télévisé). À teinter plus orangé que l'ambre de l'interface :
  en lumière émise, `C.Accent` sort jaune vif.
- **Plus de contenu au mur (#424, choix de l'utilisateur le 16/11/2026)** : la caisse est seule dans la scène, le
  contenu est dans la colonne de l'interface (voir « Contenu d'une caisse (#424) »). Avant, un panneau de contreplaqué
  derrière la caisse portait une arme habillée par rareté : trois colonnes, donc trois skins par caisse au plus.
- **Le stock** : deux racks de caisses (montants sombres, longerons ambrés), un à droite contre le mur du fond (coupé
  par le cadre, il suggère qu'il y en a d'autres), un à gauche contre le mur latéral, dans la pénombre derrière le
  texte : sans lui la gauche faisait vide.
- **Lumière** : une suspension industrielle (cloche sombre émaillée os dedans, ampoule visible) au-dessus de la caisse,
  comme sur la planche (au-dessus du tableau de #347 à #424) ; le rack de droite en lumière plus froide, de face ;
  ambiance très basse, la gauche reste sombre pour l'interface.
- **Interface** : colonne de gauche sur fond de coin (cadre de l'écran d'équipement, objet à droite) : nom de la caisse,
  contenu (un skin par ligne avec sa vignette, rareté et chance), prix, ACHETER, caisse suivante. Esquisse en Arial Narrow pour juger la place, pas le
  style ; prix et monnaie non décidés (#347). Les coins clairs des caisses du rack de gauche passent derrière le texte :
  fond de coin ou flou à prévoir.
- Caméra : FOV vertical 40° comme l'accueil, à hauteur d'œil (5,2 studs), sujet au tiers droit.

**Vue d'ensemble (validée le 14/11/2026, `docs/ui/shop/planche_vue_ensemble.png`) :** toutes les caisses en vente
dans une **vitrine** à deux étages contre le mur de droite de la salle, hors du champ de la vue détail (la planche B
reste intacte). Au plus trois caisses par étage, réparties à parts égales entre les étages occupés, l'étage à hauteur
d'œil servi d'abord (quatre caisses : 2 + 2, une série par étage, #433 ; à 3 + 1 la caisse M9 · FILM restait seule en
bas, séparée de sa série) ; un étage vide est garni de caisses sans
marque (stock, pas en vente, pas d'étiquette : à deux caisses, la vitrine vide faisait magasin en rupture). Chaque
caisse en vente porte une étiquette os clipsée sur le longeron (nom et prix, « 500 CRÉDITS ») ; survol = étiquette en
rouge d'impact à texte os. Deux lampes chaudes au plafond éclairent la vitrine, éteintes dans la vue détail (la gauche
doit y rester sombre). Interface : « SHOP », « CAISSES », « n EN VENTE · UNE PAR SÉRIE DE SKINS », aide « CLIC · VOIR
LE CONTENU ET ACHETER ». Un clic sur une caisse fait glisser la caméra jusqu'au socle (0,9 s) ; dans la vue détail,
« ‹ SHOP » ramène à la vitrine, « ‹ CAISSE n / N › » passe à la voisine. ACHETER était en contour atténué avec
l'étiquette BIENTÔT jusqu'à #393 (voir « Achat d'une caisse »).

![Vue d'ensemble validée](ui/shop/vue_ensemble_ui.png)

- **Composition d'une caisse (choix de l'utilisateur, 17/11/2026) : 4 COMMUNS, 3 RARES, 2 EXCEPTIONNELS, 1 LÉGENDAIRE**
  (`perCrate` de `ShopCatalog.RARITIES`), et un skin n'est que dans une caisse. Une caisse qu'on ne peut pas remplir
  n'est pas en vente : ses skins attendent dans `ShopCatalog.RESERVE` (rareté gardée pour qui les possède déjà) jusqu'à
  ce qu'une arme en ait assez. En vente : trois caisses, une par arme et par série, dans l'ordre de la vitrine série 1
  (AWP puis M9) puis série 2 (`crate.awp.serie1`, `crate.m9.serie1`, `crate.awp.serie2`, nom « AWP · SÉRIE 1 », bande
  rouge pour l'AWP série 1, bleu-vert pour le M9, ocre laiton pour l'AWP série 2, #493), prix
  500 CRÉDITS par caisse, une ouverture = un seul skin de l'arme de la caisse, raretés (#554, choix dans
  `docs/economie.md` « Barème ») : COMMUN 72 %, RARE 20 %, EXCEPTIONNEL 6 %, LÉGENDAIRE 2 % (rouge vif 235/75/75), chacune
  partagée à parts égales entre ses skins (18 / 6,67 / 3 / 2 % par skin). Remboursement d'un doublon 20 / 40 / 70 / 100 %
  du prix. AWP :
  COMMUN MAQUIS, ÉPURE, TARTAN, BANCHE ; RARE MUE, ORAGE, CIRCUIT ; EXCEPTIONNEL BALISE, PAN ! ; LÉGENDAIRE TREMPE. M9 :
  COMMUN ART DÉCO, LEURRE, CHANTIER, CÉRAMIQUE ; RARE PATROUILLE, RELEVÉ, GUILLOCHÉ ; EXCEPTIONNEL ÉMAIL, RECUIT ;
  LÉGENDAIRE COUCHANT. AWP série 2 : COMMUN LOGOGRAMME, PARQUET, CANNAGE, TÔLE LARMÉE ; RARE CAPITON, VITRAIL, LAQUE ;
  EXCEPTIONNEL REMORQUEUR, MARQUETERIE (ex-VELOURS, #508) ; LÉGENDAIRE CISELURE. Réserve : M9 TOPO, HÔTE (communs), SPHINX (rare). Les caisses FILM (#433, « AWP · FILM » bande vert phosphore, « M9 · FILM » bande os)
  ont été vendues de #433 au 17/11/2026, complétées de skins de la série 1 : retirées, faute de skins hommage pour
  remplir la composition. Ouverture : 4e palier de couleur LÉGENDAIRE (paliers sur les bouffées de
  2,25 / 2,85 / 3,6 s, avant la tension) et tenue de la silhouette de 1,1 s, la plus longue. Le pochoir du couvercle est posé par le jeu, propre à chaque caisse (« S1-AWP », « FM-M9 », #434, `docs/assets.md`). Doublons possibles : le
  tirage suit les chances affichées même si le skin est déjà possédé ; un achat rembourse alors une part du prix
  (#393), l'ouverture de test ne donne rien de plus. Tout est dans `ShopCatalog`. L'étiquette de la vitrine (3,4 studs) tenait « AWP · SÉRIE 1 » + « 500 CRÉDITS »
  (vérifié en Studio avant #736) ; sous-titre de la vue d'ensemble « SKINS ET EFFETS DE TIR » (« UNE PAR ARME ET PAR SÉRIE » avant la caisse d'effets, #566). Depuis #391, le prix est le montant
  suivi de l'icône de sa monnaie, comme au solde du menu (#755 : liasse pour une caisse basique, gemme pour une
  premium, selon `ShopCatalog.currencyOf`) : sur l'étiquette, l'icône (32 px) remplace le nom de la monnaie, qui ne
  tiendrait plus ; dans la vue détail, montant puis icône (34 px, repeinte à chaque caisse), sans unité écrite. Le solde est en haut à
  droite de la barre du menu (voir « Dollars » et « Gemmes »).
- **Modèle de la caisse (validé le 14/11/2026, #332)** : caisse d'armes en bois (piste B de
  `docs/ui/shop/planche_caisses.png`) : planches, cadre et écharpe en Z, coins et moraillons en acier, poignées en
  corde, bande peinte de la collection sur l'avant et le dessus du couvercle, numéro au pochoir. Elle reprend le bois des
  palettes et des poutres de la salle et se détache sur la vitrine sombre. Modèle et publication : `docs/assets.md`
  (« Caisse du shop ») ; couleurs et matières dans `ShopScene` (`CRATE_LOOK`). Les caisses rangées (vitrine, racks)
  font 3,4 studs de large au lieu de 4 : poignées comprises, elles tiennent dans 3,7 studs, sans quoi deux voisines se
  chevauchaient. Les caisses de stock sans marque n'ont pas de bande.
- Pistes écartées pour la caisse (même planche) : A mallette en polymère (trop proche de la caisse en pièces d'avant),
  C coffre à munitions en tôle, D flight case (lisible, mais « matériel de tournée » plus que militaire).
- **Éclairage dans Roblox (Future, `LightingStyle = Realistic`, réglé dans Studio le 15/11/2026, #362) :** chaque
  SpotLight éclaire en cône et peut projeter des ombres, comme sur la planche EEVEE. Intensités absolues dans
  `ShopScene` (le gain commun de 0,6 du Voxel a disparu). `Lighting.Ambient` assombri pendant le shop change peu de
  chose : ce sont les lampes qui comptent. Fond de la colonne : dégradé horizontal sur toute la hauteur (comme la
  planche), le fond de coin de l'équipement ne fonçait que le bas.
  - **Suspension (#424)** : à l'aplomb de la caisse, lampe à l'ampoule, à ombres (`SUSPENSION_*`), tournée vers le bas
    (70°, portée 14). Hauteur (`LAMP_LIFT` 0,7) : à -1, l'ampoule restait en haut de l'image de l'ouverture et son
    éclat passait sous les onglets du menu ; plus haut, la cloche passe sous les onglets dans la vue détail. La cloche
    coupe la lumière au-dessus d'elle ; l'ampoule ne projette pas d'ombre (`CastShadow` coupé), sinon elle masquerait
    la lampe placée en son centre.
  - **Appoint de face** sur la caisse : cône de 35°, portée 11. À 50° et portée 30, il éclairait aussi tout le
    mur du fond et effaçait la tache de la suspension ; l'appoint du plafond (80°) a été retiré pour la même raison.
  - Historique du tableau (#358, #366, retiré en #424) : suspension en demi-sphère penchée vers le mur pour éclairer
    trois colonnes d'armes, appoint de face allumé pendant le gros plan (les skins métalliques ne prennent que la
    lumière venue de face), skins les plus sombres placés au milieu sous la lampe d'après leur luminance mesurée.
  - **Rack du fond**, lumière froide d'en haut vers le milieu du rack : plus basse et plus rasante, elle brûlait le bord
    d'un plateau d'acier larmé. Éteinte face à la vitrine (elle passerait sous le texte).
  - **Vitrine** : deux lampes à ombres (60°, portée 22) : l'étage du haut ombre celui du bas et une flaque éclaire le
    sol devant, comme sur la planche. Portée 22 au plus : à 30, elles éclairaient le rack du fond sous le texte.
  - Coût mesuré dans Studio (fenêtre 1291×607, qualité 10, 2 × 5 s par état) : suspension à ombres 11,7 et 12,0 ms GPU
    contre 11,6 et 12,0 sans ; vitrine 8,2 et 9,0 contre 8,0 et 8,5. Rien de mesurable, et ces lampes n'existent que
    dans le shop (salle retirée du workspace en partie).
- **Ce qui reste simulé :** le **cône sous l'ampoule** (`lightBeam`, deux rubans `Beam`, halo et cœur, `FaceCamera`,
  `LightEmission` 1, texturés par `beam_profile.png`, pas plus large que la cloche en haut, effacé au-dessus de la
  caisse) : Future ne dessine pas la lumière dans l'air, et sans lui on ne voit pas que la lumière part de la
  lampe. Piège toujours valable : le viewmodel du M9 a `CastShadow` coupé ; `revealWeapon` le fixe pour l'arme
  révélée. (L'ombre simulée des couteaux du tableau, `weapon_shadow.png`, est partie avec lui en #424.)
- **Retiré avec le passage à Future :** la trace sur le contreplaqué (`wall_wash.png`, un `SurfaceGui` derrière les
  armes) : la vraie tache de la suspension la remplace, et l'image non éclairée par le moteur ressortait devant les
  armes. L'image reste dans `tools/shop/make_light_textures.py` et en Decal, inutilisée.
- Historique Voxel (jusqu'au 15/11/2026) : chaque SpotLight s'étalait sur toute la pièce, sans cône ni ombre ; les
  armes et la caisse prenaient à peine la lumière des lampes. Piège toujours valable :
  **`SurfaceAppearance.EmissiveMaskContent` ne s'écrit pas depuis un script du jeu** (capacité Plugin) : un essai par
  le MCP marche (droits de plugin), le jeu lève une erreur et le shop ne se construit plus.
- Ombres rejetées : la projection depuis l'ampoule calculée à la main sous le Voxel (elle étirait les ombres jusque
  hors du tableau) ; une ombre ronde, ou plus basse et plus sombre (en gros plan, une tache détachée sous l'arme).
- Rejetés par l'utilisateur (15/11/2026, sous le Voxel) : **une tache ronde** centrée sur le tableau (elle éclairait
  plus haut que la cloche, impossible pour une lampe tournée vers le bas) ; **une trace forte** : l'image n'est pas
  éclairée par le moteur, plus claire que les armes devant elle, le fond ressortait et les armes semblaient collées
  par-dessus.
- Écartée tant que le tableau existait, reprise en #424 : **suspension au-dessus de la caisse**. Dans l'axe de la
  caméra, la lampe était devant les colonnes du milieu et de droite du tableau : tout cône qui en descendait voilait
  les armes. Sans tableau, la raison tombe ; en Future, la caisse prend bien sa lumière (vérifié en Studio).
- Piège : **des rubans ou disques sans texture empilés font des traits**, même à 8 rubans et 18 disques à 95 % de
  transparence (rejeté par l'utilisateur). Même règle que pour les fonds d'interface : une image de dégradé.
- Sur un `Beam`, la largeur de la texture suit la largeur du ruban et sa hauteur suit la longueur (haut de l'image sur
  `Attachment0`), vérifié en jeu avec `scrim_bord.png`.
- Piste écartée : vitrine contre le mur de gauche (à la place du rack de la planche B). Vue de face, elle remplissait
  l'image sans place pour le titre, et la vue détail perdait sa gauche sombre.

**Contenu d'une caisse (#424, choix de l'utilisateur le 16/11/2026) :** une caisse contient 10 skins (4 / 3 / 2 / 1
depuis le 17/11/2026) ; le
tableau au mur n'en montrait que trois (une colonne par rareté). Le contenu passe dans la colonne de la vue détail :
une ligne par skin, dans l'ordre des raretés puis du catalogue (`ShopCatalog.contents`) : barre de rareté, vignette de
l'arme habillée (`UIKit.weaponSilhouette` texturée, rendu des cartes de skin de l'écran ARMES, 128 × 30 px), nom,
rareté et chance du skin, remboursement d'un doublon. Lignes de 30 px : au plus 8 lignes visibles (`MAX_ROWS`), pour
qu'ACHETER et l'ouverture de test restent au-dessus du bas de l'écran ; au-delà la liste défile (`ScrollingFrame`,
barre de 3 px en couleur d'accent juste à droite de la colonne, hors des montants remboursés), remise en haut à chaque
caisse. Sous-titre « CAISSE · 10 SKINS · UN PAR OUVERTURE ».

- Vignette à 88 px de large : une AWP de profil, cinq fois plus longue que haute, n'y faisait que 15 px de haut et ses
  couleurs ne se lisaient pas ; 128 px.
- **Aperçu d'un skin (choix de l'utilisateur le 16/11/2026)** : survoler une ligne 0,2 s montre l'arme habillée en
  grand, au-dessus de la caisse, dans la salle (`ShopScene.preview`) : la caméra glisse (0,5 s) face à elle, l'arme sur
  45 % de la largeur, centrée à 66 % (à droite de la colonne), lampe de face allumée en fondu. La ligne montrée reste
  en avant, les autres atténuées. Un clic retient l'aperçu (fond os léger sur la ligne), un second clic le relâche ;
  aperçu retenu, glisser dans la salle tourne l'arme (0,5° par pixel, inclinaison de 35° au plus). Sans glissement
  depuis 2 s, l'arme se balance lentement de ±30° autour du profil. Aide en bas à droite : « SURVOL · VOIR UN APERÇU » (skin ou effet de tir, #566),
  « CLIC · LE GARDER », « GLISSER · LE TOURNER ». L'aperçu se retire au changement de caisse ou de vue et dès une
  demande d'achat (l'ouverture part du plan détail).
- **Aperçu d'un effet de tir (#575, choix de l'utilisateur le 18/11/2026)** : survoler un effet (ligne du shop, carte de
  l'onglet EFFET de l'équipement) lance une démonstration jouée par le moteur sur la map, à la place de l'AWP qui tirait
  dans la salle ou dans les mains du personnage de l'accueil (« on ne se rend pas vraiment compte »). Boucle de deux plans
  montés cut (`EffectStageRules`) : le tir vu par le tireur (viewmodel de l'AWP dans son skin équipé, bras de sa tenue,
  FOV du jeu), puis le même tir vu de côté, comme le voient les autres joueurs (tireur dans la tenue équipée, cible
  debout à 35 studs). Stand de Dizzy : toit au-dessus de la cour des rampes, tir vers le nord entre les hangars ; plan
  de côté depuis l'ouest du toit, le tir va de gauche à droite et tireur et cible tiennent dans la moitié droite de
  l'image (la colonne de l'interface tient la gauche ; cadré dans Studio, les pièces plus au sud masquent la vue). Les
  vignettes restent l'AWP du skin associé (à remplacer plus tard). Pas de son : un tir toutes les 2,3 s dans le shop
  serait pénible.
  - Pistes écartées : une vraie vidéo (`VideoFrame`) : 2 000 Robux par envoi, compte vérifié, à refaire et repayer à
    chaque retouche d'un effet ; une démo dans un `ViewportFrame` : il n'affiche ni Beams ni particules ni lumières, donc
    aucun effet. La démonstration prend donc la caméra : `MenuScene` et `ShopScene` lâchent la leur tant que
    `EffectStage.isShowing()` (et le shop rend l'ambiance du jeu, sa salle fermée l'assombrit).
  - Piège : un `WeaponThirdPersonView` remet à 0 le `LocalTransparencyModifier` de toute arme 3P taguée à chaque
    image : pour cacher le tireur en 1re personne, il est rangé 500 studs sous la scène, pas rendu transparent.
  - Juger un effet en capture : voir `docs/assets.md` « Juger un effet du menu en capture » (copie figée des Beams du
    prochain tir, ou des pièces de `workspace.PanBurst`).
- **Rotation au doigt et à la manette (#469)** : même glisser au doigt (position du toucher, un seul toucher suivi, même
  0,5° par pixel ; un toucher sans glissement ne tourne rien et `processed` laisse les boutons à l'interface) et stick
  droit (`Thumbstick2`, zone morte et courbe de `GamepadRules.lookRate`, un tour en 1,5 s à fond). Règles pures dans
  `MenuSceneRules.dragSpin` / `stickSpin` (spec Lune). Le shop s'ouvre depuis le menu, où `FPSCamera` est arrêtée (`FPSCamera.stop`) : le stick ne fait rien d'autre. Le toucher ne choisit pas de caisse en vue d'ensemble (le survol suit la souris).
- Pistes écartées pour l'aperçu : un grand aperçu 2D dans l'interface (`ViewportFrame`, comme l'écran ARMES) éclaire
  mal les métaux, le skin y paraît plus terne qu'en jeu ; un mode d'inspection plein écran, plus long à faire et hors
  du décor du shop.
- Pièges de l'aperçu : à 3,6 studs au-dessus du socle, le couvercle de la caisse, éclairé de près, prenait le tiers bas
  du gros plan (4,8). **Décaler la caméra, pas la tourner**, pour poser l'arme à droite (`MenuSceneRules.closeUp`,
  #358) : tournée, la perspective repoussait le bout de l'arme au bord de l'image. Un tour complet automatique montrait
  l'arme par la tranche : balancement plutôt que rotation. Les skins métalliques ne prennent que la lumière venue de
  face : sans la lampe de face, l'AWP Couchant restait presque noire en gros plan (#358).
- **Sens de l'arme (#429, choix de l'utilisateur le 16/11/2026) : pointe ou bouche à droite partout**, même face dans
  les vignettes, les cartes de l'écran ARMES, la barre d'armes, l'aperçu et la révélation. Tous passent par
  `WeaponProfile` (repère X pointe, Y haut, Z face montrée), avec une référence par viewmodel (`REFERENCES` : pièce,
  direction de la pointe et du haut dans son repère). Piège : la boîte d'un `Model` créé par script prend les axes de
  sa **première pièce** (pas ceux du monde), et trier ses axes par longueur ne dit rien du sens : la vignette (caméra
  posée par `lookAt`) et l'aperçu (`CFrame.fromMatrix` sur l'axe long) tournaient l'arme de 180° l'une par rapport à
  l'autre dès que les axes triés formaient un repère indirect, ce qui était le cas du M9 **et** de l'AWP (vignettes AWP
  bouche à gauche jusqu'à #429, l'issue disait le contraire : mesurer avant de croire). **Chaque viewmodel doit avoir
  sa référence** (#444) : `tools/rbxm/verify_place.luau` fait échouer la CI si un viewmodel n'en a pas, ou si sa pièce
  n'est pas une MeshPart visible enfant direct (seules celles-là sont clonées par les rendus). Ajouter une arme =
  ajouter sa ligne. Sans Studio, la référence se déduit du script Blender de l'arme : dans les meshes exportés par
  `tools/export_mesh_fbx.py`, Roblox = (x, z, -y) Blender (ancien Ka-Bar, retiré en #703 : pointe +Y et dos +Z dans `build_knife.py`, donc
  pointe -Z et haut +Y de Handle, repère gardé par le Karambit), à recouper avec la position des pièces relevée dans la place (`rojo build`, Lune).

Cotes (studs) et placement : `tools/shop/board.py` (scène B, vues d'ensemble V2, V2n, V6 ; `sheet.py <sortie> ensemble
<dossier>` pour la planche), rendu par `tools/map/render_dizzy.py` (commandes en tête
du script). Une salle fermée se rend en EEVEE avec `DIZZY_AMBIENT=0.12` : à l'ambiance par défaut du crépuscule, la
lumière bleutée baignait toute la salle et écrasait les lampes. Rendu éclairé : ~6 s par vue (petite scène).

**Pistes écartées (planche `docs/ui/shop/planche_shop.png`) :**

| Piste | Pourquoi |
|---|---|
| A : rack de caisses contre le mur en tôle de la zone de stockage de Dizzy, caisse choisie sortie sur une palette | Le stock a plu (repris dans la salle), mais la zone fait entrepôt plus que vitrine |
| C : caisse posée aux pieds du personnage de l'accueil | La caisse cache le personnage, le décor ne dit rien du shop |
| Projecteurs de chantier sur trépied tournés vers la caisse | Retirés par l'utilisateur : leur orientation ne justifiait pas la lumière, têtes blanches face à la caméra ; remplacés par la suspension |

## Ouverture d'une caisse (#332)

**Validée par l'utilisateur le 15/11/2026 sur vidéo côte à côte** (`tools/anim/side_by_side.py`, Apex à gauche, jeu
à droite). Dans la vue détail, ACHETER (ou l'ouverture de test) demande le tirage au serveur (`CrateService`), puis la scène joue l'ouverture sur
le socle ; la colonne de l'interface disparaît, puis la révélation affiche « OBTENU », l'arme et le skin, la rareté dans
sa couleur et « CLIC · CONTINUER ». Un clic pendant l'ouverture saute à la révélation ; après, il ramène à la vue
détail (caisse refaite).

- **Référence** : les ouvertures de packs d'Apex Legends (`references/anim/apex-packs-toutes-raretes.mp4`, repères dans
  `docs/animations.md`). Chronologie, temps relevés et retours de l'utilisateur en tête de `CrateOpeningRules` (règles
  pures, testées) ; effets dans `CrateOpening` ; caméra, salle et clic dans `ShopScene` (`playOpening`).
- **Déroulé** (exceptionnel, ~6,7 s jusqu'à la révélation) : la caméra avance vers la caisse ; charge étirée ×1,5 par
  rapport à Apex (4,5 s), caisse qui tremble, bouffées de lumière qui jaillissent **par la fente entre le corps et le
  couvercle** ; montée de couleur blanc → bleu (2,85 s) → violet (3,6 s), arrêtée à la rareté tirée ; tension (secousses
  doublées, caisse soulevée de 0,3 stud, fente saturée) puis 0,15 s d'arrêt ; explosion, couvercle qui saute et retombe
  à l'envers derrière le socle ; colonne qui grandit depuis la caisse, braises, silhouette de l'arme en lumière unie qui
  s'élève en 1 s en tournant de trois quarts au profil, tenue 0,3 / 0,5 / 0,7 s selon la rareté ; éclair, arme habillée.
- **Rejeté par l'utilisateur** : la charge à la vitesse d'Apex (3 s, la montée de couleur ne se lisait pas) ; des rayons
  qui sortent par le dessus de la caisse fermée (« la lumière traverse le couvercle, c'est illogique ») ; la couleur de
  la rareté dès le début de la charge (pas de suspense) ; la montée de couleur pendant la silhouette (il la voulait
  pendant la charge, caisse qui tremble) ; une fin trop sèche face à la charge (colonne en une image, silhouette qui
  jaillit en 0,12 s).
- **Pièges** :
  - Salle éclairée = le décor (le tableau et ses armes, jusqu'à #424) concurrence l'arme révélée : les lampes de la salle descendent à 15 %
    pendant l'ouverture (la lumière vient de la caisse, comme chez Apex). Arme révélée à contre-jour : lampe de face
    allumée à la révélation.
  - La pièce `Interior` du modèle est un bloc plein jusqu'au couvercle : en néon, la caisse ouverte faisait une dalle de
    couleur. Elle disparaît au départ du couvercle et un fond lumineux au ras du dessous montre une caisse creuse.
    Fermée, elle sert de lueur dans la fente ; la lampe intérieure projette des ombres, sa lumière ne sort donc que par
    la fente et les jours entre les planches (et dessine une traînée sur le mur).
  - Le néon sature en blanc : intérieur assombri (×0,55), silhouette et nappes de la fente dans la couleur presque pure,
    sinon la montée de couleur ne se voit pas.
  - Deux tours complets de l'arme montraient la silhouette par la tranche (une tache) : elle tourne de -70° au profil.
  - Éclair de l'explosion trop fort (PointLight 10) : le tableau (retiré en #424) brûlait en blanc ; 6.
  - Couvercle en 0,6 s : il restait dressé derrière la colonne ; 0,4 s.
- **Vérifier dans Studio** (debug, Studio seulement, attributs du joueur en contexte Client) : `DebugCrateOpening =
  "crate:N"` montre la caisse N (shop ouvert), `"skin.awp.trempe|legendary"` joue l'ouverture sans le serveur (rien
  n'est gagné), `"skin.awp.impact|rare|200"` la joue comme un doublon remboursé de 200 (révélation DOUBLON, #393) ;
  `DebugCrateOpeningTime = t` fige l'ouverture au temps `t` (poses à capturer), nil la relâche. La vidéo
  se fait en temps réel avec `tools/anim/record_window.py` (`docs/animations.md`). Le message
  `ContentId: rbxassetid://86578020001310 failed … do_not_fallback_to_baseline` (texture des faisceaux, image publiée le
  2026-11-14) a été vu dans les premiers jours ; le 2026-11-16, l'image se charge (`PreloadAsync` : `Success`) et le
  message ne revient plus. Même famille que les TexturePacks pas encore traités de #438 (`docs/architecture.md`) : un
  asset tout juste publié peut échouer ainsi un temps, cause exacte pour cette image non établie.

## Achat d'une caisse (#393)

Règles serveur : `docs/architecture.md`, « Achat d'une caisse ». Dans la vue détail (`ShopScreen`) :

- **Contenu** : en-têtes os atténués « CHANCE » (au-dessus de la colonne des raretés) et « SI DOUBLON » (calé à
  droite), 16 px. Chaque ligne : skin, rareté et chance en pour cent (`ShopCatalog.chances`, total exactement 100 %,
  « 1,07 % » s'il le faut), puis dollars rendus pour un doublon de cette rareté, suivis de la liasse (24 px, #755) (part d'une caisse basique, #736). Visible avant l'achat
  (règle Roblox des objets aléatoires payants).
- **ACHETER** : contour os, survol en rouge d'impact, comme l'ancien OUVRIR. Pendant la demande : « ACHAT… », contour
  atténué, pas de second clic, « ‹ SHOP » et les flèches de la caisse voisine figés (l'ouverture se joue sur le socle de
  la caisse payée). Tout le contenu possédé : contour atténué, étiquette « TOUT OBTENU » à cheval sur le coin (la place
  de l'ancienne BIENTÔT). Le solde insuffisant n'est pas anticipé : le serveur répond, le message s'affiche.
- **Refus et échecs** : étiquette rouge d'impact à texte os sous ACHETER, 3 s (« CRÉDITS INSUFFISANTS », « ACHAT
  IMPOSSIBLE · RÉESSAIE PLUS TARD », « TOUT OBTENU », « INVENTAIRE EN CHARGEMENT »…). Sous les actions, elle ne cache
  plus les flèches de la caisse voisine (l'ancienne étiquette d'OUVRIR se posait à droite du bouton). Pas de « rien
  n'est débité » : une écriture passée dont la vérification échoue rend aussi `failed` (limite de `transact`). Achat
  passé mais scène impossible : même étiquette en ambre (« OBTENU », « DOUBLON · +200 CRÉDITS »).
- **Révélation d'un doublon** (`added` = false) : la ligne « OBTENU » devient « DOUBLON · +N CRÉDITS » en ambre (achat),
  « DOUBLON » seul pour l'ouverture de test ; skin et rareté inchangés. La scène d'ouverture est celle de #332.
- Shop fermé (autre onglet) pendant l'achat (#400) : la réponse **réussie** est gardée (`pendingPurchase`) et jouée une
  seule fois au retour sur le shop (caisse payée ouverte, scène, révélation ou « DOUBLON · +N »), puis effacée. Un refus
  ou une ouverture de test ne sont pas gardés. Les onglets ne sont pas figés (`MainMenu` hors de ce périmètre).
- **Achat rejoué** (réponse perdue, écrit par un essai signalé en échec) : le serveur ne sait pas qui a ajouté le skin
  s'il n'était pas possédé avant (autre serveur). Réponse `replayed = true` sans `added` : en-tête neutre « ACHAT
  ÉCRIT », ni OBTENU ni DOUBLON ; skin et rareté s'affichent. Possédé avant l'achat : doublon certain, « DOUBLON ·
  +N ». Relire l'enregistrement ne départage pas : le skin y est dans les deux cas.
- **Joueur restreint** (objets aléatoires payants, #395, `docs/economie.md`) : ACHETER en contour atténué, étiquette os
  atténué « INDISPONIBLE DANS TA RÉGION » à cheval sur le coin gauche du bouton (plus longue que lui, elle déborderait à
  gauche de l'écran depuis le coin droit) ; le contenu et ses chances restent visibles. Restriction pas encore connue :
  ACHETER reste ouvert, le serveur répond `region` s'il le faut.
- **Ouverture de test** (admin et Studio) : « OUVERTURE DE TEST · GRATUITE », texte os atténué 16 px sous ACHETER ;
  OUVRIR ne remplace plus ACHETER. Pour tester l'achat avec le compte propriétaire (admin, donc TOUT OBTENU), poser
  `DebugInventory = "default"` (contexte serveur) ; `DebugDollars` et `DebugGems` donnent des dollars et des gemmes ; `DebugDailyReward = true` (contexte serveur) remet la
  récompense du jour à récupérer (#758).

## Portant des tenues (#543)

**Planche validée par l'utilisateur le 18/11/2026, construit dans Roblox** (`OutfitRack`, `ShopScene`, `ShopScreen`,
`OutfitShopPanel`). Les tenues de personnage (#521) s'achètent au shop sur un portant à vêtements (référence de
l'utilisateur : portant métallique blanc, montants perforés, deux barres). Achat côté serveur : remote `BuyOutfit`
(`docs/architecture.md` « Achat d'une tenue »). Choix de l'utilisateur sur les trois planches
(`worktrees/.briefs/csgo-feature-543-portant-tenues_planche_*.png`, hors dépôt) :

- **Présentation : sur cintre (A).** Haut (torse et bras) sur la barre du haut, bas (bassin et jambes) sur celle du
  bas, de trois quarts (145°) ; la tenue survolée sort du rang de face (176°, avancée de 1,9 stud, `OutfitRackRules.pose`)
  et son étiquette passe en rouge d'impact. Pièces ajoutées d'une tenue (épaulières, col, tablier de DÉMINEUR) pendues
  avec la moitié qui les porte ; pas de tête au portant. Écartés : buste (ni bras ni jambes, 6 tenues au plus),
  personnage complet (mannequins qui se cachent, 6 au plus).
- **Emplacement : P1**, contre le mur de gauche à l'avant de la salle, face à la vitrine (2,9 studs du mur). Le portant
  est hors du champ de la vue détail des caisses, inchangée. Onglets **CAISSES / TENUES** sous le titre de la vue
  d'ensemble (onglet affiché en boîte ambre) : la caméra se retourne de la vitrine au portant en glissant. Titre
  « TENUES », « n EN VENTE · ACHAT DIRECT, SANS TIRAGE », aide « CLIC · VOIR LA TENUE ET ACHETER ». Écartés : P2 (blanc
  derrière la caisse et sous le texte), P3 (deuxième sujet à côté de la caisse).
- **Vue détail : personnage sur le socle**, à la place de la caisse, de trois quarts (208°), sous la suspension
  remontée de 2 studs (`OUTFIT_LAMP_LIFT`, redescend pour les caisses), lampe de face (les tenues métalliques ne prennent
  que la lumière de face). Colonne : « ‹ SHOP » (retour au portant), nom, « TENUE DE PERSONNAGE » et la rareté en boîte
  de sa couleur, deux lignes de description (`description` du catalogue, traduite), « S'ÉQUIPE DANS ÉQUIPEMENT ·
  TENUE », prix, ACHETER (contour os comme les caisses, « ACHAT… » pendant la demande, refus sous le bouton, « ACHETÉE ·
  À ÉQUIPER DANS ÉQUIPEMENT » en ambre), « ‹ TENUE n / N › » ; tenue possédée : **POSSÉDÉE** pleine en rouge d'impact à
  la place d'ACHETER, sans clic. Glisser (ou stick droit) tourne le personnage, balancement lent sinon, comme l'aperçu
  d'un skin. Écartée : la variante gros plan.
- **Rang** (`OutfitRackRules.slots`) : 6 cintres par barre au moins, tenues au milieu dans l'ordre du catalogue (prix
  puis nom), cintres vides de part et d'autre (comme le stock sans marque de la vitrine : un portant à moitié vide fait
  magasin en rupture) ; au-delà de 6 tenues, les cintres se serrent. Étiquette os sur la traverse du haut : nom, prix
  et gemme, ou POSSÉDÉE.
- **Réglé dans Studio** : cadre blanc en plastique lisse (en métal, il sortait gris foncé sous les lampes) ; deux
  lampes au plafond devant le portant, 2,4 et 75° (celles de la vitrine, 1,3 et 60°, laissaient montants et cadre dans
  l'ombre), allumées face au portant seulement.
- Debug Studio (contexte Client, shop ouvert) : `DebugCrateOpening = "outfits"` montre le portant, `"outfit:N"` la vue
  détail de la tenue N. Pour tester l'achat avec le compte propriétaire (admin : toutes les tenues), `DebugInventory =
  "default"` (contexte Server).
- Piège : dans une fenêtre plus large que 16:9 (FOV adapté, `Rules.fitFov`), la cloche remontée passe sous les onglets
  du menu dans la vue détail d'une tenue ; en 16:9 elle reste en dessous (planche).

Planche (Workbench, quelques secondes par vue ; tout est piloté par la liste `OUTFITS` du script) :

```bash
uv run tools/shop/outfit_rig_obj.py <rig>      # meshs du rig R15 en OBJ (cache de r15_bake, sans clé s'ils y sont)
blender -b --factory-startup --python tools/shop/outfit_rack_board.py -- <rig> <rendus> [vue ...]
python -I tools/shop/outfit_sheet.py <rendus> <planches> [préfixe]
```

- Salle reconstruite d'après les cotes de `ShopScene` (pas de `board.py` : la salle a changé depuis, #424) et vraie
  caisse de `crate_model.py`, convertie du repère Blender au repère Roblox.
- Pièges du script : un mesh créé par `bmesh` sans calque d'UV sort **blanc** en Workbench « texture » (l'image n'est pas
  lue) ; après un script qui pose `location` (crate_model.py via `runpy`), `matrix_world` reste l'identité tant que
  `view_layer.update()` n'a pas été appelé (toutes les pièces de la caisse au même point).
- Mesures : le personnage fait 8,3 studs (pieds à -4,77, haut de la tête à 3,37 sous la racine) et 6,4 de large bras
  compris. Debout sur le socle, sa tête arrive à 0,6 stud de la cloche de la suspension (`LAMP_LIFT` 0,7) : la planche
  remonte la cloche de 2 studs.

## Dollars (#736, icône #752 ; jeton des crédits de #391)

Monnaie gagnée en jouant (règles : `docs/economie.md`, « Deux monnaies » ; sauvegarde : `docs/architecture.md`,
« Monnaies »). Les gemmes ont leur solde au menu depuis #755 (ci-dessous). Achat des caisses : « Achat d'une caisse
(#393) ».

- **Icône des dollars** (#752, choisie par l'utilisateur le 15/12/2026) : liasse de billets verte vue de 3/4, ceinturée
  d'orange, liseré sombre, **après** le montant en os (ordre français), à **36 px** de côté (montant en 24 ou 26 px : à
  26, l'utilisateur la trouvait trop petite). Image du Creator Store utilisée telle quelle, rien de publié : Decal
  92551349837161 « dinheiro » (emanuel14480), image 99926930625580 (`WalletRules.DOLLAR_ICON`, id de l'image retrouvé
  par l'Asset Delivery API, cf. `docs/assets.md`), posée par `UIKit.dollarIcon` (ombre noire décalée de 2 px, même
  code que le jeton). Si l'image disparaît du Creator Store (retirée, modérée), la republier en Decal du créateur de
  l'expérience. Plus de jeton en laiton dans l'interface depuis #755 (voir « Gemmes »).
- Pistes écartées (#752) :
  - « $ » ambré typographique (#736, `UIKit.dollarSign`) : l'utilisateur voulait « un dessin de stack de billets ou
    quelque chose du genre plutôt que juste un dollar ».
  - Liasse générée par script (`make_dollar_icon.py`, Pillow, dans l'esprit du jeton) en trois variantes : éventail
    vert, pile de 3/4 à bande ambrée, liasse kaki ceinturée de laiton. Jugées « pas ouf » : pas assez de couleurs,
    trop petites. La référence de l'utilisateur : icônes de jeu mobile brillantes, liasse vert vif à bande crème.
  - Billets os à encre sépia (tons de la DA) : à 26 px, ils se lisaient « domino » puis « livre ouvert » ; le vert fait
    l'argent.
  - Le Creator Store a des dizaines de liasses de ce style (recherche « cash icon », « money stack », Decals) : le
    chercher avant de dessiner une icône d'objet courant.

- **Jeton retiré (#755)** : le jeton en laiton frappé d'un réticule (choisi le 15/11/2026 pour les crédits de #391) a
  disparu de l'interface, remplacé par la liasse (dollars) et la gemme. `WalletRules.ICON` et `UIKit.creditIcon` sont
  supprimés ; `tools/ui/make_credit_icon.py` et `assets/ui/credits/jeton_credit.png` restent, sans usage. Pistes écartées
  à l'époque : douille seule (se lit « munitions »), plaque d'identité, « C » barré.
- **Solde** : en haut à droite de la barre du menu, à hauteur des onglets, sur toutes les pages (dans `MenuTabs`, donc
  au-dessus du shop) : montant en os à ombre (Oswald gras 24 px) puis l'icône des dollars (36 px), chiffres groupés par trois
  (`WalletRules.format`), « — » tant que le solde n'est pas chargé. Rien dans le HUD en partie (#394 : les gains se
  lisent à la fin de la manche, pas pendant). Les gemmes suivent sur la même ligne (voir « Gemmes »).
- **Fin de manche (#394, #736)** : sous la dernière ligne du classement de l'écran de fin, centrés : « +N » en os à ombre
  (Oswald gras 26 px) puis l'icône des dollars (36 px ; rangée de 36 px de haut, attribut `RoundDollars`). Rien si la
  manche n'a rien rapporté, ou si le solde
  ne peut pas changer. Plus de « GAINS DU JOUR » ni de « PLAFOND DU JOUR ATTEINT » (plus de plafond par jour, #736).
- **Prix du shop** : voir « Shop : salle de présentation ».

## Gemmes (#755)

Monnaie payante (Robux, `docs/economie.md`) : le socle (`WalletRules`, `WalletStore`, `LocalWallet`) vient de #736, #755
l'a rendue visible.

- **Icône** (choisie par l'utilisateur le 16/12/2026) : diamant bleu facetté à contour sombre, vue de 3/4, même style que
  la liasse. Creator Store, Decal 120462456764736 « Diamond Icon » (hrabren89, domaine public), image
  `WalletRules.GEM_ICON` (70960725607923), utilisée telle quelle, rien de publié. Posée par `UIKit.gemIcon` (ombre noire
  décalée de 2 px). Secours si elle disparaît du Creator Store : Decals 136381410613643 (gemme violette à contour),
  82727604000705 (diamant cyan), 101741244912614 (diamant violet), aimées aussi par l'utilisateur.
- **Solde** : sur la ligne des dollars, après eux : « 25 000 [liasse]   120 [gemme] », icône de 36 px, 20 px d'écart
  en plus des 8 px de la ligne ; visible même à 0, « — » tant que l'attribut `Gems` n'est pas posé ; suit le
  changement sans animation. Affichage seul : pas cliquable (les packs Robux reviendront avec le shop, #730).
- **Prix** : toujours le montant puis l'icône de sa monnaie, comme au solde (« 100 [gemme] », « 4 000 [liasse] »).
  `WalletRules.ICONS[monnaie]` donne l'image de chaque monnaie, `UIKit.currencyIcon` / `setCurrencyIcon` la
  posent (la vue détail d'une caisse repeint la sienne selon `ShopCatalog.currencyOf`). Plus de mot « $ » ni
  « GEMMES » : caisse basique = liasse, premium = gemme (étiquettes 3D de la vitrine, vue détail), tenues = gemme
  (portant, vue détail), pack de gemmes = gemme au-dessus du montant, remboursement d'un doublon = liasse.
- Debug Studio : `DebugGems` (contexte serveur, comme `DebugDollars`) pose un solde de gemmes de session.

## Récompense du jour (#616)

Règles : `docs/economie.md`. `src/client/ui/DailyRewardBlock.luau`, construit par `MainMenu` dans `MenuTabs`.

- **Place (choix de l'utilisateur, 29/11/2026)** : bloc compact sous le solde, aligné à droite, sur toutes les pages du
  menu (y = 68) ; au shop, sous « + GEMMES » (y = 148). Piste écartée : fenêtre centrée
  à la première arrivée du jour (plus visible, mais interrompt le joueur à chaque connexion).
- **Contenu** : « RÉCOMPENSE DU JOUR » en libellé ambré ; dessous, « +N » (`DailyRewardRules.AMOUNT`, en dollars depuis
  #736) en os à ombre (Oswald gras 22 px), la liasse des dollars (28 px, #753 : à 22 px le détail des billets se
  perdait) et RÉCUPÉRER dans un contour os de 2 px (124 x 34, Oswald gras 18 px, texte en rouge d'impact au survol : le
  bouton « + GEMMES » du shop). Récupérée : « PROCHAINE DANS 9 H 12 » (« 12 MIN » sous l'heure) en os à ombre,
  repeint toutes les 20 s. Refus : une ligne en rouge d'impact 3 s (« DÉJÀ RÉCUPÉRÉE », « SOLDE EN CHARGEMENT »,
  « RÉESSAIE PLUS TARD »). Masqué tant que l'attribut `DailyReward` n'est pas posé (solde pas chargé).
- **Au clic** : bouton atténué pendant l'écriture ; le solde affiché est figé (l'attribut `Dollars` arrive avant la
  réponse du serveur), puis 8 liasses (28 px) partent de celle du bloc en arc (0,55 s chacune, 0,06 s d'écart) jusqu'à la
  liasse du solde, qui bat à chaque arrivée (`Motion.Pop`) ; dès le premier, le montant compte jusqu'au nouveau solde (0,6 s).

## Packs de gemmes (#395, #736)

Achat de gemmes en Robux (règles : `docs/economie.md`). Sur la page SHOP seulement (masquée) :

- **« + GEMMES »** en haut à droite, sous le solde (y = 100, contour os 2 px, Oswald gras 18 px, survol en
  rouge d'impact comme ACHETER, en plus petit). Montré à un joueur **connu** comme non restreint (attribut
  `PaidRandomRestricted` = false), sur la vitrine ou la vue détail, pas pendant une ouverture ; hors de Studio,
  seulement une fois les vrais ids des produits collés (`GemPacks.isReady`).
- **Fenêtre** (`CreditPackWindow`, gabarit des écrans secondaires `MenuPage` : bloc centré sur un voile, sans panneau,
  sous la barre du menu dont le solde reste visible) : titre « PACKS DE GEMMES », quatre packs côte à côte (#555,
  colonnes de 180 px espacées de 20 dans les 780 px du bloc ; gemme 56 px, montant Oswald gras 52 px (plus de mot « GEMMES », #755), prix « 99 R$ » dans un contour os comme ACHETER), une ligne atténuée
  « PAIEMENT EN ROBUX · LES GEMMES ARRIVENT DÈS QUE ROBLOX CONFIRME L'ACHAT », RETOUR en bas au centre. Pendant
  qu'elle est ouverte, la colonne du shop et l'aide de la vitrine sont masquées (elles chevaucheraient le bloc ou
  parleraient de caisses inertes) et la salle ne réagit plus à la souris (`ShopScene.setInteractive`). Un voile plein
  écran (`Scrim`, 0,35) passe sous le voile central : sans lui, les étiquettes claires de la vitrine ressortaient sur
  les côtés et concurrençaient les packs (vu dans Studio). Un clic sur un prix : le serveur ouvre le prompt de Roblox ; un refus s'affiche
  sous les packs (étiquette rouge d'impact, 3 s), les gemmes reçues en ambre (« +100 GEMMES »).
- Le prix en Robux s'écrit « R$ » : pas d'icône Robux dans les polices de l'interface.

## Écran de chargement (#480)

Mêmes volets que « DÉPLOIEMENT » (`Transition`) : fond os (`Bone`, #772 étape 3 : `docs/ui/refonte/ecrans/Chargement.png`),
libellé Oswald gras en Display 64 x 1,49 (`Ground`), et dessous un curseur de 56 px qui va et vient sur un trait de 200 x 3
(cotes partagées : `LoadingRules.LAYOUT`) (pas de barre ni de pourcentage : la progression de Roblox avance mal,
bloquée puis par sauts). Code : `src/first/` (`ReplicatedFirst`), cf. `docs/architecture.md`.

- **Lancement (« CHARGEMENT ») :** affiché à la première image à la place de l'écran de Roblox, levé (volets qui
  s'ouvrent) quand le jeu est chargé et la scène du menu construite et préchargée (`MenuScene.isReady`,
  `ContentProvider:PreloadAsync` de la copie de la map et du personnage), au moins 0,8 s pour ne pas clignoter, au plus
  30 s quoi qu'il arrive. Dans un playtest Studio, levé avant 2,5 s.
- **Téléportation (« ENTRAÎNEMENT » / « RETOUR EN PARTIE ») :** `TrainingClient` confie une copie de l'écran à Roblox
  (`TeleportService:SetTeleportGui`) avant la demande, ferme les volets quand le serveur répond `teleporting`, les
  rouvre sur `failed` (ou 30 s sans départ). À l'arrivée, `Loading.client` remontre l'écran fermé avec le libellé lu dans
  les données de téléportation (`{ training = boolean }`), à la place du gui de Roblox. Ne se vérifie que dans le jeu
  publié.
- **Arrivée sur l'entraînement :** le client demande tout de suite l'apparition ; sous l'écran de chargement,
  `Transition.close` ferme ses volets d'un coup, puis l'écran se retire sans animation (`uncover(true)`) : on passe de
  « ENTRAÎNEMENT » à « DÉPLOIEMENT » sans rien voir glisser. Piège : la scène du menu n'y est jamais finie (le menu se
  referme aussitôt), l'écran se lève donc aussi dès que le client a quitté le menu ; sans ça, il restait 30 s.
- **Shop :** pas de volets, un voile noir (`RoomVeil` de `ShopScreen`) sous l'interface, plein écran : 0,3 s noir puis
  fondu de 0,45 s, la salle « s'allume » au lieu d'apparaître pendant que l'éclairage Future s'installe. Durées
  choisies à l'œil, temps d'installation de l'éclairage non mesuré.

## Langue : français / anglais (#518)

Réglage « Langue » en tête de l'onglet GÉNÉRAL (FRANÇAIS / ENGLISH, chaque nom écrit dans sa langue), gardé par
RÉTABLIR. GÉNÉRAL est le premier onglet, ouvert par défaut : il reçoit les réglages qui ne sont ni des contrôles, ni du
son, ni de l'affichage (Langue, Conseils, Démo d'entraînement ; choix de l'utilisateur, la langue dans GRAPHISMES
n'était pas logique).
Sans choix du joueur (`PlayerSettings.language` nil) : langue du compte Roblox (`LocalizationService.RobloxLocaleId`,
français si « fr… », anglais sinon). Changer de langue bascule tous les écrans tout de suite, sans relancer.

- **Le texte français est la clé.** Le code garde ses libellés en français ; `src/shared/Locale/en/<Domaine>.luau`
  donne leur anglais (une table par domaine d'écrans). Paramètres en `{nom}` : `Locale.t("ARME {n}", { n = 1 })`,
  jamais de concaténation ni de `string.format("%s")` dans un texte affiché (l'anglais doit pouvoir réordonner).
- **Poser un texte :** un `Text` / `PlaceholderText` donné en français à `UIKit.create` (donc `UIKit.text`, `button`,
  `shadowedText`, `MenuShot`, `MenuPage`) est traduit et suit la langue, paramètres dans la prop `TextArgs`. Après la
  création : `Locale.apply(label, fr, args)` (suit la langue), `Locale.bind(label, fonction)` pour un texte composé,
  `Locale.onChanged` pour recomposer une liste ou du RichText. `Locale.t` seul ne suit pas un changement de langue :
  seulement pour un texte réécrit à chaque image.
- **Piège :** ne jamais passer à `UIKit.create`/`Locale.apply` un texte déjà traduit (`Locale.t`) : la clé devient
  l'anglais et le texte ne revient plus au français. Les règles pures (`*Rules`) renvoient le gabarit français et ses
  args, l'écran traduit (les specs comparent du français).
- **Piège vu en jeu :** une table à clés faibles d'Instances perd des libellés encore à l'écran (Roblox recycle la
  référence Lua d'une Instance que plus aucune variable ne tient) : la moitié des textes ne basculait pas. `Locale`
  garde des références fortes, libérées sur `Destroying`.
- **Nombres :** en anglais, un texte ou un argument qui n'est qu'un nombre à la française (« 1 100 », « 5,34 % ») est
  réécrit à l'anglaise (« 1,100 », « 5.34% ») par `Locale.number`.
- **Gardé tel quel :** noms de skins (noms propres, choix de l'utilisateur), noms d'armes, voix de l'annonceur (déjà
  en anglais, choix de l'utilisateur). L'écran de chargement (`src/first`) tourne avant `Locale` : petite table
  bilingue dans `LoadingRules`, langue du compte seulement. Message d'expulsion de l'anti-triche : langue du compte.
- **Garde-fou :** `tests/specs/Locale.spec.luau` échoue si un texte affiché des sources n'a pas de traduction
  (scan `tests/lib/LocaleScan.luau` : chaîne accentuée, en capitales, ou phrase ; journaux, debug et identifiants
  écartés). Liste à jour : `lune run tools/locale_scan.luau`. Un faux positif (identifiant) va dans `LocaleScan.ALLOWED`.

## Chat (#541)

`src/client/ui/ChatFeed.luau`, moteur et modération : `docs/moderation.md`. Fenêtre et barre natives de
`TextChatService` masquées (`ChatWindowConfiguration.Enabled`, `ChatInputBarConfiguration.Enabled` à false).

- **Place :** bloc de 460 px en bas à gauche, bord gauche du compteur de vitesse (44 px), bas 206 px au-dessus du bord :
  58 px d'air au-dessus des chiffres du compteur (mesuré). À 166 px (18 px d'air), l'utilisateur l'a jugé « trop collé
  au speedometer ». Ni le kill feed (haut droite) ni la barre d'armes (bas droite) ne sont dans cette zone (captures
  Studio). Racine de bord (`scaledRoot(gui, true)`) : suit l'échelle du HUD et le plancher de texte.
- **Lignes (refaites à l'étape 5 de #772) :** Titillium 18 px, rangées de 28 px, ombre décalée de 2 px (texte posé sur
  la scène) ; nom en gras, `TextSoft` pour les autres, os pour le joueur local (plus de rouge d'impact), puis le
  message en os. Retours locaux (débit, commandes admin) en `TextSoft`, sans nom. 7 lignes visibles ; chacune reste
  8 s puis s'efface en 1,5 s (`ChatRules.FADE_DELAY`, `FADE_TIME`).
- **Saisie ouverte (étape 5 de #772) :** toutes les lignes réapparaissent, fond `cornerScrim` de 664 x 440 à 0,8 au
  coin de l'écran, ligne de saisie de 40 px sur `Veil` à 0,25 : étiquette « Tous » (os, texte Ground, BodyBold 18,
  12 px de marge) puis le champ (os, curseur os), plus de filet. Molette : remonter le fil
  (60 lignes gardées). Un texte long passe à la ligne et le champ grandit vers le haut, le fil avec lui (piste
  écartée : `TextTruncate.AtEnd`, qui cachait la fin du texte et le curseur au-delà de ~45 caractères).
- **Bulles natives coupées** (`BubbleChatConfiguration`) : une bulle au-dessus d'une tête trahirait la position.
- **Où :** en partie (vivant ou mort) et sur l'accueil du menu ; masqué pendant le chargement, menu en partie ou
  Réglages ouverts, et sur les autres écrans du menu (blocs centrés qui occupent la même zone).
- **Au menu (accueil) :** le fil ne paraît que saisie ouverte, sur un fond plein (`MenuPanel`, `C.Veil` à 0,03) qui
  cache le bas de la grille de l'équipement le temps d'écrire ; les messages reçus au menu réapparaissent à
  l'ouverture. Piste rejetée (capture Studio) : le fil au même endroit qu'en partie, sans fond ; il se mêlait aux cases
  et à « SKINS · AWP », illisible. À 0,12 de transparence, les libellés de la grille se lisaient encore au travers.
- **Fond de la saisie dans son propre écran** (`ChatScrim`, `DisplayOrder` -1, sous le HUD) : posé dans l'écran du fil
  (au-dessus du HUD), il assombrissait le compteur de vitesse ; calé sous le bloc au lieu du coin, son bord opaque
  traçait une arête horizontale au milieu de l'écran.
- **Touches :** Entrée ouvre (sauf si un autre champ de texte a le focus), Entrée envoie et ferme, Échap ferme sans
  envoyer. Saisie ouverte : `InputModule.setSuspended(true, "chat")`, et les autres lecteurs de touches (classement
  Tab, barre d'armes et molette, équipement du menu) ignorent l'entrée tant qu'un champ a le focus
  (`UserInputService:GetFocusedTextBox()`, convention déjà suivie par `KeyDisplay` et les enregistreurs).
- **Souris pendant la saisie (décision de l'utilisateur) :** toujours verrouillée en partie, on regarde encore autour.
  Un voile invisible actif retient les clics (pas de tir) et le champ reprend le focus ; la molette fait défiler le fil
  sans libérer la souris. Au menu (souris libre), un clic ailleurs ferme la saisie.
- **Pièges :** le champ ne doit pas voir l'Entrée qui l'ouvre : `CaptureFocus` est différé (`task.defer`) et un envoi
  dans les 0,15 s qui suivent l'ouverture est ignoré ; une Entrée dans les 0,25 s après une fermeture ne rouvre pas.
  Le texte reçu est en texte riche échappé par TextChatService : `ChatRules.unescape`, puis rééchappé pour nos
  balises (`HUDRules.escapeRichText`).

## Tutoriel jouable (#702)

Première visite (ou REJOUER LE TUTORIEL dans APPRENDRE) : trois îlots isolés, bhop → air strafe → surf, puis entrée
directe dans la manche. Plan : `TutorialLayout` ; zone et décisions serveur : `TutorialService` ; habillage :
`TutorialDressing` ; jugement et guidage client : `TutorialClient`, `TutorialSteps`, `TutorialHints`, `TutorialRules` ;
écran : `TutorialHUD`, `TutorialGlyphs`. Isolement et première visite : `docs/architecture.md`.

### Parcours et seuils (mesurés, sonde `TutorialProbe`)

| Étape | Réussite | Mesures |
|---|---|---|
| Bhop | 5 sauts enchaînés, au sol moins de 0,1 s entre deux, à 4 studs/s au moins | Z + Espace tenus : 2,91 s ; Z puis Espace : 3,41 s ; Espace tapé 0,2 s trop tard : série 1 ; course seule : 0 |
| Air strafe | 100 studs/s en l'air tenus 0,1 s (demande de l'utilisateur) | geste lent (Q/D + souris 120 °/s) : 10,9 s, ~580 studs, ±18 de l'axe ; rapide (200 °/s) : 8,1 s ; « Z gardé » : 46 au plus ; bhop seul : 30 ; souris opposée : 21 |
| Surf | posé sur l'arrivée après 0,3 s sur une face | profil P2 (descente −30° sur 100, raccords −15/0/+8, remontée +12° sur 60) : réussi en 4,19 s, creux 109, arrivée 83 studs/s ; aucune touche, Q, saut, bhop ou air strafe : tombent |

- Piste du strafe : 1200 × 300 (le geste lent valide vers 580 studs). Le plafond de 68 vu au début venait d'un geste de
  sonde qui dérivait d'un côté (premier virage d'une période pleine) : le cap doit osciller autour de l'axe.
- Surf : la rampe en creux oblige à prendre de l'élan puis à remonter (« ils peuvent juste se laisser tomber »,
  retour sur le premier surf). Tolérance de regard mesurée de 0 à +4° : à grande vitesse, un regard tourné de θ vers le
  vide n'appuie plus sur la face dès v > AIR_SPEED_CAP / sin θ (limite du mouvement, pas de la géométrie). L'utilisateur
  a validé ce surf tel quel (« hyper facile, limite trop simple »).

### Consignes

- **En images, une à la fois** (« des indications visuelles plus simples que juste du texte » ; « affiche les étapes
  une par une ») : keycaps (`KeyDisplay`), souris (`UIKit.mouseIcon`) de la hauteur d'une touche avec flèche courbe,
  « + », séparateur, deux à quatre mots au plus. `TutorialSteps` (testé) : bhop [Z] AVANCE → [ESPACE] ; air strafe
  [Z barrée] LÂCHE EN L'AIR (acquis après 0,3 s en l'air sans Z) → [Q] + souris ↶ | [D] + souris ↷ ; surf [D] + arête.
  Un sous-geste acquis l'est pour tout le passage (une chute ne le remontre pas) et ne revient qu'en indice d'erreur ;
  un indice sur un sous-geste pas encore montré, ou qui redit la consigne affichée, se tait. Compteur (sauts, vitesse)
  seulement sous le dernier sous-geste de l'étape. Rappel d'Espace au strafe seulement après un premier saut puis 2 s
  au sol.
- **Un seul contour par touche** (« double encadré horrible à lire ») : keycap sans la plaque du clavier
  (`KeyDisplay.buildKeyboard(…, noPlate)`), cadre ambre serré (`LIT_INSET`) dans la consigne ; aucun cadre dans la bande
  d'indice (aplat `Veil` sans arrondi ni bord depuis #772 étape 6), la touche à presser y bat elle-même (`TutorialGlyphs.render(…, bare)`).
  Jamais la couleur d'appui de `KeyDisplay` (rouge, lue comme une erreur) : touche à presser = cadre qui pulse.
- **Indice en direct** : petit (×0,7), en bas au-dessus des touches du HUD (`HINT_Y` 0,73 ; à 0,79 il recouvrait Z),
  sans jamais figer le jeu.

### Transitions (« ease in, ease out, plutôt que des choses très abruptes »)

TweenService, toutes sous la seconde : consigne réussie qui sort (fondu et glissement, 0,25 s) puis suivante qui entre
(0,3 s), compteur qui attend l'entrée ; titre et compteur en fondu, pop des sauts ; indice en fondu et échelle
0,9 → 1 ; « RÉUSSI » en pop amorti (Back Out), consigne et compteur sortant pendant son entrée ; voile noir avant
chaque téléportation (étape suivante, entrée dans la manche avec levée une fois le personnage arrivé, chute : lancé
25 studs avant le seuil de sortie, sinon le serveur replaçait avant le noir).

### Habillage

De vraies pièces de map : `TutorialDressing` clone le quai nord de Radoub (façade du hangar 04, bandeaux, bornes ; ni
sols, ni rampes, ni portique, ni cabine qui barreraient la piste) derrière les murets. Bhop de la largeur du quai
(54) ; strafe bordé de la façade des deux côtés. Murets de 4 en béton préfabriqué, couronnement ambre mat. Surf :
rampe aux couleurs de Ski2, départ en grille fine d'acier clair (sans collision, au-dessus d'un sol invisible : le
mouvement ne doit pas passer entre deux barres), arrivée en dalle épaisse à bandeau d'acier et cadre ambre. Sol et
murets en tronçons de 1000 studs (limite de 2048 par pièce, `docs/maps.md`).

### Pistes rejetées

- **Variante B « figée »** (le jeu s'arrête en l'air jusqu'au bon geste, anti-vol suspendu) : retirée, l'utilisateur
  a gardé l'indice en direct.
- **Caméra aimantée sur la rampe** (aide au regard propre au tutoriel) : jamais faite, refusée par l'utilisateur.
- **Surf court qui finit en bas** (tolérant de −12° à +20°) : on pouvait « juste se laisser tomber ».
- **Thèmes inventés** (toits de Dizzy, « Ligne de mire ») et accessoires posés à la main : remplacés par les pièces de
  Radoub. Verre violet au départ du surf, puis lames larges et sombres : la rampe ne se voyait pas assez.
- **CanvasGroup pour les fondus** : son GroupTransparency restait sans effet (keycaps et flèche entières à 0,95,
  constaté en Studio ; déjà interdit, #155). Fondu propriété par propriété (`fade` dans `TutorialHUD`).
- **Texte seul** pour les consignes, puis toutes les consignes d'une étape en même temps : rejetés par l'utilisateur.

### Revérifier dans Studio

- `DebugTutorial` (attribut Player, contexte Server) = `bhop` | `strafe` | `surf` : entre dans le tutoriel à cette
  étape ou l'y déplace ; nil en sort.
- `DebugTutorialProfile` (attribut Workspace, `TutorialStore`) : simule la première visite (cf. `docs/architecture.md`).
- `DebugTutorialProbe` (attribut Player, contexte Client) = geste joué par la sonde (`TutorialProbe` : `bhop-hold`,
  `strafe-sync`, `strafe-sync-fast`, `strafe-w`, `surf-ok`, `surf-none`…) ; « +geste » le joue dans le vrai parcours
  (passe à l'étape suivante), « geste@3.0 » fige le joueur à 3 s pour une capture vue joueur (la caméra imposée de
  `screen_capture` est ignorée en Play ; figé en l'air, une ligne « vol » au journal, sans suite). Bilan dans la
  console : temps, vitesses, 100 studs/s, trajet et emprise.
- `DebugTutorialShowHint` (attribut Player, Client) = clé d'un indice forcé (`SAME_SIDE`, `RELEASE_FORWARD`…).
- `DebugSpawnFail` (Workspace) : chargement en échec, retour au menu avec le message.

## Reste à faire

- Piste écartée pour l'instant sur le compteur : chiffres en images usées comme le titrage, et inclinaison qui augmente avec la vitesse.
- Tester le menu au tactile et à la manette : jamais essayé. Depuis #280, plus de flèches ‹ › : l'Inventaire (#772) se
  pilote au clic (le toucher devrait suivre `Activated`) ; manette : focus des composants de la charte, R1 / L1.
