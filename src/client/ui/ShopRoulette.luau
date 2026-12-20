-- Roulette d'ouverture d'une caisse en charte « Podium » (décision de l'utilisateur, 20/12 : à la place de la salle 3D,
-- docs/ui.md « Roulette d'ouverture ») : une couche PLEIN ÉCRAN posée par-dessus tout le menu (barre du haut, page du
-- shop, récompense du jour ; retour de l'utilisateur : « il faut que ce soit en plein écran »). Sur le fond du bloc
-- étendu à tout l'écran, une bande droite de cartes de skins (le contenu de la caisse) défile, ralentit et s'arrête sous
-- un repère jaune sur le skin tiré par le serveur, puis l'écran de résultat (dans la page) prend la suite. La bande est
-- faite pendant la demande au serveur (`prepare`), la carte du gagnant seulement à la réponse (`play`) ; une image ne
-- fait que déplacer la bande. Un clic ou une touche passe au résultat. Règles (composition, distance, mouvement, durée,
-- couverture de l'écran) : ShopScreenRules, testées.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local InventoryRules = require(Shared:WaitForChild("InventoryRules"))
local Locale = require(Shared:WaitForChild("Locale"))
local ShopCatalog = require(Shared:WaitForChild("ShopCatalog"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local PodiumRules = require(script.Parent.PodiumRules)
local Rules = require(script.Parent.ShopScreenRules)
local UIKit = require(script.Parent.UIKit)

local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts

local ShopRoulette = {}

-- Au-dessus de la barre du menu (4), de la fenêtre des packs (3) et du chat (5) ; sous le fondu (50) et le voile du
-- tutoriel (60)
local DISPLAY_ORDER = 6
-- Cotes (px à 1080p) : cartes du contenu du Shop agrandies de 4,25 (bande dans le bloc : 1,5 ; plein écran, l'utilisateur
-- trouvait déjà le vide trop grand ; à 3,7, vu en Studio, le rail ne prenait que 28 % de la hauteur), un peu moins de
-- cinq cartes sur un écran 16:9
local CARD = Vector2.new(408, 248)
local CARD_GAP = 16
local PITCH = CARD.X + CARD_GAP
local CARD_CUT = 36
local CARD_BAR = 10
local CARD_FILL = 0.28 -- encre à 72 %, comme les cartes du contenu
local CARD_ART_ZOOM = 1.5 -- même cadrage que les cartes du contenu (canon débordant à gauche)
local CARD_ART_TOP = 24
local CARD_ART_HEIGHT = 118
local CARD_INSET = 24
local CARD_NAME_CSS = 30
local CARD_NAME_GAP = 14
local CARD_DIAMOND_CSS = 24
local CARD_AMBIENT = Color3.fromRGB(215, 215, 215)
-- Rail d'encre opaque sur toute la largeur, sous les cartes : la bande se lit sur le fond rayé et le mot géant
local RAIL_PAD = 48
local RAIL_HEIGHT = CARD.Y + 2 * RAIL_PAD
local RAIL_OPACITY = 0.82 -- encre mêlée à la couleur du bloc (PodiumRules.panelColor), sans transparence
local MARKER_WIDTH = 6 -- repère jaune droit sur toute la hauteur du rail
local WIN_RING = 4
local WIN_GROW = 1.1
local WIN_TWEEN = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local KICKER_CSS = 24
local NAME_CSS = 72
local TITLE_GAP = 30 -- du bas du nom de la caisse au haut du rail
local HINT_CSS = 20
local HINT_GAP = 30

type Card = { frame: Frame, art: Frame, ring: UIStroke, cut: Frame }

local gui: ScreenGui -- couche plein écran, activée le temps de la roulette
local slab: UIKit.PodiumSlab -- fond du bloc étendu à tout l'écran
local rail: Frame
local strip: Frame -- bande des cartes, déplacée à chaque image
local nameLabel: TextLabel
local cards: { [number]: Card } = {}
local railColor = PC.Ink
local crateIndex = 0
local rolling = false
local started = 0
local distance = 0
local onFinished: (() -> ())? = nil
local stepConnection: RBXScriptConnection?
local inputConnection: RBXScriptConnection?
local random = Random.new()

-- Cette méthode permet de rendre l'arme habillée d'un skin (un effet de tir : l'AWP dans le skin qui l'inspire) dans une
-- carte, cadrée comme les cartes du contenu, lorsque la bande est faite ou que le gagnant est connu.
local function drawArt(art: Frame, skinId: string)
	local item = InventoryRules.item(skinId)
	if not item then
		return
	end
	local isEffect = item.type == InventoryRules.Type.EFFECT
	local weapon = if isEffect then nil else item.weapon and InventoryRules.item(item.weapon)
	local viewmodel = if weapon and weapon.tool then weapon.tool else "AWP"
	local skin = if isEffect then item.inspiredBy else skinId
	local viewport =
		UIKit.weaponSilhouette(art, viewmodel, art.Size.X.Offset / art.Size.Y.Offset, true, skin, true, true)
	viewport.Ambient = CARD_AMBIENT
	viewport.ZIndex = 4
end

-- Cette méthode permet de poser une carte de la bande (encre, coin coupé, barre et losanges de rareté, rendu, nom) à la
-- place `slot` lorsque la bande est faite ; sans `skinId`, la carte attend le gagnant (vide).
local function buildCard(slot: number, skinId: string?): Card
	local frame = UIKit.frame({
		Name = "Card" .. slot,
		BackgroundColor3 = PC.Ink,
		BackgroundTransparency = CARD_FILL,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset((slot - 1) * PITCH + CARD.X / 2, CARD.Y / 2),
		Size = UDim2.fromOffset(CARD.X, CARD.Y),
		ZIndex = 3,
		Parent = strip,
	})
	local cut = UIKit.cutCorner(frame, CARD_CUT, railColor)
	local ring = UIKit.create("UIStroke", {
		Color = PC.Signal,
		Thickness = WIN_RING,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Enabled = false,
		Parent = frame,
	})
	pcall(function()
		(ring :: any).BorderStrokePosition = (Enum :: any).BorderStrokePosition.Inner
	end)
	local artWidth = (CARD.X - 2 * CARD_INSET) * CARD_ART_ZOOM
	local art = UIKit.frame({
		Name = "Art",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -CARD_INSET, 0, CARD_ART_TOP + CARD_ART_HEIGHT / 2),
		Size = UDim2.fromOffset(artWidth, CARD_ART_HEIGHT * CARD_ART_ZOOM),
		ZIndex = 4,
		Parent = frame,
	})
	local card = { frame = frame, art = art, ring = ring, cut = cut }
	if skinId then
		ShopRoulette.fill(card, skinId)
	end
	return card
end

-- Cette méthode permet de peindre une carte de la bande pour un skin (barre et losanges de sa rareté, rendu, nom)
-- lorsque la bande est faite, ou à la réponse du serveur pour la carte du gagnant.
function ShopRoulette.fill(card: Card, skinId: string)
	local item = InventoryRules.item(skinId)
	local rarity = P.Rarity[PodiumRules.rarityKey(item and ShopCatalog.rarityOf(item) or nil)]
	UIKit.frame({
		Name = "RarityBar",
		BackgroundColor3 = rarity.text,
		Size = UDim2.new(0, CARD_BAR, 1, 0),
		ZIndex = 5,
		Parent = card.frame,
	})
	drawArt(card.art, skinId)
	local diamonds = UIKit.frame({
		Name = "Diamonds",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -CARD_INSET, 1, -(CARD_INSET + 6)),
		ZIndex = 5,
		Parent = card.frame,
	})
	UIKit.diamonds(diamonds, rarity.diamonds, rarity.text, CARD_DIAMOND_CSS)
	for _, diamond in diamonds:GetChildren() do
		if diamond:IsA("GuiObject") then
			diamond.ZIndex = 5
		end
	end
	-- Le nom prend la place laissée par les losanges (UIKit.diamonds cale leur cadre sur la rangée)
	UIKit.podiumText({
		Name = "Name",
		Text = if item and item.name then string.upper(item.name) else "",
		css = CARD_NAME_CSS,
		FontFace = PF.BodyBold,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, CARD_INSET + CARD_BAR, 1, -CARD_INSET),
		Size = UDim2.new(
			1,
			-(2 * CARD_INSET + CARD_BAR + diamonds.Size.X.Offset + CARD_NAME_GAP),
			0,
			PodiumRules.lineHeight(CARD_NAME_CSS, "body")
		),
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 5,
		Parent = card.frame,
	})
end

-- Cette méthode permet de construire la couche plein écran de la roulette (fond du bloc sur tout l'écran, nom de la
-- caisse, rail et bande, repère jaune, aide, capteur des clics) lorsque le shop s'initialise ; désactivée hors ouverture.
function ShopRoulette.init()
	gui = UIKit.create("ScreenGui", {
		Name = "ShopRoulette",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = DISPLAY_ORDER,
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	local root = UIKit.podiumRoot(gui)
	UIKit.frame({ Name = "Ink", BackgroundColor3 = PC.Ink, Size = UDim2.fromScale(1, 1), ZIndex = 0, Parent = root })
	slab = UIKit.podiumSlab(root, P.Slab.ShopGems, true)
	slab.setWord(Locale.t("CAISSE"))
	Locale.onChanged(function()
		slab.setWord(Locale.t("CAISSE"))
	end)
	-- Capteur plein écran : un clic qui passe la roulette n'atteint pas les onglets ni les boutons du shop dessous
	UIKit.create("TextButton", {
		Name = "Sink",
		Text = "",
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 20,
		Parent = root,
	})

	rail = UIKit.frame({
		Name = "Rail",
		BackgroundColor3 = railColor,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(1, 0, 0, RAIL_HEIGHT),
		ZIndex = 2,
		Parent = root,
	})
	-- Découpe à la hauteur du rail : la carte gagnante agrandie n'est pas rognée
	local clip = UIKit.frame({
		Name = "Clip",
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
		Parent = rail,
	})
	strip = UIKit.frame({
		Name = "Strip",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 0.5),
		Size = UDim2.fromOffset(Rules.ROULETTE_COUNT * PITCH, CARD.Y),
		ZIndex = 3,
		Parent = clip,
	})
	UIKit.frame({
		Name = "Marker",
		BackgroundColor3 = PC.Signal,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0, MARKER_WIDTH, 1, 0),
		ZIndex = 7,
		Parent = rail,
	})

	-- Titre au-dessus du rail : « OUVERTURE » puis le nom de la caisse en grand, centrés
	local nameHeight = PodiumRules.lineHeight(NAME_CSS, "display")
	nameLabel = UIKit.podiumTitle({
		Name = "CrateName",
		Text = "",
		css = NAME_CSS,
		kind = "display",
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0.5, -(RAIL_HEIGHT / 2 + TITLE_GAP)),
		Size = UDim2.fromOffset(1600, nameHeight),
		ZIndex = 4,
		Parent = root,
	})
	local kicker = UIKit.podiumText({
		Name = "Kicker",
		Text = "OUVERTURE",
		css = KICKER_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = PC.Text2,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0.5, -(RAIL_HEIGHT / 2 + TITLE_GAP + nameHeight)),
		Size = UDim2.fromOffset(800, PodiumRules.lineHeight(KICKER_CSS, "body")),
		ZIndex = 4,
		Parent = root,
	})
	Locale.apply(kicker, "OUVERTURE")
	local hint = UIKit.podiumText({
		Name = "Hint",
		Text = "CLIC · PASSER",
		css = HINT_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = PC.Text,
		TextTransparency = 0.25,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0.5, RAIL_HEIGHT / 2 + HINT_GAP),
		Size = UDim2.fromOffset(400, PodiumRules.lineHeight(HINT_CSS, "body")),
		ZIndex = 4,
		Parent = root,
	})
	Locale.apply(hint, "CLIC · PASSER")
end

-- Cette méthode permet de placer la bande (distance parcourue `offset`, px de maquette) pour que la carte de tête soit
-- à ROULETTE_LEAD cartes à gauche du repère au départ lorsque la roulette est peinte.
local function place(offset: number)
	local lead = Rules.ROULETTE_LEAD * PITCH + CARD.X / 2
	strip.Position = UDim2.new(0.5, -lead - offset, 0.5, 0)
end

-- Cette méthode permet de retirer la bande (cartes et rendus libérés), d'arrêter l'image et l'écoute des entrées et
-- d'éteindre la couche plein écran lorsque la roulette se termine ou est annulée.
local function clear()
	rolling = false
	onFinished = nil
	if stepConnection then
		stepConnection:Disconnect()
		stepConnection = nil
	end
	if inputConnection then
		inputConnection:Disconnect()
		inputConnection = nil
	end
	for _, child in strip:GetChildren() do
		child:Destroy()
	end
	table.clear(cards)
	crateIndex = 0
	gui.Enabled = false
end

-- Cette méthode permet de préparer la bande d'une caisse (toutes les cartes sauf celle du gagnant, rendus compris)
-- pendant la demande au serveur, pour que la roulette parte sans attendre à la réponse ; `color` : couleur du bloc de la
-- caisse (fond plein écran, rail et coins coupés teintés).
function ShopRoulette.prepare(index: number, color: Color3)
	local crate = ShopCatalog.CRATES[index]
	if rolling or not crate then
		return
	end
	clear()
	crateIndex = index
	slab.setColor(color)
	railColor = PodiumRules.panelColor(color, PC.Ink, RAIL_OPACITY)
	rail.BackgroundColor3 = railColor
	local rows = ShopCatalog.contents(crate, InventoryRules.ITEMS)
	local chances = ShopCatalog.chances(rows)
	local pool = {}
	for i, row in rows do
		pool[i] = row.skin
	end
	local skins = Rules.rouletteStrip(pool, chances, function()
		return random:NextNumber()
	end)
	for slot = 1, Rules.ROULETTE_COUNT do
		cards[slot] = buildCard(slot, skins[slot])
	end
	Locale.bind(nameLabel, function()
		return Locale.t(crate.name)
	end)
	place(0)
end

-- Cette méthode permet de lancer la roulette sur le skin tiré par le serveur (`skinId`) lorsque la réponse arrive :
-- couche plein écran affichée, carte du gagnant peinte, défilement jusqu'à l'arrêt visible, arrêt sur le gagnant
-- (anneau jaune), puis `onDone` ; un clic ou une touche y va tout de suite. Faux si la bande n'est pas prête pour cette caisse
-- (`index`).
function ShopRoulette.play(index: number, skinId: string, onDone: () -> ()): boolean
	local winner = cards[Rules.ROULETTE_WINNER]
	if rolling or crateIndex ~= index or not winner then
		return false
	end
	ShopRoulette.fill(winner, skinId)
	rolling = true
	onFinished = onDone
	distance = Rules.rouletteDistance(PITCH, CARD.X, random:NextNumber(-1, 1) * Rules.ROULETTE_JITTER)
	started = os.clock()
	-- Anneau du gagnant à l'arrêt visible de la bande, pas au bout de la courbe
	local settle = Rules.rouletteSettle(distance)
	place(0)
	gui.Enabled = true
	local ringShown = false
	-- Cette méthode permet de finir la roulette une seule fois (fin du temps ou clic) et de passer au résultat.
	local function finish()
		local done = onFinished
		if not done then
			return
		end
		clear()
		done()
	end
	stepConnection = RunService.RenderStepped:Connect(function()
		local t = os.clock() - started
		place(Rules.rouletteOffset(t, distance))
		if t >= settle and not ringShown then
			ringShown = true
			winner.ring.Enabled = true
			-- Coin coupé retiré du gagnant : il entaillait l'anneau jaune en haut à droite (vu en Studio)
			winner.cut.Visible = false
			winner.frame.ZIndex = 6
			local grow = UIKit.create("UIScale", { Parent = winner.frame })
			UIKit.tween(grow, WIN_TWEEN, { Scale = WIN_GROW })
		end
		if Rules.rouletteDone(t, distance) then
			finish()
		end
	end)
	inputConnection = UserInputService.InputBegan:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if
			kind == Enum.UserInputType.MouseButton1
			or kind == Enum.UserInputType.Touch
			or kind == Enum.UserInputType.Keyboard
			or input.KeyCode == Enum.KeyCode.ButtonA
		then
			finish()
		end
	end)
	return true
end

-- Cette méthode permet d'abandonner la roulette (bande retirée, couche éteinte, rien n'est rappelé) lorsque le serveur
-- refuse, que la caisse change ou que le shop se ferme.
function ShopRoulette.cancel()
	if gui then
		clear()
	end
end

-- Cette méthode permet de savoir si la roulette défile (ou s'arrête sur le gagnant) lorsque le shop fige ses commandes
-- ou relève son écran pour les analytics.
function ShopRoulette.isRolling(): boolean
	return rolling
end

return ShopRoulette
