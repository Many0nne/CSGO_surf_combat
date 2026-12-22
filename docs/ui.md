# Direction artistique de l'interface

Référence pour tout nouvel écran. **Charte « Podium »** (refonte #792, décembre 2026, section suivante) : tous les
écrans des 19 maquettes y sont passés, chacun validé en jeu par l'utilisateur. Un élément du shop sans maquette
garde l'habillage d'avant, en attendant #800 : la fenêtre des packs de gemmes. La section
« Ligne de mire » plus bas garde l'historique et les pièges encore valables (salle du shop, ouverture 3D, achat).

## Charte « Podium » (étape 1 : socle et Inventaire)

Spec complète, maquettes et sources HTML (hors dépôt) : `worktrees/.briefs/da-podium/` (`LISEZMOI.md`, `tokens.json`,
`maquettes/*.png`, `ecrans-html/*.html`, qui se lisent comme une spec). La refonte précédente (#772, « rendu jugé mauvais en
jeu ») a été annulée par #791 ; son code reste sur `origin/archive/refonte-ui-772`, à titre de comparaison seulement.

- **Principe** : menus pleins écrans sur fond d'encre ; colonne à gauche (x 48), grand bloc de couleur incliné à droite,
  rayé, avec un mot géant en contour répété trois fois, filet jaune entre les deux. Un seul signal, le jaune `#FFD60A` :
  actif, sélection, action principale, jamais décoratif. Tout est incliné de −12° (blocs, boutons, pastilles), le texte
  reste droit.
- **Jetons** : `UITheme.Podium` (couleurs, raretés avec couleur du texte, du bloc et nombre de losanges, couleurs de bloc
  par écran, polices, cotes). Polices : Oswald 500/600/700 (titres, onglets, boutons, chiffres, capitales) et Roboto
  Condensed 400/500/700 (texte courant).
- **Échelle** (`UIKit.podiumRoot`, `PodiumRules.scale`) : une seule `UIScale` = min(largeur / 1920, hauteur / 1080) ; toutes
  les cotes en Offset de la maquette 1080p. Chaque bloc s'ancre à son bord : la barre s'étire, le bloc part de son pied
  (x 840) et s'allonge jusqu'au bord droit (21:9 : plus long ; 16:10 : échelle par la largeur, bloc prolongé en bas).
- **Un px CSS n'est pas un TextSize** (mesuré dans Studio, `GetTextBoundsAsync` contre la maquette) : Roblox dessine
  Oswald 1,45 fois plus petit et Roboto Condensed 1,13 fois. `UIKit.podiumText({ css = …, kind = "display" | "body" })`
  convertit ; au-delà de TextSize 100 (plafond Roblox), une `UIScale` « PodiumGrow » agrandit le texte (sa `Size` doit
  être en Offset). **Piège : un texte agrandi est flou** (#802, mesuré sur les bords d'un « I » Oswald 700) : Roblox
  dessine un texte à sa taille finale à l'écran (TextSize 50 sous une UIScale de 2 = net comme TextSize 100), mais jamais
  au-delà d'environ 100 px ; au-dessus, la UIScale étire une image de 100 px (bords de 2 à 3 px au lieu de 1).
  `TextScaled`, `UITextSizeConstraint` et `<font size>` en RichText plafonnent pareil. Un gros titre fixe se pose donc en
  image : « SURF FFA » du lobby (`tools/ui/make_title_image.py`, ci-dessous). Les gros titres dynamiques passent par la
  police bitmap de `UIKit.podiumTitle` (#803, section « Gros titres en image » ci-dessous). Pas d'interlettrage dans Roblox : les textes à +0,04 à +0,12 em sont 5 à 8 % moins larges que la
  maquette (accepté). Plancher : sous l'échelle 0,7, un texte de 16 px ne descend plus sous 11,2 px réels
  (`PodiumRules.flooredCss`, sans saut de taille à 0,7).
- **Inclinaison** (`UIKit.slant`) : un rectangle tourné de 12° dans un cadre `ClipsDescendants` qui le coupe en haut et en
  bas donne un parallélogramme exact, de toute taille, sans image à publier (un `ClipsDescendants` non tourné découpe
  bien ses enfants tournés). La boîte droite (`Size`) est celle du CSS ; le parallélogramme la déborde de la moitié de son
  décalage, comme un `skewX(-12deg)` centré. Contour : `Stroke` (côtés par `UIStroke`, haut et bas par deux filets).
  Grand bloc (`UIKit.podiumSlab`) : rectangle tourné dont le bord gauche passe par son pied, rayures enfants du rectangle
  (donc inclinées comme la maquette), filet jaune de même, mot géant droit (`UIStroke` sur un texte à
  `TextTransparency` 1, contour blanc à 16 %). Coin coupé (`UIKit.cutCorner`) : carré tourné de 45° à la couleur du fond.
  Losanges de rareté (`UIKit.diamonds`) : carrés tournés, vide pour d'origine.
- **Piège : pas de taille automatique autour d'un élément incliné.** Ses cadres sont en Scale : un parent en
  `AutomaticSize` grandissait sans fin (l'onglet INVENTAIRE faisait 800 px). Caler la largeur sur le contenu avec
  `UIKit.fitWidth(cible, source, marge)`.
- **Barre du haut** (`PodiumBar`, sur toutes les pages du menu, `ScreenGui` `MenuTabs`) : encre, 96 px, zone des
  boutons Roblox libre (le titre « SURF FFA » est retiré), onglets INVENTAIRE · (SHOP avec `SHOP_ENABLED`) · INFOS ·
  APPRENDRE · JOUER · RÉGLAGES · FEEDBACK. **Groupe d'onglets centré sur l'écran** (JOUER compris ; écart voulu par
  l'utilisateur, la maquette le pose à x 402) : le solde à droite ne le décale pas. Il ne se décale que du minimum pour
  rester à 30 px de la zone des boutons Roblox (x 285, ou leur bord réel `GuiService.TopbarInset` s'il est plus loin à
  petite échelle) et du solde (`PodiumRules.navLeft`, testé) ; la racine faisant toujours au moins 1920 px de maquette de
  large, cela n'arrive pas en 16:9, 16:10, 4:3 ni 21:9 aujourd'hui. Mesuré dans Studio (centre du groupe / largeur de
  l'écran) : 50,0 % en 16:9, 49,9 % en 16:10, 50,0 % en 21:9 (44,7 %, 45,1 % et 34,1 % à x 402). Onglet ouvert en blanc
  souligné d'un trait jaune incliné de 6 px ; JOUER en bloc jaune, cerné d'encre puis de blanc quand le lobby est
  ouvert. Dollars à droite, liasse de billets d'avant la refonte (#752, 36 px, `UIKit.podiumCurrency` ; retour de
  l'utilisateur #802 : le rectangle vert 24 x 16 de la maquette « n'est pas l'icône d'avant ») ; gemmes seulement avec `SHOP_ENABLED` (décision de l'utilisateur). Message ponctuel
  (`MainMenu.showNotice`) sous la barre, sur une pastille d'encre. Écart accepté : pas d'interlettrage.

## Gros titres en image (#803)

Un texte Podium qui peut dépasser 100 px à l'écran se pose par `UIKit.podiumTitle` (mêmes props que `podiumText`) :
au-delà du plafond, une ImageLabel par lettre, découpée dans une police bitmap ; en dessous, texte natif inchangé.
Utilisé par : nom du skin de l'Inventaire (x 2,26) et son ombre, vainqueur de fin de round (x 2,26), nom de la map à
l'arrivée et son ombre (x 2,09), nom du skin du résultat d'ouverture (x 2,09), nom de la caisse du shop et son ombre
(x 1,74), « ÉLIMINÉ » de l'écran de mort (x 1,74), « MENU » du menu en partie (x 1,39), nom de la caisse de la
roulette (x 1,04), nom du tueur et map suivante des rejeux (`HighlightPlayer`, x 1,57 et x 1,22). Le compte à rebours
de mort (x 1,04) reste en texte natif : sa pulsation (UIScale 1,4 → 1 chaque seconde) le ferait basculer d'un rendu à
l'autre en pleine animation près du plafond.

- **Planche** : `tools/ui/make_glyph_sheet.py` (Oswald 700 de Studio, 312 px par em = 2 fois le plus gros titre 1080p,
  net jusqu'en 4K) écrit `assets/ui/glyphs/glyphs-N.png` (4 planches de 1024 px, Roblox réduit au-delà) et
  `src/client/ui/PodiumGlyphs.luau` (rectangles, avances, 1196 paires crénées relevées par HarfBuzz : Pillow ignore le
  crénage d'Oswald, Roblox l'applique). 80 caractères : A-Z, 0-9, accents du français, ponctuation des titres, espaces.
  Pas de minuscules (titres en capitales). Planches publiées en Decal, ids des images reportés à la main dans
  `PodiumGlyphs.sheets` (régénérer remet des 0 : les recopier ou republier, docs/assets.md).
- **Mise en page** : `PodiumGlyphRules` (règle pure, `PodiumGlyphRules.spec`) : avances, crénage, troncature en « … »
  (`TextTruncate`), alignement comme un TextLabel. **em Roblox = 0,6805 x TextSize** (avances de `GetTextBoundsAsync` à
  TextSize 50, 73 et 100, constantes à 0,05 % près ; ni 1 / (ascendante − descendante) = 0,675, ni 1 / 1,45) ; la
  hauteur ascendante + descendante de la police est centrée sur la ligne (bas du « H » à 80,8 % du TextSize). Contrôle :
  « H » natif et en image superposés au px près à x 2,26.
- **Bascule** : seulement si TextSize x agrandissement total (racine Podium x PodiumGrow, lu sur un côté de taille fixe
  en Offset, `AutomaticSize` X accepté) dépasse 100 **unités d'interface** (mesuré à l'échelle Windows 125 % : un « I »
  à TextSize 100, soit 125 px physiques, a des bords de 1 px ; flou dès x 1,1). Aussi : police Oswald 700 droite, pas de
  RichText ni de TextWrapped, toutes les lettres dans la planche, et planches chargées (`ContentProvider:PreloadAsync`
  au premier titre posé : sans cela, le titre resterait vide le temps du téléchargement). Sinon, texte natif, sans
  erreur (minuscule, « ™ », U+202F…). Le texte natif est masqué par un `UIGradient` entièrement transparent (« PodiumGlyphMask »), pas par sa
  transparence (les fondus la pilotent) ni par `MaxVisibleGraphemes` (taille automatique). Les lettres suivent
  `TextColor3` et `TextTransparency` du label ; `UIKit.fadeIn` les saute (attribut `PodiumGlyph`).
- **Piège : un Offset de UDim2 est entier.** `UDim2.fromOffset(3,49 ; 24,92)` pose (3 ; 24) : les lettres glissaient
  d'1 px avant agrandissement (2,8 px à l'écran). Elles sont posées en Scale de la boîte du label.
- **Écart accepté** : un mot en image fait 0,4 à 1,4 % de plus en largeur que l'ancien texte natif étiré (le natif est
  un rendu de 100 px agrandi, l'image suit le dessin de la police) : 3 px sur 430 pour l'Inventaire.
- **Coût** : 40 µs par mise en page d'un titre (lettres posées), 0,2 ms à la création ; 1 cadre, 1 UIGradient et 1
  ImageLabel par lettre (réutilisées) par label, 42 instances pour 12 titres au lancement. Ouverture de l'Inventaire
  (240 frames, Studio) : pire frame 20,0 ms en image contre 20,1 ms en natif, médiane 16,7 ms dans les deux cas.
  `FrameProbe` ne mesure rien au menu (il attend le personnage) : relevé des frames par `RenderStepped`.
- **Debug** : `workspace:SetAttribute("DebugNativeTitles", true)` (contexte Client) rend tous les gros titres au texte
  natif agrandi, pour les captures avant/après ; nil pour revenir aux images.
- **Reste flou** : le mot géant en contour du grand bloc (x 4,6, `UIStroke` sur texte transparent), la planche n'ayant
  que des lettres pleines : #807.

## Inventaire (charte Podium)

Onglet INVENTAIRE (ex-ARMES ; page d'accueil du menu jusqu'à l'étape Lobby, qui l'a remplacée par le lobby). Clé de page
`inventory` (`MainMenu`), écran analytics `menu_home` gardé. Code : `src/client/ui/InventoryScreen.luau`, règles pures
`InventoryScreenRules` (tri, filtres, compteurs, noms ; testées). Maquette : `D-Podium.png`, cotes `D-Podium.html`.

- **Fond opaque** : la scène 3D de l'accueil n'est plus rendue sur cette page (`MenuScene.setHidden` : la caméra regarde
  le ciel au-dessus de la copie de la map ; la sortir du workspace coûterait ~0,1 s à chaque changement d'onglet). Les
  autres pages retrouvent le personnage, déjà recentré, qui tient le sniper équipé.
- **Colonne** (x 48, y 126, 750 px) : « INVENTAIRE » et le compte (« 25 skins · AWP » ; plusieurs couteaux : « · COUTEAU ») ;
  emplacements inclinés SNIPER et COUTEAU (TENUE en 3e avec `OUTFITS_ENABLED`) : actif en blanc à texte d'encre,
  numéro, nom, skin équipé (« Irezumi » ; plusieurs couteaux : « M9 Bayonet Couchant ») et son rendu ; filtres Tous puis
  ◆◆◆◆ à ◆ avec leur compteur, trait jaune sous l'actif ; grille de 3 cartes de 135 px qui défile (coin haut droit coupé de
  24 px, barre de rareté de 6 px à gauche, rendu, nom, losanges, pastille ÉQUIPÉ jaune ; regardée : fond plus clair et
  anneau blanc de 3 px, prolongé le long du coin coupé par `UIKit.cutCornerEdge` (#802 : les deux bouts se rejoignent) ;
  survol : fond `CardHover`, carte levée de 3 px). Pas de bandeau CAISSES tant que `SHOP_ENABLED`
  est faux.
- **Ordre** (décision de l'utilisateur) : les d'origine, l'équipée, puis du plus rare au plus courant, ordre du catalogue
  à rareté égale. **Couteaux** (décision du 18/12) : une seule grille, une carte d'origine par couteau possédé, nommée par
  le modèle (KARAMBIT, M9 BAYONET…), puis leurs skins.
- **Bloc et fiche** : bloc à la couleur de la rareté du skin regardé, son nom en mot géant ; rendu de l'arme (1020 x 330 à
  x 900, y 285, tourné de −7°, cadre agrandi de 9 % pour compenser la marge du rendu) ; en bas à droite (66 / 60) :
  pastille d'encre à 82 % « ◆◆◆ EXCEPTIONNEL · AWP », nom en Oswald 156 à ombre, puis ✓ ÉQUIPÉ (contour blanc, encre à
  55 %) ou ÉQUIPER (jaune). Un nom trop long (CUIR DE CORDOUE) rétrécit pour tenir en 920 px, à droite du bord du bloc.
- **Rendus** (`UIKit.weaponSilhouette`, `mirrored`) : armes vues de l'autre face, **canon à gauche** comme toutes les
  images de la maquette, lumière venue de la caméra (la lumière par défaut éclairait l'autre face). Grand rendu et
  emplacements avec un ciel neutre (`UIKit.addEnvironmentSky`, piste de #772 : sans `Sky`, skins plats et flous) ; les
  cartes n'en ont pas (coût par image). **Karambit couché sur les cartes et l'emplacement** (`lie`, retour de
  l'utilisateur : debout, il paraissait plus petit et plus loin que les autres couteaux) : une arme plus haute que longue
  dans `WeaponProfile` est tournée d'un quart de tour à l'image, lame à gauche et anneau à droite comme le manche des
  autres ; le grand rendu le garde debout (validé tel quel), `WeaponProfile` n'est pas touché. **MIASMA vu de sa face à
  l'œil** (#802 : vue de l'autre flanc, l'épée paraissait « retournée », dos nu) : `mirror = "roll"` dans
  `WeaponProfile.REFERENCES` : sur tous les rendus pointe à gauche (Inventaire, lobby, shop, barre d'armes), même face
  que le viewmodel, image tournée d'un demi-tour (choix de l'utilisateur ; `"front"`, pointe à droite, écarté).
- **Logique** : seuls les items possédés ; un clic regarde, ÉQUIPER équipe (remote `EquipItem`, l'écran suit la
  réponse du serveur, pas d'affichage optimiste) ; touches des emplacements (1 et 2, réglables), R1 / L1 à la manette,
  molette (sur la grille, ou une rangée par cran ailleurs sur la page). Quitter la page ramène SNIPER, Tous, l'équipé.
- **Retiré de l'accueil** : l'ancien écran d'équipement (`EquipmentScreen`, #280/#308) et la fiche de statistiques
  (`StatsCard`, passée sur le lobby à l'étape suivante).
- **Emplacement EFFET** (effets de tir, #566 ; seulement avec `SHOP_ENABLED`, les effets viennent des caisses) : 3e
  emplacement (4e avec les tenues), « n effets de tir » au titre ; carte AUCUN (pastille « EFFET DE TIR » sans rareté,
  pas de rendu) puis les effets possédés, rendus par l'AWP dans le skin qui les inspire (`inspiredBy`, comme le shop) ;
  ÉQUIPER envoie `EquipItem("effect", id)` (AUCUN : `effect.none`). À trois emplacements et plus, chacun ne fait que
  225 px : le rendu de l'arme équipée n'y tient plus, seuls le nom et l'équipé restent (`SLOTS_WITH_ART`). Pas
  d'aperçu de l'effet joué (l'ancien écran lançait `EffectStage` au survol).
- Noms d'armes et viewmodels partagés avec le lobby : `WeaponLabels` (`weaponName`, `viewmodelOf`, `skinName`).
- Écarts connus avec la maquette : pas d'ombre portée floue sous le grand rendu ; petits rendus des cartes un peu moins
  remplis que les images de la maquette (marge du cadrage) ; interlettrage absent.

## Lobby (charte Podium, page d'arrivée)

Onglet JOUER, **page d'arrivée du menu** (décision de l'utilisateur : le menu s'ouvre sur le lobby, comme la maquette).
Code : `src/client/ui/LobbyScreen.luau` (son propre `ScreenGui`, DisplayOrder 2, sous la barre), règles pures
`LobbyRules` (places du groupe, invitations en attente, ligne près de LANCER, style des lignes d'amis, ligne du
loadout ; testées), statistiques `StatsCard`. Maquette : `E-Accueil.png`, cotes `E-Accueil.html`. Logique du groupe,
des amis, de l'invitation, du suivi et du lancement inchangée (section « Lobby (#523) » plus bas, `docs/architecture.md`).

- **Fond opaque**, scène 3D masquée comme sur l'Inventaire (`MenuScene.setHidden` sur `lobby` et `inventory`) ; grand
  bloc bleu `P.Slab.Home` (`#1F4FE0`), mot géant « SURF FFA ».
- **Colonne** (x 48, y 126, 732 px) : « LOBBY » (Oswald 51) et « Invite tes amis ou lance seul » ; GROUPE avec « n / max »
  (max = `Players.MaxPlayers`, lu en jeu, jamais en dur : le groupe n'a pas d'autre limite que le serveur ; place
  publiée réglée à **8** joueurs, `serverSize` lu par Open Cloud le 18/12). **Piège : Studio affiche 60**, valeur par
  défaut de `Players.MaxPlayers` (lecture seule, en Edit comme en jeu), pas le réglage de la place publiée : dans
  Studio, le lobby montre « 1 / 60 » et des rangées de 6, en jeu « 1 / 8 » et 2 rangées de 4. Places inclinées de
  108 px (`LobbyRules.slotColumns`, `slotCount`) : toutes les places du serveur jusqu'à 12, sur une rangée jusqu'à 6 et
  en deux rangées égales jusqu'à 12 (8 : 2 x 4) ; au-delà, rangées de 6, au moins une, une place libre de plus tant que
  le serveur en a. Hôte en blanc avec pastille HÔTE jaune, membres sur `Card2` (présence dessous à
  plusieurs), ami invité en attente en pointillés jaunes (« EN ATTENTE »), place libre en pointillés blancs « + Libre »
  (`UIKit.dashedSlant`). Photo de profil Roblox (`rbxthumb` AvatarHeadShot) à la place des initiales de la maquette.
  QUITTER LE GROUPE (à plusieurs) : bouton secondaire incliné après GROUPE. AMIS et « n EN LIGNE » (masqué sur une liste
  vide), lignes de 69 px tous les 75 : filet de 6 px vert en ligne / gris hors ligne, avatar 45, nom (Roboto 700 22,
  tronqué), statut (mots de `FriendRules`), bouton incliné 138 x 45 : INVITER ou REJOINDRE jaune pour un ami en ligne,
  en contour hors ligne, « INVITÉ ✓ » une fois l'invitation envoyée, atténué si impossible. Raisons des actions
  impossibles en bas de la colonne (16 px), la liste raccourcit d'autant.
- **Invitation en attente** : notée à la fermeture du prompt de Roblox sur ses vrais destinataires
  (`SocialService.GameInvitePromptClosed`), pas au clic ; nom gardé au moment de l'envoi ; expire après
  `LobbyRules.PENDING_TIME` (300 s) ou à l'arrivée de l'ami dans le groupe. Seul : « EN ATTENTE DE n AMI(S) » près de
  LANCER (sinon « TU PEUX LANCER SEUL ») ; à plusieurs : la ligne « qui lance » de `PartyRules.statusLine`.
- **Loadout** (ancré à droite 60, haut 138, 780 x 294) : sniper (750 x 180, −7°) et couteau couché (−16°, `lie`
  comme l'Inventaire ; cadre de la maquette 345 x 123 réduit à 88 % et remonté de 30 px : l'anneau du Karambit touchait
  le bandeau) équipés, rendus par `UIKit.weaponSilhouette` avec leur skin et le ciel neutre, cadres
  agrandis de 9 % ; refaits seulement quand l'équipement change pendant que le lobby est affiché (clé du loadout).
  Bandeau « TON LOADOUT · AWP IREZUMI · KARAMBIT · MODIFIER → » (noms du catalogue, `LobbyRules.loadoutLine`) ; un clic
  sur le loadout ouvre l'Inventaire.
- **Mode et lancement** (ancrés en bas à droite : 66 / 54, 900 px) : pastille « MODE · FREE FOR ALL » (mot du HUD),
  « SURF FFA » Oswald 168 à ombre (**en image** depuis #802, texte agrandi flou : `assets/ui/lobby/titre_surf_ffa.png`,
  Decal 97465250971967 (son image : 95959383440610, l'id posé dans le code), faite par `tools/ui/make_title_image.py` à 3 fois la maquette, les deux mots empilés car Roblox
  réduit une image à 1024 px ; police à 164 px et place de chaque lettre relevées sur une capture du TextLabel d'avant,
  au pixel ; Pillow sans raqm ignore le crénage d'Oswald, d'où une lettre à la fois), « COMBAT DE SURF », 5 statistiques (KILLS, MORTS, K/M, ROUNDS, VICTOIRES, ordre et
  mots d'avant, « — » tant qu'inconnues) en cases inclinées d'encre à 55 %, puis la ligne d'état et LANCER (jaune, 96 px,
  Oswald 45, ombre d'encre décalée de 9 px ; gris `Card2` quand on attend l'hôte ou pendant l'entrée en partie).
- **Navigation** (`GameStateController`) : chaque onglet ferme l'écran ouvert (`closeScreens`) puis ouvre le sien ; un
  écran qui se ferme seul (Feedback, Apprendre, Réglages, Infos) ramène au lobby. Pendant un changement d'onglet, le
  lobby n'est pas rouvert entre-temps (`switchingPage`), sinon « open » puis « close » partaient au serveur. Retour de
  partie : arrivée sur le lobby (présence `lobby`). Serveur d'entraînement : pas de lobby, arrivée sur l'Inventaire.
  La touche du menu ouvre les Réglages depuis le lobby ou l'Inventaire. Chat : **pas au lobby** (décision de
  l'utilisateur : la liste d'amis occupe le bas à gauche), seulement sur l'Inventaire et en partie.
- **Studio** : attribut `DebugLobby` du joueur (`empty`, `failed`, `invited`, `longname`) pour voir la liste vide,
  indisponible, un ami invité en attente ou un nom long ; INVITER reste atténué dans Studio (raison écrite en bas).
- **Mesures** (Studio, 1920 x 1080 par le simulateur d'appareils, serveur et bots dans le même processus, donc bruité) :
  46,8 ms/image lobby affiché, 46,3 sur l'Inventaire, 34,4 lobby masqué (menu vide) ; 2 `ViewportFrame`.
- Écarts connus avec la maquette : pas d'interlettrage (titres 4 à 6 % moins larges, sous-titre à x 199 au lieu de 206) ;
  ordre des statistiques d'avant (la maquette : ROUNDS, VICTOIRES, KILLS, K/M) ; « MODE · FREE FOR ALL » au lieu de
  « CHACUN POUR SOI » ; avatars au lieu d'initiales colorées ; pas d'ombre floue sous les armes ; en 21:9, grand vide
  bleu entre le filet et le loadout (règle d'ancrage du LISEZMOI).

## Réglages (charte Podium)

Onglet RÉGLAGES du menu principal. Code : logique dans `src/client/ui/SettingsMenu.luau` (valeurs, enregistrement,
saisie des touches, inchangés), dessin par deux habillages (`SettingsRules.Skin`) qui portent chacun leurs lignes :
`SettingsPodium` (cette page, son `ScreenGui` `SettingsPage`, DisplayOrder 2) et `SettingsModal` (Réglages ouverts
depuis le menu en partie, section « Menu en partie et ses Réglages (charte Podium) »). Les lignes (curseur, choix,
touche, case d'aperçu du viseur) sont communes aux deux : `SettingsRows`, seules la hauteur des lignes et la place du
nom changent. Règles pures `SettingsRules` (ordre des catégories, compte d'options, ton d'une valeur, aide,
position d'un curseur ; testées). Maquette : `H-Reglages.png`, cotes `H-Reglages.html`. Chaque habillage relit les
réglages en cours à son ouverture : un changement fait dans l'autre s'y voit.

- **Fond opaque**, scène 3D masquée (`MenuScene.setHidden` sur toutes les pages sauf le shop) ; grand bloc violet `P.Slab.Settings`
  (`#6A2EE8`), mot géant « RÉGLAGES » (traduit).
- **Colonne** (x 48, y 126, 720 px) : « RÉGLAGES » (Oswald 51) et « Enregistré aussitôt » ; une ligne de 75 px par
  catégorie tous les 84 px, dans l'ordre de la maquette (GÉNÉRAL, GRAPHISMES, MOUVEMENT, SOURIS, MANETTE, SON, TOUCHES,
  VISEUR, puis LUNETTE, absente de la maquette) : nom Oswald 600 28, compte « n options » (lignes montrées : TOUCHES suit les armes équipées) en Roboto 700
  18 ; ouverte en jaune à texte d'encre sur toute la ligne (#802 : le filet d'encre de 8 px à gauche de la maquette
  la faisait « rétrécir d'un seul côté » ; aussi pour les rubriques d'Infos, même `listRow`), survol `#22252E` (décision de
  l'utilisateur : bien visible ; la maquette éclaircit seulement de 12 %, invisible). RÉTABLIR (bouton fantôme
  incliné, contour blanc à 40 %) en bas de la colonne : remet la catégorie ouverte. **Pas de RETOUR** (la maquette n'en
  a pas) : on quitte par la barre du haut, Échap ou la touche du menu, qui ramènent au lobby comme avant.
- **Panneau** posé sur le bloc (ancré à droite 60, haut 144, bas 36, 918 px ; **opaque**, couleur de l'encre à 92 % sur
  le bloc, `PodiumRules.panelColor`, retour de relecture : translucide, le mot géant se lisait derrière les lignes ;
  coin haut droit coupé de
  42) : titre de la catégorie (Oswald 42), aide à droite (« CLIC SUR ‹ › POUR CHANGER » s'il y a un choix, « CLIC SUR
  UNE TOUCHE POUR CHANGER » dans TOUCHES, rien pour des curseurs seuls), lignes de 72 px à filet blanc à 8 %, nom en
  Roboto 700 24. Curseur : rail de 315 x 9 incliné de 20° (comme la maquette, pas 12°), blanc à 18 %, partie remplie
  jaune, poignée blanche 15 x 30 cernée d'encre ; valeur Oswald 30 sur 96 px, éditable au clavier (filet jaune
  pendant la saisie). Choix : boutons fantômes 45 x 45 inclinés, valeur Oswald 26 sur 255 px, en blanc, en gris
  secondaire pour un état coupé, dans sa teinte pour une couleur du viseur. TOUCHES : keycap claire (`Keycap`
  `#E6E8EC`, texte d'encre, ombre de 4 px) + « CHANGER » ; en saisie la keycap passe en jaune (« APPUIE… »), un refus
  s'écrit en rouge à sa gauche ; les gestes de molette sont des keycaps qui passent au geste suivant au clic (texte
  « MOLETTE BAS », pas l'icône de #254, gardée dans la modale). VISEUR : aperçu CLAIR / SOMBRE (225 x 99) en tête,
  viseur à sa taille réelle en px (la maquette le dessine 3 fois plus grand). LUNETTE : mêmes cases, le centre de la
  lunette à sa taille en jeu (même échelle Podium que la lunette, rien à compenser), fils d'un bord à l'autre de la case.
- **Réglages de la lunette** (catégorie LUNETTE, champs `scope*` de `PlayerSettings`, séparés du viseur #251 : décision
  de l'utilisateur) : couleur des fils (palette du viseur plus le noir d'origine, `UITheme.ScopePalette` ; NOIR écrit en
  blanc), épaisseur 1 à 6 px, écart central 0 à 30 px (centre creux : les fils s'arrêtent à l'écart), point central
  (masqué par défaut), sa taille 2 à 12 px (défaut 6 ; choix de l'utilisateur, 22/12 : un point de l'épaisseur des fils,
  3 px, se voyait à peine) et sa propre couleur (rouge par défaut). Tailles en px de la
  maquette 1080p, à l'échelle de l'écran comme la lunette. Défauts = lunette d'origine (fils noirs de 3 px à 85 %, pas
  d'écart ni de point) ; sans écart, `ScopeOverlay` garde les deux fils pleins d'origine (quatre branches arrondies au
  px pourraient laisser un px de jour au centre). Fils et point à 85 % quelle que soit la couleur. Demande d'origine :
  sur fils noirs, une souris rapide ne dit plus si l'on est sur la cible ; une démarcation de couleur au centre aide.
- `UIKit.slant` prend un `Angle` (rail et poignée à 20°) ; `UIKit.podiumText` un `className` (`TextBox` de la valeur,
  `TextButton` de la keycap).
- **Piège : taille automatique et minimum.** Sur un texte en `AutomaticSize` avec marge intérieure, le `MinSize` d'un
  `UISizeConstraint` porte sur le texte seul, la marge s'ajoute après (keycap « 1 » à 102 px au lieu de 66, mesuré) :
  minimum = largeur voulue moins les marges.
- Mesures (Studio, simulateur 1920 x 1080, `AbsolutePosition`) : panneau x 942 à 1861, y 144 à 1045 ; rails x 1382 à
  1700, valeurs alignées à 1818, flèches à 1452 et 1771, première ligne à y 298 (maquette 296) ; keycap 66 px. 16:10 :
  échelle 0,999, panneau et colonne prolongés en bas. 21:9 : panneau collé au bord droit, le bloc s'allonge et le mot
  géant se voit entre le filet et le panneau (règle d'ancrage, comme le lobby).
- Écarts connus avec la maquette : pas d'interlettrage (aide « CLIC SUR ‹ › » 1614 à 1818 au lieu de 1565) ; mots du jeu
  gardés (« COUPÉE » au lieu de « Désactivée », « MOLETTE BAS » au lieu de « MOLETTE ↑ », couleurs du viseur de la
  palette du jeu) ; aide masquée sur une catégorie sans choix (la maquette l'écrit partout) ; ombre des keycaps
  invisible sur le panneau sombre.

## Infos, Apprendre, Feedback (charte Podium)

Mêmes règles que les Réglages (section précédente) : fond opaque, colonne, grand bloc à la couleur de la page
(`P.Slab.Infos` vert, `Learn` bleu, `Feedback` rouge), panneaux opaques, pas de RETOUR (on quitte par la barre du
haut ; ANNULER de Feedback ramène au lobby). Gabarit commun **`PodiumPage`** (`src/client/ui/PodiumPage.luau`, aussi
utilisé par `SettingsPodium`) : page (ScreenGui DisplayOrder 2, racine, encre, bloc et mot géant, colonne avec titre et
sous-titre), ligne de liste (`listRow`), boutons inclinés (`button` : principal jaune ou fantôme, atténuable), panneau
opaque à coin coupé (`panel`), touche (`keycap`). Maquettes : `I-Infos`, `J-Apprendre`, `K-Feedback` (`.png`, `.html`).
Logique inchangée : textes à touches recomposés (`InfosRules`, `InfosContext`), démo (`DemoPlayer`), envoi du feedback
et limites serveur (`FeedbackService`).

- **Infos** (`InfosScreen`) : « INFOS · Tout sur Surf FFA » ; rubriques de 87 px tous les 96 (Oswald 600 32) :
  COMMANDES (« n raccourcis »), CRÉDITS (« Physique, modèles 3D »), À PROPOS (« Discord ») ; carte « SURF FFA · COMBAT DE SURF » à
  filet jaune en bas de la colonne. Panneau 918 px (ancré à droite 60, haut 144, bas 36). COMMANDES : toutes les lignes
  du jeu (12 aujourd'hui : la maquette en montre 8, sans molette, HUD, classement ni menu), keycap à gauche dans une
  colonne de 210 px, action en Roboto 700 24 ; lignes de 84 px réduites pour tenir sans défilement
  (`PodiumRules.fitRows`, 62 px pour 12, 56 au moins). CRÉDITS : une carte à filet vert par crédit (`CREDITS`), « PHYSIQUE » puis « MODÈLES 3D » (auteurs CC BY, #695, #842).
  À PROPOS : la phrase du jeu, puis l'adresse du Discord en texte sélectionnable (`TextBox` non éditable) : Roblox
  n'ouvre pas de lien externe, pas de bouton « REJOINDRE LE DISCORD » (décision de l'utilisateur).
- **Apprendre** (`LearnScreen`) : « APPRENDRE · Le bhop en 3 temps » ; trois étapes (numéro incliné 81 px, titre
  Oswald 600 30, phrase 21) écrites depuis la légende de la démo aux touches du joueur (`InfosRules.learnSteps`, sans
  auto-bhop la première dit d'appuyer à chaque atterrissage). **L'étape allumée suit la démo** (`InfosRules.stepFor` :
  gauche tenue = 2, droite = 3, gardée entre deux virages, 1 quand la boucle repart ; `DemoPlayer.new(…, onFrame)`) :
  fond blanc, numéro jaune. S'ENTRAÎNER (principal) et REJOUER LE TUTORIEL (fantôme) en bas. Panneau 885 px (ancré à
  droite 75, haut 165) : « DÉMO · étape » et pastille rouge « EN BOUCLE », puis **la vraie démo rejouée** (le lecteur
  640 x 360 agrandi à 795 px, mode `compact`) à la place de l'illustration fixe de la maquette (grosse vitesse,
  segments, touches, souris : le lecteur les montre déjà, en direct) ; la hauteur du panneau suit la démo (591 px au
  lieu de 840), le mot géant « BHOP » se voit dessous.
- **Feedback** (`FeedbackScreen`) : « FEEDBACK · Signale un bug ou partage une idée » ; MESSAGE et, à droite, « 10 À 500
  CARACTÈRES » champ vide puis « n / 500 » (gris sous 10) ; champ (fond `Card`, filet jaune de 6 px, Roboto 26,
  « Ton message… ») jusqu'à la ligne d'état (envoi, refus du serveur en rouge) ; ENVOYER (300 px, atténué tant que le
  message est trop court ou pendant l'envoi) et ANNULER (240 px). Envoi réussi : bandeau vert (message du serveur) à la
  place des boutons, puis retour seul à l'accueil après 2 s comme avant. **Pas de TYPE Bug / Idée / Autre** : le
  serveur ne reçoit que le texte (décision de l'utilisateur, à ajouter plus tard : voir #795). Carte « ON LIT TOUT · SUIS LA SUITE SUR LE DISCORD »
  (780 x 215, ancrée à droite 90, haut 570, coin coupé de 36) avec l'adresse sélectionnable.
- **Piège : un enfant en Scale dans un cadre à taille automatique** (filet `Size = (0, 6, 1, 0)`, coin coupé de
  `UIKit.cutCorner`) le fait grandir sans fin, et un `UIListLayout` range aussi le coin coupé avec les textes (carte
  CRÉDITS pleine hauteur, carré rouge en tête de la carte Discord, vus en Studio). Cartes Podium à hauteur fixe,
  contenu placé à la main.
- **Piège de test : Studio a le webhook du feedback.** Un ENVOYER en playtest poste vraiment dans le salon (et compte
  dans le quota de la semaine). Pour voir succès ou refus sans rien poster : en contexte `Server`,
  `ReplicatedStorage.FeedbackAck:FireClient(player, true, "Merci pour ton feedback !")` (ou `false` et un message du
  serveur, « Réessaie dans {n} s. »).
- Mesures (Studio, simulateur 1920 x 1080) : rubriques d'Infos à y 201, 297, 393 (maquette 205, 301, 397) ; lignes de
  COMMANDES 62 px ; carte Discord y 570 à 785 (maquette 570 à 785) ; démo 795 x 447 (cote calculée, non mesurée). 21:9 : panneaux collés au bord
  droit, bloc allongé ; 16:10 : colonne et champ du feedback prolongés en bas.
- Écarts connus avec la maquette : pas d'interlettrage ; numéros des étapes droits (la maquette les penche avec leur
  case) ; démo rejouée au lieu de l'illustration ; panneau d'Apprendre plus court ; 12 raccourcis au lieu de 8 ;
  adresse du Discord sans bouton, en blanc ; pas de choix de TYPE ; pas de « Nouveau message » après l'envoi (l'écran
  se ferme seul).

## Menu en partie et ses Réglages (charte Podium)

Touche P en partie (vivant ou mort). Code : `src/client/ui/InGameMenu.luau` (habillage et routage des touches, logique
inchangée, voir « Menu en partie » dans « Comment c'est construit ») et `SettingsModal.luau` (habillage des Réglages
en partie, logique dans `SettingsMenu`) ; surcouches `PodiumPage.overlay` (ScreenGui DisplayOrder 3 et racine à
l'échelle, **sans fond** : la partie continue et se voit autour). Maquettes : `L-Pause`, `M-Reglages-Partie`
(`.png`, `.html`). Règles pures `InGameMenuRules` (`backdropTransparency`, `kicker`, testées).

- **Voile** (`InGameMenuBackdrop`, DisplayOrder 2, actif : retient les clics) : encre à 45 % sur l'accueil du menu,
  74 % sous les Réglages (`InGameMenuRules.backdropTransparency`), en fondu entre les deux.
- **Accueil (L)** : colonne d'encre à 92 % et filet jaune de 12 px **inclinés de 8°** (pas 12° : `skewX(-8deg)` de la
  maquette, origine en bas à gauche), pieds à x −90 (780 px) et 678 : `UIKit.tiltedBand`, rectangle tourné dont le
  bord gauche passe par son pied, posé depuis le bas de l'écran, donc toute hauteur (16:10 : la colonne descend).
  « PAUSE · DIZZY » (Oswald 600 21, gris, map jouée `MapSelection.currentName`, « PAUSE » seul sans map) à x 60, y 255 ;
  MENU (Oswald 700 96) ; choix de 510 x 96 inclinés tous les 114 px (REPRENDRE jaune, les autres `Card2`, survol
  `#22252E`), libellé Oswald 45 à 39 px du bord ; rappel « P REPRENDRE · LA PARTIE CONTINUE » (keycap claire, Roboto
  700 20) ancré à 180 px du bas. Entraînement : MASQUER / AFFICHER LA DÉMO en choix de plus après RÉGLAGES, QUITTER
  L'ENTRAÎNEMENT à la place de MENU PRINCIPAL ; tutoriel : la sortie est masquée. Plus d'écart avant MENU PRINCIPAL
  (la maquette espace les trois choix pareil).
- **Réglages (M)** : panneau d'encre à 90 % de 1380 x 900, centré à l'horizontale et 54 px sous le centre (x 270, y 144
  à 1080p, sous le chrono), filet jaune de 6 px en haut ; RÉGLAGES (Oswald 45) puis les catégories en onglets inclinés
  de 45 px (Oswald 600 20, `Card` au repos, jaune ouvert, survol `#22252E`), ordre de la maquette ; lignes de 69 px
  sur 1296 px (999 dans VISEUR et LUNETTE) ; VISEUR et LUNETTE : cases CLAIR et SOMBRE de 255 x 180 l'une sous l'autre à droite des lignes ;
  pied : « LA PARTIE CONTINUE PENDANT LES RÉGLAGES » (Roboto 700 18) à gauche, RÉTABLIR (fantôme) et RETOUR (jaune),
  66 px, à droite. RETOUR ramène à l'accueil du menu, Échap et P ferment tout. 21:9 : panneau centré, la partie se
  voit des deux côtés ; 16:10 : échelle 1, panneau descendu de 60 px.
- **Mesures** (Studio, simulateur 1920 x 1080, `AbsolutePosition` + 58 px de barre Roblox) : « PAUSE » y 255 à 286,
  MENU y 304 (216 px de large, maquette 216), choix y 435, 549, 663 (maquette 435, 549, 663), rappel y 858 à 900 ;
  panneau des Réglages x 270 à 1650, y 144 à 1044 ; onglets y 192 à 238, GÉNÉRAL à x 526 (maquette 528) ; lignes tous les
  69 px depuis y 269 (maquette 271 ; interligne du titre porté de 65 à 67 px ensuite, 271 calculé, non remesuré) ; rails x 876 à 1191 (maquette 875 à 1190), choix x 948 à 1311 ; aperçu x 1353 à 1608, y 271 et 466 ;
  RÉTABLIR x 1245 à 1422 (maquette 1215 à 1415), RETOUR 1446 à 1608 (maquette 1433 à 1612).
- Écarts connus avec la maquette : pas d'interlettrage (onglets, boutons et notes 5 à 18 % moins larges : VISEUR finit
  à x 1381 au lieu de 1430) ; viseur de l'aperçu à sa vraie taille (la maquette le grossit 4,5 fois, comme sur la page
  du menu principal) ; mots du jeu (« COUPÉE », palette du viseur). Chrono (calque `RoundTimerOverMenu`) et compteur
  de vitesse (accueil seulement, `HUDRules.speedOverMenu`) passent au-dessus du menu, comme la maquette (section
  suivante).

## HUD en partie (charte Podium)

Maquettes `G-HUD`, `Q-Lunette` (et l'état de fin de manche de `R-Couteau-Fin`), `.png` et `.html`. Cotes de la maquette
1080p : racines de bord `UIKit.scaledRoot(gui, true, true)` (option `podium` : échelle min(largeur / 1920, hauteur /
1080) au lieu de hauteur / 720), multipliée par l'**Échelle du HUD** (#250, inchangée) ; le timer garde son ancre
(`TimerAnchor`) dont l'`UIScale` convertit le repère 720 de `RoundHUD` en repère 1080 (x Échelle du HUD). Règles de
visibilité inchangées (`HUDRules.gameHudVisible`, `hudHidden`, menu) **sauf en lunette** (ci-dessous) ; nouvelles règles
pures testées : `speedSegments`, `weaponBarShown`, `speedOverMenu`, `killFeedParts`, `hudMasked`, `hitmarkerVisible`.

- **Chrono et rang** (`RoundHUD.buildTimer`) : pastille d'encre à 78 % inclinée de 66 px à y 21, filet bas jaune de 4 px,
  chrono et rang Oswald 45 séparés d'un filet blanc à 25 %, total « /8 » en gris secondaire (texte riche) ; dessous
  « FREE FOR ALL · RANG » (Roboto 700 16, mot du jeu à la place de « CHACUN POUR SOI »). **Fin de manche à 20 s**
  (`HUDRules.LOW_TIME_THRESHOLD`, 30 avant) : chrono et filet en `#FF4D4D`, clignotement gardé, bande rouge
  « DERNIÈRES 20 SECONDES » à y 144, sous la série de kills quand elle est affichée. Série de kills (#364) gardée,
  cotes x 1,5 (crâne 60 px). Au-dessus du menu en partie ouvert comme avant (`RoundTimerOverMenu`).
- **Vitesse** (`Speedometer`) : chiffre blanc Oswald 87 **droit** (la maquette le penche de −8° : texte droit, règle de la
  charte), ombre décalée de 3 px vers le bas (l'ombre floue n'existe pas), « U/S » Oswald 600 22 à 12 px du chiffre sur
  sa ligne de base ; six segments de 45 x 10 inclinés de 20°, jaunes une fois allumés (`HUDRules.speedSegments` : la
  ligne `speedFill` du jeu, pleine à 180, soit 30 U/S par segment, pas les 70 de la maquette, dont les chiffres sont
  ceux de CS). Plus de nom de palier ni de rouge au dernier palier. Au-dessus de la colonne du menu en partie ouvert sur
  son accueil (`HUDRules.speedOverMenu`, `HUDState.menuView`), sous le voile des Réglages.
- **Armes** (`WeaponBar`) : un bloc incliné par arme, dans l'ordre des emplacements (1 en haut), à 42 px du bord droit et
  du bas, 9 px d'écart ; arme en main 69 px (encre à 80 %, filet jaune de 6 px, touche sur case jaune 30 px, rendu
  180 x 48, nom Oswald 700 27), au repos 51 px (encre à 55 %, case blanche à 20 %, rendu 108 x 33, nom Oswald 600 22
  `#C9CDD4`, tout à 85 %). Rendu : `UIKit.weaponSilhouette` texturé avec le **skin équipé** (LocalInventory), canon à
  gauche, couteau couché, sans ciel (coût). Libellé de la case = touche réglée (1, 2 par défaut). Estompe après 2,5 s
  gardée ; effacée en lunette (`HUDRules.weaponBarShown`).
- **Commandes tactiles** (`TouchControls`, #781) : chaque bouton est posé en cote absolue depuis un bord (`src/shared/TouchLayout.luau`,
  table `BUTTONS` : distance du bord droit, puis du bord haut ou décalage depuis la mi-hauteur), jamais relativement à un
  autre bouton. Une nouvelle commande : sa ligne dans `BUTTONS`, et le test `TouchLayout.spec.luau` vérifie qu'aucun
  cercle n'en recouvre un autre de 360 à 1350 px de racine. Le `ScreenGui` est en `ScreenInsets = DeviceSafeInsets` : les cotes
  partent du bord de la zone sûre (encoche). Cause du défaut : ARME était à mi-hauteur − 170, donc sous le bas de MENU
  seulement à partir d'environ 550 px de racine ; un téléphone (racine 490 px) la faisait remonter dessus. Mesuré avant / après
  (viewport réel Studio 841 x 368 et 666 x 353) : ARME y 36-76 → 64-104, MENU y 16-58. La barre d'armes (échelle Podium)
  n'est pas passée sous SAUT sur ces téléphones (marge de 29 px en 841 x 368) : non modifiée.
- **Kill feed** (`KillFeed`) : pastilles inclinées de 39 px tous les 45 (encre à 60 %, 72 % pour celles du joueur avec
  filet jaune de 4 px à gauche), à 36 px du bord droit et 24 du haut ; Roboto 700 20 : tueur blanc, victime gris clair,
  nom du joueur local en jaune ; arme en texte gris 16 (la maquette met une image de l'arme : une `ViewportFrame` par
  ligne coûterait à la frame du kill, #606), icône du tir à la tête gardée ; mort sans tueur : victime puis « CHUTE ».
  Préfixe BOT atténué gardé (#133). Les clips (#534, #586) montent le même feed réduit de 720 / 1080.
- **Piste écartée (décision de l'utilisateur, 20/12) : la confirmation « +1 · NOM » sous le viseur de la maquette.**
  Construite puis retirée : le kill est déjà signalé par le hitmarker, les sons, l'effet de kill et le kill feed.
- **Lunette** (`ScopeOverlay`) : cercle de 960 px de diamètre (cotes 1080p, échelle de l'écran : 89 % de la hauteur en
  16:9, au lieu de toute la hauteur avant), masque noir, fils noirs à 85 % de 3 px sur tout le cercle, rien au
  centre (point jaune retiré, #805 ; plus d'estompe des branches) : c'est le réglage par défaut, fils et point se règlent
  dans Réglages > LUNETTE (section « Réglages (charte Podium) »). **On ne voit que la lunette** (décision de l'utilisateur, 20/12, contre la
  maquette Q-Lunette) : `HUDState.scoped` efface chrono, rang, série, bande de fin de manche, vitesse, barre d'armes,
  affichage des touches, kill feed (`HUDRules.hudMasked`, appliquée par `GameStateController.applyHudHidden`,
  `keyDisplayVisible` et `RoundHUD.applyTimerLayer`), classement et nom de la map (racine Podium de `RoundHUD`),
  hitmarker (`HUDRules.hitmarkerVisible`, le son reste) et le fil du chat (`canShow` d'`init.client`) ; tout revient à la
  sortie de la lunette. La pastille « AWP · LUNETTE ×2 » de la maquette n'existe pas (construite à l'étape 2 puis
  retirée). Avant : chrono, vitesse, kill feed, touches et hitmarker restaient affichés, la barre d'armes et la pastille
  aussi selon l'étape. Gardés : les commandes tactiles (entrées, pas affichage).
- **Piège : `Position` d'un bloc ancré à droite.** Les emplacements de la barre sont posés à chaque changement d'arme :
  `UDim2.fromOffset(0, y)` effaçait leur `Scale` x de 1 et les collait à gauche de la barre (mesuré x 1186 à 1438 au lieu
  de finir à 1878) ; garder `UDim2.new(1, 0, 0, y)`.
- **Studio** : attribut joueur `DebugHudHidden` (true / false, contexte `Server` ou `Client`) pour masquer le HUD, la
  touche H ne passant pas par le MCP ; fin de manche : `RoundState` envoyé en boucle (`{ state = "active", timeLeft =
  19 }`, toutes les 0,05 s, le serveur renvoie le vrai temps chaque seconde). Le compte de test a l'Échelle du HUD à
  75 % : comparer à la maquette après avoir forcé les racines de bord à 1 (affichage seulement).
- **Mesures** (Studio, simulateur 1920 x 1080, Échelle 100 % forcée à l'affichage, `AbsolutePosition` + 58 px) : chrono
  y 21 à 87 ; segments y 1028 à 1038 (maquette 1028 à 1038) ; arme en main y 909 à 978, au repos y 987 à 1038, bord
  droit x 1878 (= 1920 − 42) ; feed en haut à droite y 24. **Performance**
  (même parcours, 12 s en avançant et sautant, puis 3 bilans de l'overlay F3) : instances du HUD 265 avant, 314 après (308 sans la confirmation retirée ensuite)
  (+49 : vitesse 14 → 27, armes 36 → 58, timer 116 → 124) ; **0 instance créée en 12 s** avant comme
  après ; image médiane 16,7 ms les deux fois (60 i/s), p99 18,5 → 18,3 ms ; CPU 4,0 à 4,7 → 3,9 à 5,0 ms ; script
  `mouvement` (qui pousse la vitesse) 0,16 à 0,18 → 0,14 à 0,15 ms. Écart dans le bruit de Studio.
- Écarts connus avec la maquette : pas d'interlettrage ; chiffre de vitesse droit ; pas d'ombre floue ; arme du kill feed
  en texte ; « FREE FOR ALL » au lieu de « CHACUN POUR SOI » ; segment de 30 U/S ; série de kills et affichage des
  touches (#197, hors DA) en plus ; libellé de la case = touche réglée.

## Classement, écran de mort et arrivée sur la map (charte Podium)

Maquettes `N-Classement`, `O-Elimine`, `P-Arrivee` (`.png`, `.html`). Code : `RoundHUD` (logique inchangée : Tab ou croix
bas maintenus, `ScoreUpdate`, `PlayerDied`, décompte de réapparition, `HUDRules.mapTitle`). Ces trois écrans vivent dans
une **racine Podium** de `RoundHUD` (`PodiumRoot`, `UIKit.scaledRoot(gui, false, true)` : cotes 1080p, sans Échelle du
HUD, comme avant), sous la racine 720 du timer et de l'écran de fin (ZIndex 0 / 1) : le timer reste devant leurs
voiles. L'écran de fin de manche garde ses lignes « Ligne de mire » (`scoreRow`, étape 6). Règles pures testées :
`leaderboardInfo`, `mapTitleInfo`, `deathCause`.

- **Classement** : voile d'encre à 55 % sur tout l'écran ; tableau de 1050 px centré à y 165 : « CLASSEMENT » (Oswald 66)
  et à droite « FREE FOR ALL · DIZZY · 8 JOUEURS » (Roboto 700 20 `#C9CDD4`, map jouée et nombre de lignes du classement,
  joueurs et bots) ; barre jaune des colonnes (# JOUEUR KILLS MORTS K/M, Oswald 600 20, 48 px) ; lignes de 69 px tous
  les 75, encre `Card` / `Card2` à 90 % alternées, rang Oswald 30 (le premier dans un bloc jaune incliné de 45 px), nom
  Roboto 700 26 (préfixe BOT en petit gris, #133), KILLS blancs, MORTS `#C9CDD4`, K/M Oswald ; ligne du joueur en jaune à
  14 % avec filet jaune de 6 px, nom jaune et « (toi) » gris ; au-delà de 8 lignes elles rapetissent
  (`PodiumRules.fitRows`, 45 px au moins). Dessous : « MAINTIENS [TAB] POUR GARDER LE CLASSEMENT ». Classement ouvert,
  le `ScreenGui` passe en DisplayOrder 1 : vitesse, armes, touches et kill feed sous le voile, seul le timer devant
  (comme la maquette).
- **Écran de mort** : scène grise et assombrie (`deathGrade` : saturation −1, luminosité −0,12) ; vignettage rouge
  `#D7263D` à 35 % par quatre bandes en dégradé sur 30 % de chaque bord (pas de dégradé radial dans Roblox, coins plus
  denses) ; bloc rouge incliné de 144 px à y 375 « ÉLIMINÉ » (Oswald 120) à ombre d'encre décalée de 15 px ; pastille
  d'encre de 51 px (Oswald 600 27) : « CHUTE », ou « PAR BOT SIMONE · AWP » suivi de l'icône du tir à la tête
  (`HUDRules.deathCause` : plus de titre « ÉLIMINÉ PAR » ni de nom en grand) ; « RÉAPPARITION » (Roboto 700 21) et
  chiffre jaune Oswald 72 à y 705, pulsation à chaque seconde, puis « RÉAPPARITION… » sans chiffre ; barre de 390 x 12
  inclinée de 20° qui se remplit en un seul tween sur le délai de réapparition. Conseil d'un débutant (#291) : pastille
  d'encre sous la barre, thème en blanc puis la phrase `#C9CDD4` (absent de la maquette). Kill feed et timer restent
  devant.
- **Arrivée sur la map** : pastille jaune « MAP » de 39 px à y 177, nom de la map en Oswald 144 à ombre d'encre décalée de
  9 px, puis « FREE FOR ALL · 5 MINUTES » (durée `GameConfig.ROUND_DURATION`) ; 2,5 s puis fondu, comme avant. **Pas de
  nombre de joueurs** : à l'arrivée, les scores ne comptent pas encore les bots (mesuré : « 1 JOUEUR » pour 8 en jeu).
- **Studio** : écran de mort tenu par `workspace:SetAttribute("DebugSpawnFail", true)` (le client abandonne et revient au
  lobby au bout de quelques secondes : capturer tout de suite) ; conseils : `DebugBeginner` ; cause avec tueur :
  `PlayerDied:FireAllClients({ victimId = <UserId>, killerName = "Simone", killerIsBot = true, weapon = "AWP",
  headshot = true, ... })` juste après la mort ; nom de la map : il ne s'affiche qu'au changement de map, pour une
  capture remettre à la main les transparences du cadre `PodiumRoot.MapTitle` (textes et pastille posés par le jeu).
- **Mesures** (simulateur 1920 x 1080, `AbsolutePosition` + 58 px) : tableau x 435 à 1485, titre y 165 à 231 (336 px de
  large, maquette 338), barre y 249 à 297, lignes y 303 à 372 … 828 à 897, rappel y 918 à 960, bloc du premier x 468 à
  513 (= maquette) ; bloc « ÉLIMINÉ » y 375 à 519 (x 700 à 1220, maquette 677 à 1245 : interlettrage), cause y 540 à 591,
  décompte y 705 à 777, barre x 765 à 1155 y 792 à 804 (= maquette) ; « MAP » y 177 à 216, nom (glyphes) y 240 à 361,
  infos y 371 à 401. 16:10 et 21:9 : écrans centrés, voile et vignettage sur toute la surface.
- Écarts connus avec la maquette : pas d'interlettrage ; « FREE FOR ALL » au lieu de « CHACUN POUR SOI » ; vignettage
  en bandes ; conseil en plus ; « CHUTE » sans la phrase « TU ES TOMBÉ DE LA RAMPE » ; rappel « TAB » même à la manette ;
  pas de nombre de joueurs à l'arrivée.

## Fin de round, vote et meilleure action (charte Podium)

Maquettes `S-Fin-Round`, `T-Meilleure-Action` (et `R-Couteau-Fin` : HUD couteau en fin de manche, déjà couvert par la
section « HUD en partie »), `.png` et `.html`. Code : `RoundHUD` (écran de fin, `buildResultBanner`, `showResult`,
`resultRow`), `MapVotePanel` (vote), `HighlightPlayer` (`buildGui` du clip) ; règles pures `RoundEndRules` (en-tête du
vainqueur, compteurs, état et pastille des cartes, légende du clip ; testées). Logique inchangée : `RoundResult`,
`MapVote`, durées (`GameConfig.RESULT_DURATION`, `MAP_VOTE_DURATION`, `MAP_VOTE_REVEAL`), clip (#499).

- **Écran de fin** : page d'encre **opaque** dans la racine Podium de `RoundHUD` (les personnages sont déjà détruits ;
  le chrono est masqué tant qu'elle est affichée, `applyTimerLayer`), grand bloc `P.Slab.Round` et mot géant « ROUND ».
  Colonne à x 48 : pastille jaune « ROUND TERMINÉ » (39 px, y 114) ; « BOT » (Roboto 700 21 gris, y 168) au-dessus du
  nom d'un bot vainqueur ; nom Oswald 156 à y 190, rétréci pour tenir en 720 px (mesure `GetTextBoundsAsync`, comme
  l'Inventaire) ; « REMPORTE LE ROUND · 20 KILLS » (Oswald 600 33, kills en jaune ; « TU REMPORTES » pour le joueur) ;
  égalité et aucun vainqueur : titre seul. Tableau à y 430 : en-têtes Oswald 600 18 gris, lignes de 66 px tous les 72
  (fond `Card`, colonnes 72 / reste / 90 / 90 / 90), podium puis ligne du joueur s'il n'y est pas ; filet jaune de 6 px
  et rang jaune pour le vainqueur (pas de jaune sur une égalité) ; ligne du joueur en jaune à 12 % avec filet, nom jaune
  et « (toi) » ; noms comme au classement de Tab (préfixe BOT petit et gris). Dollars de la manche (#394, absents de la
  maquette) : liasse verte de la barre du menu et « +7 500 » 21 px sous la dernière ligne.
- **Vote** (`MapVotePanel`, ancré à 42 px du bord droit, y 156) : « PROCHAINE MAP » Oswald 60, à droite le total
  (« 6 VOTES ») et le décompte « 0:08 » dans une case d'encre (rangés depuis le bord, le total y vient quand le décompte
  disparaît). Cartes de 810 x 192 tous les 210 (`PodiumRules.fitRows` au-delà de ce qui tient) : fond encre à 90 % rendu
  opaque, vignette 300 px, nom Oswald 60, « n votes » Roboto 700 22, pastille inclinée VOTER (encre, contour blanc à
  25 %). Clic = vote du joueur : cadre jaune de 6 px et pastille jaune TON VOTE ; reclic sans effet (le serveur ne retire
  pas un vote, `RoundEndRules.castsVote`). Fermeture : décompte retiré, gagnante cernée de jaune, autres effacées (vignette
  à 60 %, textes à 55 %), TON VOTE resté sur une perdante passe en encre (le jaune reste à la gagnante). Sans vote (map
  forcée) : une seule carte, la map suivante. Manette : `GamepadCursor` comme avant.
- **Meilleure action** (`HighlightPlayer`, racine `UIKit.podiumRoot`) : bandes d'encre de 96 px en haut et 180 px en bas
  (au lieu de 10 % de l'écran chacune), pastille rouge « ● REPLAY » dans la bande du haut, bandeau jaune de 1140 x 195
  incliné (pied à x 0, `UIKit.tiltedBand`), dessus en encre : « MEILLEURE ACTION » (Oswald 24), « BOT », nom du tireur
  (Oswald 108), « AWP · BOT GASTON » (Oswald 600 30 ; plusieurs kills : « AWP · 3 KILLS ») ; à droite « PROCHAINE MAP »
  gris et la map (Oswald 84) ; kill feed Podium à 36 px du bord, 24 px sous la bande du haut.
- **Piège : la ligne Roblox d'Oswald a plus de marge que le CSS.** À cote CSS égale, le haut des capitales tombe 8 à
  25 px plus bas que la maquette (nom des cartes, ligne du nom du clip, map suivante) : recaler sur les glyphes de la
  capture, pas sur la boîte. Pas d'alignement sur la ligne de base : BOT et le détail sont remontés à la main.
- **Piège de mesure : la vidéo de `video_capture` fait 1152 x 640**, pas 1152 x 648 (16:9). Une image lue à l'échelle 0,6
  sur les deux axes place tout 10 à 13 px trop haut vers le bas de l'écran (recalage faux, défait ensuite). Mesurer sur
  l'image remise à 1920 x 1080 par axe, en comptant les lignes de pixels du texte, contre la maquette au même format.
- **Studio** : aucune commande ne finit une manche ; contexte `Server`, `ReplicatedStorage.RoundResult:FireClient(player,
  { outcome = "winner", winnerId = -1, scores = { … }, vote = { options = { "Dizzy", "Radoub", "Ski2" }, counts = { … },
  duration = 120 } })` (joueur en partie) tient l'écran 2 min ; `MapVote:FireClient(player, { phase = "closed", counts,
  winner })` le ferme (1,5 s : filmer, `video_capture`). Dollars : `RoundDollars` posé après l'envoi (le serveur le remet
  à nil hors fin de manche réelle). Le clip ne vient que d'une vraie fin de manche (5 min, bots).
- **Mesures** (simulateur 1920 x 1080, `AbsolutePosition` + 58 px) : pastille y 114 à 153, BOT 168 à 193, nom 190 à 328,
  sous-titre 345 à 394, en-têtes 430 à 472, lignes 478 / 550 / 622 / 694 (= maquette) ; vote x 1068 à 1878, titre y 156
  à 245, case du décompte 197 à 245, cartes 266 / 476 / 686, vignettes 300 x 180, pastilles y 386 à 430 (= maquette).
  Clip (capture) : bande du haut 0 à 94, bandeau jaune à y 886, bord haut droit x 1180, REPLAY x 1667 à 1796 ; lignes
  de pixels du texte (clip réel, image remise à 1080p) : MEILLEURE ACTION dès y 920, nom 960 à 1047, BOT 1031 à 1047,
  PROCHAINE MAP 937 à 953, map 972 à 1040 (maquette 920, 961 à 1047, 1031 à 1047, 937 à 953, 971 à 1040).
  16:10 : écran entier à l'échelle 1, colonne et cartes en haut ; 21:9 : bloc allongé, vote collé au bord droit, le mot
  géant se voit entre le filet et le vote (règle d'ancrage, comme le lobby).
- Écarts connus avec la maquette : pas d'interlettrage ; « 6 VOTES » au lieu de « 6 / 8 VOTES » (le client ne sait pas
  combien de joueurs votent) ; reclic sans retrait du vote (ces deux-là : voir #798) ; dollars de la manche en plus ; état « vote fermé » absent de
  la maquette (choix ci-dessus) ; arme du kill feed du clip en texte (comme le HUD) ; pastille REPLAY sans interlettrage
  (x 1667 au lieu de 1648).

## Niveau de compte (#728, charte Podium)

Pas de maquette : composé avec les pièces de la charte (`UIKit.slant`, `UIKit.podiumText`, couleurs `UITheme.Podium`).
Règles et barème : `docs/economie.md`, « Niveau de compte ». Le client lit les attributs du Player (`LocalLevel`) ;
règles d'affichage pures dans `LevelRules` (`gauge`, `gaugeSteps`, `cratesBetween`, `titleOf`) et
`RoundEndRules.levelNote`, testées.

- **Barre du menu** (`LevelBadge`, posé par `PodiumBar` devant les monnaies) : bloc jaune incliné « NIV. 12 » (Oswald
  26, texte d'encre, 45 px), puis le titre (Oswald 600 20, blanc) et dessous une jauge de 6 px de haut, de la largeur du
  titre (64 px au moins ; fond blanc à 15 %, remplissage jaune), de l'XP faite dans le niveau. Masqué tant que
  `AccountXp` n'est pas publié.
- **Barre qui manque de place** (#821, `PodiumRules.barFit`) : jamais de chevauchement. Le titre et la jauge se masquent
  d'abord (seul « NIV. n » reste), puis, en dernier recours, onglets et bloc de droite rétrécissent ensemble (`UIScale`).
  Les largeurs de référence sont prises à facteur 1 et niveau complet, sinon la barre oscille. Piège : une largeur
  mesurée sous `UIScale` puis divisée par le facteur bouge de quelques px (arrondi du texte) ; sans hystérésis, la barre
  change de facteur à chaque frame (vu en 1000 × 940 : 24 000 changements par seconde). Un ancêtre rétréci pose
  l'attribut `FitScale`, que `UIKit.fitWidth` déduit de ses mesures.
- **Écran de fin de manche** (`RoundHUD`, `buildResultLevel`/`paintLevel`) : sous les dollars (15 px d'écart), même
  bloc « NIV. n » (39 px), titre (Oswald 600 24), « +N XP » en jaune, jauge de la largeur du tableau (12 px), puis la
  note du passage de niveau en jaune (« NIVEAU 16 ATTEINT », « … · CAISSE BASIQUE À OUVRIR AU SHOP »). La jauge part de
  l'XP d'avant (`AccountXp − RoundXp`) 0,4 s après l'arrivée de `RoundXp`, se remplit en 0,8 s réparties sur les
  niveaux traversés (pleine, puis vide au niveau suivant ; 4 niveaux au plus montrés), puis la note apparaît. Sans
  `RoundXp` (AFK, écriture pas encore passée) : jauge figée au niveau courant, sans gain.
- **Classement Tab** : « NIV. n » en petit gris (taille et couleur du préfixe BOT) après le nom de chaque joueur
  (attribut `AccountLevel`, lu sur le Player), « (toi) » compris ; pas de niveau sur l'écran de fin ni dans le kill
  feed (décision de l'utilisateur).
- **Shop** : pastille jaune « 2 GAGNÉES » avant le prix sur la ligne de la gamme qui a des caisses de palier ; sur la
  fiche, bouton « OUVRIR GRATUITEMENT · n » (encre cernée de jaune, texte jaune, à gauche d'ACHETER) qui joue la même
  roulette et le même résultat qu'un achat ; ROUVRIR du résultat devient « ROUVRIR GRATUITEMENT » (sans icône de
  monnaie) tant qu'il en reste.
- **Piège : annuler le tween en vol.** Repeindre la jauge (nouvel attribut, autre segment) sans `Cancel` du tween en
  cours le laisse finir par-dessus la nouvelle valeur (vu en jeu : jauge pleine au niveau 15 au lieu de 6 %). D'où
  `stopLevelTween` avant chaque segment et chaque peinture.
- **Studio** : `DebugXp` (Player, contexte serveur) crédite de l'XP par la vraie transaction et pose `RoundXp` ; pour
  voir la jauge, afficher l'écran de fin par `RoundResult:FireClient` (méthode de « Fin de round » ci-dessus) puis poser
  `DebugXp`. Une réapparition dans une manche active efface `RoundXp` : l'écran garde le gain déjà montré.
- Captures de la vérification du 21/12/2026 : menu NIV. 1 et NIV. 10, shop (pastille et bouton), résultat d'une caisse
  de palier (doublon remboursé), Tab, fin de manche (niveau atteint, jauge à 30 %).

## Fragments de caisse (#729, charte Podium)

Pas de maquette : composé avec les pièces de la charte. Barème et règles : `docs/economie.md`, « Fragments de caisse ».
Code : `src/client/ui/FragmentPanel.luau` ; textes et étapes de l'animation purs dans `RoundEndRules` (`fragmentNote`,
`fragmentCrateNote`, `fragmentSteps`), testés.

- **Dix pastilles inclinées** (14 x 24 px, jaune allumée, blanc à 15 % éteinte), une par fragment, et le compte « 7 / 10 »
  (masqué sous l'échelle 0,7 : téléphone, textes au plancher).
- **Écran de fin de round** : sur la ligne des dollars, calés à droite. Pas de ligne en plus : avec quatre lignes de
  classement, le niveau et les missions, la colonne descend déjà à y ~1 013 sur 1 080. « +4 FRAGMENTS » en jaune, pastilles
  allumées une à une (0,14 s) 0,4 s après l'arrivée du bilan ; à la dixième, « +1 CAISSE AU SHOP » et les pastilles
  repartent du reste. Gain nul expliqué en gris : « FRAGMENTS DÈS 2 JOUEURS » ou « MAXIMUM DU JOUR ATTEINT ».
- **Place comptée** : à côté de « +36 430 », le texte a ~270 px à l'échelle 1. « +1 CAISSE À OUVRIR AU SHOP » et « FRAGMENTS :
  2 JOUEURS MINIMUM » chevauchaient les dollars (vu en jeu) : mesurer un texte plus long, en français comme en anglais, avant
  de le poser (écart le plus faible aujourd'hui : 24 px, « MAXIMUM DU JOUR ATTEINT »). Le compte a une largeur fixe, sinon la
  rangée se décale à « 10 / 10 ».
- **Shop** : bloc « FRAGMENTS DE CAISSE » sous les caisses de la colonne, avec la règle et la progression. La caisse gagnée
  s'ouvre par le bouton des caisses de palier (« OUVRIR GRATUITEMENT · n »).
- Attributs : `Fragments` (total, publié avec les soldes), `RoundFragments` (« gain|caisses|raison », posé avec `RoundXp`,
  effacé à l'apparition : l'écran garde ce qu'il a montré).
- **Studio** : `DebugFragments` (Player, contexte serveur, nombre) crédite par la vraie transaction, plafond du jour compris ;
  écran de fin par `RoundResult:FireClient` (« Fin de round » ci-dessus), à poser après l'envoi.

## Shop (charte Podium)

Onglet SHOP (avec `SHOP_ENABLED`, #744). Maquette `F-Shop` (`.png`, `.html`). Code : `src/client/ui/ShopScreen.luau`
(gabarit `PodiumPage`, ScreenGui DisplayOrder 2), règles pures `ShopScreenRules` (testées). Logique d'achat, de refus, de
restriction (#395), de réponse gardée (#400) et d'ouverture de test inchangée (sections « Achat d'une caisse »,
« Packs de gemmes » plus bas). La salle de présentation 3D (#347) et son ouverture (#332) sont retirées (#792).

- **Fond opaque**, scène 3D masquée comme les autres pages ; grand bloc à la couleur de la monnaie de la caisse
  choisie (`P.Slab.Shop` orange pour les dollars, `ShopGems` bleu pour les gemmes), mot géant « CAISSE ».
- **Caisses de saison (#730)** : deux caisses « SAISON 1 », même modèle, une par gamme (basique en dollars, premium en
  gemmes, `docs/economie.md` « Caisses de saison ») ; la bande du couvercle prend la couleur de la monnaie (vert
  dollars 61/190/106, cyan gemmes 76/201/255). **Pochoir invisible depuis #792** : « S1 » est une SurfaceGui, qu'un
  ViewportFrame ne dessine pas ; les deux caisses se distinguent par la bande et le fond de la fiche (choix de
  l'utilisateur, variante A). Piste rejetée (21/12/2026) : l'icône de la monnaie (liasse, diamant) en Decal sur le
  dessus du couvercle (variante B).
- **Colonne** (x 48, y 126, 732 px) : « SHOP · Caisses de skins » ; un groupe par monnaie (CAISSES EN DOLLARS puis EN
  GEMMES, groupe vide masqué) ; lignes de 87 px tous les 96 (fond `Card`, choisie en
  blanc à texte d'encre, survol `#22252E`) : caisse rendue 108 x 69, nom Oswald 28, prix Roboto 700 24 et l'icône
  Podium de la monnaie (liasse des dollars, losange bleu des gemmes, comme la barre). PACKS DE GEMMES · VOIR → en bas (fantôme incliné,
  contour blanc à 25 %), seulement si les packs sont ouvrables (joueur connu non restreint, vrais ids ou Studio).
- **Barre du haut** : « + » jaune incliné 51 x 45 après les gemmes, seulement sur la page Shop et aux mêmes conditions
  (`MainMenu.setGemPlus`) ; il ouvre aussi la fenêtre des packs.
- **Caisse choisie** : rendu de la vraie caisse (`CrateModel.of`, bande de sa collection) 570 x 330 tourné de
  −5° (ancré à 105 du bord droit, y 123), vue de trois quarts de haut. Le pochoir (SurfaceGui) n'est pas dessiné par un
  ViewportFrame.
- **Fiche** (ancrée à droite 66, y 468, alignée à droite) : pastille d'encre « CAISSE EN GEMMES », nom Oswald 120 à
  ombre, « 1 skin au hasard · un doublon rend 4 000 à 20 000 $ » (remboursements du catalogue, à la place du « tu en
  as déjà 2 » de la maquette : il n'y a pas de stock de caisses) ; OUVERTURE DE TEST (fantôme, admin et Studio, à la
  place du « OUVRIR LA TIENNE (n) » de la maquette) et ACHETER · prix + icône (jaune, ombre d'encre décalée de 8 px ;
  « ACHAT… » pendant l'écriture ; atténué `Card2` avec la pastille TOUT OBTENU ou INDISPONIBLE DANS TA RÉGION à
  cheval sur son coin). Refus et résultat : pastille d'encre sous les boutons, 3 s (rouge `#FF4D4D`, blanc pour un
  résultat).
- **Contenu** (ancré à droite 66, en bas 36, 825 px) : « CONTENU · n / N POSSÉDÉS », légende des chances par rareté
  (◆◆◆◆ 2 % … ◆ 72 % en premium, ◆◆◆ 3 % … ◆ 80 % en basique), calculées sur la caisse (`ShopCatalog.rarityChances`,
  somme exacte 100 %, #730 ; additionner les chances arrondies des skins donnait 72,01 % avec 17 communs), ordonnées
  par `ShopScreenRules.rarityOdds`. Cartes de 96 px, cinq par rangée, du plus rare au plus courant (encre à 72 %, coin
  coupé de 15, barre de rareté, arme habillée, nom, coche jaune si possédé, rendu à 55 % sinon) ; **plus de chance par
  skin sur les cartes** (#730 : chances par rareté seulement). Deux rangées visibles ; au-delà (41 et 47 skins), la
  grille défile verticalement (ScrollingFrame, molette, barre blanche de 6 px dans la marge de droite) ; calée sur
  une rangée entière à l'arrêt (`ShopScreenRules.snapRow` : 0,12 s sans mouvement ni doigt posé, puis glissement de
  0,18 s ; au moins une rangée dans le sens du mouvement, un cran de molette = une rangée en 1080p comme en 720p ; pas
  et borne relus sur les tailles absolues, UIScale de la page) : jamais de rangée coupée au repos. **Piège :**
  `CanvasPosition` est en px de l'écran, pas en px de maquette (720p : rangée de 70 px, un cran de molette en fait
  plus) ; un pas fixe de 105 tombait entre deux rangées. Odds toujours visibles, joueur restreint compris (règle des
  objets aléatoires payants).
- **Rendu des cartes** (retour de relecture) : cadre agrandi de 1,5 et calé à droite, plus clair (`Ambient` 215) ; une
  arme de profil est bien plus longue que haute, elle déborde donc à gauche (bout du canon coupé par la carte) pour
  atteindre la hauteur des images de la maquette. Mesuré sur TREMPE : 121 x 25 px avant, ~138 x 36 après (maquette
  135 x 40). Noms longs : sans la chance, CUIR DE CORDOUE et PIED-DE-POULE tiennent sur leur ligne (vu en Studio).
  **Couteaux** (`WeaponConfig.Weapons[…].IsMelee`) : zoom ×1, ils restent dans la carte (une pointe qui dépasse fait
  bizarre, contrairement au canon). **Aperçu au survol** : bulle de 330 x 180 posée sur la page (pas dans la grille, qui
  la couperait), au-dessus de la carte, avec l'arme en grand dans son skin, son nom et la barre de rareté ; masquée à la
  sortie, au défilement, au changement de caisse et pendant la roulette ; au doigt, un toucher l'affiche 2,5 s.
- **Cadrage de la caisse** : calculé sur les huit coins de la boîte projetés sur les axes de la caméra (marge de 6 %).
  L'ancienne sphère englobante resserrée à 72 % coupait le coin avant bas d'une caisse vue de trois quarts, de haut.
- **Coût de construction** (#730, Studio, temps Lua mesuré par `os.clock`, instrumentation retirée) : grille faite au
  premier affichage d'une caisse, 41 cartes en 28,5 ms, 47 en 32,9 ms (10 cartes avant : 5,4 à 10,5 ms) ; bande de la
  roulette 17,9 à 22,3 ms (avant 8,9 à 26,0 ms : toujours 33 cartes). Durées d'image non mesurables dans ce Studio
  (pics à 60 ms au repos pendant les appels MCP).
- **Ouverture** : ACHETER (ou l'ouverture de test) réussi → la roulette 2D en plein écran (section suivante), puis
  l'écran de résultat dans la page.

## Roulette d'ouverture (charte Podium)

**Décision de l'utilisateur (20/12/2026)** : la salle 3D et son ouverture (#332) sont retirées (« ça ne colle pas avec
le style du design ») ; à la place, une roulette de skins en 2D. Code : `src/client/ui/ShopRoulette.luau`, règles pures
dans `ShopScreenRules` (`rouletteStrip`, `rouletteDistance`, `rouletteOffset`, `rouletteReach`, `rouletteSettle`, `rouletteDone`, testées).
Pas de maquette : composée avec les pièces de la charte.

- **Place : plein écran** (retour de l'utilisateur, 20/12 : « on n'est pas dans l'ambiance si ça ne prend pas tout
  l'écran », « ça devrait même masquer la barre en haut ») : ScreenGui `ShopRoulette` (DisplayOrder 6, au-dessus de
  la barre du menu 4, des packs 3 et du chat 5, sous le fondu 50) activé le temps de la roulette ; rien du menu ne se
  voit (barre, colonne, caisse, fiche, contenu). Un bouton invisible plein écran capte les clics :
  le clic qui passe n'atteint pas un onglet dessous. Seuls les boutons Roblox (coin haut gauche) restent.
- **Fond** : celui du bloc étendu à tout l'écran (`UIKit.podiumSlab(root, couleur, true)` : barre comprise, sans le
  filet jaune incliné, rayures et mot géant « CAISSE » en trois lignes centrées sur l'écran), à la couleur du bloc de
  la caisse.
- **Bande droite** (l'inclinaison de -12° est retirée : « je ne vois pas ce que ça apporte ») : rail opaque sur toute
  la largeur (encre à 82 % mêlée à la couleur du bloc, 344 px de haut, centré), 33 cartes de 408 x 248 tous les 424
  (les cartes du contenu agrandies de 4,25 : encre à 72 %, coin coupé de 36, barre de 10 et losanges de rareté, arme
  habillée cadrée comme le contenu, nom Roboto 700 30 calé avant les losanges), un peu moins de cinq cartes en 16:9
  (à 356 x 216, vu en Studio, le rail ne prenait que 28 % de la hauteur). Les places sont tirées au hasard parmi les
  skins de la caisse selon les chances affichées (décor) ; la 27e attend le skin du serveur ; 5 cartes à gauche du
  repère au départ, 6 après le gagnant : la bande couvre la moitié d'un 32:9 de chaque côté (`rouletteReach`,
  testé). Repère jaune droit de 6 px sur toute la hauteur du rail ; au-dessus, « OUVERTURE » (Roboto 700 24 gris) et
  le nom de la caisse (Oswald 72), centrés ; « CLIC · PASSER » dessous.
- **Mouvement** (retour de l'utilisateur, 20/12 : « elle s'arrête assez vite sur le dernier » ; 4 s, 5 s au plus) :
  courbe en sortie d'ordre 5 (4 avant) longue de 4,08 s, arrêtée à l'écran à ~3,5 s : la fin du ralentissement
  s'allonge plutôt que la course entière (approche de la dernière carte en 1,6 s au lieu de 0,9 s, 90 % de la course
  en 1,5 s au lieu de 1,1 s). Arrêt de la carte gagnante sous le repère, décalé au hasard de 35 % de sa largeur au
  plus ; à l'arrêt visible (`rouletteSettle` : reste < 0,5 px), anneau jaune de 4 px, carte agrandie de 10 % et passée
  devant ses voisines (découpe à la hauteur du rail : elle n'est pas rognée), 0,5 s, puis l'écran de résultat dans
  la page. Mesuré (flux réel, 1920 x 1080) : 4,02 s au total, bande immobile à 3,49-3,54 s, anneau à 3,51 s.
  Un clic, un toucher, une touche ou A passent tout de suite au résultat (mesuré : clic à 1,87 s ; clic sur l'onglet
  INVENTAIRE à 1,55 s, la page reste SHOP ; Échap à 2,20 s, le menu Roblox s'ouvre aussi, rien ne reste bloqué).
  Shop fermé pendant la roulette (partie lancée par `DebugPlaytest` à 2,25 s) : couche éteinte, bande vidée.
- **Piège : la fin d'une courbe d'arrêt ne se voit pas.** Un décalage d'UDim est entier : à l'ordre 5 sur 3,5 s,
  la bande ne bougeait plus dès ~3,0 s alors que l'anneau attendait 3,5 s (0,5 s de temps mort, vu en Studio).
  L'anneau et la fin se calent sur l'arrêt visible (`rouletteSettle`), pas sur la longueur de la courbe.
- **Piège : coin coupé et anneau.** Le carré tourné du coin coupé (`UIKit.cutCorner`, ZIndex 50) entaillait l'anneau
  jaune du gagnant en haut à droite : il est masqué sur le gagnant à l'arrêt.
- **Rendus** : faits pendant la demande, couche éteinte ; un ViewportFrame ne se dessine qu'affiché, la première
  image de la roulette montre donc des cartes sans arme (une image de la vidéo à 30 i/s, invisible à cette vitesse).
- **Serveur** : rien n'est décidé côté client. La bande se fait pendant la demande (`prepare`, au clic) ; la carte du
  gagnant est peinte à la réponse (`play`). Refus (SOLDE INSUFFISANT, restriction, échec) : bande retirée, message comme
  avant ; réponse gardée shop fermé (#400) : la roulette se joue au retour sur le shop.
- **Performance** (Studio, simulateur, ouverture de test et ROUVRIR par le serveur) : 180 images par roulette de 3 s,
  médiane 16,6 à 16,7 ms, p99 17,9 à 18,5 ms, max 18,2 à 23,4 ms en 16:9, 16:10 et 21:9 ; à 4 s (1920 x 1080) :
  240 images, médiane 16,6 ms, p99 18,4 à 18,6 ms, max 21,7 ms ; une seule instance créée
  pendant l'animation (l'UIScale du gagnant), rien reconstruit à chaque image ; la bande (~950 instances, 32 rendus)
  est libérée à la fin. Un premier passage a relevé une image à 74 ms (non reproduite sur les cinq suivants).
- **Studio** : `DebugCrateOpening = "skinId|rareté[|N]"` (contexte Client, page ouverte) joue la roulette sans le serveur.
- Pistes non retenues : la salle 3D de #332 (rejetée par l'utilisateur) ; un compteur de vitesse ou un son par carte
  (non demandés).

## Résultat d'une ouverture (charte Podium)

Maquette `U-Ouverture` (`.png`, `.html`). Code : `src/client/ui/ShopResult.luau` (gabarit `PodiumPage`, ScreenGui
`ShopResult`), mené par `ShopScreen` ; règles pures `ShopScreenRules.result` et `hasAccentedCapital` (testées).

- **Bloc** à la couleur de la rareté obtenue (`P.Rarity[…].slab`), nom du skin en mot géant ; arme habillée en grand
  (cadre de la maquette 960 x 450 à x 900, y 255, agrandi de 9 % comme l'Inventaire, canon à gauche, ciel neutre) et
  son ombre d'encre à 45 % décalée de 24 / 27 (silhouette non texturée, le drop-shadow de la maquette). Un effet de tir
  se montre sur l'AWP dans le skin qui l'inspire.
- **Colonne** (x 48, y 126) : caisse ouverte 81 px et « CAISSE SAISON 1 » ; arme tirée lue dans la ligne du contenu
  (« AWP » ou « M9 », une caisse de saison mêle les armes, #730) ; pastille inclinée NOUVEAU (jaune) ou
  DOUBLON (blanche) ; arme (« AWP », « EFFET DE TIR ») ; nom Oswald 144, rétréci pour tenir en 720 px, descendu de
  14 px quand une capitale est accentuée (l'accent d'ÉPURE touchait « AWP ») ; trait et rareté dans sa couleur ;
  « Ajouté à ton inventaire », « Tu l'avais déjà · +4 000 $ remboursés » (doublon acheté), « Tu l'avais déjà, il reste
  dans ton inventaire » (ouverture de test) ; « n / N skins de la caisse ». Achat rejoué au verdict inconnu (#400) :
  pastille ACHAT ÉCRIT, « Le skin est dans ton inventaire ».
- **Boutons** : ÉQUIPER (nouveau ; remote `EquipItem`, devient « ✓ ÉQUIPÉ » à la réponse du serveur) ou VOIR
  L'INVENTAIRE (doublon : `MainMenu.open("inventory")` puis `InventoryScreen.focus(id)`, son emplacement et sa carte
  regardée) ; ROUVRIR · prix + icône (refait la même demande, achat ou ouverture de test « ROUVRIR (TEST) » ;
  « ACHAT… » pendant la demande ; atténué comme ACHETER : tout possédé, joueur restreint) ; RETOUR AU SHOP. Refus de
  ROUVRIR : pastille rouge au-dessus des boutons, 3 s. Pas de « + » des gemmes dans la barre (maquette).
- Le sélecteur APERÇU NOUVEAU / DOUBLON de la maquette est un outil de maquette : absent du jeu.
- **Studio** : `DebugCrateOpening = "result:skinId|rareté[|N]"` montre l'écran tout de suite (avec N : doublon remboursé
  de N dollars), sans la salle ni le serveur.
- **Mesures** (simulateur 1920 x 1080, `AbsolutePosition` + 58) : caisse x 48 à 129 y 126 à 207, libellé x 147, pastille
  y 270 à 315, arme y 333, nom y 364 à 495, rareté y 515 à 559, ligne y 577, compte y 623, ÉQUIPER y 873 à 963, ROUVRIR et
  RETOUR y 981 à 1056 (x 48 à 399 et 417 à 768), rendu x 900 à 1860 y 255 à 705 avant l'agrandissement : = maquette.
  Page affichée : 296 instances, 3 ViewportFrame, 0 créée en 4 s, image médiane 16,7 ms, p99 18,3 ms. 16:10 : colonne
  et boutons ancrés en bas ; 21:9 : bloc allongé, rendu ancré à gauche comme l'Inventaire.
- Écarts connus avec la maquette : arme moins haute que l'image de la maquette (rendu aux vraies proportions de l'AWP, la
  maquette raccourcit le canon) ; pastille NOUVEAU droite (la maquette penche le texte) ; pas d'interlettrage ; remboursement
  écrit sur un doublon (la maquette n'en parle pas) ; ROUVRIR suivi de l'icône de la monnaie.
- **Performance** : ViewportFrame faits à la première ouverture de la page (lignes de la colonne, grande caisse, cartes
  de la caisse affichée) et gardés par caisse (cartes d'une autre caisse faites quand on la choisit) ; un changement
  d'inventaire ne repeint que les coches. Mesuré dans Studio avant #730 (4 caisses de 10 cartes, 1920 x 1080, 5 s sur
  la page) : 680 instances, 0 créée, image médiane 16,7 ms, p99 18,4 ms. Avec les caisses de saison (2 lignes, 41 et 47
  cartes) : coût de construction dans « Contenu » ci-dessus, durées d'image non mesurées.
- **Studio** : `DebugCrateOpening` (contexte Client, page ouverte) : `crate:N` choisit la caisse N, `status:motif`
  affiche un refus (`insufficient`, `region`…) sans rien acheter (sur le résultat s'il est affiché), `skinId|rareté[|N]`
  joue l'ouverture sans le serveur, `result:skinId|rareté[|N]` montre le résultat tout de suite.
  ACHETER actif avec le compte propriétaire : `DebugInventory = "default"` (Server) ; restreint : attribut
  `PaidRandomRestricted` (Server).
- **Mesures** (simulateur 1920 x 1080, `AbsolutePosition` + 58) : libellé du groupe y 201, lignes y 243 / 339 / 435 / 531
  (= maquette), rendu x 60 à 168, nom à x 189, prix fini à 756 ; caisse x 1245 à 1815, y 123 à 453 ; pastille y 468,
  ligne des doublons y 630, boutons y 677 à 752 (maquette 681 à 756) ; contenu x 1029 à 1854, en-tête y 795, cartes
  y 843 et 948 (= maquette) ; « + » x 1827 à 1878.
- Écarts connus avec la maquette : pas d'interlettrage ; pas de
  « OUVRIR LA TIENNE (n) » ni de « tu en as déjà n » (pas de stock de caisses) ; pas de pastille « 3 » sur INVENTAIRE
  (pas de compteur de nouveautés) ; pas d'ombre floue sous la caisse ; caisse vue de face-droite (la maquette, de
  face-gauche) ; canon des armes des cartes coupé à gauche.

## La direction précédente : « Ligne de mire »

Remplacée par la charte Podium (en tête de ce document) ; gardée pour l'historique, les pistes rejetées et les pièges
encore valables. Seule la fenêtre des packs en porte encore l'habillage (#800). Pour le shop,
les sections « Shop : salle de présentation », « Ouverture d'une caisse » et « Portant des tenues » décrivent la salle
3D, son ouverture et son portant, **retirés en #792** (code supprimé ; reste la caisse, `CrateModel`) : historique
seulement. « Achat d'une caisse » garde les règles d'achat, toujours en service ; son interface est celle des pages
Podium « Shop », « Roulette d'ouverture » et « Résultat d'une ouverture ».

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

## Règles communes à tous les écrans (#308)

Harmonisation faite en #308, à partir de l'écran d'équipement (disposition validée par l'utilisateur) : les autres écrans
avaient chacun leur écriture du même état. Un nouvel écran suit ces règles ; s'en écarter se décide avec l'utilisateur.

- **Deux cadres, selon le rôle du personnage.** L'écran d'équipement tient à gauche, le personnage net à droite : il
  tient l'arme qu'on choisit. Les écrans secondaires (Réglages, Infos, Feedback, menu en partie, `MenuPage`) sont un
  bloc centré de 780 px sur un voile, sans panneau : titre, onglets en boîte, contenu, actions en bas au centre. Hors
  de l'onglet ARMES, la caméra de l'accueil se recentre (`MenuScene.setCentered`) et le personnage repasse derrière le
  bloc. **Piste rejetée (#308) : le cadre de l'équipement appliqué à tous les écrans.** Essayé dans le moteur, refusé
  par l'utilisateur : « comme il n'y a rien à droite c'est trop bizarre, dans tous les jeux ces éléments sont
  centrés » ; l'équipement est l'exception, pas la règle.
- **Ambre = « là où je suis »**. Sous-onglets (catégories des Réglages et d'Infos, emplacements de l'équipement) : boîte
  ambrée pleine à texte sombre (`MenuShot.boxChoice`), une seule à la fois. Barre du menu : texte os vif souligné
  d'ambre. **Piste rejetée (#308) : les onglets du menu en boîtes** (onglet ouvert en boîte ambrée, JOUER en boîte
  os) : deux boîtes pleines côte à côte, de tailles et de couleurs différentes, l'utilisateur n'a pas aimé le rendu.
  JOUER reste en gros texte ; souligné seulement quand le lobby (#523) est ouvert (le soulignement veut dire « page ouverte »).
- **Rouge d'impact = « à moi » ou survolé** : arme équipée, ligne du joueur au classement et au kill feed, survol d'un
  choix. Jamais pour dire quelle page est ouverte.
- **Touche nommée dans un menu = boîte os à texte sombre** (`UIKit.tag`, `UIKit.keyHint` : aide de l'équipement,
  Infos > COMMANDES, menu en partie). Dans le HUD, les touches sont un mini-clavier 3D (`KeyDisplay`, #406).
- **Action principale d'un écran** (RETOUR, ENVOYER, REPRENDRE) : texte os vif, les autres en os atténué (`page.action`,
  `page.choice`), l'action principale en dernier (à droite).
- **Aucun texte sous 16 px** (`UITheme.TextSize.Min`), libellés ambrés compris (`UIKit.accentLabel`) : à 12 ou 14 px ils
  étaient illisibles une fois l'écran réduit (« COMBAT DE SURF », « FREE FOR ALL », « RANG », « MUNITIONS »,
  « RÉAPPARITION », étiquettes et aide de l'équipement).
- **Une seule famille de police, Oswald** : gras pour les titres et les chiffres, medium pour les libellés, regular
  (`Fonts.DisplayText`) pour le texte courant (Infos, champ du Feedback, noms du classement). Titillium n'est plus
  utilisé par les écrans.
- **Filets** : os à 0,88 de transparence, partout (lignes des Réglages et des commandes).
- **Ombre décalée** : 3 px au plus sous 50 px de texte ; à 5 px, « CLASSEMENT » se lisait en double.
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

- `src/client/ui/MainMenu.luau` : menu (barre du haut `PodiumBar`, page Inventaire, rien ne se tire), décrit dans
  « Charte Podium » et « Inventaire » en tête de ce document. Les onglets sont dans leur propre `ScreenGui` (`MenuTabs`,
  DisplayOrder 4), au-dessus des écrans secondaires. **Ancien écran d'équipement (#280, disposition de #308,
  `EquipmentScreen`, retiré pour l'Inventaire Podium)** : grille à gauche du personnage, rareté en bande et libellé,
  aide de touches en bas ; son code est dans l'historique git. Pistes rejetées alors, toujours valables : liste en
  texte seul qui s'ouvre au clic sur un emplacement (« quand il faut deviner quelque chose en UX c'est une mauvaise
  chose ») ; armes puis skins en deux temps avec retour « ‹ ARMES » ; libellés de 13 px (illisibles, la taille plus que
  la couleur) ; la molette ne change pas d'emplacement (sinon les skins au-delà de la première rangée sont
  inaccessibles).
- **Fiche de statistiques (#301, `src/client/ui/StatsCard.luau`)** : **retirée de l'accueil depuis l'Inventaire Podium (décision du 18/12), elle revient avec l'étape Lobby (maquette E-Accueil)** ; avant, sur l'accueil (pas d'onglet en plus, choix de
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
- `src/client/ui/MenuPage.luau` : gabarit des écrans « Ligne de mire » (fenêtre des packs de gemmes ; menu en partie et Réglages,
  Infos, Apprendre et Feedback sont passés sur `PodiumPage`), sans
  panneau : bloc centré de 780 px (`page.block`, cotes exportées : `BlockWidth`, `PageTitleY`, `TabsY`, `ContentTop`,
  `ContentBottom`) sur le voile du classement. Choix de l'utilisateur en #117, confirmé en #308. Titre centré (Oswald
  gras 40 px à ombre), toujours affiché : au menu sous les onglets, en partie sous le timer du round, resté visible
  au-dessus du voile (#220). `page.tabs(titres, onSelect)` : onglets en boîte centrés sous le titre, renvoie de quoi
  marquer l'actif ; `page.action(texte, action)` : actions en bas au centre, dans l'ordre des appels ; `page.choice` :
  choix en texte, os atténué au repos, os vif une fois choisi (`setSelected`), rouge d'impact au survol.
  `MenuPage.followTopbar` et les cotes `Edge`, `TitleY`, `TitleSize` servent à la colonne de gauche de l'accueil.
- Réglages en partie (`SettingsModal.luau`, logique dans `SettingsMenu.luau`) : habillage Podium depuis #792, section
  « Menu en partie et ses Réglages (charte Podium) ». Avant : onglets en boîte de `MenuPage` (#308), lignes de 46 px.
  Règles communes aux deux habillages :
  9 lignes au plus par catégorie avant les actions, pas de
  défilement ; une section qui ne tient pas devient une catégorie (VISEUR, #251). Un curseur sans décimale donne des
  entiers (px du viseur) ; les autres gardent leur précision (ne pas arrondir : les sensibilités déjà sauvegardées
  changeraient au chargement). Contrôles : curseur (rail continu ; une barre segmentée ferait perdre
  la précision de la sensibilité) et choix fermé « ‹ VALEUR › ». RÉTABLIR remet la catégorie affichée à ses valeurs par
  défaut. Ajouter un réglage : une ligne dans `buildCategories` (avec son champ dans `PlayerSettings` pour qu'il soit
  conservé), elle apparaît dans les deux habillages ; une catégorie sans réglage n'est pas créée.
  TOUCHES (#100) : chaque ligne nomme l'action et la valeur donne le geste (choix de l'utilisateur : « Arme suivante :
  MOLETTE BAS », pas « Molette vers le haut : PRÉCÉDENTE »). « Arme suivante » (MOLETTE BAS par défaut) et « Arme
  précédente » (MOLETTE HAUT) portent le même réglage et se suivent ; AUCUNE coupe la molette. Les gestes de molette
  s'affichaient en icônes dans l'ancienne modale (#254, `UIKit.mouseIcon`, option `icon` de `addPicker`, gardée sans usage ; les deux habillages Podium écrivent « MOLETTE BAS » en keycap) : souris dessinée en Frames (contour,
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
- Menu en partie (`InGameMenu.luau`, #157) : la touche `PlayerSettings.MENU_KEY` (P, seule constante de cette touche :
  réservée pour la barre d'armes, rappelée dans Infos) ouvre en partie le menu (habillage Podium depuis #792, section « Menu en partie et ses Réglages (charte Podium) » ; avant, écran `MenuPage` : colonne
  centrée de choix en texte (taille 40) REPRENDRE (os vif), RÉGLAGES, puis MENU PRINCIPAL écarté ; aide en bas au
  centre). RÉGLAGES remplace l'accueil par l'écran Réglages (présentation `modal`,
  même logique `SettingsMenu` que celui du menu principal, son propre habillage `SettingsModal`) dont RETOUR revient à l'accueil du menu. P referme tout, Échap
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
- `src/client/ui/Speedometer.luau` : compteur de vitesse, en bas à gauche, **charte Podium depuis #792** (section « HUD en partie (charte Podium) ») ; avant : chiffres os droits de 72 px avec ombre noire décalée, alignés à droite d'une case fixe (le palier et l'unité ne bougent pas), nom du palier et « U/S » ambrés à droite, bande ambrée horizontale crantée aux seuils, tout passe au rouge d'impact au dernier palier (`HUDRules.speedTier`, `speedFill`). Sur un fond sombre sans bord : image de dégradé de coin (`tools/ui/make_corner_scrim.py`, `assets/ui/hud/`) teintée par `ImageColor3`. Jusqu'à #308 : piste « Titrage », chiffres de 92 px penchés de -6° et bande en biais (`UITheme.Layout.HudLean`, retiré).
- `src/client/ui/WeaponBar.luau` : barre d'armes en bas à droite (charte Podium depuis #792, section « HUD en partie (charte Podium) » ; l'aspect décrit ci-dessous est l'ancien) ; remplace le Backpack Roblox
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
- `src/client/ui/RoundHUD.luau` : timer et rang en haut au centre (charte Podium depuis #792, section « HUD en partie (charte Podium) » ; avant : chiffres os droits avec ombre, libellés ambrés, fondu
  sombre de bord (`cornerScrim` « Top »), timer en rouge d'impact sous 30 s) ; classement sous Tab (charte Podium depuis #792, section « Classement, écran de mort et arrivée sur la map ») ; avant : pas de panneau, voile sombre
  central qui s'efface vers les côtés, titre « CLASSEMENT » sur un filet ambre, colonnes KILLS / MORTS / K/M (les mots de la fiche de statistiques,
  #308), ligne du joueur
  sur une bande rouge d'impact **droite** (penchée, elle se lisait mal en face des colonnes).
  Menu en partie ouvert (#220, choix de l'utilisateur : la partie continue derrière) : le timer et son fondu (calque
  `TimerLayer`) passent dans un `ScreenGui` à part (`RoundTimerOverMenu`, DisplayOrder 4, au-dessus du voile 2 et de la
  page 3), selon `HUDRules.roundTimerOverMenu` ; le titre « MENU » / « RÉGLAGES » est dessous. Menu fermé, le calque
  revient dans `RoundHUD` en ZIndex 0, sous les voiles du classement et du résultat comme avant.
  Réapparition (charte Podium depuis #792, même section ; avant) : la scène reste visible, désaturée (`ColorCorrectionEffect`), sans voile plein ; en bas au centre, sur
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
- **Marque de mise à prix (#825, `src/client/systems/game/BountyMark.luau`, réglages dans `BountyMarkRules`)** : vue
  des autres joueurs, jamais du marqué. Choix de l'utilisateur (22/12/2026) : **couronne ouverte en volume** à perles et
  rubis (`BountyCrown`, modèle `Props.Crown`, cf. `docs/assets.md`), **liseré doré** autour du corps (`Highlight`) et
  **traînée d'or** (`Trail`) qui part du buste. Écartés : le crâne de série (la marque veut son propre signe), une
  couronne fermée à velours rouge et paillettes, un emblème à cinq lames et rayons, la traînée rouge.
  - **Matière :** or en `SmoothPlastic` éclairé par trois petites lumières portées par la couronne. En `Neon`, l'or vire
    au jaune citron ou à l'orange et perd son relief ; sans lumière à elle, la couronne est brune à contre-jour. Portée
    des lumières courte : plus longue, elle fait des taches grises sur les rampes. Un `Highlight` sombre (liseré) la
    détache du ciel orangé de Ski2.
  - **Taille :** 2,5 studs de près, puis 38 px au moins (écran de 1080 px, FOV 90°) : reconnue de 40 à 400 studs.
    L'écart avec la tête grandit avec elle, sinon elle couvre le joueur vu d'en haut.
  - **Piège, la tête saute :** par rapport à la racine, elle bouge d'environ 2 studs en une frame quand les animations
    changent (saut, tir, réception). La couronne suit la racine, qui est fluide, et ne rejoint la tête que doucement
    (`followHead`).
  - **Piège, le poursuivant :** une traînée de longueur fixe passe sur la caméra de celui qui suit et lui couvrait
    jusqu'à la moitié de l'écran : elle s'efface à 60 % de la distance (`trailLifetime`).
  - **Ligne de vue :** rien n'est `AlwaysOnTop`, et tout s'éteint si ni la tête ni le corps ne sont en vue (2 rayons,
    10 fois par seconde), lumières comprises ; la traînée déjà tracée finit de s'effacer (0,7 s au plus).
- **Annonces de mise à prix (#825, `src/client/ui/BountyBanner.luau`, file dans `BountyBannerRules`)** : pastille d'encre
  inclinée à filet jaune, 54 px, Oswald 32, à y 252 (sous la série de kills et la bande de fin de manche, au-dessus du
  bloc « ÉLIMINÉ »). « X EST MIS À PRIX » ; pastille jaune « TU ES MIS À PRIX » pour le marqué, qui ne voit pas sa
  couronne ; « SÉRIE DE N BRISÉE PAR Y », en jaune si c'est le joueur. Une à la fois, 2,6 s chacune, dans l'ordre du
  serveur (chute, puis nouveau marqué). Lunette, menu ouvert ou HUD masqué : l'annonce attend, et s'oublie après 8 s.
  Hors partie : file vidée. Ni marque ni annonce pendant le tutoriel, qui est pourtant dans l'état `IN_ROUND`.
- **Obtenir une vraie mise à prix dans Studio** : `workspace.DebugBotsPassive`, trois bots rendus solides
  (`Humanoid.MaxHealth` et `Health` à 10 000 : l'AWP fait 115 dégâts, 100 PV ne protègent pas) et tous les bots appelés
  vers le joueur (`DebugBotsGoto`, à renouveler avec une valeur différente) : 5 kills en 1 à 2 minutes ; sans l'appel,
  aucune en 2 min 30. Une fois un bot marqué, ne garder solide que lui, sinon deux séries se doublent et la marque
  change de tête. Filtrer les personnages par `IsDescendantOf(workspace)` : des copies taguées `BotCharacter` attendent dans
  `ServerStorage.HighlightAppearances`.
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
- `src/client/ui/KillFeed.luau` (#102) : en haut à droite (charte Podium depuis #792, section « HUD en partie (charte Podium) » ; avant : sans fond, une ligne par mort (tueur et victime en os, arme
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
  Fin de round et vote de la map suivante (#295, #594, #721) : charte Podium depuis #792, section « Fin de round, vote
  et meilleure action (charte Podium) ». Toujours vrai : Tab maintenu remplace l'écran de fin par le classement, rendu
  au relâchement (jamais l'un sur l'autre) ; contenu composé par `HUDRules.readRoundResult` (vainqueur résolu par son id
  dans les scores de `RoundResult`), ordre et issue de la manche dans `src/shared/ScoreRules.luau`, communs au serveur ;
  sans vainqueur (#295) : « AUCUN VAINQUEUR » (aucun kill) ou « ÉGALITÉ » (mêmes kills et mêmes morts en tête). À
  l'arrivée dans une manche sur une map pas encore annoncée : `RoundHUD.showMapTitle`, `HUDRules.mapTitle` (charte
  Podium, section « Classement, écran de mort et arrivée »). Vignettes des maps et leurs ids : `docs/maps.md`.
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
puis on joue). Rien au premier lancement. Disposition Podium depuis #792 (section « Infos, Apprendre, Feedback (charte
Podium) ») : le lecteur, en mode `compact`, dans le panneau de droite, les trois étapes du geste à gauche ; l'ancien
texte de SURFER (`surfLines`) expliquait le surf, pas le bhop montré, il a été retiré (2026-11-14). Page du menu comme
Feedback, pas un état de jeu comme Infos ; le lecteur est libéré à un autre onglet et au départ en partie (`SPAWNING`,
`IN_ROUND`).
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
  fondu au noir de 0,35 s de part et d'autre du raccord, trait d'avancement ambré au bas du cadre. Le personnage, la
  caméra et la map du joueur ne sont pas touchés.
- Par-dessus : légende (nom du geste en ambre, geste en une ligne, `InfosRules.demoClips`, touches selon le clavier du
  joueur), vitesse au style du compteur (`HUDRules.speedTier` / `speedFill`), touches en keycaps du HUD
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
  bord droit : « P · MASQUER LA DÉMO » (touche en boîte, comme les aides du menu en partie), masqué avec elle.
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

## Lobby (#523)

JOUER ouvre le lobby, même seul (un clic de plus, même chemin pour tous) ; LANCER entre dans la manche. Comportement et
règles du groupe : `docs/architecture.md` « Lobby entre amis ». **Habillage remplacé par la charte Podium** (section
« Lobby (charte Podium, page d'arrivée) ») : ce qui suit décrit l'ancien rendu « Ligne de mire » (plus de RETOUR, le
lobby est la page d'arrivée) ; les mots des états, des statuts et des messages sont restés.

- **Gabarit des écrans secondaires** (`LobbyScreen`, `MenuPage`) : titre « LOBBY », personnage recentré derrière le bloc.
  À la place des onglets en boîte, une ligne ambrée dit qui lance : « INVITE TES AMIS OU LANCE SEUL » (seul),
  « TU ES L'HÔTE · LANCER FAIT ENTRER TOUT LE LOBBY », « EN ATTENTE DE L'HÔTE · NOM LANCE LA PARTIE », « NOM EST EN
  PARTIE · LANCE POUR LE REJOINDRE », « NOM EST AU MENU · TU PEUX LANCER SEUL ».
- **Deux colonnes** sous des libellés ambrés : GROUPE (300 px, « GROUPE · N » à plusieurs) à gauche, AMIS (440 px,
  défilante) à droite. Lignes de 46 px (comme les Réglages) séparées par les filets des Réglages (os à 0,88). Groupe : nom (Oswald regular
  20 px, joueur local en rouge d'impact = « à moi »), étiquette « HÔTE » en boîte ambrée à texte sombre (`UIKit.tag`),
  présence à droite (DANS LE LOBBY, EN PARTIE, AU MENU, medium 16 px). Amis : nom, statut (SUR CE SERVEUR et DANS LE JEU
  en os, EN LIGNE atténué, HORS LIGNE gris, DANS TON GROUPE en ambre), action à droite en texte (INVITER ou REJOINDRE,
  survol rouge d'impact, atténuée si impossible). Les raisons d'une action impossible sont écrites une fois sous la
  liste (gris, 16 px), pas sur chaque ligne. Photo de profil Roblox (tête de l'avatar, 32 px, adresse
  `rbxthumb://type=AvatarHeadShot`, sans appel bloquant) à gauche de chaque nom, demandée par l'utilisateur ; fond
  sombre tant qu'elle charge. Les faux amis de Studio ont des ids fictifs : leur photo est celle du compte qui porte cet
  id, s'il existe (sans importance, Studio seulement).
- **Actions en bas au centre** : RETOUR, QUITTER LE GROUPE (à plusieurs seulement), LANCER (action principale, os vif ;
  atténué pendant l'attente de l'hôte).
- Messages (invitation refusée, REJOINDRE impossible, ami absent à l'arrivée) : sous les onglets (`MainMenu.showNotice`),
  comme ceux de l'entraînement.
- Studio : `DebugFriends` (cf. `docs/architecture.md`) pour voir la liste remplie ; groupe à 2 avec l'onglet Test,
  « Clients and Servers », 2 joueurs (`DebugFriends` sur chacun, REJOINDRE l'autre).

## Emplacement TENUE de l'Inventaire (#521)

Depuis l'Inventaire Podium, 3e emplacement (TENUE) avec `InventoryRules.OUTFITS_ENABLED`, même langage visuel (non vérifié en jeu : tenues masquées). Avant, troisième onglet de l'écran d'équipement (« 3 · TENUE »), après SNIPER et COUTEAU : carte D'ORIGINE puis tenues
possédées, chacune avec un portrait du buste habillé (`UIKit.outfitPortrait`) et sa rareté. Survoler une carte habille
le personnage de l'accueil (`MenuScene.previewOutfit`), cliquer l'équipe ; quitter l'onglet remet la tenue équipée.
Pas de rendu d'arme dans cet onglet. L'achat se fait au shop, sur le portant à vêtements (voir « Portant des tenues ») :
l'écran d'équipement ne montre que les tenues possédées, comme pour les armes.

## Règles des écrans secondaires

- Rien ne se tire (#130) : souris système, un clic agit tout de suite. Un curseur de réglage se place d'un clic, puis se glisse.
- Réglages en partie (menu en partie, touche P) : mêmes réglages en surcouche Podium sur le voile du menu (`SettingsModal`).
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
  la qualité graphique minimale et maximale.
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
  (`aimAngles`). Depuis #308 elle est tournée de 20° vers la gauche (`CHARACTER_YAW`) : le personnage passe au tiers
  droit de l'image et laisse la gauche à l'écran d'équipement. Un lacet plutôt qu'un décalage (`shift`) : la caméra
  ne bouge pas, elle ne risque pas d'entrer dans un mur du couloir. Hors de l'onglet ARMES, le lacet revient à 0 en
  douceur (`MenuScene.setCentered`, appelé par `MainMenu.setPage`) : le personnage repasse au centre, derrière le bloc
  de l'écran ouvert. **Depuis l'Inventaire Podium**, la scène n'est plus rendue sur l'accueil (`MenuScene.setHidden`, fond opaque) et réapparaît directement centrée sur les autres pages (lacet posé, sans pivot). Flou du fond : `DepthOfFieldEffect` posé sous la caméra le temps du menu.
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

**Masqué du 15/12/2026 au 21/12/2026, rallumé par #730** (caisses de saison) : interrupteur
`EconomyRules.SHOP_ENABLED`, aujourd'hui `true`. Onglet SHOP, « + » des gemmes et onglet EFFET
reviennent ; les tenues restent masquées (`InventoryRules.OUTFITS_ENABLED`, #704). Ce qui suit décrit l'état coupé, à
retrouver en remettant l'interrupteur à `false`. Coupé, le menu n'a plus d'onglet SHOP (ARMES ·
INFOS · APPRENDRE · JOUER · RÉGLAGES · FEEDBACK), ni « + GEMMES » (inaccessibles avec le shop).
Le solde en dollars en haut à droite et le « +N $ » de fin de manche restent visibles depuis #736 (interrupteur
`EARNING_ENABLED`, voir « Dollars ») ; les gemmes ne s'affichent nulle part. Les tenues restent masquées par leur
propre interrupteur (`InventoryRules.OUTFITS_ENABLED`, #704 : pas d'onglet TENUE). L'onglet EFFET de l'équipement
est masqué par `SHOP_ENABLED` (les effets viennent des caisses) ; avec le shop, l'Inventaire Podium a son emplacement EFFET (section « Inventaire »).
Le code des écrans (`ShopScreen`, `ShopRoulette`, `ShopResult`, `CreditPackWindow`) reste en place,
construit mais jamais ouvert. Réactiver : `SHOP_ENABLED = true` (côté serveur aussi, cf. `docs/economie.md`) ; les
écrans qui reviendront sont décrits par les sections Podium « Shop », « Roulette d'ouverture » et « Résultat d'une
ouverture » plus haut.

## Shop : salle de présentation (#347)

**Retirée en #792 (20/12/2026, décision de l'utilisateur : remplacée par la page Shop Podium et la roulette 2D).** Code
supprimé (`ShopScene`), sauf la caisse habillée (`CrateModel`). Section gardée pour l'historique et les pièges.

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

- **Historique, remplacé par les caisses de saison (#730, `docs/economie.md` « Caisses de saison ») :** ce qui suit
  décrit les caisses par arme vendues jusqu'au 21/12/2026.
  **Composition d'une caisse (choix de l'utilisateur, 17/11/2026) : 4 COMMUNS, 3 RARES, 2 EXCEPTIONNELS, 1 LÉGENDAIRE**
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

**Retirée en #792 (20/12/2026, « ça ne colle pas avec le style du design ») : remplacée par la roulette 2D** (section
Podium « Roulette d'ouverture »). Code supprimé (`CrateOpening`, `CrateOpeningRules`, `ShopScene.playOpening`, debug
`DebugCrateOpeningTime`). Section gardée pour l'historique.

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
  `DebugInventory = "default"` (contexte serveur) ; `DebugDollars` et `DebugGems` donnent des dollars et des gemmes ; `DebugMission = "reset"` (contexte serveur) remet les
  missions du jour à zéro, « Se connecter » comprise (#731).

## Portant des tenues (#543)

**Retiré en #792 avec la salle 3D** (code supprimé : `OutfitRack`, `OutfitRackRules`, `OutfitShopPanel` ; l'achat
`BuyOutfit` reste côté serveur). À refaire en Podium avec le retour des tenues (#704). Section gardée pour l'historique.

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

## Missions du jour (#731, charte Podium)

Règles et montants : `docs/economie.md`, « Missions du jour ». Code : `MissionsPanel` (trois présentations),
`MissionPanelRules` (cotes selon l'échelle, textes d'avancée ; testées), `DollarFlight` (vol des billets), `CrateArt`
(caisse rendue, partagée avec le shop). Remplacent le bloc « Récompense du jour » (#616), posé sous le solde.

**Maquettes** : `Lobby`, `Jeu-Classement` et `Fin` de la refonte #772 (commit `688863a6`), dessinées dans une charte
annulée depuis (#791). Leur contenu et leur place sont gardés, les pièces sont celles de Podium. **Jamais sur le HUD**.

- **Lobby** (pied de la colonne de gauche) : en-tête « MISSIONS DU JOUR » et « NOUVELLES DANS 9 H 12 », quatre tuiles de
  363 x 69 px deux par deux (la maquette en a quatre de front : la colonne Podium n'a que 732 px). En cours : nom,
  « 4 / 10 », gains, barre blanche de 5 px. Finie : toute la tuile devient un bouton jaune incliné : nom de la mission,
  puis RÉCUPÉRER et ses gains (empilés sur trois lignes sous l'échelle 0,47, téléphones).
  Récupérée : nom éteint et « Récupéré ✓ ». Quatrième tuile « Finir les trois · +1 caisse basique », puis « À ouvrir au
  shop » (masquée avec le shop). La liste d'amis défile dans ce qui reste.
- **Au clic** : solde figé, tuile éteinte pendant l'écriture, puis 8 liasses volent de la tuile au solde, qui compte dès la
  première. Sous la barre du menu (`MainMenu.showNotice`) : un refus en rouge, une caisse gagnée en jaune.
- **Tab** (à gauche du classement, haut calé sur la barre jaune, 339 px) : nom, avancée, barre ; « ✓ » et barre jaune une
  fois finie, « À RÉCUPÉRER AU MENU » si une récompense attend ; case de la caisse dessous.
- **Fin de round** (sous le niveau de compte) : une colonne par mission.
- **Téléphone** (échelle sous 0,7) : tuiles du lobby d'au moins 40 px réels de haut (114 px de maquette au plus) ; Tab
  agrandi jusqu'à 1,4 fois, dans la place que laisse un écran plus long que 16:9 ; fin de round sans « Se connecter »,
  les deux autres en plus grand.
- Un panneau ne se redessine que s'il est affiché (`setActive`) : l'attribut `Missions` change à chaque kill.
- **Studio** : `DebugMission` (attribut Player, contexte serveur) = `"reset"`, `"<id>:<n>"`, `"claim:<id>"`.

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
  parleraient de caisses inertes) (avant #792, la salle 3D ne réagissait plus non plus à la souris). Un voile plein
  écran (`Scrim`, 0,35) passe sous le voile central : sans lui, les étiquettes claires de la vitrine ressortaient sur
  les côtés et concurrençaient les packs (vu dans Studio). Un clic sur un prix : le serveur ouvre le prompt de Roblox ; un refus s'affiche
  sous les packs (étiquette rouge d'impact, 3 s), les gemmes reçues en ambre (« +100 GEMMES »).
- Le prix en Robux s'écrit « R$ » : pas d'icône Robux dans les polices de l'interface.

## Écran de chargement et volets « DÉPLOIEMENT » (#480, charte Podium #792)

Maquette `V-Chargement` (`.png`, `.html`). Une seule page, `src/first/LoadingPage.luau` (ReplicatedFirst : ne dépend que
de `LoadingRules`, sans UIKit, ReplicatedStorage n'étant pas encore là au lancement), construite par l'écran de
chargement (`LoadingScreen`, DisplayOrder 60) et par les volets d'entrée en partie (`ui/Transition`, DisplayOrder 50).
Code : `src/first/` (`ReplicatedFirst`), cf. `docs/architecture.md`.

- **Page** (cotes 1080p, une `UIScale` min(largeur / 1920, hauteur / 1080), comme `UIKit.podiumRoot`) : encre, grand bloc
  `P.Slab.Home` sur toute la hauteur (pied à x 840, rayures noires à 10 %, filet jaune à x 816) ; colonne à x 60 :
  pastille jaune (y 225, 39 px) avec le moment (CHARGEMENT, DÉPLOIEMENT, ENTRAÎNEMENT, RETOUR EN PARTIE, REJOINDRE UN
  AMI), nom de la map en Oswald 180 (y 282 ; « SURF FFA » tant que la map n'est pas connue), « FREE FOR ALL · 5
  MINUTES » (Roboto 700 22 gris, y 462), barre de 10 segments inclinés de 20° (y 566, 18 px), carte ASTUCE (y 718, filet
  jaune, hauteur suivant le conseil) ; vignette de la map (`LoadingRules.THUMBNAILS`, 600 x 338, cadre d'encre de 9 px,
  ombre jaune décalée de 21 px) ancrée à 171 px du bord droit, y 321. Jetons copiés de `UITheme.Podium`, le test de
  `LoadingRules` vérifie qu'ils le suivent.
- **Données réelles** : map, infos et conseil viennent du client (`GameStateController.loadingDetails` : map jouée, ou
  celle de la manche suivante après une fin de manche ; durée `GameConfig.ROUND_DURATION` ; conseils de l'écran de mort
  #291 aux touches du joueur, le suivant à chaque affichage, pour tous les joueurs). Au lancement, la page s'ouvre sur
  « SURF FFA » sans vignette ni conseil à la première image, puis se remplit dès que le client a démarré
  (`LoadingScreen.setDetails`, dans `init.client`).
- **Barre d'attente** : 3 segments jaunes qui vont et viennent (`LoadingRules.sweepStart`), pas de pourcentage : la
  progression de Roblox avance mal, bloquée puis par sauts. Pas de ligne « CHARGEMENT DE LA MAP 70 % » (rien de réel à y
  mettre).
- **Apparition et retrait** : fondu de toute la page en `Motion.Shutter` (0,45 s, durée des anciens volets : le temps
  avant jeu ne change pas). Une apparition très rapide (entre deux manches, 0,03 s mesuré) retire la page avant qu'elle
  se voie, comme les anciens volets.
- **Lancement (« CHARGEMENT ») :** affiché à la première image à la place de l'écran de Roblox, levé quand le jeu est
  chargé et la scène du menu construite et préchargée (`MenuScene.isReady`, `ContentProvider:PreloadAsync` de la copie
  de la map et du personnage), au moins 0,8 s pour ne pas clignoter, au plus 30 s quoi qu'il arrive.
- **Téléportation (« ENTRAÎNEMENT » / « RETOUR EN PARTIE ») :** `TrainingClient` confie une copie de la page à Roblox
  (`TeleportService:SetTeleportGui`, barre arrêtée) avant la demande, l'affiche quand le serveur répond `teleporting`, la
  retire sur `failed` (ou 30 s sans départ). À l'arrivée, `Loading.client` remontre la page avec le libellé lu dans les
  données de téléportation (`{ training = boolean }`), à la place du gui de Roblox. Ne se vérifie que dans le jeu publié
  (non vérifié en charte Podium).
- **Arrivée sur l'entraînement :** le client demande tout de suite l'apparition ; sous l'écran de chargement,
  `Transition.close` affiche sa page d'un coup, puis l'écran se retire sans animation (`uncover(true)`). Piège : la
  scène du menu n'y est jamais finie (le menu se referme aussitôt), l'écran se lève donc aussi dès que le client a
  quitté le menu ; sans ça, il restait 30 s.
- **Mesure du temps avant jeu** (Studio, simulateur 1920 x 1080, repères `[Loading]` de la sortie, Studio seulement) :
  écran du lancement levé après 3,62 / 3,52 / 3,49 s avant la charte Podium (médiane 3,52), 3,91 / 3,66 / 4,21 / 3,68 /
  3,51 / 3,45 s après (médiane 3,67) : plages qui se recouvrent, écart dans le bruit de Studio. Page fermée de 0,13 à
  0,15 s à l'entrée par `DebugPlaytest` avant, 0,14 à 0,16 s après ; 0,03 s entre deux manches avant comme après. Page :
  207 instances (dont ~150 rayures).
- **Cotes mesurées** (`AbsolutePosition` + 58 px) : pastille x 60 y 225 à 264, titre y 282 à 444 (glyphes y 301 à 444,
  maquette 300 à 440), infos y 462 à 489, segments x 60 à 764 y 566 à 584, carte y 718 à 838 (1 ligne), vignette x 1140 à
  1740 y 330 à 668 (= maquette). 16:10 : à l'échelle 1, colonne en haut, bloc prolongé en bas ; 21:9 : vignette collée au
  bord droit, grand bloc bleu vide entre le filet et elle (règle d'ancrage, comme le lobby).
- Écarts connus avec la maquette : pas d'image floutée de la map dans le bloc (il faudrait publier une image) ; pas de
  pourcentage ni de ligne « CHARGEMENT DE LA MAP » ; barre en va-et-vient au lieu d'une progression ; « FREE FOR ALL · 5
  MINUTES » au lieu de « CHACUN POUR SOI · 8 JOUEURS » (mots du HUD, nombre de joueurs inconnu à ce moment) ; pas
  d'interlettrage ; au lancement, première image sans map ni conseil.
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
- **Lignes :** Oswald regular 18 px, ombre décalée de 2 px (texte posé sur la scène) ; nom en gras os, rouge d'impact
  pour le joueur local (« à moi »), puis le message en os. Retours locaux (débit, commandes admin) en ambre, sans nom.
  7 lignes visibles ; chacune reste 8 s puis s'efface en 1,5 s (`ChatRules.FADE_DELAY`, `FADE_TIME`).
- **Saisie ouverte :** toutes les lignes réapparaissent, fond `cornerScrim` au coin de l'écran, ligne de saisie : « TOUS »
  ambré (canal) puis le champ (os, texte d'aide atténué), filet os à 0,88 dessous. Molette : remonter le fil
  (60 lignes gardées). Un texte long passe à la ligne et le champ grandit vers le haut, le fil avec lui (piste
  écartée : `TextTruncate.AtEnd`, qui cachait la fin du texte et le curseur au-delà de ~45 caractères).
- **Bulles natives coupées** (`BubbleChatConfiguration`) : une bulle au-dessus d'une tête trahirait la position.
- **Où :** en partie (vivant ou mort) et sur l'accueil du menu ; masqué pendant le chargement, menu en partie ou
  Réglages ouverts, et sur les autres écrans du menu (blocs centrés qui occupent la même zone).
- **Au menu (accueil) :** le fil ne paraît que saisie ouverte, sur un fond plein (`MenuPanel`, `C.Scrim` à 0,03) qui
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
  d'indice (fond sombre arrondi sans bord), la touche à presser y bat elle-même (`TutorialGlyphs.render(…, bare)`).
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
- Tester le menu au tactile et à la manette : jamais essayé. Depuis #280, plus de flèches ‹ › : l'écran d'équipement se
  pilote au clic (le toucher devrait suivre `Activated`) ; rien à la manette (#276).
