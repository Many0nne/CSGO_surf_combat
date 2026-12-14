-- Vote de la map suivante sur le bandeau de fin de manche (#721), à la place de « PROCHAINE MAP » : libellé ambré et
-- décompte, puis une vignette par map (vue aérienne), son nom et son compteur de votes en direct. Un clic sur une
-- vignette vote (changeable tant que le vote est ouvert) ; le vote du joueur est cerné de rouge d'impact (« à moi »,
-- comme le survol). À la fermeture, le libellé devient « PROCHAINE MAP », la gagnante est cernée d'ambre et les autres
-- s'effacent à moitié. Construit par RoundHUD dans le contenu du bandeau ; les règles et messages sont dans MapVoteRules.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local Locale = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Locale"))
local MapVoteRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MapVoteRules"))
local UIKit = require(script.Parent.UIKit)
local GamepadCursor = require(script.Parent.Parent.input.GamepadCursor)

local C = UITheme.Colors
local F = UITheme.Fonts
local Motion = UITheme.Motion

local MapVotePanel = {}

-- Vignettes des maps : vue aérienne capturée dans Studio (assets/ui/maps/<map>.png, 480 x 270, publiées en Decal ;
-- ci-dessous l'id de l'image contenue dans chaque Decal). Une map sans vignette garde un fond sombre avec son nom.
-- Decals : Dizzy 101988178960608, Radoub 88483088663529, Ski2 135544857653739
MapVotePanel.THUMBNAILS = {
	Dizzy = "rbxassetid://136917848458924",
	Radoub = "rbxassetid://71843602386314",
	Ski2 = "rbxassetid://101461123030398",
} :: { [string]: string }

-- Cartes : trois de front dans la largeur du bandeau (720 px), vignettes en 16:9
local CARD_WIDTH = 216
local CARD_GAP = 18
local THUMB_HEIGHT = 122
local NAME_HEIGHT = 30
local NAME_SIZE = 22
local HEADER_HEIGHT = 26
local HEADER_GAP = 10
-- Contour d'une vignette : au repos (filet os), survolée, votée par le joueur (rouge d'impact), gagnante (ambre)
local STROKE_REST = { Color = C.Bone, Thickness = 1, Transparency = 0.88 }
local STROKE_HOVER = { Color = C.HitRed, Thickness = 2, Transparency = 0.35 }
local STROKE_MINE = { Color = C.HitRed, Thickness = 3, Transparency = 0 }
local STROKE_WINNER = { Color = C.Accent, Thickness = 3, Transparency = 0 }
-- Maps perdantes à la fermeture : vignette et texte effacés à moitié
local LOSER_IMAGE = 0.65
local LOSER_TEXT = 0.55

MapVotePanel.HEIGHT = HEADER_HEIGHT + HEADER_GAP + THUMB_HEIGHT + NAME_HEIGHT

type Card = {
	root: Frame,
	thumb: ImageButton,
	stroke: UIStroke,
	name: TextLabel,
	count: TextLabel,
	hovered: boolean,
}

export type Panel = {
	root: Frame,
	cardsFrame: Frame,
	header: TextLabel,
	headerShadow: TextLabel,
	timer: TextLabel,
	cards: { [string]: Card },
	options: { string },
	mine: string?,
	winner: string?,
	closesAt: number,
	ticker: thread?,
	onPick: ((string) -> ())?,
}

-- Cette méthode permet de donner le contour d'une vignette lorsque son état change : gagnante, votée, survolée ou au
-- repos, dans cet ordre de priorité.
local function strokeFor(panel: Panel, name: string, card: Card): { [string]: any }
	if panel.winner then
		return if name == panel.winner then STROKE_WINNER else STROKE_REST
	end
	if name == panel.mine then
		return STROKE_MINE
	end
	return if card.hovered then STROKE_HOVER else STROKE_REST
end

-- Cette méthode permet de redessiner le contour et l'effacement de chaque vignette lorsque le vote, le survol ou la
-- fermeture change ; `animate` passe par un fondu court (sinon valeurs posées tout de suite, avant le fondu d'entrée).
local function paint(panel: Panel, animate: boolean)
	for name, card in panel.cards do
		local stroke = strokeFor(panel, name, card)
		local loser = panel.winner ~= nil and name ~= panel.winner
		local image = { ImageTransparency = if loser then LOSER_IMAGE else 0 }
		local text = { TextTransparency = if loser then LOSER_TEXT else 0 }
		if animate then
			UIKit.tween(card.stroke, Motion.Hover, stroke)
			UIKit.tween(card.thumb, Motion.Hover, image)
			UIKit.tween(card.name, Motion.Hover, text)
			UIKit.tween(card.count, Motion.Hover, text)
		else
			for target, values in
				{ [card.stroke] = stroke, [card.thumb] = image, [card.name] = text, [card.count] = text } :: { [Instance]: { [string]: any } }
			do
				for prop, value in values do
					(target :: any)[prop] = value
				end
			end
		end
	end
end

-- Cette méthode permet de construire la carte d'une map (vignette cliquable, nom, compteur) lorsque le vote s'ouvre.
local function buildCard(panel: Panel, name: string, order: number): Card
	local root = UIKit.frame({
		Name = name,
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(CARD_WIDTH, THUMB_HEIGHT + NAME_HEIGHT),
		LayoutOrder = order,
		Parent = panel.cardsFrame,
	})
	local thumb = UIKit.create("ImageButton", {
		Name = "Thumb",
		AutoButtonColor = false,
		BorderSizePixel = 0,
		BackgroundColor3 = C.Panel,
		Image = MapVotePanel.THUMBNAILS[name] or "",
		ScaleType = Enum.ScaleType.Crop,
		Size = UDim2.fromOffset(CARD_WIDTH, THUMB_HEIGHT),
		Parent = root,
	}) :: ImageButton
	local stroke = UIKit.create("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		LineJoinMode = Enum.LineJoinMode.Miter,
		Color = STROKE_REST.Color,
		Thickness = STROKE_REST.Thickness,
		Transparency = STROKE_REST.Transparency,
		Parent = thumb,
	}) :: UIStroke
	local nameLabel = UIKit.text({
		Name = "MapName",
		Text = string.upper(name),
		FontFace = F.Display,
		TextSize = NAME_SIZE,
		TextColor3 = C.Bone,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(0, THUMB_HEIGHT + 4),
		Size = UDim2.new(1, -40, 0, NAME_HEIGHT - 4),
		Parent = root,
	})
	local count = UIKit.text({
		Name = "Count",
		Text = "0",
		FontFace = F.Display,
		TextSize = NAME_SIZE,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, THUMB_HEIGHT + 4),
		Size = UDim2.fromOffset(40, NAME_HEIGHT - 4),
		Parent = root,
	})
	local card: Card = { root = root, thumb = thumb, stroke = stroke, name = nameLabel, count = count, hovered = false }
	thumb.MouseEnter:Connect(function()
		card.hovered = true
		paint(panel, true)
	end)
	thumb.MouseLeave:Connect(function()
		card.hovered = false
		paint(panel, true)
	end)
	thumb.Activated:Connect(function()
		if panel.winner or panel.mine == name or not panel.onPick then
			return
		end
		panel.mine = name
		paint(panel, true)
		panel.onPick(name)
	end)
	return card
end

-- Cette méthode permet de construire le bloc du vote (masqué) dans le contenu du bandeau de fin lorsque le HUD est
-- initialisé ; les cartes sont créées à chaque ouverture, selon les maps proposées.
function MapVotePanel.build(parent: GuiObject, width: number): Panel
	local root = UIKit.frame({
		Name = "MapVote",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(width, MapVotePanel.HEIGHT),
		Visible = false,
		Parent = parent,
	})
	local header = UIKit.frame({
		Name = "Header",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, HEADER_HEIGHT),
		Parent = root,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 12),
		Parent = header,
	})
	local labelBox = UIKit.frame({
		Name = "Label",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 20),
		LayoutOrder = 1,
		Parent = header,
	})
	local headerText, headerShadow = UIKit.accentLabel(labelBox, {
		Name = "Value",
		Text = "VOTE · PROCHAINE MAP",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
	})
	local timer = UIKit.text({
		Name = "Timer",
		Text = "",
		FontFace = F.Display,
		TextSize = NAME_SIZE,
		TextColor3 = C.Bone,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, HEADER_HEIGHT),
		LayoutOrder = 2,
		Parent = header,
	})
	local cards = UIKit.frame({
		Name = "Cards",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, HEADER_HEIGHT + HEADER_GAP),
		Size = UDim2.new(1, 0, 0, THUMB_HEIGHT + NAME_HEIGHT),
		Parent = root,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, CARD_GAP),
		Parent = cards,
	})
	local images = {}
	for _, image in MapVotePanel.THUMBNAILS do
		if image ~= "" then
			table.insert(images, image)
		end
	end
	if #images > 0 then
		task.spawn(pcall, ContentProvider.PreloadAsync, ContentProvider, images)
	end
	return {
		root = root,
		cardsFrame = cards,
		header = headerText,
		headerShadow = headerShadow,
		timer = timer,
		cards = {},
		options = {},
		mine = nil,
		winner = nil,
		closesAt = 0,
		ticker = nil,
		onPick = nil,
	}
end

-- Cette méthode permet d'écrire le décompte du vote (secondes restantes) lorsque le bandeau est affiché, chaque quart
-- de seconde jusqu'à la fermeture.
local function tick(panel: Panel)
	while panel.root.Visible and not panel.winner do
		local left = MapVoteRules.secondsLeft(panel.closesAt, os.clock())
		panel.timer.Text = tostring(left)
		task.wait(0.25)
	end
end

-- Cette méthode permet de remplacer les compteurs affichés lorsque le serveur envoie les votes comptés.
function MapVotePanel.setCounts(panel: Panel, counts: { [string]: number })
	for name, card in panel.cards do
		card.count.Text = tostring(counts[name] or 0)
	end
end

-- Cette méthode permet d'ouvrir le vote sur le bandeau lorsque la manche se termine avec un vote : une carte par map
-- proposée, compteurs à zéro, décompte lancé ; `onPick` envoie le vote du joueur au serveur. Appelée avant le fondu
-- d'entrée du bandeau, qui part de ces valeurs.
function MapVotePanel.open(panel: Panel, opening: MapVoteRules.Opening, onPick: (string) -> ())
	MapVotePanel.hide(panel)
	panel.options = opening.options
	panel.onPick = onPick
	panel.closesAt = os.clock() + opening.duration
	for i, name in opening.options do
		panel.cards[name] = buildCard(panel, name, i)
	end
	MapVotePanel.setCounts(panel, opening.counts)
	Locale.apply(panel.header, "VOTE · PROCHAINE MAP")
	Locale.apply(panel.headerShadow, "VOTE · PROCHAINE MAP")
	panel.timer.Visible = true
	panel.timer.Text = tostring(MapVoteRules.secondsLeft(panel.closesAt, os.clock()))
	paint(panel, false)
	panel.root.Visible = true
	-- Manette : curseur virtuel le temps du vote
	GamepadCursor.request("mapVote", true)
	panel.ticker = task.spawn(tick, panel)
end

-- Cette méthode permet de montrer la map gagnante lorsque le serveur ferme le vote : « PROCHAINE MAP », gagnante cernée
-- d'ambre, autres effacées, décompte retiré ; plus aucun vote possible.
function MapVotePanel.close(panel: Panel, winner: string, counts: { [string]: number })
	if not panel.root.Visible then
		return
	end
	panel.winner = winner
	MapVotePanel.setCounts(panel, counts)
	Locale.apply(panel.header, "PROCHAINE MAP")
	Locale.apply(panel.headerShadow, "PROCHAINE MAP")
	panel.timer.Visible = false
	GamepadCursor.request("mapVote", false)
	paint(panel, true)
end

-- Cette méthode permet de retirer le bloc du vote lorsque le bandeau se ferme ou qu'un nouveau résultat arrive : cartes
-- détruites, décompte arrêté, curseur de manette rendu.
function MapVotePanel.hide(panel: Panel)
	panel.root.Visible = false
	if panel.ticker then
		task.cancel(panel.ticker)
		panel.ticker = nil
	end
	for _, card in panel.cards do
		card.root:Destroy()
	end
	table.clear(panel.cards)
	panel.mine = nil
	panel.winner = nil
	panel.onPick = nil
	GamepadCursor.request("mapVote", false)
end

return MapVotePanel
