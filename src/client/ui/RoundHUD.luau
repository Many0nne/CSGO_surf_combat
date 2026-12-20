-- HUD de round, direction « Ligne de mire » : timer et rang en haut, classement (Tab maintenu), écran de réapparition
-- (scène désaturée, compte à rebours en bas au centre, conseil d'un débutant dessous, #291) et écran de fin de round
-- (voile central, nom du vainqueur, podium et ligne du joueur, crédits gagnés dans la manche, #394).
local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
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
-- Classement : largeur fixe (px), colonnes en px ; JOUEUR prend la place restante
local LB_WIDTH = 620
local LB_TOP = 118
local LB_RULE_Y = 70
local LB_ROW = 40
local LB_VEIL_EXTRA = 420 -- largeur du voile au-delà du tableau, où il s'efface
local LB_VEIL_TRANSPARENCY = 0.3
local COL_RANK = 36
local COL_NAME = 56
local COL_STATS = { 80, 72, 64 } -- KILLS, MORTS, K/M
-- Réapparition : bloc en bas au centre sur un fondu de bord (une seule image, #247), scène désaturée sans voile plein
local RESPAWN_SCRIM_SIZE = Vector2.new(520, 230)
local RESPAWN_SCRIM_TRANSPARENCY = 0.2
local RESPAWN_WIDTH = 400
local RESPAWN_HEIGHT = 196
local RESPAWN_BOTTOM = 40
-- Icône du tir à la tête (#365) après l'arme, sous le nom du tueur : un peu plus haute que les lettres (16 px)
local RESPAWN_HEADSHOT_SIZE = 18
-- Conseil d'un débutant (#291) sous « RÉAPPARITION » : une ligne plus large que le bloc, fondu de bord agrandi d'autant
local RESPAWN_TIP_GAP = 8
local RESPAWN_TIP_HEIGHT = 24
local RESPAWN_TIP_WIDTH = 680
local RESPAWN_TIP_SIZE = 18
local RESPAWN_TIP_SCRIM_SIZE = Vector2.new(780, 270)
-- Fin de round : même voile central que le classement, un peu plus dense ; sous le vainqueur, podium et ligne du joueur
-- hors podium (#295) en lignes du classement, à `RESULT_BOARD_TOP` px du haut, ligne du joueur après un écart
local RESULT_WIDTH = 720
local RESULT_RULE_WIDTH = 420
local RESULT_VEIL_TRANSPARENCY = 0.2
local RESULT_BOARD_TOP = 184
local RESULT_ME_GAP = 14
-- Dollars gagnés dans la manche (#394, #736), sous la dernière ligne du classement : « +N » en os puis l'icône des
-- dollars (#752, 36 px : à 26, l'utilisateur la trouvait trop petite ; attribut RoundDollars, EconomyRules.roundBanner)
local RESULT_CREDITS_GAP = 18
local RESULT_CREDITS_SIZE = 26
local RESULT_DOLLAR_ICON_SIZE = 36
local RESULT_CREDITS_HEIGHT = RESULT_DOLLAR_ICON_SIZE
-- Map du round suivant (#594), sous les gains : « PROCHAINE MAP » en ambre, puis son nom en os
local RESULT_NEXT_GAP = 16
local RESULT_NEXT_HEIGHT = 30
local RESULT_NEXT_SIZE = 28
local RESULT_HEIGHT = RESULT_BOARD_TOP
	+ LB_ROW * (HUDRules.PODIUM_SIZE + 2)
	+ RESULT_ME_GAP
	+ RESULT_CREDITS_GAP
	+ RESULT_CREDITS_HEIGHT
	+ RESULT_NEXT_GAP
	+ RESULT_NEXT_HEIGHT
-- Nom de la map à l'arrivée dans une manche sur une nouvelle map (#594) : « MAP » en ambre sur un filet, nom en os géant,
-- sous le timer, MAP_TITLE_HOLD secondes puis fondu
local MAP_TITLE_TOP = 150
local MAP_TITLE_WIDTH = 640
local MAP_TITLE_SIZE = 64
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
local respawnRoot: Frame
local respawnScrim: ImageLabel
local respawnTipScrim: ImageLabel
local respawnPanel: Frame
local respawnCount: TextLabel
local respawnCountShadow: TextLabel
local respawnCountScale: UIScale
local respawnLabel: TextLabel
local respawnTitle: TextLabel
local respawnTitleShadow: TextLabel
local respawnKiller: TextLabel
local respawnKillerShadow: TextLabel
local respawnDetail: TextLabel
local respawnHeadshot: Frame
local respawnTip: TextLabel
local deathGrade: ColorCorrectionEffect
local resultRoot: Frame
local resultVeil: Frame
local resultContent: Frame
local resultMeBand: Frame
local resultName: TextLabel
local resultNameShadow: TextLabel
local resultLabel: TextLabel
local resultRows: Frame
local resultCredits: Frame
local resultCreditsAmount: { TextLabel }
local resultNext: Frame
local resultNextName: { TextLabel }
-- Vote de la map suivante (#721), à la place de « PROCHAINE MAP » quand la manche se termine avec un vote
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
-- joueur (HUDRules.hudHidden). La bande de fin de manche suit la même règle et passe sous la série quand elle est là.
local function applyStreakVisible()
	if streakRow then
		local hud = HUDState.get()
		local free = not HUDRules.roundTimerOverMenu(hud) and not HUDRules.hudHidden(hud)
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

-- Cette méthode permet de poser les cinq cellules d'une ligne du classement (rang, joueur, K, M, K/M) lorsqu'un en-tête
-- ou un joueur est ajouté ; `fonts` et `colors` donnent l'aspect de chaque cellule.
local function fillColumns(row: GuiObject, values: { string }, fonts: { Font }, colors: { Color3 }, size: number)
	UIKit.text({
		Text = values[1],
		FontFace = fonts[1],
		TextSize = size + 4,
		TextColor3 = colors[1],
		TextXAlignment = Enum.TextXAlignment.Right,
		Size = UDim2.new(0, COL_RANK, 1, 0),
		Parent = row,
	})
	UIKit.text({
		Text = values[2],
		RichText = true, -- préfixe BOT atténué devant le nom d'un bot
		FontFace = fonts[2],
		TextSize = size,
		TextColor3 = colors[2],
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(COL_NAME, 0),
		Size = UDim2.new(1, -(COL_NAME + COL_STATS[1] + COL_STATS[2] + COL_STATS[3]), 1, 0),
		Parent = row,
	})
	local right = 0
	for i = 5, 3, -1 do
		local width = COL_STATS[i - 2]
		UIKit.text({
			Text = values[i],
			FontFace = fonts[i],
			TextSize = size + 2,
			TextColor3 = colors[i],
			TextXAlignment = Enum.TextXAlignment.Right,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -right, 0, 0),
			Size = UDim2.new(0, width, 1, 0),
			Parent = row,
		})
		right += width
	end
end

-- Cette méthode permet de poser les en-têtes de colonnes (# JOUEUR KILLS MORTS K/M, atténués, mêmes mots que la fiche
-- de statistiques, #308) lorsque le classement ou l'écran de fin est construit.
local function columnHeaders(parent: GuiObject, y: number)
	local columns = UIKit.frame({
		Name = "Columns",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, y),
		Size = UDim2.new(1, 0, 0, LB_ROW - 2),
		Parent = parent,
	})
	local m = C.Muted
	local h = F.DisplayMedium
	fillColumns(columns, { "#", "JOUEUR", "KILLS", "MORTS", "K/M" }, { h, h, h, h, h }, { m, m, m, m, m }, 16)
end

-- Cette méthode permet de construire le classement (voile sombre central sans panneau, titre sur un filet ambre,
-- en-têtes, liste) lorsque le HUD est initialisé.
local function buildLeaderboard(root: Frame)
	leaderboard = UIKit.create("Frame", {
		Name = "Leaderboard",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		Parent = root,
	})
	local veil = UIKit.frame({
		Name = "Veil",
		BackgroundColor3 = C.Scrim,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.new(0, LB_WIDTH + LB_VEIL_EXTRA, 1, 0),
		Parent = leaderboard,
	})
	UIKit.create("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.3, LB_VEIL_TRANSPARENCY),
			NumberSequenceKeypoint.new(0.7, LB_VEIL_TRANSPARENCY),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Parent = veil,
	})

	local holder = UIKit.frame({
		Name = "Board",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, LB_TOP),
		Size = UDim2.new(0, LB_WIDTH, 1, -LB_TOP),
		Parent = leaderboard,
	})
	local head = UIKit.frame({
		Name = "Title",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(LB_WIDTH, 60),
		Parent = holder,
	})
	shadowedText(head, {
		Name = "Title",
		Text = "CLASSEMENT",
		FontFace = F.Display,
		TextSize = 46,
		TextColor3 = C.Bone,
		Size = UDim2.fromOffset(400, 52),
	}, 3) -- à 5 px, l'ombre se lisait comme un second titre (#308)
	UIKit.frame({
		Name = "Rule",
		BackgroundColor3 = C.Accent,
		Position = UDim2.fromOffset(0, LB_RULE_Y),
		Size = UDim2.fromOffset(LB_WIDTH, 3),
		Parent = holder,
	})

	columnHeaders(holder, LB_RULE_Y + 4)

	leaderboardList = UIKit.frame({
		Name = "Rows",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, LB_RULE_Y + 4 + LB_ROW),
		Size = UDim2.new(1, 0, 1, -(LB_RULE_Y + 4 + LB_ROW)),
		Parent = holder,
	})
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

-- Cette méthode permet de construire l'écran de mort (fondu sombre en bas au centre, « ÉLIMINÉ » en rouge d'impact,
-- compte à rebours en chiffres os à ombre, libellé ambré) lorsque le HUD est initialisé ; la scène reste visible, désaturée.
local function buildRespawnOverlay(root: Frame)
	respawnRoot = UIKit.frame({
		Name = "Respawn",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = root,
	})
	respawnScrim = UIKit.cornerScrim(respawnRoot, "Bottom", RESPAWN_SCRIM_SIZE, 1)
	-- Fondu agrandi, montré à la place du premier quand un conseil est affiché (#291)
	respawnTipScrim = UIKit.cornerScrim(respawnRoot, "Bottom", RESPAWN_TIP_SCRIM_SIZE, 1)
	respawnTipScrim.Visible = false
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
		Text = "ÉLIMINÉ",
		FontFace = F.Display,
		TextSize = 30,
		TextColor3 = C.HitRed,
		TextXAlignment = centered,
		Size = UDim2.new(1, 0, 0, 36),
	}, 3)
	-- Qui m'a tué (#102) : nom du tueur en os, arme et tir à la tête en ambre ; « CHUTE » sans tueur
	respawnKiller, respawnKillerShadow = shadowedText(respawnPanel, {
		Name = "Killer",
		Text = "",
		FontFace = F.Display,
		TextSize = 30,
		TextColor3 = C.Bone,
		TextXAlignment = centered,
		Position = UDim2.fromOffset(0, 36),
		Size = UDim2.new(1, 0, 0, 34),
	}, 3)
	-- Arme puis icône du tir à la tête (#365, à la place du mot « TÊTE »), centrées ensemble
	local detailRow = UIKit.frame({
		Name = "Detail",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 68),
		Size = UDim2.new(1, 0, 0, 20),
		Parent = respawnPanel,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 4),
		Parent = detailRow,
	})
	respawnDetail = UIKit.text({
		Name = "Text",
		Text = "",
		FontFace = F.DisplayMedium,
		TextSize = UITheme.TextSize.Min,
		TextColor3 = C.Accent,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		LayoutOrder = 1,
		Parent = detailRow,
	})
	respawnHeadshot = UIKit.headshotIcon(detailRow, RESPAWN_HEADSHOT_SIZE, 1, { LayoutOrder = 2, Visible = false })
	-- Chiffre et ombre dans un cadre commun : la pulsation les agrandit ensemble
	local count = UIKit.frame({
		Name = "Count",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 86),
		Size = UDim2.new(1, 0, 0, 84),
		Parent = respawnPanel,
	})
	respawnCountScale = UIKit.create("UIScale", { Parent = count })
	respawnCount, respawnCountShadow = shadowedText(count, {
		Name = "Count",
		Text = "3",
		FontFace = F.Display,
		TextSize = 80,
		TextColor3 = C.Bone,
		TextXAlignment = centered,
		Size = UDim2.fromScale(1, 1),
	}, 4)
	respawnLabel = UIKit.text({
		Name = "Label",
		Text = "RÉAPPARITION",
		FontFace = F.DisplayMedium,
		TextSize = UITheme.TextSize.Min,
		TextColor3 = C.Accent,
		TextXAlignment = centered,
		Position = UDim2.fromOffset(0, 170),
		Size = UDim2.new(1, 0, 0, 20),
		Parent = respawnPanel,
	})
	-- Conseil d'un débutant (#291) : thème en ambre puis phrase en os, texte courant (Oswald regular) ; masqué sinon
	respawnTip = UIKit.text({
		Name = "Tip",
		Text = "",
		RichText = true,
		Visible = false,
		FontFace = F.DisplayText,
		TextSize = RESPAWN_TIP_SIZE,
		TextColor3 = C.Bone,
		TextXAlignment = centered,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, RESPAWN_HEIGHT + RESPAWN_TIP_GAP),
		Size = UDim2.fromOffset(RESPAWN_TIP_WIDTH, RESPAWN_TIP_HEIGHT),
		Parent = respawnPanel,
	})
end

-- Cette méthode permet d'écrire le titre, le nom et le détail de l'écran de mort lorsqu'ils changent (titre et nom
-- doublés de leur ombre).
local function setRespawnLines(title: string, killer: string, detail: string, headshot: boolean?)
	Locale.apply(respawnTitle, title)
	Locale.apply(respawnTitleShadow, title)
	respawnKiller.Text = killer
	respawnKillerShadow.Text = killer
	Locale.apply(respawnDetail, detail)
	respawnHeadshot.Visible = headshot == true
end

-- Cette méthode permet d'afficher le nouveau chiffre du compte à rebours avec une pulsation lorsqu'une seconde passe.
local function popCount(value: number)
	local text = tostring(value)
	respawnCount.Text = text
	respawnCountShadow.Text = text
	respawnCount.TextTransparency = 1
	respawnCountShadow.TextTransparency = 1
	respawnCountScale.Scale = 1.4
	UIKit.tween(respawnCount, Motion.Pop, { TextTransparency = 0 })
	UIKit.tween(respawnCountShadow, Motion.Pop, { TextTransparency = 0.35 })
	UIKit.tween(respawnCountScale, Motion.Pop, { Scale = 1 })
end

-- ── Fin de round ───────────────────────────────────────────────────────────────

-- Cette méthode permet de construire l'écran de fin de round (voile central qui s'efface vers les côtés, libellé ambré,
-- nom du vainqueur en os géant sur un filet ambre, bande rouge d'impact si c'est le joueur, puis podium en lignes du
-- classement) lorsque le HUD est initialisé.
local function buildResultBanner(root: Frame)
	resultRoot = UIKit.frame({
		Name = "Result",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = root,
	})
	resultVeil = UIKit.frame({
		Name = "Veil",
		BackgroundColor3 = C.Scrim,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.new(0, RESULT_WIDTH + LB_VEIL_EXTRA, 1, 0),
		Parent = resultRoot,
	})
	UIKit.create("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.3, RESULT_VEIL_TRANSPARENCY),
			NumberSequenceKeypoint.new(0.7, RESULT_VEIL_TRANSPARENCY),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Parent = resultVeil,
	})
	resultContent = UIKit.create("Frame", {
		Name = "Content",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(RESULT_WIDTH, RESULT_HEIGHT),
		Parent = resultRoot,
	})
	local centered = Enum.TextXAlignment.Center
	UIKit.text({
		Name = "Over",
		Text = "ROUND TERMINÉ",
		FontFace = F.DisplayMedium,
		TextSize = 16,
		TextColor3 = C.Accent,
		TextXAlignment = centered,
		Size = UDim2.new(1, 0, 0, 20),
		Parent = resultContent,
	})
	-- Bande rouge d'impact derrière le nom quand le joueur gagne, comme sa ligne du classement
	resultMeBand = UIKit.frame({
		Name = "MeBand",
		BackgroundColor3 = C.HitRed,
		BackgroundTransparency = 0.2,
		Position = UDim2.fromOffset(0, 34),
		Size = UDim2.new(1, 0, 0, 82),
		Visible = false,
		Parent = resultContent,
	})
	UIKit.create("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.25, 0.2),
			NumberSequenceKeypoint.new(0.75, 0.2),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Parent = resultMeBand,
	})
	resultName, resultNameShadow = shadowedText(resultContent, {
		Name = "Winner",
		Text = "",
		FontFace = F.Display,
		TextSize = 72,
		TextColor3 = C.Bone,
		TextXAlignment = centered,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(0, 32),
		Size = UDim2.new(1, 0, 0, 84),
		ZIndex = 2,
	}, 5)
	resultNameShadow.ZIndex = 2
	UIKit.frame({
		Name = "Rule",
		BackgroundColor3 = C.Accent,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 128),
		Size = UDim2.fromOffset(RESULT_RULE_WIDTH, 3),
		Parent = resultContent,
	})
	resultLabel = UIKit.text({
		Name = "Wins",
		Text = "",
		FontFace = F.DisplayMedium,
		TextSize = 22,
		TextColor3 = C.Bone,
		TextXAlignment = centered,
		Position = UDim2.fromOffset(0, 140),
		Size = UDim2.new(1, 0, 0, 28),
		Parent = resultContent,
	})
	-- Podium et ligne du joueur (#295) : colonnes et lignes du classement de Tab, à sa largeur
	local board = UIKit.frame({
		Name = "Board",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, RESULT_BOARD_TOP),
		Size = UDim2.new(0, LB_WIDTH, 1, -RESULT_BOARD_TOP),
		Parent = resultContent,
	})
	columnHeaders(board, 0)
	resultRows = UIKit.frame({
		Name = "Rows",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, LB_ROW),
		Size = UDim2.new(1, 0, 1, -LB_ROW),
		Parent = board,
	})
	-- Dollars de la manche (#394, #736) : placés par showResult sous la dernière ligne
	resultCredits = UIKit.frame({
		Name = "Dollars",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, RESULT_CREDITS_HEIGHT),
		Visible = false,
		Parent = resultContent,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 10),
		Parent = resultCredits,
	})
	local amountBox = UIKit.frame({
		Name = "Amount",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, RESULT_CREDITS_SIZE + 4),
		LayoutOrder = 1,
		Parent = resultCredits,
	})
	local amountText, amountShadow = shadowedText(amountBox, {
		Name = "Value",
		FontFace = F.Display,
		TextSize = RESULT_CREDITS_SIZE,
		TextColor3 = C.Bone,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		ZIndex = 2,
	}, 2)
	resultCreditsAmount = { amountText, amountShadow }
	UIKit.dollarIcon(resultCredits, RESULT_DOLLAR_ICON_SIZE, { LayoutOrder = 2 })
	-- Map du round suivant (#594) : placée par showResult sous les gains
	resultNext = UIKit.frame({
		Name = "NextMap",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, RESULT_NEXT_HEIGHT),
		Visible = false,
		Parent = resultContent,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 12),
		Parent = resultNext,
	})
	local nextLabelBox = UIKit.frame({
		Name = "Label",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 20),
		LayoutOrder = 1,
		Parent = resultNext,
	})
	UIKit.accentLabel(nextLabelBox, {
		Name = "Value",
		Text = "PROCHAINE MAP",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
	})
	local nextNameBox = UIKit.frame({
		Name = "Name",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, RESULT_NEXT_SIZE + 2),
		LayoutOrder = 2,
		Parent = resultNext,
	})
	local nextText, nextShadow = shadowedText(nextNameBox, {
		Name = "Value",
		FontFace = F.Display,
		TextSize = RESULT_NEXT_SIZE,
		TextColor3 = C.Bone,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		ZIndex = 2,
	}, 2)
	resultNextName = { nextText, nextShadow }
	-- Vote de la map suivante (#721) : placé par showResult sous les crédits, à la place de « PROCHAINE MAP »
	resultVote = MapVotePanel.build(resultContent, RESULT_WIDTH)
end

-- Cette méthode permet de construire le nom de la map affiché à l'arrivée sur une nouvelle map (#594) lorsque le HUD est
-- initialisé : « MAP » en ambre, filet ambre, nom en os géant, sous le timer ; masqué au repos.
local function buildMapTitle(root: Frame)
	mapTitle = UIKit.frame({
		Name = "MapTitle",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, MAP_TITLE_TOP),
		Size = UDim2.fromOffset(MAP_TITLE_WIDTH, 34 + MAP_TITLE_SIZE),
		Visible = false,
		Parent = root,
	})
	UIKit.accentLabel(mapTitle, {
		Name = "Over",
		Text = "MAP",
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, 20),
	})
	UIKit.frame({
		Name = "Rule",
		BackgroundColor3 = C.Accent,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 26),
		Size = UDim2.fromOffset(160, 3),
		Parent = mapTitle,
	})
	local nameText, nameShadow = shadowedText(mapTitle, {
		Name = "MapName",
		Text = "",
		FontFace = F.Display,
		TextSize = MAP_TITLE_SIZE,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, 32),
		Size = UDim2.new(1, 0, 0, MAP_TITLE_SIZE + 4),
		ZIndex = 2,
	}, 4)
	mapTitleName = { nameText, nameShadow }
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
	for _, label in resultCreditsAmount do
		label.Text = "+" .. WalletRules.format(amount)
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
	timerLayer.Visible = not training and (overMenu or not HUDRules.hudHidden(hud))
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
	buildLeaderboard(root)
	buildResultBanner(root)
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
		if resultShown then
			resultRoot.Visible = true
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

-- Cette méthode permet de composer le nom d'une ligne du classement lorsqu'il est reconstruit : « (toi) » pour le joueur
-- local, préfixe BOT atténué pour un bot (décision 5 de #133) ; le nom est échappé pour le RichText.
local function scoreName(score: Score, isMe: boolean): string
	local name = HUDRules.escapeRichText(score.name)
	if isMe then
		return name .. "  " .. Locale.t("(toi)")
	end
	if score.isBot then
		return paint(C.Muted, ParticipantRules.BOT_PREFIX) .. " " .. name
	end
	return name
end

-- Cette méthode permet de poser une ligne du classement (rang, nom, K, M, K/M ; bande rouge d'impact pour le joueur local,
-- rang ambré pour le premier si `leader`) lorsque le classement de Tab ou l'écran de fin est reconstruit ; `y` en px.
local function scoreRow(parent: GuiObject, rank: number, score: Score, isMe: boolean, y: number, leader: boolean): Frame
	local row = UIKit.frame({
		Name = "Row" .. rank,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, y),
		Size = UDim2.new(1, 0, 0, LB_ROW),
		Parent = parent,
	})
	if isMe then
		-- Bande droite, pas penchée : une ligne en biais se lit mal en face des colonnes
		local band = UIKit.frame({
			Name = "MeBand",
			BackgroundColor3 = C.HitRed,
			BackgroundTransparency = 0.2,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, -16, 0.5, 0),
			Size = UDim2.new(1, 32, 0, LB_ROW - 6),
			Parent = row,
		})
		UIKit.create("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(0.75, 0.35),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Parent = band,
		})
	end
	local content = UIKit.frame({
		Name = "Content",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Parent = row,
	})
	local statColor = isMe and C.Bone or C.Muted
	fillColumns(content, {
		tostring(rank),
		scoreName(score, isMe),
		tostring(score.kills),
		tostring(score.deaths),
		HUDRules.formatKD(score.kills, score.deaths),
	}, { F.Display, isMe and F.Display or F.DisplayMedium, F.Display, F.DisplayMedium, F.DisplayMedium }, {
		(leader and rank == 1) and C.Accent or statColor,
		isMe and C.Bone or C.Text,
		C.Bone,
		statColor,
		statColor,
	}, 20)
	return row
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

-- Cette méthode permet de reconstruire les lignes du classement d'après les derniers scores lorsqu'il s'ouvre (Tab)
-- ou qu'il est déjà affiché quand les scores changent ; fermé, il attend son ouverture (#606).
function rebuildLeaderboard()
	leaderboardDirty = false
	for _, child in leaderboardList:GetChildren() do
		child:Destroy()
	end
	if not lastSorted then
		return
	end
	local localName = Players.LocalPlayer.Name
	for i, score in lastSorted do
		local isMe = not score.isBot and score.name == localName
		local row = scoreRow(leaderboardList, i, score, isMe, (i - 1) * LB_ROW, true)
		row:SetAttribute("Order", i)
	end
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

function RoundHUD.showRespawning(delaySeconds: number)
	if not respawnRoot then
		return
	end
	respawnRoot.Visible = true
	for _, scrim in { respawnScrim, respawnTipScrim } do
		scrim.ImageTransparency = 1
		UIKit.tween(scrim, Motion.Enter, { ImageTransparency = RESPAWN_SCRIM_TRANSPARENCY })
	end
	Locale.apply(respawnLabel, "RÉAPPARITION")
	setRespawnLines("ÉLIMINÉ", "", "")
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
				Locale.apply(respawnLabel, "RÉAPPARITION…")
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
-- « ÉLIMINÉ PAR », nom du tueur, arme et icône du tir à la tête ; sans tueur, « ÉLIMINÉ » et « CHUTE ».
function RoundHUD.setDeathInfo(killer: string?, weapon: string?, headshot: boolean)
	if not respawnTitle then
		return
	end
	if killer then
		local detail, showHeadshot = HUDRules.killDetail(killer, weapon, headshot)
		setRespawnLines("ÉLIMINÉ PAR", string.upper(killer), detail, showHeadshot)
	else
		setRespawnLines("ÉLIMINÉ", (HUDRules.killDetail(nil, weapon, headshot)), "")
	end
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
-- débutant, ses réglages ou ses touches changent (#291) : le bloc remonte de la hauteur du conseil, le fondu s'agrandit.
function RoundHUD.setTip(tip: { topic: string, text: string, args: { [string]: any }? }?)
	if not respawnTip then
		return
	end
	lastTip = tip
	local text = if tip
		then paint(C.Accent, Locale.t("{topic} :", { topic = HUDRules.escapeRichText(Locale.t(tip.topic)) }))
			.. " "
			.. HUDRules.escapeRichText(tipText(tip.text, tip.args))
		else ""
	-- Réglage sans rapport changé (curseur glissé) : rien à redessiner
	if text == respawnTip.Text and respawnTip.Visible == (tip ~= nil) then
		return
	end
	respawnTip.Text = text
	respawnTip.Visible = tip ~= nil
	respawnTipScrim.Visible = tip ~= nil
	respawnScrim.Visible = tip == nil
	local extra = if tip then RESPAWN_TIP_GAP + RESPAWN_TIP_HEIGHT else 0
	respawnPanel.Size = UDim2.fromOffset(RESPAWN_WIDTH, RESPAWN_HEIGHT + extra)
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

-- Cette méthode permet d'afficher l'écran de fin de manche lorsque RoundResult arrive (#295) : vainqueur (ou « ÉGALITÉ »,
-- « AUCUN VAINQUEUR »), podium et ligne du joueur hors podium ; Tab encore maintenu garde le classement jusqu'au relâchement.
-- Avec un vote de map (#721, `vote`), ses vignettes remplacent « PROCHAINE MAP » ; `onPick` envoie le vote du joueur.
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
	Locale.apply(resultName, view.title)
	Locale.apply(resultNameShadow, view.title)
	resultMeBand.Visible = view.meWins
	Locale.apply(resultLabel, view.subtitle)

	for _, child in resultRows:GetChildren() do
		child:Destroy()
	end
	for i, row in view.podium do
		scoreRow(resultRows, row.rank, row.score, row.isMe, (i - 1) * LB_ROW, view.hasWinner)
	end
	local boardBottom = RESULT_BOARD_TOP + LB_ROW + #view.podium * LB_ROW
	if view.me then
		scoreRow(resultRows, view.me.rank, view.me.score, true, #view.podium * LB_ROW + RESULT_ME_GAP, false)
		boardBottom += RESULT_ME_GAP + LB_ROW
	end
	resultCredits.Position = UDim2.fromOffset(0, boardBottom + RESULT_CREDITS_GAP)
	paintCredits()
	-- Map du round suivant, sous les crédits : vote (#721), sinon son nom (#594), absent si la map ne change pas.
	-- Hauteur du contenu ajustée à ce qui est montré (le bandeau reste centré)
	local nextTop = boardBottom + RESULT_CREDITS_GAP + RESULT_CREDITS_HEIGHT + RESULT_NEXT_GAP
	local nextName = if vote then nil else HUDRules.nextMapName(MapSelection.nextName(), MapSelection.currentName())
	resultNext.Visible = nextName ~= nil
	resultNext.Position = UDim2.fromOffset(0, nextTop)
	for _, label in resultNextName do
		label.Text = nextName or ""
	end
	local contentHeight = nextTop + RESULT_NEXT_HEIGHT
	if resultVote then
		if vote and onPick then
			resultVote.root.Position = UDim2.fromOffset(0, nextTop)
			MapVotePanel.open(resultVote, vote, onPick)
			contentHeight = nextTop + MapVotePanel.HEIGHT
		else
			MapVotePanel.hide(resultVote)
		end
	end
	resultContent.Size = UDim2.fromOffset(RESULT_WIDTH, math.max(contentHeight, RESULT_HEIGHT))

	resultShown = true
	resultRoot.Visible = not tabHeld
	resultVeil.BackgroundTransparency = 1
	UIKit.tween(resultVeil, Motion.Enter, { BackgroundTransparency = 0 })
	UIKit.reveal(resultContent, 0.15, 16)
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
	if resultRoot then
		resultRoot.Visible = false
	end
	if resultVote then
		MapVotePanel.hide(resultVote)
	end
end

-- Repère des scores, posé après toutes les fonctions du module (une instruction entre elles les cache au typage)
timedScores = PerfMarkers.wrap("kill : scores", applyScores)

-- Langue changée : classement et conseil, composés en RichText, sont recomposés dans la nouvelle langue
Locale.onChanged(function()
	if lastScores then
		RoundHUD.updateScores(lastScores)
	end
	if lastTip and respawnTip and respawnTip.Visible then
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
