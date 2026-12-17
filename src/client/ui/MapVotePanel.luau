-- Vote de la map suivante sur l'écran de fin de manche (#721), refait à l'étape 6 de #772 (sources/Fin.dc.html,
-- Fin-Choisie.dc.html) : sous le tableau, « Vote pour la prochaine map » à gauche et le décompte (« 8 s ») à droite, une
-- barre os de 4 px qui se vide avec le temps, puis une rangée de cartes (image de la map en Crop, bandeau de 48 px en bas
-- avec le nom et le compteur de votes). Au repos l'image est à 0,8 d'opacité ; survolée, ou votée par le joueur, à 1 ;
-- la carte du joueur a son bandeau en os plein, texte Ground. Aucun contour (focus manette : anneau os de UIKit). Un clic
-- vote (changeable tant que le vote est ouvert). À la fermeture : « Prochaine map : {nom} », barre vide, la gagnante à 1
-- avec « Choisie » dans son bandeau os, les autres à 0,3, sans compteur. Sans vote, seule la ligne « Prochaine map :
-- {nom} » est montrée, au même endroit. Construit par RoundHUD dans le bloc de l'écran de fin ; règles et messages dans
-- MapVoteRules.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local Locale = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Locale"))
local MapVoteRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MapVoteRules"))
local UIKit = require(script.Parent.UIKit)
-- Capitales des noms de map, accents compris (comme le text-transform des maquettes)
local LobbyScreenRules = require(script.Parent.LobbyScreenRules)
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

-- Cotes de la maquette (px du bloc de 1280 x 720) : bloc à x = 328, y = 460, 912 de large ; en-tête de 36 px, barre de
-- 4 px à y = 498, cartes à y = 514
MapVotePanel.POSITION = Vector2.new(328, 460)
local WIDTH = MapVoteRules.ROW_WIDTH
local HEADER_HEIGHT = 36
local BAR_TOP = 38
local BAR_HEIGHT = 4
local BAR_TRACK = 0.82 -- piste os à 0,18
local CARDS_TOP = 54
local BAND_HEIGHT = 48
local BAND_PADDING = 14
local BAND_TRANSPARENCY = 0.2 -- Veil à 0,8
-- Opacité de l'image (transparence) : repos 0,8, survolée ou choisie 1, perdante à la fermeture 0,3
local IMAGE_REST = 0.2
local IMAGE_LIT = 0
local IMAGE_LOSER = 0.7
-- Textes à la règle des menus (UITheme.css) : libellé 20/700, décompte Oswald 24, nom et compteur Oswald 22
local HEADER_SIZE = UITheme.css(20)
local TIMER_SIZE = UITheme.css(24)
local NAME_SIZE = UITheme.css(22)
local VOTE_TITLE = "Vote pour la prochaine map"
local NEXT_TITLE = "Prochaine map : {name}"
local CHOSEN = "Choisie"

type Card = {
	root: ImageButton,
	band: Frame,
	name: TextLabel,
	count: TextLabel,
	hovered: boolean,
}

export type Panel = {
	root: Frame,
	cardsFrame: Frame,
	header: TextLabel,
	timer: TextLabel,
	bar: Frame,
	fill: Frame,
	fillTween: Tween?,
	cards: { [string]: Card },
	counts: { [string]: number },
	options: { string },
	mine: string?,
	winner: string?,
	closesAt: number,
	ticker: thread?,
	onPick: ((string) -> ())?,
}

-- Cette méthode permet de donner l'aspect d'une carte (transparence de l'image, bandeau os ou sombre, texte du compteur)
-- lorsque son état change : gagnante ou perdante après la fermeture, sinon votée, survolée ou au repos.
local function lookOf(panel: Panel, name: string, card: Card): (number, boolean, string)
	local count = tostring(panel.counts[name] or 0)
	if panel.winner then
		if name == panel.winner then
			return IMAGE_LIT, true, LobbyScreenRules.upper(Locale.t(CHOSEN)) -- bandeau en capitales (maquette)
		end
		return IMAGE_LOSER, false, ""
	end
	if name == panel.mine then
		return IMAGE_LIT, true, count
	end
	return if card.hovered then IMAGE_LIT else IMAGE_REST, false, count
end

-- Cette méthode permet de redessiner chaque carte lorsque le vote, le survol, les compteurs ou la fermeture changent ;
-- `animate` passe par un fondu court (sinon valeurs posées tout de suite, avant le fondu d'entrée de l'écran).
local function paint(panel: Panel, animate: boolean)
	for name, card in panel.cards do
		local image, lit, count = lookOf(panel, name, card)
		card.count.Text = count
		local band = {
			BackgroundColor3 = if lit then C.Bone else C.Veil,
			BackgroundTransparency = if lit then 0 else BAND_TRANSPARENCY,
		}
		local ink = { TextColor3 = if lit then C.Ground else C.Bone }
		if animate then
			UIKit.tween(card.root, Motion.Hover, { ImageTransparency = image })
			UIKit.tween(card.band, Motion.Hover, band)
			UIKit.tween(card.name, Motion.Hover, ink)
			UIKit.tween(card.count, Motion.Hover, ink)
		else
			card.root.ImageTransparency = image
			card.band.BackgroundColor3 = band.BackgroundColor3
			card.band.BackgroundTransparency = band.BackgroundTransparency
			card.name.TextColor3 = ink.TextColor3
			card.count.TextColor3 = ink.TextColor3
		end
	end
end

-- Cette méthode permet de construire la carte d'une map (image cliquable, bandeau avec nom et compteur) lorsque le vote
-- s'ouvre ; `x` place la carte dans la rangée, `size` sa taille (MapVoteRules.cardSize).
local function buildCard(panel: Panel, name: string, x: number, size: Vector2): Card
	local root = UIKit.create("ImageButton", {
		Name = name,
		AutoButtonColor = false,
		BorderSizePixel = 0,
		BackgroundColor3 = C.Night,
		Image = MapVotePanel.THUMBNAILS[name] or "",
		ImageTransparency = IMAGE_REST,
		ScaleType = Enum.ScaleType.Crop,
		Position = UDim2.fromOffset(x, 0),
		Size = UDim2.fromOffset(size.X, size.Y),
		Parent = panel.cardsFrame,
	}) :: ImageButton
	UIKit.setFocusRing(root)
	local band = UIKit.frame({
		Name = "Band",
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = BAND_TRANSPARENCY,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, BAND_HEIGHT),
		Parent = root,
	})
	local nameLabel = UIKit.text({
		Name = "MapName",
		Text = LobbyScreenRules.upper(name),
		FontFace = F.Display,
		TextSize = NAME_SIZE,
		TextColor3 = C.Bone,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(BAND_PADDING, 0),
		Size = UDim2.new(0.62, -BAND_PADDING, 1, 0),
		Parent = band,
	})
	local count = UIKit.text({
		Name = "Count",
		Text = "0",
		FontFace = F.Display,
		TextSize = NAME_SIZE,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -BAND_PADDING, 0, 0),
		Size = UDim2.new(0.38, -BAND_PADDING, 1, 0),
		Parent = band,
	})
	local card: Card = { root = root, band = band, name = nameLabel, count = count, hovered = false }
	root.MouseEnter:Connect(function()
		card.hovered = true
		paint(panel, true)
	end)
	root.MouseLeave:Connect(function()
		card.hovered = false
		paint(panel, true)
	end)
	root.Activated:Connect(function()
		if panel.winner or panel.mine == name or not panel.onPick then
			return
		end
		panel.mine = name
		paint(panel, true)
		panel.onPick(name)
	end)
	return card
end

-- Cette méthode permet de construire le bloc du vote (masqué) dans le bloc de l'écran de fin lorsque le HUD est
-- initialisé ; les cartes sont créées à chaque ouverture, selon les maps proposées.
function MapVotePanel.build(parent: GuiObject): Panel
	local root = UIKit.frame({
		Name = "MapVote",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(MapVotePanel.POSITION.X, MapVotePanel.POSITION.Y),
		Size = UDim2.fromOffset(WIDTH, 720 - MapVotePanel.POSITION.Y),
		Visible = false,
		Parent = parent,
	})
	local header = UIKit.text({
		Name = "Title",
		Text = "",
		FontFace = F.BodyBold,
		TextSize = HEADER_SIZE,
		TextColor3 = C.Bone,
		Size = UDim2.new(1, -120, 0, HEADER_HEIGHT),
		Parent = root,
	})
	local timer = UIKit.text({
		Name = "Timer",
		Text = "",
		FontFace = F.Display,
		TextSize = TIMER_SIZE,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(120, HEADER_HEIGHT),
		Parent = root,
	})
	local bar = UIKit.frame({
		Name = "Bar",
		BackgroundColor3 = C.Bone,
		BackgroundTransparency = BAR_TRACK,
		Position = UDim2.fromOffset(0, BAR_TOP),
		Size = UDim2.new(1, 0, 0, BAR_HEIGHT),
		Parent = root,
	})
	local fill = UIKit.frame({ Name = "Fill", BackgroundColor3 = C.Bone, Size = UDim2.fromScale(0, 1), Parent = bar })
	local cards = UIKit.frame({
		Name = "Cards",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, CARDS_TOP),
		Size = UDim2.new(1, 0, 1, -CARDS_TOP),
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
		header = header,
		timer = timer,
		bar = bar,
		fill = fill,
		fillTween = nil,
		cards = {},
		counts = {},
		options = {},
		mine = nil,
		winner = nil,
		closesAt = 0,
		ticker = nil,
		onPick = nil,
	}
end

-- Cette méthode permet d'écrire le décompte du vote (« 8 s ») lorsque l'écran de fin est affiché, chaque quart de
-- seconde jusqu'à la fermeture.
local function tick(panel: Panel)
	while panel.root.Visible and not panel.winner do
		Locale.apply(panel.timer, "{n} s", { n = MapVoteRules.secondsLeft(panel.closesAt, os.clock()) })
		task.wait(0.25)
	end
end

-- Cette méthode permet d'arrêter la barre du décompte et de la poser à `fraction` (0 vide, 1 pleine) lorsque le vote
-- s'ouvre, se ferme ou disparaît.
local function stopBar(panel: Panel, fraction: number)
	if panel.fillTween then
		panel.fillTween:Cancel()
		panel.fillTween = nil
	end
	panel.fill.Size = UDim2.fromScale(fraction, 1)
end

-- Cette méthode permet de remplacer les compteurs affichés lorsque le serveur envoie les votes comptés.
function MapVotePanel.setCounts(panel: Panel, counts: { [string]: number })
	panel.counts = counts
	paint(panel, false)
end

-- Cette méthode permet d'ouvrir le vote sur l'écran de fin lorsque la manche se termine avec un vote : une carte par
-- map proposée (une rangée, MapVoteRules.cardSize), compteurs à zéro, décompte et barre lancés ; `onPick` envoie le
-- vote du joueur au serveur. Appelée avant le fondu d'entrée de l'écran, qui part de ces valeurs.
function MapVotePanel.open(panel: Panel, opening: MapVoteRules.Opening, onPick: (string) -> ())
	MapVotePanel.hide(panel)
	panel.options = opening.options
	panel.onPick = onPick
	panel.closesAt = os.clock() + opening.duration
	local width, height = MapVoteRules.cardSize(#opening.options)
	for i, name in opening.options do
		local x = (i - 1) * (width + MapVoteRules.CARD_GAP)
		panel.cards[name] = buildCard(panel, name, x, Vector2.new(width, height))
	end
	panel.counts = opening.counts
	Locale.apply(panel.header, VOTE_TITLE)
	panel.timer.Visible = true
	panel.bar.Visible = true
	Locale.apply(panel.timer, "{n} s", { n = MapVoteRules.secondsLeft(panel.closesAt, os.clock()) })
	-- Barre : pleine à l'ouverture, vide à la fin du temps (ou à la fermeture anticipée)
	stopBar(panel, 1)
	local info = TweenInfo.new(opening.duration, Enum.EasingStyle.Linear)
	panel.fillTween = UIKit.tween(panel.fill, info, { Size = UDim2.fromScale(0, 1) })
	paint(panel, false)
	panel.root.Visible = true
	-- Manette : curseur virtuel le temps du vote
	GamepadCursor.request("mapVote", true)
	panel.ticker = task.spawn(tick, panel)
end

-- Cette méthode permet de montrer la map gagnante lorsque le serveur ferme le vote : « Prochaine map : {nom} », barre
-- vide, décompte retiré, gagnante « Choisie » en os, autres effacées ; plus aucun vote possible.
function MapVotePanel.close(panel: Panel, winner: string, counts: { [string]: number })
	if not panel.root.Visible then
		return
	end
	panel.winner = winner
	panel.counts = counts
	Locale.apply(panel.header, NEXT_TITLE, { name = winner })
	panel.timer.Visible = false
	stopBar(panel, 0)
	GamepadCursor.request("mapVote", false)
	paint(panel, true)
end

-- Cette méthode permet d'annoncer la map suivante sans vote (une seule map, map forcée) lorsque l'écran de fin s'ouvre :
-- la ligne « Prochaine map : {nom} » seule, au même endroit, sans cartes ni barre.
function MapVotePanel.showNext(panel: Panel, name: string)
	MapVotePanel.hide(panel)
	Locale.apply(panel.header, NEXT_TITLE, { name = name })
	panel.timer.Visible = false
	panel.bar.Visible = false
	panel.root.Visible = true
end

-- Cette méthode permet de retirer le bloc du vote lorsque l'écran de fin se ferme ou qu'un nouveau résultat arrive :
-- cartes détruites, décompte et barre arrêtés, curseur de manette rendu.
function MapVotePanel.hide(panel: Panel)
	panel.root.Visible = false
	if panel.ticker then
		task.cancel(panel.ticker)
		panel.ticker = nil
	end
	stopBar(panel, 0)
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
