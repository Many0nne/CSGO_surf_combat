# Surf FFA : refonte de l'interface, dossier d'implémentation

Ce dossier décrit **uniquement l'UX et l'UI**. L'utilisateur a validé la charte et les pages Inventaire et Shop. Les autres écrans les déclinent. Toutes les décisions visuelles sont prises : en cas de doute, suivre l'image, puis la source HTML de l'écran (cotes exactes), puis ce texte.

Ce dossier se range dans `docs/ui/refonte/` du dépôt. Il sert de référence pendant le chantier ; à l'étape 8, reporter la charte dans `docs/ui.md` puis le supprimer.

| Dossier | Contenu |
|---|---|
| `ecrans/` | une image 1280 × 720 par écran et par état |
| `sources/` | la source HTML de chaque écran : positions, tailles, couleurs et textes exacts |
| `assets/` | décor en gris, caisses détourées, `Teintes.luau` |

Les cotes sont en pixels pour **720 px de haut**, la référence de `UITheme.Layout.ReferenceHeight`. Une cote CSS = un `UDim2.fromOffset`.

## 1. Ce qui change et ce qui ne change pas

**Ne change pas :** sauvegarde, économie, règles serveur, remotes, lobby, vote, tutoriel, démo rejouée, moteur du chat, scène et caméra de mort, modèle 3D du clavier affiché, viseur et ses réglages, touches.

**Change :** l'apparence et la place de tous les écrans, plus ces points d'UX :

1. ARMES devient **Inventaire** : skins et caisses au même endroit.
2. Le menu s'ouvre sur **Jouer** (le lobby), au lancement et au retour d'une partie. L'accueil avec le personnage et la grille disparaît, son contenu est réparti entre Jouer et Inventaire.
3. Le shop n'est plus une salle 3D : des caisses à gauche, leur contenu à droite.
4. L'ouverture de caisse est une **bande plate qui défile**. Plus de scène 3D.
5. La récompense du jour devient la première mission, « Se connecter ».
6. Les pages du menu n'ont plus de bouton RETOUR : la barre du haut suffit. RETOUR reste dans les Réglages ouverts en partie et dans les packs de gemmes.
7. Les catégories de Réglages et d'Infos passent dans une colonne à gauche.

**La logique qui manque encore** (missions, caisses en dollars, stock de caisses) relève des issues #731 et #730. Si elle n'est pas là, livrer les écrans sans ces blocs et ne rien simuler. `EconomyRules.SHOP_ENABLED` et `InventoryRules.OUTFITS_ENABLED` gardent leur valeur ; shop masqué, l'onglet Shop, la tuile Caisses et « Finir les trois » sont masqués aussi. Si Tenue ou Effet reviennent, ils s'ajoutent en emplacements 3 et 4 dans la colonne de l'inventaire, avec le même composant.

## 2. Règles remplacées dans `docs/ui.md`

Cette charte remplace ces règles de #308. Les mettre à jour dans la même PR :

| Avant | Maintenant |
|---|---|
| L'ambre dit « là où je suis » | L'ambre dit **« ce que tu dois faire »** ; l'os dit « là où tu es » |
| Oswald partout | Oswald pour les noms, chiffres et boutons ; **Titillium Web** pour le reste |
| Tout en capitales | Capitales pour les titres et les boutons seulement |
| Ombre portée de 3 px dans les menus | Aucune ombre de texte dans les menus ; gardée en partie |
| Rouge d'impact au survol et pour « moi » dans les menus | Rouge **en partie seulement** ; « moi » = ligne en os plein |
| Filets et contours os | Aplats. Seul contour : l'anneau de la carte regardée |
| Map et personnage derrière les menus | Décor de rampes gris, teinté ; le personnage ne reste que dans Jouer |

**Toujours valables :** pas d'élément incliné, pas de sang, pas de traînée de vitesse, texte de 16 px au minimum, JOUER plus gros mais sans boîte, pas de clavier 2D, pas de panneau de score permanent, jamais de CanvasGroup pour les fondus.

## 3. Jetons

À mettre dans `UITheme.luau`. Les noms existants gardent leur valeur sauf mention.

```lua
-- Colors
Accent      = rgb(242, 169, 0)    -- #F2A900 ce que tu dois faire
AccentHover = rgb(255, 194, 31)   -- existe
AccentPress = rgb(217, 150, 0)    -- existe
Bone        = rgb(243, 233, 220)  -- #F3E9DC là où tu es, titres, texte
TextSoft    = rgb(207, 203, 196)  -- #CFCBC4 texte secondaire (était 196, 200, 206)
Ground      = rgb(21, 24, 28)     -- #15181C texte sur os et sur ambre
Night       = rgb(22, 24, 29)     -- #16181D fond (nouveau)
Veil        = rgb(12, 14, 18)     -- #0C0E12 voiles et panneaux (nouveau, remplace Scrim)
HitRed      = rgb(226, 58, 40)    -- #E23A28 en partie seulement
HitRedSoft  = rgb(255, 106, 88)   -- #FF6A58 petit texte rouge sur fond sombre (nouveau)
NeutralTint = rgb(138, 143, 156)  -- #8A8F9C décor sans skin (nouveau)

-- Fond des cartes selon la rareté
CardLegendary   = rgb(76, 34, 38)   -- #4C2226
CardExceptional = rgb(56, 36, 75)   -- #38244B
CardRare        = rgb(34, 50, 90)   -- #22325A
CardCommon      = rgb(46, 50, 57)   -- #2E3239
CardOrigin      = rgb(35, 38, 44)   -- #23262C
```

Losanges de rareté, 8 × 8 px tournés de 45°, espacés de 4 px : légendaire 4 `#EB4B4B`, exceptionnel 3 `#AA46DC`, rare 2 `#4678E6`, commun 1 `#96A0AC`. Le nombre double la couleur pour les daltoniens.

| Surface | Couleur | BackgroundTransparency |
|---|---|---|
| Panneau, choix au repos | Veil | 0,40 |
| Bouton secondaire | Bone | 0,84 |
| Choix d'un réglage au repos | Bone | 0,90 |
| Filet entre deux lignes, 1 px | Bone | 0,88 |
| Piste d'une barre | Bone | 0,78 (en partie 0,70) |

### Texte

| Rôle | Police | Taille |
|---|---|---|
| Nom du skin, de la caisse ou de l'état | Display, capitales | 68 à 72 (88 pour un skin obtenu et le nom de la map) |
| Titre d'une page à lire | Display, capitales | 56 |
| Bouton | Display, capitales | 24 |
| Chiffre mis en avant | Display | 22 à 34 |
| JOUER dans la barre | Display, capitales | 26 |
| Onglet, nom de carte, libellé | BodySemi ou BodyBold | 18 |
| Phrase | BodySemi | 18 à 20 |
| Détail | BodySemi | 16, plancher |

Roblox plafonne `TextSize` à 100 : avec l'échelle par `UIScale`, rester sur ces valeurs.

## 4. Le décor teinté

- Publier `assets/scene.png` (1600 × 900, gris) en une seule image, préchargée avec le menu.
- Un `ImageLabel` plein écran, `ScaleType = Crop`, dont **`ImageColor3` reçoit la teinte du skin** : `assets/Teintes.luau`.
- La teinte suit la carte regardée, pas seulement l'équipée. Transition 0,4 s, Quad Out.
- Sans skin, ou sans caisse : `NeutralTint`. Une caisse prend la teinte de son skin le plus rare. Jouer, Réglages, Infos, Apprendre et Feedback prennent celle du sniper équipé.
- Pages vitrine (Inventaire, Shop) : voile `Veil` vertical. Opacité 0,45 en haut, 0 de 90 à 270 px, 0,62 à 440 px, 0,82 en bas.
- Pages à lire (Réglages, Infos, Apprendre, Feedback) : voile uniforme, opacité 0,62.
- Jouer : dégradés propres, cotes dans `sources/Lobby.dc.html`.

Un nouveau skin doit avoir sa teinte dans `Teintes.luau`. Ajouter un test qui échoue s'il en manque une ; à l'exécution, se rabattre sur `NeutralTint`.

Les caisses sont de simples images : `assets/caisse_*.png`, une par type (`base`, puis séries 1 et 2 de l'AWP et du M9). Les publier avec le décor.

## 5. Composants

Image : `ecrans/Composants.png`. Tous sont rectangulaires, sans arrondi ni contour.

| Composant | Repos | Survol | Appui | Indisponible |
|---|---|---|---|---|
| Bouton principal, 220 × 56 | Accent, texte Ground | AccentHover | AccentPress, échelle 0,97 | Bone à 0,92, texte Bone à 0,55 |
| Bouton secondaire, 220 × 56 | Bone à 0,84 | Bone à 0,74 | Bone à 0,90, échelle 0,97 | comme ci-dessus |
| Carte de skin, 5 par ligne, 12 px d'écart | fond de rareté | anneau 3 px Bone à 0,55 | échelle 0,97 | sans objet |
| Choix (emplacement, catégorie, caisse) | Veil à 0,40 | Veil à 0,20 | échelle 0,97 | opacité 0,6 |
| Onglet du haut | TextSoft | Bone | Bone | sans objet |

- **Actif** : carte regardée = anneau intérieur Bone de 3 px. Choix actif = aplat Bone, texte Ground. Onglet et filtre actifs = trait Bone de 3 px dessous.
- **Équipé** : étiquette Bone en haut à droite, 22 px de haut, coche et « Équipé ». Possédé dans le shop : même étiquette en TextSoft, coche seule.
- **Focus manette** : anneau Bone de 3 px, à 3 px à l'extérieur du composant, via `SelectionImageObject`.
- **Un seul grand bouton ambre par écran.** Exceptions : les packs de gemmes (quatre achats de même rang), et RÉCUPÉRER sur une mission finie.
- **Pastille** ambre, 22 px de haut : un nombre de choses à faire. Elle disparaît à zéro.
- **Réglage à choix** : toutes les options visibles côte à côte, 40 px de haut, 112 px de large au minimum, 2 px d'écart. Remplace les flèches ‹ ›.
- **Curseur** : piste de 4 px, partie remplie Bone, bouton rond de 22 px, zone cliquable de 44 px. Valeur à droite en Display 22.
- **Touche** : boîte Bone de 40 px. En attente : Accent avec « Appuie… ». Un refus affiche son motif à la place pendant 1,5 s.
- **Messages ponctuels** : ils remplacent la ligne sous le titre pendant 4 s, en Bone. Plus de bandeau sous les onglets.
- **Zone cliquable** : 44 px au minimum ; si le visuel est plus petit, agrandir la zone invisible.

### Animations, avec `UITheme.Motion`

| Moment | Réglage |
|---|---|
| Survol | Hover |
| Appui | Press, échelle 0,97 |
| Changement de page | le contenu entre en fondu avec 12 px de montée, Enter ; l'ancien sort en Exit ; barre du haut et décor ne bougent pas |
| Trait de l'onglet | glisse jusqu'au nouvel onglet, Nav |
| Arme, nom et rareté quand on regarde un autre skin | fondu croisé, Color ; pas de glissement |
| Pastille ou solde qui change | Pop |
| Grille de cartes | apparition d'un bloc, sans décalage carte par carte |

Réglage Roblox « mouvement réduit » (`GuiService.ReducedMotionEnabled`) : fondus seulement, et l'ouverture de caisse montre directement le résultat.

## 6. Gabarit des pages du menu

- **Barre du haut**, à partir de x = 268 (après les boutons Roblox) : Inventaire, Shop, Infos, Apprendre, JOUER, Réglages, Feedback. 13 px de marge de chaque côté d'un onglet, 60 px de haut, pas de séparateur. La mention « SURF FFA / COMBAT DE SURF » disparaît.
- **Solde** à droite, marge 40 px : dollars, gemmes, avec les icônes du jeu (`WalletRules.DOLLAR_ICON`, `GEM_ICON`). Les icônes de la maquette sont des substituts. Dans le shop seulement, un « + » de 44 × 40 ouvre les packs.
- **Colonne de gauche** : x = 40, largeur 248, y = 84. Elle sert toujours à choisir.
- **Zone principale** : x = 328, largeur 912.
- **Pages simples** (Apprendre, Feedback) : bloc à x = 320.
- **Boutons de bas de page** : y = 632.

### Autres formats d'écran

- Menus : échelle = `min(hauteur / 720, largeur / 1280)`, entre 0,6 et 1,6. Le bloc de 1280 px est centré, le décor couvre tout l'écran. Sous 0,6, la zone principale défile verticalement et la barre du haut reste fixe.
- Écrans ultra-larges : le bloc reste centré, les panneaux ne s'étirent pas.
- HUD : règle actuelle inchangée (`scaledRoot`, échelle du HUD), éléments calés sur leurs bords.

## 7. Écran par écran

### Menus

| Images | Fichiers à reprendre | Comportement |
|---|---|---|
| `Inventaire`, `Inv-Skin` | `EquipmentScreen` | Un clic sur une carte la **regarde** ; ÉQUIPER l'équipe. Double-clic = équiper. Déjà équipé : coche et « ÉQUIPÉ » à la place du bouton. Filtres affichés à partir de 5 cartes. Ordre : d'origine, équipé, puis les plus récents |
| `Inv-Couteau`, `Inv-SansSkin` | `EquipmentScreen` | Sous l'emplacement Couteau, la liste des modèles possédés. Un modèle sans skin montre sa carte d'origine et « Pas encore d'autre skin pour ce couteau. » |
| `Inv-Caisses`, `Inv-Vide` | `EquipmentScreen` | Tuile Caisses collée en bas de la colonne, pastille = nombre à ouvrir. Vide : explication et VOIR LE SHOP |
| `Shop`, `Shop-Skin`, `Shop-Dollars`, `Shop-Manque` | `ShopScreen`, retirer `ShopScene` | Cliquer un skin du contenu le montre en grand, avec sa chance et le remboursement du doublon ; « ‹ Voir la caisse » revient. Le bouton dit toujours l'action et le prix. Caisse déjà en stock : OUVRIR LA TIENNE en ambre, ACHETER en secondaire. Solde trop bas : « Il te manque N », non cliquable |
| `Shop-Gemmes` | `CreditPackWindow` | Quatre packs, prix lus dans le catalogue, jamais écrits en dur |
| `Ouverture`, `Ouv-Nouveau`, `Ouv-Doublon` | `CrateOpening` | Voir 7.1 |
| `Lobby`, `Lobby-Solo`, `Lobby-Attente` | `LobbyScreen`, `StatsCard`, `DailyRewardBlock` | Ta ligne est en os plein, l'hôte est premier. Les vraies photos de profil remplacent les initiales. Le personnage garde le rendu 3D actuel, cadré comme sur l'image. Missions en bas |
| `Deploiement`, `Chargement` | `Transition`, `LoadingScreen` | Mêmes volets et durées ; fond Bone, texte Ground en Display 64, curseur de 200 × 3 px. `SunWhite` disparaît |
| `Reglages`, `Reg-*` | `SettingsMenu`, `MenuPage` | Une ligne = 54 px. RÉTABLIR ne touche que la catégorie ouverte, et jamais la langue |
| `Infos`, `Infos-*` | `InfosScreen` | Deux colonnes de six commandes, sans défilement. Les touches viennent toujours d'`InfosRules` |
| `Apprendre` | `LearnScreen`, `DemoPlayer` | Lecteur de 640 × 360 comme aujourd'hui ; la légende sort de l'image et passe dessous |
| `Feedback`, `Feedback-Rempli` | `FeedbackScreen` | ENVOYER est grisé jusqu'à 10 caractères, avec « Encore N caractères ». Après l'envoi, « Merci, ton message est envoyé. » et le champ se vide |

Titre et phrase du lobby :

| État | Titre | Phrase |
|---|---|---|
| Seul | Prêt en solo | Lance seul ou invite tes amis |
| Hôte à deux | Prêts à deux | Lancer fait entrer tout le groupe |
| Hôte à trois et plus | Prêts à {n} | Lancer fait entrer tout le groupe |
| Invité, hôte dans le lobby | En attente | {nom} est l'hôte, la partie démarre quand il lance |
| Invité, hôte en partie | {nom} est en partie | Lance pour le rejoindre |
| Invité, hôte au menu | {nom} est au menu | Tu peux lancer seul |

Liste d'amis : « Chargement des amis… », « Aucun ami à afficher », « Liste d'amis indisponible ». Elle défile verticalement au-delà de cinq.

Réglages :

- Les deux lignes de la molette deviennent une seule, « Arme suivante à la molette » : Vers le bas (`previous`), Vers le haut (`next`), Aucune (`off`).
- « Échelle du HUD » et « Affichage des touches » restent dans Graphismes.
- La couleur du viseur est un choix de six pastilles.

#### Contenu d'une caisse

- **Le nombre de skins est libre.** Les dix de la maquette sont un exemple : le « 10 » des textes se calcule toujours.
- Une caisse en dollars peut contenir un bon skin qui figure aussi dans une caisse en gemmes. La caisse en gemmes contient beaucoup plus de skins rares et beaucoup moins de communs. Le catalogue décide, l'écran affiche.
- Shop : deux lignes de cinq cartes visibles ; au-delà, la grille défile verticalement, du plus rare au plus courant.
- Inventaire, « Peut contenir » : dix vignettes visibles ; au-delà, la rangée défile horizontalement.
- Les chances par rareté au-dessus de la grille sont la somme des chances des skins de cette rareté. Une rareté absente de la caisse n'est pas affichée.

#### 7.1 Ouverture d'une caisse

1. Le serveur tire le skin **avant** l'animation ; la bande ne fait que le montrer.
2. Bande de 40 cartes, 220 px de large, pas de 232 px, 168 px de haut. Le gagnant est la 35e. Les autres cartes suivent les vraies chances de la caisse : pas de faux « presque gagné ».
3. Défilement de 5,2 s, courbe proche de `cubic-bezier(.1, .72, .12, 1)`, soit Quint Out. L'arrêt tombe au hasard à ± 0,35 carte du centre. Pause de 0,7 s, puis le résultat.
4. Recycler huit cartes au lieu d'en créer quarante.
5. PASSER va au résultat à tout moment.
6. Résultat : le décor prend la teinte du skin, l'arme en grand, « Nouveau skin » ou « Déjà possédé » avec le remboursement. Boutons : ÉQUIPER, OUVRIR LA SUIVANTE s'il en reste, CONTINUER.

### En partie

| Images | Fichiers | Ce qui change |
|---|---|---|
| `Jeu-Hud` | `RoundHUD`, `KillFeed`, `WeaponBar` | Voir 7.2 |
| `Jeu-Vitesse` | `Speedometer`, `RoundHUD` | Série sous le chrono |
| `Jeu-Lunette` | `ScopeOverlay` | Rien, hormis les textes du HUD |
| `Jeu-Titre` | `RoundHUD` | « Map » en os, nom en 88 px, plus de trait ambre. Toujours 2,5 s |
| `Jeu-Chat` | `ChatFeed` | Noms en TextSoft, le tien en Bone, « Tous » en étiquette Bone. Place et comportement inchangés |
| `Jeu-Tactile` | `TouchControls` | Aplats sans contour ; un bouton appuyé passe en Bone, texte Ground. Le compteur de vitesse monte en haut à gauche (y = 96), car le stick occupe le bas . Clavier affiché masqué |
| `Jeu-Classement` | `RoundHUD` | Voir 7.3 |
| `Jeu-Elimine`, `Jeu-Chute` | `RoundHUD`, `DeathCamera` | « Éliminé par » en HitRedSoft, nom, arme et tête, décompte. Le conseil de débutant remplace « Réapparition » |
| `Jeu-Menu`, `Jeu-Reglages` | `InGameMenu`, `SettingsMenu` | Trois boutons de 320 px au centre, voile Veil à 0,22. Le chrono reste visible |
| `Fin`, `Fin-*` | `RoundHUD`, `MapVotePanel` | Voir 7.3 |
| `Jeu-Action` | `HighlightPlayer` | Bandes noires de 76 px ; libellés TextSoft, noms Bone |
| `Jeu-Tutoriel` | `TutorialHUD`, `TutorialGlyphs` | Textes seulement. Les touches à presser gardent leur cadre ambre : c'est « ce que tu dois faire » |
| `Jeu-Entrainement` | `TrainingClient` | Démo à la même place ; aide en dessous avec la touche en boîte |

`PrisonHUD` : appliquer les jetons, ne rien déplacer.

#### 7.2 HUD

L'utilisateur est content du clavier et du compteur de vitesse. **Ne pas les redessiner.**

- **Clavier affiché** : aucun changement.
- **Compteur de vitesse** : mêmes place, taille et barre crantée. Seuls les libellés et le remplissage passent de l'ambre à l'os. Rouge au palier MACH, comme aujourd'hui.
- **Chrono et rang** : même place. Les libellés « FREE FOR ALL » et « RANG » disparaissent, le rang s'écrit « 3e / 8 ». Rouge et clignotant sous 30 s.
- **Fil des kills** : le nom de l'arme devient sa silhouette (`UIKit.weaponSilhouette`), 58 px pour l'AWP, 44 px pour un couteau. Tes lignes gardent la bande rouge.
- **Barre d'armes** : nom à gauche de la silhouette, numéro en boîte. Arme en main : boîte Bone. Le trait rouge disparaît. Toujours masquée après 2,5 s.
- **Aucune mission sur le HUD**, même quand elle avance ou se termine. En partie, les missions ne se voient qu'avec Tab, puis à la fin du round.
- L'ombre des textes (2 px, 4 px pour la vitesse) et les fonds sombres de coin restent : le décor peut être clair.
- Les images montrent le HUD à 100 % et le viseur par défaut.

#### 7.3 Classement et fin de round

Le même tableau sert aux deux, pour que l'œil retrouve tout à la même place : x = 328, largeur 912, colonnes Rang 64, Joueur, Kills 100, Morts 100, K/M 100.

- **Ta ligne est en os plein.** « BOT » en TextSoft devant le nom. Le premier n'a plus de couleur à part.
- Tab : lignes de 52 px, voile Veil à 0,22. **Viseur, clavier, vitesse, barre d'armes et fil des kills sont masqués** tant que Tab est tenu ; le chrono reste. Missions dans la colonne de gauche.
- Fin de round : lignes de 32 px. Colonne de gauche : ta place, tes chiffres, ton gain, tes missions. Votes en dessous.
- Titres : « {nom} remporte le round », « Victoire / Tu remportes le round », « Égalité / {nom} et {nom}, {n} kills », « Aucun vainqueur ».
- Vote : la map choisie par le joueur a son bandeau en os. Fin du vote : les autres passent à 30 % d'opacité, la retenue affiche « Choisie », le titre devient « Prochaine map : {nom} ».

## 8. Textes et langues

- Les libellés changent de casse : modifier les clés françaises et `src/shared/Locale/en/*`. Les boutons et titres gardent leurs capitales. `tests/specs/Locale.spec.luau` doit passer.
- Le tiret cadratin « — » ne sert plus que pour une valeur absente.

| Français | Anglais |
|---|---|
| Inventaire / Caisses / à ouvrir | Inventory / Crates / to open |
| Tes caisses / Aucune caisse / Comment en avoir | Your crates / No crates / How to get some |
| Termine les trois missions du jour pour gagner une caisse, ou achète-en une au shop avec tes dollars. | Finish all three daily missions to earn a crate, or buy one in the shop with your dollars. |
| Pas encore d'autre skin pour ce couteau. | No other skin for this knife yet. |
| 1 skin au hasard parmi {n} / Peut contenir | 1 random skin out of {n} / May contain |
| Contenu {n} / {total} possédés | Contents {n} / {total} owned |
| Tu en as déjà {n} / OUVRIR LA TIENNE | You already have {n} / OPEN YOURS |
| Il te manque {n} / Si doublon +{n} | You need {n} more / Duplicate: +{n} |
| Nouveau skin / Déjà possédé | New skin / Already owned |
| PASSER / OUVRIR LA SUIVANTE / CONTINUER | SKIP / OPEN NEXT / CONTINUE |
| Missions du jour / Nouvelles dans {h} h {m} | Daily missions / New ones in {h}h {m} |
| Se connecter / Finir les trois / +1 caisse base | Log in / Finish all three / +1 base crate |
| Prêt en solo / Prêts à deux / En attente | Ready solo / Ready as two / Waiting |
| Arme suivante à la molette / Vers le bas / Vers le haut | Next weapon on wheel / Down / Up |
| Encore {n} caractères / Merci, ton message est envoyé. | {n} more characters / Thanks, your message was sent. |
| Ton round / sur {n} / Gagné | Your round / out of {n} / Earned |
| Vote pour la prochaine map / Choisie | Vote for the next map / Chosen |

## 9. Valeurs d'exemple

Ne pas les recopier comme des réglages du jeu : chances et prix des caisses en dollars, objectifs et gains des missions, amis, scores, skins possédés, soldes. Les chances des caisses en gemmes, les remboursements et les prix viennent du catalogue.

Finir les trois missions donne bien une caisse. En attendant une décision contraire de l'utilisateur : la caisse de base gagnée avec les trois missions est une AWP ou une M9, au hasard.

Les captures de jeu derrière le HUD sont les siennes, nettoyées à la main : de petites traces sont normales. Sur les skins, les caisses et le clavier, le jeu garde ses vrais rendus.

## 10. Ordre conseillé

Une PR par étape, chacune vérifiable seule.

1. Jetons, polices, composants dans `UITheme` et `UIKit`, section « charte » de `docs/ui.md`.
2. Décor teinté et Inventaire. **Faire valider à l'utilisateur dans Studio avant de continuer** : c'est là que la charte se juge en vrai.
3. Barre du haut, Jouer, transitions.
4. Réglages, Infos, Apprendre, Feedback.
5. HUD, classement, élimination, menu en partie.
6. Fin de round, vote, meilleure action, tutoriel, entraînement, tactile.
7. Shop et ouverture, si `SHOP_ENABLED` est prévu.
8. Ménage : salle du shop, scène d'ouverture 3D, accueil, anciens composants, captures de référence à refaire.

## 11. À vérifier avant chaque PR

- [ ] Capture Studio en 16:9 posée à côté de l'image du dossier : mêmes places, mêmes tailles.
- [ ] 16:10, 4:3, 21:9 et un téléphone : rien de coupé, rien sous les boutons Roblox.
- [ ] Français et anglais : aucun texte coupé, nom de joueur de 20 caractères compris (le couper par « … »).
- [ ] Au plus un grand bouton ambre, aucun rouge dans les menus.
- [ ] Chaque composant a ses états survol, appui, focus et indisponible.
- [ ] Souris, tactile et manette.
- [ ] Overlay F3 : pas plus lent qu'avant, menu et partie.
- [ ] `bash tools/check.sh` passe.

## 12. Idées non retenues ici

À ne **pas** faire sans l'accord de l'utilisateur : skin du tueur sur l'écran d'élimination, marque « ami » dans le classement et le fil des kills, marque « nouveau » sur un skin jamais regardé, essai d'un skin en vue à la première personne depuis le shop.
