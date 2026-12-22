-- Niveau de compte dans la barre du menu (#728, charte Podium, docs/ui.md « Niveau de compte ») : bloc jaune incliné
-- « NIV. 12 » (Oswald, texte d'encre), puis à droite le titre du niveau (SURFEUR…) et une jauge fine de l'XP faite
-- dans ce niveau. Suit les attributs publiés par le serveur (LocalLevel) ; masqué tant que l'XP n'est pas chargée.
-- Quand la barre manque de place, seul le bloc « NIV. n » reste (#821).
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
local GAUGE_HEIGHT = 6
local COLUMN_MIN = 80 -- largeur minimale de la colonne (jauge lisible sous un titre court)
local GAUGE_GAP = 6
local GAUGE_EMPTY = 0.85 -- fond de la jauge : blanc à 15 %

export type Badge = {
	frame: Frame,
	paint: () -> (),
	widths: () -> (number, number),
	setCompact: (compact: boolean) -> (),
	changed: (callback: () -> ()) -> (),
}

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
		Size = UDim2.fromOffset(COLUMN_MIN, TITLE_HEIGHT + GAUGE_GAP + GAUGE_HEIGHT),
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
		TextWrapped = false,
		Size = UDim2.fromOffset(COLUMN_MIN, TITLE_HEIGHT),
		Parent = column,
	})
	local gauge = UIKit.frame({
		Name = "Gauge",
		BackgroundColor3 = PC.Text,
		BackgroundTransparency = GAUGE_EMPTY,
		Position = UDim2.fromOffset(0, TITLE_HEIGHT + GAUGE_GAP),
		Size = UDim2.new(1, 0, 0, GAUGE_HEIGHT),
		Parent = column,
	})
	local fill = UIKit.frame({
		Name = "Fill",
		BackgroundColor3 = PC.Signal,
		Size = UDim2.fromScale(0, 1),
		Parent = gauge,
	})

	local columnWidth = COLUMN_MIN
	local listeners: { () -> () } = {}
	local function notify()
		for _, callback in listeners do
			callback()
		end
	end
	-- Cette méthode permet de caler la colonne (titre et jauge) sur la largeur du titre lorsqu'il change ; la mesure est
	-- ramenée aux px de maquette (échelle du menu et réduction de la barre).
	local function fitColumn()
		local root = title:FindFirstAncestor("PodiumRoot")
		local scale = root and root:GetAttribute("Scale")
		local width = title.TextBounds.X / (if type(scale) == "number" and scale > 0 then scale else 1)
		local ancestor = title.Parent
		while ancestor and ancestor ~= root do
			local shrink = ancestor:GetAttribute("FitScale")
			if type(shrink) == "number" and shrink > 0 then
				width /= shrink
			end
			ancestor = ancestor.Parent
		end
		columnWidth = math.max(COLUMN_MIN, math.ceil(width))
		column.Size = UDim2.fromOffset(columnWidth, column.Size.Y.Offset)
		title.Size = UDim2.fromOffset(columnWidth, TITLE_HEIGHT)
		notify()
	end
	title:GetPropertyChangedSignal("TextBounds"):Connect(fitColumn)
	local podium = title:FindFirstAncestor("PodiumRoot")
	if podium then
		podium:GetAttributeChangedSignal("Scale"):Connect(function()
			task.defer(fitColumn)
		end)
	end
	task.defer(fitColumn)
	block:GetPropertyChangedSignal("Size"):Connect(notify)
	frame:GetPropertyChangedSignal("Visible"):Connect(notify)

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
	return {
		frame = frame,
		paint = paint,
		-- Cette méthode permet de donner les largeurs (px de maquette) complète et réduite au bloc, 0 sans XP,
		-- indépendamment de l'état appliqué.
		widths = function(): (number, number)
			if not frame.Visible then
				return 0, 0
			end
			local compact = block.Size.X.Offset
			return compact + GAP + columnWidth, compact
		end,
		-- Cette méthode permet de ne garder que le bloc « NIV. n » lorsque la barre manque de place.
		setCompact = function(compact: boolean)
			column.Visible = not compact
		end,
		-- Cette méthode permet de prévenir la barre lorsque les largeurs du niveau changent.
		changed = function(callback: () -> ())
			table.insert(listeners, callback)
		end,
	}
end

return LevelBadge
