-- Niveau de compte dans la barre du menu (#728, charte Podium, docs/ui.md « Niveau de compte ») : bloc jaune incliné
-- « NIV. 12 » (Oswald, texte d'encre), puis à droite le titre du niveau (SURFEUR…) et une jauge fine de l'XP faite
-- dans ce niveau. Suit les attributs publiés par le serveur (LocalLevel) ; masqué tant que l'XP n'est pas chargée.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local LevelRules = require(Shared:WaitForChild("LevelRules"))
local Locale = require(Shared:WaitForChild("Locale"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local LocalLevel = require(script.Parent.Parent.systems.inventory.LocalLevel)
local UIKit = require(script.Parent.UIKit)

local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts

local LevelBadge = {}

-- Cotes (px à 1080p), calées sur la rangée des monnaies de la barre (66 px de haut)
local ROW_HEIGHT = 66
local BLOCK_HEIGHT = 45
local BLOCK_PAD = 15
local BLOCK_CSS = 26
local GAP = 15
local TITLE_CSS = 20
local TITLE_HEIGHT = 24
local GAUGE_SIZE = Vector2.new(132, 6)
local GAUGE_GAP = 6
local GAUGE_EMPTY = 0.85 -- fond de la jauge : blanc à 15 %

export type Badge = { frame: Frame, paint: () -> () }

-- Cette méthode permet de poser le niveau de compte dans une rangée horizontale (barre du menu) lorsqu'elle se
-- construit, puis de le suivre ; renvoie le cadre et de quoi le repeindre.
function LevelBadge.build(parent: Instance, order: number): Badge
	local frame = UIKit.frame({
		Name = "Level",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, ROW_HEIGHT),
		LayoutOrder = order,
		Visible = false,
		Parent = parent,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, GAP),
		Parent = frame,
	})
	local block = UIKit.slant({
		Name = "Block",
		Color = PC.Signal,
		Size = UDim2.fromOffset(2 * BLOCK_PAD, BLOCK_HEIGHT),
		LayoutOrder = 1,
		Parent = frame,
	})
	local levelLabel = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = BLOCK_CSS,
		kind = "display",
		TextColor3 = PC.Ink,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, BLOCK_HEIGHT),
		ZIndex = 2,
		Parent = block,
	})
	UIKit.fitWidth(block, levelLabel, 2 * BLOCK_PAD)
	local column = UIKit.frame({
		Name = "Column",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(GAUGE_SIZE.X, TITLE_HEIGHT + GAUGE_GAP + GAUGE_SIZE.Y),
		LayoutOrder = 2,
		Parent = frame,
	})
	local title = UIKit.podiumText({
		Name = "Title",
		Text = "",
		css = TITLE_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		TextColor3 = PC.Text,
		Size = UDim2.fromOffset(GAUGE_SIZE.X, TITLE_HEIGHT),
		Parent = column,
	})
	local gauge = UIKit.frame({
		Name = "Gauge",
		BackgroundColor3 = PC.Text,
		BackgroundTransparency = GAUGE_EMPTY,
		Position = UDim2.fromOffset(0, TITLE_HEIGHT + GAUGE_GAP),
		Size = UDim2.fromOffset(GAUGE_SIZE.X, GAUGE_SIZE.Y),
		Parent = column,
	})
	local fill = UIKit.frame({
		Name = "Fill",
		BackgroundColor3 = PC.Signal,
		Size = UDim2.fromScale(0, 1),
		Parent = gauge,
	})

	-- Cette méthode permet de repeindre niveau, titre et jauge d'après l'XP publiée lorsqu'elle change ; masqué sans XP.
	local function paint()
		local xp = LocalLevel.xp()
		frame.Visible = xp ~= nil
		if xp == nil then
			return
		end
		local level, part = LevelRules.gauge(xp)
		Locale.apply(levelLabel, LevelRules.SHORT_LABEL, { n = level })
		Locale.apply(title, LevelRules.titleOf(level))
		fill.Size = UDim2.fromScale(part, 1)
	end
	LocalLevel.observe(paint)
	return { frame = frame, paint = paint }
end

return LevelBadge
