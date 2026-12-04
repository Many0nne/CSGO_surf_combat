# Préréglage de mouvement « Source » (#643)

Retour de l'utilisateur (02/12/2026) : en surf, impression de perdre trop de vitesse en l'air par rapport à Source ;
le bhop lui paraît proche de CS. Un préréglage « Source », aligné sur ce qui est écrit dans le SDK, s'est joué à côté
du réglage d'alors pour comparer en jeu (jeu publié : Studio trop lent sur son poste).

**Décision (02/12/2026, testé en ligne).** Surf et le reste de Source jugés bons ; bhop de Source jugé trop lent à
prendre de la vitesse (« 3-4 par saut », compteur en studs/s, soit ~30 u/s : le gain réel d'un joueur en CS, mais le
ressenti prime). Choix : **Source avec un air strafe intermédiaire** (`AIR_SPEED_CAP` 4,5 au lieu de 3,6 ; l'ancien
réglage était à 6), devenu le réglage par défaut de `MovementConfig` (« Actuel »). Compteur gardé en studs/s. Restent
basculables (F2) : « Source » pur et « Ancien » (réglage d'avant #643, retour arrière).

Gain d'un saut en bhop parfait (studs/s gagnés, selon la vitesse au décollage, `preset_bench`) :

| Vitesse au saut | Actuel (4,5) | Source (3,6) | Ancien (6) |
|---|---|---|---|
| 30 | +13,3 | +9,1 | +20,5 |
| 40 | +10,8 | +7,2 | +17,0 |
| 60 | +7,7 | +5,0 | +12,5 |
| 80 | +5,9 | +3,8 | +9,7 |

## Utiliser

- Code : `src/shared/MovementPresets.luau`. `apply(nom)` réécrit en place les clés du préréglage dans
  `MovementConfig` ; tout module qui lit `Config.X` au moment du calcul suit, sans redémarrer. Ne jamais copier une
  valeur de mouvement dans une locale au chargement (piège : `SlopeSystem` gardait `GRAVITY_VEC`).
- Bascule en jeu, Studio ou créateur du jeu publié seulement (`src/client/debug/MovementPresetSwitch.luau`, autorisation
  posée par le serveur, attribut `MovementPresetSwitchable` du `Player`) : **F2** fait défiler Actuel /
  Source / Ancien, ou attribut joueur `MovementPreset` (`"Actuel"`, `"Source"`, `"Ancien"`) posé par le MCP **en contexte Client** (comme
  F2 ; posé côté serveur, une valeur déjà posée ne se répliquerait plus après un F2) :
  `game.Players.LocalPlayer:SetAttribute("MovementPreset", "Source")`. Bandeau ambre en haut à gauche tant qu'un
  autre préréglage qu'Actuel joue. Seul le client local bascule : serveur et bots restent sur Actuel. Pour les autres joueurs du jeu
  publié, F2 ne fait rien. F2 est
  réservée à cette bascule dans Studio (aucune autre action n'y est liée).
- Anti-triche : le serveur ne sait pas quel préréglage joue le client ; ses règles lisent `MovementPresets.GUARD`,
  le plus permissif des préréglages dans Studio, celui par défaut en jeu publié (`docs/anticheat.md`, D1
  « Préréglages de mouvement »).
- Mesures : `lune run tools/movement/preset_bench.luau` (physique pure, 64 et 128 Hz) et
  `Probe.presets("Huit")` de `tools/map/huit_probe.luau` (vrai `CharacterMotor` dans Studio).

## Valeurs (échelle 0,12 stud par unité Source : `RUN_SPEED` 30 = 250 u/s)

Sources légales seulement : Source SDK 2013 (`ValveSoftware/source-sdk-2013`, commit `7191ecc`, chemins
`src/game/shared/…`), Momentum Mod (`momentum-mod/game`, branche `develop`, commit `a299840`, chemins
`mp/src/game/shared/…`), listes publiques de cvars (cvarlist CS:GO, gist `eguven/779902f2…` ; CS2, gist
`dgibbs64/6c321d87…`). Le code CS:GO qui a fuité n'a été ni utilisé ni consulté.

Colonne « Ancien » : réglage d'avant #643 (« Actuel » de l'époque). Actuel depuis la décision = Source, sauf
`AIR_SPEED_CAP` 4,5.

| Clé | Ancien | Source | Origine |
|---|---|---|---|
| `GRAVITY` | -110 | -96 | `sv_gravity` 800 (`movevars_shared.cpp:37`, `DEFAULT_GRAVITY_STRING` hors HL2) ; Momentum `mom_system_gamemode.cpp:48` |
| `MAX_FALL_SPEED` | 130 | 420 | `sv_maxvelocity` 3500 (`movevars_shared.cpp:93`), borne **chaque axe** dans `CheckVelocity` (`gamemovement.cpp:3075`) |
| `AIR_SPEED_CAP` | 6 | 3,6 | `GetAirSpeedCap()` 30 (`gamemovement.h:104`), `sv_air_max_wishspeed` 30 (cvarlist CS:GO) |
| `AIR_ACCEL` | 150 | 150 | `sv_airaccelerate` 150 en surf (Momentum `mom_system_gamemode.cpp:50`) ; 12 en matchmaking (cvarlist) |
| `JUMP_VELOCITY` | 38 | 36,24 | `sv_jump_impulse` 301,993377 = √(2 × 800 × 57) (cvarlist CS2 ; Momentum `GetJumpFactor`, `mom_system_gamemode.cpp:64`) |
| `JUMP_TICK_GRAVITY` | 0 | 0,5 | tick du saut, cf. écart 2 |
| `FRICTION` | 8 | 5,2 | `sv_friction` 5.2 (cvarlist CS2 ; la liste CS:GO tronque à 5) ; Momentum surf : 4 |
| `GROUND_ACCEL` | 12 | 5,5 | `sv_accelerate` 5.5 (cvarlist CS2 ; CS:GO tronque à 5, « old value is 5.6 ») ; Momentum surf : 5 |
| `STOP_SPEED` | 2 | 9,6 | `sv_stopspeed` 80 (cvarlists CS:GO et CS2) ; Momentum surf : 75 |
| `NON_JUMP_VELOCITY` | 19 | 16,8 | `NON_JUMP_VELOCITY` 140 (`gamemovement.cpp:3830`) ; Actuel : ancien `JUMP_VELOCITY × 0,5` |
| `SLOW_RISE_FRICTION` | 1 | 0,25 | `m_surfaceFriction = 0.25` en montée lente (0 < vz ≤ 140 u) sans sol marchable dessous, en l'air comme contre une rampe (`gamemovement.cpp:3834-3876` ; Momentum `mom_gamemovement.cpp:1746`) |

Tableau de l'issue vérifié : toutes les valeurs « de mémoire » étaient justes. Momentum (mode Surf) garde les cvars
CS:S (accélération 5, friction 4, arrêt 75) et un tick de 66,67 Hz (`GetIntervalPerTick` 0,015, `mom_system_gamemode.h:56`) ;
le préréglage prend les valeurs CS:GO, l'utilisateur comparant à CS. Écarts possibles pour un serveur de surf CS:GO
réel : 128 ticks (mesuré seulement, le jeu reste à 64 Hz), `sv_airaccelerate` 150 (pris), endurance coupée.

## Écarts de formule (code du jeu contre `gamemovement.cpp`)

1. **Chute plafonnée hors surf seulement, à 130** (`CharacterMotor`, `moveAirborne`) ; Source borne chaque axe à
   `sv_maxvelocity` partout, rampe comprise. Conséquence : une chute de 150 studs sur une rampe arrive à 130 de
   vertical au lieu de ~170, d'où moins de vitesse gagnée (mesures plus bas). Préréglage Source : plafond 420, qui
   ne joue presque jamais ; la différence « sur la rampe pas de plafond » reste (sans effet à 420).
2. **Tick du saut joué au sol.** Source saute avant la friction et l'accélération au sol (`FullWalkMove` :
   `CheckJumpButton` puis, sol perdu, `AirMove`, `gamemovement.cpp:2096-2108`), et le tick du saut a déjà deux
   demi-pas de gravité en plus du `StartGravity` (`CheckJumpButton`, `FinishGravity` ligne 2496, puis celui de
   `FullWalkMove`, ligne 2120) : 54,65 u de haut à 64 Hz, 55,83 à 128 (pas 57). Le jeu joue ce tick au sol
   (accélération au sol, pas de montée) et décolle au suivant. **Corrigé dans Source** par `JUMP_TICK_GRAVITY` 0,5
   (vitesse de départ ôtée d'un demi-pas, au sol comme au saut de coyote) : même trajectoire, un tick plus tard
   (hauteur 6,56 studs = 54,65 u à 64 Hz, 6,70 = 55,83 u à 128 Hz, test `MovementPresets.spec`). **Reste listé** : ce tick accélère au sol
   (`GROUND_ACCEL` × 30) au lieu de l'air (plafond 3,6), et dure un tick de plus au sol (saut à 30 studs/s :
   0,766 s / 23,0 studs contre 0,750 s / 22,5 dans l'ordre de Source). Le corriger demande de jouer ce tick en l'air
   (machine d'état de `MovementController`) : pas isolable.
3. **Fenêtre de bhop.** `BhopSystem` saute la friction pendant `BHOP_LAND_WINDOW` (0,1 s) après l'atterrissage ;
   Source ne la saute que si le saut part au premier tick au sol. Sans effet avec l'auto-bhop (défaut), qui saute au
   premier tick comme Source ; plus indulgent en bhop manuel. Non changé.
4. **Friction de surface en montée lente** (`m_surfaceFriction` 0,25, `gamemovement.cpp:3876`) : quand la vitesse
   verticale est entre 0 et `NON_JUMP_VELOCITY` (140 u) et qu'aucun sol marchable n'est sous le joueur (rien, ou une
   rampe de surf), Source multiplie l'accélération en l'air du tick suivant par 0,25 (au-dessus de 140 u, la sonde de
   sol n'est pas lancée et la friction reste 1). Absent du jeu (1 partout). **Corrigé dans Source**
   (`SLOW_RISE_FRICTION`, `PhysicsStepAir.surfaceFriction`, `CharacterMotor.airPhysics`). Approximations : Source lit
   la vitesse avant le dernier demi-pas de gravité, le jeu en début de tick ; Source exige qu'aucun sol marchable ne
   soit sous le joueur, le jeu l'applique à tout tick en l'air (un tick en l'air au-dessus d'un sol marchable n'arrive
   qu'au départ d'un saut, pendant `JUMP_LOCKOUT`, à plus de 21 studs/s : hors de la plage). Effet nul à `sv_airaccelerate` 150 :
   même × 0,25, le gain d'un tick (150 × 250 / 64 × 0,25 ≈ 146 u) dépasse le plafond de 30 u, qui seul compte ; il ne
   joue qu'à faible accélération (12 en matchmaking).
5. **Plafond horizontal sur la norme** (`PhysicsUtils.clampHorizontal`, 420) ; Source borne chaque axe (une
   diagonale peut atteindre 3500 × √2 u/s). Sans effet sous 420 studs/s ; non changé (limite de l'anti-triche).
6. **Sol refusé en montée rapide** : le jeu prenait `JUMP_VELOCITY × 0,5` (19) ; Source `NON_JUMP_VELOCITY` 140 u
   (16,8). Devenu une clé (`NON_JUMP_VELOCITY`), 19 dans Ancien, 16,8 dans Source et Actuel.
7. **Collisions en l'air** (`WallSlide`) : plusieurs passes, sonde de maintien au contact et passage des jointures
   (#637) contre `TryPlayerMove` (4 rebonds, 5 plans, `gamemovement.cpp:2573`). Voulu (normales d'arête de Roblox) ;
   même `ClipVelocity` (overbounce 1, `sv_bounce` 0). Non changé.
8. **Endurance** (`sv_staminajumpcost`, `sv_staminalandcost`) : absente du jeu ; à 0 dans la cvarlist CS:GO publique
   et coupée sur les serveurs de surf. Non changé.

Identiques (relus) : `AirAccelerate` (produit scalaire 3D, gain `accel × wishspeed × dt × surfaceFriction`, plafond
de `wishspd` seul, `gamemovement.cpp:1705`), `Accelerate` et `Friction` au sol (`control = max(speed, stopspeed)`),
ordre `StartGravity` / déplacement / `FinishGravity`, `ClipVelocity` (`gamemovement.cpp:3144`).

## Mesures

Hors jeu (`lune run tools/movement/preset_bench.luau`, 02/12/2026) : physique pure du jeu dans l'ordre de
`CharacterMotor`, vol libre (sol plat, rampe = plan infini).

| Mesure | Ancien | Source | Actuel (décision) |
|---|---|---|---|
| Air strafe 1 s depuis 30 studs/s, 64 Hz (studs/s) | 56,6 | 41,6 | 46,9 |
| Air strafe 1 s depuis 100 studs/s, 64 Hz | 110,9 | 104,1 | 106,3 |
| Air strafe 1 s depuis 250 studs/s, 64 Hz | 254,6 | 251,7 | 252,6 |
| Air strafe 1 s depuis 30 studs/s, 128 Hz (hors jeu) | 74,2 | 50,6 | 59,1 |
| Air strafe 1 s depuis 100 studs/s, 128 Hz (hors jeu) | 120,9 | 108,0 | 112,2 |
| Air strafe 1 s depuis 250 studs/s, 128 Hz (hors jeu) | 259,1 | 253,3 | 255,1 |
| Saut sur place, 64 Hz : hauteur (studs) | 6,56 | 6,56 (CS:GO : 6,56 = 54,65 u) | 6,56 |
| Saut sur place, 128 Hz (hors jeu) | 6,56 | 6,70 (CS:GO : 6,70 = 55,83 u) | 6,70 |
| Saut à 30 studs/s : durée / distance | 0,719 s / 21,6 | 0,766 s / 23,0 (CS:GO : 0,750 / 22,5) | 0,766 s / 23,0 |
| 10 bhops parfaits depuis 30 studs/s : vitesse / distance | 132 / 660 | 85 / 473 | 103 / 562 |
| Chute de 20 studs sur rampe 57° à 100 studs/s : contact / après 1 s | 115 / 178 | 113 / 166 | 113 / 166 |
| Chute de 60 studs | 139 / 212 | 135 / 197 | 135 / 197 |
| Chute de 150 studs | 149 / 225 | 175 / 244 | 175 / 244 |

Lecture : l'air strafe gagne v² au rythme de `tick × cap²` (gain d'un tick perpendiculaire : v² + cap²). Avec un
plafond de 3,6 au lieu de 6, Source en gagne 2,8 fois moins (et encore 1,4 fois moins à 128 Hz qu'Ancien à 64 Hz) :
le bhop et l'air strafe d'Ancien sont nettement plus généreux ; 4,5 (décision) est entre les deux (1,6 fois Source). La gravité plus faible et la chute à 420 de Source donnent en
revanche plus de vitesse dès qu'on tombe de haut sur une rampe (+26 studs/s au contact pour 150 studs de chute) :
c'est la piste la plus probable de la « perte de vitesse en l'air » ressentie en surf. Hauteur de saut : Ancien
(38²/220) tombait déjà sur celle de CS:GO à 64 ticks.

En jeu (Studio, 02/12/2026, avant la décision, vrai `CharacterMotor` sur une copie de la map, sonde `huit_probe.luau`) :

| Mesure | Ancien | Source |
|---|---|---|
| Chute de 20 studs sur rampe 57° à 100 studs/s : contact / après 1 s (`Probe.rampDrop`) | 115 / 179 | 113 / 166 |
| Chute de 60 studs | 140 / 214 | 135 / 197 |
| Chute de 150 studs | 149 / 225 | 175 / 244 |
| Huit, surf auto depuis t 1,36 à 150 studs/s, face +1 / −1 (`Probe.energy`) : vitesse quand le pilote quitte la rampe | 185 / 177 | 178 / 175 |
| Idem à 250 studs/s | 273 / 255 | 268 / 265 |

La sonde en jeu confirme le banc hors jeu à 1 stud/s près. Tour complet (`Probe.loop`) : impossible avec les deux
préréglages, le surfeur automatique reste bloqué au bout ouest (déjà le cas depuis #636, cf. `docs/maps.md`) ; le
demi-tour d'énergie le remplace. Sur le Huit, piloté sans air strafe, les deux préréglages se valent (±7 studs/s) :
l'écart ressenti vient des chutes (gravité, plafond de chute) et de l'air strafe (plafond 3,6 contre 6).

**Conséquences du changement de réglage par défaut** : `MAX_SPEED_SERVER` dérivé de la chute à 420 passe à 604 pour
tous (sinon les joueurs honnêtes seraient corrigés, `docs/anticheat.md`) ; bots sur les mêmes valeurs (`BotRules` :
saut, air strafe) ; les lanceurs du Huit ont été visés avec une gravité de 110 (`tools/map/build_huit.luau`, `G`) et
montent ~15 % plus haut à 96 : à revoir (issue à part, générateur hors de #643) ; boosts des maps tous sous 300 studs/s,
le plafond des vitesses imposées (604) ne change rien.

## Mise à jour du 04/12/2026 (#674, #673)

Retour de l utilisateur : air strafe à remonter vers l ancien réglage, gravité inchangée. `AIR_SPEED_CAP` passe de 4,5 à **5,5** (Ancien : 6, Source : 3,6). Mesuré avec `lune run tools/movement/preset_bench.luau` (64 Hz) : air strafe 1 s depuis 30 studs/s 46,9 -> 53,3 studs/s (Ancien 56,6) ; 10 bhops parfaits depuis 30 studs/s 103 -> 124 studs/s (Ancien 132). Les bots lisent le même plafond (`BotRules`) et gagnent donc un peu plus de vitesse, sous `BHOP_MAX_SPEED` 100.

Même jour, #673 : visée des bots adoucie pour les débutants (`BotConfig`) : `REACTION_TIME` 0,55 -> 0,8 s, `COMBAT_AIM_TIME` 0,3 -> 0,5 s, `COMBAT_TURN_RATE` 720 -> 450 °/s, `AIM_SPREAD` 2 -> 3,5 °, `AIM_SPREAD_SPEED` 0,05 -> 0,08, `AIM_SPREAD_MAX` 6 -> 9 °. Difficulté non mesurée en partie : à ajuster sur retour des joueurs.
