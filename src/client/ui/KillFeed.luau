-- Kill feed (#102) en haut à droite : une ligne par mort (tueur en os, silhouette de l'arme suivie de l'icône du tir à
-- la tête s'il y a lieu, victime en os ; « BOT » atténué devant un bot ; #772 étape 5), la plus récente
-- en haut, HUDRules.KILL_FEED_MAX lignes pendant HUDRules.KILL_FEED_DURATION s. Les lignes où le joueur local est tueur
-- ou victime sont posées sur une bande rouge d'impact droite. Une mort sans tueur : victime puis « Chute », sans
-- silhouette. Silhouettes : un rendu par arme, construit une fois puis cloné par ligne (`silhouetteTemplate`).
-- Le feed du HUD est une instance (`init`, `add`, `setVisible`) ; le clip de la partie (#534) en monte une autre dans
-- son interface (`mount`, `push`, `destroy`), même rendu.
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local Locale = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Locale"))
local PerfMarkers = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PerfMarkers"))
local ParticipantRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ParticipantRules"))
local UIKit = require(script.Parent.UIKit)
local HUDRules = require(script.Parent.HUDRules)
local InputDevice = require(script.Parent.Parent.input.InputDevice)

local C = UITheme.Colors
local F = UITheme.Fonts

local ROW_HEIGHT = 28
local MARGIN_TOP = 64 -- sous la barre Roblox
local MARGIN_RIGHT = 20
-- Tactile : bord droit du feed 12 px à gauche du bouton Scores (centre à 120 du bord, 56 px de diamètre : 148 px)
local TOUCH_MARGIN_RIGHT = 160
local WIDTH = 420
local NAME_SIZE = 18
local SHADOW = 2 -- décalage de l'ombre des textes et de l'icône
local PART_GAP = 10 -- entre tueur, arme, icône de tête et victime (sources/Jeu-Hud.dc.html)
-- Icône du tir à la tête (#365) après la silhouette de l'arme
local ICON_SIZE = 20
-- Hauteur du cadre de la silhouette : l'arme y est cadrée par sa longueur (HUDRules.FEED_SILHOUETTE)
local SILHOUETTE_HEIGHT = 24

local KillFeed = {}

-- Liste de lignes posée dans une interface ; `root` porte l'attribut Scale de UIKit.scaledRoot (largeur de la bande) ;
-- `rows` : la ligne affichée de chaque mort encore listée (#606 : seules les nouvelles sont construites)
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

-- Rendus de silhouette par arme et largeur, construits une fois (hors de l'écran) puis clonés par ligne
local silhouettes: { [string]: ViewportFrame } = {}
local silhouetteFactory: Frame? = nil

-- Cette méthode permet de colorer et d'alléger « BOT » (TextSoft, demi-gras) en RichText lorsqu'un nom est composé ;
-- sans couleur pour l'ombre, que les couleurs écraseraient.
local function botPrefix(colored: boolean): string
	if not colored then
		return ParticipantRules.BOT_PREFIX
	end
	return UIKit.richFont(ParticipantRules.BOT_PREFIX, { color = "#" .. C.TextSoft:ToHex(), weight = "semibold" })
end

-- Cette méthode permet de composer le nom d'un tueur ou d'une victime lorsqu'une ligne est construite : préfixe BOT
-- atténué devant le nom d'un bot, il se lit sans prendre le pas sur le nom (décision 5 de #133).
local function nameText(text: string, isBot: boolean?, colored: boolean): string
	return if isBot then botPrefix(colored) .. " " .. escape(text) else escape(text)
end

-- Cette méthode permet de retrouver le viewmodel d'une arme du fil (attribut ViewmodelName de son Tool, sinon son nom)
-- lorsqu'une silhouette est demandée.
local function viewmodelOf(weapon: string): string
	local tools = ReplicatedStorage:FindFirstChild("Tools")
	local tool = tools and tools:FindFirstChild(weapon)
	local name = tool and tool:GetAttribute("ViewmodelName")
	return if type(name) == "string" then name else weapon
end

-- Cette méthode permet de donner le rendu de silhouette d'une arme à une taille (os, sans ombre) lorsqu'une ligne en a
-- besoin : construit une fois par arme et taille (UIKit.weaponSilhouette clone les MeshParts), puis cloné.
local function silhouetteTemplate(weapon: string, size: Vector2): ViewportFrame
	local viewmodel = viewmodelOf(weapon)
	local key = string.format("%s:%dx%d", viewmodel, size.X, size.Y)
	local cached = silhouettes[key]
	if cached then
		return cached
	end
	if not silhouetteFactory then
		silhouetteFactory = UIKit.frame({ Name = "SilhouetteFactory", BackgroundTransparency = 1 })
	end
	local viewport = UIKit.weaponSilhouette(silhouetteFactory :: Frame, viewmodel, size.X / size.Y)
	viewport.ImageColor3 = C.Bone
	viewport.Parent = nil
	silhouettes[key] = viewport
	return viewport
end

-- Cette méthode permet de poser dans `parent` la silhouette os d'une arme (clone du rendu en cache, plein cadre) lorsque
-- le fil des kills ou l'écran de mort (#772 étape 5) la montre ; `size` : taille du cadre, px de maquette.
function KillFeed.silhouette(parent: GuiObject, weapon: string, size: Vector2): ViewportFrame
	local viewport = silhouetteTemplate(weapon, size):Clone()
	viewport.CurrentCamera = viewport:FindFirstChildOfClass("Camera")
	viewport.Parent = parent
	return viewport
end

-- Cette méthode permet de poser la silhouette de l'arme d'une ligne (clone du rendu en cache) lorsqu'elle est construite.
local function weaponPart(parent: GuiObject, weapon: string, width: number)
	local holder = UIKit.frame({
		Name = "Weapon",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(width, SILHOUETTE_HEIGHT),
		LayoutOrder = 2,
		Parent = parent,
	})
	KillFeed.silhouette(holder, weapon, Vector2.new(width, SILHOUETTE_HEIGHT))
end

-- Cette méthode permet de poser un morceau de ligne (texte à ombre noire, largeur selon le texte) lorsqu'une ligne est
-- construite ; `raw` est le même texte sans couleurs, pour l'ombre que les couleurs RichText écraseraient.
local function linePart(parent: GuiObject, name: string, order: number, text: string, raw: string, size: number)
	local holder = UIKit.frame({
		Name = name,
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, ROW_HEIGHT),
		LayoutOrder = order,
		Parent = parent,
	})
	local _, shadow = UIKit.shadowedText(holder, {
		Name = "Text",
		RichText = true,
		Text = text,
		FontFace = F.BodyBold,
		TextSize = size,
		TextColor3 = C.Bone,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, ROW_HEIGHT),
		ZIndex = 2,
	}, SHADOW)
	shadow.Text = raw
	shadow.ZIndex = 1
end

-- Cette méthode permet de poser les morceaux d'une ligne de gauche à droite (tueur, silhouette de l'arme, icône du tir à
-- la tête, victime ; sans tueur : victime puis « Chute ») lorsqu'elle est affichée ; l'icône remplace le mot « TÊTE »
-- (#365), elle ne passe pas dans un texte RichText.
local function buildLine(line: Frame, entry: HUDRules.KillFeedEntry)
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, PART_GAP),
		Parent = line,
	})
	if entry.killer then
		linePart(
			line,
			"Killer",
			1,
			nameText(entry.killer, entry.killerIsBot, true),
			nameText(entry.killer, entry.killerIsBot, false),
			NAME_SIZE
		)
		local width = HUDRules.feedSilhouetteWidth(entry.weapon)
		if width and entry.weapon then
			weaponPart(line, entry.weapon, width)
		end
		if entry.headshot then
			UIKit.headshotIcon(line, ICON_SIZE, SHADOW, { LayoutOrder = 3 }, C.Bone)
		end
	else
		-- Chute (HUDRules.killDetail sans tueur) : en os après la victime
		local fall = Locale.t((HUDRules.killDetail(nil, entry.weapon, entry.headshot)))
		linePart(line, "Fall", 5, escape(fall), escape(fall), NAME_SIZE)
	end
	linePart(
		line,
		"Victim",
		4,
		nameText(entry.victim, entry.victimIsBot, true),
		nameText(entry.victim, entry.victimIsBot, false),
		NAME_SIZE
	)
end

-- Cette méthode permet de construire une ligne du feed (morceaux à ombre, bande rouge si elle concerne le joueur)
-- lorsqu'une nouvelle mort y est affichée ; `render` la place ensuite à son rang.
local function buildRow(feed: Feed, entry: HUDRules.KillFeedEntry): Frame
	local root = feed.root
	local row = UIKit.frame({
		Name = "Row",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, ROW_HEIGHT),
		Parent = feed.list,
	})
	local band = nil
	if entry.mine then
		band = UIKit.frame({
			Name = "MeBand",
			BackgroundColor3 = C.HitRed,
			BackgroundTransparency = 0.2,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, 8, 0.5, 0),
			Size = UDim2.fromOffset(0, ROW_HEIGHT - 4),
			Parent = row,
		})
		UIKit.create("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.35, 0.35),
				NumberSequenceKeypoint.new(1, 0),
			}),
			Parent = band,
		})
	end
	local line = UIKit.frame({
		Name = "Line",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, ROW_HEIGHT),
		Parent = row,
	})
	buildLine(line, entry)
	if band then
		-- La largeur de la ligne n'est connue qu'une fois les textes mesurés ; AbsoluteSize compte l'échelle du HUD
		local function fitBand()
			local scale = root:GetAttribute("Scale") or 1
			band.Size = UDim2.fromOffset(line.AbsoluteSize.X / scale + 40, ROW_HEIGHT - 4)
		end
		fitBand()
		line:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitBand)
	end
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
		row.Position = UDim2.fromOffset(0, (i - 1) * ROW_HEIGHT)
	end
end

local render = PerfMarkers.wrap("kill : feed", renderFeed)

-- Cette méthode permet de poser un feed vide dans une interface lorsqu'elle se construit (HUD, clip de la partie) :
-- liste ancrée en haut à droite à `position`, dans `root` (racine de UIKit.scaledRoot).
function KillFeed.mount(root: GuiObject, position: UDim2): Feed
	local list = UIKit.frame({
		Name = "KillFeedList",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = position,
		Size = UDim2.fromOffset(WIDTH, ROW_HEIGHT * HUDRules.KILL_FEED_MAX),
		Parent = root,
	}) :: Frame
	return { root = root, list = list, entries = {}, rows = {}, alive = true }
end

-- Cette méthode permet d'ajouter une mort à un feed lorsqu'elle arrive ; la ligne disparaît d'elle-même après
-- KILL_FEED_DURATION.
function KillFeed.push(feed: Feed, line: FeedLine)
	local now = os.clock()
	feed.entries = HUDRules.pushKillFeed(feed.entries, {
		killer = line.killer,
		killerIsBot = line.killerIsBot,
		victim = line.victim,
		victimIsBot = line.victimIsBot,
		weapon = line.weapon,
		headshot = line.headshot,
		mine = line.mine,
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

-- Cette méthode permet de créer le feed du HUD (masqué) lorsque le client démarre.
function KillFeed.init()
	local screen = UIKit.create("ScreenGui", {
		Name = "KillFeed",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	local scaled = UIKit.scaledRoot(screen, true)
	local feed = KillFeed.mount(scaled, UDim2.new(1, -MARGIN_RIGHT, 0, MARGIN_TOP))
	hud = feed
	gui = screen
	-- Tactile (#772 étape 6, décision de l'utilisateur du 17/12) : même hauteur, décalé à gauche des boutons Scores et
	-- Menu. Leur racine ne suit pas l'échelle du HUD : la marge est rendue en px de la racine du feed, qui la suit
	local hudFactor = 1
	-- Cette méthode permet de placer le feed du HUD selon l'appareil et l'échelle du HUD lorsqu'ils changent.
	local function place()
		local margin = if InputDevice.get() == "touch" then TOUCH_MARGIN_RIGHT / hudFactor else MARGIN_RIGHT
		feed.list.Position = UDim2.new(1, -margin, 0, MARGIN_TOP)
	end
	UIKit.onHudScale(scaled, function(factor)
		hudFactor = if factor > 0 then factor else 1
		place()
	end)
	InputDevice.onChanged(place)
	-- Icône de tête chargée d'avance : chargée à sa première apparition, elle manquerait à la première ligne (#364)
	task.spawn(function()
		pcall(ContentProvider.PreloadAsync, ContentProvider, { UIKit.HEADSHOT_IMAGE })
	end)
end

-- Cette méthode permet d'ajouter une mort au feed du HUD lorsque PlayerDied arrive.
function KillFeed.add(death: HUDRules.Death)
	if hud then
		KillFeed.push(hud, death)
	end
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
