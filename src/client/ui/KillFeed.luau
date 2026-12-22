-- Kill feed (#102) en haut à droite, charte « Podium » (maquette G-HUD, docs/ui.md « HUD en partie (charte Podium) ») :
-- une pastille inclinée d'encre de 39 px par mort (tueur, arme suivie de l'icône du tir à la tête s'il y a lieu,
-- victime ; mort sans tueur : victime puis « CHUTE », HUDRules.killFeedParts), la plus récente en haut,
-- HUDRules.KILL_FEED_MAX lignes pendant HUDRules.KILL_FEED_DURATION s. Les lignes du joueur local (tueur ou victime)
-- ont un filet jaune à gauche et son nom en jaune.
-- Le feed du HUD est une instance (`init`, `add`, `setVisible`) ; les clips (#534, #586) en montent une autre dans leur
-- interface (`mount`, `push`, `destroy`), même rendu. Seules les nouvelles lignes sont construites (#606).
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local PerfMarkers = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PerfMarkers"))
local ParticipantRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ParticipantRules"))
local UIKit = require(script.Parent.UIKit)
local HUDRules = require(script.Parent.HUDRules)

local C = UITheme.Colors
local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts

-- Cotes de la maquette (px à 1080p, G-HUD.html) : pastilles de 39 px tous les 45, à 36 px du bord droit et 24 du haut
local ROW_HEIGHT = 39
local ROW_PITCH = 45
local MARGIN_TOP = 24
local MARGIN_RIGHT = 36
local WIDTH = 720
local PAD = 18
local BORDER = 4 -- filet jaune des lignes du joueur
local PART_GAP = 12
local NAME_CSS = 20
local DETAIL_CSS = 16
local MINE_INK = 0.28 -- encre à 72 %
local OTHER_INK = 0.4 -- encre à 60 %
local VICTIM_COLOR = Color3.fromRGB(201, 205, 212) -- #C9CDD4
local MINE_VICTIM_COLOR = Color3.fromRGB(230, 232, 236) -- #E6E8EC
-- Icône du tir à la tête (#365) après le libellé de l'arme, un peu plus haute que ses lettres
local ICON_SIZE = 24
local ICON_GAP = 6
-- Clips (#534, #586) : leur racine est à l'échelle d'une maquette de 720 px de haut, le feed y est réduit d'autant
local CLIP_UNITS = 720 / 1080

local KillFeed = {}

-- Liste de lignes posée dans une interface ; `rows` : la ligne affichée de chaque mort encore listée (#606 : seules les
-- nouvelles sont construites)
export type Feed = {
	root: GuiObject,
	list: Frame,
	entries: { HUDRules.KillFeedEntry },
	rows: { [HUDRules.KillFeedEntry]: Frame },
	alive: boolean,
}

-- Mort à ajouter à un feed (sans l'instant d'affichage, posé à l'ajout)
export type FeedLine = {
	killer: string?,
	killerIsBot: boolean?,
	victim: string,
	victimIsBot: boolean?,
	weapon: string?,
	headshot: boolean,
	mine: boolean,
}

local gui: ScreenGui? = nil
local hud: Feed? = nil
local shown = false -- règle HUDRules.killFeedVisible, posée par GameStateController
local hidden = false -- HUD masqué par le joueur (HUDRules.hudHidden) : le feed continue de se remplir, sans s'afficher

local escape = HUDRules.escapeRichText

-- Cette méthode permet d'écrire un texte en couleur RichText lorsqu'un nom est composé.
local function paint(text: string, color: Color3): string
	return string.format('<font color="#%s">%s</font>', color:ToHex(), text)
end

-- Cette méthode permet de composer un nom lorsqu'une ligne est construite : préfixe BOT atténué devant un bot (décision
-- 5 de #133), nom du joueur local en jaune, tueur en blanc, victime en gris clair.
local function nameText(part: HUDRules.KillFeedPart, mine: boolean): string
	local color = if part.isMe
		then PC.Signal
		elseif part.role == "killer" then PC.Text
		elseif mine then MINE_VICTIM_COLOR
		else VICTIM_COLOR
	local painted = paint(escape(part.text), color)
	return if part.isBot then paint(ParticipantRules.BOT_PREFIX, C.Muted) .. " " .. painted else painted
end

-- Cette méthode permet de poser un morceau de texte d'une ligne (largeur selon le texte) lorsqu'elle est construite.
local function textPart(parent: GuiObject, order: number, text: string, css: number, color: Color3)
	UIKit.podiumText({
		Name = "Part" .. order,
		RichText = true,
		Text = text,
		css = css,
		FontFace = PF.BodyBold,
		TextColor3 = color,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, ROW_HEIGHT),
		LayoutOrder = order,
		ZIndex = 2,
		Parent = parent,
	})
end

-- Cette méthode permet de poser les morceaux d'une ligne de gauche à droite (HUDRules.killFeedParts) lorsqu'elle est
-- affichée ; l'icône du tir à la tête suit l'arme (#365), elle ne passe pas dans un texte RichText.
local function buildLine(line: Frame, entry: HUDRules.KillFeedEntry)
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, PART_GAP),
		Parent = line,
	})
	for order, part in HUDRules.killFeedParts(entry) do
		if part.kind == "name" then
			textPart(line, order, nameText(part, entry.mine), NAME_CSS, PC.Text)
		else
			local detail = UIKit.frame({
				Name = "Detail",
				BackgroundTransparency = 1,
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, ROW_HEIGHT),
				LayoutOrder = order,
				ZIndex = 2,
				Parent = line,
			})
			UIKit.create("UIListLayout", {
				FillDirection = Enum.FillDirection.Horizontal,
				VerticalAlignment = Enum.VerticalAlignment.Center,
				SortOrder = Enum.SortOrder.LayoutOrder,
				Padding = UDim.new(0, ICON_GAP),
				Parent = detail,
			})
			if part.text ~= "" then
				textPart(detail, 1, escape(part.text), DETAIL_CSS, PC.Text2)
			end
			if part.headshot then
				UIKit.headshotIcon(detail, ICON_SIZE, 1, { LayoutOrder = 2, ZIndex = 2 })
			end
		end
	end
end

-- Cette méthode permet de construire une ligne du feed (pastille inclinée, filet jaune si elle concerne le joueur,
-- morceaux de texte) lorsqu'une nouvelle mort y est affichée ; `render` la place ensuite à son rang.
local function buildRow(feed: Feed, entry: HUDRules.KillFeedEntry): Frame
	local row = UIKit.frame({
		Name = "Row",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, ROW_HEIGHT),
		Parent = feed.list,
	})
	local left = PAD + (if entry.mine then BORDER else 0)
	local pill = UIKit.slant({
		Name = "Pill",
		Color = PC.Ink,
		Transparency = if entry.mine then MINE_INK else OTHER_INK,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(2 * PAD, ROW_HEIGHT),
		Parent = row,
	})
	if entry.mine then
		UIKit.slant({
			Name = "Border",
			Color = PC.Signal,
			Size = UDim2.fromOffset(BORDER, ROW_HEIGHT),
			ZIndex = 1,
			Parent = pill,
		})
	end
	local line = UIKit.frame({
		Name = "Line",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(left, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, ROW_HEIGHT),
		ZIndex = 2,
		Parent = pill,
	})
	buildLine(line, entry)
	-- Largeur de la pastille sur son contenu, connue une fois les textes mesurés (rapport écran / maquette de la liste)
	local function fit()
		local units = feed.list.AbsoluteSize.X / WIDTH
		if units > 0 then
			pill.Size = UDim2.fromOffset(line.AbsoluteSize.X / units + left + PAD, ROW_HEIGHT)
		end
	end
	fit()
	line:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	return row
end

-- Cette méthode permet de mettre un feed à jour lorsqu'une mort arrive ou qu'une ligne expire (rien s'il a été détruit) :
-- lignes sorties détruites, seules les nouvelles construites, chacune replacée à son rang (#606).
local function renderFeed(feed: Feed)
	if not feed.alive then
		return
	end
	feed.entries = HUDRules.pruneKillFeed(feed.entries, os.clock())
	local kept: { [HUDRules.KillFeedEntry]: boolean } = {}
	for _, entry in feed.entries do
		kept[entry] = true
	end
	for entry, row in feed.rows do
		if not kept[entry] then
			row:Destroy()
			feed.rows[entry] = nil
		end
	end
	for i, entry in feed.entries do
		local row = feed.rows[entry]
		if not row then
			row = buildRow(feed, entry)
			feed.rows[entry] = row
		end
		row.Name = "Row" .. i
		row.Position = UDim2.fromOffset(0, (i - 1) * ROW_PITCH)
	end
end

local render = PerfMarkers.wrap("kill : feed", renderFeed)

-- Cette méthode permet de poser un feed vide dans une interface lorsqu'elle se construit (HUD, clips) : liste ancrée en
-- haut à droite à `position`, dans `root`. `podium` : racine aux cotes 1080p (HUD) ; sinon racine de 720 px (clips), le
-- feed y est réduit pour garder ses proportions.
function KillFeed.mount(root: GuiObject, position: UDim2, podium: boolean?): Feed
	local list = UIKit.frame({
		Name = "KillFeedList",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = position,
		Size = UDim2.fromOffset(WIDTH, ROW_PITCH * HUDRules.KILL_FEED_MAX),
		Parent = root,
	}) :: Frame
	if not podium then
		UIKit.create("UIScale", { Scale = CLIP_UNITS, Parent = list })
	end
	return { root = root, list = list, entries = {}, rows = {}, alive = true }
end

-- Cette méthode permet d'ajouter une mort à un feed lorsqu'elle arrive ; la ligne disparaît d'elle-même après
-- KILL_FEED_DURATION ; `me` dit si le tueur ou la victime est le joueur local (son nom en jaune).
function KillFeed.push(feed: Feed, line: FeedLine, me: { killer: boolean, victim: boolean }?)
	local now = os.clock()
	feed.entries = HUDRules.pushKillFeed(feed.entries, {
		killer = line.killer,
		killerIsBot = line.killerIsBot,
		victim = line.victim,
		victimIsBot = line.victimIsBot,
		weapon = line.weapon,
		headshot = line.headshot,
		mine = line.mine,
		killerIsMe = me ~= nil and me.killer,
		victimIsMe = me ~= nil and me.victim,
		at = now,
	}, now)
	render(feed)
	task.delay(HUDRules.KILL_FEED_DURATION + 0.05, render, feed)
end

-- Cette méthode permet de vider un feed lorsqu'il ne doit plus montrer d'anciennes morts.
function KillFeed.clear(feed: Feed)
	if #feed.entries > 0 then
		feed.entries = {}
		render(feed)
	end
end

-- Cette méthode permet de détruire un feed lorsque son interface disparaît : les rafraîchissements en attente n'y
-- touchent plus.
function KillFeed.destroy(feed: Feed)
	feed.alive = false
	feed.entries = {}
	feed.rows = {}
	feed.list:Destroy()
end

-- Cette méthode permet de créer le feed du HUD (masqué, racine de bord à l'échelle 1080p) lorsque le client démarre.
function KillFeed.init()
	local screen = UIKit.create("ScreenGui", {
		Name = "KillFeed",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	local scaled = UIKit.scaledRoot(screen, true, true)
	hud = KillFeed.mount(scaled, UDim2.new(1, -MARGIN_RIGHT, 0, MARGIN_TOP), true)
	gui = screen
	-- Icône de tête chargée d'avance : chargée à sa première apparition, elle manquerait à la première ligne (#364)
	task.spawn(function()
		pcall(ContentProvider.PreloadAsync, ContentProvider, { UIKit.HEADSHOT_IMAGE })
	end)
end

-- Cette méthode permet d'ajouter une mort au feed du HUD lorsque PlayerDied arrive ; le nom du joueur local s'y écrit
-- en jaune.
function KillFeed.add(death: HUDRules.Death)
	if not hud then
		return
	end
	local localId = Players.LocalPlayer.UserId
	KillFeed.push(hud, death, {
		killer = death.killer ~= nil and not death.killerIsBot and death.killerId == localId,
		victim = not death.victimIsBot and death.victimId == localId,
	})
end

-- Cette méthode permet d'afficher ou masquer le feed du HUD lorsque l'état client change (HUDRules.killFeedVisible) ;
-- masqué, il est vidé pour ne pas montrer d'anciennes morts à la partie suivante.
function KillFeed.setVisible(show: boolean)
	shown = show
	if not gui or not hud then
		return
	end
	gui.Enabled = shown and not hidden
	if not show then
		KillFeed.clear(hud)
	end
end

-- Cette méthode permet de masquer le feed du HUD, ou de le rendre à sa visibilité, lorsque le joueur masque ou montre
-- le HUD de partie (touche `hudKey`) ; les lignes ne sont pas vidées.
function KillFeed.setHidden(isHidden: boolean)
	hidden = isHidden
	if gui then
		gui.Enabled = shown and not hidden
	end
end

return KillFeed
