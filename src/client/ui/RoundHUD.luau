-- HUD de round, charte « Podium » (#792, docs/ui.md) : timer et rang en haut, classement (Tab maintenu), écran de mort
-- (scène grisée, décompte de réapparition, conseil d'un débutant dessous, #291) et écran de fin de round (page opaque :
-- vainqueur, podium et ligne du joueur, dollars gagnés dans la manche #394, vote de la map suivante #721).
local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local Locale = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Locale"))
local ParticipantRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ParticipantRules"))
local EconomyRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("EconomyRules"))
local WalletRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("WalletRules"))
local LevelRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LevelRules"))
local LocalLevel = require(script.Parent.Parent.systems.inventory.LocalLevel)
local KeyBindings = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("KeyBindings"))
local MapSelection = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MapSelection"))
local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))
local PerfMarkers = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PerfMarkers"))
local UIKit = require(script.Parent.UIKit)
local EffectClock = require(script.Parent.Parent.systems.game.EffectClock)
local HitShards = require(script.Parent.HitShards)
local MapVotePanel = require(script.Parent.MapVotePanel)
local MissionsPanel = require(script.Parent.MissionsPanel)
local FragmentPanel = require(script.Parent.FragmentPanel)
local MapVoteRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MapVoteRules"))
local HUDRules = require(script.Parent.HUDRules)
local RoundEndRules = require(script.Parent.RoundEndRules)
local HUDState = require(script.Parent.HUDState)
local PodiumRules = require(script.Parent.PodiumRules)
local KillStreakRules = require(script.Parent.Parent.systems.game.KillStreakRules)

local C = UITheme.Colors
local F = UITheme.Fonts
local Motion = UITheme.Motion
local PC = UITheme.Podium.Colors
local PF = UITheme.Podium.Fonts

local RoundHUD = {}

-- Chrono et rang, charte Podium (maquette G-HUD, px à 1080p dans l'ancre du timer) : pastille d'encre à 78 % inclinée
-- de 66 px à 21 px du haut, filet bas jaune de 4 px (rouge en fin de manche), chrono et rang Oswald 45 séparés d'un
-- filet, total en Oswald 24 gris ; libellé dessous en Roboto 700 16 ; bande rouge « DERNIÈRES 20 SECONDES » à y 144
local TIMER_TOP = 21
local TIMER_HEIGHT = 66
local TIMER_INK = 0.22
local TIMER_PAD = 27
local TIMER_GAP = 21
local TIMER_BORDER = 4
local TIMER_CSS = 45
local RANK_TOTAL_CSS = 24
local TIMER_DIVIDER = Vector2.new(1.5, 36)
local TIMER_LABEL_GAP = 6
local TIMER_LABEL_CSS = 16
local TIMER_LABEL_HEIGHT = 22
local LOW_BAND_TOP = 144
local LOW_BAND_HEIGHT = 42
local LOW_BAND_PAD = 21
local LOW_BAND_CSS = 21
local LOW_BAND_UNDER_STREAK = 12 -- écart sous la série de kills quand elle est affichée
-- Menu en partie ouvert (#220) : le timer passe au-dessus de son voile (2) et de sa page (3), la partie continue
local TIMER_OVER_MENU_ORDER = 4
-- Classement ouvert : au-dessus des autres éléments du HUD (0), sous les menus (2 et plus)
local LEADERBOARD_ORDER = 1
-- Série de kills (#364) : crâne éclaté et nombre, sans mot ni cercle, centrés sous le timer (KillStreakRules.view).
-- Crâne os, hachuré dès 5 kills ; nombre rouge d'impact dès 10. Pas de sang (règles Roblox sur le gore). À un palier
-- annoncé à la voix, sans changer de taille : les éclats du hitmarker jaillissent autour du crâne, crâne en rouge d'impact et
-- nombre en rouge (en os s'il est déjà rouge) le temps de l'annonce (STREAK_FLASH_HOLD).
-- assets/ui/hud/crane_serie.png et crane_serie_hachures.png (tools/ui/make_skull_icon.py, Decals 80650103001496 et
-- 77308507647947) ; ci-dessous les ids des images de ces Decals
local STREAK_SKULL = "rbxassetid://99336092680581"
local STREAK_SKULL_HATCHED = "rbxassetid://72136449871345"
-- Cotes de #364 (repère 720 px) passées au repère 1080p du timer Podium (x 1,5), sous le libellé du chrono
local STREAK_TOP = TIMER_TOP + TIMER_HEIGHT + TIMER_LABEL_GAP + TIMER_LABEL_HEIGHT + 6
local STREAK_SKULL_SIZE = 60
local STREAK_HEIGHT = STREAK_SKULL_SIZE + 6
-- Éclats du hitmarker (HitShards) autour du crâne : distance de la pointe au centre, longueur, écart parcouru (px) et
-- tenue (s). Ils partent du bord du crâne : posée dessus, l'ancienne croix cachait les orbites
local STREAK_SHARD_INNER = 32
local STREAK_SHARD_LENGTH = 18
local STREAK_SHARD_SPREAD = 6
local STREAK_SHARD_HOLD = 0.6
local STREAK_TEXT_SIZE = 45
local STREAK_GAP = 15
local STREAK_FLASH_HOLD = 1.2
-- Classement de Tab, charte Podium (maquette N-Classement, px à 1080p dans la racine Podium) : tableau de 1050 px
-- centré à 165 px du haut ; titre Oswald 66 et ligne d'infos à droite, 18 px, barre jaune des colonnes de 48 px, lignes
-- de 69 px tous les 75 (réduites au-delà de 8, PodiumRules.fitRows), rappel de la touche 21 px sous la dernière
local BOARD_TOP = 165
local BOARD_WIDTH = 1050
local BOARD_VEIL = 0.45 -- encre à 55 %
local BOARD_TITLE_CSS = 66
local BOARD_TITLE_HEIGHT = 66
local BOARD_INFO_CSS = 20
local BOARD_BAR_TOP = BOARD_TITLE_HEIGHT + 18
local BOARD_BAR_HEIGHT = 48
local BOARD_HEAD_CSS = 20
local BOARD_PAD_LEFT = 33
local BOARD_PAD_RIGHT = 27
local BOARD_COL_RANK = 90
local BOARD_COL_STAT = 135
local BOARD_ROW_HEIGHT = 69
local BOARD_ROW_GAP = 6
local BOARD_ROW_MIN = 45
local BOARD_ROWS_SHOWN = 8 -- lignes de la maquette avant réduction
local BOARD_LIST_HEIGHT = BOARD_ROWS_SHOWN * (BOARD_ROW_HEIGHT + BOARD_ROW_GAP)
local BOARD_ROW_INK = 0.1 -- lignes à 90 %
local BOARD_ME_TINT = 0.86 -- ligne du joueur : jaune à 14 %
local BOARD_ME_BORDER = 6
local BOARD_RANK_CSS = 30
local BOARD_RANK_BOX = 45
local BOARD_NAME_CSS = 26
local BOARD_BOT_CSS = 16
local BOARD_YOU_CSS = 18
local BOT_TEXT = Color3.fromRGB(138, 144, 155) -- #8A909B
local BOARD_MISSIONS_GAP = 48 -- entre les missions du jour (#731) et le tableau, à leur droite
local BOARD_HINT_GAP = 15
local BOARD_HINT_HEIGHT = 42
local BOARD_HINT_CSS = 20
local BOARD_HINT_TOP_GAP = 21
-- Écran de mort, charte Podium (maquette O-Elimine) : bloc rouge de 144 px à y 375, ombre d'encre de 15 px, cause sur une
-- pastille d'encre de 51 px 21 px dessous ; « RÉAPPARITION » et chiffre jaune Oswald 72 à y 705, barre de 390 x 12
-- inclinée de 20° 15 px dessous ; vignettage rouge à 35 % sur les bords ; conseil d'un débutant (#291) sous la barre
local DEATH_TITLE_TOP = 375
local DEATH_TITLE_HEIGHT = 144
local DEATH_TITLE_PAD = 72
local DEATH_TITLE_CSS = 120
local DEATH_SHADOW = 15
local DEATH_GAP = 21
local DEATH_CAUSE_HEIGHT = 51
local DEATH_CAUSE_PAD = 27
local DEATH_CAUSE_CSS = 27
local DEATH_HEADSHOT = 30
local DEATH_COUNT_TOP = 705
local DEATH_COUNT_HEIGHT = 72
local DEATH_COUNT_WIDTH = 48
local DEATH_COUNT_GAP = 21
local DEATH_COUNT_CSS = 72
local DEATH_LABEL_CSS = 21
local DEATH_BAR_GAP = 15
local DEATH_BAR = Vector2.new(390, 12)
local DEATH_BAR_ANGLE = 20
local DEATH_BAR_BACK = 0.8 -- blanc à 20 %
local DEATH_TIP_TOP = DEATH_COUNT_TOP + DEATH_COUNT_HEIGHT + DEATH_BAR_GAP + 12 + 30
local DEATH_TIP_HEIGHT = 45
local DEATH_TIP_PAD = 24
local DEATH_TIP_CSS = 20
local DEATH_TIP_INK = 0.22
local DEATH_BRIGHTNESS = -0.12 -- scène grisée et assombrie (grayscale + brightness 0,75 de la maquette)
local VIGNETTE_DEPTH = 0.3 -- part de l'écran couverte par chaque bande du vignettage
local VIGNETTE_EDGE = 0.65 -- rouge à 35 % au bord
-- Fin de round, charte Podium (maquette S-Fin-Round, px à 1080p dans la racine Podium) : page d'encre opaque, grand bloc
-- bleu « ROUND » ; colonne à x 48 : pastille « ROUND TERMINÉ » de 39 px à y 114, « BOT » (Roboto 700 21 gris) à y 168,
-- nom du vainqueur Oswald 156 (rétréci au-delà de 720 px) à y 190, « REMPORTE LE ROUND · N KILLS » (Oswald 600 33) à
-- y 345 ; tableau à y 430 : en-têtes de 42 px (Oswald 600 18 gris), lignes de 66 px tous les 72 (podium puis ligne du
-- joueur), colonnes 72 / reste / 90 / 90 / 90 à 27 px du bord gauche et 21 du bord droit ; dollars de la manche (#394,
-- #736 : absents de la maquette) 21 px sous la dernière ligne. Vote (MapVotePanel) ancré à droite (42 px), y 156.
local RESULT_LEFT = 48
local RESULT_WIDTH = 720
local RESULT_PILL_TOP = 114
local RESULT_PILL_HEIGHT = 39
local RESULT_PILL_PAD = 18
local RESULT_PILL_CSS = 21
local RESULT_KICKER_TOP = 168
local RESULT_KICKER_CSS = 21
local RESULT_KICKER_HEIGHT = 25
local RESULT_NAME_TOP = 190
local RESULT_NAME_CSS = 156
local RESULT_NAME_HEIGHT = 140 -- 156 x 0,9
local RESULT_SUB_TOP = 345
local RESULT_SUB_CSS = 33
local RESULT_SUB_HEIGHT = 49
local RESULT_TABLE_TOP = 430
local RESULT_HEAD_HEIGHT = 42
local RESULT_HEAD_CSS = 18
local RESULT_ROW_HEIGHT = 66
local RESULT_ROW_GAP = 6
local RESULT_ROW_BORDER = 6
local RESULT_RANK_CSS = 28
local RESULT_CELL_CSS = 24
local RESULT_ME_TINT = 0.88 -- ligne du joueur : jaune à 12 %
local RESULT_DOLLARS_GAP = 21
local RESULT_DOLLARS_HEIGHT = 36
local RESULT_DOLLARS_CSS = 26
-- Niveau de compte (#728) sous les dollars : bloc incliné et titre, jauge de la largeur du tableau, note dessous
local RESULT_LEVEL_GAP = 15
local RESULT_LEVEL_HEIGHT = 39
local RESULT_LEVEL_PAD = 15
local RESULT_LEVEL_CSS = 22
local RESULT_LEVEL_TITLE_CSS = 24
local RESULT_LEVEL_GAIN_CSS = 22
local RESULT_GAUGE_TOP = 51 -- 39 + 12
local RESULT_GAUGE_HEIGHT = 12
local RESULT_GAUGE_EMPTY = 0.85 -- fond de la jauge : blanc à 15 %
local RESULT_NOTE_TOP = 75 -- 51 + 12 + 12
local RESULT_NOTE_CSS = 18
local RESULT_NOTE_HEIGHT = 24
local RESULT_LEVEL_TOTAL = RESULT_NOTE_TOP + RESULT_NOTE_HEIGHT
local RESULT_MISSIONS_GAP = 18 -- missions du jour (#731) sous la note du niveau
local RESULT_GAUGE_TIME = 0.8 -- s de remplissage de la jauge (réparti sur les niveaux traversés)
local RESULT_GAUGE_DELAY = 0.4 -- s avant le remplissage, le temps que l'écran apparaisse
local RESULT_VOTE_RIGHT = 42
local RESULT_VOTE_TOP = 156
local RESULT_VOTE_BOTTOM = 24
-- Colonnes du tableau de fin (cotes de la maquette S-Fin-Round)
local RESULT_COLUMNS = { width = RESULT_WIDTH, padLeft = 27, padRight = 21, rank = 72, stat = 90 }
-- Nom de la map à l'arrivée dans une manche sur une nouvelle map (#594), charte Podium (maquette P-Arrivee, px à 1080p) :
-- pastille jaune « MAP » de 39 px à y 177, nom Oswald 144 à ombre d'encre de 9 px, infos du mode dessous (9 px d'écart),
-- MAP_TITLE_HOLD secondes puis fondu
local MAP_TITLE_TOP = 177
local MAP_TITLE_WIDTH = 1600
local MAP_PILL_HEIGHT = 39
local MAP_PILL_PAD = 18
local MAP_PILL_CSS = 21
local MAP_TITLE_GAP = 9
local MAP_TITLE_CSS = 144
local MAP_TITLE_HEIGHT = 137 -- 144 x 0,95
local MAP_TITLE_SHADOW = 9
local MAP_INFO_CSS = 21
local MAP_INFO_HEIGHT = 30
local MAP_TITLE_HOLD = 2.5

local gui: ScreenGui
local hudRoot: Frame
local timerLayer: Frame
local timerOverMenuGui: ScreenGui
local timerOverMenuRoot: Frame
local timerLabel: TextLabel
local timerBorder: Frame -- filet bas de la pastille (jaune, rouge en fin de manche)
local lowBand: Frame -- bande « DERNIÈRES 20 SECONDES »
local blinkTween: Tween?
local lowTime = false
local rankLabel: TextLabel
-- Rang affiché (nil : « — ») et taille du total dans le texte riche (TextSize du repère du timer)
local rankShown: { rank: number, total: number }? = nil
local RANK_TOTAL_SIZE = PodiumRules.textSize(RANK_TOTAL_CSS, "display")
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
local leaderboard: Frame
local leaderboardList: Frame
-- Lignes du classement en retard sur les derniers scores : reconstruites à son ouverture, pas à chaque ScoreUpdate (#606)
local leaderboardDirty = false
local lastSorted: { HUDRules.Score }? = nil
local rebuildLeaderboard: () -> ()
local timedScores: (scores: { [number]: HUDRules.Score }) -> ()
local leaderboardInfo: TextLabel -- « FREE FOR ALL · MAP · n JOUEURS »
local leaderboardHint: Frame
-- Missions du jour (#731) : à gauche du classement, et sous le niveau à la fin du round ; dessinées seulement affichées
local boardMissions: MissionsPanel.List
local resultMissions: MissionsPanel.List
local resultFragments: FragmentPanel.Result -- fragments de caisse (#729), à droite des dollars
local podiumRoot: Frame -- racine Podium (1080p) : classement, écran de mort, nom de la map
local respawnRoot: Frame
local respawnPanel: Frame
local respawnCount: TextLabel
local respawnCountScale: UIScale
local respawnLabel: TextLabel
local respawnCause: Frame
local respawnSub: TextLabel
local respawnHeadshot: Frame
local respawnBarFill: Frame
local respawnTipBox: Frame
local respawnTip: TextLabel
local deathGrade: ColorCorrectionEffect
local resultRoot: Frame
local resultKicker: TextLabel -- « BOT » au-dessus du nom d'un bot vainqueur
local resultName: TextLabel
local resultNameFit = 0 -- jeton de la dernière mesure du nom (une mesure dépassée est ignorée)
local resultLabel: TextLabel
local resultRows: Frame
local resultCredits: Frame
local resultCreditsAmount: TextLabel
-- Niveau de compte (#728) sous les dollars : bloc « NIV. n », titre, « +N XP », jauge animée et note du passage de niveau
local resultLevel: Frame
local resultLevelLabel: TextLabel
local resultLevelTitle: TextLabel
local resultLevelGain: TextLabel
local resultGaugeFill: Frame
local resultLevelNote: TextLabel
local levelPaintToken = 0 -- jeton de la dernière animation de la jauge (une animation dépassée s'arrête)
local levelAnimatedGain: number? = nil -- gain déjà animé sur cet écran de fin (pas rejoué à chaque repeinte)
local levelTween: Tween? = nil -- remplissage en cours de la jauge, annulé avant tout autre
-- Vote de la map suivante (#721), ou la map suivante seule sans vote, sur le grand bloc
local resultVote: MapVotePanel.Panel? = nil
local mapTitle: Frame
local mapTitleName: { TextLabel }
local mapTitleInfo: { TextLabel } -- « FREE FOR ALL · 5 MINUTES » et son ombre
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
-- joueur ou lunette affichée (HUDRules.hudMasked). La bande de fin de manche suit la même règle et passe sous la
-- série quand elle est là.
local function applyStreakVisible()
	if streakRow then
		local hud = HUDState.get()
		local free = not HUDRules.roundTimerOverMenu(hud) and not HUDRules.hudMasked(hud)
		streakRow.Visible = streakShown and free
		if lowBand then
			lowBand.Visible = lowTime and free
			local top = if streakRow.Visible then STREAK_TOP + STREAK_HEIGHT + LOW_BAND_UNDER_STREAK else LOW_BAND_TOP
			lowBand.Position = UDim2.fromOffset(0, top)
		end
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

-- Cette méthode permet de construire le chrono et le rang en haut au centre (pastille Podium inclinée, filet bas, libellé
-- dessous, bande de fin de manche) lorsque le HUD est initialisé ; le tout dans un calque qui passe au-dessus du menu en
-- partie (#220). Cotes en px de maquette 1080p : l'UIScale de l'ancre convertit le repère de `root` (720 px).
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
	-- Échelle du HUD (#250) : ancre sans taille au milieu du bord haut, dont l'UIScale réduit le bloc vers ce point (le
	-- calque plein écran, lui, ne change pas : il porte aussi le passage au-dessus du menu)
	local anchor = UIKit.frame({
		Name = "TimerAnchor",
		BackgroundTransparency = 1,
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromOffset(0, 0),
		Parent = layer,
	})
	local anchorScale = UIKit.create("UIScale", { Parent = anchor })
	local hudFactor = 1
	-- #282 : textes au plancher à l'échelle vue (écran du calque x HUD ; les deux calques du timer ont celle de `root`),
	-- et timer masqué tant que l'échelle sauvegardée n'est pas connue
	local floorTexts = UIKit.floorHudText(anchor, function()
		local screen = root:GetAttribute("Scale")
		return (if type(screen) == "number" then screen else 1) * anchorScale.Scale
	end)
	-- Cette méthode permet de convertir le repère de `root` (720 px de haut) en repère de la maquette 1080p, Échelle du
	-- HUD comprise, lorsque l'écran ou le réglage change.
	local function rescale()
		local screen = root:GetAttribute("Scale")
		local camera = workspace.CurrentCamera
		local view = if camera then camera.ViewportSize else Vector2.new(1920, 1080)
		local podium = PodiumRules.scale(view.X, view.Y)
		anchorScale.Scale = hudFactor * podium / (if type(screen) == "number" and screen > 0 then screen else 1)
		floorTexts()
	end
	root:GetAttributeChangedSignal("Scale"):Connect(rescale)
	UIKit.hideUntilHudShown(anchor)
	UIKit.onHudScale(anchor, function(factor)
		hudFactor = factor
		rescale()
	end)

	local pill = UIKit.slant({
		Name = "TimerPill",
		Color = PC.Ink,
		Transparency = TIMER_INK,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromOffset(0, TIMER_TOP),
		Size = UDim2.fromOffset(240, TIMER_HEIGHT),
		Parent = anchor,
	})
	-- Filet bas : le bas du parallélogramme est décalé à gauche de la moitié de son décalage
	local bottomShift = PodiumRules.skewShift(TIMER_HEIGHT) / 2 - PodiumRules.skewShift(TIMER_BORDER) / 2
	local _, borderFill = UIKit.slant({
		Name = "Border",
		Color = PC.Signal,
		Position = UDim2.new(0, -bottomShift, 1, -TIMER_BORDER),
		Size = UDim2.new(1, 0, 0, TIMER_BORDER),
		ZIndex = 1,
		Parent = pill,
	})
	timerBorder = borderFill
	local content = UIKit.frame({
		Name = "Content",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, TIMER_HEIGHT),
		ZIndex = 2,
		Parent = pill,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, TIMER_GAP),
		Parent = content,
	})
	timerLabel = UIKit.podiumText({
		Name = "Timer",
		Text = "5:00",
		css = TIMER_CSS,
		kind = "display",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, TIMER_HEIGHT),
		LayoutOrder = 1,
		ZIndex = 2,
		Parent = content,
	})
	UIKit.frame({
		Name = "Divider",
		BackgroundColor3 = PC.Text,
		BackgroundTransparency = 0.75,
		Size = UDim2.fromOffset(TIMER_DIVIDER.X, TIMER_DIVIDER.Y),
		LayoutOrder = 2,
		ZIndex = 2,
		Parent = content,
	})
	rankLabel = UIKit.podiumText({
		Name = "Rank",
		Text = "—",
		RichText = true,
		css = TIMER_CSS,
		kind = "display",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, TIMER_HEIGHT),
		LayoutOrder = 3,
		ZIndex = 2,
		Parent = content,
	})
	rankLabel:GetAttributeChangedSignal("HudTextScale"):Connect(function()
		renderRank()
	end)
	-- Largeur de la pastille sur son contenu (rapport écran / maquette de sa hauteur)
	local function fitPill()
		local units = pill.AbsoluteSize.Y / TIMER_HEIGHT
		if units > 0 then
			pill.Size = UDim2.fromOffset(content.AbsoluteSize.X / units + 2 * TIMER_PAD, TIMER_HEIGHT)
		end
	end
	content:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitPill)
	task.defer(fitPill)
	-- Libellé sous la pastille, ombre décalée à la place de l'ombre floue de la maquette
	UIKit.shadowedText(anchor, {
		Name = "Mode",
		Text = "FREE FOR ALL · RANG",
		FontFace = PF.BodyBold,
		TextSize = (PodiumRules.textSize(TIMER_LABEL_CSS, "body")),
		TextColor3 = PC.Text,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromOffset(0, TIMER_TOP + TIMER_HEIGHT + TIMER_LABEL_GAP),
		Size = UDim2.fromOffset(400, TIMER_LABEL_HEIGHT),
	}, 1)
	-- Bande de fin de manche, cachée hors des dernières secondes
	lowBand = UIKit.slant({
		Name = "LowTimeBand",
		Color = PC.Danger,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromOffset(0, LOW_BAND_TOP),
		Size = UDim2.fromOffset(300, LOW_BAND_HEIGHT),
		Visible = false,
		Parent = anchor,
	})
	local bandText = UIKit.podiumText({
		Name = "Label",
		Text = "DERNIÈRES {n} SECONDES",
		TextArgs = { n = HUDRules.LOW_TIME_THRESHOLD },
		css = LOW_BAND_CSS,
		kind = "display",
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, LOW_BAND_HEIGHT),
		ZIndex = 2,
		Parent = lowBand,
	})
	-- Cette méthode permet de caler la bande sur son texte lorsqu'il est mesuré (langue).
	local function fitBand()
		local units = lowBand.AbsoluteSize.Y / LOW_BAND_HEIGHT
		if units > 0 then
			lowBand.Size = UDim2.fromOffset(bandText.AbsoluteSize.X / units + 2 * LOW_BAND_PAD, LOW_BAND_HEIGHT)
		end
	end
	bandText:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitBand)
	task.defer(fitBand)
	buildStreak(anchor)
	rescale()
end

-- Cette méthode permet de passer le chrono en fin de manche (chiffres et filet rouges, clignotement, bande des dernières
-- secondes) ou de l'en sortir lorsque le seuil (HUDRules.LOW_TIME_THRESHOLD) est franchi.
local function setLowTime(low: boolean)
	if low == lowTime then
		return
	end
	lowTime = low
	UIKit.tween(timerLabel, Motion.Color, { TextColor3 = if low then PC.Danger else PC.Text })
	UIKit.tween(timerBorder, Motion.Color, { BackgroundColor3 = if low then PC.Danger else PC.Signal })
	if blinkTween then
		blinkTween:Cancel()
		blinkTween = nil
	end
	timerLabel.TextTransparency = 0
	if low then
		blinkTween = UIKit.tween(timerLabel, Motion.Blink, { TextTransparency = 0.65 })
	end
	applyStreakVisible()
end

-- ── Classement ─────────────────────────────────────────────────────────────────
-- Colonnes d'un tableau Podium (px de maquette) : largeur, marges gauche et droite, colonne du rang, colonnes de stats
type Columns = { width: number, padLeft: number, padRight: number, rank: number, stat: number }
local BOARD_COLUMNS: Columns = {
	width = BOARD_WIDTH,
	padLeft = BOARD_PAD_LEFT,
	padRight = BOARD_PAD_RIGHT,
	rank = BOARD_COL_RANK,
	stat = BOARD_COL_STAT,
}

-- Cette méthode permet de poser les cellules d'une ligne d'un tableau Podium (rang, joueur, KILLS, MORTS, K/M : classement
-- de Tab, maquette N-Classement, ou tableau de fin, S-Fin-Round) dans `row` lorsqu'un en-tête ou une ligne est
-- construit ; `layout` donne les colonnes, `cells` le texte, la police, la taille (px de maquette) et la couleur de
-- chaque cellule.
local function podiumCells(
	row: GuiObject,
	layout: Columns,
	cells: { { text: string, font: Font, css: number, color: Color3, rich: boolean? } }
)
	local name = layout.width - layout.padLeft - layout.padRight - layout.rank - 3 * layout.stat
	local columns = {
		{ x = layout.padLeft, width = layout.rank, align = Enum.TextXAlignment.Left },
		{ x = layout.padLeft + layout.rank, width = name, align = Enum.TextXAlignment.Left },
	}
	for i = 1, 3 do
		table.insert(columns, {
			x = layout.width - layout.padRight - (4 - i) * layout.stat,
			width = layout.stat,
			align = Enum.TextXAlignment.Right,
		})
	end
	for i, cell in cells do
		local column = columns[i]
		UIKit.podiumText({
			Name = "Cell" .. i,
			Text = cell.text,
			RichText = cell.rich == true,
			css = cell.css,
			kind = if cell.font.Family == PF.Display.Family then "display" else "body",
			FontFace = cell.font,
			TextColor3 = cell.color,
			TextXAlignment = column.align,
			TextTruncate = if i == 2 then Enum.TextTruncate.AtEnd else Enum.TextTruncate.None,
			Position = UDim2.fromOffset(column.x, 0),
			Size = UDim2.new(0, column.width, 1, 0),
			ZIndex = 3,
			Parent = row,
		})
	end
end

-- Cette méthode permet de construire le classement de Tab, charte Podium (maquette N-Classement) lorsque le HUD est
-- initialisé : voile d'encre, titre CLASSEMENT et ligne « FREE FOR ALL · MAP · n JOUEURS », barre jaune des colonnes,
-- liste, rappel de la touche dessous.
local function buildLeaderboard(root: Frame)
	leaderboard = UIKit.frame({
		Name = "Leaderboard",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		Parent = root,
	})
	UIKit.frame({
		Name = "Veil",
		BackgroundColor3 = PC.Ink,
		BackgroundTransparency = BOARD_VEIL,
		Size = UDim2.fromScale(1, 1),
		Parent = leaderboard,
	})
	local board = UIKit.frame({
		Name = "Board",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, BOARD_TOP),
		Size = UDim2.fromOffset(BOARD_WIDTH, 900),
		ZIndex = 2,
		Parent = leaderboard,
	})
	UIKit.podiumText({
		Name = "Title",
		Text = "CLASSEMENT",
		css = BOARD_TITLE_CSS,
		kind = "display",
		Size = UDim2.fromOffset(BOARD_WIDTH / 2, BOARD_TITLE_HEIGHT),
		ZIndex = 3,
		Parent = board,
	})
	leaderboardInfo = UIKit.podiumText({
		Name = "Info",
		Text = "",
		css = BOARD_INFO_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = PC.SubText,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextYAlignment = Enum.TextYAlignment.Bottom,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromOffset(BOARD_WIDTH, 0),
		Size = UDim2.fromOffset(BOARD_WIDTH / 2, BOARD_TITLE_HEIGHT - 6),
		ZIndex = 3,
		Parent = board,
	})
	local bar = UIKit.frame({
		Name = "Columns",
		BackgroundColor3 = PC.Signal,
		Position = UDim2.fromOffset(0, BOARD_BAR_TOP),
		Size = UDim2.fromOffset(BOARD_WIDTH, BOARD_BAR_HEIGHT),
		ZIndex = 2,
		Parent = board,
	})
	boardMissions = MissionsPanel.board(leaderboard, BOARD_WIDTH / 2 + BOARD_MISSIONS_GAP, BOARD_TOP + BOARD_BAR_TOP)
	local h = PF.DisplaySemi
	local ink = PC.Ink
	podiumCells(bar, BOARD_COLUMNS, {
		{ text = "#", font = h, css = BOARD_HEAD_CSS, color = ink },
		{ text = "JOUEUR", font = h, css = BOARD_HEAD_CSS, color = ink },
		{ text = "KILLS", font = h, css = BOARD_HEAD_CSS, color = ink },
		{ text = "MORTS", font = h, css = BOARD_HEAD_CSS, color = ink },
		{ text = "K/M", font = h, css = BOARD_HEAD_CSS, color = ink },
	})
	leaderboardList = UIKit.frame({
		Name = "Rows",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, BOARD_BAR_TOP + BOARD_BAR_HEIGHT + BOARD_ROW_GAP),
		Size = UDim2.fromOffset(BOARD_WIDTH, BOARD_LIST_HEIGHT),
		ZIndex = 2,
		Parent = board,
	})
	-- Rappel de la touche sous la dernière ligne (placé par rebuildLeaderboard)
	leaderboardHint = UIKit.frame({
		Name = "Hint",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(BOARD_WIDTH, BOARD_HINT_HEIGHT),
		ZIndex = 2,
		Parent = board,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, BOARD_HINT_GAP),
		Parent = leaderboardHint,
	})
	for order, part in { { text = "MAINTIENS" }, { key = "TAB" }, { text = "POUR GARDER LE CLASSEMENT" } } do
		if part.key then
			local cap = UIKit.podiumText({
				Name = "Key",
				Text = part.key,
				css = BOARD_HINT_CSS,
				kind = "display",
				TextColor3 = PC.Ink,
				TextXAlignment = Enum.TextXAlignment.Center,
				BackgroundTransparency = 0,
				BackgroundColor3 = PC.Keycap,
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, BOARD_HINT_HEIGHT),
				LayoutOrder = order,
				ZIndex = 3,
				Parent = leaderboardHint,
			})
			UIKit.padding(cap, 0, 14, 0, 14)
		else
			UIKit.podiumText({
				Name = "Text" .. order,
				Text = part.text,
				css = BOARD_HINT_CSS,
				FontFace = PF.BodyBold,
				TextColor3 = PC.SubText,
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, BOARD_HINT_HEIGHT),
				LayoutOrder = order,
				ZIndex = 3,
				Parent = leaderboardHint,
			})
		end
	end
end

-- Cette méthode permet d'afficher le classement en fondu et de faire glisser ses lignes une à une lorsque Tab est enfoncé.
local function openLeaderboard()
	if leaderboard.Visible then
		return
	end
	if leaderboardDirty then
		rebuildLeaderboard()
	end
	leaderboard.Visible = true
	boardMissions.setActive(true)
	UIKit.fadeIn(leaderboard, Motion.Hover)
	for _, row in leaderboardList:GetChildren() do
		local order = row:GetAttribute("Order")
		local content = row:FindFirstChild("Content")
		if order and content and content:IsA("GuiObject") then
			content.Position = UDim2.fromOffset(0, -6)
			task.delay(order * Motion.Stagger, function()
				UIKit.tween(content, Motion.Enter, { Position = UDim2.fromOffset(0, 0) })
			end)
		end
	end
end

-- ── Réapparition ───────────────────────────────────────────────────────────────

-- Cette méthode permet de poser une bande rouge en bord d'écran qui s'efface vers le centre (vignettage de la maquette
-- O-Elimine, sans image : un dégradé radial n'existe pas dans Roblox) lorsque l'écran de mort est construit.
local function vignetteBand(parent: Frame, side: "Left" | "Right" | "Top" | "Bottom")
	local horizontal = side == "Left" or side == "Right"
	local band = UIKit.frame({
		Name = "Vignette" .. side,
		BackgroundColor3 = PC.Eliminated,
		BackgroundTransparency = 0,
		AnchorPoint = Vector2.new(if side == "Right" then 1 else 0, if side == "Bottom" then 1 else 0),
		Position = UDim2.fromScale(if side == "Right" then 1 else 0, if side == "Bottom" then 1 else 0),
		Size = if horizontal then UDim2.fromScale(VIGNETTE_DEPTH, 1) else UDim2.fromScale(1, VIGNETTE_DEPTH),
		Parent = parent,
	})
	-- Le dégradé va du bord (opaque à 35 %) vers l'intérieur (transparent)
	UIKit.create("UIGradient", {
		Rotation = if side == "Left" then 0 elseif side == "Right" then 180 elseif side == "Top" then 90 else -90,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, VIGNETTE_EDGE),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Parent = band,
	})
end

-- Cette méthode permet de poser un bloc incliné à contenu droit centré (texte, puis icône du tir à la tête si `icon`)
-- lorsque l'écran de mort est construit ; il se cale sur son contenu. Renvoie le bloc, son texte et l'icône.
local function centeredSlant(
	parent: GuiObject,
	props: {
		name: string,
		top: number,
		height: number,
		pad: number,
		color: Color3,
		text: string,
		css: number,
		font: Font,
		icon: number?,
		title: boolean?, -- gros titre : lettres en image au-delà de 100 px (UIKit.podiumTitle, #803)
	}
): (Frame, TextLabel, Frame?)
	local box = UIKit.slant({
		Name = props.name,
		Color = props.color,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, props.top),
		Size = UDim2.fromOffset(2 * props.pad, props.height),
		ZIndex = 2,
		Parent = parent,
	})
	local content = UIKit.frame({
		Name = "Content",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, props.height),
		ZIndex = 3,
		Parent = box,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 9),
		Parent = content,
	})
	local makeText: ({ [string]: any }) -> TextLabel = if props.title then UIKit.podiumTitle else UIKit.podiumText
	local label = makeText({
		Name = "Label",
		Text = props.text,
		css = props.css,
		kind = "display",
		FontFace = props.font,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, props.height),
		LayoutOrder = 1,
		ZIndex = 3,
		Parent = content,
	})
	local icon = if props.icon
		then UIKit.headshotIcon(content, props.icon, 1, { LayoutOrder = 2, Visible = false, ZIndex = 3 })
		else nil
	-- Cette méthode permet de caler le bloc sur son contenu lorsqu'il change.
	local function fit()
		local units = box.AbsoluteSize.Y / props.height
		if units > 0 then
			box.Size = UDim2.fromOffset(content.AbsoluteSize.X / units + 2 * props.pad, props.height)
		end
	end
	content:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	task.defer(fit)
	return box, label, icon
end

-- Cette méthode permet de construire l'écran de mort, charte Podium (maquette O-Elimine) lorsque le HUD est initialisé :
-- vignettage rouge, bloc rouge « ÉLIMINÉ » à ombre d'encre, pastille d'encre de la cause (CHUTE, ou PAR tueur · arme),
-- « RÉAPPARITION » et décompte jaune, barre de progression, conseil d'un débutant (#291) dessous. La scène est grisée
-- (`deathGrade`).
local function buildRespawnOverlay(root: Frame)
	respawnRoot = UIKit.frame({
		Name = "Respawn",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = root,
	})
	for _, side in { "Left", "Right", "Top", "Bottom" } do
		vignetteBand(respawnRoot, side :: any)
	end
	respawnPanel = UIKit.frame({
		Name = "Panel",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
		Parent = respawnRoot,
	})
	-- Ombre d'encre décalée de 15 px sous le bloc « ÉLIMINÉ », de la même largeur
	local shadow = UIKit.slant({
		Name = "TitleShadow",
		Color = PC.Ink,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, DEATH_SHADOW, 0, DEATH_TITLE_TOP + DEATH_SHADOW),
		Size = UDim2.fromOffset(2 * DEATH_TITLE_PAD, DEATH_TITLE_HEIGHT),
		ZIndex = 1,
		Parent = respawnPanel,
	})
	local titleBox = centeredSlant(respawnPanel, {
		name = "Title",
		top = DEATH_TITLE_TOP,
		height = DEATH_TITLE_HEIGHT,
		pad = DEATH_TITLE_PAD,
		color = PC.Eliminated,
		text = "ÉLIMINÉ",
		css = DEATH_TITLE_CSS,
		font = PF.Display,
		title = true,
	})
	titleBox:GetPropertyChangedSignal("Size"):Connect(function()
		shadow.Size = titleBox.Size
	end)
	-- Cause : pastille d'encre, texte et icône du tir à la tête (#365) centrés ensemble
	local icon
	respawnCause, respawnSub, icon = centeredSlant(respawnPanel, {
		name = "Cause",
		top = DEATH_TITLE_TOP + DEATH_TITLE_HEIGHT + DEATH_GAP,
		height = DEATH_CAUSE_HEIGHT,
		pad = DEATH_CAUSE_PAD,
		color = PC.Ink,
		text = "",
		css = DEATH_CAUSE_CSS,
		font = PF.DisplaySemi,
		icon = DEATH_HEADSHOT,
	})
	respawnHeadshot = icon :: Frame
	-- Décompte : « RÉAPPARITION » et chiffre jaune centrés ensemble, puis la barre
	local countRow = UIKit.frame({
		Name = "CountRow",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, DEATH_COUNT_TOP),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, DEATH_COUNT_HEIGHT),
		ZIndex = 2,
		Parent = respawnPanel,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, DEATH_COUNT_GAP),
		Parent = countRow,
	})
	respawnLabel = UIKit.podiumText({
		Name = "Label",
		Text = "RÉAPPARITION",
		css = DEATH_LABEL_CSS,
		FontFace = PF.BodyBold,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, DEATH_COUNT_HEIGHT),
		LayoutOrder = 1,
		ZIndex = 3,
		Parent = countRow,
	})
	local count = UIKit.frame({
		Name = "Count",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(DEATH_COUNT_WIDTH, DEATH_COUNT_HEIGHT),
		LayoutOrder = 2,
		ZIndex = 3,
		Parent = countRow,
	})
	respawnCountScale = UIKit.create("UIScale", { Parent = count })
	-- Texte natif (pas UIKit.podiumTitle) : x 1,04 seulement, et la pulsation de chaque seconde (UIScale 1,4 → 1)
	-- ferait passer le chiffre de l'image au texte en pleine animation près du plafond (#803)
	respawnCount = UIKit.podiumText({
		Name = "Count",
		Text = "3",
		css = DEATH_COUNT_CSS,
		kind = "display",
		TextColor3 = PC.Signal,
		Size = UDim2.fromOffset(DEATH_COUNT_WIDTH, DEATH_COUNT_HEIGHT),
		ZIndex = 3,
		Parent = count,
	})
	local bar = UIKit.frame({
		Name = "Bar",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, DEATH_COUNT_TOP + DEATH_COUNT_HEIGHT + DEATH_BAR_GAP),
		Size = UDim2.fromOffset(DEATH_BAR.X, DEATH_BAR.Y),
		ZIndex = 2,
		Parent = respawnPanel,
	})
	UIKit.slant({
		Name = "Back",
		Color = PC.Text,
		Transparency = DEATH_BAR_BACK,
		Angle = DEATH_BAR_ANGLE,
		Size = UDim2.fromOffset(DEATH_BAR.X, DEATH_BAR.Y),
		Parent = bar,
	})
	local fillHolder = UIKit.frame({
		Name = "FillClip",
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Position = UDim2.fromOffset(-PodiumRules.skewShift(DEATH_BAR.Y, DEATH_BAR_ANGLE) / 2, 0),
		Size = UDim2.fromOffset(0, DEATH_BAR.Y),
		ZIndex = 2,
		Parent = bar,
	})
	UIKit.slant({
		Name = "Fill",
		Color = PC.Signal,
		Angle = DEATH_BAR_ANGLE,
		Position = UDim2.fromOffset(PodiumRules.skewShift(DEATH_BAR.Y, DEATH_BAR_ANGLE) / 2, 0),
		Size = UDim2.fromOffset(DEATH_BAR.X, DEATH_BAR.Y),
		Parent = fillHolder,
	})
	respawnBarFill = fillHolder
	-- Conseil d'un débutant (#291) : pastille d'encre sous la barre, thème en blanc puis la phrase ; masqué sinon
	respawnTipBox = UIKit.slant({
		Name = "Tip",
		Color = PC.Ink,
		Transparency = DEATH_TIP_INK,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, DEATH_TIP_TOP),
		Size = UDim2.fromOffset(600, DEATH_TIP_HEIGHT),
		Visible = false,
		ZIndex = 2,
		Parent = respawnPanel,
	})
	respawnTip = UIKit.podiumText({
		Name = "Label",
		Text = "",
		RichText = true,
		css = DEATH_TIP_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = PC.SubText,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, DEATH_TIP_HEIGHT),
		ZIndex = 3,
		Parent = respawnTipBox,
	})
	-- Cette méthode permet de caler la pastille du conseil sur son texte lorsqu'il change.
	local function fitTip()
		local units = respawnTipBox.AbsoluteSize.Y / DEATH_TIP_HEIGHT
		if units > 0 then
			respawnTipBox.Size =
				UDim2.fromOffset(respawnTip.AbsoluteSize.X / units + 2 * DEATH_TIP_PAD, DEATH_TIP_HEIGHT)
		end
	end
	respawnTip:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitTip)
end

-- Cette méthode permet d'écrire la cause de la mort (CHUTE, ou PAR tueur · arme, HUDRules.deathCause) et l'icône du tir
-- à la tête lorsqu'elle est connue ; vide tant que l'annonce n'est pas arrivée.
local function setRespawnCause(template: string, args: { [string]: any }?, headshot: boolean?)
	if template == "" then
		respawnSub.Text = ""
	else
		Locale.apply(respawnSub, template, args)
	end
	respawnCause.Visible = template ~= ""
	respawnHeadshot.Visible = headshot == true
end

-- Cette méthode permet d'afficher le nouveau chiffre du compte à rebours avec une pulsation lorsqu'une seconde passe.
local function popCount(value: number)
	respawnCount.Text = tostring(value)
	respawnCount.TextTransparency = 1
	respawnCountScale.Scale = 1.4
	UIKit.tween(respawnCount, Motion.Pop, { TextTransparency = 0 })
	UIKit.tween(respawnCountScale, Motion.Pop, { Scale = 1 })
end

-- ── Fin de round ───────────────────────────────────────────────────────────────

-- Cette méthode permet de construire le niveau de compte de l'écran de fin (#728 : bloc jaune incliné « NIV. n », titre,
-- « +N XP » en jaune, jauge de la largeur du tableau, note du passage de niveau) dans la colonne lorsque l'écran se
-- construit ; placé par showResult sous les dollars.
local function buildResultLevel(column: Frame)
	resultLevel = UIKit.frame({
		Name = "Level",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(RESULT_WIDTH, RESULT_LEVEL_TOTAL),
		Visible = false,
		ZIndex = 2,
		Parent = column,
	})
	local head = UIKit.frame({
		Name = "Head",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(RESULT_WIDTH, RESULT_LEVEL_HEIGHT),
		ZIndex = 2,
		Parent = resultLevel,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 15),
		Parent = head,
	})
	UIKit.create("UIPadding", { PaddingLeft = UDim.new(0, RESULT_COLUMNS.padLeft), Parent = head })
	local block = UIKit.slant({
		Name = "Block",
		Color = PC.Signal,
		Size = UDim2.fromOffset(2 * RESULT_LEVEL_PAD, RESULT_LEVEL_HEIGHT),
		LayoutOrder = 1,
		ZIndex = 2,
		Parent = head,
	})
	resultLevelLabel = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = RESULT_LEVEL_CSS,
		kind = "display",
		TextColor3 = PC.Ink,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, RESULT_LEVEL_HEIGHT),
		ZIndex = 3,
		Parent = block,
	})
	UIKit.fitWidth(block, resultLevelLabel, 2 * RESULT_LEVEL_PAD)
	resultLevelTitle = UIKit.podiumText({
		Name = "Title",
		Text = "",
		css = RESULT_LEVEL_TITLE_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, RESULT_LEVEL_HEIGHT),
		LayoutOrder = 2,
		ZIndex = 3,
		Parent = head,
	})
	resultLevelGain = UIKit.podiumText({
		Name = "Gain",
		Text = "",
		css = RESULT_LEVEL_GAIN_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = PC.Signal,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, RESULT_LEVEL_HEIGHT),
		LayoutOrder = 3,
		ZIndex = 3,
		Parent = head,
	})
	local gauge = UIKit.frame({
		Name = "Gauge",
		BackgroundColor3 = PC.Text,
		BackgroundTransparency = RESULT_GAUGE_EMPTY,
		Position = UDim2.fromOffset(RESULT_COLUMNS.padLeft, RESULT_GAUGE_TOP),
		Size = UDim2.fromOffset(RESULT_WIDTH - RESULT_COLUMNS.padLeft - RESULT_COLUMNS.padRight, RESULT_GAUGE_HEIGHT),
		ZIndex = 2,
		Parent = resultLevel,
	})
	resultGaugeFill = UIKit.frame({
		Name = "Fill",
		BackgroundColor3 = PC.Signal,
		Size = UDim2.fromScale(0, 1),
		ZIndex = 3,
		Parent = gauge,
	})
	resultLevelNote = UIKit.podiumText({
		Name = "Note",
		Text = "",
		css = RESULT_NOTE_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = PC.Signal,
		Position = UDim2.fromOffset(RESULT_COLUMNS.padLeft, RESULT_NOTE_TOP),
		Size = UDim2.fromOffset(RESULT_WIDTH, RESULT_NOTE_HEIGHT),
		Visible = false,
		ZIndex = 3,
		Parent = resultLevel,
	})
end

-- Cette méthode permet d'afficher un niveau dans le bloc et le titre de l'écran de fin lorsque la jauge s'anime ou se
-- peint.
local function setResultLevel(level: number)
	Locale.apply(resultLevelLabel, LevelRules.SHORT_LABEL, { n = level })
	Locale.apply(resultLevelTitle, LevelRules.titleOf(level))
end

-- Cette méthode permet d'arrêter le remplissage en cours de la jauge de fin de manche lorsqu'un autre segment ou une
-- autre peinture le remplace (un tween laissé en vol finirait par-dessus la nouvelle valeur).
local function stopLevelTween()
	if levelTween then
		levelTween:Cancel()
		levelTween = nil
	end
end

-- Cette méthode permet de peindre le niveau de compte de l'écran de fin (#728) lorsque l'écran s'affiche ou que le
-- serveur publie l'XP de la manche : jauge figée sans gain écrit, sinon remplie une fois de l'XP d'avant à celle
-- d'après, niveau par niveau, puis la note du passage de niveau (caisse à ouvrir au shop). Masqué sans XP chargée.
local function paintLevel()
	if not resultLevel then
		return
	end
	local xp = LocalLevel.xp()
	resultLevel.Visible = xp ~= nil
	if xp == nil then
		return
	end
	local gain = LocalLevel.roundXp()
	if gain == nil then
		-- Gain déjà montré sur cet écran puis effacé (réapparition) : l'écran garde ce qu'il a montré
		if levelAnimatedGain ~= nil then
			return
		end
		levelPaintToken += 1
		stopLevelTween()
		local level, part = LevelRules.gauge(xp)
		setResultLevel(level)
		resultGaugeFill.Size = UDim2.fromScale(part, 1)
		resultLevelGain.Visible = false
		resultLevelNote.Visible = false
		return
	end
	-- Même gain déjà animé sur cet écran (attribut republié) : rien à rejouer
	if levelAnimatedGain == gain then
		return
	end
	levelAnimatedGain = gain
	levelPaintToken += 1
	stopLevelTween()
	local mine = levelPaintToken
	local before = math.max(xp - gain, 0)
	local steps = LevelRules.gaugeSteps(before, xp)
	local levelBefore, levelAfter = LevelRules.levelOf(before), LevelRules.levelOf(xp)
	local note = RoundEndRules.levelNote(levelBefore, levelAfter, LevelRules.cratesBetween(before, xp))
	Locale.apply(resultLevelGain, "+{n} XP", { n = WalletRules.format(gain) })
	resultLevelGain.Visible = true
	resultLevelNote.Visible = false
	setResultLevel(steps[1].level)
	resultGaugeFill.Size = UDim2.fromScale(steps[1].from, 1)
	task.spawn(function()
		task.wait(RESULT_GAUGE_DELAY)
		local stepTime = RESULT_GAUGE_TIME / #steps
		for _, step in steps do
			if mine ~= levelPaintToken then
				return
			end
			setResultLevel(step.level)
			stopLevelTween()
			resultGaugeFill.Size = UDim2.fromScale(step.from, 1)
			local tween = TweenService:Create(
				resultGaugeFill,
				TweenInfo.new(stepTime, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Size = UDim2.fromScale(step.to, 1) }
			)
			levelTween = tween
			tween:Play()
			task.wait(stepTime)
		end
		if mine == levelPaintToken then
			-- Fin exacte du dernier segment, même si le tween n'a pas fini son dernier pas
			stopLevelTween()
			resultGaugeFill.Size = UDim2.fromScale(steps[#steps].to, 1)
		end
		if mine == levelPaintToken and note then
			Locale.apply(resultLevelNote, note.text, note.args)
			resultLevelNote.Visible = true
		end
	end)
end

-- Cette méthode permet de construire l'écran de fin de round, charte Podium (maquette S-Fin-Round) lorsque le HUD est
-- initialisé : page d'encre opaque et grand bloc bleu « ROUND », colonne (pastille ROUND TERMINÉ, BOT, nom du
-- vainqueur, sous-titre et kills, tableau du podium et du joueur, dollars et niveau de compte de la manche), vote de la
-- map à droite.
local function buildResultBanner(root: Frame)
	resultRoot = UIKit.frame({
		Name = "Result",
		BackgroundColor3 = PC.Ink,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		ZIndex = 5,
		Parent = root,
	})
	local slab = UIKit.podiumSlab(resultRoot, UITheme.Podium.Slab.Round)
	slab.setWord(Locale.t("ROUND"))
	Locale.onChanged(function()
		slab.setWord(Locale.t("ROUND"))
	end)
	local column = UIKit.frame({
		Name = "Column",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(RESULT_LEFT, 0),
		Size = UDim2.new(0, RESULT_WIDTH, 1, 0),
		ZIndex = 2,
		Parent = resultRoot,
	})
	local pill = UIKit.slant({
		Name = "Over",
		Color = PC.Signal,
		Position = UDim2.fromOffset(0, RESULT_PILL_TOP),
		Size = UDim2.fromOffset(2 * RESULT_PILL_PAD, RESULT_PILL_HEIGHT),
		ZIndex = 2,
		Parent = column,
	})
	local over = UIKit.podiumText({
		Name = "Label",
		Text = "ROUND TERMINÉ",
		css = RESULT_PILL_CSS,
		kind = "display",
		TextColor3 = PC.Ink,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, RESULT_PILL_HEIGHT),
		ZIndex = 3,
		Parent = pill,
	})
	Locale.apply(over, "ROUND TERMINÉ")
	UIKit.fitWidth(pill, over, 2 * RESULT_PILL_PAD)
	resultKicker = UIKit.podiumText({
		Name = "Kicker",
		Text = "",
		css = RESULT_KICKER_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = PC.Text2,
		Position = UDim2.fromOffset(0, RESULT_KICKER_TOP),
		Size = UDim2.fromOffset(RESULT_WIDTH, RESULT_KICKER_HEIGHT),
		ZIndex = 3,
		Parent = column,
	})
	resultName = UIKit.podiumTitle({
		Name = "Winner",
		Text = "",
		css = RESULT_NAME_CSS,
		kind = "display",
		Position = UDim2.fromOffset(0, RESULT_NAME_TOP),
		Size = UDim2.fromOffset(RESULT_WIDTH, RESULT_NAME_HEIGHT),
		ZIndex = 3,
		Parent = column,
	})
	resultLabel = UIKit.podiumText({
		Name = "Wins",
		Text = "",
		RichText = true, -- kills du vainqueur en jaune
		css = RESULT_SUB_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		Position = UDim2.fromOffset(0, RESULT_SUB_TOP),
		Size = UDim2.fromOffset(RESULT_WIDTH, RESULT_SUB_HEIGHT),
		ZIndex = 3,
		Parent = column,
	})
	local head = UIKit.frame({
		Name = "Columns",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, RESULT_TABLE_TOP),
		Size = UDim2.fromOffset(RESULT_WIDTH, RESULT_HEAD_HEIGHT),
		ZIndex = 2,
		Parent = column,
	})
	local h = PF.DisplaySemi
	local gray = PC.Text2
	podiumCells(head, RESULT_COLUMNS, {
		{ text = "#", font = h, css = RESULT_HEAD_CSS, color = gray },
		{ text = "JOUEUR", font = h, css = RESULT_HEAD_CSS, color = gray },
		{ text = "KILLS", font = h, css = RESULT_HEAD_CSS, color = gray },
		{ text = "MORTS", font = h, css = RESULT_HEAD_CSS, color = gray },
		{ text = "K/M", font = h, css = RESULT_HEAD_CSS, color = gray },
	})
	resultRows = UIKit.frame({
		Name = "Rows",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, RESULT_TABLE_TOP + RESULT_HEAD_HEIGHT + RESULT_ROW_GAP),
		Size = UDim2.fromOffset(RESULT_WIDTH, 4 * (RESULT_ROW_HEIGHT + RESULT_ROW_GAP)),
		ZIndex = 2,
		Parent = column,
	})
	-- Dollars de la manche (#394, #736) : placés par showResult sous la dernière ligne, liasse de la barre du menu
	resultCredits = UIKit.frame({
		Name = "Dollars",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(RESULT_WIDTH, RESULT_DOLLARS_HEIGHT),
		Visible = false,
		ZIndex = 2,
		Parent = column,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 12),
		Parent = resultCredits,
	})
	UIKit.create("UIPadding", { PaddingLeft = UDim.new(0, RESULT_COLUMNS.padLeft), Parent = resultCredits })
	UIKit.podiumCurrency(resultCredits, WalletRules.DOLLARS, { Name = "Icon", LayoutOrder = 1, ZIndex = 3 })
	resultCreditsAmount = UIKit.podiumText({
		Name = "Amount",
		Text = "",
		css = RESULT_DOLLARS_CSS,
		FontFace = PF.BodyBold,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, RESULT_DOLLARS_HEIGHT),
		LayoutOrder = 2,
		ZIndex = 3,
		Parent = resultCredits,
	})
	resultFragments = FragmentPanel.result(column, RESULT_WIDTH - RESULT_COLUMNS.padRight, RESULT_DOLLARS_HEIGHT)
	buildResultLevel(column)
	resultMissions = MissionsPanel.result(column, RESULT_WIDTH - RESULT_COLUMNS.padLeft - RESULT_COLUMNS.padRight)
	-- Vote de la map suivante (#721) sur le grand bloc, ancré au bord droit
	resultVote = MapVotePanel.build(
		resultRoot,
		RESULT_VOTE_RIGHT,
		RESULT_VOTE_TOP,
		UITheme.Podium.Height - RESULT_VOTE_TOP - RESULT_VOTE_BOTTOM,
		UITheme.Podium.Slab.Round
	)
end

-- Cette méthode permet de construire le nom de la map affiché à l'arrivée sur une nouvelle map (#594), charte Podium
-- (maquette P-Arrivee), lorsque le HUD est initialisé : pastille jaune « MAP », nom en Oswald 144 à ombre d'encre, infos
-- du mode dessous ; masqué au repos.
local function buildMapTitle(root: Frame)
	mapTitle = UIKit.frame({
		Name = "MapTitle",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, MAP_TITLE_TOP),
		Size = UDim2.fromOffset(
			MAP_TITLE_WIDTH,
			MAP_PILL_HEIGHT + 2 * MAP_TITLE_GAP + MAP_TITLE_HEIGHT + MAP_INFO_HEIGHT
		),
		Visible = false,
		Parent = root,
	})
	local pill = UIKit.slant({
		Name = "Over",
		Color = PC.Signal,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromOffset(2 * MAP_PILL_PAD, MAP_PILL_HEIGHT),
		Parent = mapTitle,
	})
	local over = UIKit.podiumText({
		Name = "Label",
		Text = "MAP",
		css = MAP_PILL_CSS,
		kind = "display",
		TextColor3 = PC.Ink,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, MAP_PILL_HEIGHT),
		ZIndex = 2,
		Parent = pill,
	})
	-- Cette méthode permet de caler la pastille sur son texte lorsqu'il est mesuré.
	local function fitPill()
		local units = pill.AbsoluteSize.Y / MAP_PILL_HEIGHT
		if units > 0 then
			pill.Size = UDim2.fromOffset(over.AbsoluteSize.X / units + 2 * MAP_PILL_PAD, MAP_PILL_HEIGHT)
		end
	end
	over:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitPill)
	task.defer(fitPill)
	local nameTop = MAP_PILL_HEIGHT + MAP_TITLE_GAP
	local names = {}
	for _, layer in { { shadow = true, offset = MAP_TITLE_SHADOW }, { shadow = false, offset = 0 } } do
		table.insert(
			names,
			UIKit.podiumTitle({
				Name = if layer.shadow then "MapNameShadow" else "MapName",
				Text = "",
				css = MAP_TITLE_CSS,
				kind = "display",
				TextColor3 = if layer.shadow then PC.Ink else PC.Text,
				TextTransparency = if layer.shadow then 0.25 else 0,
				TextXAlignment = Enum.TextXAlignment.Center,
				Position = UDim2.fromOffset(layer.offset, nameTop + layer.offset),
				Size = UDim2.fromOffset(MAP_TITLE_WIDTH, MAP_TITLE_HEIGHT),
				ZIndex = if layer.shadow then 1 else 2,
				Parent = mapTitle,
			})
		)
	end
	mapTitleName = names
	local info, infoShadow = UIKit.shadowedText(mapTitle, {
		Name = "Info",
		Text = "",
		FontFace = PF.BodyBold,
		TextSize = (PodiumRules.textSize(MAP_INFO_CSS, "body")),
		TextColor3 = PC.Text,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, nameTop + MAP_TITLE_HEIGHT + MAP_TITLE_GAP),
		Size = UDim2.fromOffset(MAP_TITLE_WIDTH, MAP_INFO_HEIGHT),
	}, 2)
	mapTitleInfo = { info, infoShadow }
	for _, inst in mapTitle:GetDescendants() do
		if inst:IsA("TextLabel") then
			mapTitleRest[inst] = { TextTransparency = inst.TextTransparency }
		elseif inst:IsA("Frame") then
			mapTitleRest[inst] = { BackgroundTransparency = inst.BackgroundTransparency }
		end
	end
end

-- Cette méthode permet d'afficher les dollars gagnés dans la manche (« +N $ ») lorsque l'écran de fin s'affiche ou que
-- le serveur publie ces gains (attribut arrivé après RoundResult) ; rien sinon.
local function paintCredits()
	if not resultCredits then
		return
	end
	local amount = EconomyRules.roundBanner(Players.LocalPlayer:GetAttribute(EconomyRules.ROUND_ATTRIBUTE))
	resultCredits.Visible = amount ~= nil
	if not amount then
		return
	end
	resultCreditsAmount.Text = "+" .. WalletRules.format(amount)
end

-- Cette méthode permet de poser le timer au-dessus du menu en partie, ou de le rendre au HUD, lorsque l'état du HUD
-- (HUDState) change ou que le HUD de round s'affiche ou se masque (HUDRules.roundTimerOverMenu). Timer et rang absents
-- sur un serveur d'entraînement, et HUD masqué par le joueur ou lunette affichée (HUDRules.hudMasked) hors menu en partie.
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
	-- Écran de fin affiché (page opaque, maquette S-Fin-Round) : pas de chrono par-dessus
	timerLayer.Visible = not training and not resultShown and (overMenu or not HUDRules.hudMasked(hud))
	timerOverMenuGui.Enabled = overMenu and gui.Enabled
	-- Lunette affichée : classement et nom de la map s'effacent aussi (on ne voit que la lunette, #792)
	podiumRoot.Visible = not hud.scoped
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
	-- Racine Podium (cotes 1080p, sans Échelle du HUD) sous la racine 720 du timer : le timer reste au-dessus du voile du
	-- classement et de l'écran de mort, comme les maquettes ; l'écran de fin, opaque, le masque
	podiumRoot = UIKit.scaledRoot(gui, false, true)
	podiumRoot.Name = "PodiumRoot"
	podiumRoot.ZIndex = 0
	local root = UIKit.scaledRoot(gui)
	root.ZIndex = 1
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

	buildRespawnOverlay(podiumRoot)
	buildTimer(root)
	-- Crânes de la série chargés d'avance : une image chargée à sa première apparition manquait au premier palier (#364)
	task.spawn(function()
		pcall(ContentProvider.PreloadAsync, ContentProvider, { STREAK_SKULL, STREAK_SKULL_HATCHED })
	end)
	buildLeaderboard(podiumRoot)
	buildResultBanner(podiumRoot)
	buildMapTitle(podiumRoot)
	-- Gains de la manche publiés par le serveur après RoundResult (#394) : l'écran de fin se met à jour à leur arrivée
	table.insert(
		creditConns,
		Players.LocalPlayer:GetAttributeChangedSignal(EconomyRules.ROUND_ATTRIBUTE):Connect(function()
			if resultShown then
				paintCredits()
			end
		end)
	)
	-- XP de la manche (#728) publiée après son écriture : la jauge se remplit à son arrivée
	for _, name in { LevelRules.ROUND_ATTRIBUTE, LevelRules.XP_ATTRIBUTE } do
		table.insert(
			creditConns,
			Players.LocalPlayer:GetAttributeChangedSignal(name):Connect(function()
				if resultShown then
					paintLevel()
				end
			end)
		)
	end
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
-- (`held` vrai), à la place de l'écran de fin s'il est affiché (#295), et de le retirer au relâchement.
function RoundHUD.setLeaderboardHeld(held: boolean)
	if not resultRoot then
		return
	end
	if held then
		if training then
			return
		end
		if resultShown then
			resultRoot.Visible = false
		end
		openLeaderboard()
	else
		leaderboard.Visible = false
		boardMissions.setActive(false)
		if resultShown then
			resultRoot.Visible = true
		end
	end
	-- Classement ouvert : son voile passe au-dessus du reste du HUD (vitesse, armes, touches, kill feed), seul le timer
	-- reste devant, comme la maquette N-Classement
	gui.DisplayOrder = if leaderboard.Visible then LEADERBOARD_ORDER else 0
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
	if resultMissions then
		resultMissions.setActive(false)
	end
	if gui then
		gui.Enabled = false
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
	if enabled and leaderboard then
		leaderboard.Visible = false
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
	timerLabel.Text = HUDRules.formatTimer(seconds)
	setLowTime(HUDRules.isLowTime(seconds))
end

type Score = HUDRules.Score

-- Cette méthode permet de colorer un morceau de texte riche lorsqu'une ligne est composée (préfixe BOT, thème du conseil).
local function paint(color: Color3, text: string): string
	return string.format('<font color="#%s">%s</font>', color:ToHex(), text)
end

-- Cette méthode permet d'écrire le rang (« 3/12 », total en petit) lorsque les scores ou l'échelle du timer changent : la
-- taille du total, écrite dans le texte riche, suit le plancher de lisibilité du HUD réduit (#282) comme le TextSize.
function renderRank()
	local text = "—"
	if rankShown then
		local scale = rankLabel:GetAttribute("HudTextScale")
		local size = if type(scale) == "number"
			then HUDRules.flooredTextSize(RANK_TOTAL_SIZE, scale)
			else RANK_TOTAL_SIZE
		-- Balise écrite en morceaux : ce n'est pas un texte à traduire (cf. LocaleScan)
		text = rankShown.rank
			.. "<font"
			.. ' size="'
			.. size
			.. '"'
			.. ' color="#'
			.. PC.Text2:ToHex()
			.. '">/'
			.. rankShown.total
			.. "</font>"
	end
	rankLabel.Text = text
end

-- Cette méthode permet de composer le nom d'une ligne du classement Podium lorsqu'il est reconstruit : préfixe BOT en
-- petit gris (décision 5 de #133, maquette N-Classement), nom du joueur local en jaune suivi de « (toi) » en gris ;
-- `withLevel` (classement Tab seulement, #728) : niveau de compte en petit gris après le nom.
local function boardName(score: Score, isMe: boolean, withLevel: boolean?): string
	local name = HUDRules.escapeRichText(score.name)
	-- Niveau de compte (#728), discret après le nom d'un joueur (petit, gris) : attribut publié par son serveur
	local levelText = ""
	if withLevel and not score.isBot then
		local player = Players:GetPlayerByUserId(score.id)
		local level = if player then LevelRules.decode(player:GetAttribute(LevelRules.LEVEL_ATTRIBUTE)) else nil
		if level and level > 0 then
			levelText = "  <font"
				.. ' size="'
				.. (PodiumRules.textSize(BOARD_BOT_CSS, "body"))
				.. '" color="#'
				.. BOT_TEXT:ToHex()
				.. '">'
				.. Locale.t(LevelRules.SHORT_LABEL, { n = level })
				.. "</font>"
		end
	end
	if isMe then
		local you = (PodiumRules.textSize(BOARD_YOU_CSS, "body"))
		return paint(PC.Signal, name)
			.. " "
			.. "<font"
			.. ' size="'
			.. you
			.. '" color="#'
			.. PC.Text2:ToHex()
			.. '">'
			.. Locale.t("(toi)")
			.. "</font>"
			.. levelText
	end
	if score.isBot then
		local bot = (PodiumRules.textSize(BOARD_BOT_CSS, "body"))
		return "<font"
			.. ' size="'
			.. bot
			.. '" color="#'
			.. BOT_TEXT:ToHex()
			.. '">'
			.. ParticipantRules.BOT_PREFIX
			.. "</font>  "
			.. name
	end
	return name .. levelText
end

-- Cette méthode permet de poser une ligne du classement Podium (fond d'encre alterné, ligne du joueur en jaune à 14 %
-- avec filet jaune, rang du premier dans un bloc jaune incliné) lorsque le classement est reconstruit ; `y` et
-- `height` en px de maquette.
local function boardRow(rank: number, score: Score, isMe: boolean, y: number, height: number): Frame
	local row = UIKit.frame({
		Name = "Row" .. rank,
		BackgroundColor3 = if isMe then PC.Signal elseif rank % 2 == 1 then PC.Card else PC.Card2,
		BackgroundTransparency = if isMe then BOARD_ME_TINT else BOARD_ROW_INK,
		Position = UDim2.fromOffset(0, y),
		Size = UDim2.fromOffset(BOARD_WIDTH, height),
		ZIndex = 2,
		Parent = leaderboardList,
	})
	if isMe then
		UIKit.frame({
			Name = "MeBorder",
			BackgroundColor3 = PC.Signal,
			Size = UDim2.new(0, BOARD_ME_BORDER, 1, 0),
			ZIndex = 3,
			Parent = row,
		})
	end
	local content = UIKit.frame({
		Name = "Content",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
		Parent = row,
	})
	local leader = rank == 1
	podiumCells(content, BOARD_COLUMNS, {
		{ text = if leader then "" else tostring(rank), font = PF.Display, css = BOARD_RANK_CSS, color = PC.Text },
		{ text = boardName(score, isMe, true), font = PF.BodyBold, css = BOARD_NAME_CSS, color = PC.Text, rich = true },
		{ text = tostring(score.kills), font = PF.BodyBold, css = BOARD_NAME_CSS, color = PC.Text },
		{ text = tostring(score.deaths), font = PF.BodyBold, css = BOARD_NAME_CSS, color = PC.SubText },
		{
			text = HUDRules.formatKD(score.kills, score.deaths),
			font = PF.Display,
			css = BOARD_NAME_CSS,
			color = PC.Text,
		},
	})
	if leader then
		local box = UIKit.slant({
			Name = "LeaderBox",
			Color = PC.Signal,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, BOARD_PAD_LEFT, 0.5, 0),
			Size = UDim2.fromOffset(BOARD_RANK_BOX, BOARD_RANK_BOX),
			ZIndex = 3,
			Parent = content,
		})
		UIKit.podiumText({
			Name = "Rank",
			Text = "1",
			css = BOARD_RANK_CSS,
			kind = "display",
			TextColor3 = PC.Ink,
			TextXAlignment = Enum.TextXAlignment.Center,
			Size = UDim2.fromScale(1, 1),
			ZIndex = 4,
			Parent = box,
		})
	end
	return row
end

-- Cette méthode permet de reconstruire les lignes du classement d'après les derniers scores lorsqu'il s'ouvre (Tab)
-- ou qu'il est déjà affiché quand les scores changent ; fermé, il attend son ouverture (#606). Au-delà de 8 lignes, elles
-- rapetissent pour tenir dans la hauteur de la maquette.
function rebuildLeaderboard()
	leaderboardDirty = false
	for _, child in leaderboardList:GetChildren() do
		child:Destroy()
	end
	local sorted = lastSorted or {}
	local template, args = HUDRules.leaderboardInfo(MapSelection.currentName(), #sorted)
	Locale.apply(leaderboardInfo, template, args)
	local pitch =
		PodiumRules.fitRows(#sorted, BOARD_LIST_HEIGHT, BOARD_ROW_HEIGHT + BOARD_ROW_GAP, BOARD_ROW_MIN + BOARD_ROW_GAP)
	local localName = Players.LocalPlayer.Name
	for i, score in sorted do
		local isMe = not score.isBot and score.name == localName
		local row = boardRow(i, score, isMe, (i - 1) * pitch, pitch - BOARD_ROW_GAP)
		row:SetAttribute("Order", i)
	end
	local listTop = BOARD_BAR_TOP + BOARD_BAR_HEIGHT + BOARD_ROW_GAP
	local listBottom = listTop + math.max(#sorted * pitch - BOARD_ROW_GAP, 0)
	leaderboardHint.Position = UDim2.fromOffset(0, listBottom + BOARD_HINT_TOP_GAP)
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
	if leaderboard.Visible then
		rebuildLeaderboard()
	end
end

-- Cette méthode permet de recevoir les scores lorsque ScoreUpdate arrive (repère « kill : scores », #606).
function RoundHUD.updateScores(scores: { [number]: Score })
	timedScores(scores)
end

-- Cette méthode permet d'afficher l'écran de mort lorsque le joueur meurt : scène grisée et assombrie, vignettage, bloc
-- « ÉLIMINÉ » (cause écrite par setDeathInfo à l'arrivée de l'annonce), décompte et barre qui se remplit en
-- `delaySeconds` (un seul tween, rien recalculé à chaque image).
function RoundHUD.showRespawning(delaySeconds: number)
	if not respawnRoot then
		return
	end
	respawnRoot.Visible = true
	Locale.apply(respawnLabel, "RÉAPPARITION")
	setRespawnCause("", nil, false)
	UIKit.reveal(respawnPanel, 0, 16)
	deathGrade.Enabled = true
	deathGrade.Saturation = 0
	deathGrade.Brightness = 0
	UIKit.tween(deathGrade, Motion.Enter, { Saturation = -1, Brightness = DEATH_BRIGHTNESS })
	local fullWidth = DEATH_BAR.X + PodiumRules.skewShift(DEATH_BAR.Y, DEATH_BAR_ANGLE)
	respawnBarFill.Size = UDim2.fromOffset(0, DEATH_BAR.Y)
	UIKit.tween(
		respawnBarFill,
		TweenInfo.new(math.max(delaySeconds, 0.01), Enum.EasingStyle.Linear),
		{ Size = UDim2.fromOffset(fullWidth, DEATH_BAR.Y) }
	)

	local endTime = os.clock() + delaySeconds
	local shown = -1
	if respawnTask then
		task.cancel(respawnTask)
	end
	respawnTask = task.spawn(function()
		while respawnRoot.Visible do
			local remaining = HUDRules.secondsLeft(endTime, os.clock())
			if remaining <= 0 then
				Locale.apply(respawnLabel, "RÉAPPARITION…")
				respawnCount.Text = "" -- plus de chiffre une fois le décompte fini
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

-- Cette méthode permet d'indiquer la cause de la mort sur l'écran de mort lorsque PlayerDied arrive (#102) : « PAR
-- tueur · arme » et l'icône du tir à la tête, ou « CHUTE » sans tueur (HUDRules.deathCause).
function RoundHUD.setDeathInfo(killer: string?, weapon: string?, headshot: boolean)
	if not respawnSub then
		return
	end
	setRespawnCause(HUDRules.deathCause(killer, weapon, headshot))
end

-- Cette méthode permet de traduire un conseil (gabarit français de InfosRules et ses touches) lorsqu'il s'affiche : les
-- touches nommées en français (« ESPACE ») sont traduites aussi, une lettre reste telle quelle (cf. InfosContext.text).
local function tipText(fr: string, args: { [string]: any }?): string
	local translated: { [string]: any } = {}
	for name, value in args or ({} :: { [string]: any }) do
		translated[name] = if type(value) == "string" then Locale.t(value) else value
	end
	return Locale.t(fr, translated)
end

-- Cette méthode permet d'afficher ou de retirer le conseil de l'écran de mort lorsque le joueur meurt ou que son état
-- débutant, ses réglages ou ses touches changent (#291) : pastille d'encre sous la barre, thème en blanc puis la phrase.
function RoundHUD.setTip(tip: { topic: string, text: string, args: { [string]: any }? }?)
	if not respawnTip then
		return
	end
	lastTip = tip
	local text = if tip
		then paint(PC.Text, Locale.t("{topic} :", { topic = HUDRules.escapeRichText(Locale.t(tip.topic)) }))
			.. " "
			.. HUDRules.escapeRichText(tipText(tip.text, tip.args))
		else ""
	-- Réglage sans rapport changé (curseur glissé) : rien à redessiner
	if text == respawnTip.Text and respawnTipBox.Visible == (tip ~= nil) then
		return
	end
	respawnTip.Text = text
	respawnTipBox.Visible = tip ~= nil
end

-- Cette méthode permet de retirer l'écran de mort et de rendre ses couleurs à la scène lorsque le joueur réapparaît ou
-- quitte la partie.
function RoundHUD.hideRespawning()
	if respawnRoot then
		respawnRoot.Visible = false
	end
	if deathGrade then
		UIKit.tween(deathGrade, Motion.Exit, { Saturation = 0, Brightness = 0 }).Completed:Connect(function()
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

-- Cette méthode permet de poser une ligne du tableau de fin (maquette S-Fin-Round) lorsque l'écran de fin s'affiche :
-- fond `Card` et filet gauche de 6 px (jaune pour le vainqueur et pour le joueur local), ligne du joueur en jaune à 12 %,
-- rang Oswald 28 (jaune pour le vainqueur), nom et stats en Roboto 700 24, morts en gris ; `y` en px de maquette.
local function resultRow(rank: number, score: Score, isMe: boolean, y: number, winner: boolean): Frame
	local row = UIKit.frame({
		Name = "Row" .. rank,
		BackgroundColor3 = if isMe then PC.Signal else PC.Card,
		BackgroundTransparency = if isMe then RESULT_ME_TINT else 0,
		Position = UDim2.fromOffset(0, y),
		Size = UDim2.fromOffset(RESULT_WIDTH, RESULT_ROW_HEIGHT),
		ZIndex = 2,
		Parent = resultRows,
	})
	if isMe or winner then
		UIKit.frame({
			Name = "Border",
			BackgroundColor3 = PC.Signal,
			Size = UDim2.new(0, RESULT_ROW_BORDER, 1, 0),
			ZIndex = 3,
			Parent = row,
		})
	end
	-- Nom comme au classement de Tab : préfixe BOT en petit gris, joueur local en jaune suivi de « (toi) »
	local shown = boardName(score, isMe)
	podiumCells(row, RESULT_COLUMNS, {
		{
			text = tostring(rank),
			font = PF.Display,
			css = RESULT_RANK_CSS,
			color = if winner then PC.Signal else PC.Text,
		},
		{ text = shown, font = PF.BodyBold, css = RESULT_CELL_CSS, color = PC.Text, rich = true },
		{ text = tostring(score.kills), font = PF.BodyBold, css = RESULT_CELL_CSS, color = PC.Text },
		{ text = tostring(score.deaths), font = PF.BodyBold, css = RESULT_CELL_CSS, color = PC.Text2 },
		{
			text = HUDRules.formatKD(score.kills, score.deaths),
			font = PF.BodyBold,
			css = RESULT_CELL_CSS,
			color = PC.Text,
		},
	})
	return row
end

-- Cette méthode permet d'ajuster la taille du nom du vainqueur pour qu'il tienne dans la colonne (720 px) lorsque son
-- texte change (la mesure attend le moteur de texte ; une mesure dépassée par un nom plus récent est ignorée).
local function fitResultName(text: string)
	resultNameFit += 1
	local generation = resultNameFit
	local grow = resultName:FindFirstChild("PodiumGrow")
	local factor = if grow and grow:IsA("UIScale") then grow.Scale else 1
	local maxSize = UITheme.Podium.MaxTextSize
	resultName.TextSize = maxSize
	task.spawn(function()
		local params = Instance.new("GetTextBoundsParams")
		params.Text = text
		params.Font = PF.Display
		params.Size = maxSize
		params.Width = 100000
		local ok, bounds = pcall(TextService.GetTextBoundsAsync, TextService, params)
		if not ok or generation ~= resultNameFit then
			return
		end
		local width = bounds.X * factor
		resultName.TextSize = if width > RESULT_WIDTH then math.floor(maxSize * RESULT_WIDTH / width) else maxSize
	end)
end

-- Cette méthode permet d'afficher l'écran de fin de manche lorsque RoundResult arrive (#295) : vainqueur (ou « ÉGALITÉ »,
-- « AUCUN VAINQUEUR »), podium et ligne du joueur hors podium ; Tab encore maintenu garde le classement jusqu'au relâchement.
-- Avec un vote de map (#721, `vote`), ses cartes occupent le grand bloc ; `onPick` envoie le vote du joueur. Sans vote,
-- la map suivante seule.
function RoundHUD.showResult(data: any, vote: MapVoteRules.Opening?, onPick: ((string) -> ())?)
	if not resultRoot then
		return
	end
	local view = HUDRules.readRoundResult(data, Players.LocalPlayer.UserId)
	local tabHeld = UserInputService:IsKeyDown(Enum.KeyCode.Tab)
		or UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, PAD_SCOREBOARD)
		or touchScoreboardHeld
	if tabHeld and leaderboardDirty then
		rebuildLeaderboard()
	end
	leaderboard.Visible = tabHeld
	boardMissions.setActive(tabHeld)
	gui.DisplayOrder = if tabHeld then LEADERBOARD_ORDER else 0
	local headline = RoundEndRules.headline(view)
	resultKicker.Text = headline.kicker or ""
	if view.winner then
		resultName.Text = headline.title
	else
		Locale.apply(resultName, headline.title)
	end
	fitResultName(resultName.Text)
	resultLabel.Visible = headline.subtitle ~= nil
	if headline.subtitle then
		Locale.bind(resultLabel, function()
			local kills = if headline.kills then " · " .. Locale.t(headline.kills, headline.killsArgs) else ""
			return Locale.t(headline.subtitle :: string) .. paint(PC.Signal, kills)
		end)
	end

	for _, child in resultRows:GetChildren() do
		child:Destroy()
	end
	local pitch = RESULT_ROW_HEIGHT + RESULT_ROW_GAP
	local winnerRank = if view.winner then view.winner.rank else nil
	for i, row in view.podium do
		resultRow(row.rank, row.score, row.isMe, (i - 1) * pitch, row.rank == winnerRank)
	end
	local count = #view.podium
	if view.me then
		resultRow(view.me.rank, view.me.score, true, count * pitch, false)
		count += 1
	end
	local rowsTop = RESULT_TABLE_TOP + RESULT_HEAD_HEIGHT + RESULT_ROW_GAP
	local dollarsTop = rowsTop + math.max(count * pitch - RESULT_ROW_GAP, 0) + RESULT_DOLLARS_GAP
	resultCredits.Position = UDim2.fromOffset(0, dollarsTop)
	paintCredits()
	resultFragments.frame.Position = UDim2.fromOffset(0, dollarsTop)
	resultFragments.show()
	-- Niveau de compte (#728) sous les dollars ; un nouvel écran de fin rejoue le remplissage de la jauge
	resultLevel.Position = UDim2.fromOffset(0, dollarsTop + RESULT_DOLLARS_HEIGHT + RESULT_LEVEL_GAP)
	levelAnimatedGain = nil
	paintLevel()
	resultMissions.frame.Position = UDim2.fromOffset(
		RESULT_COLUMNS.padLeft,
		dollarsTop + RESULT_DOLLARS_HEIGHT + RESULT_LEVEL_GAP + RESULT_LEVEL_TOTAL + RESULT_MISSIONS_GAP
	)
	resultMissions.setActive(true)
	-- Map du round suivant sur le grand bloc : vote (#721), sinon la map suivante seule (#594)
	if resultVote then
		if vote and onPick then
			MapVotePanel.open(resultVote, vote, onPick)
		else
			local nextName = MapSelection.nextName() or MapSelection.currentName()
			if type(nextName) == "string" and nextName ~= "" then
				MapVotePanel.showNext(resultVote, nextName)
			else
				MapVotePanel.hide(resultVote)
			end
		end
	end

	resultShown = true
	resultRoot.Visible = not tabHeld
	applyTimerLayer()
	UIKit.fadeIn(resultRoot, Motion.Enter)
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
	-- Infos du mode : durée de la manche (HUDRules.mapTitleInfo)
	local infoTemplate, infoArgs = HUDRules.mapTitleInfo(GameConfig.ROUND_DURATION)
	for _, label in mapTitleInfo do
		Locale.apply(label, infoTemplate, infoArgs)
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
	if resultMissions then
		resultMissions.setActive(false)
	end
	if resultRoot then
		resultRoot.Visible = false
	end
	if resultVote then
		MapVotePanel.hide(resultVote)
	end
	applyTimerLayer()
end

-- Repère des scores, posé après toutes les fonctions du module (une instruction entre elles les cache au typage)
timedScores = PerfMarkers.wrap("kill : scores", applyScores)

-- Langue changée : classement et conseil, composés en RichText, sont recomposés dans la nouvelle langue
Locale.onChanged(function()
	if lastScores then
		RoundHUD.updateScores(lastScores)
	end
	if lastTip and respawnTipBox and respawnTipBox.Visible then
		respawnTip.Text = ""
		RoundHUD.setTip(lastTip)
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
end

return RoundHUD
