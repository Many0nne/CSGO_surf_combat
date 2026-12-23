# Faire une animation de viewmodel

Méthode issue de la refonte de la M9 Bayonet (PR #46). À suivre pour toute nouvelle animation d'arme.

## La règle

**On se met d'accord sur des images et une vidéo avant de publier, jamais sur une description.** Les mots décrivent mal
un mouvement, et chaque essai en jeu coûte cher. Deux validations sont nécessaires, et la première ne remplace pas la
seconde :

1. les **poses** (images fixes) fixent la trajectoire et le cadrage ;
2. le **mouvement** (vidéo côte à côte) fixe la fluidité et le rythme.

Sur la M9, toutes les poses avaient été validées, mais la rotation de l'Equip était cassée en jeu parce que l'étape 2
avait été sautée.

**Aucune clé n'est posée sans vidéo de référence.** « Pas de vidéo de cette arme » n'est pas une exception : on prend
l'arme de la même famille dans `references/` (index plus bas), une vidéo d'un autre jeu ou d'un film pour le geste, ou
dix secondes filmées au téléphone par l'utilisateur (caméra fixe, un stylo ou l'objet réel à la main). Une planche
dessinée par Claude est une supposition, pas une référence : le Ka-Bar v3 (2026-11-11, retiré en #703) a été fait « d'une planche
validée, sans vidéo », avec le couteau CT de CS:GO disponible dans la même famille : balayage qui reste dans la moitié
droite de l'écran au lieu de traverser le cadre bras tendu, lame vue par la tranche, estoc latéral. Sans référence,
Claude interpole des poses : il n'a aucun modèle de l'anticipation, du profil de vitesse, de la profondeur ni des
sorties de cadre. Et une vidéo à juger se présente toujours avec sa vitesse (×1 puis ×0,25, comme `side_by_side.py`) :
un ralenti seul fait prendre un armé de 0,25 s pour un armé d'une seconde.

**Le seul livrable à valider est une vidéo côte à côte** référence / rendu aux mêmes instants (`side_by_side.py`). Un
rendu seul n'est jamais présenté. Quand un choix reste subjectif (vitesse, amplitude, hauteur), Claude produit deux ou
trois variantes qui ne diffèrent que sur ce paramètre, dans la même vidéo, et l'utilisateur choisit par lettre : il n'a
pas à décrire ce qu'il veut, seulement à reconnaître ce qui est juste.

## Le processus

| Étape | Ce que fait l'utilisateur | Ce que fait Claude | Ce qui est validé |
|---|---|---|---|
| 1. Référence | Fournit une vidéo et ses repères temporels | Extrait des images numérotées, reformule ce qu'il comprend | L'intention |
| 2. Poses | Corrige par numéro (« D8 : lame plus à droite ») | Rend les poses dans Studio à côté de la référence | Trajectoire, cadrage |
| 3. Mouvement | Corrige par numéro d'image | Fournit la vidéo côte à côte (×1 et ×0,25) | Fluidité, rythme |
| 4. En jeu | Valide le résultat final | Publie, met à jour le viewmodel, vérifie | Ressenti, son |

Rien n'est publié avant la validation de l'étape 3.

## Grammaire des gestes de couteau (mesurée sur CS:GO)

Relevée image par image (30 i/s) sur le couteau CT par défaut de `references/anim/csgo-couteaux-toutes-animations.mp4`
(étiquette « DEFAULT CT KNIFE » de 387,0 à 402,9 s ; avant 387,0 s c'est le **Butterfly**, sur lequel une première version de
ce tableau avait été relevée par erreur). Positions en fraction du cadre 16:9 (0,0 = haut gauche), longueurs en hauteurs
d'écran, temps depuis le début du geste, profondeur estimée par la largeur du gant (rapport au repos). Ces nombres sont les
cibles par défaut d'un geste de couteau, original ou non ; `dump_frames.py` les contrôle (voir « Contrôler le résultat »).
Une arme d'une autre famille se mesure de la même façon avant d'écrire sa première clé. Les trajectoires complètes sont
dans l'ancien `assets/kabar_viewmodel/build_viewmodel.py` (`*_ROWS`), retiré en #703 : historique git
(`git show baf50b49:assets/kabar_viewmodel/build_viewmodel.py`).

| Geste | Mesures sur la référence |
|---|---|
| Repos (395,5 s) | Garde (0,665 ; 0,775), pointe (0,46 ; 0,605) : lame **de face**, 0,40 de long, à ≈ 65° de la verticale (25° au-dessus de l'horizontale). Gant droit centré vers (0,74 ; 0,85), manche coupée par le bord bas. Poing gauche visible vers (0,41 ; 0,83), avant-bras vers le coin bas gauche. |
| Taille 1 (Shoot, 397,30 s), 1,1 s | **Aucune anticipation** : à la première image la main saute au centre-bas (0,60 ; 0,68), lame dressée vers l'avant (0,15 de long, gant 1,6 fois plus petit qu'au repos : bras tendu, loin). Balayage vers la gauche, (0,34 ; 0,83) puis (0,18 ; 0,94), **sortie en bas à gauche à 0,17 s**. Hors cadre 0,5 s. Retour en bas au centre, lame horizontale vers la gauche, qui se relève jusqu'au repos à 1,1 s. |
| Taille 2 (Shoot2, 398,50 s), 0,87 s | Revers : la main saute à gauche du centre (0,50 ; 0,68), gant 1,3 fois plus petit, puis balaie vers la droite (0,81 ; 0,78) et **sort en bas à droite à 0,17 s**. Hors cadre 0,4 s, retour par le bas à droite. La lame garde à peu près l'orientation du repos. |
| Estoc (Stab, 399,63 s), 1,07 s | En une image la main monte au centre (0,50 ; 0,58), loin (gant 1,5 fois plus petit), couteau **retourné** : pommeau à gauche, lame vers la droite, puis pointe en haut à droite. Armé tenu 0,25 s en dérivant vers (0,30 ; 0,64). **Frappe en une image** : la main plonge en (0,25 ; 0,93), plus proche, lame dressée, et sort en bas à gauche. Hors cadre 0,3 s, retour par le bas au centre, repos à 1,07 s. |
| Equip (387,07 s), ≈ 0,8 s | La vidéo coupe le début. Première image : main près du repos, lame vers le bas à gauche. Elle se relève au poignet (horizontale à 0,07 s, au-dessus de la tenue à 0,1 s), **dépasse la tenue** (lame à 40° au-dessus de l'horizontale) jusqu'à 0,35 s, puis s'y couche vers 0,75 s. La main gauche entre par le bas à 0,07 s. |
| Inspect (388,40 s), 5,6 s | Montée 0,4 s en passant brièvement par la tranche. Couteau vertical **face à la caméra** (garde (0,70 ; 0,59), pointe (0,70 ; 0,30)), tenu 1,6 s en montant lentement. Roulis de 0,3 s vers l'autre face en basculant à gauche (≈ 23° depuis la verticale), tenu 1,2 s. Retour de face en 0,3 s **par le même chemin** (le poignet revient : le tranchant passe vers le joueur à l'aller comme au retour), tenu 1,4 s. Petit coup de poignet et descente au repos en 0,3 s. **Jamais de pause sur la tranche.** |

Ce que ces mesures ont en commun, et qui vaut pour tout geste d'arme blanche :

- **La frappe tient en 1 à 3 images.** Toute la durée du geste est dans une anticipation courte (aucune pour les tailles
  du CT, un armé tenu 0,25 s pour l'estoc) et dans le retour (≥ 60 % du geste). Un armé d'une seconde est une pose, pas un coup.
- **La main sort du cadre** au moins une fois par coup, par un coin bas, et revient par le bas (au centre pour la taille 1
  et l'estoc, par le même coin pour la taille 2).
- **La profondeur travaille** : le couteau au bout du bras tendu paraît 1,5 à 2 fois plus petit que proche de la caméra.
  Une rotation sur place, à profondeur fixe, ne ressemble à aucun coup de la référence.
- **Le bras tendu se voit en entier**, en diagonale à travers le cadre, pendant la frappe et la poussée.
- **Retour au repos en moins d'une seconde** après le pic de vitesse.
- **Rien ne s'arrête au milieu d'un geste** (pas de clé `io` entre le départ et le pic : vitesse nulle = geste cassé).
- **Un roulis va et revient.** Montrer l'autre face puis revenir, c'est tourner le poignet puis le ramener : le tranchant
  passe deux fois du même côté (vers le joueur sur le CT). Enchaîner 0 → 180 → 360 fait faire un tour complet au couteau
  dans la main, ce qu'aucun avant-bras ne permet (pronation et supination font ≈ 180° à elles deux).
- **Au repos et aux pauses, la lame est de face.** La tranche et le dos ne sont jamais des poses tenues.

## Un geste original

L'originalité porte sur l'arme, la trajectoire et le rythme, pas sur la méthode : un geste inédit se décompose en
archétypes qui, eux, ont tous une référence ou une physique.

1. **Décomposer.** Une faux qui arrive de loin en tournant sur elle-même et se plante dans la main, c'est : une approche
   (objet lancé qui revient), une réception (un Equip : impact, recul, tassement) et un repos. Chaque morceau se traite
   séparément et se raccorde par `settle`.
2. **La physique d'abord.** Un objet en vol suit un arc balistique, tourne à vitesse constante et ne ralentit que dans la
   main. Vitesse angulaire, hauteur de l'arc, durée d'approche sont des nombres qu'on calcule ou qu'on simule dans
   Blender, pas qu'on devine image par image.
3. **La référence est celle du geste, pas de l'arme.** Le rappel de la hache dans God of War (2018), le marteau qui
   revient dans les films Thor, sont des références recevables pour « un objet qui revient en tournant ». Les ranger
   dans `references/` sous le nom du geste, pas de l'arme. L'utilisateur fournit un lien ou un extrait ; Claude peut en
   proposer un à confirmer.
4. **Ce qui reste subjectif se tranche par variantes**, un paramètre à la fois (vitesse de rotation, hauteur de l'arc,
   durée du tassement), dans une seule vidéo côte à côte. L'utilisateur choisit par lettre.
5. **Le fragment reproductible se filme.** La réception, le geste du poignet, un moulinet : dix secondes au téléphone
   valent mieux que dix allers-retours.
6. **La grammaire s'applique quand même** : frappe courte, sortie de cadre, profondeur, retour rapide, lame de face aux
   pauses. `dump_frames.py` le vérifie sur n'importe quel geste.

## L'AWP : mesurer deux points et reconstruire la pose

Méthode de la refonte de l'Equip, du Shoot et du Reload de l'AWP (référence CS2). Elle s'applique à toute arme longue.

- **Mesure :** relever à l'écran l'œilleton et le bout du canon sur des planches `grid.py` zoomées (`EQUIP_TRACK`,
  `SHOOT_TRACK` et `RELOAD_TRACK` dans `assets/awp_viewmodel/build_anims.py`), toutes les 1/30 s pendant un choc et toutes
  les 0,1 s ailleurs. `solve_gun` en déduit la pose de l'arme ; la profondeur vient du grossissement apparent, estimé à l'œil.
- **Le roulis est invisible sur ces deux points :** il se règle à l'œil (`BOLT_ROLL`, `RELOAD_ROLL`, `EQUIP_ROLL_LOW`).
- **Le suivi automatique ne suffit pas ici :** la soustraction du décor prend la flamme du tir pour le canon et perd le canon
  fin sur fond clair, et le suivi de l'œilleton dérive sous la main droite. Il a servi à repérer les instants, pas à mesurer.
- **Mesurer un écart au repos, pas une position :** seuls les écarts à `REF_IDLE` sont repris, ce qui absorbe la petite
  différence de cadrage entre CS2 et le jeu.
- **Tout passe par l'arme, jamais par `FakeCamera` :** quand le `PrimaryPart` du viewmodel est `FakeCamera`, cet os est recalé
  sur la caméra à chaque image (`PivotTo`) et son animation n'a aucun effet.
- **Durée :** le cycle de tir CS2 dure environ `FireDelay`, et le Reload colle à `ReloadTime`. La piste Equip dure 1,58 s
  (1,13 s de geste dans la vidéo, étirée à l'époque pour l'équilibrage), mais l'arme est utilisable dès `EquipTime`
  (1,267 s, valeur CS:GO, #404) : le tir ou la lunette coupe la fin de la piste. Une piste n'est plus étirée ni accélérée
  pour l'équilibrage, voir « Verrou d'action et longueur de piste ».
- **Inspect (`references/anim/awp showcase.mp4`, 5,30 → 10,30 s) :** pivot de profil, tenue, arme dressée lunette à
  gauche, retour. La v1, relevée toutes les 0,1 s, saccadait : 528°/s sur une image à 8,6 s, tremblement pendant la
  tenue. Trois causes, trois règles :
  - **Chaque image (1/30 s) pendant un mouvement rapide**, pas 0,1 s : à 0,1 s, un point mal lu (canon caché derrière
    la lunette, perdu dans le décor) devient une clé et la spline le suit. Pendant une tenue, au contraire, peu de points
    (un toutes les 0,6 s) : chaque relevé de plus ajoute du tremblement.
  - **Lisser avant la spline** (`smooth_table`) : un relevé à l'œil tremble de ±5 px d'une image à l'autre. σ = 0,04 s
    laissait encore l'arme réaccélérer au milieu des gestes ; 0,06 s partout, 0,09 s quand l'arme se pose lentement (fin
    du pivot), où ±5 px pèsent le plus.
  - **Roulis à clés régulières (≈ 0,25 s) et vitesse nulle à la fin :** des clés serrées faisaient accélérer le poignet
    pendant que la bascule ralentissait (creux de vitesse), et un roulis encore en mouvement à la dernière image donne un
    à-coup au retour à l'Idle. La dernière clé et l'avant-dernière doivent être presque égales.
  - **Recaler ses relevés sur `REF_IDLE`** : un autre relevé du repos tombe à quelques pixels près (6 px sur le canon
    ici). Coller seulement les images de repos sur `REF_IDLE` crée un saut en entrée et en sortie de piste.
  - **Contrôle sans rendu :** vitesse angulaire de la `Handle` image par image dans `frames_<Nom>.json`, calculée par la
    partie antisymétrique de R1ᵀ·R2 (l'`acos` de la trace est faux aux petits angles sur des matrices arrondies). Une
    rotation propre monte puis redescend ; un pic isolé, un creux au milieu d'un geste ou une réaccélération pendant un
    ralenti est une saccade. L'utilisateur les voit dès 10 % d'écart : les chercher toutes avant de montrer une vidéo.
- **FOV :** le viewmodel CS2 a un champ bien plus étroit que notre 90° vertical. Placer œilleton et canon aux mêmes
  points de l'écran incline l'arme vers la profondeur : le profil et la verticale de l'Inspect paraissent moins amples.
  Le profil se compense par un lacet en plus, centré sur le boîtier (`INSPECT_YAW`, `solve_gun(…, yaw_deg)`) : le flanc
  de l'arme, qui porte le skin, se voyait mal (#403). Variantes : `AWP_INSPECT_YAW=<degrés>` avant `run_build.py`.

```bash
# Construire sans toucher au Blender ouvert : écrit anim_<Nom>.json (make_rbxm) et frames_<Nom>.json (studio_render, à 60 images/s)
blender -b assets/awp_viewmodel/AWP_Viewmodel_Anims.blend --python assets/awp_viewmodel/run_build.py -- <sortie> Equip Shoot Reload Inspect
lune run assets/awp_viewmodel/make_rbxm.luau <sortie> <sortie> Equip Shoot Reload Inspect
bash tools/anim/publish.sh <sortie> AWP_ Equip Shoot Reload Inspect
```

Pour le rendu : `VIEWMODEL = "AWP"` et `RECENTER_HANDLE = false` dans `studio_render.luau`. `dump_frames.py` sert aux couteaux (scripts `build_viewmodel.py`), pas à l'AWP.

Le `.blend` garde les anciennes actions : `run_build.py` les régénère à chaque lancement et ne sauvegarde pas le fichier.

**Changer le modèle de l'arme sans toucher au mouvement (#403) :** le Transform exporté ne dépend que du repère de
pivot de chaque joint (`Part0 · C0`), pas de la forme des pièces. En gardant ces repères dans Studio (`docs/assets.md`,
« AWP : modèle procédural »), les pistes publiées jouent juste sur le nouveau modèle ; seules les mains changent de
prise. Pour l'AWP de #403 : `GRIP_R`, `FOREND_L`, `KNOB_R`, `MAG_L` et `under_well` recalés en gardant le même écart à
la surface que sur l'ancien fusil (poignée à trou de pouce 0,5 plus en avant et 0,13 plus bas, chargeur 0,134 plus
long, boule de culasse 0,12 plus haute), `EYE_REST` et `MUZZLE_REST` sur le verre arrière et l'axe du canon du nouveau
modèle. `assets/awp/update_anim_rig.py` pose d'abord les nouvelles pièces sur le rig, sinon `frames_<Nom>.json` les rend
aux centres des anciennes. Rendu Studio à 30 i/s (une pose sur deux de `frames_<Nom>.json`) pour la vidéo côte à côte.

**Marqueurs de `Shoot` :** `Shoot Sound` (0 s), `Bolt Sound` (culasse levée moins 0,07 s) et `Eject` (culasse en
arrière, `bt["back"]`, 0,817 s : la douille sort, #237, `docs/assets.md`). Un marqueur se rattache à la keyframe la plus
proche (`make_rbxm.luau`). **Ajouter un marqueur sans toucher au mouvement :** reconstruire la piste, puis comparer ses
poses à celles de la piste publiée (téléchargée par `asset-delivery-api`) avant de publier : pour #237, 1 144 poses
identiques, seul `Eject` en plus.

## Verrou d'action et longueur de piste (#404)

Le temps pendant lequel une arme est inutilisable (equip, tir, coup) est une valeur de jeu, réglée dans
`WeaponConfig` (`EquipTime`, `FireDelay`/`ShootAnimTime`, `SecondaryAttack.AnimTime`) d'après CS:GO. Il ne
se déduit jamais de la longueur d'une piste, et une piste ne s'étire ni ne s'accélère pour régler l'équilibrage.
Exception assumée (comme MIASMA) : la M9 sort en 0,8 s au lieu de 1 s, par demande de l'utilisateur. Sa piste Equip est
jouée à `EquipAnimSpeed = 1.25` (`AdjustSpeed` dans `ViewmodelSystem.playEquipAnimation`, `.rbxm` inchangé) et son
`EquipTime` vaut 0,8 : le verrou suit la piste. `ViewKick` et les marqueurs de son lisent le temps de la piste, ils
restent synchrones ; la 3e personne est plafonnée à 0,6 s (`WeaponThirdPerson.EQUIP_TIME_MAX`), donc inchangée.

- **Piste plus longue que le verrou :** l'action suivante la coupe (tir et coup : `ViewmodelSystem.playAnimation`, fondu
  de l'arme ; lunette : `ViewmodelSystem.cutEquip`, sans fondu, l'arme est masquée). C'est
  ce que fait CS:GO (« animation-cancel » du deploy des couteaux dans `weapon_knife.cpp`).
- **Piste plus courte :** l'arme reste au repos jusqu'à la fin du verrou (ancien Ka-Bar : Equip de 0,85 s, verrou de 1 s).
- **Couper sans fondu une piste finie** passe par `TrackStop.stop(track, 0)` (#368) : Roblox ignore `Stop(0)` pendant le
  fondu de fin naturel.
- **Sources des valeurs CS:GO :** `items_game.txt` de CS:GO (`cycletime`), code du jeu (`weapon_knife.cpp` :
  `hardcoded_knife_deploy_time` 1 s, tailles 0,4 s / 0,5 s touché, estoc 1 s / 1,1 s ; deploy et rechargement des
  armes à feu = durée de la séquence, `weapon_csbase.cpp` et `basecombatweapon_shared.cpp`), et `weapons.vdata` de CS2
  pour cette durée (`m_flDeployDuration`, `m_flDisallowAttackAfterReloadStartDuration`), CS:GO ne l'écrivant nulle part
  ailleurs que dans le modèle. Dépôt `SteamDatabase/GameTracking-CSGO` (CS:GO : dernier commit avant CS2, `64b7772`).
- **Rechargement : retiré le 2026-12-06.** Le jeu n'a plus de balles ni de rechargement (`ReloadTime`, `Magazine` et
  `Reserve` supprimés de `WeaponConfig`, `ViewmodelSystem.playReload` et l'action 3P `Reload` aussi). La piste `Reload`
  de l'AWP reste dans le viewmodel (`.rbxm`) et dans `assets/awp_viewmodel/` : elle n'est plus jouée en partie, seul le
  rejeu d'un ancien enregistrement (`MatchReplay`, évènement `act` « Reload ») peut encore la demander. Les
  sections de ce document qui décrivent le Reload de l'AWP (méthode, durée, `RELOAD_TRACK`) restent valables comme méthode.

## Vidéos de référence

Les vidéos sont rangées dans `references/` à la racine du checkout principal (dossier ignoré par git, à recopier sur un
nouveau poste : ce ne sont pas des fichiers du projet). Avant toute animation, prendre ici la vidéo de l'arme, ou à défaut
de l'arme de la même famille, et relever ses repères temporels avec `tools/anim/grid.py`. Les repères ci-dessous ont été
lus à 2 images par seconde : les affiner avant de mesurer. Les noms de couteaux marqués « ? » restent à confirmer.

### `references/anim/csgo-couteaux-toutes-animations.mp4` (CS:GO, 8 min 12 s, 640x360 à 30 i/s, sha256 `345133499115d2e1…`)

Un couteau par segment, toujours dans le même ordre : Equip, coups de taille, estoc, Inspect (parfois une variante « rare
animation »), puis le couteau suivant. Caméra fixe, ciel dégagé derrière l'arme : `track_blade.py` s'y prête.

| Début | Couteau | Repères utiles |
|---|---|---|
| 0:00 | couteau 1 (?) | |
| 0:16 | couteau 2, manche rouge (?) | |
| 0:32 | couteau 3 (?) | |
| 0:50 | couteau 4 (?) | |
| 1:12 | Falchion, puis Shadow Daggers (~1:16), Stiletto (~1:32) | pas le karambit (erreur corrigée le 08/12/2026, #695) : voir 5:21 |
| 1:38 | couteau 6 (?) | |
| 1:56 | couteau 7 (?) | |
| 2:24 | couteau 8 (?) | |
| 2:48 | couteau 9 (?) | |
| 3:10 | couteau 10 (?) | |
| 3:36 | couteau 11 (?) | |
| 3:58 | couteau 12 (?) | |
| 4:20 | couteau 13 (?) | |
| 4:46 | couteau 14, lame courbe (?) | |
| 5:06 | M9 Bayonet | étiquette lue de 5:06 à 5:20 |
| 5:21 | **Karambit** | étiquette de 5:21 à 5:38 ; prise inversée, index dans l'anneau ; Inspect (profil de la lame) vers 5:23-5:29 |
| 5:38 | Skeleton | |
| 6:00 | Butterfly (étiquette lue de 6:16 à 6:27) | ses coups (6:23,9 à 6:27) ne sont pas ceux du CT |
| 6:27 | **couteau CT par défaut** (référence du Ka-Bar) | étiquette « DEFAULT CT KNIFE » de 6:27,0 à 6:42,9 (avant : Butterfly). Equip 6:27,07 (début coupé) ; Inspect 6:28,4-6:34,0 ; repos 6:34-6:37,3 ; taille 1 6:37,30 ; taille 2 6:38,50 ; estoc 6:39,63 ; repos jusqu'à 6:42,9. Mesures détaillées : « Grammaire des gestes de couteau » |
| 6:43 | **couteau T par défaut** | Equip 6:44 ; Inspect 6:45-6:50 ; tailles 6:50-6:55 ; estoc vers 6:52,5-6:53,5 |
| 6:58 | Ghost Knife (Danger Zone) | |
| 7:14 | hache, 7:26 marteau, 7:32 clé à molette (Danger Zone) | outils de mêlée, hors couteaux |

### `references/anim/apex-packs-toutes-raretes.mp4` (Apex Legends, 74,5 s, 30 i/s, référence de l'ouverture des caisses #332)

Téléchargée de YouTube (`WbxJ3bmp-7c`, `uvx yt-dlp`). De gros textes orange incrustés cachent souvent la moitié droite :
mesurer sur les images où la scène est dégagée. Usage et décisions : `docs/ui.md` « Ouverture d'une caisse ».

| Instant | Repères |
|---|---|
| 28,0-31,0 | ouverture 1, charge : calme 0,2 s, arcs électriques, bouffées de lumière 28,8 / 29,2 / 29,5-29,8 (rayons) / 29,9 / 30,4 / 30,9, étincelles 30,0 et 30,5, la caméra avance ×2,5 en 0,8 s |
| 31,0-31,4 | explosion, le dessus du pack part (31,2-31,4) |
| 33,23-34,30 | colonne de lumière en une image (33,23), silhouette 33,33, révélations 33,67 et 34,30 |
| 37,2-42,4 | ouverture 2 : colonne dorée 40,67, silhouette 41,0-41,4, révélation 41,50 (0,83 s après la colonne) |
| 44-64 | ouvertures 3 et 4 (variantes du robot : saut, propulseur), surtout cachées par les textes |

## Les outils

Depuis la racine du worktree. `uv` installe tout seul les dépendances des scripts Python (Pillow, ffmpeg), rien à
installer sur le système. Les fichiers temporaires vont hors du dépôt.

```bash
# Étape 1 : planche numérotée avec grille de mesure (xmin/xmax zooment sur la zone de l'arme)
uv run tools/anim/grid.py <video> <sortie.jpg> <debut> <fin> <pas> [colonnes] [xmin] [xmax]

# Étape 1 bis : mesurer le geste image par image (caméra fixe), puis contrôler la planche produite
uv run tools/anim/track_blade.py <video> <debut> <fin> <garde_x,garde_y> <pointe_x,pointe_y> <roulis_debut> <trajectoire.json> <controle.jpg>

# Construire les animations sans toucher au Blender ouvert (la scène de la session serait effacée)
blender -b --factory-startup --python <script qui exécute build_viewmodel.py avec __name__="__main__" et ASSET_DIR>
lune run assets/m9_viewmodel/make_rbxm.luau assets/m9_viewmodel/export assets/m9_viewmodel/export <Nom>

# Étape 3 : exporter les frames et lire les vitesses de rotation, AVANT tout rendu
blender -b --factory-startup --python tools/anim/dump_frames.py -- <dossier_build_viewmodel> <Nom> <frames.json> [taille|estoc|equip|inspect]

# Rendu dans Studio : lancer le serveur, puis coller tools/anim/studio_render.luau dans execute_luau (Edit, VIEWMODEL à
# régler). Si Studio répond « not in the Assistant HTTP allowlist », prendre le port 34990 (déjà autorisé pour localhost) :
CAPTURE_PORT=34990 uv run tools/anim/capture_server.py <dossier_captures> <frames.json>   # et BASE = "http://localhost:34990"

# Vidéo à faire valider. Viewport en pixels, à relever sur une capture : il dépend de la disposition de Studio.
# i/s = cadence des captures (30 pour une référence à 30 i/s rendue image pour image), titre = piste et variante.
uv run tools/anim/side_by_side.py <reference.mp4> <debut_video> <ralenti> <dossier_captures> <Nom> <x0,y0,x1,y1> <sortie.mp4> [i/s] [titre]
# Plusieurs pistes et variantes bout à bout (une seule vidéo à valider) : ffmpeg -f concat -safe 0 -i liste.txt -c copy <sortie.mp4>

# Animation jouée par le jeu, qu'on ne peut pas rendre image par image (particules, lumières : ouverture de caisse
# #332) : enregistrer la fenêtre Studio en temps réel pendant un playtest, puis déclencher l'animation. Studio doit
# être visible à l'écran (capture de l'écran, ~20 i/s ; PrintWindow plafonnait à 11 i/s). Sortie à la moitié de la
# résolution, au format de side_by_side.py (<Nom>_0000.png…), départ détecté au premier mouvement de l'image.
uv run tools/anim/record_window.py <dossier_captures> <Nom> <duree_s> [i/s=30] [seuil=2.0]

# Étape 4 : publier (clé dans la variable d'environnement utilisateur ROBLOX_OPEN_CLOUD_KEY)
bash tools/anim/publish.sh assets/m9_viewmodel/export M9_ <Nom>
```

Après la publication : dans Studio, mettre le nouvel id sur `ViewModels.<Arme>.Animations.<Nom>`, puis coller
`tools/anim/studio_save_viewmodel.luau` (serveur de capture lancé). Il n'écrit que ce viewmodel, alors que
`tools/rbxm/studio_export.luau` réécrit toutes les armes. Enfin : `rojo build`, `tools/rbxm/verify_place.luau` et le
helper de playtest.

Si un clone reste dans `Workspace` après une erreur de rendu, supprimer `__AnimPreview` à la main.

### Visionneuse three.js (`tools/anim/viewer/`, #725)

Pour itérer sur un mouvement sans Studio ni publication : une page HTML autonome (≈ 9 Mo, hors ligne) qui joue les pistes
`.rbxm` sur le vrai viewmodel, au FOV du jeu, à côté de la vidéo de référence calée image par image. La page lit le binaire
Roblox lui-même (`rbxm.js`) : **le fichier montré est celui qu'on publie**, aucune conversion. Elle ouvre aussi un `.rbxm`
déposé dans la fenêtre.

```bash
# config : viewmodel, pistes, passages de la référence (format en tête du script) ; ~2 s une fois les caches remplis
uv run tools/anim/viewer/make_viewer.py <config.json> <visionneuse.html>
# vidéo « référence | nous », ×1 à 60 i/s puis ×0,25 à 240 instants/s (≈ 45 s pour un Inspect) ; images seules ; page
node tools/anim/viewer/capture.mjs video <visionneuse.html> <sortie.mp4> Inspect:inspect1
node tools/anim/viewer/capture.mjs shots <visionneuse.html> <dossier> Equip@0.25,0.42
```

- **Le viewmodel doit être celui des pistes** : une piste à bras redessinés ne joue juste que sur le rig écrit par la même
  commande (`thin_arms_redraw.luau … --write <vm.rbxm>`), les C0/C1 des bras dépendent de la variante de prise.
- **Fidélité mesurée contre l'Animator de Studio** (22/12, 10 instants dont 9 entre deux clés, 6 pistes sauf Shoot) :
  pièces à 0,0007 stud et 0,04° au pire, soit 0,17 px en 1920 × 1080 ; contours à 1,6 px pour 95 % des points (un pixel de
  la capture ; 3,2 px sur un des dix instants).
  À refaire si `rbxm.js` change : `studio_check.luau` (mode d'emploi en tête), puis `fidelity.py`. L'éclairage n'est pas
  celui du jeu : juger la matière d'un skin dans Studio.
- **Courbes de Pose** : `Linear` et `Constant` seulement ; une autre courbe est refusée avec un message, pas approchée.
- **Vidéo et 3D dans la même image** : une balise `<video>` affichée directement a deux images d'écran d'avance sur le
  WebGL (35 ms mesurées à ×1). La page copie donc l'image vidéo dans un canevas en même temps qu'elle pose la 3D.
- **Caler un ralenti** : chercher pour chaque image à vitesse réelle la plus ressemblante du ralenti, puis ajuster des
  droites par morceaux. Le facteur n'est pas constant (référence du Butterfly : 20/3 pendant les gestes, ≈ 1,6 à 2 pendant
  les poses tenues, temps hors cadre raccourci).

### Balisong : pistes calculées d'après CS:GO (`tools/anim/balisong/`, #725)

Les pistes sont écrites directement sur le rig à bras fins (`write_track.luau`), sans passer par `thin_arms_redraw`.

```bash
# <source> : Balisong_BalB.rbxm, M9_Idle.rbxm, M9_Stab.rbxm, Bal_Equip.rbxm, poses.json (poses.mjs, anciennes pistes, 240 i/s)
uv run tools/anim/balisong/balisong.py <source> <sortie> [Equip Inspect Shoot Shoot2 Stab Idle]
node tools/anim/viewer/poses.mjs <viewmodel.rbxm> <poses.json> 240 Equip=<sortie>/Equip.rbxm [...]
uv run tools/anim/balisong/measure.py <source>/poses.json <poses.json> <mesures.md> <vitesses.png> [<source>/poses.json]
# vidéo à trois volets : référence | ancienne | nouvelle
node tools/anim/viewer/capture.mjs video <visionneuse.html> <sortie.mp4> InspectA+Inspect:inspect1
# publier, puis brancher (ids dans export/ids.json ; Studio déconnecté de ce serveur Rojo pendant l'écriture)
bash tools/anim/publish.sh "$(cygpath -m "$PWD")/assets/balisong_viewmodel/export" Balisong_ Equip Idle Inspect Shoot Shoot2 Stab
rojo build <projet ne contenant que assets/rbx/ViewModels/Balisong.rbxm> -o <ancien>.rbxmx
lune run tools/anim/balisong/install_anims.luau <ancien>.rbxmx assets/balisong_viewmodel/rig.rbxm \
  assets/balisong_viewmodel/export/ids.json assets/rbx/ViewModels/Balisong.rbxm
```

**En jeu depuis le 22/12** (Equip A de T7 : recentrage pendant le coup de poignet). Pistes publiées et ids :
`assets/balisong_viewmodel/export/`. `rig.rbxm` = viewmodel sur lequel les pistes sont calculées (bras droit recalé pour la
prise du balisong) : `install_anims.luau` recopie ses joints, sinon les pistes jouent faux. Contrôle en jeu, 14 instants
figés sur les cinq pistes d'action : 0,005 stud, 0,34° et 1,1 px au pire d'écart avec la visionneuse.

Trois règles qui ont fait la différence, à reprendre pour un autre couteau articulé :

1. **La prise est celle du repos, et elle ne change pas à l'écran.** Un déplacement du couteau dans la main ne passe que
   caché par un mouvement rapide (coup de poignet) ou hors cadre.
2. **La continuité se juge à l'écran, en px/s,** pas en studs/s : aucun creux de vitesse entre deux temps d'un geste.
3. **Le sens se lit sur la référence** (par où passe la lame, quelle face, quel coup va vers quel côté) avant tout
   ajustement de points : un ajustement juste dans le mauvais sens est à refaire en entier.

- **Ajuster au lieu de poser à l'œil :** `inspect_fit.py` cherche la pose du couteau dont la projection tombe sur les points
  relevés (`reference.json`), avec une vitesse lisse et le bout du bras hors champ. Inspect 1 : 0,5 % de l'écran et 4°
  d'écart médian, contre 18 % et 134° pour la piste réglée à la main. Une tenue a besoin de points à chaque instant
  résolu, sinon la pose dérive entre deux.
- **Le repos ne se touche pas :** couteau au milieu de la main (piste d'origine). En E4, tout avait été aligné sur la prise en
  travers de l'Inspect pour supprimer le glissement : rejeté (« littéralement en dehors de la main »). Repos et estoc sont
  copiés tels quels, les tailles gardent leur bras d'origine.
- **Changer de prise à l'écran se voit :** recentrer le couteau dans la main au moment où il est déplié (E5, 0,13 s) a été
  rejeté. Le garder au centre tout du long (E6) cache la branche tenue dans le bras. L'Equip sort donc le couteau décalé de
  0,35 stud, sans rotation (`equip.ASIDE`), et le recentre pendant le coup de poignet (`CENTRE_A`), fini avant la butée ;
  `CENTRE_B` (piste `EquipB`) étale le recentrage sur la redescente. En dessous de 0,35, la branche perce le bras par éclats :
  juger sur l'image, une mesure d'occlusion par boîtes la donne visible à 60 % dès 0,24.
  L'Inspect change de prise (`rig.GRIP` en travers) pendant le roulis du départ et sous le bord de l'écran, validé.
- **Pas d'arrêt après l'ouverture de l'Equip, même si CS:GO en a un :** Draw 1 tient la lame presque immobile de 0,39 à 0,57 s ;
  chez nous, l'utilisateur y voit un défaut. Un demi-tour (remonter puis retomber) passe forcément par une vitesse
  presque nulle : `equip.after` fait suivre au bras un trajet arqué dans le sens où la butée le lance déjà, et interdit à
  la vitesse de remonter.
- **Mesurer la vitesse à l'écran (px/s), pas en studs/s :** un geste vers le fond paraît rapide en studs et immobile à
  l'image (E5 : arrêt manqué par la mesure, vu par l'utilisateur). Imposer seulement des points à l'écran ne suffit pas non
  plus : la pose part en vrille en profondeur, il faut aussi guider la rotation et la profondeur.
- **Retour naturel :** un dépassement en crochet (le trajet s'enroule autour du repos) donne de la vie sans arrêt, un
  aller-retour sur la même ligne en crée un. Une décélération droite vers le repos a été jugée mécanique (E4). Pour
  l'Inspect, `rig.settle` : ressort amorti, rotation plus molle que la position.
- **Cadre vide :** pendant le plongeon, 0,06 s ; à 0,2 s, l'arme semble avoir disparu.
- **Bras derrière la face B, devant la face A :** la prise en travers montre les manches devant la paume à la présentation.
  Recul de 0,46 : à 0,38, la lame traverse le bras en s'ouvrant.
- **Sens d'ouverture :** la lame passe toujours par le côté `+y` de la Handle. Pour qu'elle sorte vers la caméra (Draw 1),
  `+y` pointe vers la droite à l'entrée puis vers nous ; `+y` vers le fond la fait venir d'en bas (E2, E3 : rejeté). Un
  angle juste à l'écran ne tranche pas la profondeur : regarder la taille de la pointe et ce qui passe devant la main.
- **Trajet de l'Equip en instants imposés**, pas à l'abscisse : une rotation y « coûte » du chemin et retarde le roulis.
- **Tenue :** l'ajustement laisse l'inclinaison de la lame dériver (20°) si rien ne la retient : poids `STILL`.
- **Marqueur `Stab Sound` :** il résout l'impact du coup (`WeaponSystem`), pas seulement le son. `write_track.luau` le remet sur
  les attaques et refuse une piste dont le marqueur tombe hors d'une clé (oublié en E2 et E3 : aucun dégât en jeu).
- **Marqueur `Equip Sound` :** à 0,3 s (`equip.SOUND`), comme sur la piste M9 jouée avant. Sans lui, la sortie est muette, et ni
  la visionneuse ni `DebugPlaytest` ne le signalent. Avant de publier, comparer les marqueurs aux pistes remplacées.
- **Bras droit :** le bras prolonge l'avant-bras (cas admis par `ThinArms.check`), donc aucun coude à cacher.
- **Manche libre écarté en V :** 10° (38° chez CS:GO).
- **Comparer au bon coup :** notre taille 1 va vers la droite (CS:GO à 6:21 de la vidéo des couteaux), la taille 2 vers la
  gauche (celle du ralenti).

## Décrire le mouvement

- **Reproduire une référence : mesurer toute la trajectoire.** Relever la garde et la pointe à l'écran toutes les 0,05 s
  de vidéo, puis les interpoler avec une spline (voir `EQUIP_TRACK` dans `build_viewmodel.py`). C'est ce qui a donné un
  Equip fidèle.
- **Un geste long ou rapide se mesure avec `track_blade.py`, pas à l'œil.** Le rythme vient directement de la vidéo : sur
  l'Inspect, le relevé à l'œil avait donné un seul aller-retour du poignet au lieu de trois. La trajectoire se branche
  avec `measured=` dans la spec (voir `spec_inspect`). Si un geste va trop vite pour le suivi, couper la mesure avant et
  finir par le raccord `settle`.
- **Ne pas poser une clé avec courbe au milieu d'un geste continu.** Chaque clé en `io` ramène la vitesse à zéro : la
  rotation semble interrompue. Un geste continu se décrit par une seule courbe, ou par une spline.
- **Un objet qui tourne dans la main n'a pas la même trajectoire que la main.** Faire suivre la main au couteau la fait
  basculer (54° en 1/30 s sur la M9). La main garde sa propre trajectoire, et le couteau tourne devant elle.
- **Exprimer le tranchant par rapport au regard, pas par une direction fixe** : une direction fixe impose une rotation
  parasite. `knife_from_roll` utilise un roulis : 0 = de plat, 90 = dos vers la caméra. Le sens du roulis se lit dans les
  lignes mesurées : un retour de face s'écrit en revenant à la valeur de départ (180 → 0), pas en continuant (180 → 360).
- **Laisser la profondeur suivre la longueur de la lame à l'écran.** Avec une profondeur fixe, la lame peut paraître trop
  courte ou tourner hors de son axe.

## Contrôler le résultat

- **Lire d'abord le tableau de `dump_frames.py`.** Une rotation propre monte puis redescend, sans creux ni pic isolé, et
  la main reste à 0 tant que le couteau tourne dedans. C'est le contrôle le moins cher : il ne coûte aucun rendu.
- **Lire ensuite son bilan de grammaire.** `dump_frames.py` mesure le profil du geste (départ, pic de vitesse, durée de
  la frappe, temps hors cadre, retour au repos, écart de profondeur) et le compare aux cibles de la grammaire selon
  l'archétype (déduit du nom de l'animation, ou donné en quatrième argument : `taille`, `estoc`, `equip`, `inspect`).
  Chaque ligne `GRAMMAIRE` est un écart à corriger avant tout rendu, ou à justifier dans la PR. Pour tous les archétypes,
  il mesure aussi la **torsion de l'avant-bras** (rotation de la main autour de son axe, cumulée image par image) et
  signale plus de 200° : c'est le tour du couteau dans la main. Tailles et estoc doivent sortir du cadre **par le bas**
  (le CT sort toujours par un coin bas ou le centre bas, et revient au centre ou par le même coin). La montée et la
  descente de l'Inspect s'arrêtent à la première tenue (0,15 s sous 1 stud/s), pas à l'arrêt complet : le CT monte encore
  lentement pendant qu'il tient le couteau.
- **Regarder des images consécutives**, jamais des images espacées : 8 images réparties sur 1 s ne révèlent pas un saut.
- **Vérifier que l'arme reste visible** : les bras R15 sont massifs (1,2 stud) et cachent ce qui passe derrière eux
  (bras fins : 0,85, voir « Bras fins »).
- **Capturer une pose figée en jeu** : `capture_server.py` prend la plus grande fenêtre Studio, donc un autre jeu si deux
  places sont ouvertes (lire le `title` de sa réponse). Ne pas se caler sur le journal de Studio, écrit avec plusieurs
  secondes de retard : une capture montre alors la pose voisine. Caler les deux côtés sur l'horloge (#725).
- **En jeu, comparer des nombres** : figer la piste (`AdjustSpeed(0)`, `TimePosition`) et comparer les CFrames au JSON
  (écart attendu : moins de 0,01 stud). Le client ne peut pas envoyer de requêtes HTTP, et une capture minutée se décale.
- Ces mesures prouvent que le rig joue bien ce qui est prévu, **pas que le mouvement est beau**. Seule la vidéo côte à
  côte répond à cette question.

## Ka-Bar (retiré en #703) : refait sur le couteau CT

Refonte du 2026-11-11, à partir du couteau CT par défaut (`build_viewmodel.py`, lignes `*_ROWS`). Le Ka-Bar, ses
sources (`assets/kabar_viewmodel/`, `assets/kabar_knife/`) et ses `.rbxm` ont été retirés du jeu en #703 (la M9 est
le couteau de base) : cette section reste comme retour d'expérience, les fichiers sont dans l'historique git
(`baf50b49`). Les leçons valent pour tout couteau.

- **Le bon segment :** « DEFAULT CT KNIFE » de 387,0 à 402,9 s. Avant 387,0 s c'est le Butterfly, sur lequel une première
  version de la grammaire avait été relevée. Lire l'étiquette du couteau sur la vidéo avant de mesurer.
- **Sens du tranchant pendant l'Inspect :** le premier rendu continuait le roulis de 180 à 360° au retour de face, ce qui
  faisait passer le tranchant à l'opposé du joueur et tourner le couteau d'un tour dans la main. Sur le CT, le poignet
  revient par le même chemin et le tranchant passe vers le joueur aux deux bascules. Contrôle sans rendu : signe de
  `tranchant · vers la caméra` au milieu de chaque bascule (positif = vers le joueur), et torsion de l'avant-bras dans
  le bilan `GRAMMAIRE` (226° avant correction, 120° après).
- **Profondeur de repos 2,6** (`REST_DEPTH`) : à 2,8 la lame de repos atteint sa longueur réelle à l'écran et son
  inclinaison saute.
- **Port de capture 34990** : le MCP Studio n'autorise que `localhost:34990` (`CAPTURE_PORT=34990`,
  `BASE = "http://localhost:34990"`).
- **Variantes rejetées :** repos décalé en bas à droite (B) et bascule de l'Inspect à 32° (B). L'utilisateur était
  indifférent : les valeurs mesurées sur le CT (A) sont gardées. `KABAR_REST_SHIFT` et `KABAR_INSPECT_TILT` restent
  pour rendre des variantes.
- **Rig de repos changé = le `.rbxm` du viewmodel à mettre à jour** (ici `KaBar.rbxm`), sinon les pistes (calculées avec les nouveaux C1) jouent faux.
  Dans Studio, appliquer `export/kabar_rig.json` au viewmodel : C1 des Motor6D (Handle : `Q⁻¹ · C1`, voir
  `docs/assets.md`), CFrames de repos depuis la `HumanoidRootPart` (Handle : `repos · Q`, `Blade` et `Fittings` gardent
  leur décalage), ids des animations. Contrôle : `Part1 = Part0 · C0 · C1⁻¹` à 0 près. Puis, sans jamais réécrire le
  fichier synchronisé pendant la connexion : export vers `assets/rbx/KaBar_pending.rbxm` (racine de `assets/rbx/` non
  synchronisée par Rojo), `-ReleaseStudio`, renommer en `assets/rbx/ViewModels/KaBar.rbxm`, `-AcquireStudio` (le plugin
  reconnecte et accepte le patch).
- **Contrôle numérique en jeu :** `Animator:StepAnimations` en mode Edit laisse les Transform à l'identité (l'asset
  publié n'est pas encore chargé), et une boucle lancée par `task.spawn` côté client meurt avec le joueur (les bots
  tuent pendant la mesure : poser un `ForceField`). Ce qui marche : figer la piste dans un appel MCP (`AdjustSpeed(0)`,
  `TimePosition`), lire la pose dans l'appel suivant. Écart mesuré : 0,001 stud sur la main droite.

## Caler un repos de CS:GO à 90° de FOV (#695)

CS:GO dessine le karambit à ≈ 45-55° de FOV vertical, le jeu à 90°. **Des points justes ne suffisent pas** : l'ancienne
Idle avait l'ergot à 1 px et la pointe à 25 px de la référence, et se lisait pourtant « plate, grosse lame, petit anneau ».

- **Reconstruire d'abord la pose de la référence**, FOV libre, sur points et contours de lame. Elle donne toute la forme
  visée, parties cachées par le gant comprises, et des cibles mesurables.
- **Mesurer ce que l'œil lit** : direction du bout de la lame (référence 86°, ancienne Idle 110°) et rapport des aires
  lame / trou de l'anneau (3,2 contre 7,1).
- **Cause : la profondeur.** Sur CS:GO la pointe est plus loin que l'anneau (rapport 1,09) ; à 90°, le calage sur les
  points la met plus près (0,87), donc la lame grossit. Agrandir ou éloigner l'ensemble n'y change rien.
- **Une seule pose ne peut pas tout tenir** : place, tailles et courbure se compensent. Livrer des variantes qui
  privilégient chacune un critère, chiffrées, plutôt qu'un seul « meilleur » ajustement.
- **Bras fin** : axe X du bras le long du manche (sinon section en losange), manche entièrement dans la boîte (sinon il
  perce la face avant), lame et anneau dégagés par rayons œil → point.
- **Vérifier l'origine d'un recadrage avant d'en lire des pixels** : une pointe notée à y = 523 était à 501.

## Karambit : poing rigide (#695)

Prise du repos R8 : l'avant-bras fin passe devant le manche et tient lieu de poing. Une pose
(`assets/karambit_viewmodel/poses_fist.py`) = repère de l'avant-bras, un **jeu de poignet** (le couteau tourne autour du
bout de l'avant-bras, pénalisé : jusqu'à 60-70° utiles sur les tailles et les tours) et, pendant les tours autour de
l'index, la rotation du couteau autour de l'axe de l'anneau (`spin`). Repères du couteau mesurés sur le mesh publié :
`measure_cgtrader_points.py` (Blender sans interface, anneau = plus grand cercle vide du `Frame`).

- **Relevés** (`relev_ref.json`, image par image) : poing F, anneau R, pointe T, milieu du dos M, pied de la lame B, angle
  de la manche. Les tracer sur l'image avant de s'en servir (points et axe de la manche dessinés) : sur une planche
  réduite, la lecture à l'œil se trompait de 0,1 à 0,2 sur certaines poses.
- **Priorités** (A1b, après un premier essai rejeté) : l'œil juge d'abord **l'angle de la manche et la place du poing**.
  Un ajustement sur l'anneau et la pointe seuls tombait à 0 px de ces deux points avec un avant-bras presque vertical,
  quand la réf. traverse l'écran en diagonale (25 à 45° sur l'horizontale). Les angles des étapes 4-5 (55 à 70°) étaient
  faux : les remesurer sur la manche, pas les estimer.
- **Surface de la lame** : à points justes, la lame peut se montrer de face, de trois quarts ou par la tranche. Mesure
  commune réf. / rendu : aire du triangle pied de lame, milieu du dos, pointe (px², image 1280×720), mise en cible
  (écart des racines). Sur l'Inspect, la réf. passe de ≈ 200-400 px² (par la tranche) à ≈ 4 600 (présentation).
- **Choisir sur ce qui se voit** : entre deux ajustements aussi bons, garder celui dont la lame n'est pas cachée par
  l'avant-bras, dont la largeur visible ne dépasse pas 0,2 de l'écran et dont seule l'épaule sort du champ. Quand la réf.
  montre le bras traverser l'écran (estoc, taille 2), le bras se met **dans l'axe de l'avant-bras** : une seule manche
  droite, sans coude visible.
- **Sorties de cadre** : la pose de sortie doit être poussée loin hors du champ (3,5 studs de côté, 2,5 vers le bas) ; à
  1,6 stud, le couteau restait au bord de l'écran pendant tout le hors-cadre de la taille.
- **Repères à ne pas reprendre des étapes 4-5** : l'estoc commence à **335,50 s** (creux vers le bas à 335,53 avant le
  crochet), pas 335,60 ; en K5 la pointe est le crochet **sous** le poing, ce qui dépasse en haut est l'anneau.

**Méthode retenue : chaîne rigide, courbes continues, ajustement global** (`assets/karambit_viewmodel/chain_fit.py`,
relevés `chain/<Piste>.json`, rendu `chain_render.luau`). Le couteau est **fixe dans le poing** (prise du repos du rig) :
on anime la main. Une pose = 8 scalaires : position du poignet (bout de l'avant-bras), direction de l'avant-bras (2),
pro/supination, flexion et déviation du poignet. Chaque scalaire est une courbe du temps ; les poses par image sont
échantillonnées sur ces courbes, et toutes les clés d'une piste sont ajustées ensemble (relevés, régularité, limites du
poignet, hors-champ). Ce qui a compté :

- **Relire chaque image agrandie avant de relever** (planche à grille, `zoom_ref.py`) : l'image 1 du Shoot était notée « hors
  champ » ; la main y est en bas à gauche, déjà retournée. Le départ du coup est une supination de 180° en une image
  dans la réf. elle-même : c'est un **instant désigné** (`free`), exempté de régularité, pas un défaut.
- **Anneau, pointe et pied de lame sont presque alignés** : ils ne fixent pas la rotation autour de cet axe (lame
  ajustée par la tranche à points justes). La lever par la note « face visible » (`face` : cosinus entre l'épaisseur du
  couteau et le rayon de visée). Une lame parallèle à l'écran vaut 0,88 au centre mais 0,57 au bord droit : une cible
  de 0,9 partout est fausse. Sur le retour, ne pas imposer la face du repos : elle change avec la hauteur de la main.
- **Recaler les relevés sur le repos du rig** : notre couteau au repos mesure 0,278 de la largeur d'écran (anneau →
  pointe), celui de la réf. 0,314. Sans recalage, le solveur rapproche le couteau de 11 % sur toute la piste et saute en
  profondeur aux raccords. Le rapport donne les écarts bruts et recalés.
- **Une contrainte absolue peut pénaliser le repos lui-même** : « le coude plus bas que le poignet » était faux au repos
  du rig (avant-bras horizontal, vers l'arrière) et faisait onduler l'avant-bras sur toute la fin de piste (manche de
  61° à 76° puis retour). Seuil **relatif au repos**. Diagnostic : comparer le coût de la solution à celui de la même
  solution avec les clés suspectes posées au repos, et lire quels écarts montent.
- **Poignet et avant-bras sont redondants** (même pose du couteau) : préférence nette pour le poignet neutre et
  régularité sur la direction de l'avant-bras, sinon le solveur les échange d'une image à l'autre.
- **Peu de clés là où la réf. ne donne rien** : une clé toutes les 3-4 images hors champ, une sur deux sur le retour, et
  la chaîne ramenée au repos (`rest`) dès que la réf. y est à moins de 10 px. Une clé libre sans relevé flotte.
- **Interpolation monotone (PCHIP), pas spline cubique** : autour du départ du coup, la spline dépassait de plus d'un
  stud **entre deux images** (invisible à 30 i/s, visible en jeu). Contrôle : vue de dessus et de côté de la
  trajectoire, courbes échantillonnées 4 fois par image.
- **La rotation 3D n'est pas l'angle à l'écran** : un couteau qui reste face à la caméra en traversant le champ tourne
  de 12 à 25°/image en 3D pour 3 à 5° à l'écran. Comparer la réf. et nous sur l'angle à l'écran, et juger le
  cafouillage sur la **variation** de la vitesse 3D d'une image à la suivante.
- **Fond du rendu** : une Part ne dépasse pas 2 048 studs ; à 600 studs elle ne couvre pas un viewport plus large que
  le 16:9. La poser à 200 studs. Bras foncé et poing d'une autre teinte, sinon le poing provisoire ne se lit pas.

Compléments de l'étape S2 (Shoot2, Stab, et le Shoot repris) :

- **Contrôler ce que le jeu jouera entre deux clés, pas nos courbes.** Roblox interpole le Transform de chaque Motor6D
  entre deux clés (position linéaire, rotation par le plus court chemin). `Chain.roblox_between` le reproduit ; le
  rapport donne par image l'écart de profondeur à la droite qui joint les deux images, et `sub_render` rend 4 sous-images
  par image. Sur le départ du Shoot (164° en une image), la pointe partait à 1,05 stud de cette droite : trois clés
  intermédiaires (`keys_extra`, 120 i/s sur ce seul tronçon, la main passant sous le bord bas) ramènent l'écart à 0,35.
- **Hors-champ : sortir les coins du poing, l'anneau et l'avant-bras**, pas seulement trois points du couteau
  (`arm_ok` quand la manche reste visible sur la réf.). Ne pas ignorer les points passés derrière la caméra pour le
  couteau et le poing : le solveur s'en sert pour sortir du cadre et diverge.
- **Un geste sans retournement se borne en roulis** (`roll_range`). Sur Shoot2, anneau, pointe et pied de lame ne
  distinguent pas « pivoter autour de la verticale » de « rouler » ; sans borne, le couteau roulait de 179° hors champ et
  la manche tombait à 20° de la réf. La note de lecture « la main reste paume vers le bas » devient la borne.
- **Exempter la position sans exempter l'orientation** (`free_pos`) quand la réf. saute d'un bord à l'autre de l'écran
  sans retourner le couteau : avec `free`, le coup de Shoot2 tournait par à-coups (62, 10, 52, 36, 4°/image).
- **Un point relevé par rapport à un anneau hors champ est à jeter** : sur la descente de Stab, le pied de lame calé sur
  un anneau estimé contredisait la face visible (crochet presque par la tranche). Sans ce point, la pointe tombe à 2 px.
- **Lame cachée** (`tip_far`) : quand la réf. cache la lame derrière la main, on demande que la pointe soit plus loin de
  la caméra que l'anneau, et on pèse la manche (`w_arm`) plus que des positions de pointe interpolées (`w_T`).
- **Solveur** : Levenberg-Marquardt a bouclé sans fin sur Shoot2 (évaluation à 10 ms, plus de 25 min) ; `"solver":
  "trf"` dans les relevés prend la région de confiance, aux itérations bornées. Les valeurs des clés sont bornées.
- **Le verrou Studio peut disparaître en quelques minutes** (#697) : vérifier `-StudioStatus` juste avant le rendu.

Compléments de l'étape S2b (lame visible) :

- **Trois mesures de la lame, par image où la réf. la montre** (`Shoot_rapport.md`…) : longueur à l'écran anneau →
  pointe rapportée à la réf. recalée, part de la lame non cachée par l'avant-bras (sans poing), et **largeur apparente
  rapportée à celle du repos** (`blade_width`, cible `bw`, ou `bw_note` pour l'afficher sans la viser). Les deux
  premières ne voient pas une lame petite parce que lointaine : sur Shoot2 elles valaient 1,08 et 1,00 à une image où la
  lame ne faisait que 0,56 de sa largeur de repos, pour 1,2 sur la réf.
- **Le FOV de 90° rapetisse ce qui part vers le fond.** Sur le revers (Shoot2), bras venant de la droite paume vers le
  bas, la prise du repos met l'anneau à 1,5-2,1 studs de la caméra et la lame à 3,3 : elle paraît deux fois plus
  petite que dans le viewmodel de CS:GO, au champ plus étroit. Même piège que pour l'AWP (« FOV » plus haut). Caler
  les points de la réf. à l'écran ne suffit donc pas : il faut regarder la taille de la lame.
- **Forcer la pointe vers la caméra (`tip_near`) ne règle rien** : la lame grossit, mais la manche part à 45° de la
  réf., le poignet fléchit de 50 à 63° et la lame se retrouve par la tranche (variante `Shoot2B`, rejetée à l'œil).
- **La flexion du poignet ne redresse pas une lame vue dans sa longueur** : quand l'axe du couteau est à 20-30° du rayon
  de visée, le faire rouler ne change presque pas sa largeur apparente. Avant d'ajouter une cible, mesurer ce qui est
  atteignable (largeur en fonction de la rotation autour de l'axe, anneau et pointe en place).
- **Manche bornée à un coin** (`arm_in`) quand la réf. n'en montre qu'un bord.
- `chain/Equip.json` et `chain/Inspect.json` ne sont que des **notes de lecture** (bornes, tours autour de l'index,
  tenue) : aucun point mesuré, rien d'ajusté.

Compléments de l'étape S2c (Shoot2, images 2 à 4) :

- **Caler ce qui se lit, pas l'anneau et la pointe**, là où le FOV fausse la taille : cibles `G` (centre du manche, place
  du poing), `bw` (largeur de lame), `face_max` (jamais par la tranche), `rt` (angle anneau → pointe en tolérance
  large), `depth` (la lame ne grossit pas en se rapprochant), manche pesée (`w_arm`).
- **Chercher d'abord la pose image par image, depuis une grille de départs**, quand l'ajustement global ne sort pas de
  son bassin : le balayage a trouvé en quelques minutes une pose tenant toutes les priorités, et montré ce qui bloquait
  (40 à 49° de pronation de plus qu'au repos, alors que le roulis de la piste était borné à 15°). Ces poses servent de
  départ (`init`) à l'ajustement global, qui en tire un mouvement continu ; prises telles quelles, leurs poignets
  sautent d'une image à l'autre.
- **Une borne tirée d'une lecture à l'œil se desserre quand elle bloque** : « la main reste paume vers le bas » était
  juste, la valeur de la borne trop serrée.
- **Largeur « rapportée au repos » lue sur la réf. : cible à ± 20 % seulement.** Visée à 1,0 / 1,2 / 1,3, la lame
  sort 1,5 à 2 fois plus grande que celle de la réf. sans le poing. Viser plutôt le bas de la fourchette, et juger sur
  la vignette réf. / nous en pleine taille.
- **Lame large ou pointe à sa place : il faut choisir.** En visant la corne de la réf. (pied et pointe), la pointe tombe
  à 21-40 px mais la largeur retombe à 0,48-0,77 ; en visant la largeur, la pointe part à 217-255 px aux images 3 et 4.

Main gantée (étape M1, `hand_mesh.py`, `hand_rig.py`, `hand_preview.py`, `hand_render.luau`) :

- **Le repère de la main est celui du couteau au repos** (prise R8) : pendant les attaques la main est rigide avec le
  couteau, les courbes de la chaîne ne changent pas (coûts de `chain_fit.py` recalculés identiques). L'index a deux
  flexions autour de l'axe du manche ; replié (90°), sa première phalange traverse l'anneau, le couteau la suit et peut
  tourner autour d'elle (`spin`).
- **Le manche CGTrader est long** (Z de -0,85 à +0,85, Y ±0,28, centré derrière la ligne anneau → pied de lame, que
  donnent `knife_points.json`) : le couvrir jusqu'à la racine de la lame comme le gant de la réf. donne une main de
  0,21 de l'écran au repos, pour 0,15 au gant de la réf. et 0,16 au poing provisoire. Mesurer l'encombrement du mesh
  (`knife_tris.npz`), pas les seuls repères, avant de dimensionner.
- **L'axe de l'avant-bras passe 0,31 stud sous le manche et son bout est au manche** : paume vers le joueur (Stab), il
  traversait la paume. L'avant-bras visible est raccourci de 0,25 et une manchette fixée à l'avant-bras couvre la coupe ;
  le poignet de la main (section 0,78) s'y emboîte. Le pivot du poignet étant au manche, la section du poignet bouge
  dans la manchette : 0,034 stud de débordement au plus sur les trois attaques.
- **Aperçu sans Studio** : `hand_preview.py` pose la caméra Blender à l'origine (repère caméra du jeu = caméra Blender,
  FOV vertical 90°) avec le vrai couteau, et mesure la part du manche visible par lancer de rayons (faces cachées par
  le couteau lui-même exclues). Un tri par peintre en Python triait mal les grandes faces de l'avant-bras.
- **M1b, relecture** : deux variantes qui ne diffèrent que par l'arrondi (chanfrein 0,025 / arrondi 0,10) sont
  indiscernables à la caméra du jeu : ne pas en faire un choix. Un dos de main en enveloppe convexe à faces planes se lit
  comme un carton plié (arête diagonale entre deux triangles d'un quadrilatère gauche) : sections en arc, biseau, et
  **ombrage lisse** (normales par coin exportées de Blender, `set_sharp_from_angle(35°)`, `SetFaceNormals` côté Studio).
  Pouce (replié / levé) et trois doigts (une charnière commune) sont des pièces articulées, comme l'index.
- **Contour cyan et traits fins sur les captures** : c'est le survol de Studio (curseur posé sur le viewport) qui
  entoure le modèle cloné, pièces invisibles comprises. `Locked = true` sur toutes les pièces du rendu le supprime.
- **Mesurer ce qu'une pièce cache en pixels, pas en sommets** : les sommets d'un volume arrondi se concentrent sur les
  arêtes ; sur Stab image 5, 12 % de la main cachée par sommets, 17 % par pixels (rendu masque avec / sans avant-bras).
- **S3a, Equip avec la main** (`hand_fit.py`, relevés `chain/Equip.json`) : la chaîne de chain_fit plus le tour du
  couteau autour de l'index (360°, monotone : parts du tour par image en softmax, plus un petit écart ramené à 0 à la
  fermeture) et les articulations de la main sur un calendrier fixé par la lecture de la réf. (courbes continues).
  Ce qui a compté :
  - **La réf. répète des images** (0 = 1, 3 = 4, 6 = 7) : caler chaque doublon figeait le tour une image sur deux
    (pas de 12 à 95°) ; une seule cible par paire, et le tour devient régulier (40 à 63° par image).
  - **Le sens du tour se tranche par l'image où le couteau est caché** : les deux sens tiennent les points visibles ;
    seul le sens qui passe par la droite et la profondeur à l'image 2 tourne à l'écran comme la réf.
  - **L'anneau glisse vers le bout de l'index tendu** (`ring_slide`) : à mi-doigt, le couteau tournait à travers les
    doigts repliés.
  - **Le poing est un volume plein qui contient le manche** : tout passage de « pendu à l'index » à « tenu » le traverse.
    La réf. ferme la main en une image (8 → 9) ; la fermeture est faite en une image, contact seulement entre ces deux
    images (`hand_collide.py`, 4 sous-images par image). Ouvrir les doigts pour recevoir le manche ne suffit pas : ils
    balaient le couteau pendu.
  - **Manchette** : poignet de la main proche du pivot (le pivot du poignet est au manche, le poignet s'y déplace de
    t·sin(angle)), et débord du poignet pénalisé dans l'ajustement. La « dalle » vue en relecture est la manchette :
    l'avant-bras fin (carré de 0,85) est plus épais que le poignet de la main (0,72), et l'épaulement entre les deux se
    voit de face quel que soit le profil de la manchette (boîte, entonnoir, bande, entonnoir inversé : même lecture).
- **S3b, Inspect** (`chain/Inspect.json`, 236 images) : plusieurs tours (`spin_tours` : bornes, sens, fenêtre de
  suspension), piste au repos aux deux bouts, ajustement par tronçons (`stages` : seules les clés et les images du
  tronçon sont calculées, sinon une itération prenait plusieurs minutes). Ce qui a compté :
  - **Borner le roulis de l'avant-bras** (`roll_range`) : sans borne, l'avant-bras passait par le long chemin entre le
    premier tour, la tenue et le second tour (près de 300° en 8 images), d'où des sauts de 90 à 110°/image et la manche à
    54° de la réf. Ramener aussi les poses de départ dans la borne (-200° et +160° sont la même pose, pas le même chemin).
  - **Mesurer la tenue avant de l'ajuster** : suivi automatique du gant (masque sombre, centre, point haut, aire) sur
    toutes les images ; la réf. monte jusqu'à l'image 50 puis reste à ±2 px, et seule l'aire respire (±2 %, période ≈ 50
    images), reprise comme une profondeur relative (`dz`, racine du rapport des aires).
  - **Doigts tendus et tour du couteau sont incompatibles avec nos doigts** : de la longueur de l'index, ils traversent
    le plan où le couteau tourne ; contacts sur 5 à 15 images à 50-70 % de flexion, aucun à 85 %. L'écart des doigts
    (abduction) ajoute des contacts avec le couteau pendu.
  - **Juger une planche réduite avec prudence** : un avant-bras vu sur une vignette de 0,3 a paru partir vers le haut ;
    en pleine taille, il descendait comme la réf. Mesurer (angle sur 1,6 et 3 studs) avant de corriger.
- **S3c, reprise d'un tronçon de l'Inspect** : `stages` limités à [0, 26] et [205, 235]. Toutes les images de ces
  tronçons sont des clés : la tenue (27 à 204) ne bouge pas (écart 0,0 px vérifié). Ce qui a compté :
  - **Caler le centre du gant (`H`, centre de la boîte de la pièce Main), pas seulement un point du poing**, et
    l'angle de la manche sur chaque image d'une sortie de tour (222-229). Sans cible de manche, l'avant-bras arrivait à
    plat (3 à 17° pour 35 à 50° dans la réf.) ; avec `arm` et `w_arm` 2, l'écart tombe à 2 à 4° et le gant à ≤ 25 px.
  - **Longueur apparente anneau → pointe** (`len`, ± 10 % sans pénalité ; `len_min` quand le couteau sort du cadre
    dans la réf., la longueur relevée n'est alors qu'une borne basse). Les deux sont mises à l'échelle du couteau
    par la calibration. Un couteau pendu vu par la tranche paraissait 40 % trop court.
  - **Flexion des doigts pendant un tour : courbe de flexion minimale sans contact**. Les doigts du gant sont
    gardés à leur longueur. On mesure les contacts par sous-image et par flexion candidate. On prend ensuite
    l'enveloppe en vallée, soit un seul aller-retour, à vitesse bornée (0,25/image). Clé à chaque image = maximum
    sur ± 0,5 image. Le couteau ne dépend pas de la flexion : `hand_fit.py refresh` recalcule poses, coût et mesures
    sans réajuster.
- **La main gantée est une aide à l'animation, jamais livrée** (décision de l'utilisateur, 10/12/2026) : `hand_*.py` et
  `hand/KarambitGlove.fbx` servent à poser index, pouce et doigts et à vérifier les contacts pendant l'ajustement. Ni
  la main ni ses meshes ne sont publiés ni ajoutés au viewmodel : en jeu, le bras fin de base seul (avant-bras à
  4,625, aucune pièce ajoutée), le couteau suit la trajectoire validée et tourne autour du bout du bras.
- **S4b, pistes livrées sans main** (`export_anims.py`, `install_anims.luau`) :
  - **Rig** (`export_anims.py rig` → `rig_knife.json`) : celui du viewmodel, sauf le repère du Motor6D `Handle`
    (RightHand → Handle), placé à l'anneau avec Z sur son axe. Entre deux clés, Roblox interpole la position du repère
    et fait tourner le couteau autour de lui par le plus court chemin : pendant les tours (≤ 51° par image), il tourne
    autour de l'anneau dans le bon sens. Aucune pièce invisible, rien en 3P, `dressArms` non concerné.
  - **Pistes** (`export_anims.py anim`, puis `make_rbxm.luau`) : une clé par image plus les `keys_extra` (attaques :
    les clés validées en S2). Equip et Inspect : clé ajoutée au milieu de chaque intervalle où ce que joue Roblox
    s'écarte de nos courbes de plus de 0,02 stud (ouvertures, fermetures, tours ; 67 et 324 clés).
  - **Contrôle** (`export_anims.py check`, interpolation joint par joint comme Roblox, 4 sous-images par image) :
    couteau et avant-bras aux images ≤ 6e-4 stud ; attaques ≤ 0,008 stud des sous-images validées en S2 ; Equip et
    Inspect ≤ 0,02 stud de nos courbes entre les images ; aucune rotation à contresens.
  - **Brancher** : `tools/anim/publish.sh … Karambit_ Equip Shoot Shoot2 Stab Inspect` → `export/ids.json`, puis
    `install_anims.luau` (repère du Motor6D `Handle`, dossier `Animations`) sur le XML du viewmodel, Studio déconnecté.
- **S4c, avant-bras replacé sans main** (`arm_fit.py`, corrections dans `arm/<Piste>.json`, appliquées par
  `export_anims.py`) : la main portait le couteau loin du bout du bras (jusqu'à 0,9 stud pendant les tours) ; sans
  elle, le couteau « volait » en jeu (retour de l'utilisateur, 10/12). Le couteau garde sa trajectoire, seul
  l'avant-bras bouge : bout déplacé et rotation autour de lui, ajustés sur toute la piste.
  - **Contact** : un point du manche ou de l'anneau doit entrer d'au moins 0,04 stud dans la boîte de l'avant-bras,
    et d'au plus 0,15 stud pendant les tours.
  - **Lame** : tous ses points, base comprise, n'entrent pas de plus de 0,02 stud. Exclure la base, parce qu'elle
    longe le manche, laissait encore 0,18 stud de Stab dans le bras, et la base se voit sortir du bras.
  - **Attaques** : on garde les clés validées en S2. En ajouter rapproche Roblox de nos courbes, mais l'écarte de ce
    qui a été validé entre les images (0,18 stud sur le Stab).
  - **Direction** : à ≤ 14° de la pose validée hors des tours.
  - **Hors champ** : le bout visible du bras (coupe de `RightUpperArm`, à 5,91 du bout) reste hors champ en 21:9.
  - **Régularité** et **pose validée** : la pose validée est tenue fortement là où elle convenait déjà.
  - **Pas des corrections** : un quart d'image pour les pistes avec tours. À l'image seulement, l'interpolation
    perdait le contact entre deux images (0,06 stud de vide).
  - **Export** : il ajoute aussi une clé là où le contact se perd entre deux clés.
  - **Résultat** : contact sur toutes les images et sous-images jouées, et couteau à ≤ 0,0005 stud de S4b aux images.
- **Ids d'animation réécrits** : `install_anims.luau` remplace chaque `Animation` au lieu de la modifier. Une
  `Animation` relue par Lune garde son id sous `AnimationContent`, que Lune 0.9 n'expose pas : changer `AnimationId`
  laissait l'ancien id.
- **Coup qui coupe l'Inspect** (`WeaponConfig.attackFadeTime`, `INSPECT_CUT_FADE` = 0,12 s) : la piste du coup part du
  repos, alors que l'Inspect tient le couteau loin de lui (430 à 690 px sur le Karambit) ; sans fondu, la main sautait
  au repos en une image. Fondu seulement pendant une inspection ; un coup au repos garde `AttackFadeTime` (0 pour les
  couteaux, #42). Un changement d'arme masque le viewmodel : pas de saut visible.
- **Rendu Studio sans publier** : `hand_render.luau` construit chaque pièce en EditableMesh
  (`CreateMeshPartAsync(Content.fromObject(...))`), triangles recentrés sur leur boîte (Studio centre la MeshPart sur
  elle). Le fond rend bleuté (≈ 166, 195, 211) : relever le viewport sur une capture, pas par la couleur du fond.

**Méthode rejetée (A1c à A1e, 09/12) : le couteau ajusté image par image.** Le couteau se retournait d'une image à
l'autre (jusqu'à 169° en une image sur l'Inspect, 104 à 148° sur les autres pistes, saut de profondeur de 1,78 stud) :
chaque image était résolue seule en 6 degrés de liberté sur une silhouette qui ne distingue pas face et tranche, le
masque mêlait main et couteau, et le bras était choisi après coup sans lien mécanique avec le couteau. Les notes
ci-dessous restent utiles pour l'extraction des images et le rendu, pas pour l'ajustement.

**A1c : le couteau d'abord, une clé par image (Shoot).** Les poses clés espacées (5 à 9 par piste), ajustées sur des
points et des angles, tombaient juste en chiffres mais ne ressemblaient pas au geste (jugé « catastrophique ») :
avant-bras et couteau en bloc, allers-retours de l'interpolation entre clés. Méthode retenue :
- `ref_frames.py` extrait chaque image de la réf. (30 i/s) et isole main, manche et couteau par **différence avec une image
  de fond** prise quand la main est hors champ (caméra fixe) : silhouette propre, sans tracé à la main ;
- `track_fit.py fit <Piste>` pose **le couteau seul** (position + rotation complète) sur chaque image : ~80 points de la
  lame et de l'anneau doivent tomber dans la silhouette (distance au masque), plus anneau, pointe, pied et milieu du dos
  relevés (`relev/<Piste>.json`, interpolés entre deux images relevées). Continuité forte en profondeur : avec l'anneau
  seul (poing qui rentre par le bas), un petit couteau lointain tenait dans le masque de la main. La dernière image est
  le repos du rig ; une tenue presque immobile (`hold`, Inspect) n'est ajustée qu'une image sur 8 ;
- **poing provisoire, puis bras** (A1d) : un bloc à l'échelle du gant (`Poing`, 0,9 × 1 × 1 stud) entoure le centre du
  manche et suit le couteau ; pendant un tour autour de l'index (`spin`), il garde une orientation interpolée et l'anneau
  reste au doigt. L'avant-bras part du poignet, derrière le poing (jamais au-dessus du manche jusqu'à l'anneau). Sa
  direction est cherchée sur une grille : **angle de la manche relevé d'abord**, épaule hors champ, lame non cachée,
  continuité. L'angle se lit sur la partie visible de la manche (jusqu'à 1,6 stud) : sur 0,8 stud, la perspective d'un
  bras qui vient vers la caméra donnait une manche vers le haut pour un relevé à 65° vers le bas. Une pénalité de lame
  cachée trop forte (×15) l'emportait sur l'angle (estoc, Equip : 30° d'écart) ; ×6 et l'angle ÷ 4 tiennent les deux ;
- une clé par image, donc pas d'interpolation qui dépasse ;
- rendus de jugement **sans skin** (couteau gris foncé uni, bras gris, fond gris clair, Atmosphere et effets coupés le
  temps du rendu), avec le poing, et quelques images `<Piste>_NP_XXXX` sans poing (ce que montre le jeu) ; flèches
  pointe / tranchant / axe de l'anneau dessinées aussi sur la réf. ; `track_fit.py compose` fait la vidéo côte à côte,
  les trajectoires, la vignette sans poing. **Le poing n'existe que dans le script de rendu** : ni dans le `.rbxm`, ni
  dans les pistes.
- **Sans poing (A1e), l'avant-bras va jusqu'au manche** : son axe passe par le centre du manche et son bout s'y arrête
  (un poignet placé derrière le poing laissait le couteau flotter une fois le poing retiré). Pendant un tour autour de
  l'index, le bout du bras va jusqu'à l'anneau (le doigt), avec une transition de 2 images. Contrôle dans les rapports :
  distance bout du bras → point touché, 0 px sur toutes les images.
- **Plafond de largeur apparente** de l'avant-bras à 0,15 de l'écran (repos : 0,138), poids fort : sans lui, un bras qui
  vient vers la caméra forme un bloc (Equip, second tour de l'Inspect). Il coûte quelques degrés d'angle de manche là
  où la réf. montre une manche très proche (Inspect 215-216 : 16°).
- **Finir la piste quand la réf. est au repos** : couper à la fin du geste annoncé (Shoot2 à 335,00 s) laisse un saut sur
  la dernière image, forcée au repos du rig. Relever jusqu'au repos (Shoot2 : 335,197 s, 30 images).

**Notification Rojo qui couvre le coin bas droit du viewport** (non fermable par le MCP en mode Edit : bouton absent de
`CoreGui`, `user_mouse_input` refusé en Edit) : **tourner la scène, pas la caméra**. Studio ignore le roulis de la
caméra en mode Edit (13/12 : `cam.CFrame = camCF * CFrame.Angles(0, 0, math.pi)` ne tourne pas l'image, la notification
reste dans le cadre). Caméra à `camCF`, pièces posées à `camCF * CFrame.Angles(0, 0, math.pi) * pose` : les images
sortent retournées, `redresser.py` les remet à l'endroit et la notification tombe dans le coin haut gauche, à recouvrir
de la couleur du fond. Vérifier sur une capture (cube de vue) avant de redresser (#714). `chain_render.luau` applique
ce retournement ; redressement : `uv run tools/anim/redresser.py <dossier> [--recadre x0,y0,x1,y1] [--coin 0.30,0.12] [--fond R,G,B]`.

**Studio n'accepte en HTTP que `localhost:34990`** (liste blanche non modifiable : « not in the Assistant HTTP
allowlist » pour 34991). Si une autre tâche tient ce port avec son `studio_server.py`, ne pas la couper : utiliser le
mode de secours ci-dessous. Le mode normal (`capture_server.py`, `CAPTURE_PORT=34990`) reste inchangé quand le port est libre.

**Rendu sans HTTP quand le port 34990 est pris** (mode de secours : `tools/anim/sync_capture.py`) : poses amenées par Rojo (JSON temporaire dans `src/shared`, devenu ModuleScript, supprimé après),
chaque pose tenue 0,45 s avec un repère d'interface (`CoreGui`) dont la couleur code l'index de l'image
(R = 20 + 3 × (i % 72), G = 0, B = 60 + 6 × (i // 72)), et un script qui capture la fenêtre en continu
(`find_window`/`grab` de `capture_server.py`) et enregistre l'image quand le même index est lu deux fois. 294 images
en une réservation.
Côté Studio : `tools/anim/sync_render.luau` (à coller dans `execute_luau`, mode Edit) lit les poses dans
`src/shared/__Poses.json` (JSON de capture_server.py, devenu ModuleScript `Shared.__Poses` ; à supprimer avant le
commit), retourne la scène, tient chaque pose 0,45 s et dessine un cadre `CoreGui` en bas à droite du viewport
(R = 20 + 3 × (i % 72), G = 0, B = 60 + 6 × (i // 72)).
Côté disque, à lancer avant le rendu : `uv run tools/anim/sync_capture.py <dossier> <nombre_images> [x,y]` (pixel du
repère dans la fenêtre Studio ; défaut 1574,890 pour une fenêtre 1938 × 1038, à remesurer sur une capture si la
fenêtre change ; code 1 s'il manque des images après 60 s + 0,7 s par image). Puis
`uv run tools/anim/redresser.py <dossier> --recadre 12,256,1624,938` (viewport de cette fenêtre) : le repère, retourné
avec la scène, tombe sous le recouvrement du coin haut gauche.
Essai du 21/12 (port 34990 tenu par un faux serveur de test) : 12 poses synthétiques, 12/12 images, 0 manquante,
~0,05 s par capture de fenêtre (643 captures pour 23 s dont 2 s de départ), repère 1574,890. Notification Rojo :
jamais apparue dans le viewport (ni à la connexion, ni à une synchro de fichier) : la taille du coin `0.30,0.12` n'est
**pas mesurée** sur une vraie notification (#714). Limites : si la notification couvre le repère, `sync_capture.py` n'en lit plus et le dit après 15 s ; le fichier `src/shared/__Poses.json` est ignoré par git.

**Prise 3P sans playtest** : en playtest, `DebugPlaytest` ancre le personnage et l'arme disparaît au moindre respawn. En
mode Edit, cloner `StarterPlayer.StarterCharacter`, ancrer, poser chaque pièce le long des Motor6D
(`Part1 = Part0 · C0 · Transform · C1⁻¹`, Transform de `WeaponThirdPerson.POSES.Melee.Joints`), puis
`WeaponThirdPerson.build(char, nom)` et placer les pièces soudées. Le `Grip` 3P du karambit se déduit de la prise du
viewmodel : avant-bras fin → main R15 (X → -Z, Y → Y, Z → X).

### Reprise sans main (12-13/12, pistes publiées en S3)

Pistes en jeu : Shoot (`joint_fit.py`), Shoot2 (`attack_exit.py build`), Stab (`attack_exit.py stab`), Inspect et
Equip (`inspect_track.py`), plus une **Idle** (`inspect_track.py idle`). Mesures et vidéos :
`worktrees/.briefs/karambit-695-anim4-R2b`, `karambit-695-anim5-S1`, `-S1b`, `-S2`.

**Méthode.**
- **Orientation du couteau par la silhouette de la lame** (`ref_blade_fit.py`) : la lame de la réf. est segmentée et le
  couteau 3D ajusté sur son contour. Image par image, l'ajustement saute d'une solution à l'autre (50 à 100°) : il faut
  un **ajustement conjoint** sur toutes les images du coup (`joint_fit.py`), avec le poignet en courbes continues.
- **Prise « E centrée »** (`grip_centre.py`), pour toutes les pistes : avant-bras avancé de 0,30 stud dans son axe, le
  manche traverse le bras par son milieu (centre à −0,15 de la demi-section, 0,556 stud du bout). Le poignet tourne
  autour du centre du manche (pli autour de son axe, déviation perpendiculaire), ce qui garde le manche centré.
- **Le rig garde l'ancien repos** : hors animation, le jeu montrait la pose du rig, pas le repos E centrée. D'où une
  piste **Idle** (repos E centrée tenu, en boucle, jouée sous les actions par `ViewmodelSystem`). Toutes les pistes
  commencent (sauf l'Equip) et finissent sur sa pose à 1e-5 stud près. Vérifié en jeu : avant-bras − couteau dans les
  axes de la caméra = (−0,155 ; −0,012 ; 1,751), attendu (−0,155 ; −0,012 ; 1,751), ancien repos (−0,152 ; −0,304 ;
  2,051).
- **Hauteur du coude** : la mesurer sur la **silhouette du bras** (bord haut aux colonnes x = 0,7 / 0,8 / 0,9), pas sur
  son axe. Un bras qui passe près de la caméra a un axe bas et une silhouette haute (Shoot2 : axe à 0,94, bord haut à
  0,33). Réf. : masque de la manche par sa couleur (B − G > 25, G < 105, |R − G| < 20).
- **Sortie de cadre sans retournement** (Shoot2) : garder couteau et poignet des images où la lame se voit, puis faire
  **glisser** le bout du bras dans le plan de l'écran (profondeur gardée, accélération qui l'amène sur la main de la réf.
  une image plus tard), le bras visant la place de sa coupe. Rejetés :
  - prolonger le vissage du dernier pas fait entrer la coupe dans le cadre ;
  - tourner autour de la coupe amène le bras vers la caméra, et il devient une dalle.
- **Retour sans mouvement parasite** (Stab) : refaire la redescente **côté bras** (Slerp de l'avant-bras corrigé par deux
  rotations nulles aux bouts, bout sur une courbe, poignet ramené au neutre), réglée pour que l'angle à l'écran, le grand
  axe visible, le bout et les rotations restantes ne reviennent jamais en arrière. Refaite côté couteau, la rotation 3D
  monotone donnait un bras qui s'aplatit puis se redresse à l'écran (perspective).
- **Tours de l'Inspect** : la position du couteau est rapprochée de 65 % de son écart à la tenue (même translation au
  bras), le geste du tour gardé. L'approche qui suit est courte (profondeur max. 4,63 → 3,09).
- **Bras qui suit la piste publiée** en prise E centrée (aller du Stab, Equip) : pli et déviation ajustés quart d'image
  après quart d'image sur la direction publiée, avec un terme qui garde coude et coupe hors du cadre.

**Pièges.**
- Mesurer la largeur apparente du bras ne suffit pas à voir une « dalle » : c'est la face du bras vue à plat qui se lit
  comme une planche. Juger sur le rendu.
- Le grand axe de la partie visible du bras (comme sur la manche de la réf.) se lit mieux que l'angle près du bout pour
  comparer à la réf.
- Un bras qui pivote autour de sa coupe vient vers la caméra ; un bras qui pivote autour du bout fait entrer sa coupe.
- `export_anims.py check` ne s'applique qu'aux pistes de l'ancienne chaîne ; pour les autres, contrôler durée,
  marqueurs, temps croissants et écart des bouts à la pose de l'Idle.

### Raccords de l'Inspect (13/12, `inspect_raccords.py`)

L'Inspect en jeu est un **post-traitement de la piste S3** (`git show 45b556af:…/export/anim_Inspect.json`), écrit
dans `retarget/source/anim_Inspect.json` (puis reporté, #849) : raccord R1 (18 → 24, Bézier sur SO(3) et l'anneau, vitesses reprises aux bouts),
rotation de la lame présentée **jusqu'à la tranche** (204 → 213, aux angles à l'écran de la réf.), tour autour de
l'index **dans le plan du couteau** (par la tranche à 217-218 comme la réf.), retour au repos d'un seul profil (bras
parti à 221, couteau à 222) **au rythme du poing de la réf.**, repos à 238, piste de 8,000 s (S3 : 7,833 s). Publiée
le 13/12 (id `116985120482300`, `export/ids.json`) et branchée par `install_anims.luau` ; vérifiée en jeu (fin sur
l'Idle sans saut, coup qui la coupe en fondu, `DebugPlaytest` 9/9). Mesures, vidéos :
`worktrees/.briefs/karambit-695-inspect-raccords`, `karambit-695-inspect-r2-tranche` (`etape2`, `etape3`).
Republier : `inspect_raccords.py build`, `retarget/retarget.py`, `make_rbxm.luau … Inspect`, `publish.sh … Karambit_ Inspect`, puis
`install_anims.luau` (Studio déconnecté de ce Rojo).

**Pièges.**
- **Une rotation qui dépasse la tranche se lit comme une « téléportation »** : la S3 tournait la lame présentée d'un
  quart de tour de plus que la réf. en une demi-image (207,5 → 208, 35,8°/quart d'image, le bras à 3,8°/q), lame montrée
  par l'autre face de 208 à 213. Mesurer la **face signée** (cos entre la normale du plat et la direction lame →
  caméra ; + face présentée, 0 tranche) et l'angle à l'écran, image par image, réf. et nôtre : c'est ce que voit
  l'utilisateur. En 3D, les ajustements de la réf. ont des solutions miroirs (même face vue, 140° d'écart) : ne pas
  comparer des écarts 3D.
- **Sans poing, l'avant-bras cache une lame qui pend sous l'anneau** (210-213) : il part de l'anneau et vient vers la
  caméra. Aucune inclinaison, rotation du bras autour de son bout (±40°) ni avance du couteau le long de la visée ne la
  montre à l'angle de la réf. (78-95°) sans la faire entrer dans le bras. Retenu (13/12) : l'angle de la réf., lame
  cachée, anneau vu par la tranche ; la variante lame visible pendait 30-50° plus à gauche.
- **Roulis vers une face : chercher sur la face signée.** `roll_near` (outils des raccords) cherche une racine de |cos| :
  deux racines symétriques, le suivi peut passer sur l'autre face sans que le chiffre change. `roll_signed` le
  remplace ; il ne cherche pas quand la pointe est dans l'axe de visée (roulis indéfini, sinon saut de 80°/q).
- **Minutage : lire la réf. jusqu'au repos immobile.** La vidéo de réf. fige l'image de 245 à 297 (écart d'image
  exactement nul, arrêt sur image du montage) : la fin du mouvement est à 238 (poing au repos), pas à 297. Relever le
  trajet du poing image par image (`outils/restref.py` du dossier `karambit-695-inspect-r2-tranche`) et caler le
  retour sur la part parcourue.
- **Vérifier en jeu : pendant le playtest, les bots tuent le joueur entre deux appels MCP** : figer les bots
  (`workspace:SetAttribute("DebugBotsFreeze", true)`) avant de rejouer l'Inspect ; pour une capture à une image
  donnée, figer la piste (`AdjustSpeed(0)`, `TimePosition`) dans le même appel que sa recherche.
- **Ne pas relancer `inspect_track.py inspect`** : il lit `retarget/source/anim_Inspect.json` comme base, qui est désormais la
  sortie d'`inspect_raccords.py`. Un changement de l'Inspect part de la S3 (`45b556af`) dans `inspect_raccords.py`.

### Descente du Stab (16/12, `stab_descente.py build Q3`)

Le Stab en jeu est Q3 (id `110218184989624`) : Q2 recopiée avant 12 et après 22, entre les deux une seule courbe
d'orientation du couteau (`Q3_NODES`) et un bras réglé sur celui de L (`LameQ3`, variable `STAB_Q2` = piste Q2).
Mesures, vidéos : `worktrees/.briefs/karambit-695-stab-aspect`, `karambit-695-stab-zigzag`.

**Piège : des clés d'aspect réglées image par image se contredisent entre elles.** Q2 (clés 15 à 21, chacune juste à
l'écran) faisait partir la lame, l'arrêter, la ramener puis la relancer (« petit zigzag » vu par l'utilisateur) : retour
de 3,3° du cap à 17,75, vitesse de 0,4 à 6,1 °/quart d'image. Avant de rendre, contrôler **au quart d'image** les
changements de sens (cap, angle à l'écran, pointe, face, grand axe du bras) et la vitesse (pas de quart sous 70 % du
plus rapide d'avant, saut ≤ 1 °/q). **Démarrer la rotation pendant la tenue** (dès 12-13), plutôt qu'une ligne lente
qui arrive presque arrêtée sur la première clé. Préférer peu de nœuds réglés sur ces critères à des clés par image.

**Écarts connus** (à reprendre, #695 reste ouverte) :
- **Inspect, tour 1** (5,25 → 6,25) : le couteau part à 29°/quart d'image en une image (saut de 17°/q), hérité de la S3.
- **Inspect, 205-208** : la tenue A montre le plat plus de face que la réf. (+0,9 contre +0,4) ; la rotation vers la
  tranche part de plus loin. **213-216** : la réf. cache le couteau dans la main, le nôtre reste au bout du bras.
- **Montée de l'Inspect** (20 → 26) : bras à 36–39° contre 45° pour la réf. (un pli de −60° serait nécessaire).
- **Shoot2, image 5** : la lame est encore visible dans le coin bas gauche (la réf. n'y montre que la manche) ; les
  coins du coude passent sous le bord bas de 3,25 à 5,25.
- **Stab, tenue en haut** (7 à 13, couteau hors champ) : bras incliné à 48–56° contre 77° pour la réf., pour garder la
  coupe hors du cadre en prise E centrée.

### Idle plus loin, gestes reportés (23/12, pistes en jeu)

La pose de repos a été recalée sur CS:GO (couteau environ 17 % plus petit, variante C retouchée) et les cinq gestes
reportés sur elle, validés en vidéo puis publiés. Ids : `export/ids.json`.

**`export/anim_<Piste>.json` et ses `.rbxm` font foi.** Ils sortent du report, `retarget/retarget.py` (#849), dernière
étape de la chaîne :

```bash
uv run assets/karambit_viewmodel/retarget/retarget.py          # retarget/source/ -> export/anim_<Piste>.json
uv run assets/karambit_viewmodel/retarget/retarget.py --check  # compare sans écrire, code 1 si écart
```

- `retarget/source/` : les pistes sur l'**ancienne** Idle. `inspect_raccords.py` et `stab_descente.py` y écrivent par
  défaut, et les autres générateurs y lisent la piste de comparaison. Une piste produite ailleurs (`attack_exit.py`,
  `inspect_track.py`, `joint_fit.py`… dans un dossier de sortie) se copie dans `source/`, jamais dans `export/`.
- `retarget/idle.json` : la nouvelle Idle. `retarget/fenetres.json` : fenêtres par piste, réglées sur les gestes
  actuels ; un geste dont le rythme change demande de les revoir.
- Après le report : `make_rbxm.luau`, `publish.sh`, `install_anims.luau`, comme avant.
- Garde-fou : `tests/specs/KarambitTracks.spec.luau` échoue en CI si une piste de `export/` ne finit plus sur l'Idle
  exportée, ou si l'ancienne Idle y revient.

- **Changer d'Idle sans changer le geste** : couteau et bras reculent ensemble le long de la ligne œil → manche, à
  échelle constante sur toute la piste. Effacer le recul au cœur du geste faisait grossir le couteau quand le coup partait.
- **Reculer le bras rapproche sa coupe du cadre** : pièce `RightUpperArm` glissée de 0,62 stud dans son axe (au-delà de
  0,65, un sillon se voit au raccord), et bras incliné de 0,5 à 2,5° sur trois pistes.
- **Vérifié en jeu** : poses jouées par les assets publiés à ≤ 0,03 stud des vidéos (0,09 au départ de Shoot), durées et
  marqueurs inchangés.
- **Défauts gardés (décision de l'utilisateur)** : coupe du bras visible au Stab, manche posé devant le bras sur Equip et
  Stab.
- **`install_anims.luau` ne touche pas au Motor6D `Handle`** : son `C1` porte le recalage du mesh CS:GO. L'ancienne version
  le remettait à la valeur de `rig_knife.json` et décalait le couteau de 0,018 stud.
- **Mesurer une pose en partie** : `Stop` sur une piste figée (`AdjustSpeed(0)`) ne l'arrête pas, elle reste mélangée à la
  suivante (50/50, écarts de plusieurs studs). Faire `AdjustSpeed(1)` puis `Stop(0)`, et attendre avant la mesure.

## MIASMA (#694) : Idle et Equip

Chaîne : `assets/concepts/couteau-miasma/anim/specs_ie1.py` (Idle A, boucle de 8 s) et `specs_ie1b.py <d> A4` (sortie
« Soulevée », 1,20 s) écrivent des `poses.json` ; `assets/miasma_viewmodel/export_anims.py <export> Idle=… Equip=…`
ne réécrit que les pistes données (inutile de relancer le coup lourd H3, 15 min) ; `build.sh` écrit les
KeyframeSequence et le viewmodel ; `tools/anim/publish.sh … Miasma_ Idle Equip`, ids dans `export/ids.json`, puis de
nouveau `build.sh`. Preuve dans Studio : `preuve/preuve.luau` (mode Edit, `TRACK = "Idle"`) ; en jeu :
`preuve/sonde_jeu.luau` (contexte Client) et `preuve/sonde_analyse.py` (`preuve/repos_rig.luau` relève les repères au
repos du viewmodel construit).

Ce qui a marché :
- **Idle = piste bouclée en priorité Idle** (`Loop` et `Priority` de la KeyframeSequence, `loop`/`priority` de
  `anim_Idle.json`) : l'image 240 (= image 0) est rajoutée pour que la boucle dure 8 s pile. `ViewmodelSystem` la lance
  à l'équipement, sous les actions : les pistes d'action couvrent tous les joints à poids 1, l'Idle n'y transparaît pas,
  et le fondu de fin naturel (0,3 s) ramène sur l'Idle au temps où elle en est. Écart de l'Idle à R2 : 0,037 stud et
  0,29° au plus, donc un départ d'attaque (`AttackFadeTime = 0`) saute de 3,3 px au pire instant de la boucle.
- **Respiration dans la piste, pas dans le code** : le balancement du viewmodel (`ViewmodelSystem`) ne lit que la visée
  de la souris, nul à l'arrêt ; les deux s'additionnent sans se contredire.
- **`EquipTime` = instant où l'arme arrive en tenue** (0,93 s), pas la durée de la piste (1,20 s) : le reste est le
  tassement, qu'une attaque peut couper sans saut visible.
- **Sortie sans vue** : la caméra ne bouge pas (pas de table dans `WeaponViewTables`).

Pièges :
- **Les mains sont déjà au bord bas de l'écran en R2.** Une sortie qui fait pendre la lame longtemps sous les mains se
  passe hors cadre : l'image paraît figée (premiers essais, A2 et A3). Faire entrer l'arme en diagonale depuis le coin bas
  droit, en mouvement continu (pointe ≥ 14 px par image de la première image visible au dépassement).
- **Test de visibilité sur le contour de la lame et les avant-bras**, pas seulement sur la pointe, l'œil et les mains :
  la base du fil, large, dépassait dans le coin dès l'image 0 (premier rendu d'A4, refait).
- **Vérification en jeu** (E2, 15/12) :
  - `PrimaryPart` du viewmodel absent dans Studio, et une reconnexion Rojo (nouvelle `rev` dans
    `worktrees/.run/studio.target`) ne le rétablit pas : le remettre sur `HumanoidRootPart` en mode Edit, comme dans
    le fichier, avant le playtest.
  - MIASMA n'est pas dans `DEFAULT_ITEMS` : `DebugPlaytest` échoue (« aucun outil ») tant qu'il n'est pas équipé. Au
    menu (personnage absent), `EquipItem:FireServer("knife", "weapon.miasma", "")` depuis le client ; un Tool cloné
    dans le sac est retiré par `InventoryStore`. Remettre ensuite le couteau d'avant : l'équipement est sauvegardé.
  - Appuyer sur la touche de l'arme en main ne la range pas : pour rejouer une sortie, passer par l'autre arme (1 puis
    2).
  - `record_window.py` lit l'écran : Studio doit être au premier plan, sinon rien n'est gardé.
  - Une réponse d'`execute_luau` est coupée à 100 000 caractères : relire la sonde par tranches de 180 relevés.
  - Mesures (sonde en jeu) : Idle à 0,0008 stud et 0,03° de l'export, Equip à 0,0016 stud (avant-bras 0,008 stud) ;
    retour sur l'Idle en fin d'Equip, d'attaque 1, de coup lourd et d'Inspect par pas de 0,2 à 0,44 px, comme l'Idle
    seule (0,3 px).

## Rig et code du viewmodel

Repris du retour d'expérience de la M9 (`docs/notes/retex-viewmodel-m9.md`).

- **Rig par script :** extraire de Studio les CFrames relatifs à la `HumanoidRootPart` et les C0/C1 des Motor6D (`rig.json`), puis les reconstruire dans Blender avec `C = (x, -z, y)`. L'export applique `Transform = C0⁻¹·Part0⁻¹·Part1·C1`.
- **La pose de repos du rig est la pose idle**, en recalculant `C1 = Part1⁻¹·Part0·C0` : sans animation Idle, le rig y revient à la fin de chaque piste, sans saut visible.
- **Retour au repos d'une piste mesurée :** les derniers relevés, pris quand l'arme se pose, tremblent de ±5 à 10 px
  autour du repos et la spline relance l'arme (fin du Reload de l'AWP : 18 puis 43 °/s alors qu'elle ralentissait,
  perçu comme un mouvement parasite du bras tendu, #403). Remplacer ces relevés par une approche continue et vérifier
  que la vitesse angulaire de la Handle ne fait plus que décroître (`frames_<Nom>.json`, voir l'Inspect plus haut).
- **Bras tendu = à-coup :** une main hors de portée tend le bras, l'IK le bloque puis le relâche d'un coup (fin du
  Reload de l'AWP, #403 : bras gauche tendu 0,2 s, signalé par l'utilisateur). `follow_shoulder` (`build_anims.py`)
  avance l'épaule en douceur au-delà de 96,5 % de l'allonge ; le bras gauche de l'AWP est déjà à 96 % au repos, une
  compression plus tôt changerait la tenue de toutes les pistes. Contrôle sans rendu : allonge et alignement épaule,
  coude, poignet image par image (alignement 1 = bras tendu).
- **IK à deux os :** si la cible est hors de portée, c'est l'épaule qui suit la main. Sinon la main se décroche de l'avant-bras, ce qui se voit à une translation non nulle de `RightHand` dans la piste. Dans le viewmodel R15, le pivot du Motor6D d'épaule est à environ 3 studs du bras (grande translation dans C1).
- **Orientations :** ne pas deviner des angles d'Euler. Les calculer par ajustement numérique à partir de directions cibles (axe du couteau, sens du tranchant).
- **Mêlée :** le coup est déclenché par le marqueur `Stab Sound` (`WeaponSystem`).
- **Modèle 3e personne :** `WeaponThirdPerson` clone les pièces du viewmodel et a besoin d'une pièce `Handle`. Les CFrames en mode Edit des pièces de l'arme doivent donc être justes.

## Bras fins (#664, #680)

**Les bras du jeu** : un avant-bras droit et continu du bord de l'écran à l'arme, sans coude visible, arêtes légèrement
arrondies, couleur peau, **sans main visible**. AWP et M9 les portent depuis #680 (le Ka-Bar aussi, retiré en #703) (bras redessinés, mouvement
de l'arme inchangé : voir « Passer une arme aux bras fins » plus bas). Viewmodel de test :
`ArmsTestRig` (fusil provisoire en blocs, sans Tool, jamais donné aux joueurs ni listé dans le catalogue).
`verify_place.luau` le déclare banc d'essai (`TEST_VIEWMODELS`) : pas de pièce de référence de profil exigée, et échec si
un Tool le référence. Retours de l'utilisateur (2026-12-04) : v1 en blocs carrés de 0,7 « trop fine, trop carrée »,
fusil orienté vers la gauche ; v2 arrondie à 0,16 « trop arrondie », mains-cubes visibles refusées ; v3 (ci-dessous)
validée sur captures.

- **Source :** `tools/anim/ThinArms.luau` (cotes, résolution, contrôle, construction, pour Lune) et
  `assets/arms_test_rig/build.luau`, qui écrit `assets/rbx/ViewModels/ArmsTestRig.rbxm`, `assets/arms_test_rig/rig.json`
  (C0/C1 au format des `rig.json` d'arme, plus la taille de chaque pièce) et `poses.json` (par pose : CFrame de chaque
  pièce dans l'espace caméra, au format de `studio_render.luau`, et Transform de chaque Motor6D). Le `.rbxm` se régénère,
  il ne s'exporte pas depuis Studio : `lune run assets/arms_test_rig/build.luau` (`--check` : contrôle seul, rien
  d'écrit), Studio déconnecté de ce serveur Rojo.
- **Cotes (`ThinArms.SPEC`, studs) :** section carrée 0,85 aux arêtes arrondies de 0,08 ; épaule → coude 1,5 ; coude →
  poignet 2,9 ; couleur `CharacterConfig.SKIN_COLOR` (204, 142, 105), SmoothPlastic. Pivots d'épaule dans l'espace
  caméra : droite (1 ; -1,5 ; 0,9), gauche (-0,5 ; -1,7 ; -0,2), hors de l'écran. Chaque segment déborde d'une
  demi-section au-delà du coude (pas de jour quand le bras plie) : pièces de 1,925 et 3,325 de long.
- **Mesh arrondi :** un seul bloc, `tools/anim/thin_arms_mesh.py` (Blender sans interface, biseau de 5 segments, normales
  durcies) → `assets/arms_test_rig/mesh/thin_arms.fbx` → `bash tools/publish_asset.sh <fbx> Model ThinArmsMesh`. Le
  MeshId se relève sans Studio : `asset-delivery-api` (cf. « Publier un asset ») rend le Model, que Lune ne relit pas
  (`Tags`) : `rojo build` d'un projet qui ne contient que lui, vers un `.rbxmx`, puis lire `MeshContent` et
  `InitialSize`. `MESH_SEGMENT` porte l'id et la taille native ; `ThinArms.build` refuse des cotes qui ne lui
  correspondent plus (republier). L'avant-bras utilise le mesh à sa taille native ; le bras (hors de l'écran) l'étire.
  Lune écrit `MeshId` et `InitialSize` d'une MeshPart (pas `MeshContent`).
- **Pas de main :** la pièce `<Côté>Hand` existe (noms R15, point de prise des animations) mais c'est une Part invisible
  de 0,2 ; elle est centrée sur le point de contact sous l'arme (dessous du boîtier pour la droite, du garde-main pour la
  gauche), et l'avant-bras s'arrête juste dessous.
- **Pièces :** modèles `LeftArm`/`RightArm` (exclus du modèle 3P par `WeaponThirdPerson`), MeshParts `LeftUpperArm`,
  `LeftLowerArm` et Part `LeftHand`, et leurs équivalents droits : une pièce par segment, pour une manche future (couleur
  ou matière par pièce). Les cartes de tenue que `CharacterAppearance.dressArms` pose sur les bras à l'équipement ne
  suivent pas ce mesh (UV d'un bloc, pas du rig R15), et son amincissement des `*UpperArm` (×0,96, hors écran ici)
  s'applique : à traiter avec les skins de personnage (#521). `dressArms` ne pose de carte que sur une MeshPart : la
  main est une Part, qui refuse une `SurfaceAppearance`, et l'erreur coupait l'équipement de l'arme pour un joueur en
  tenue (`DebugPlaytest` : `FAIL EQUIP`).
- **Export Studio :** `studio_export.luau` saute `ArmsTestRig` et `receive.luau` ne le supprime jamais (`GENERATED`) :
  le `.rbxm` ne vient que de `build.luau`.
- **Motor6D (noms R15) :** `<Côté>Shoulder` (FakeCamera → UpperArm : C0 = point d'épaule sans rotation, C1 =
  UpperArm⁻¹·C0), `<Côté>Elbow` et `<Côté>Wrist` (pivot au coude ou au poignet, orienté comme l'avant-bras). Au repos
  toutes les Transform sont l'identité ; le coude ne plie qu'autour de l'axe X de ses pièces, et une main tenue a une
  Transform de poignet nulle. Arme : `FakeCamera` (PrimaryPart, sur la caméra) → `Joint` (pose de l'arme) → `Handle` →
  autres pièces, comme l'AWP. Une pose = Transform `C0⁻¹·Part0⁻¹·Part1·C1` (`ThinArms.transform`).
- **Visée :** l'arme est posée canon vers le réticule (`aimed` : point visé à 40 studs sur l'axe de la caméra), comme les
  références ; un fusil tourné de 16° vers le centre (v1) paraissait viser à gauche. `CFrame.lookAt` de Lune 0.9 rend un
  LookVector **opposé** à la cible : construire le repère avec `CFrame.fromMatrix`.
- **Coude invisible :** il reste une articulation, mais `ThinArms.check` refuse une pose dont un point du bras (épaule →
  coude) ou du bout de l'avant-bras au coude est à l'écran (points pris le long des arêtes, ceux derrière la caméra
  ignorés), une pose dégénérée (NaN), ou dont l'allonge (épaule → poignet / longueur du bras) sort de [0,35 ; 0,9] :
  au-delà de 0,9, bras tendu et à-coup (« Bras tendu = à-coup »). Le bras gauche part de plus près (épaule à z = -0,2) :
  un fusil long met sa main gauche à 3 à 4 studs devant la caméra. Mains au contact de l'arme (v3), le coude gauche
  remontait dans le champ en pose épaulée : épaule gauche abaissée à y = -1,7 et fusil épaulé un peu plus bas.
- **Appliquer le rig à un nouveau viewmodel :** reprendre `assets/arms_test_rig/build.luau` : prises de chaque main dans
  le repère de l'arme (`GRIP_RIGHT`, `GRIP_LEFT`), pose de l'arme au repos, `ThinArms.solve` par main, `ThinArms.check`,
  puis `ThinArms.build`. Pour une piste, résoudre chaque image de la même façon et vérifier `check` sur toutes.
- **Aperçu sans Studio :** `uv run tools/anim/preview_pose.py <rig.json> <poses.json> <pose> <sortie.png>` dessine les
  pièces en boîtes au FOV du jeu (faces coupées au plan proche, tri approximatif, sans arrondi) : pour régler cadrage et
  épaisseur avant le rendu Studio.
- **Afficher le rig en playtest** (pas de Tool) : contexte Client, cloner `ViewModels.ArmsTestRig` dans la caméra, lui
  donner `PrimaryPart = FakeCamera` (#666) et le recaler par `BindToRenderStep` (`vm:PivotTo(cam.CFrame)`) ; une autre
  pose s'applique en posant à chaque image les Transform de `poses.json`. Écart mesuré : 0,0002 stud entre chaque main
  et sa prise, 0 au poignet. Figer les bots (`DebugBotsFreeze`) : ils tuent le joueur pendant les captures, ForceField
  compris.
- **`PrimaryPart` absent :** après chaque réécriture du `.rbxm` (Studio déconnecté pendant l'écriture), le Model est
  arrivé sans `PrimaryPart` à la connexion suivante (#666) ; un Disconnect/Connect l'a rétabli la première fois.
  Contrôler `PrimaryPart` avant un playtest.
- **Bras 3P :** non concernés. Le modèle 3P ne clone que les pièces de l'arme (`VIEWMODEL_EXCLUDE`) et les autres joueurs
  voient les bras du personnage.

**Mesure de la largeur apparente** (`uv run tools/anim/arm_width.py <image> <ax,ay> <bx,by> [tolérance] [annotée.png]`) :
image 16:9 (capture Studio recadrée au centre, FOV 90° vertical), A au bord de l'écran et B au poignet sur l'axe de
l'avant-bras, **parallèle à ses arêtes** (un axe de travers donne des coupes obliques, trop larges) ; à 35, 50 et 65 % de
AB, longueur du segment de même couleur perpendiculaire à l'axe, médiane rapportée à la largeur de l'image. Une texture
(tenue) ou un objet qui chevauche l'avant-bras arrête la coupe : peindre les bras en aplat sur le clone en jeu pour
mesurer, et lire chaque coupe sur l'image annotée. Relevés du 2026-12-04 :

| Bras | Largeur / écran |
|---|---|
| AWP actuelle, tenue (bras droit, bas de l'écran, bord droit en partie masqué par la crosse) | 0,19 (≥ 0,175) |
| v1 (carré 0,7) : repos / épaulé, bras gauche | 0,093 / 0,086 |
| v3 (0,85 arrondi à 0,08) : repos / épaulé, bras gauche | 0,116 / 0,099 |
| Killstreak, AK au repos (vidéo, 52 s) | 0,120 |
| Sniper Arena, AWP (`s_a.png`) | 0,098 |

`ThinArms.apparentWidth` (largeur calculée, affichée par `build.luau`, section arrondie comprise) a donné 0,094 / 0,084
(v1) et 0,111 / 0,103 (v3) pour ces mesures : régler `WIDTH` sur ce calcul, puis confirmer par une capture. L'arrondi
réduit la silhouette d'un bras vu en biais (v2 : 0,087 mesuré pour 0,110 calculé sur un carré, rayon 0,16). La largeur
varie avec la profondeur : un avant-bras près de la caméra (bras droit) paraît plus large pour la même section.

### Passer une arme aux bras fins (#680)

**L'arme ne bouge pas, les bras se redessinent.** `tools/anim/thin_arms_redraw.luau` part des **pistes publiées** (pas
des JSON d'`export/`, qui peuvent dater) : aucune Pose de l'arme n'est touchée, la main invisible prend à chaque image
la place exacte de l'ancienne main R15 (un couteau y est soudé), et seuls les bras sont recalculés, image par image :

- **Bout de l'avant-bras sur la prise :** ancienne main poussée dans l'arme (`into`), boule de culasse (`knob`, poids
  lissé dans le temps : brut, il basculait en deux images), décalages demandés par l'utilisateur (`shift` : main droite
  vers la gâchette ; `magazine` : main gauche de l'Inspect vers le chargeur).
- **Épaule qui accompagne le geste :** elle suit 30 % (AWP) à 35 % (couteaux) du déplacement de la prise depuis l'Idle,
  à travers un ressort critique (≈ 0,1 s de retard), revient sur son pivot en fin de piste, et avance en douceur au-delà
  de 0,8 de l'allonge, **sans monter** (une épaule qui monte vers une prise haute fait entrer le coude par le bas).
- **Coude par IK ; s'il se verrait,** plus petite correction trouvée par grille (pli tourné autour de l'axe épaule →
  prise, épaule abaissée, bras redressé vers l'épaule), lissée dans le temps et ramenée à 0 à la première et à la
  dernière image (raccord à l'Idle).
- **Couteau, prise en poing (variante D, 07/12) :** l'avant-bras fait 50° avec l'axe du manche, côté épaule,
  et s'arrête au milieu du manche, comme le poing du couteau CT de CS:GO (≈ 50° au repos, ≈ 30° à l'Inspect). Rejetées :
  avant-bras dans l'axe du manche (B, « l'arme est tenue dans l'avant-bras »), avant-bras de l'IK avec le manche au bout
  (A : le couteau flotte sans bras quand l'avant-bras part hors champ), mélanges (C), 70° (E). Bras gauche caché.
  **Remplacée pour la M9 par B2z** (ci-dessous) : D ne sert plus que de référence d'orientation.
- **La prise d'un couteau suit la main, pas le manche :** repère du manche au repos porté par `RightHand`. Pendant
  l'Equip de la M9, le couteau tourne dans la main ; un avant-bras calé sur le manche tournait avec lui (4 700 °/s).

```bash
# ancien viewmodel en XML (Lune 0.9 ne relit pas les .rbxm de Studio, mais relit le XML de Rojo)
rojo build <projet ne contenant que assets/rbx/ViewModels/<Nom>.rbxm> -o <ancien>.rbxmx
bash tools/anim/download_anims.sh <pistes> Equip=<id> Idle=<id> ...      # ids : <Content name="AnimationContent">
lune run tools/anim/thin_arms_redraw.luau <ancien>.rbxmx <pistes> <sortie>   # rapport.txt ; couteau : B2z par défaut
#   (THIN_ARMS_KNIFE=<variante> pour une autre ; lancer depuis la racine : B2z rejoue D dans <sortie>/_orientation_D)
uv run tools/anim/thin_arms_knife_check.py <sortie> <sortie de référence> <rapport.txt>   # couteau, sans rendu
# vidéo avant / après, toutes les images à 30 i/s (Studio réservé, capture_server sur 34990) ; --sans-avant compare
# deux sorties à bras fins (colonne « actuel » = sortie publiée), « Nom=dossier:Stab » limite une variante à une piste :
python tools/anim/thin_arms_shots.py <prises.json> <Nom> 'Equip@*' 'Shoot@*' [--sans-avant] -- actuel=<publié> nouveau=<sortie>
#   puis tools/anim/thin_arms_studio_render.luau dans execute_luau (SKIN = "<skin>" pour un skin), puis :
uv run tools/anim/thin_arms_video.py <x0,y0,x1,y1> <video.mp4> "<prises.json>.index.json|<captures>"
# publier (chemins Windows : curl ne lit pas /c/...), puis écrire le viewmodel hors de Studio connecté
bash tools/anim/publish.sh "$(cygpath -m <sortie>)" <Prefixe> Equip Idle ...
lune run tools/anim/thin_arms_redraw.luau <ancien>.rbxmx <pistes> <sortie> --ids ids.json --write <vm>.rbxm
```

Pièges et mesures :

- **Échelle du modèle :** l'AWP est un Model mis à l'échelle (`ScaleFactor` 0,517). Roblox multiplie par elle la
  translation des Poses jouées ; les C0/C1 du fichier sont déjà à l'échelle. Le script lit `ScaleFactor` dans le XML.
- **Caméra = `PrimaryPart`** (`FakeCamera` pour l'AWP, `HumanoidRootPart` pour les couteaux). Pivot d'épaule gauche de
  l'AWP : (0,3 ; -2,1 ; 0,3), seul sans bras ni coude à l'écran sur toutes les pistes.
- **Mains de l'AWP verrouillées sur l'arme à l'Idle** (dérive 0,003 stud dans le repère de la Handle) : elles ne la
  quittent qu'à la culasse. La pose de repos du rig (Transform identité) n'est pas l'Idle : la référence du suivi
  d'épaule est la première image de l'Idle.
- **Instances Lune :** chaque accès rend un nouvel objet ; comparer par `IsDescendantOf` ou par nom.
- **Pics de vitesse attendus :** un pic de l'avant-bras qui coïncide (± 1 image) avec un pic de l'arme ou de la prise
  (recul, culasse lâchée d'un coup) suit l'arme : `rapport.txt` ne le compte pas.
- **Torsion héritée :** à l'estoc de l'ancien Ka-Bar, le couteau se retourne dans la main en une image ; l'avant-bras fait 400°
  (l'ancien bras R15 : 387°). Un roulis purement transporté (section qui ne roule plus avec la main) l'enlève, mais
  montre les coins de la section carrée (`check` à défaut) : non retenu.
- **Résultat (07/12) :** arme identique à 0,0001 stud / 0,001° près sur les 17 pistes, `check` sans défaut sur chaque
  image, avant-bras 5 à 10 fois moins rapide que l'ancien sur l'AWP (Shoot : 267 contre 2 030 °/s).
- **Captures de fenêtre (`capture_server.py`) et widgets (#712) :** elles prennent tout ce qui est dessiné sur la vue :
  toasts du plugin Rojo (« Did you mean to run rojo serve », « WebSocket error » quand le serveur Rojo tombe en cours de
  rendu), et un dialogue modal de Studio titré « Roblox Studio » était pris à la place de la fenêtre principale (le
  serveur prend désormais la plus grande). `screen_capture` du MCP ne rend que la 3D : propre, mais un appel par image,
  et **il ne montre pas les widgets** (inutile pour vérifier qu'un toast est parti). Avant un rendu : capture de la
  fenêtre pour vérifier la vue ; après : chercher les toasts dans les captures (rectangle blanc en bas à droite de la
  vue) et refaire les images touchées. Un dialogue modal bloque aussi les clics envoyés à la fenêtre.

#### Couteau : poing paume vers le bas (B2z, #712, validée le 12/12, défaut de la M9)

Image à garder en tête : **un poing fermé, paume vers le bas, l'avant-bras derrière le manche jusqu'à la garde, le manche
devant lui**. Avec D, la moitié du manche côté garde restait nue (0,60 stud, ~100 px en 1920 × 1080) et l'avant-bras
passait **devant** la moitié pommeau (jusqu'à 1,06 stud plus près de l'œil) : on lisait un bras posé devant le manche,
tenu par le pommeau.

- **Valeurs (`KNIFE_VARIANTS.B2z`, `TUNING.M9Bayonet.knifeVariant`) :** 50° comme D ; bout à 0,30 du manche (0 = garde) ;
  poussé de 0,425 stud (une demi-section) **derrière le manche vu de l'œil** ; orientation du bras reprise de D.
- **Hauteur (étape 1) :** 0,30 garde la garde et l'anneau lisibles ; sous ~0,25, l'anneau (sous la garde, côté bras) passe
  derrière l'avant-bras puis le traverse (0,15 : anneau dans le bras ; 0,05 : anneau et garde cachés). Rejetés.
- **Profondeur, axe de la caméra et pas rayon caméra → prise :** reculer le long du rayon garde le bout au même pixel et
  ne change presque rien à l'image (B1 0,25, B2 0,425) ou pose le couteau sur le bras (B3 0,60) ; reculer le long de
  l'axe de la caméra glisse le bras sous la garde, derrière le manche (B2z ; B3z 0,60 : bras qui dépasse derrière la lame).
  L'utilisateur a choisi B2z (« comme un poing fermé paume vers le bas ») ; le coin du bras sous l'anneau est accepté.
- **Poussée recalculée image par image** (axe de la caméra privé de sa composante le long du manche), atténuée quand le
  manche est vu par le bout (0,35 → 0,8), lissée (σ 0,03 s), valeur brute aux bouts de piste. Rejetées : poussée portée
  par la main (l'anneau et la garde entrent dans le bras quand le couteau tourne dans la main, Equip ; le bras passe
  devant la lame au Stab) ; poussée fixe dans l'espace caméra (elle glisse le long du manche quand il tourne : bras en
  travers du couteau au Shoot et au Stab).
- **Orientation du bras reprise de D, image par image :** l'avant-bras et le bras gardent les directions et le roulis de
  D, seul le point de prise change ; vitesses, épaule et torsion identiques à D par construction. Le script rejoue D dans
  `<sortie>/_orientation_D`. Cause : la direction « 50° côté épaule » bascule de l'autre côté du manche quand l'IK
  s'aligne sur lui ; D étale cette bascule sur 3 images au Shoot (19 à 21), la nouvelle prise la faisait en une
  (avant-bras 4 946 °/s, épaule 8 566 °/s). Lisser la poussée n'y changeait rien.
- **Retour partiel vers la prise de D dans les attaques :** là où le coude entrerait dans le champ, ou bien où la lame ou
  l'anneau entrerait dans l'avant-bras plus qu'avec D, la prise revient vers celle de D (plus petit retour sans défaut,
  pas de 0,05, lissé comme les alphas, 0 à la première et à la dernière image). Mesuré : Shoot jusqu'à 70 % (images 7
  à 11 au-dessus de 50 %), Shoot2 90 % (5 à 28), Stab 50 %, Equip/Inspect/Idle 0 %. Rejetée : « garde dégagée » au Stab
  (prise de D pendant l'estoc) ; c'est la hauteur 0,30, pas la poussée, qui cache la garde.
- **Contrôle sans rendu :** `uv run tools/anim/thin_arms_knife_check.py <sortie> <sortie de référence> <rapport.txt>` :
  image par image, part de la lame, de la garde et de l'anneau cachée, anneau dans le bras, lame ou anneau dans
  l'avant-bras entre deux clés (pose interpolée ; le manche, tenu dans le poing, n'est pas compté), pics de vitesse
  absents de la référence. Repères (M9, repère de Handle) : garde
  z = -0,62, bout du manche z = -1,8, pointe z ≈ +1,86, anneau centré en (-0,30 ; 0 ; -0,64), rayon ≈ 0,12.
- **Résultat (12/12) :** arme à 0,0001 stud / 0,001° sur les 6 pistes, `check` sans défaut, vitesses de l'avant-bras
  identiques à D (Shoot 3 209, Shoot2 5 226, Stab 3 557, Equip 425, Inspect 324 °/s), aucun pic nouveau ; en jeu,
  piste figée à 0,0002 stud du calcul.

## Pièges connus

- **FOV :** le jeu tourne à 90° vertical (`CameraConfig.DEFAULT_FOV`) et le joueur voit du 16:9. Juger un cadrage à un
  autre FOV ne sert à rien. Le viewport de Studio est plus large : `side_by_side.py` recadre en 16:9.
- **Vidéo de référence :** elle peut être ralentie. Celle de la M9 l'est d'environ 1,25 fois, valeur estimée à partir du
  Draw. Les autres durées ne suivent pas ce facteur (l'attaque fait 1,9 s dans la vidéo et 0,7 s dans le jeu).
- **Durées CS:GO :** Valve ne les publie pas. Seul un guide tiers donne la cadence des couteaux (0,4 s et 1 s).
- **Mesh tiers :** `AssetService:CreateEditableMeshAsync` refuse les meshes qu'on ne possède pas, et il ne faut pas
  chercher à contourner ce refus. Le rendu se fait dans Studio, où le mesh s'affiche normalement.
- **Blender :** lancer en `-b --factory-startup`. `build_scene` efface tous les objets de la scène.
- **Open Cloud :** les assets doivent appartenir au créateur 434916384, sinon ils ne fonctionnent pas en jeu.
  `rbxtemp://` est refusé en playtest : il faut publier pour tester une piste.
- **Hook `git-safe` :** il bloque `git checkout --` et `git stash drop`. Exporter un seul viewmodel évite d'avoir à
  annuler le bruit d'export des autres armes.
- **Shell :** un long heredoc contenant des apostrophes peut échouer dans l'outil Bash. Écrire le script avec un fichier.
- **Studio et Rojo :** le code d'un worktree n'arrive dans Studio qu'après la connexion du plugin à son port (un clic
  de l'utilisateur, en mode Edit). Vérifier que le code attendu est bien là avant de conclure sur un test.

- **Sortie d'arme : une image de pose de repos avant l'Equip (#694, E2b) :** le viewmodel était rendu visible dans
  `equipTool` en même temps que `Play` de l'Equip. Or Roblox rend l'image avant le pas d'animation qui applique la
  piste. Le joueur voyait donc une image de la pose restée dans les joints : MIASMA entier en R2 avant d'entrer par le
  coin, Karambit à sa pose de repos. À la première sortie d'une session, une piste pas encore chargée reste à t = 0 :
  l'AWP restait 14 images (0,3 s) à sa pose de repos.
  - Correctif : `ViewmodelReveal` (testé), branché en `PostSimulation`. Le viewmodel n'apparaît qu'une fois sa piste de
    sortie chargée et avancée d'un pas, avec un secours à 1 s.
  - `setVisible(true)` (lunette) attend aussi ce moment, `setVisible(false)` l'annule.
  - Mesure par la sonde `preuve/sonde_sortie.luau` (image rendue : visibilité, position, temps et poids des pistes).
    Images fautives avant / après : Karambit 1 → 0, AWP 14 → 0, MIASMA 1 à 2 → 0.
  - Les rejeux (`ViewmodelClone`) suivent encore l'ancien schéma : #738.
  - Une sonde qui compare la pose au temps de la piste ne voit pas ce défaut : il faut relever ce qui est rendu.
- **Fondu des pistes d'action (#42) :** `ViewmodelSystem.playAnimation(name, markerOverrides, fadeTime)` passe `fadeTime` à
  `track:Play()` et à l'arrêt des pistes précédentes. Sans valeur, Roblox applique son fondu par défaut de 0,1 s, qui
  absorbe l'armé d'un coup court (celui des slashs de la M9 dure 0,09 à 0,1 s) et rend le coup mou. Le réglage est **par
  arme**, via `AttackFadeTime` dans `WeaponConfig` (lu par `startMeleeAttack`) : la M9 est à `0` (la piste démarre sur la
  pose de repos, donc rien à fondre). Les autres armes n'ont pas le champ et gardent le défaut de 0,1 s : l'AWP (Shoot,
  Reload, Inspect) est inchangée. Si un coup à 0 paraît saccadé, monter `AttackFadeTime` à 0,03-0,05 s plutôt que
  d'avancer le défaut global.
- **Fondu de fin naturel (#368) :** une piste non bouclée arrivée à sa fin ne disparaît pas tout de suite : elle
  s'efface en ~0,3 s (`IsPlaying` faux, `WeightCurrent` qui descend), et pendant ce fondu Roblox **ignore `Stop(0)` et
  `AdjustWeight(0, 0)`**. Un coup de couteau lancé juste après l'equip se mélangeait donc au reste de l'Equip (même
  priorité Action) : premier saut de la main de 154 px au lieu de 302 px, puis le coup « se dépliait ». Seule parade
  trouvée : relancer la piste sur sa dernière image puis l'arrêter dans le même appel (`Play(0)`, `TimePosition =
  Length`, `Stop(0)`), fait par `TrackStop.stop` dès que le fondu demandé est 0. Mesure : sonde côté client (contexte
  `Client`, `PostSimulation`) qui relève la position écran de `RightHand` et `GetPlayingAnimationTracks()` image par
  image, coup lancé dès la fin de l'equip puis après 3 s : les deux doivent donner les mêmes écarts.
- **Verrou de tir et cadence (#221) :** `ShootAnimTime` (état `FIRING` de `WeaponSystem`, qui refuse tout clic) ne
  dépasse jamais `FireDelay`, seule cadence connue du serveur : sinon le client tire moins vite que la cadence de l'arme.
  Une piste de tir plus longue que la cadence (AWP : Shoot dure 1,63 s, cadence 1,455 s) est coupée par le tir
  suivant, comme les slashs de la M9 : `playAnimation` arrête la piste en cours et relance Shoot avec le fondu par défaut
  (0,1 s). Les 0,17 s coupées sont la fin du réarmement, proche de la pose de repos : rendu de la coupure à juger à
  l'œil en jeu (non vérifié par capture, #221). Le son `Bolt` de la piste part avant la coupure (`DebugPlaytest` AWP :
  `Bolt Sound` atteint). Vérifié en Studio : 4 clics à ~1,5 s, 4 touches serveur, aucun clic ignoré. Invariant testé
  par `tests/specs/WeaponConfig.spec.luau`.
- **Tourner la face d'une lame sans roulis (#694, H1) :** avec un transport parallèle (aucune rotation autour de l'axe
  de la lame), l'orientation finale dépend du chemin suivi par la pointe, pas seulement de la direction d'arrivée. De
  la tenue R2 de MIASMA, pivoter la lame jusqu'à la verticale dans le plan de l'écran laisse la face à 45° du plan de
  visée (le tranchant regarde de biais) ; passer la pointe en arrière au-dessus de la tête (≈ 67°) l'amène sur l'arête.
  Régler ce détour par le calcul (`specs_h1.regler_arriere`), pas à l'œil.
- **Coude dans le cadre et `motion.build_frames_track` :** un bras dont le coude entre dans le cadre est remplacé par
  `search_shoulder`, qui l'envoie hors champ (bras levés au-dessus de la tête : un seul bras visible, en aplat). Pour
  garder les épaules données, mettre `coudes_visibles = True` sur la piste.
- **Viewmodel dans Studio :** vérifier `PrimaryPart` avant un playtest. Il a disparu de l'instance Studio de l'AWP pendant la
  refonte, Rojo connecté à un autre worktree, alors que le `.rbxm` exporté l'avait encore (cause non établie). Le viewmodel
  retombe alors sur `HumanoidRootPart` et se décale de (-0,19 ; 0 ; 0,14) par rapport au rendu. Réparation : `CLAUDE.md`.

## Tenue 3P du personnage (#107)

Ce que voient les autres joueurs : le haut du corps tient l'arme dans tous les états, les jambes suivent les pistes de
déplacement R15. Méthode retenue faute de vidéo de référence : une planche de poses clés numérotées, validée avant le code.

- **Outils :** `tools/anim/poses3p/poses.js` est la source unique (rig aux cotes du StarterCharacter, tenues, états).
  `planche.html` l'affiche (ouvrir dans un navigateur), `node tools/anim/poses3p/export_pose.js` produit les données Luau
  de `WeaponThirdPerson.POSES` et les grips de `WeaponConfig`. Modifier une tenue = modifier `poses.js`, régénérer, coller.
- **Pas d'asset publié :** les tenues sont figées, donc posées par code. Chaque client impose le `Transform` des Motor6D
  tenus en `RunService.PreSimulation`, qui suit la mise à jour des animations : la valeur posée remplace celle de
  l'Animator pour la frame. Les pistes de déplacement restent seules sur les jambes.
- **Remettre au repos en `PreAnimation` :** l'Animator ne réécrit que les articulations pilotées par une piste. Sans
  remise à zéro avant sa passe, une articulation libre (taille, cou) garderait la tenue après l'arme rangée, et le
  fondu partirait du résultat de la frame précédente. Ne pas comparer `Transform` à la dernière valeur écrite.
- **Côté client seulement :** le serveur voit les bras dans la pose des pistes. Sans effet tant que la validation des
  tirs ne contrôle que la pièce touchée, à revoir si elle contrôle un jour des positions.
- **Ne plus toucher au C0 des épaules :** l'ancienne pose (C0 tourné par le serveur) s'additionnait au `Transform` des
  pistes R15. Au saut, les bras levés de la piste partaient en arrière par-dessus la pose. C'était le bug.
- **Bras R15 courts :** 2,7 studs de portée pour 3,2 studs entre les épaules. Buste de face, la main gauche n'atteint
  pas le garde-main de l'AWP : la tenue fusil tourne la taille de 40° (`Waist`).
- **Portée réelle d'un bras :** le pivot de l'épaule est décalé de 0,79 stud de l'axe du bras. Bras tendu, la main est
  à 2,69 studs du pivot, pas à la somme des deux os (2,81). Au-delà, l'IK produit une rotation fausse sans erreur
  visible : `export_pose.js` refuse une main hors de portée ou un coude presque tendu.
- **Échelle de l'AWP 3P :** 0,7 (7,1 studs). À 0,5, la crosse disparaît dans l'épaule et l'arme paraît petite de loin.
  Agrandir l'arme éloigne le garde-main : rapprocher l'arme du corps (`gunRoot.g` de F1) puis régénérer.
- **Couteau :** à l'échelle 0,6, le manche disparaît dans le poing (1,59 stud) et il reste environ 1 stud de lame. La
  prise compte autant que l'échelle : lame dans l'axe de l'avant-bras, la main n'en cache que 0,24 stud.
- **Personnage distant en l'air :** un client ne connaît pas l'état de mouvement des autres. Il le déduit des pistes
  répliquées (`CharacterAnimator.isAirborneAnimationId`), ce qui sert au bras gauche du couteau, libre au sol.
- **Lire un `.rbxm` hors de Studio :** `lune` échoue sur les viewmodels (`Animation.Tags`). Passer par
  `rojo build` d'un projet qui ne contient que ce fichier, vers un `.rbxmx`, puis lire le XML.
- **Rig :** les C0/C1 des Motor6D du StarterCharacter n'ont aucune rotation. Un `Transform` exporté s'applique donc
  directement dans le repère de la pièce parente.

## Limites actuelles

- Le rig n'a pas de doigts : le couteau tourne devant un poing fermé. C'est accepté pour la M9.
- M9 : `Shoot`, `Shoot2` et `Stab` utilisent encore des clés espacées. Elles n'ont pas eu de validation du mouvement et
  peuvent avoir les mêmes saccades que l'ancien Equip. À reprendre avec `track_blade.py`. Le bilan `GRAMMAIRE` y relève
  une sortie à droite (Shoot), une torsion de 320° (Shoot2) et une profondeur ×1,25 (Stab).
- `track_blade.py` suppose une caméra fixe et une lame sur fond dégagé. Ses seuils (texte incrusté, ciel, largeur par la
  tranche) sont réglés sur la vidéo de la M9 et sont à revoir pour une autre vidéo.
- L'Equip de la M9 reste sur sa trajectoire relevée à la main (`EQUIP_TRACK`, `sample_track`). L'ancien Ka-Bar (retiré en #703) était
  entièrement sur des lignes mesurées image par image (`*_ROWS`).
