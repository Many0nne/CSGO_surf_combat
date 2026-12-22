-- Fragments de caisse à l'écran (#729, docs/ui.md « Fragments de caisse »), charte « Podium » : dix pastilles inclinées, une
-- par fragment vers la caisse basique. À droite des dollars sur l'écran de fin de round (`result` : gain, pastilles qui
-- s'allument une à une, caisse gagnée ou raison d'un gain nul) et sous les caisses du shop (`shop`). Lit les attributs
-- informatifs du Player (LocalLevel) ; le serveur seul crédite. Textes et étapes purs dans RoundEndRules, testés.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local EconomyRules = require(Shared:WaitForChild("EconomyRules"))
local FragmentRules = require(Shared:WaitForChild("FragmentRules"))
local Locale = require(Shared:WaitForChild("Locale"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local LocalLevel = require(script.Parent.Parent.systems.inventory.LocalLevel)
local MissionPanelRules = require(script.Parent.MissionPanelRules)
local RoundEndRules = require(script.Parent.RoundEndRules)
local UIKit = require(script.Parent.UIKit)

local PC = UITheme.Podium.Colors
local PF = UITheme.Podium.Fonts

local FragmentPanel = {}

local PIP_WIDTH = 14 -- inclinaison comprise
local PIP_HEIGHT = 24
local PIP_GAP = 5
local PIP_EMPTY = 0.85 -- pastille éteinte : blanc à 15 %, comme la jauge de niveau
local COUNT_CSS = 22
local COUNT_WIDTH = 60 -- place de « 10 / 10 » : la rangée ne bouge pas quand le compte s'allonge
-- Écran de fin
local NOTE_CSS = 22
local ANIM_DELAY = 0.4 -- s avant la première pastille, avec la jauge de niveau
local ANIM_STEP = 0.14 -- s entre deux pastilles
local FULL_HOLD = 0.4 -- s, dix pastilles allumées avant de repartir de zéro
-- Bloc du shop : mêmes cotes que les groupes de caisses au-dessus (ShopScreenRules)
local SHOP_LABEL = 33
local SHOP_LABEL_GAP = 9
local SHOP_HEIGHT = 87
local SHOP_PAD = 24
local SHOP_TEXT_WIDTH = 408
local SHOP_TEXT_SMALL = 480 -- téléphone : textes au plancher de taille, place du compte masqué

type Pips = { frame: Frame, set: (count: number) -> () }
export type Result = { frame: Frame, show: () -> () }

-- Cette méthode permet de savoir si l'écran est celui d'un téléphone lorsqu'une cote ou un texte en dépend.
local function isSmall(frame: GuiObject): boolean
	local root = frame:FindFirstAncestor("PodiumRoot")
	local scale = root and root:GetAttribute("Scale")
	return type(scale) == "number" and scale < MissionPanelRules.SMALL_SCALE
end

-- Cette méthode permet de construire la rangée de pastilles et son compte « 7 / 10 » (masqué sur un téléphone, où les
-- textes au plancher de taille prennent la place) lorsqu'un écran montre la progression ; `set` l'allume.
local function buildPips(parent: GuiObject, order: number): Pips
	local frame = UIKit.frame({
		Name = "Pips",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		LayoutOrder = order,
		ZIndex = 3,
		Parent = parent,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, PIP_GAP),
		Parent = frame,
	})
	local fills = {}
	for i = 1, FragmentRules.PER_CRATE do
		local _, fill = UIKit.slant({
			Name = "Pip" .. i,
			Color = PC.Text,
			Transparency = PIP_EMPTY,
			Size = UDim2.fromOffset(PIP_WIDTH, PIP_HEIGHT),
			LayoutOrder = i,
			ZIndex = 3,
			Parent = frame,
		})
		fills[i] = fill
	end
	UIKit.frame({
		Name = "Space",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(1, 1),
		LayoutOrder = FragmentRules.PER_CRATE + 1,
		Parent = frame,
	})
	local count = UIKit.podiumText({
		Name = "Count",
		Text = "",
		css = COUNT_CSS,
		FontFace = PF.BodyBold,
		TextXAlignment = Enum.TextXAlignment.Right,
		Size = UDim2.fromOffset(COUNT_WIDTH, PIP_HEIGHT),
		LayoutOrder = FragmentRules.PER_CRATE + 2,
		ZIndex = 3,
		Parent = frame,
	})
	return {
		frame = frame,
		set = function(value: number)
			for i, fill in fills do
				local lit = i <= value
				fill.BackgroundColor3 = if lit then PC.Signal else PC.Text
				fill.BackgroundTransparency = if lit then 0 else PIP_EMPTY
			end
			count.Visible = not isSmall(frame)
			count.Text = value .. " / " .. FragmentRules.PER_CRATE
		end,
	}
end

-- Cette méthode permet de construire les fragments de l'écran de fin de round, calés à droite d'une ligne de `width` px
-- (celle des dollars, placée par l'appelant) ; `show` les affiche à chaque nouvel écran de fin.
function FragmentPanel.result(parent: GuiObject, width: number, height: number): Result
	local frame = UIKit.frame({
		Name = "Fragments",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(width, height),
		Visible = false,
		ZIndex = 2,
		Parent = parent,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 15),
		Parent = frame,
	})
	local note = UIKit.podiumText({
		Name = "Note",
		Text = "",
		css = NOTE_CSS,
		FontFace = PF.BodyBold,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, height),
		LayoutOrder = 1,
		ZIndex = 3,
		Parent = frame,
	})
	local pips = buildPips(frame, 2)
	local token = 0 -- jeton de la dernière animation (une animation dépassée s'arrête)
	local shownRound: string? = nil -- bilan déjà montré sur cet écran (pas rejoué, gardé à la réapparition)

	-- Cette méthode permet d'écrire le texte à gauche des pastilles, en jaune pour un gain, en gris sinon.
	local function write(text: RoundEndRules.FragmentNote)
		Locale.apply(note, text.text, text.args)
		note.TextColor3 = if text.signal then PC.Signal else PC.Text2
	end

	-- Cette méthode permet de peindre les fragments lorsque l'écran s'affiche ou que le serveur publie ceux de la manche :
	-- figés sans bilan, sinon allumés un à un, puis la caisse gagnée.
	local function paint()
		local count = LocalLevel.fragments()
		frame.Visible = count ~= nil and EconomyRules.SHOP_ENABLED
		if count == nil then
			return
		end
		local raw, round = LocalLevel.roundFragments()
		if raw == nil or round == nil then
			if shownRound == nil then
				token += 1
				write(RoundEndRules.fragmentNote(nil))
				pips.set(math.min(count, FragmentRules.PER_CRATE))
			end
			return
		end
		if raw == shownRound then
			return
		end
		shownRound = raw
		token += 1
		local mine = token
		local steps = RoundEndRules.fragmentSteps(count, round.gained, round.crates)
		-- Dix fragments déjà là au départ (caisse retenue au maximum de caisses en attente) : annoncée tout de suite
		local held = round.crates > 0 and steps[1] == FragmentRules.PER_CRATE
		write(if held then RoundEndRules.fragmentCrateNote(round.crates) else RoundEndRules.fragmentNote(round))
		pips.set(steps[1])
		if #steps == 1 then
			return
		end
		task.spawn(function()
			task.wait(ANIM_DELAY)
			for i = 2, #steps do
				if mine ~= token then
					return
				end
				pips.set(steps[i])
				local full = round.crates > 0 and steps[i] == FragmentRules.PER_CRATE
				if full then
					write(RoundEndRules.fragmentCrateNote(round.crates))
				end
				task.wait(if full then FULL_HOLD else ANIM_STEP)
			end
		end)
	end

	for _, name in { FragmentRules.ATTRIBUTE, FragmentRules.ROUND_ATTRIBUTE } do
		Players.LocalPlayer:GetAttributeChangedSignal(name):Connect(function()
			-- Le total arrive avant le bilan de la manche : figé tant que l'écran n'a pas été affiché une fois
			if frame.Visible then
				paint()
			end
		end)
	end
	return {
		frame = frame,
		show = function()
			shownRound = nil
			paint()
		end,
	}
end

-- Cette méthode permet de construire le bloc du shop (libellé de groupe, règle du gain, pastilles) à `top` px dans la
-- colonne des caisses ; suit les attributs du joueur, masqué tant qu'ils ne sont pas chargés.
function FragmentPanel.shop(parent: GuiObject, top: number, width: number)
	local frame = UIKit.frame({
		Name = "Fragments",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, top),
		Size = UDim2.fromOffset(width, SHOP_LABEL + SHOP_LABEL_GAP + SHOP_HEIGHT),
		Visible = false,
		ZIndex = 3,
		Parent = parent,
	})
	UIKit.podiumText({
		Name = "Group",
		Text = "FRAGMENTS DE CAISSE",
		css = 21,
		kind = "display",
		FontFace = PF.DisplaySemi,
		TextColor3 = PC.Text2,
		Size = UDim2.fromOffset(width, SHOP_LABEL),
		ZIndex = 3,
		Parent = frame,
	})
	local card = UIKit.frame({
		Name = "Card",
		BackgroundColor3 = PC.Card,
		Position = UDim2.fromOffset(0, SHOP_LABEL + SHOP_LABEL_GAP),
		Size = UDim2.fromOffset(width, SHOP_HEIGHT),
		ZIndex = 3,
		Parent = frame,
	})
	local lines: { TextLabel } = {}
	for i, line in
		{
			{
				text = "{n} fragments = 1 caisse basique",
				args = { n = FragmentRules.PER_CRATE },
				css = 24,
				color = PC.Text,
			},
			{
				text = "Rounds à {n} vrais joueurs ou plus",
				args = { n = FragmentRules.MIN_PLAYERS },
				css = 19,
				color = PC.Text2,
			},
		}
	do
		local label = UIKit.podiumText({
			Name = "Line" .. i,
			Text = "",
			css = line.css,
			FontFace = PF.BodyBold,
			TextColor3 = line.color,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Position = UDim2.fromOffset(SHOP_PAD, if i == 1 then 9 else 46),
			Size = UDim2.fromOffset(SHOP_TEXT_WIDTH, if i == 1 then 36 else 30),
			ZIndex = 4,
			Parent = card,
		})
		Locale.apply(label, line.text, line.args)
		lines[i] = label
	end
	local right = UIKit.frame({
		Name = "Progress",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -SHOP_PAD, 0, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		ZIndex = 4,
		Parent = card,
	})
	local pips = buildPips(right, 1)
	-- Cette méthode permet de peindre la progression lorsque les fragments ou l'échelle de l'écran changent.
	local function paint()
		local count = LocalLevel.fragments()
		frame.Visible = count ~= nil
		for _, label in lines do
			local textWidth = if isSmall(frame) then SHOP_TEXT_SMALL else SHOP_TEXT_WIDTH
			label.Size = UDim2.fromOffset(textWidth, label.Size.Y.Offset)
		end
		if count then
			pips.set(math.min(count, FragmentRules.PER_CRATE))
		end
	end
	Players.LocalPlayer:GetAttributeChangedSignal(FragmentRules.ATTRIBUTE):Connect(paint)
	local root = frame:FindFirstAncestor("PodiumRoot")
	if root then
		root:GetAttributeChangedSignal("Scale"):Connect(paint)
	end
	paint()
end

return FragmentPanel
