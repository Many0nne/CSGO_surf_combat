-- HUD de round, direction « Ligne de mire » : timer et rang en haut, classement (Tab maintenu), écran de réapparition
-- (scène désaturée, compte à rebours en bas au centre, conseil d'un débutant à la place de « Réapparition », #291) et
-- écran de fin de round (voile central, nom du vainqueur, podium et ligne du joueur, crédits gagnés dans la manche, #394).
-- Refonte #772 étape 5 (docs/ui/refonte/sources/Jeu-*.dc.html) : rang en ordinal « 3e / 8 », classement en bloc de menu
-- (voile, lignes en aplat, ta ligne en os plein), écran d'élimination « Éliminé par » + nom + silhouette de l'arme.
local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")
local UserInputService = game:GetService("UserInputService")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local Locale = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Locale"))
local ParticipantRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ParticipantRules"))
local EconomyRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("EconomyRules"))
local WalletRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("WalletRules"))
local KeyBindings = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("KeyBindings"))
local MapSelection = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MapSelection"))
local PerfMarkers = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PerfMarkers"))
local UIKit = require(script.Parent.UIKit)
local EffectClock = require(script.Parent.Parent.systems.game.EffectClock)
local HitShards = require(script.Parent.HitShards)
local MapVotePanel = require(script.Parent.MapVotePanel)
local MapVoteRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MapVoteRules"))
local HUDRules = require(script.Parent.HUDRules)
local HUDState = require(script.Parent.HUDState)
local KillStreakRules = require(script.Parent.Parent.systems.game.KillStreakRules)
local KillFeed = require(script.Parent.KillFeed)
-- Capitales des titres, accents compris (« ÉLIMINÉ »), comme le text-transform des maquettes
local LobbyScreenRules = require(script.Parent.LobbyScreenRules)

local C = UITheme.Colors
local F = UITheme.Fonts
local Motion = UITheme.Motion

local RoundHUD = {}

-- Fond du timer : fondu de bord (une seule image, #247) au milieu du haut de l'écran
local TOP_SCRIM_SIZE = Vector2.new(440, 110)
local TOP_SCRIM_TRANSPARENCY = 0.3
-- Chrono et rang (sources/Jeu-Hud.dc.html) : bloc de 300 x 60 à y = 10, chrono de 120 px aligné à droite, filet de
-- 2 x 38, rang de 120 px ; 16 px entre eux
local TIMER_TOP = 10
local TIMER_HEIGHT = 60
local TIMER_BLOCK_WIDTH = 300
local TIMER_WIDTH = 120
local TIMER_GAP = 16
local TIMER_DIVIDER = Vector2.new(2, 38)
local TIMER_SHADOW = 2
-- Rang : chiffre Oswald 34, suffixe Oswald 20, « / 8 » Titillium 18 TextSoft (tailles du repère du timer)
local RANK_SIZE = 34
local RANK_SUFFIX_SIZE = 20
local RANK_TOTAL_SIZE = 18
-- Menu en partie ouvert (#220) : le timer passe au-dessus de son voile (2) et de sa page (3), la partie continue
local TIMER_OVER_MENU_ORDER = 4
-- Série de kills (#364) : crâne éclaté et nombre, sans mot ni cercle, centrés sous le timer (KillStreakRules.view).
-- Crâne os, hachuré dès 5 kills ; nombre rouge d'impact dès 10. Pas de sang (règles Roblox sur le gore). À un palier
-- annoncé à la voix, sans changer de taille : les éclats du hitmarker jaillissent autour du crâne, crâne en rouge d'impact et
-- nombre en rouge (en os s'il est déjà rouge) le temps de l'annonce (STREAK_FLASH_HOLD).
-- assets/ui/hud/crane_serie.png et crane_serie_hachures.png (tools/ui/make_skull_icon.py, Decals 80650103001496 et
-- 77308507647947) ; ci-dessous les ids des images de ces Decals
local STREAK_SKULL = "rbxassetid://99336092680581"
local STREAK_SKULL_HATCHED = "rbxassetid://72136449871345"
local STREAK_TOP = 78 -- sous le chrono (sources/Jeu-Vitesse.dc.html)
local STREAK_SKULL_SIZE = 40
local STREAK_HEIGHT = STREAK_SKULL_SIZE + 4
-- Éclats du hitmarker (HitShards) autour du crâne : distance de la pointe au centre, longueur, écart parcouru (px) et
-- tenue (s). Ils partent du bord du crâne : posée dessus, l'ancienne croix cachait les orbites
local STREAK_SHARD_INNER = 21
local STREAK_SHARD_LENGTH = 12
local STREAK_SHARD_SPREAD = 4
local STREAK_SHARD_HOLD = 0.6
local STREAK_TEXT_SIZE = 30
local STREAK_GAP = 10
local STREAK_FLASH_HOLD = 1.2
-- Classement de Tab (#772 étape 5, sources/Jeu-Classement.dc.html) : écran à part, bloc de menu (UIKit.menuBlock, cotes
-- de la maquette, règle des menus pour les textes : UITheme.css), voile Veil à 0,22 ; tableau à x = 328, 912 px,
-- titre à y = 96 (ligne de 64), en-têtes de 32 px, lignes de 52 + 2 px (HUDRules.SCOREBOARD_ROW). Colonne de gauche
-- vide tant que les missions (#731) n'existent pas
local LB_DISPLAY_ORDER = 1 -- au-dessus du HUD (0), sous le chrono qui y passe (RoundTimerOverMenu, 4) et le chat (5)
local LB_VEIL_TRANSPARENCY = 0.22
local LB_X = 328
local LB_WIDTH = 912
local LB_TITLE_Y = 96
local LB_TITLE_HEIGHT = 64
local LB_HEADER_HEIGHT = 32
local LB_ROW = HUDRules.SCOREBOARD_ROW
local LB_STEP = HUDRules.SCOREBOARD_ROW + HUDRules.SCOREBOARD_ROW_GAP
local LB_ROWS_Y = LB_TITLE_Y + LB_TITLE_HEIGHT + LB_HEADER_HEIGHT
-- Colonnes : Rang 64, Joueur (le reste), Kills, Morts, K/M de 100 ; 16 px de marge aux deux bouts
local COL_RANK = 64
local COL_STATS = { 100, 100, 100 } -- Kills, Morts, K/M
local COL_PAD = 16
local ROW_TRANSPARENCY = 0.4 -- autres lignes : Veil à 0,4 ; ta ligne en os plein
-- Fin de round (#772 étape 6, sources/Fin.dc.html) : écran à part, bloc de menu sous un voile Veil plein écran à 0,82 ;
-- titre à x = 328, y = 78 (ligne de 64), même tableau et mêmes colonnes que Tab, en-têtes à y = 142, lignes de 32 + 2
-- px à partir de y = 174, 8 visibles puis défilement ; vote dessous (MapVotePanel, y = 460)
local RESULT_ROW = HUDRules.RESULT_ROW
local RESULT_STEP = HUDRules.RESULT_ROW + HUDRules.SCOREBOARD_ROW_GAP
local RESULT_VEIL_TRANSPARENCY = 0.18
local RESULT_TITLE_Y = 78
local RESULT_TITLE_HEIGHT = 64
local RESULT_TITLE_GAP = 14
local RESULT_TITLE_MAX = 620 -- nom du vainqueur coupé par « … » au-delà (le sous-titre garde sa place)
local RESULT_SUBTITLE_SIZE = UITheme.css(22)
local RESULT_HEADER_Y = 142
local RESULT_ROWS_Y = RESULT_HEADER_Y + LB_HEADER_HEIGHT
-- Colonne de gauche « Ton round » : x = 40, y = 96, 248 px, marge intérieure 16, Veil à 0,6. De haut en bas : titre
-- (ligne de 24), 4 px, place (115 px, mesuré sur Fin.png : chiffre Oswald 84 et ordinal en exposant 36, « sur {n} »
-- 20/600 TextSoft), trois lignes de 34 px (Kills, Morts, K/M), puis 10 px et l'encart « Gagné » de 52 px
local MINE_X = 40
local MINE_Y = 96
local MINE_WIDTH = 248
local MINE_PADDING = 16
local MINE_TITLE_LINE = 24
local MINE_PLACE_HEIGHT = 115
local MINE_STAT_LINE = 34
local MINE_EARNED_GAP = 10
local MINE_EARNED_HEIGHT = 52
local MINE_EARNED_PADDING = 12
-- Place : 84 px CSS = 125 voulu, TextSize plafonné à 100 par Roblox, le reste par une UIScale sur la ligne
local PLACE_SCALE = 84 * UITheme.CssText / 100
local PLACE_SUFFIX_SIZE = UITheme.css(36) / PLACE_SCALE
local PLACE_TOTAL_SIZE = UITheme.css(20) / PLACE_SCALE
local PLACE_TOTAL_GAP = 10
-- Alignements relevés sur capture contre Fin.png (px de maquette) : la place descend de 12 px (le jambage d'Oswald
-- laisse le chiffre au-dessus du bas de sa ligne ; base à y = 242), haut de l'ordinal sous le haut de la ligne, bas de
-- « sur {n} » et du sous-titre remontés sur la ligne de base du chiffre et du titre ; titre 8 px plus bas que sa cote
-- (lettres de 56 px CSS posées sur leur ligne de 64, base à y = 135)
local PLACE_SHIFT = 12
local PLACE_SUFFIX_TOP = 9
local PLACE_TOTAL_DROP = 19
local RESULT_SUBTITLE_DROP = 9
local RESULT_TITLE_NUDGE = 8
-- Icône des dollars de l'encart (maquette : 30 x 22 ; l'icône du jeu est carrée)
local EARNED_ICON_SIZE = 30
local EARNED_ICON_GAP = 8
-- Réapparition (sources/Jeu-Elimine.dc.html, Jeu-Chute.dc.html) : bloc de 800 px en bas au centre sur un fondu de bord
-- de 800 x 330 à 0,9 (une seule image, #247), scène désaturée sans voile plein. De haut en bas : « Éliminé par »
-- (ligne de 26), nom (64), ligne de détail (34), 14 px, décompte (76), puis « Réapparition » ou le conseil (26),
-- dont le bas tombe à 44 px du bord
local RESPAWN_SCRIM_SIZE = Vector2.new(800, 330)
local RESPAWN_SCRIM_TRANSPARENCY = 0.1
local RESPAWN_WIDTH = 800
local RESPAWN_BOTTOM = 44
local RESPAWN_TITLE_Y = 0
local RESPAWN_NAME_Y = 26
local RESPAWN_DETAIL_Y = 90
local RESPAWN_COUNT_Y = 138
local RESPAWN_LABEL_Y = 220
local RESPAWN_HEIGHT = RESPAWN_LABEL_Y + 26
-- Textes de l'écran de mort à la règle des menus (UITheme.css : px CSS de la maquette x 1,49) : écran refait, mesuré
-- dans Studio à 0,65 de la maquette avec les px CSS pris pour des TextSize (étape 5)
local RESPAWN_TITLE_SIZE = UITheme.css(20)
local RESPAWN_NAME_SIZE = UITheme.css(56)
local RESPAWN_BOT_SIZE = UITheme.css(28) -- « BOT » devant un bot : TextSoft, plus petit (décision de l'utilisateur, 17/12)
local RESPAWN_TEXT_SIZE = UITheme.css(18) -- nom de l'arme, « Réapparition », conseil
-- Nom du tueur : largeur au plus (coupé par « … » au-delà), « BOT » abaissé sur sa ligne de base
local RESPAWN_NAME_MAX = 690
local RESPAWN_BOT_DROP = 28
-- Décompte : 72 px CSS = 107 voulu, TextSize plafonné à 100 par Roblox, le reste par l'échelle de son cadre
local RESPAWN_COUNT_SIZE = UITheme.css(72)
local RESPAWN_COUNT_SCALE = 72 * UITheme.CssText / RESPAWN_COUNT_SIZE
local RESPAWN_SILHOUETTE = Vector2.new(96, 30)
local RESPAWN_DETAIL_GAP = 12
-- Icône du tir à la tête (#365) après le nom de l'arme
local RESPAWN_HEADSHOT_SIZE = 22
local RESPAWN_TEXT_SHADOW = 2
-- Nom de la map à l'arrivée dans une manche sur une nouvelle map (#594) : « Map » en os (ligne de 24), nom en os géant
-- (88, ligne de 96) dessous, sur un fondu de bord de 800 x 190 à 0,6 posé à y = 130 (sources/Jeu-Titre.dc.html : la
-- maquette dessine une ellipse, le fondu de bord existant la remplace), MAP_TITLE_HOLD secondes puis fondu
local MAP_TITLE_TOP = 160
local MAP_TITLE_WIDTH = 640
local MAP_TITLE_LABEL = 24
local MAP_TITLE_SIZE = 88
local MAP_TITLE_LINE = 96
local MAP_TITLE_SCRIM_TOP = 130
local MAP_TITLE_SCRIM_SIZE = Vector2.new(800, 190)
local MAP_TITLE_SCRIM_TRANSPARENCY = 0.4
local MAP_TITLE_HOLD = 2.5

local gui: ScreenGui
local hudRoot: Frame
local timerLayer: Frame
local timerOverMenuGui: ScreenGui
local timerOverMenuRoot: Frame
local timerLabel: TextLabel
local timerShadow: TextLabel
local blinkTween: Tween?
local lowTime = false
local rankLabel: TextLabel
local rankShadow: TextLabel
-- Rang affiché (nil : « — »)
local rankShown: { rank: number, total: number }? = nil
local renderRank: () -> ()
-- Derniers scores et dernier conseil reçus : réaffichés quand la langue change (textes composés, pas liés par Locale.bind)
local lastScores: { [number]: any }? = nil
local lastTip: { topic: string, text: string, args: { [string]: any }? }? = nil
local streakRow: Frame
local streakShards: HitShards.Shards
local streakSkull: ImageLabel
local streakSkullShadow: ImageLabel
local streakCount: TextLabel
local streakCountShadow: TextLabel
local streakShown = false -- série d'au moins KillStreakRules.MIN_SHOWN kills (masquée en plus sous le menu en partie)
local streakRest: Color3 = C.Bone -- couleur de repos du nombre (rouge d'impact dès 10 kills ; le crâne reste os)
local streakPulse = 0 -- jeton du dernier flash : un retour au repos ne s'applique qu'à lui
local streakFlashing = false -- flash d'un palier en cours : la couleur de repos attend sa fin
-- Classement de Tab : écran à part (bloc de menu), lignes dans une liste défilante
local leaderboardGui: ScreenGui
local leaderboardContent: Frame
local leaderboardList: ScrollingFrame
-- Lignes du classement en retard sur les derniers scores : reconstruites à son ouverture, pas à chaque ScoreUpdate (#606)
local leaderboardDirty = false
local lastSorted: { HUDRules.Score }? = nil
local rebuildLeaderboard: () -> ()
local timedScores: (scores: { [number]: HUDRules.Score }) -> ()
local respawnRoot: Frame
local respawnScrim: ImageLabel
local respawnPanel: Frame
local respawnCount: TextLabel
local respawnCountShadow: TextLabel
local respawnCountScale: UIScale
local respawnLabel: TextLabel
local respawnLabelShadow: TextLabel
local respawnTitle: TextLabel
local respawnTitleShadow: TextLabel
local respawnKiller: TextLabel
local respawnKillerShadow: TextLabel
local respawnBot: TextLabel
local respawnBotShadow: TextLabel
local respawnDetailRow: Frame
local respawnSilhouette: Frame
local respawnWeapon: TextLabel
local respawnWeaponShadow: TextLabel
local respawnHeadshot: Frame
-- Conseil affiché à la place de « Réapparition » (#291 ; nil : libellé)
local tipShown = false
local deathGrade: ColorCorrectionEffect
-- Écran de fin (#772 étape 6) : écran à part, voile plein écran et bloc de menu
local resultGui: ScreenGui
local resultContent: Frame
local resultTitle: TextLabel
local resultSubtitle: TextLabel
local resultRows: ScrollingFrame
-- Colonne « Ton round » : masquée si le joueur n'est pas dans les scores
local resultMine: Frame
local resultPlace: TextLabel
local resultPlaceSuffix: TextLabel
local resultPlaceTotal: TextLabel
local resultStats: { TextLabel } -- valeurs Kills, Morts, K/M
local resultEarned: Frame -- encart « Gagné », masqué sans gain
local resultEarnedAmount: TextLabel
-- Dernier écran de fin affiché : recomposé quand la langue change (noms, « (toi) », ordinal)
local lastResult: HUDRules.RoundResultView? = nil
-- Vote de la map suivante (#721), ou « Prochaine map : {nom} » sans vote, sous le tableau
local resultVote: MapVotePanel.Panel? = nil
local mapTitle: Frame
local mapTitleName: { TextLabel }
-- Transparences de repos des éléments du nom de map, rendues à chaque apparition (le fondu de sortie les met à 1)
local mapTitleRest: { [Instance]: { [string]: number } } = {}
local mapTitleTask: thread?
local resultShown = false -- écran de fin en cours : Tab maintenu le remplace par le classement, sans superposition
local touchScoreboardHeld = false -- bouton tactile SCORES tenu (#276)
local training = false -- serveur d'entraînement (#345) : ni timer, ni rang, ni classement

local hudStateConn: (() -> ())? -- désabonnement de HUDState
local tabConn: RBXScriptConnection?
-- Bouton du classement à la manette (#276), tenu comme Tab
local PAD_SCOREBOARD = (Enum.KeyCode :: any)[KeyBindings.GAMEPAD_BUTTONS.scoreboard]
local tabEndConn: RBXScriptConnection?
local creditConns: { RBXScriptConnection } = {} -- attribut des gains de la manche (#394)
local respawnTask: thread?

-- ── Timer et rang ──────────────────────────────────────────────────────────────

local shadowedText = UIKit.shadowedText

-- Cette méthode permet de construire l'indicateur de série de kills (#364) sous le timer lorsque le HUD est initialisé :
-- crâne teinté et nombre à ombre, centrés ensemble, masqués tant que la série n'atteint pas le double kill.
local function buildStreak(anchor: Frame)
	streakRow = UIKit.frame({
		Name = "Streak",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(0, STREAK_TOP + STREAK_HEIGHT / 2),
		Size = UDim2.fromOffset(0, STREAK_HEIGHT),
		AutomaticSize = Enum.AutomaticSize.X,
		Visible = false,
		Parent = anchor,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, STREAK_GAP),
		Parent = streakRow,
	})

	local skullBox = UIKit.frame({
		Name = "SkullBox",
		BackgroundTransparency = 1,
		LayoutOrder = 1,
		Size = UDim2.fromOffset(STREAK_HEIGHT, STREAK_HEIGHT),
		Parent = streakRow,
	})
	-- Centre du crâne : les éclats y sont posés en px depuis le centre
	local center = UIKit.frame({
		Name = "Center",
		BackgroundTransparency = 1,
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(0, 0),
		Parent = skullBox,
	})
	-- Crâne doublé d'une ombre noire décalée de 2 px, comme le texte du HUD sur la scène
	for _, layer in { { name = "Shadow", offset = 2, z = 1 }, { name = "", offset = 0, z = 2 } } do
		local shadow = layer.name == "Shadow"
		local skull = UIKit.create("ImageLabel", {
			Name = "Skull" .. layer.name,
			Image = STREAK_SKULL,
			ImageColor3 = if shadow then C.Black else C.Bone,
			ImageTransparency = if shadow then 0.35 else 0,
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(layer.offset, layer.offset),
			Size = UDim2.fromOffset(STREAK_SKULL_SIZE, STREAK_SKULL_SIZE),
			ZIndex = layer.z,
			Parent = center,
		})
		if shadow then
			streakSkullShadow = skull
		else
			streakSkull = skull
		end
	end
	-- Éclats du hitmarker autour du crâne, cachés hors palier
	streakShards = HitShards.build(center, STREAK_SHARD_INNER, STREAK_SHARD_LENGTH, 4)

	local countBox = UIKit.frame({
		Name = "CountBox",
		BackgroundTransparency = 1,
		LayoutOrder = 2,
		Size = UDim2.fromOffset(0, STREAK_HEIGHT),
		AutomaticSize = Enum.AutomaticSize.X,
		Parent = streakRow,
	})
	streakCount, streakCountShadow = shadowedText(countBox, {
		Name = "Count",
		Text = "",
		FontFace = F.Display,
		TextSize = STREAK_TEXT_SIZE,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.fromOffset(0, STREAK_HEIGHT),
		AutomaticSize = Enum.AutomaticSize.X,
	}, 3)
end

-- Cette méthode permet d'afficher ou masquer l'indicateur de série lorsque la série ou le menu en partie change : visible
-- dès le double kill, jamais sous le menu en partie (le titre « MENU » est juste sous le timer) ni HUD masqué par le
-- joueur (HUDRules.hudHidden).
local function applyStreakVisible()
	if streakRow then
		local hud = HUDState.get()
		streakRow.Visible = streakShown and not HUDRules.roundTimerOverMenu(hud) and not HUDRules.hudHidden(hud)
	end
end

-- Cette méthode permet de remettre le crâne (os) et le nombre à leur couleur de repos lorsque la série change hors
-- d'un flash.
local function paintStreakRest()
	streakSkull.ImageColor3 = C.Bone
	streakCount.TextColor3 = streakRest
end

-- Cette méthode permet de marquer un palier annoncé à la voix, sans changer de taille : éclats du hitmarker autour du
-- crâne, crâne en rouge d'impact et nombre en rouge (en os s'il est déjà rouge) ; retour au repos après l'annonce, sauf
-- si un palier plus récent a pris la main.
local function pulseStreak()
	streakPulse += 1
	streakFlashing = true
	local token = streakPulse
	streakSkull.ImageColor3 = C.HitRed
	streakCount.TextColor3 = if streakRest == C.HitRed then C.Bone else C.HitRed
	HitShards.burst(streakShards, C.HitRed, STREAK_SHARD_SPREAD, STREAK_SHARD_HOLD, Motion.Hit)
	EffectClock.delay(STREAK_FLASH_HOLD, function()
		if token ~= streakPulse then
			return
		end
		streakFlashing = false
		UIKit.tween(streakSkull, Motion.Color, { ImageColor3 = C.Bone })
		UIKit.tween(streakCount, Motion.Color, { TextColor3 = streakRest })
	end)
end

-- Cette méthode permet de construire le timer et le rang en haut au centre (chiffres os droits sur un fondu sombre,
-- sans panneau) lorsque le HUD est initialisé ; le tout dans un calque qui passe au-dessus du menu en partie (#220).
local function buildTimer(root: Frame)
	-- ZIndex 0 : sous le classement et le résultat (voiles centraux), quel que soit l'ordre des enfants après un
	-- passage au-dessus du menu
	local layer = UIKit.frame({
		Name = "TimerLayer",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 0,
		Parent = root,
	})
	timerLayer = layer
	-- Échelle du HUD (#250) : ancre sans taille au milieu du bord haut, dont l'UIScale réduit le fondu et le bloc vers ce
	-- point (le calque plein écran, lui, ne change pas : il porte aussi le passage au-dessus du menu)
	local anchor = UIKit.frame({
		Name = "TimerAnchor",
		BackgroundTransparency = 1,
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromOffset(0, 0),
		Parent = layer,
	})
	local anchorScale = UIKit.create("UIScale", { Parent = anchor })
	-- #282 : textes au plancher à l'échelle vue (écran du calque x HUD ; les deux calques du timer ont celle de `root`),
	-- et timer masqué tant que l'échelle sauvegardée n'est pas connue
	local floorTexts = UIKit.floorHudText(anchor, function()
		local screen = root:GetAttribute("Scale")
		return (if type(screen) == "number" then screen else 1) * anchorScale.Scale
	end)
	root:GetAttributeChangedSignal("Scale"):Connect(floorTexts)
	UIKit.hideUntilHudShown(anchor)
	UIKit.onHudScale(anchor, function(factor)
		anchorScale.Scale = factor
		floorTexts()
	end)
	UIKit.cornerScrim(anchor, "Top", TOP_SCRIM_SIZE, TOP_SCRIM_TRANSPARENCY)

	-- Chrono, filet et rang centrés ensemble dans le bloc (#772 étape 5 : plus de « FREE FOR ALL » ni de « RANG »)
	local block = UIKit.frame({
		Name = "TimerBlock",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromOffset(0, TIMER_TOP),
		Size = UDim2.fromOffset(TIMER_BLOCK_WIDTH, TIMER_HEIGHT),
		Parent = anchor,
	})
	local center = TIMER_BLOCK_WIDTH / 2
	timerLabel, timerShadow = shadowedText(block, {
		Name = "Timer",
		Text = "5:00",
		FontFace = F.Display,
		TextSize = 50,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Right,
		Position = UDim2.fromOffset(center - TIMER_DIVIDER.X / 2 - TIMER_GAP - TIMER_WIDTH, 0),
		Size = UDim2.fromOffset(TIMER_WIDTH, TIMER_HEIGHT),
	}, TIMER_SHADOW)
	UIKit.frame({
		Name = "Divider",
		BackgroundColor3 = C.Bone,
		BackgroundTransparency = 0.55,
		Position = UDim2.fromOffset(center - TIMER_DIVIDER.X / 2, (TIMER_HEIGHT - TIMER_DIVIDER.Y) / 2),
		Size = UDim2.fromOffset(TIMER_DIVIDER.X, TIMER_DIVIDER.Y),
		Parent = block,
	})
	rankLabel, rankShadow = shadowedText(block, {
		Name = "Rank",
		Text = "—",
		RichText = true,
		FontFace = F.Display,
		TextSize = RANK_SIZE,
		TextColor3 = C.Bone,
		Position = UDim2.fromOffset(center + TIMER_DIVIDER.X / 2 + TIMER_GAP, 0),
		Size = UDim2.fromOffset(TIMER_WIDTH, TIMER_HEIGHT),
	}, TIMER_SHADOW)
	rankLabel:GetAttributeChangedSignal("HudTextScale"):Connect(function()
		renderRank()
	end)
	buildStreak(anchor)
end

-- Cette méthode permet de passer le timer en alerte (rouge d'impact + clignotement) ou de l'en sortir lorsque le seuil
-- des 30 s est franchi.
local function setLowTime(low: boolean)
	if low == lowTime then
		return
	end
	lowTime = low
	UIKit.tween(timerLabel, Motion.Color, { TextColor3 = low and C.HitRed or C.Bone })
	if blinkTween then
		blinkTween:Cancel()
		blinkTween = nil
	end
	timerLabel.TextTransparency = 0
	if low then
		blinkTween = UIKit.tween(timerLabel, Motion.Blink, { TextTransparency = 0.65 })
	end
end

-- ── Classement ─────────────────────────────────────────────────────────────────

-- Aspect d'une cellule du classement : texte, police, taille (px CSS, convertie par UITheme.css) et couleur
type Cell = { text: string, font: Font, size: number, color: Color3, rich: boolean? }

-- Cette méthode permet de poser les cinq cellules d'une ligne du classement (rang, joueur, kills, morts, K/M ; colonnes
-- de sources/Jeu-Classement.dc.html, 16 px de marge aux bouts) lorsqu'un en-tête ou un joueur est ajouté ; renvoie les
-- cinq textes, dans l'ordre des colonnes.
local function fillColumns(row: GuiObject, cells: { Cell }): { TextLabel }
	local labels: { TextLabel } = {}
	-- Cette méthode permet de poser une cellule à `x` (px depuis la gauche, ou depuis la droite si `fromRight`).
	local function cell(spec: Cell, x: number, width: number, align: Enum.TextXAlignment, fromRight: boolean?)
		local label = UIKit.text({
			Text = spec.text,
			RichText = spec.rich == true,
			FontFace = spec.font,
			TextSize = UITheme.css(spec.size),
			TextColor3 = spec.color,
			TextXAlignment = align,
			TextTruncate = Enum.TextTruncate.AtEnd,
			AnchorPoint = Vector2.new(if fromRight then 1 else 0, 0),
			Position = if fromRight then UDim2.new(1, -x, 0, 0) else UDim2.fromOffset(x, 0),
			Size = if width > 0 then UDim2.new(0, width, 1, 0) else UDim2.new(1, width, 1, 0),
			Parent = row,
		})
		table.insert(labels, label)
	end
	local left = Enum.TextXAlignment.Left
	local right = Enum.TextXAlignment.Right
	cell(cells[1], COL_PAD, COL_RANK - COL_PAD, left)
	local stats = COL_STATS[1] + COL_STATS[2] + COL_STATS[3]
	-- Joueur : toute la place entre le rang et les trois colonnes de chiffres
	cell(cells[2], COL_RANK, -(COL_RANK + stats), left)
	cell(cells[3], COL_STATS[2] + COL_STATS[3], COL_STATS[1], right, true)
	cell(cells[4], COL_STATS[3], COL_STATS[2], right, true)
	cell(cells[5], COL_PAD, COL_STATS[3] - COL_PAD, right, true)
	return labels
end

-- Cette méthode permet de poser les en-têtes de colonnes (« Rang », « Joueur », « Kills », « Morts », « K/M » en
-- TextSoft, mêmes mots que la fiche de statistiques, #308) lorsque le classement ou l'écran de fin est construit.
local function columnHeaders(parent: GuiObject, y: number)
	local columns = UIKit.frame({
		Name = "Columns",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, y),
		Size = UDim2.new(1, 0, 0, LB_HEADER_HEIGHT),
		Parent = parent,
	})
	local texts = { "Rang", "Joueur", "Kills", "Morts", "K/M" }
	local cells: { Cell } = {}
	for _, text in texts do
		table.insert(cells, { text = text, font = F.BodySemi, size = 16, color = C.TextSoft })
	end
	-- Textes suivis par Locale : réécrits quand la langue change
	for index, label in fillColumns(columns, cells) do
		Locale.apply(label, texts[index])
	end
end

-- Cette méthode permet de construire le classement de Tab (écran à part : voile Veil à 0,22, bloc de menu, titre,
-- en-têtes, liste défilante) lorsque le HUD est initialisé ; le chrono passe au-dessus tant qu'il est tenu.
local function buildLeaderboard(parent: Instance)
	leaderboardGui = UIKit.create("ScreenGui", {
		Name = "Leaderboard",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = LB_DISPLAY_ORDER,
		Enabled = false,
		Parent = parent,
	})
	leaderboardContent = UIKit.frame({
		Name = "Content",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Parent = leaderboardGui,
	})
	UIKit.frame({
		Name = "Veil",
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = LB_VEIL_TRANSPARENCY,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 0,
		Parent = leaderboardContent,
	})
	local block = UIKit.menuBlock(leaderboardContent).block
	local title = UIKit.text({
		Name = "Title",
		Text = "CLASSEMENT",
		FontFace = F.Display,
		TextSize = UITheme.TextSize.PageTitle,
		TextColor3 = C.Bone,
		Position = UDim2.fromOffset(LB_X, LB_TITLE_Y),
		Size = UDim2.fromOffset(LB_WIDTH, LB_TITLE_HEIGHT),
		Parent = block,
	})
	Locale.apply(title, "CLASSEMENT")
	local board = UIKit.frame({
		Name = "Board",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(LB_X, LB_TITLE_Y + LB_TITLE_HEIGHT),
		Size = UDim2.fromOffset(LB_WIDTH, LB_HEADER_HEIGHT),
		Parent = block,
	})
	columnHeaders(board, 0)
	-- Au-delà de SCOREBOARD_VISIBLE lignes, la liste défile ; ta ligne est amenée dans la vue à l'ouverture
	leaderboardList = UIKit.create("ScrollingFrame", {
		Name = "Rows",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(LB_X, LB_ROWS_Y),
		Size = UDim2.fromOffset(LB_WIDTH, HUDRules.SCOREBOARD_VISIBLE * LB_STEP - HUDRules.SCOREBOARD_ROW_GAP),
		CanvasSize = UDim2.fromOffset(0, 0),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = C.Bone,
		ScrollingEnabled = false,
		Parent = block,
	})
end

-- Cette méthode permet d'afficher le classement en fondu lorsque Tab est enfoncé (lignes reconstruites si les scores ont
-- changé depuis) et de le signaler à HUDState (viseur, touches, vitesse, armes et fil masqués ; chrono au-dessus).
local function openLeaderboard()
	if leaderboardGui.Enabled then
		return
	end
	-- Écran activé d'abord : la liste a alors sa taille à l'écran (défilement jusqu'à ta ligne)
	leaderboardGui.Enabled = true
	if leaderboardDirty then
		rebuildLeaderboard()
	end
	UIKit.fadeIn(leaderboardContent, Motion.Hover)
	HUDState.setScoreboard(true)
end

-- Cette méthode permet de retirer le classement lorsque Tab est relâché, la manche quittée ou l'entraînement commencé.
local function closeLeaderboard()
	if leaderboardGui then
		leaderboardGui.Enabled = false
	end
	HUDState.setScoreboard(false)
end

-- ── Réapparition ───────────────────────────────────────────────────────────────

-- Cette méthode permet de construire l'écran de mort (fondu sombre en bas au centre, « Éliminé par » en rouge clair, nom
-- du tueur, silhouette et nom de l'arme, compte à rebours, « Réapparition » ou le conseil d'un débutant ; #772 étape 5)
-- lorsque le HUD est initialisé ; la scène reste visible, désaturée.
local function buildRespawnOverlay(root: Frame)
	respawnRoot = UIKit.frame({
		Name = "Respawn",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = root,
	})
	respawnScrim = UIKit.cornerScrim(respawnRoot, "Bottom", RESPAWN_SCRIM_SIZE, 1)
	respawnPanel = UIKit.create("Frame", {
		Name = "Panel",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -RESPAWN_BOTTOM),
		Size = UDim2.fromOffset(RESPAWN_WIDTH, RESPAWN_HEIGHT),
		Parent = respawnRoot,
	})
	local centered = Enum.TextXAlignment.Center
	respawnTitle, respawnTitleShadow = shadowedText(respawnPanel, {
		Name = "Eliminated",
		Text = "Éliminé",
		FontFace = F.BodyBold,
		TextSize = RESPAWN_TITLE_SIZE,
		TextColor3 = C.HitRedSoft,
		TextXAlignment = centered,
		Position = UDim2.fromOffset(0, RESPAWN_TITLE_Y),
		Size = UDim2.new(1, 0, 0, 26),
	}, RESPAWN_TEXT_SHADOW)
	-- Qui m'a tué (#102) : « BOT » plus petit et atténué devant un bot, puis le nom du tueur en capitales, centrés
	-- ensemble ; « CHUTE » sans tueur. Deux textes : la coupure d'un texte riche trop long effaçait tout le nom (« BOT… »)
	local killerRow = UIKit.frame({
		Name = "KillerRow",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, RESPAWN_NAME_Y),
		Size = UDim2.new(1, 0, 0, 64),
		Parent = respawnPanel,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Bottom,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 12),
		Parent = killerRow,
	})
	-- Cette méthode permet de poser un texte de la ligne du tueur (texte et ombre dans un cadre à la largeur du texte,
	-- `maxWidth` au plus, coupé par « … » au-delà) lorsque l'écran de mort est construit.
	local function killerPart(
		name: string,
		order: number,
		props: { [string]: any },
		maxWidth: number
	): (TextLabel, TextLabel)
		local holder = UIKit.frame({
			Name = name,
			BackgroundTransparency = 1,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 64),
			LayoutOrder = order,
			Parent = killerRow,
		})
		props.Name = "Text"
		props.Text = ""
		props.TextColor3 = props.TextColor3 or C.Bone
		props.TextTruncate = Enum.TextTruncate.AtEnd
		props.AutomaticSize = Enum.AutomaticSize.X
		props.Size = UDim2.fromOffset(0, 64)
		props.ZIndex = 2
		local text, shadow = shadowedText(holder, props, RESPAWN_TEXT_SHADOW)
		for _, label in { text, shadow } do
			UIKit.create("UISizeConstraint", { MaxSize = Vector2.new(maxWidth, 64), Parent = label })
		end
		return text, shadow
	end
	respawnBot, respawnBotShadow = killerPart("Bot", 1, {
		FontFace = F.BodySemi,
		TextSize = RESPAWN_BOT_SIZE,
		TextColor3 = C.TextSoft,
	}, RESPAWN_WIDTH)
	-- « BOT » posé sur la ligne de base du nom (plus grand, centré dans la même hauteur)
	for _, label in { respawnBot, respawnBotShadow } do
		UIKit.padding(label, RESPAWN_BOT_DROP, 0, 0, 0)
	end
	respawnKiller, respawnKillerShadow = killerPart("Name", 2, {
		FontFace = F.Display,
		TextSize = RESPAWN_NAME_SIZE,
	}, RESPAWN_NAME_MAX)
	-- Silhouette de l'arme, son nom et l'icône du tir à la tête (#365), centrés ensemble ; vide pour une chute
	respawnDetailRow = UIKit.frame({
		Name = "Detail",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, RESPAWN_DETAIL_Y),
		Size = UDim2.new(1, 0, 0, 34),
		Parent = respawnPanel,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, RESPAWN_DETAIL_GAP),
		Parent = respawnDetailRow,
	})
	respawnSilhouette = UIKit.frame({
		Name = "Silhouette",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(RESPAWN_SILHOUETTE.X, RESPAWN_SILHOUETTE.Y),
		LayoutOrder = 1,
		Visible = false,
		Parent = respawnDetailRow,
	})
	local weaponBox = UIKit.frame({
		Name = "Weapon",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 24),
		LayoutOrder = 2,
		Parent = respawnDetailRow,
	})
	respawnWeapon, respawnWeaponShadow = shadowedText(weaponBox, {
		Name = "Text",
		Text = "",
		FontFace = F.BodyBold,
		TextSize = RESPAWN_TEXT_SIZE,
		TextColor3 = C.Bone,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 24),
		ZIndex = 2,
	}, RESPAWN_TEXT_SHADOW)
	respawnHeadshot = UIKit.headshotIcon(
		respawnDetailRow,
		RESPAWN_HEADSHOT_SIZE,
		RESPAWN_TEXT_SHADOW,
		{ LayoutOrder = 3, Visible = false },
		C.Bone
	)
	-- Chiffre et ombre dans un cadre commun, ancré en son centre : la pulsation et l'échelle du décompte les agrandissent
	-- ensemble sans les décaler
	local count = UIKit.frame({
		Name = "Count",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, RESPAWN_COUNT_Y + 38),
		Size = UDim2.new(1, 0, 0, 76),
		Parent = respawnPanel,
	})
	respawnCountScale = UIKit.create("UIScale", { Scale = RESPAWN_COUNT_SCALE, Parent = count })
	respawnCount, respawnCountShadow = shadowedText(count, {
		Name = "Count",
		Text = "3",
		FontFace = F.Display,
		TextSize = RESPAWN_COUNT_SIZE,
		TextColor3 = C.Bone,
		TextXAlignment = centered,
		Size = UDim2.fromScale(1, 1),
	}, RESPAWN_TEXT_SHADOW)
	-- « Réapparition », ou le conseil d'un débutant (#291) à sa place : thème en gras puis phrase, en os
	respawnLabel, respawnLabelShadow = shadowedText(respawnPanel, {
		Name = "Label",
		Text = "Réapparition",
		RichText = true,
		FontFace = F.Body,
		TextSize = RESPAWN_TEXT_SIZE,
		TextColor3 = C.Bone,
		TextXAlignment = centered,
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Position = UDim2.fromOffset(0, RESPAWN_LABEL_Y),
		Size = UDim2.new(1, 0, 0, 26),
	}, RESPAWN_TEXT_SHADOW)
	-- Conseil sur deux lignes (phrases plus longues que la maquette, gardées : décision du 17/12) : le bloc remonte
	-- d'autant pour que le bas reste à RESPAWN_BOTTOM du bord
	-- Hauteur d'une ligne de ce texte (px de maquette), mesurée une fois
	local lineHeight = math.max(
		26,
		TextService:GetTextSize("Ag", RESPAWN_TEXT_SIZE, Enum.Font.TitilliumWeb, Vector2.new(1000, 1000)).Y
	)
	respawnLabel:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		local scale = root:GetAttribute("Scale")
		local height = respawnLabel.AbsoluteSize.Y / (if type(scale) == "number" and scale > 0 then scale else 1)
		if height <= 0 then
			return
		end
		local position = UDim2.new(0.5, 0, 1, -(RESPAWN_BOTTOM + math.max(0, math.ceil(height - lineHeight - 4))))
		respawnPanel.Position = position
		-- UIKit.reveal repart de cette place
		respawnPanel:SetAttribute("RestPosition", position)
	end)
end

-- Cette méthode permet d'écrire le libellé du bas (« Réapparition », « Réapparition… ») lorsqu'aucun conseil n'est
-- affiché ; un conseil garde la place.
local function setRespawnLabel(fr: string)
	if tipShown then
		return
	end
	Locale.apply(respawnLabel, fr)
	Locale.apply(respawnLabelShadow, fr)
end

-- Cette méthode permet d'afficher le nouveau chiffre du compte à rebours avec une pulsation lorsqu'une seconde passe.
local function popCount(value: number)
	local text = tostring(value)
	respawnCount.Text = text
	respawnCountShadow.Text = text
	respawnCount.TextTransparency = 1
	respawnCountShadow.TextTransparency = 1
	respawnCountScale.Scale = 1.4 * RESPAWN_COUNT_SCALE
	UIKit.tween(respawnCount, Motion.Pop, { TextTransparency = 0 })
	UIKit.tween(respawnCountShadow, Motion.Pop, { TextTransparency = 0.35 })
	UIKit.tween(respawnCountScale, Motion.Pop, { Scale = RESPAWN_COUNT_SCALE })
end

-- ── Fin de round ───────────────────────────────────────────────────────────────

-- Cette méthode permet de poser un texte de l'écran de fin (bloc de menu : taille en px CSS convertie par UITheme.css)
-- lorsqu'il est construit ; `fr` : texte français suivi par Locale (sinon texte posé plus tard).
local function resultText(parent: Instance, props: { [string]: any }, fr: string?): TextLabel
	props.Parent = parent
	local label = UIKit.text(props)
	if fr then
		Locale.apply(label, fr)
	end
	return label
end

-- Cette méthode permet de construire la colonne « Ton round » de l'écran de fin (place et ordinal, « sur {n} », kills,
-- morts, K/M, encart « Gagné ») lorsque l'écran est construit ; remplie par showResult.
local function buildMine(block: Frame)
	resultMine = UIKit.frame({
		Name = "YourRound",
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = 0.4,
		Position = UDim2.fromOffset(MINE_X, MINE_Y),
		Size = UDim2.fromOffset(MINE_WIDTH, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Parent = block,
	})
	UIKit.padding(resultMine, MINE_PADDING, MINE_PADDING, MINE_PADDING, MINE_PADDING)
	UIKit.create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Parent = resultMine })
	local inner = MINE_WIDTH - 2 * MINE_PADDING
	resultText(resultMine, {
		Name = "Title",
		FontFace = F.BodyBold,
		TextSize = UITheme.css(18),
		TextColor3 = C.Bone,
		Size = UDim2.fromOffset(inner, MINE_TITLE_LINE + 4),
		TextYAlignment = Enum.TextYAlignment.Top,
		LayoutOrder = 1,
	}, "Ton round")
	-- Place : chiffre, ordinal en exposant, puis « sur {n} », sur une ligne mise à l'échelle (TextSize plafonné à 100)
	local placeBox = UIKit.frame({
		Name = "PlaceBox",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(inner, MINE_PLACE_HEIGHT),
		LayoutOrder = 2,
		Parent = resultMine,
	})
	local place = UIKit.frame({
		Name = "Place",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, PLACE_SHIFT),
		Size = UDim2.fromOffset(inner / PLACE_SCALE, MINE_PLACE_HEIGHT / PLACE_SCALE),
		Parent = placeBox,
	})
	UIKit.create("UIScale", { Scale = PLACE_SCALE, Parent = place })
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = place,
	})
	local lineHeight = MINE_PLACE_HEIGHT / PLACE_SCALE
	resultPlace = resultText(place, {
		Name = "Digits",
		FontFace = F.Display,
		TextSize = 100,
		TextColor3 = C.Bone,
		TextYAlignment = Enum.TextYAlignment.Bottom,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, lineHeight),
		LayoutOrder = 1,
	})
	resultPlaceSuffix = resultText(place, {
		Name = "Suffix",
		FontFace = F.Display,
		TextSize = PLACE_SUFFIX_SIZE,
		TextColor3 = C.Bone,
		TextYAlignment = Enum.TextYAlignment.Top,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, lineHeight),
		LayoutOrder = 2,
	})
	UIKit.padding(resultPlaceSuffix, PLACE_SUFFIX_TOP / PLACE_SCALE, 0, 0, 0)
	UIKit.frame({
		Name = "Gap",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(PLACE_TOTAL_GAP / PLACE_SCALE, lineHeight),
		LayoutOrder = 3,
		Parent = place,
	})
	resultPlaceTotal = resultText(place, {
		Name = "Total",
		FontFace = F.BodySemi,
		TextSize = PLACE_TOTAL_SIZE,
		TextColor3 = C.TextSoft,
		TextYAlignment = Enum.TextYAlignment.Bottom,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, lineHeight),
		LayoutOrder = 4,
	})
	UIKit.padding(resultPlaceTotal, 0, 0, PLACE_TOTAL_DROP / PLACE_SCALE, 0)
	-- Kills, Morts, K/M : libellé Titillium 18 TextSoft, chiffre Oswald 22 os
	resultStats = {}
	for index, name in { "Kills", "Morts", "K/M" } do
		local line = UIKit.frame({
			Name = "Stat" .. index,
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(inner, MINE_STAT_LINE),
			LayoutOrder = 2 + index,
			Parent = resultMine,
		})
		resultText(line, {
			Name = "Label",
			FontFace = F.Body,
			TextSize = UITheme.css(18),
			TextColor3 = C.TextSoft,
			Size = UDim2.fromScale(0.6, 1),
		}, name)
		resultStats[index] = resultText(line, {
			Name = "Value",
			FontFace = F.Display,
			TextSize = UITheme.css(22),
			TextColor3 = C.Bone,
			TextXAlignment = Enum.TextXAlignment.Right,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.fromScale(0.4, 1),
		})
	end
	-- Encart « Gagné » : gain de la manche (attribut RoundDollars, après RoundResult) ; masqué sans gain
	resultEarned = UIKit.frame({
		Name = "Earned",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(inner, MINE_EARNED_GAP + MINE_EARNED_HEIGHT),
		LayoutOrder = 6,
		Visible = false,
		Parent = resultMine,
	})
	local earnedBox = UIKit.frame({
		Name = "Box",
		BackgroundColor3 = C.Bone,
		BackgroundTransparency = 0.9,
		Position = UDim2.fromOffset(0, MINE_EARNED_GAP),
		Size = UDim2.new(1, 0, 0, MINE_EARNED_HEIGHT),
		Parent = resultEarned,
	})
	resultText(earnedBox, {
		Name = "Label",
		FontFace = F.Body,
		TextSize = UITheme.css(18),
		TextColor3 = C.Bone,
		Position = UDim2.fromOffset(MINE_EARNED_PADDING, 0),
		Size = UDim2.fromScale(0.4, 1),
	}, "Gagné")
	local amountRow = UIKit.frame({
		Name = "Amount",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -MINE_EARNED_PADDING, 0, 0),
		Size = UDim2.fromScale(0.6, 1),
		Parent = earnedBox,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, EARNED_ICON_GAP),
		Parent = amountRow,
	})
	resultEarnedAmount = resultText(amountRow, {
		Name = "Value",
		FontFace = F.Display,
		TextSize = UITheme.css(24),
		TextColor3 = C.Bone,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		LayoutOrder = 1,
	})
	UIKit.dollarIcon(amountRow, EARNED_ICON_SIZE, { LayoutOrder = 2 })
end

-- Cette méthode permet de construire l'écran de fin de round (#772 étape 6, sources/Fin.dc.html : voile plein écran,
-- titre et sous-titre, tableau de tous les joueurs, colonne « Ton round », vote) lorsque le HUD est initialisé ; écran à
-- part, au-dessus du HUD, masqué au repos.
local function buildResult(parent: Instance)
	resultGui = UIKit.create("ScreenGui", {
		Name = "RoundResult",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = LB_DISPLAY_ORDER,
		Enabled = false,
		Parent = parent,
	})
	resultContent = UIKit.frame({
		Name = "Content",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Parent = resultGui,
	})
	UIKit.frame({
		Name = "Veil",
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = RESULT_VEIL_TRANSPARENCY,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 0,
		Parent = resultContent,
	})
	local block = UIKit.menuBlock(resultContent).block
	-- Titre en Display 56 capitales, puis sur la même ligne de base le sous-titre 22/600 en casse de phrase
	local heading = UIKit.frame({
		Name = "Heading",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(LB_X, RESULT_TITLE_Y + RESULT_TITLE_NUDGE),
		Size = UDim2.fromOffset(LB_WIDTH, RESULT_TITLE_HEIGHT),
		Parent = block,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, RESULT_TITLE_GAP),
		Parent = heading,
	})
	resultTitle = resultText(heading, {
		Name = "Title",
		FontFace = F.Display,
		TextSize = UITheme.TextSize.PageTitle,
		TextColor3 = C.Bone,
		TextYAlignment = Enum.TextYAlignment.Bottom,
		TextTruncate = Enum.TextTruncate.AtEnd,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, RESULT_TITLE_HEIGHT),
		LayoutOrder = 1,
	})
	UIKit.create("UISizeConstraint", { MaxSize = Vector2.new(RESULT_TITLE_MAX, math.huge), Parent = resultTitle })
	resultSubtitle = resultText(heading, {
		Name = "Subtitle",
		FontFace = F.BodySemi,
		TextSize = RESULT_SUBTITLE_SIZE,
		TextColor3 = C.Bone,
		TextYAlignment = Enum.TextYAlignment.Bottom,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, RESULT_TITLE_HEIGHT),
		LayoutOrder = 2,
	})
	-- Lignes de base alignées : le bas du sous-titre remonte de l'écart entre les jambages des deux tailles
	UIKit.padding(resultSubtitle, 0, 0, RESULT_SUBTITLE_DROP, 0)
	local board = UIKit.frame({
		Name = "Board",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(LB_X, RESULT_HEADER_Y),
		Size = UDim2.fromOffset(LB_WIDTH, LB_HEADER_HEIGHT),
		Parent = block,
	})
	columnHeaders(board, 0)
	-- Au-delà de RESULT_VISIBLE lignes, la liste défile ; ta ligne est amenée dans la vue
	resultRows = UIKit.create("ScrollingFrame", {
		Name = "Rows",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(LB_X, RESULT_ROWS_Y),
		Size = UDim2.fromOffset(LB_WIDTH, HUDRules.RESULT_VISIBLE * RESULT_STEP - HUDRules.SCOREBOARD_ROW_GAP),
		CanvasSize = UDim2.fromOffset(0, 0),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = C.Bone,
		ScrollingEnabled = false,
		Parent = block,
	}) :: ScrollingFrame
	buildMine(block)
	-- Vote de la map suivante (#721) ou map suivante sans vote (#594), sous le tableau
	resultVote = MapVotePanel.build(block)
end

-- Cette méthode permet de construire le nom de la map affiché à l'arrivée sur une nouvelle map (#594) lorsque le HUD est
-- initialisé : « Map » en os, nom en os géant dessous, sur un fondu de bord, sous le timer (#772 étape 5 : plus de trait
-- ambre) ; masqué au repos.
local function buildMapTitle(root: Frame)
	mapTitle = UIKit.frame({
		Name = "MapTitle",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, MAP_TITLE_TOP),
		Size = UDim2.fromOffset(MAP_TITLE_WIDTH, MAP_TITLE_LABEL + MAP_TITLE_LINE),
		Visible = false,
		Parent = root,
	})
	-- Fondu de bord derrière le titre (à la place de l'ellipse de la maquette), posé depuis y = MAP_TITLE_SCRIM_TOP
	local scrimHolder = UIKit.frame({
		Name = "ScrimHolder",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, MAP_TITLE_SCRIM_TOP - MAP_TITLE_TOP),
		Size = UDim2.fromOffset(MAP_TITLE_SCRIM_SIZE.X, MAP_TITLE_SCRIM_SIZE.Y),
		ZIndex = 0,
		Parent = mapTitle,
	})
	UIKit.cornerScrim(scrimHolder, "Top", MAP_TITLE_SCRIM_SIZE, MAP_TITLE_SCRIM_TRANSPARENCY)
	local over, overShadow = shadowedText(mapTitle, {
		Name = "Over",
		Text = "Map",
		FontFace = F.BodyBold,
		TextSize = UITheme.TextSize.Label,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, MAP_TITLE_LABEL),
		ZIndex = 2,
	}, 2)
	Locale.apply(over, "Map")
	Locale.apply(overShadow, "Map")
	-- Nom à la règle des menus (NameHero, 88 px CSS = 131 voulu) : TextSize plafonné à 100, le reste par une UIScale sur
	-- son cadre, ancré au centre de la ligne
	local nameBox = UIKit.frame({
		Name = "MapNameBox",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, MAP_TITLE_LABEL + MAP_TITLE_LINE / 2),
		Size = UDim2.new(1, 0, 0, MAP_TITLE_LINE),
		ZIndex = 2,
		Parent = mapTitle,
	})
	UIKit.create("UIScale", { Scale = MAP_TITLE_SIZE * UITheme.CssText / UITheme.TextSize.NameHero, Parent = nameBox })
	local nameText, nameShadow = shadowedText(nameBox, {
		Name = "MapName",
		Text = "",
		FontFace = F.Display,
		TextSize = UITheme.TextSize.NameHero,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
	}, 2)
	mapTitleName = { nameText, nameShadow }
	for _, inst in mapTitle:GetDescendants() do
		if inst:IsA("TextLabel") then
			mapTitleRest[inst] = { TextTransparency = inst.TextTransparency }
		elseif inst:IsA("ImageLabel") then
			mapTitleRest[inst] = { ImageTransparency = inst.ImageTransparency }
		end
	end
end

-- Cette méthode permet d'afficher les dollars gagnés dans la manche dans l'encart « Gagné » de la colonne « Ton round »
-- lorsque l'écran de fin s'affiche ou que le serveur publie ces gains (attribut arrivé après RoundResult) ; masqué sans
-- gain (entraînement, gain nul, gains coupés).
local function paintCredits()
	if not resultEarned then
		return
	end
	local amount = EconomyRules.roundBanner(Players.LocalPlayer:GetAttribute(EconomyRules.ROUND_ATTRIBUTE))
	resultEarned.Visible = amount ~= nil
	if amount then
		Locale.apply(resultEarnedAmount, "+" .. WalletRules.format(amount))
	end
end

-- Cette méthode permet de poser le timer au-dessus du menu en partie, ou de le rendre au HUD, lorsque l'état du HUD
-- (HUDState) change ou que le HUD de round s'affiche ou se masque (HUDRules.roundTimerOverMenu). Timer et rang absents
-- sur un serveur d'entraînement, et HUD masqué par le joueur (HUDRules.hudHidden) hors menu en partie.
local function applyTimerLayer()
	if not timerLayer then
		return
	end
	local hud = HUDState.get()
	local overMenu = HUDRules.roundTimerOverMenu(hud)
	local parent = if overMenu then timerOverMenuRoot else hudRoot
	if timerLayer.Parent ~= parent then
		timerLayer.Parent = parent
	end
	-- Écran de fin affiché (#772 étape 6) : chrono et rang masqués ; Tab tenu, ils reviennent au-dessus du classement
	local resultCovering = resultShown and resultGui ~= nil and resultGui.Enabled
	timerLayer.Visible = not training and not resultCovering and (overMenu or not HUDRules.hudHidden(hud))
	timerOverMenuGui.Enabled = overMenu and gui.Enabled
	applyStreakVisible()
end

-- ── API publique ───────────────────────────────────────────────────────────────

function RoundHUD.init()
	gui = UIKit.create("ScreenGui", {
		Name = "RoundHUD",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	deathGrade = UIKit.create("ColorCorrectionEffect", {
		Name = "DeathGrade",
		Saturation = 0,
		Enabled = false,
		Parent = Lighting,
	})
	local root = UIKit.scaledRoot(gui)
	hudRoot = root
	-- Calque du timer quand le menu en partie est ouvert : même mise à l'échelle, au-dessus du voile et de la page
	timerOverMenuGui = UIKit.create("ScreenGui", {
		Name = "RoundTimerOverMenu",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = TIMER_OVER_MENU_ORDER,
		Enabled = false,
		Parent = gui.Parent,
	})
	timerOverMenuRoot = UIKit.scaledRoot(timerOverMenuGui)

	buildRespawnOverlay(root)
	buildTimer(root)
	-- Crânes de la série chargés d'avance : une image chargée à sa première apparition manquait au premier palier (#364)
	task.spawn(function()
		pcall(ContentProvider.PreloadAsync, ContentProvider, { STREAK_SKULL, STREAK_SKULL_HATCHED })
	end)
	buildLeaderboard(gui.Parent :: Instance)
	buildResult(gui.Parent :: Instance)
	buildMapTitle(root)
	-- Gains de la manche publiés par le serveur après RoundResult (#394) : l'écran de fin se met à jour à leur arrivée
	table.insert(
		creditConns,
		Players.LocalPlayer:GetAttributeChangedSignal(EconomyRules.ROUND_ATTRIBUTE):Connect(function()
			if resultShown then
				paintCredits()
			end
		end)
	)
	hudStateConn = HUDState.onChanged(applyTimerLayer)
	applyTimerLayer()

	-- Pendant l'écran de fin, Tab maintenu le remplace par le classement complet, rendu au relâchement (#295)
	-- Manette : croix bas (#276, Select est pris par Roblox)
	-- Pas de filtre sur `processed` (Tab peut être marqué traité par le moteur) : seule la saisie de texte (chat, #541)
	-- est écartée
	tabConn = UserInputService.InputBegan:Connect(function(input, _processed)
		if UserInputService:GetFocusedTextBox() then
			return
		end
		if input.KeyCode == Enum.KeyCode.Tab or input.KeyCode == PAD_SCOREBOARD then
			RoundHUD.setLeaderboardHeld(true)
		end
	end)
	tabEndConn = UserInputService.InputEnded:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Tab or input.KeyCode == PAD_SCOREBOARD then
			RoundHUD.setLeaderboardHeld(false)
		end
	end)
end

-- Cette méthode permet d'afficher le classement tant que Tab, la croix bas ou le bouton tactile SCORES est tenu
-- (`held` vrai) en partie ou en fin de round, à la place de l'écran de fin s'il est affiché (#295), et de le retirer au
-- relâchement.
function RoundHUD.setLeaderboardHeld(held: boolean)
	if not resultGui then
		return
	end
	if held then
		if training or not gui.Enabled then
			return
		end
		if resultShown then
			resultGui.Enabled = false
		end
		openLeaderboard()
	else
		closeLeaderboard()
		if resultShown then
			resultGui.Enabled = true
		end
	end
end

-- Cette méthode permet de tenir ou relâcher le classement depuis le bouton tactile SCORES (#276).
function RoundHUD.setTouchScoreboard(held: boolean)
	touchScoreboardHeld = held
	RoundHUD.setLeaderboardHeld(held)
end

function RoundHUD.show()
	if gui then
		gui.Enabled = true
		applyTimerLayer()
	end
	if respawnRoot then
		respawnRoot.Visible = false
	end
	RoundHUD.hideResult()
end

function RoundHUD.hide()
	resultShown = false
	if resultGui then
		resultGui.Enabled = false
	end
	if gui then
		gui.Enabled = false
		closeLeaderboard()
		applyTimerLayer()
	end
	if deathGrade then
		deathGrade.Enabled = false
	end
end

-- Cette méthode permet de retirer timer, rang et classement (Tab) lorsque le client est sur un serveur d'entraînement
-- (#345) : manche sans fin, sans score ; l'écran de mort reste.
function RoundHUD.setTraining(enabled: boolean)
	training = enabled
	applyTimerLayer()
	if enabled then
		closeLeaderboard()
	end
end

-- Cette méthode permet de montrer la série de kills du joueur local (KillAnnouncer) lorsqu'elle change : crâne et nombre
-- dès le double kill (KillStreakRules.view), hachuré dès 5, nombre rouge dès 10, flash à un
-- palier annoncé, masqué à la mort et hors partie.
function RoundHUD.setStreak(streak: number)
	if not streakRow then
		return
	end
	local view = KillStreakRules.view(streak)
	streakShown = view.visible
	streakCount.Text = view.count
	streakCountShadow.Text = view.count
	local image = if view.hatched then STREAK_SKULL_HATCHED else STREAK_SKULL
	streakSkull.Image = image
	streakSkullShadow.Image = image
	streakRest = if view.red then C.HitRed else C.Bone
	applyStreakVisible()
	if view.visible and view.tier then
		pulseStreak()
	elseif not view.visible then
		-- série perdue : un flash en cours ne doit pas repeindre l'ancienne couleur
		streakPulse += 1
		streakFlashing = false
		paintStreakRest()
	elseif not streakFlashing then
		paintStreakRest()
	end
end

function RoundHUD.updateTimer(seconds: number)
	if not timerLabel then
		return
	end
	local text = HUDRules.formatTimer(seconds)
	timerLabel.Text = text
	timerShadow.Text = text
	setLowTime(HUDRules.isLowTime(seconds))
end

type Score = HUDRules.Score

-- Cette méthode permet de colorer un morceau de texte riche lorsqu'une ligne est composée (préfixe BOT).
local function paint(color: Color3, text: string): string
	return string.format('<font color="#%s">%s</font>', color:ToHex(), text)
end

-- Cette méthode permet de composer le nom d'une ligne du classement lorsqu'il est reconstruit : « (toi) » pour le joueur
-- local, préfixe BOT en `soft` pour un bot (décision 5 de #133) ; le nom est échappé pour le RichText.
local function scoreName(score: Score, isMe: boolean, soft: Color3): string
	local name = HUDRules.escapeRichText(score.name)
	if isMe then
		return name .. " " .. Locale.t("(toi)")
	end
	if score.isBot then
		return paint(soft, ParticipantRules.BOT_PREFIX) .. " " .. name
	end
	return name
end

-- Cette méthode permet de poser une ligne du classement (rang, nom, kills, morts, K/M ; aplat Veil à 0,4, ta ligne en os
-- plein à texte Ground, sources/Jeu-Classement.dc.html) lorsque le classement de Tab ou l'écran de fin est reconstruit ;
-- `y` en px, `height` : 52 sous Tab, 32 en fin de round (HUDRules.SCOREBOARD_ROW, RESULT_ROW).
local function scoreRow(parent: GuiObject, rank: number, score: Score, isMe: boolean, y: number, height: number): Frame
	local row = UIKit.frame({
		Name = "Row" .. rank,
		BackgroundColor3 = if isMe then C.Bone else C.Veil,
		BackgroundTransparency = if isMe then 0 else ROW_TRANSPARENCY,
		Position = UDim2.fromOffset(0, y),
		Size = UDim2.new(1, 0, 0, height),
		Parent = parent,
	})
	local ink = if isMe then C.Ground else C.Bone
	local soft = if isMe then C.Ground else C.TextSoft
	-- Taille du texte selon la hauteur de ligne (#772 étape 6 : 22 / 20 sous Tab, 20 / 18 en fin de round)
	local sizes = HUDRules.scoreRowText(height)
	fillColumns(row, {
		{ text = tostring(rank), font = F.Display, size = sizes.figure, color = ink },
		{ text = scoreName(score, isMe, soft), font = F.BodySemi, size = sizes.text, color = ink, rich = true },
		{ text = tostring(score.kills), font = F.Display, size = sizes.figure, color = ink },
		{ text = tostring(score.deaths), font = F.BodySemi, size = sizes.text, color = soft },
		{ text = HUDRules.formatKD(score.kills, score.deaths), font = F.BodySemi, size = sizes.text, color = soft },
	})
	return row
end

-- Cette méthode permet d'écrire le rang en ordinal (« 3e / 8 » : chiffre Oswald 34, suffixe Oswald 20, total Titillium 18
-- TextSoft) lorsque les scores, la langue ou l'échelle du timer changent : tailles écrites dans le texte riche, au
-- plancher de lisibilité du HUD réduit (#282) comme le TextSize. `colored` faux pour l'ombre (couleur écrasée sinon).
local function rankText(colored: boolean): string
	if not rankShown then
		return "—"
	end
	local scale = rankLabel:GetAttribute("HudTextScale")
	-- Cette méthode permet de relever une taille du texte riche au plancher du HUD réduit.
	local function floored(size: number): number
		return if type(scale) == "number" then HUDRules.flooredTextSize(size, scale) else size
	end
	local digits, suffix = HUDRules.ordinal(rankShown.rank, Locale.get())
	local total: { [string]: string | number } =
		{ family = F.BodySemi.Family, weight = "semibold", size = floored(RANK_TOTAL_SIZE) }
	if colored then
		total.color = "#" .. C.TextSoft:ToHex()
	end
	return digits
		.. UIKit.richFont(suffix, { size = floored(RANK_SUFFIX_SIZE) })
		.. UIKit.richFont(" / " .. rankShown.total, total)
end

-- Cette méthode permet de réécrire le rang et son ombre lorsque les scores ou l'échelle du timer changent.
function renderRank()
	rankLabel.Text = rankText(true)
	rankShadow.Text = rankText(false)
end

-- Cette méthode permet de reconstruire les lignes du classement d'après les derniers scores lorsqu'il s'ouvre (Tab)
-- ou qu'il est déjà affiché quand les scores changent ; fermé, il attend son ouverture (#606). Au-delà de
-- SCOREBOARD_VISIBLE lignes, la liste défile et ta ligne est amenée dans la vue.
function rebuildLeaderboard()
	leaderboardDirty = false
	for _, child in leaderboardList:GetChildren() do
		child:Destroy()
	end
	if not lastSorted then
		return
	end
	local localName = Players.LocalPlayer.Name
	local myIndex: number? = nil
	for i, score in lastSorted do
		local isMe = not score.isBot and score.name == localName
		if isMe then
			myIndex = i
		end
		scoreRow(leaderboardList, i, score, isMe, (i - 1) * LB_STEP, LB_ROW)
	end
	local count = #lastSorted
	leaderboardList.CanvasSize = UDim2.fromOffset(0, math.max(count * LB_STEP - HUDRules.SCOREBOARD_ROW_GAP, 0))
	leaderboardList.ScrollingEnabled = count > HUDRules.SCOREBOARD_VISIBLE
	local first = HUDRules.scoreboardFirstRow(myIndex, count)
	-- CanvasPosition en px écran : la cote de maquette passe par l'échelle du bloc
	local scale = leaderboardList.AbsoluteSize.Y / leaderboardList.Size.Y.Offset
	leaderboardList.CanvasPosition = Vector2.new(0, (first - 1) * LB_STEP * (if scale > 0 then scale else 1))
end

-- Cette méthode permet de suivre les scores lorsque ScoreUpdate arrive : rang du timer tout de suite, lignes du
-- classement seulement s'il est affiché (sinon à son ouverture, #606).
local function applyScores(scores: { [number]: Score })
	if not leaderboardList then
		return
	end
	lastScores = scores
	local sorted = HUDRules.sortScores(scores)
	lastSorted = sorted
	local rank = HUDRules.rankOf(sorted, Players.LocalPlayer.Name)
	rankShown = if rank then { rank = rank, total = #sorted } else nil
	renderRank()

	leaderboardDirty = true
	if leaderboardGui.Enabled then
		rebuildLeaderboard()
	end
end

-- Cette méthode permet de recevoir les scores lorsque ScoreUpdate arrive (repère « kill : scores », #606).
function RoundHUD.updateScores(scores: { [number]: Score })
	timedScores(scores)
end

-- Cette méthode permet d'écrire le titre, le nom et la ligne de détail de l'écran de mort lorsqu'ils changent (titre et
-- nom doublés de leur ombre ; « BOT » devant un bot) : `weapon` nil ou vide = pas de détail (chute).
local function setRespawnLines(title: string, killer: string, isBot: boolean, weapon: string?, headshot: boolean?)
	Locale.apply(respawnTitle, title)
	Locale.apply(respawnTitleShadow, title)
	respawnKiller.Text = killer
	respawnKillerShadow.Text = killer
	local bot = if isBot then ParticipantRules.BOT_PREFIX else ""
	respawnBot.Text = bot
	respawnBotShadow.Text = bot
	local botHolder = respawnBot.Parent :: Frame
	botHolder.Visible = isBot
	for _, child in respawnSilhouette:GetChildren() do
		child:Destroy()
	end
	-- Silhouette de 96 px pour le sniper (maquette), le couteau dans la même proportion que dans le fil des kills
	local feedWidth = HUDRules.feedSilhouetteWidth(weapon)
	local label = if weapon then HUDRules.weaponName(weapon) else ""
	respawnSilhouette.Visible = feedWidth ~= nil
	if feedWidth and weapon then
		local size = Vector2.new(
			math.round(RESPAWN_SILHOUETTE.X * feedWidth / HUDRules.FEED_SILHOUETTE.sniper),
			RESPAWN_SILHOUETTE.Y
		)
		respawnSilhouette.Size = UDim2.fromOffset(size.X, size.Y)
		KillFeed.silhouette(respawnSilhouette, weapon, size)
	end
	respawnWeapon.Text = label
	respawnWeaponShadow.Text = label
	respawnHeadshot.Visible = headshot == true
	respawnDetailRow.Visible = label ~= ""
end

function RoundHUD.showRespawning(delaySeconds: number)
	if not respawnRoot then
		return
	end
	respawnRoot.Visible = true
	respawnScrim.ImageTransparency = 1
	UIKit.tween(respawnScrim, Motion.Enter, { ImageTransparency = RESPAWN_SCRIM_TRANSPARENCY })
	setRespawnLabel("Réapparition")
	setRespawnLines("Éliminé", "", false, nil)
	UIKit.reveal(respawnPanel, 0, 16)
	deathGrade.Enabled = true
	deathGrade.Saturation = 0
	UIKit.tween(deathGrade, Motion.Enter, { Saturation = -1 })

	local endTime = os.clock() + delaySeconds
	local shown = -1
	if respawnTask then
		task.cancel(respawnTask)
	end
	respawnTask = task.spawn(function()
		while respawnRoot.Visible do
			local remaining = HUDRules.secondsLeft(endTime, os.clock())
			if remaining <= 0 then
				setRespawnLabel("Réapparition…")
				break
			end
			if remaining ~= shown then
				shown = remaining
				popCount(remaining)
			end
			task.wait(0.05)
		end
	end)
end

-- Cette méthode permet d'indiquer qui a tué le joueur sur l'écran de mort lorsque PlayerDied arrive (#102) :
-- « Éliminé par », nom du tueur en capitales (« BOT » plus petit et atténué devant un bot, décision de l'utilisateur du
-- 17/12), silhouette et nom de l'arme, icône du tir à la tête ; sans tueur, « Éliminé » et « CHUTE ».
function RoundHUD.setDeathInfo(killer: string?, killerIsBot: boolean?, weapon: string?, headshot: boolean)
	if not respawnTitle then
		return
	end
	if killer then
		local _, showHeadshot = HUDRules.killDetail(killer, weapon, headshot)
		setRespawnLines("Éliminé par", LobbyScreenRules.upper(killer), killerIsBot == true, weapon, showHeadshot)
	else
		local fall = LobbyScreenRules.upper(Locale.t((HUDRules.killDetail(nil, weapon, headshot))))
		setRespawnLines("Éliminé", fall, false, nil)
	end
end

-- Cette méthode permet de traduire un conseil (gabarit français de InfosRules et ses touches) lorsqu'il s'affiche : les
-- touches nommées en français (« Espace ») sont traduites aussi, une lettre reste telle quelle (cf. InfosContext.text).
local function tipText(fr: string, args: { [string]: any }?): string
	local translated: { [string]: any } = {}
	for name, value in args or ({} :: { [string]: any }) do
		translated[name] = if type(value) == "string" then Locale.t(value) else value
	end
	return Locale.t(fr, translated)
end

-- Cette méthode permet d'afficher le conseil de l'écran de mort à la place de « Réapparition », ou de rendre ce libellé,
-- lorsque le joueur meurt ou que son état débutant, ses réglages ou ses touches changent (#291) : thème en gras puis
-- phrase, en os (#772 étape 5, décision de l'utilisateur : mêmes phrases, casse et couleur de la refonte).
function RoundHUD.setTip(tip: { topic: string, text: string, args: { [string]: any }? }?)
	if not respawnLabel then
		return
	end
	lastTip = tip
	if not tip then
		if tipShown then
			tipShown = false
			setRespawnLabel("Réapparition")
		end
		return
	end
	local topic = HUDRules.escapeRichText(Locale.t("{topic} :", { topic = Locale.t(tip.topic) }))
	local text = "<b>" .. topic .. "</b> " .. HUDRules.escapeRichText(tipText(tip.text, tip.args))
	-- Réglage sans rapport changé (curseur glissé) : rien à redessiner
	if tipShown and text == respawnLabel.Text then
		return
	end
	tipShown = true
	-- Texte composé, écrit directement : Locale ne réécrit pas un texte changé depuis son dernier passage
	respawnLabel.Text = text
	respawnLabelShadow.Text = text
end

function RoundHUD.hideRespawning()
	if respawnRoot then
		respawnRoot.Visible = false
	end
	if deathGrade then
		UIKit.tween(deathGrade, Motion.Exit, { Saturation = 0 }).Completed:Connect(function()
			if not (respawnRoot and respawnRoot.Visible) then
				deathGrade.Enabled = false
			end
		end)
	end
	if respawnTask then
		task.cancel(respawnTask)
		respawnTask = nil
	end
end

-- Cette méthode permet d'écrire le titre et le sous-titre de l'écran de fin lorsqu'il s'affiche ou que la langue change :
-- « {nom} remporte le round », « Victoire / Tu remportes le round », « Égalité / {a} et {b}, {n} kills », « Aucun
-- vainqueur » sans sous-titre (HUDRules.resultHeading).
local function renderHeading(view: HUDRules.RoundResultView)
	local heading = HUDRules.resultHeading(view)
	local title = if heading.translate then Locale.t(heading.title) else heading.title
	resultTitle.Text = LobbyScreenRules.upper(title)
	local subtitle = if heading.subtitle then Locale.t(heading.subtitle) else ""
	if view.outcome == "tie" and #view.tied > 0 then
		local names = {}
		for _, row in view.tied do
			table.insert(names, HUDRules.resultName(row, Locale.t("(toi)")))
		end
		local kills = view.tied[1].score.kills
		subtitle = Locale.t(
			if kills == 1 then "{names}, {n} kill" else "{names}, {n} kills",
			{ names = HUDRules.joinNames(names, Locale.get()), n = kills }
		)
	end
	resultSubtitle.Text = subtitle
	resultSubtitle.Visible = subtitle ~= ""
end

-- Cette méthode permet de remplir la colonne « Ton round » (place en ordinal, « sur {n} », kills, morts, K/M) lorsque
-- l'écran de fin s'affiche ou que la langue change ; masquée si le joueur n'est pas dans les scores (revenu au menu).
local function renderMine(view: HUDRules.RoundResultView)
	local me = view.me
	resultMine.Visible = me ~= nil
	if not me then
		return
	end
	local digits, suffix = HUDRules.ordinal(me.rank, Locale.get())
	resultPlace.Text = digits
	resultPlaceSuffix.Text = suffix
	Locale.apply(resultPlaceTotal, "sur {n}", { n = #view.rows })
	resultStats[1].Text = tostring(me.score.kills)
	resultStats[2].Text = tostring(me.score.deaths)
	resultStats[3].Text = HUDRules.formatKD(me.score.kills, me.score.deaths)
end

-- Cette méthode permet de poser les lignes du tableau de l'écran de fin (tous les joueurs, lignes de 32 px, ta ligne en
-- os plein) lorsqu'il s'affiche ou que la langue change ; au-delà de RESULT_VISIBLE lignes, la liste défile et ta ligne
-- est amenée dans la vue (écran déjà activé : la liste a sa taille à l'écran).
local function renderRows(view: HUDRules.RoundResultView)
	for _, child in resultRows:GetChildren() do
		child:Destroy()
	end
	for i, row in view.rows do
		scoreRow(resultRows, row.rank, row.score, row.isMe, (i - 1) * RESULT_STEP, RESULT_ROW)
	end
	local count = #view.rows
	resultRows.CanvasSize = UDim2.fromOffset(0, math.max(count * RESULT_STEP - HUDRules.SCOREBOARD_ROW_GAP, 0))
	resultRows.ScrollingEnabled = count > HUDRules.RESULT_VISIBLE
	local first = HUDRules.scoreboardFirstRow(if view.me then view.me.rank else nil, count, HUDRules.RESULT_VISIBLE)
	-- CanvasPosition en px écran : la cote de maquette passe par l'échelle du bloc
	local scale = resultRows.AbsoluteSize.Y / resultRows.Size.Y.Offset
	resultRows.CanvasPosition = Vector2.new(0, (first - 1) * RESULT_STEP * (if scale > 0 then scale else 1))
end

-- Cette méthode permet d'afficher l'écran de fin de manche lorsque RoundResult arrive (#295, refait à l'étape 6 de
-- #772) : titre, tableau de tous les joueurs, colonne « Ton round », gain, puis vote de la map suivante (#721, `vote`,
-- `onPick` envoie le vote du joueur) ou « Prochaine map : {nom} » (#594) ; chrono et rang masqués. Tab encore maintenu
-- garde le classement jusqu'au relâchement.
function RoundHUD.showResult(data: any, vote: MapVoteRules.Opening?, onPick: ((string) -> ())?)
	if not resultGui then
		return
	end
	local view = HUDRules.readRoundResult(data, Players.LocalPlayer.UserId)
	lastResult = view
	local tabHeld = UserInputService:IsKeyDown(Enum.KeyCode.Tab)
		or UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, PAD_SCOREBOARD)
		or touchScoreboardHeld
	if tabHeld then
		openLeaderboard()
	else
		closeLeaderboard()
	end
	resultShown = true
	-- Écran activé avant les lignes : la liste a sa taille à l'écran (défilement jusqu'à ta ligne)
	resultGui.Enabled = not tabHeld
	renderHeading(view)
	renderMine(view)
	renderRows(view)
	paintCredits()
	-- Map du round suivant, sous le tableau : vote (#721), sinon son nom (#594), absent si la map ne change pas
	if resultVote then
		local nextName = if vote then nil else HUDRules.nextMapName(MapSelection.nextName(), MapSelection.currentName())
		if vote and onPick then
			MapVotePanel.open(resultVote, vote, onPick)
		elseif nextName then
			MapVotePanel.showNext(resultVote, nextName)
		else
			MapVotePanel.hide(resultVote)
		end
	end
	applyTimerLayer()
	UIKit.fadeIn(resultContent, Motion.Enter)
end

-- Cette méthode permet d'afficher le nom de la map pendant MAP_TITLE_HOLD secondes puis de l'effacer en fondu lorsque
-- le joueur entre dans une manche sur une map qu'on ne lui a pas encore annoncée (#594, HUDRules.mapTitle).
function RoundHUD.showMapTitle(name: string)
	if not mapTitle then
		return
	end
	if mapTitleTask then
		task.cancel(mapTitleTask)
		mapTitleTask = nil
	end
	for _, label in mapTitleName do
		label.Text = name
	end
	for inst, values in mapTitleRest do
		for prop, value in values do
			(inst :: any)[prop] = value
		end
	end
	mapTitle.Visible = true
	UIKit.reveal(mapTitle, 0, 10)
	mapTitleTask = task.delay(MAP_TITLE_HOLD, function()
		for inst, values in mapTitleRest do
			local goals = {}
			for prop in values do
				goals[prop] = 1
			end
			UIKit.tween(inst, Motion.Exit, goals)
		end
		mapTitleTask = task.delay(Motion.Exit.Time, function()
			mapTitleTask = nil
			mapTitle.Visible = false
		end)
	end)
end

-- Cette méthode permet de mettre à jour le vote de map affiché (#721) lorsque le serveur envoie les compteurs, puis la
-- map gagnante à la fermeture.
function RoundHUD.updateVote(message: MapVoteRules.Message)
	if not resultVote then
		return
	end
	if message.winner then
		MapVotePanel.close(resultVote, message.winner, message.counts)
	else
		MapVotePanel.setCounts(resultVote, message.counts)
	end
end

function RoundHUD.hideResult()
	resultShown = false
	lastResult = nil
	if resultGui then
		resultGui.Enabled = false
	end
	if resultVote then
		MapVotePanel.hide(resultVote)
	end
	applyTimerLayer()
end

-- Repère des scores, posé après toutes les fonctions du module (une instruction entre elles les cache au typage)
timedScores = PerfMarkers.wrap("kill : scores", applyScores)

-- Langue changée : classement, rang (suffixe de l'ordinal) et conseil, composés en RichText, sont recomposés dans la
-- nouvelle langue
Locale.onChanged(function()
	if lastScores then
		RoundHUD.updateScores(lastScores)
	end
	if lastTip and tipShown then
		RoundHUD.setTip(lastTip)
	end
	local result = lastResult
	if result and resultShown then
		renderHeading(result)
		renderMine(result)
		renderRows(result)
	end
end)

function RoundHUD.destroy()
	if tabConn then
		tabConn:Disconnect()
		tabConn = nil
	end
	if tabEndConn then
		tabEndConn:Disconnect()
		tabEndConn = nil
	end
	if hudStateConn then
		hudStateConn()
		hudStateConn = nil
	end
	for _, conn in creditConns do
		conn:Disconnect()
	end
	table.clear(creditConns)
	if deathGrade then
		deathGrade:Destroy()
	end
	timerLayer = nil :: any -- applyTimerLayer n'agit plus sur des Instances détruites
	if timerOverMenuGui then
		timerOverMenuGui:Destroy()
	end
	if gui then
		gui:Destroy()
	end
	if leaderboardGui then
		leaderboardGui:Destroy()
	end
	if resultGui then
		resultGui:Destroy()
	end
end

return RoundHUD
