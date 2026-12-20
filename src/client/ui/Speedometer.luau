-- Speedometer : vitesse horizontale en studs/s, en bas à gauche, charte « Podium » (maquette G-HUD, docs/ui.md « HUD en
-- partie (charte Podium) ») : chiffre blanc Oswald 87 droit à ombre douce, « U/S » à sa suite, six segments inclinés
-- dessous, allumés en jaune à mesure que la vitesse monte (HUDRules.speedSegments). Cotes de la maquette 1080p, racine
-- de bord du HUD (échelle de l'écran x Échelle du HUD). Au-dessus de la colonne du menu en partie ouvert sur son
-- accueil (HUDRules.speedOverMenu, maquette L-Pause). Rien n'est construit après init : une vitesse ne change qu'un
-- texte et, au plus, la couleur d'un segment.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local UIKit = require(script.Parent.UIKit)
local HUDRules = require(script.Parent.HUDRules)
local HUDState = require(script.Parent.HUDState)

local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts

-- Cotes de la maquette (px à 1080p, G-HUD.html) : bloc à 48 px du bord gauche et 42 du bas ; chiffre Oswald 87
-- (interligne 0,9), « U/S » Oswald 600 22 à 12 px, 9 px, puis 6 segments de 45 x 10 inclinés de 20°, 6 px d'écart
local LEFT = 48
local BOTTOM = 42
local NUMBER_CSS = 87
local NUMBER_HEIGHT = 78 -- 87 x 0,9
local NUMBER_WIDTH = 260 -- place de quatre chiffres, alignés à gauche comme la maquette
local UNIT_CSS = 22
local UNIT_GAP = 12
-- Bas du cadre de « U/S » remonté de l'écart entre les jambages des deux tailles : lignes de base alignées (mesuré
-- dans Studio, Oswald : jambage ≈ 0,2 em)
local UNIT_BOTTOM = NUMBER_HEIGHT - math.floor(0.2 * 1.45 * (NUMBER_CSS - UNIT_CSS) + 0.5)
local SHADOW_OFFSET = 3 -- ombre portée de la maquette (0 3px 12px noir à 60 %), sans flou dans Roblox
local SHADOW_TRANSPARENCY = 0.55
local SEGMENT = Vector2.new(45, 10)
local SEGMENT_GAP = 6
local SEGMENT_PAD = 6
local SEGMENT_ANGLE = 20
local SEGMENT_GAP_Y = 9
local SEGMENT_OFF = 0.7 -- blanc à 30 %
local MENU_ORDER = 4 -- au-dessus du voile (2) et de la page (3) du menu en partie

local Speedometer = {}

local gui: ScreenGui?
local speedLabel: TextLabel
local shadowLabel: TextLabel
local unitLabel: TextLabel
local unitShadow: TextLabel
local segments: { Frame } = {}
local litCount = -1
local lastShown = -1
local visible = false -- piloté par GameStateController ; init() peut arriver après le premier setVisible
local hidden = false -- HUD masqué par le joueur (HUDRules.hudHidden), posé par GameStateController

-- Cette méthode permet de poser un texte du compteur et son ombre décalée vers le bas lorsque le compteur est construit.
local function shadowed(parent: GuiObject, props: { [string]: any }): (TextLabel, TextLabel)
	props.Parent = parent
	props.ZIndex = 2
	local label = UIKit.podiumText(props)
	local shadowProps = table.clone(props)
	shadowProps.Name = props.Name .. "Shadow"
	shadowProps.TextColor3 = PC.Ink
	shadowProps.TextTransparency = SHADOW_TRANSPARENCY
	shadowProps.Position = props.Position + UDim2.fromOffset(0, SHADOW_OFFSET)
	shadowProps.ZIndex = 1
	return label, UIKit.podiumText(shadowProps)
end

-- Cette méthode permet de placer « U/S » juste après le chiffre lorsque sa largeur change (nombre de chiffres).
local function placeUnit()
	-- Largeur du texte en px de maquette : son rapport à la largeur de la case, mesurées toutes deux à l'écran
	local box = speedLabel.AbsoluteSize.X
	if box <= 0 then
		return
	end
	local x = speedLabel.TextBounds.X / (box / NUMBER_WIDTH) + UNIT_GAP
	unitLabel.Position = UDim2.fromOffset(x, UNIT_BOTTOM)
	unitShadow.Position = UDim2.fromOffset(x, UNIT_BOTTOM + SHADOW_OFFSET)
end

-- Cette méthode permet d'allumer les `count` premiers segments en jaune lorsque la vitesse en change le nombre.
local function paintSegments(count: number)
	if count == litCount then
		return
	end
	litCount = count
	for i, fill in segments do
		fill.BackgroundColor3 = if i <= count then PC.Signal else PC.Text
		fill.BackgroundTransparency = if i <= count then 0 else SEGMENT_OFF
	end
end

-- Cette méthode permet d'appliquer la visibilité (HUD de jeu, HUD masqué) et le passage au-dessus du menu en partie
-- lorsque l'un d'eux change.
local function apply()
	if not gui then
		return
	end
	gui.Enabled = visible and not hidden
	gui.DisplayOrder = if HUDRules.speedOverMenu(HUDState.get()) then MENU_ORDER else 0
end

-- Cette méthode permet de construire le compteur (chiffre, unité, segments) une fois, lorsque le joueur apparaît pour
-- la première fois.
function Speedometer.init()
	if gui then
		return
	end
	local screenGui = UIKit.create("ScreenGui", {
		Name = "Speedometer",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	gui = screenGui
	local root = UIKit.scaledRoot(screenGui, true, true)

	local holder = UIKit.frame({
		Name = "Holder",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, LEFT, 1, -BOTTOM),
		Size = UDim2.fromOffset(NUMBER_WIDTH, NUMBER_HEIGHT + SEGMENT_GAP_Y + SEGMENT.Y),
		Parent = root,
	})
	speedLabel, shadowLabel = shadowed(holder, {
		Name = "SpeedValue",
		Text = "0",
		css = NUMBER_CSS,
		kind = "display",
		TextYAlignment = Enum.TextYAlignment.Bottom,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromOffset(NUMBER_WIDTH, NUMBER_HEIGHT),
	})
	-- « U/S » sur la ligne de base du chiffre : bas de son cadre au bas du cadre du chiffre
	unitLabel, unitShadow = shadowed(holder, {
		Name = "Unit",
		Text = "U/S",
		css = UNIT_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		TextYAlignment = Enum.TextYAlignment.Bottom,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromOffset(0, UNIT_BOTTOM),
		Size = UDim2.fromOffset(60, 30),
	})
	unitLabel.AnchorPoint = Vector2.new(0, 1)
	unitShadow.AnchorPoint = Vector2.new(0, 1)
	speedLabel:GetPropertyChangedSignal("TextBounds"):Connect(placeUnit)
	speedLabel:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeUnit)
	task.defer(placeUnit)

	for i = 1, HUDRules.SPEED_SEGMENTS do
		local _, fill = UIKit.slant({
			Name = "Segment" .. i,
			Color = PC.Text,
			Transparency = SEGMENT_OFF,
			Angle = SEGMENT_ANGLE,
			Position = UDim2.fromOffset(
				SEGMENT_PAD + (i - 1) * (SEGMENT.X + SEGMENT_GAP),
				NUMBER_HEIGHT + SEGMENT_GAP_Y
			),
			Size = UDim2.fromOffset(SEGMENT.X, SEGMENT.Y),
			Parent = holder,
		})
		segments[i] = fill
	end
	paintSegments(0)

	HUDState.onChanged(apply)
	apply()
	Players.LocalPlayer.CharacterRemoving:Connect(function()
		Speedometer.update(0)
	end)
end

-- Cette méthode permet d'afficher ou de masquer le compteur lorsque le HUD de jeu change de visibilité ;
-- la valeur est mémorisée pour le ScreenGui créé plus tard au premier spawn.
function Speedometer.setVisible(show: boolean)
	visible = show
	apply()
end

-- Cette méthode permet de masquer le compteur, ou de le rendre à sa visibilité, lorsque le joueur masque ou montre le
-- HUD de partie (touche `hudKey`).
function Speedometer.setHidden(isHidden: boolean)
	hidden = isHidden
	apply()
end

-- Cette méthode permet d'afficher la vitesse lorsque le mouvement la donne (chaque image) : rien ne change tant que la
-- valeur entière et le nombre de segments restent les mêmes.
function Speedometer.update(speed: number)
	if not gui then
		return
	end
	local shown = math.floor(speed)
	if shown == lastShown then
		return
	end
	lastShown = shown
	local text = string.format("%d", shown)
	speedLabel.Text = text
	shadowLabel.Text = text
	-- Segments sur la valeur affichée : « 0 » n'allume rien
	paintSegments(HUDRules.speedSegments(shown))
end

return Speedometer
