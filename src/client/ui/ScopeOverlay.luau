-- Lunette des armes à scope, charte « Podium » (maquette Q-Lunette, docs/ui.md « HUD en partie (charte Podium) »),
-- dessinée sans image pour rester nette à toutes les résolutions : un cercle transparent de 960 px de diamètre (cotes
-- 1080p, échelle de l'écran) dont le contour noir couvre le reste de l'écran, deux fils noirs et un point central jaune.
-- Seule la lunette reste à l'écran (décision de l'utilisateur, #792) : HUDState.scoped efface le reste du HUD
-- (HUDRules.hudMasked, hitmarkerVisible), la pastille « AWP · LUNETTE ×2 » de la maquette n'existe pas.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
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

local ScopeOverlay = {}

local gui: ScreenGui?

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
	return screenGui
end

-- Cette méthode permet d'afficher ou de masquer la lunette lorsque le joueur change de niveau de zoom ; l'état passe par
-- HUDState (crosshair et reste du HUD effacés tant qu'elle est affichée).
function ScopeOverlay.setVisible(visible: boolean)
	HUDState.setScoped(visible)
	if not gui then
		if not visible then
			return
		end
		gui = build()
	end
	(gui :: ScreenGui).Enabled = visible
end

return ScopeOverlay
