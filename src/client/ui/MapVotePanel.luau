-- Vote de la map suivante sur l'écran de fin de manche (#721), charte Podium (#792, maquette S-Fin-Round, cotes 1080p) :
-- posé sur le grand bloc bleu, « PROCHAINE MAP » (Oswald 60), total des votes et décompte dans une case d'encre, puis
-- une carte par map (vignette, nom Oswald 60, compteur « n votes », pastille inclinée VOTER). Un clic sur une carte
-- vote (changeable tant que le vote est ouvert, reclic sans effet : le serveur ne retire pas un vote) ; le vote du joueur
-- est cerné de jaune avec la pastille TON VOTE. À la fermeture, le décompte disparaît, la gagnante est cernée de jaune
-- et les autres s'effacent. Sans vote (map forcée), une seule carte : la map suivante. Construit par RoundHUD dans
-- l'écran de fin ; règles pures dans RoundEndRules et MapVoteRules.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoadingRules = require(ReplicatedFirst:WaitForChild("LoadingRules"))
local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local Locale = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Locale"))
local MapVoteRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MapVoteRules"))
local UIKit = require(script.Parent.UIKit)
local PodiumPage = require(script.Parent.PodiumPage)
local PodiumRules = require(script.Parent.PodiumRules)
local RoundEndRules = require(script.Parent.RoundEndRules)
local GamepadCursor = require(script.Parent.Parent.input.GamepadCursor)

local Motion = UITheme.Motion
local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts

local MapVotePanel = {}

-- Vignettes des maps (vue aérienne, ids dans LoadingRules.THUMBNAILS, partagés avec la page de chargement). Une map
-- sans vignette garde un fond sombre avec son nom.
MapVotePanel.THUMBNAILS = LoadingRules.THUMBNAILS

-- Cotes de la maquette (px à 1080p) : section de 810 px ; en-tête de 89 px (titre Oswald 60), cartes 21 px dessous,
-- de 192 px tous les 210 (réduites au-delà de ce qui tient, PodiumRules.fitRows) ; carte : filet de 6 px, vignette de
-- 300 px, texte à 21 / 30 px des bords, pastille inclinée de 45 px.
MapVotePanel.WIDTH = 810
local HEADER_HEIGHT = 89
local HEADER_CSS = 60
local TOTAL_CSS = 21
local TIMER_HEIGHT = 48
local TIMER_PAD = 15
local TIMER_CSS = 33
local TIMER_GAP = 15
local CARDS_TOP = HEADER_HEIGHT + 21
local CARD_HEIGHT = 192
local CARD_GAP = 18
local CARD_MIN = 120
local CARD_BORDER = 6
local CARD_OPACITY = 0.9 -- encre à 90 % sur le bloc, rendue opaque (PodiumRules.panelColor)
local THUMB_WIDTH = 300
local TEXT_PAD_X = 30
local TEXT_PAD_Y = 21
local NAME_CSS = 60
local VOTES_CSS = 22
local VOTES_COLOR = Color3.fromRGB(201, 205, 212) -- #C9CDD4
local TAG_HEIGHT = 45
local TAG_PAD = 21
local TAG_CSS = 21
local TAG_BORDER = 0.75 -- contour blanc à 25 %
local TAG_HOVER = Color3.fromRGB(34, 37, 46) -- #22252E, survol d'une carte votable
-- Maps perdantes à la fermeture : vignette et textes effacés
local LOSER_IMAGE = 0.6
local LOSER_TEXT = 0.55

type Card = {
	root: Frame,
	border: UIStroke,
	thumb: ImageLabel,
	name: TextLabel,
	votes: TextLabel,
	tag: Frame,
	tagFill: Frame,
	tagLabel: TextLabel,
	hovered: boolean,
}

export type Panel = {
	root: Frame,
	cardsFrame: Frame,
	total: TextLabel,
	timerBox: Frame,
	timer: TextLabel,
	slabColor: Color3,
	available: number,
	cards: { [string]: Card },
	options: { string },
	counts: { [string]: number },
	mine: string?,
	winner: string?,
	closesAt: number,
	ticker: thread?,
	onPick: ((string) -> ())?,
}

-- Cette méthode permet de peindre une carte selon son état (votable, votée, gagnante, perdante) et le survol lorsque le
-- vote, le survol ou la fermeture change ; `animate` passe par un fondu court.
local function paintCard(panel: Panel, name: string, card: Card, animate: boolean)
	local state = RoundEndRules.cardState(name, panel.mine, panel.winner)
	local tag = RoundEndRules.cardTag(state, name == panel.mine)
	local loser = state == "loser"
	local signal = state == "mine" or state == "winner"
	card.border.Transparency = if signal then 0 else 1
	card.tag.Visible = tag.text ~= nil
	if tag.text then
		Locale.apply(card.tagLabel, tag.text)
	end
	card.tagFill.BackgroundColor3 = if tag.signal
		then PC.Signal
		elseif card.hovered and state == "open" then TAG_HOVER
		else PC.Ink
	card.tagLabel.TextColor3 = if tag.signal then PC.Ink else PC.Text
	local goals = {
		[card.thumb] = { ImageTransparency = if loser then LOSER_IMAGE else 0 },
		[card.name] = { TextTransparency = if loser then LOSER_TEXT else 0 },
		[card.votes] = { TextTransparency = if loser then LOSER_TEXT else 0 },
	} :: { [Instance]: { [string]: any } }
	for target, values in goals do
		if animate then
			UIKit.tween(target, Motion.Hover, values)
		else
			for prop, value in values do
				(target :: any)[prop] = value
			end
		end
	end
end

-- Cette méthode permet de redessiner toutes les cartes lorsque le vote, le survol ou la fermeture change.
local function paint(panel: Panel, animate: boolean)
	for name, card in panel.cards do
		paintCard(panel, name, card, animate)
	end
end

-- Cette méthode permet d'écrire les compteurs (par carte et total) lorsque le serveur envoie les votes comptés.
local function paintCounts(panel: Panel)
	for name, card in panel.cards do
		Locale.apply(card.votes, RoundEndRules.votesText(panel.counts[name] or 0))
	end
	Locale.apply(panel.total, RoundEndRules.totalText(panel.counts))
end

-- Cette méthode permet de construire la carte d'une map (cadre à filet jaune, vignette, nom, compteur, pastille, bouton
-- sur toute la carte) lorsque le vote s'ouvre ; `top` et `height` en px de maquette.
local function buildCard(panel: Panel, name: string, order: number, top: number, height: number): Card
	local root = UIKit.frame({
		Name = name,
		BackgroundColor3 = PodiumRules.panelColor(panel.slabColor, PC.Ink, CARD_OPACITY),
		Position = UDim2.fromOffset(0, top),
		Size = UDim2.fromOffset(MapVotePanel.WIDTH, height),
		LayoutOrder = order,
		ZIndex = 2,
		Parent = panel.cardsFrame,
	})
	local border = UIKit.create("UIStroke", {
		Name = "Border",
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		LineJoinMode = Enum.LineJoinMode.Miter,
		Color = PC.Signal,
		Thickness = CARD_BORDER,
		Transparency = 1,
		Parent = root,
	}) :: UIStroke
	pcall(function()
		(border :: any).BorderStrokePosition = (Enum :: any).BorderStrokePosition.Inner
	end)
	local inner = height - 2 * CARD_BORDER
	local thumb = UIKit.create("ImageLabel", {
		Name = "Thumb",
		BorderSizePixel = 0,
		BackgroundColor3 = PC.Card,
		Image = MapVotePanel.THUMBNAILS[name] or "",
		ScaleType = Enum.ScaleType.Crop,
		Position = UDim2.fromOffset(CARD_BORDER, CARD_BORDER),
		Size = UDim2.fromOffset(THUMB_WIDTH, inner),
		ZIndex = 2,
		Parent = root,
	}) :: ImageLabel
	local textLeft = CARD_BORDER + THUMB_WIDTH + TEXT_PAD_X
	local textWidth = MapVotePanel.WIDTH - textLeft - CARD_BORDER - TEXT_PAD_X
	local nameHeight = PodiumRules.lineHeight(NAME_CSS, "display")
	local nameLabel = UIKit.podiumText({
		Name = "MapName",
		Text = string.upper(name),
		css = NAME_CSS,
		kind = "display",
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextYAlignment = Enum.TextYAlignment.Top,
		-- Remonté de 14 px : la ligne Roblox d'Oswald a plus de marge au-dessus des capitales que le CSS (mesuré)
		Position = UDim2.fromOffset(textLeft, CARD_BORDER + TEXT_PAD_Y - 14),
		Size = UDim2.fromOffset(textWidth, nameHeight),
		ZIndex = 3,
		Parent = root,
	})
	local bottomCenter = height - CARD_BORDER - TEXT_PAD_Y - TAG_HEIGHT / 2
	local votes = UIKit.podiumText({
		Name = "Votes",
		Text = "",
		css = VOTES_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = VOTES_COLOR,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(textLeft, bottomCenter),
		Size = UDim2.fromOffset(textWidth / 2, TAG_HEIGHT),
		ZIndex = 3,
		Parent = root,
	})
	local tag, tagFill = UIKit.slant({
		Name = "Tag",
		Color = PC.Ink,
		Stroke = { Color = PC.Text, Thickness = 1.5, Transparency = TAG_BORDER },
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromOffset(textLeft + textWidth, bottomCenter),
		Size = UDim2.fromOffset(2 * TAG_PAD, TAG_HEIGHT),
		ZIndex = 3,
		Parent = root,
	})
	local tagLabel = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = TAG_CSS,
		kind = "display",
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, TAG_HEIGHT),
		ZIndex = 4,
		Parent = tag,
	})
	UIKit.fitWidth(tag, tagLabel, 2 * TAG_PAD)
	local card: Card = {
		root = root,
		border = border,
		thumb = thumb,
		name = nameLabel,
		votes = votes,
		tag = tag,
		tagFill = tagFill,
		tagLabel = tagLabel,
		hovered = false,
	}
	local hit = PodiumPage.hitButton(root, 6)
	hit.MouseEnter:Connect(function()
		card.hovered = true
		paintCard(panel, name, card, false)
	end)
	hit.MouseLeave:Connect(function()
		card.hovered = false
		paintCard(panel, name, card, false)
	end)
	hit.Activated:Connect(function()
		if not panel.onPick or not RoundEndRules.castsVote(name, panel.mine, panel.winner) then
			return
		end
		panel.mine = name
		paint(panel, true)
		panel.onPick(name)
	end)
	return card
end

-- Cette méthode permet de construire le bloc du vote (masqué) dans l'écran de fin lorsque le HUD est initialisé :
-- en-tête (titre, total, décompte) et cadre des cartes, ancré à droite à `right` px du bord et à `top` px du haut, sur
-- le bloc de couleur `slabColor` ; les cartes sont créées à chaque ouverture, selon les maps proposées, dans `available`
-- px de haut.
function MapVotePanel.build(parent: GuiObject, right: number, top: number, available: number, slabColor: Color3): Panel
	local root = UIKit.frame({
		Name = "MapVote",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -right, 0, top),
		Size = UDim2.fromOffset(MapVotePanel.WIDTH, available),
		Visible = false,
		ZIndex = 2,
		Parent = parent,
	})
	UIKit.podiumText({
		Name = "Title",
		Text = "PROCHAINE MAP",
		css = HEADER_CSS,
		kind = "display",
		Size = UDim2.fromOffset(MapVotePanel.WIDTH * 0.6, HEADER_HEIGHT),
		ZIndex = 3,
		Parent = root,
	})
	-- Total des votes puis décompte dans une case d'encre, rangés depuis le bord droit (sans décompte, le total y vient)
	local status = UIKit.frame({
		Name = "Status",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.fromOffset(MapVotePanel.WIDTH, HEADER_HEIGHT),
		Size = UDim2.fromOffset(MapVotePanel.WIDTH * 0.4, TIMER_HEIGHT),
		ZIndex = 3,
		Parent = root,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, TIMER_GAP),
		Parent = status,
	})
	local total = UIKit.podiumText({
		Name = "Total",
		Text = "",
		css = TOTAL_CSS,
		FontFace = PF.BodyBold,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, TIMER_HEIGHT),
		LayoutOrder = 1,
		ZIndex = 3,
		Parent = status,
	})
	local timerBox = UIKit.frame({
		Name = "TimerBox",
		BackgroundColor3 = PC.Ink,
		Size = UDim2.fromOffset(2 * TIMER_PAD, TIMER_HEIGHT),
		LayoutOrder = 2,
		ZIndex = 3,
		Parent = status,
	})
	local timer = UIKit.podiumText({
		Name = "Timer",
		Text = "",
		css = TIMER_CSS,
		kind = "display",
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, TIMER_HEIGHT),
		ZIndex = 4,
		Parent = timerBox,
	})
	UIKit.fitWidth(timerBox, timer, 2 * TIMER_PAD)
	local cards = UIKit.frame({
		Name = "Cards",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, CARDS_TOP),
		Size = UDim2.fromOffset(MapVotePanel.WIDTH, available - CARDS_TOP),
		ZIndex = 2,
		Parent = root,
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
		total = total,
		timerBox = timerBox,
		timer = timer,
		slabColor = slabColor,
		available = available - CARDS_TOP,
		cards = {},
		options = {},
		counts = {},
		mine = nil,
		winner = nil,
		closesAt = 0,
		ticker = nil,
		onPick = nil,
	}
end

-- Cette méthode permet d'écrire le décompte du vote (« 0:08 ») lorsque le bandeau est affiché, chaque quart de seconde
-- jusqu'à la fermeture.
local function tick(panel: Panel)
	while panel.root.Visible and not panel.winner do
		panel.timer.Text = RoundEndRules.timerText(MapVoteRules.secondsLeft(panel.closesAt, os.clock()))
		task.wait(0.25)
	end
end

-- Cette méthode permet de poser une carte par map dans la hauteur disponible lorsque le vote s'ouvre ou qu'une map
-- seule est annoncée.
local function buildCards(panel: Panel, names: { string })
	local pitch = PodiumRules.fitRows(#names, panel.available + CARD_GAP, CARD_HEIGHT + CARD_GAP, CARD_MIN + CARD_GAP)
	for i, name in names do
		panel.cards[name] = buildCard(panel, name, i, (i - 1) * pitch, pitch - CARD_GAP)
	end
end

-- Cette méthode permet de remplacer les compteurs affichés lorsque le serveur envoie les votes comptés.
function MapVotePanel.setCounts(panel: Panel, counts: { [string]: number })
	panel.counts = table.clone(counts)
	paintCounts(panel)
end

-- Cette méthode permet d'ouvrir le vote sur l'écran de fin lorsque la manche se termine avec un vote : une carte par map
-- proposée, compteurs reçus, décompte lancé ; `onPick` envoie le vote du joueur au serveur.
function MapVotePanel.open(panel: Panel, opening: MapVoteRules.Opening, onPick: (string) -> ())
	MapVotePanel.hide(panel)
	panel.options = opening.options
	panel.onPick = onPick
	panel.closesAt = os.clock() + opening.duration
	buildCards(panel, opening.options)
	MapVotePanel.setCounts(panel, opening.counts)
	panel.total.Visible = true
	panel.timerBox.Visible = true
	panel.timer.Text = RoundEndRules.timerText(MapVoteRules.secondsLeft(panel.closesAt, os.clock()))
	paint(panel, false)
	panel.root.Visible = true
	-- Manette : curseur virtuel le temps du vote
	GamepadCursor.request("mapVote", true)
	panel.ticker = task.spawn(tick, panel)
end

-- Cette méthode permet d'annoncer la map suivante sans vote (map forcée, une seule map) lorsque la manche se termine :
-- une seule carte, gagnante, sans compteur ni décompte.
function MapVotePanel.showNext(panel: Panel, name: string)
	MapVotePanel.hide(panel)
	panel.winner = name
	buildCards(panel, { name })
	for _, card in panel.cards do
		card.votes.Text = ""
	end
	panel.total.Visible = false
	panel.timerBox.Visible = false
	paint(panel, false)
	panel.root.Visible = true
end

-- Cette méthode permet de montrer la map gagnante lorsque le serveur ferme le vote : décompte retiré, gagnante cernée de
-- jaune, autres effacées ; plus aucun vote possible.
function MapVotePanel.close(panel: Panel, winner: string, counts: { [string]: number })
	if not panel.root.Visible then
		return
	end
	panel.winner = winner
	MapVotePanel.setCounts(panel, counts)
	panel.timerBox.Visible = false
	GamepadCursor.request("mapVote", false)
	paint(panel, true)
end

-- Cette méthode permet de retirer le bloc du vote lorsque l'écran de fin se ferme ou qu'un nouveau résultat arrive :
-- cartes détruites, décompte arrêté, curseur de manette rendu.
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
	panel.counts = {}
	panel.mine = nil
	panel.winner = nil
	panel.onPick = nil
	GamepadCursor.request("mapVote", false)
end

return MapVotePanel
