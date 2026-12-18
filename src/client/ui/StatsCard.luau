-- Fiche « Tes stats » de Jouer (#301, refaite en #772 étape 3 : docs/ui/refonte/sources/Lobby.dc.html) : en haut à droite
-- de la page, colonne de 180 px. Titre en BodyBold 16 TextSoft, puis une ligne de 34 px par chiffre : libellé en
-- Titillium 16 TextSoft à gauche, chiffre en Display 22 os à droite (Kills, Morts, K/M, Rounds, Victoires). Lit
-- l'attribut informatif `PlayerStats` du Player (StatsStore) : absent (chargement en cours ou en échec), « — » partout
-- plutôt que des zéros. Les kills sur bots ne comptent pas (ParticipantRules.killCountsInStats).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local StatsRules = require(Shared:WaitForChild("StatsRules"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local HUDRules = require(script.Parent.HUDRules)
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts
local TS = UITheme.TextSize

local StatsCard = {}

-- Mise en page (px de maquette)
local WIDTH = 180
local TITLE_HEIGHT = 24
local ROW_HEIGHT = 34
-- Lignes, de haut en bas : nom de l'instance, libellé, et texte lu dans la vue (HUDRules.StatsView)
type Row = { name: string, label: string, text: (HUDRules.StatsView) -> string }
local ROWS: { Row } = {
	{
		name = "Kills",
		label = "Kills",
		text = function(v)
			return v.kills
		end,
	},
	{
		name = "Deaths",
		label = "Morts",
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
		label = "Rounds",
		text = function(v)
			return v.roundsPlayed
		end,
	},
	{
		name = "RoundsWon",
		label = "Victoires",
		text = function(v)
			return v.roundsWon
		end,
	},
}

-- Chiffre de chaque ligne, dans l'ordre de ROWS
local values: { TextLabel } = {}

-- Cette méthode permet de remplir les lignes avec l'attribut du joueur lorsque la fiche est construite ou que le
-- serveur republie ses statistiques.
local function refresh()
	local view = HUDRules.statsView(StatsRules.decode(Players.LocalPlayer:GetAttribute(StatsRules.ATTRIBUTE)))
	for i, row in ROWS do
		values[i].Text = row.text(view)
	end
end

-- Cette méthode permet de construire la fiche à la position `position` (coin haut gauche, px du bloc) de `parent`
-- lorsque Jouer est construit, puis de la tenir à jour à chaque changement de l'attribut `PlayerStats`.
function StatsCard.build(parent: GuiObject, position: UDim2): Frame
	local card = UIKit.frame({
		Name = "StatsCard",
		BackgroundTransparency = 1,
		Position = position,
		Size = UDim2.fromOffset(WIDTH, TITLE_HEIGHT + #ROWS * ROW_HEIGHT),
		Parent = parent,
	})
	UIKit.text({
		Name = "Title",
		Text = "Tes stats",
		FontFace = F.BodyBold,
		TextSize = TS.Detail,
		TextColor3 = C.TextSoft,
		Size = UDim2.fromOffset(WIDTH, TITLE_HEIGHT),
		Parent = card,
	})
	for i, spec in ROWS do
		local row = UIKit.frame({
			Name = spec.name,
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(0, TITLE_HEIGHT + (i - 1) * ROW_HEIGHT),
			Size = UDim2.fromOffset(WIDTH, ROW_HEIGHT),
			Parent = card,
		})
		UIKit.text({
			Name = "Label",
			Text = spec.label,
			FontFace = F.Body,
			TextSize = TS.Detail,
			TextColor3 = C.TextSoft,
			Size = UDim2.fromScale(0.6, 1),
			Parent = row,
		})
		values[i] = UIKit.text({
			Name = "Value",
			Text = HUDRules.STATS_UNKNOWN,
			FontFace = F.Display,
			TextSize = TS.Figure,
			TextColor3 = C.Bone,
			TextXAlignment = Enum.TextXAlignment.Right,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.fromScale(0.4, 1),
			Parent = row,
		})
	end
	refresh()
	Players.LocalPlayer:GetAttributeChangedSignal(StatsRules.ATTRIBUTE):Connect(refresh)
	return card
end

return StatsCard
