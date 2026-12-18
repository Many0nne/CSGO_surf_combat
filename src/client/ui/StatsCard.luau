-- Statistiques du joueur sur le grand bloc du lobby (charte « Podium », maquette E-Accueil, docs/ui.md « Lobby ») : une
-- case inclinée d'encre à 55 % par chiffre (Oswald 33) avec son libellé dessous (16 px), serrées à droite : KILLS,
-- MORTS, K/M, ROUNDS, VICTOIRES (mêmes mots qu'avant #301/#308). Lit l'attribut informatif `PlayerStats` du Player
-- (StatsStore) : absent (chargement en cours ou en échec), « — » partout plutôt que des zéros. Les kills sur bots ne
-- comptent pas (ParticipantRules.killCountsInStats).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Locale = require(Shared:WaitForChild("Locale"))
local StatsRules = require(Shared:WaitForChild("StatsRules"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local HUDRules = require(script.Parent.HUDRules)
local UIKit = require(script.Parent.UIKit)

local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts

local StatsCard = {}

-- Cotes de la maquette (px à 1080p, E-Accueil.html)
local PAD = Vector2.new(21, 9)
local GAP = 9
local VALUE_CSS = 33
local VALUE_LINE = 1.1
local LABEL_CSS = 16
local FILL = 0.45 -- encre à 55 %
local LABEL_TRANSPARENCY = 0.2 -- blanc à 80 %
-- Hauteur d'une case : marges (2 x 9), chiffre (33 x 1,1) et libellé (16 px, interligne normal ~19)
StatsCard.Height = 73

-- Colonnes, de gauche à droite : nom de l'instance, libellé, et texte lu dans la vue (HUDRules.StatsView)
type Column = { name: string, label: string, text: (HUDRules.StatsView) -> string }
local COLUMNS: { Column } = {
	{
		name = "Kills",
		label = "KILLS",
		text = function(v)
			return v.kills
		end,
	},
	{
		name = "Deaths",
		label = "MORTS",
		text = function(v)
			return v.deaths
		end,
	},
	{
		name = "Ratio",
		label = "K/M",
		text = function(v)
			return v.ratio
		end,
	},
	{
		name = "RoundsPlayed",
		label = "ROUNDS",
		text = function(v)
			return v.roundsPlayed
		end,
	},
	{
		name = "RoundsWon",
		label = "VICTOIRES",
		text = function(v)
			return v.roundsWon
		end,
	},
}

-- Chiffre de chaque case, dans l'ordre de COLUMNS
local values: { TextLabel } = {}

-- Cette méthode permet de remplir les cases avec l'attribut du joueur lorsque la rangée est construite ou que le
-- serveur republie ses statistiques.
local function refresh()
	local view = HUDRules.statsView(StatsRules.decode(Players.LocalPlayer:GetAttribute(StatsRules.ATTRIBUTE)))
	for i, column in COLUMNS do
		values[i].Text = column.text(view)
	end
end

-- Cette méthode permet de poser une case inclinée (chiffre, libellé) dont la largeur suit son contenu lorsque la rangée
-- est construite.
local function buildBox(row: Frame, index: number, spec: Column)
	local holder = UIKit.slant({
		Name = spec.name,
		Color = PC.Ink,
		Transparency = FILL,
		Size = UDim2.fromOffset(2 * PAD.X, StatsCard.Height),
		LayoutOrder = index,
		Parent = row,
	})
	local content = UIKit.frame({
		Name = "Content",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, StatsCard.Height - 2 * PAD.Y),
		ZIndex = 2,
		Parent = holder,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = content,
	})
	values[index] = UIKit.podiumText({
		Name = "Value",
		Text = HUDRules.STATS_UNKNOWN,
		css = VALUE_CSS,
		kind = "display",
		TextXAlignment = Enum.TextXAlignment.Center,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, VALUE_CSS * VALUE_LINE),
		LayoutOrder = 1,
		ZIndex = 2,
		Parent = content,
	})
	local label = UIKit.podiumText({
		Name = "Label",
		Text = spec.label,
		css = LABEL_CSS,
		FontFace = PF.BodyBold,
		TextTransparency = LABEL_TRANSPARENCY,
		TextXAlignment = Enum.TextXAlignment.Center,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, StatsCard.Height - 2 * PAD.Y - VALUE_CSS * VALUE_LINE),
		LayoutOrder = 2,
		ZIndex = 2,
		Parent = content,
	})
	Locale.apply(label, spec.label)
	UIKit.fitWidth(holder, content, 2 * PAD.X)
end

-- Cette méthode permet de construire la rangée des 5 statistiques (alignée à droite dans `width` px de maquette) sous
-- `parent` lorsque le lobby se construit, puis de la tenir à jour à chaque changement de l'attribut `PlayerStats` ;
-- renvoie la rangée, à placer par l'appelant.
function StatsCard.build(parent: GuiObject, width: number): Frame
	local row = UIKit.frame({
		Name = "Stats",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(width, StatsCard.Height),
		Parent = parent,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, GAP),
		Parent = row,
	})
	for i, column in COLUMNS do
		buildBox(row, i, column)
	end
	refresh()
	Players.LocalPlayer:GetAttributeChangedSignal(StatsRules.ATTRIBUTE):Connect(refresh)
	return row
end

return StatsCard
