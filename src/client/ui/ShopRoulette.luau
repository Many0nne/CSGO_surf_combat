-- Roulette d'ouverture d'une caisse en charte « Podium » (décision de l'utilisateur, 20/12 : à la place de la salle 3D,
-- docs/ui.md « Roulette d'ouverture ») : dans le grand bloc de la page Shop, une bande horizontale de cartes de skins
-- (celles du contenu de la caisse) défile, ralentit et s'arrête sous un repère jaune sur le skin tiré par le serveur,
-- puis l'écran de résultat prend la suite. La bande est faite pendant la demande au serveur (`prepare`), la carte du
-- gagnant seulement à la réponse (`play`) ; une image ne fait que déplacer la bande. Un clic ou une touche passe au
-- résultat. Règles (composition, distance, mouvement, durée) : ShopScreenRules, testées.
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

-- Cotes (px à 1080p) : cartes du contenu du Shop agrandies de 1,5 (à 1,3, la bande paraissait mince dans le bloc, vu en
-- Studio), bande centrée dans le bloc, à mi-hauteur de l'écran
local CARD = Vector2.new(237, 144)
local CARD_GAP = 14
local PITCH = CARD.X + CARD_GAP
-- Bande centrée sur la hauteur de l'écran, son bord gauche juste après le filet jaune du bloc (incliné, ancré en bas :
-- plus loin à droite sur un écran plus haut, ShopScreenRules.rouletteLeft) ; à bord fixe, les cartes passaient sur le
-- filet en 16:10 (vu en Studio)
local STRIP_MARGIN = 10
local CARD_CUT = 21
local CARD_BAR = 6
local CARD_FILL = 0.28 -- encre à 72 %, comme les cartes du contenu
local CARD_ART_ZOOM = 1.5 -- même cadrage que les cartes du contenu (canon débordant à gauche)
local CARD_ART_TOP = 14
local CARD_ART_HEIGHT = 68
local CARD_INSET = 14
local CARD_NAME_CSS = 22
local CARD_DIAMOND_CSS = 16
local CARD_AMBIENT = Color3.fromRGB(215, 215, 215)
local MARKER = Vector2.new(6, CARD.Y + 36) -- repère jaune incliné, au-dessus et au-dessous des cartes
local WIN_RING = 3
local WIN_GROW = 1.08
local WIN_TWEEN = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local TITLE_CSS = 22
local TITLE_HEIGHT = 36
-- Au-delà du repère (18 px au-dessus et au-dessous des cartes, incliné) : à 30, il traversait l'aide (vu en Studio)
local TITLE_GAP = 42
local HINT_CSS = 18
local HINT_GAP = 42

type Card = { frame: Frame, art: Frame, ring: UIStroke }

local pageRoot: Frame -- racine à l'échelle de la page Shop
local holder: Frame -- zone de la bande (découpe), sous le repère
local strip: Frame -- bande des cartes, déplacée à chaque image
local title: TextLabel
local cards: { [number]: Card } = {}
local slabColor = P.Slab.ShopGems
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
	UIKit.cutCorner(frame, CARD_CUT, slabColor)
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
	local card = { frame = frame, art = art, ring = ring }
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
	local textHeight = PodiumRules.lineHeight(CARD_NAME_CSS, "body")
	UIKit.podiumText({
		Name = "Name",
		Text = if item and item.name then string.upper(item.name) else "",
		css = CARD_NAME_CSS,
		FontFace = PF.BodyBold,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, CARD_INSET + CARD_BAR, 1, -CARD_INSET),
		Size = UDim2.new(1, -(2 * CARD_INSET + CARD_BAR + 50), 0, textHeight),
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 5,
		Parent = card.frame,
	})
	local diamonds = UIKit.frame({
		Name = "Diamonds",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -CARD_INSET, 1, -(CARD_INSET + 4)),
		ZIndex = 5,
		Parent = card.frame,
	})
	UIKit.diamonds(diamonds, rarity.diamonds, rarity.text, CARD_DIAMOND_CSS)
	for _, diamond in diamonds:GetChildren() do
		if diamond:IsA("GuiObject") then
			diamond.ZIndex = 5
		end
	end
end

-- Cette méthode permet de construire la zone de la roulette (titre, bande découpée, repère jaune, aide) dans la racine de
-- la page Shop lorsque le shop s'initialise ; masquée hors ouverture.
function ShopRoulette.init(root: Frame)
	pageRoot = root
	holder = UIKit.frame({
		Name = "Roulette",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(0, CARD.Y),
		Visible = false,
		ZIndex = 3,
		Parent = root,
	})
	local clip = UIKit.frame({
		Name = "Clip",
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
		Parent = holder,
	})
	strip = UIKit.frame({
		Name = "Strip",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(Rules.ROULETTE_COUNT * PITCH, CARD.Y),
		ZIndex = 3,
		Parent = clip,
	})
	UIKit.slant({
		Name = "Marker",
		Color = PC.Signal,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(MARKER.X, MARKER.Y),
		ZIndex = 7,
		Parent = holder,
	})
	local titleBox = UIKit.slant({
		Name = "Title",
		Color = PC.Ink,
		Transparency = 0.18,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0, -TITLE_GAP),
		Size = UDim2.fromOffset(36, TITLE_HEIGHT),
		ZIndex = 4,
		Parent = holder,
	})
	title = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = TITLE_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, TITLE_HEIGHT),
		ZIndex = 5,
		Parent = titleBox,
	})
	UIKit.fitWidth(titleBox, title, 36)
	local hint = UIKit.podiumText({
		Name = "Hint",
		Text = "CLIC · PASSER",
		css = HINT_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = PC.Text,
		TextTransparency = 0.25,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 1, HINT_GAP),
		Size = UDim2.fromOffset(400, PodiumRules.lineHeight(HINT_CSS, "body")),
		ZIndex = 4,
		Parent = holder,
	})
	Locale.apply(hint, "CLIC · PASSER")
end

-- Cette méthode permet de placer la bande (distance parcourue `offset`, px de maquette) pour que la carte de tête soit
-- à ROULETTE_LEAD cartes à gauche du repère au départ lorsque la roulette est peinte.
local function place(offset: number)
	local lead = Rules.ROULETTE_LEAD * PITCH + CARD.X / 2
	strip.Position = UDim2.new(0.5, -lead - offset, 0, 0)
end

-- Cette méthode permet de retirer la bande (cartes et rendus libérés) et d'arrêter l'image et l'écoute des entrées
-- lorsque la roulette se termine ou est annulée.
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
	holder.Visible = false
end

-- Cette méthode permet de préparer la bande d'une caisse (toutes les cartes sauf celle du gagnant, rendus compris)
-- pendant la demande au serveur, pour que la roulette parte sans attendre à la réponse ; `color` : couleur du bloc
-- (coins coupés).
function ShopRoulette.prepare(index: number, color: Color3)
	local crate = ShopCatalog.CRATES[index]
	if rolling or not crate then
		return
	end
	clear()
	crateIndex = index
	slabColor = color
	-- Bord gauche après le filet jaune, d'après la hauteur de la racine (px de maquette)
	local s = pageRoot:GetAttribute("Scale")
	local scale = if type(s) == "number" and s > 0 then s else 1
	local left = Rules.rouletteLeft(
		P.SlabStripeLeft,
		P.SlabStripeWidth,
		P.Skew,
		pageRoot.AbsoluteSize.Y / scale,
		CARD.Y,
		STRIP_MARGIN
	)
	holder.Position = UDim2.new(0, left, 0.5, 0)
	holder.Size = UDim2.new(1, -left, 0, CARD.Y)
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
	Locale.bind(title, function()
		return Locale.t("OUVERTURE") .. " · " .. Locale.t(crate.name)
	end)
	place(0)
end

-- Cette méthode permet de lancer la roulette sur le skin tiré par le serveur (`skinId`) lorsque la réponse arrive :
-- carte du gagnant peinte, défilement de ROULETTE_ROLL s, arrêt sur le gagnant (anneau jaune), puis `onDone` ; un clic
-- ou une touche y va tout de suite. Faux si la bande n'est pas prête pour cette caisse (`index`).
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
	place(0)
	holder.Visible = true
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
		if t >= Rules.ROULETTE_ROLL and not ringShown then
			ringShown = true
			winner.ring.Enabled = true
			local grow = UIKit.create("UIScale", { Parent = winner.frame })
			UIKit.tween(grow, WIN_TWEEN, { Scale = WIN_GROW })
		end
		if Rules.rouletteDone(t) then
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

-- Cette méthode permet d'abandonner la roulette (bande retirée, rien n'est rappelé) lorsque le serveur refuse, que la
-- caisse change ou que le shop se ferme.
function ShopRoulette.cancel()
	if holder then
		clear()
	end
end

-- Cette méthode permet de savoir si la roulette défile (ou s'arrête sur le gagnant) lorsque le shop fige ses commandes
-- ou relève son écran pour les analytics.
function ShopRoulette.isRolling(): boolean
	return rolling
end

return ShopRoulette
