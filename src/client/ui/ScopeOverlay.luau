-- Lunette des armes à scope, charte « Podium » (maquette Q-Lunette, docs/ui.md « HUD en partie (charte Podium) »),
-- dessinée sans image pour rester nette à toutes les résolutions : un cercle transparent de 960 px de diamètre (cotes
-- 1080p, échelle de l'écran) dont le contour noir couvre le reste de l'écran, deux fils noirs et un point central jaune.
-- En bas à droite, à la place de la barre d'armes, la pastille « AWP · LUNETTE ×n » (niveau de zoom, HUDRules.scopeLabel),
-- à l'Échelle du HUD. Chrono, vitesse et kill feed restent affichés par-dessus (DisplayOrder plus haut).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Locale"))
local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local HUDRules = require(script.Parent.HUDRules)
local HUDState = require(script.Parent.HUDState)
local UIKit = require(script.Parent.UIKit)

local PC = UITheme.Podium.Colors

-- Cotes de la maquette (px à 1080p, Q-Lunette.html)
local DIAMETER = 960
local MASK_COLOR = Color3.new(0, 0, 0)
-- Le contour part du bord du cercle : 4096 px couvrent aussi les coins d'un écran 8K ultra-large.
local MASK_THICKNESS = 4096
local THREAD = 3
local THREAD_TRANSPARENCY = 0.15 -- noir à 85 %
local DOT_SIZE = 12
-- Pastille : à 42 px du bord droit et du bas, 51 px de haut, 21 px de marge, filet jaune de 6 px, Oswald 700 22
local PILL_MARGIN = 42
local PILL_HEIGHT = 51
local PILL_PAD = 21
local PILL_BORDER = 6
local PILL_INK = 0.2
local PILL_CSS = 22

local ScopeOverlay = {}

local gui: ScreenGui?
local pill: Frame
local pillLabel: TextLabel
local shown = false

-- Cette méthode permet de montrer la pastille avec la lunette, sauf HUD masqué par le joueur, lorsque l'un des deux
-- change.
local function applyPill()
	if pill then
		pill.Visible = shown and not HUDRules.hudHidden(HUDState.get())
	end
end

-- Cette méthode permet de construire la lunette une seule fois lorsqu'elle est affichée pour la première fois.
local function build(): ScreenGui
	local screenGui = UIKit.create("ScreenGui", {
		Name = "ScopeOverlay",
		Enabled = false,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ScreenInsets = Enum.ScreenInsets.None, -- centre exact de l'écran, celui de la caméra
		DisplayOrder = -1, -- sous le HUD et les menus
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	local root = UIKit.scaledRoot(screenGui, false, true)
	local lens = UIKit.frame({
		Name = "Lens",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(DIAMETER, DIAMETER),
		BackgroundTransparency = 1,
		Parent = root,
	})
	UIKit.create("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = lens })
	UIKit.stroke(lens, MASK_COLOR, MASK_THICKNESS)
	for _, vertical in { true, false } do
		UIKit.frame({
			Name = if vertical then "ThreadV" else "ThreadH",
			BackgroundColor3 = MASK_COLOR,
			BackgroundTransparency = THREAD_TRANSPARENCY,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = if vertical then UDim2.new(0, THREAD, 1, 0) else UDim2.new(1, 0, 0, THREAD),
			Parent = lens,
		})
	end
	UIKit.frame({
		Name = "Dot",
		BackgroundColor3 = PC.Signal,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(DOT_SIZE, DOT_SIZE),
		ZIndex = 2,
		Parent = lens,
	})

	-- Pastille, racine de bord du HUD (Échelle du HUD)
	local edge = UIKit.scaledRoot(screenGui, true, true)
	pill = UIKit.slant({
		Name = "ScopePill",
		Color = PC.Ink,
		Transparency = PILL_INK,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -PILL_MARGIN, 1, -PILL_MARGIN),
		Size = UDim2.fromOffset(300, PILL_HEIGHT),
		Parent = edge,
	})
	UIKit.slant({
		Name = "Border",
		Color = PC.Signal,
		Size = UDim2.fromOffset(PILL_BORDER, PILL_HEIGHT),
		ZIndex = 1,
		Parent = pill,
	})
	pillLabel = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = PILL_CSS,
		kind = "display",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, PILL_BORDER + PILL_PAD, 0.5, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, PILL_HEIGHT),
		ZIndex = 2,
		Parent = pill,
	})
	-- Cette méthode permet de caler la pastille sur son texte lorsqu'il change (arme, niveau, langue).
	local function fit()
		local units = pill.AbsoluteSize.Y / PILL_HEIGHT
		if units > 0 then
			pill.Size = UDim2.fromOffset(pillLabel.AbsoluteSize.X / units + PILL_BORDER + 2 * PILL_PAD, PILL_HEIGHT)
		end
	end
	pillLabel:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	HUDState.onChanged(applyPill)
	return screenGui
end

-- Cette méthode permet d'afficher ou de masquer la lunette lorsque le joueur change de niveau de zoom (`level` : 1 ou 2,
-- écrit dans la pastille avec l'arme en main).
function ScopeOverlay.setVisible(visible: boolean, level: number?)
	HUDState.setScoped(visible) -- la lunette a son propre réticule : le crosshair de la visée simplifiée s'efface
	if not gui then
		if not visible then
			return
		end
		gui = build()
	end
	shown = visible
	if visible then
		local character = Players.LocalPlayer.Character
		local tool = character and character:FindFirstChildOfClass("Tool")
		local template, args = HUDRules.scopeLabel(tool and tool.Name, level or 1)
		Locale.apply(pillLabel, template, args)
	end
	applyPill();
	(gui :: ScreenGui).Enabled = visible
end

return ScopeOverlay
