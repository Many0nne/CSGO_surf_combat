-- Écran Shop en charte « Podium » (onglet SHOP du menu, maquette F-Shop, docs/ui.md « Shop (charte Podium) ») : page
-- d'encre opaque, colonne à gauche (« SHOP · Caisses de skins », caisses en vente groupées par monnaie, PACKS DE GEMMES
-- en bas), grand bloc incliné à la couleur de la monnaie de la caisse choisie (dollars orange, gemmes bleu) avec le mot
-- géant « CAISSE », la caisse rendue (ViewportFrame), sa fiche (monnaie, nom, ligne des doublons, ACHETER et l'ouverture
-- de test) et son contenu (un skin par carte, chance, coche des skins possédés, légende des chances par rareté).
-- ACHETER (#393, remote `BuyCrate`) : le serveur débite, tire et donne le skin (ou rembourse le doublon) en une écriture,
-- puis la salle de présentation (ShopScene) joue l'ouverture validée (#332) et la page revient. Logique d'achat, de
-- refus, de joueur restreint (#395), de réponse gardée (#400) et d'ouverture de test (#332, remote `OpenCrate`) inchangée.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AnalyticsRules = require(Shared:WaitForChild("AnalyticsRules"))
local GemPacks = require(Shared:WaitForChild("GemPacks"))
local InventoryRules = require(Shared:WaitForChild("InventoryRules"))
local Locale = require(Shared:WaitForChild("Locale"))
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))
local ShopCatalog = require(Shared:WaitForChild("ShopCatalog"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local WalletRules = require(Shared:WaitForChild("WalletRules"))
local ShopScene = require(script.Parent.Parent.systems.game.ShopScene)
local LocalInventory = require(script.Parent.Parent.systems.inventory.LocalInventory)
local LocalWallet = require(script.Parent.Parent.systems.inventory.LocalWallet)
local CreditPackWindow = require(script.Parent.CreditPackWindow)
local InventoryScreen = require(script.Parent.InventoryScreen)
local MainMenu = require(script.Parent.MainMenu)
local PodiumPage = require(script.Parent.PodiumPage)
local PodiumRules = require(script.Parent.PodiumRules)
local PurchaseStatus = require(script.Parent.PurchaseStatus)
local ShopResult = require(script.Parent.ShopResult)
local Rules = require(script.Parent.ShopScreenRules)
local UIKit = require(script.Parent.UIKit)

local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts

local ShopScreen = {}

-- Cotes de la maquette (px à 1080p, F-Shop.html)
local ROW_WIDTH = 732
local ROW_LEFT_PAD = 12
local ROW_RIGHT_PAD = 24
local ROW_THUMB = Vector2.new(108, 69)
local ROW_NAME_X = 141 -- 12 + 108 + 21
local ROW_NAME_CSS = 28
local ROW_PRICE_CSS = 24
local ROW_HOVER = Color3.fromRGB(34, 37, 46) -- #22252E, survol des lignes de liste (comme les Réglages)
local GROUP_LABEL_CSS = 21
local ICON_GAP = 12
local DOLLAR_ICON = Vector2.new(24, 16)
local GEM_ICON = 16
local PACKS_HEIGHT = 69
local PACKS_INSET = 9
local PACKS_PAD = 27
local PACKS_CSS = 24
local PACKS_STROKE = 0.75 -- contour blanc à 25 %
-- Caisse choisie : rendu tourné de -5°, ancré à droite (105) et en haut (123)
local ART_RIGHT = 105
local ART_TOP = 123
local ART_SIZE = Vector2.new(570, 330)
local ART_ROTATION = -5
local CRATE_FILL = 0.72 -- part de la sphère englobante gardée au cadrage d'une caisse
-- Fiche (ancrée à droite 66, haut 468, 840 px, alignée à droite)
local INFO_RIGHT = 66
local INFO_TOP = 468
local INFO_WIDTH = 840
local TAG_HEIGHT = 33
local TAG_PAD = 18
local TAG_CSS = 20
local TAG_TRANSPARENCY = 0 -- pastille d'encre pleine (F-Shop : #0F1015)
local NAME_TOP = 42 -- pastille (33) + 9
local NAME_CSS = 120
local NAME_LINE = 0.95
local NAME_SHADOW = 6
local SUB_TOP = 162 -- 42 + 114 + 6
local SUB_CSS = 22
local BUTTONS_TOP = 209 -- 162 + 26 + 21
local BUTTON_HEIGHT = 75
local BUTTON_GAP = 18
local BUY_PAD = 39
local BUY_CSS = 30
local BUY_SHADOW = 8
local BUY_ICON_GAP = 15
local TEST_PAD = 36
local TEST_CSS = 27
local TEST_FILL = 0.65 -- encre à 35 %
local STATUS_TOP = BUTTONS_TOP + BUTTON_HEIGHT + 9
local STATUS_HEIGHT = 30
local STATUS_CSS = 18
local STATUS_TIME = 3
local CHIP_TAG_CSS = 16
local CHIP_TAG_HEIGHT = 27
-- Contenu (ancré à droite 66, en bas 36, 825 px) : en-tête de 36 px, 12 d'écart, deux rangées de cinq cartes de 96
local CONTENT_RIGHT = 66
local CONTENT_BOTTOM = 36
local CONTENT_WIDTH = 825
local HEADER_HEIGHT = 36
local HEADER_PAD = 18
local HEADER_CSS = 22
local ODDS_CSS = 18
local ODDS_DIAMOND_CSS = 14
local ODDS_GAP = 18
local ODDS_INNER_GAP = 6
local PILL_TRANSPARENCY = 0.18 -- encre à 82 %
local GRID_TOP = 48
local GRID_COLUMNS = 5
local CARD_HEIGHT = 96
local CARD_GAP = 9
local CARD_CUT = 15
local CARD_BAR = 6
local CARD_FILL = 0.28 -- encre à 72 %
local CARD_ART_LEFT = 15
local CARD_ART_TOP = 9
local CARD_ART_HEIGHT = 45
local CARD_TEXT_CSS = 16
local CARD_TEXT_INSET = 9
local CARD_NAME_GAP = 6 -- entre le nom et la chance
-- Rendu des cartes (retour de relecture : armes plus petites et plus sombres que la maquette, 121 x 25 px contre
-- 135 x 40 sur TREMPE) : cadre agrandi, calé à droite, plus clair
local CARD_ART_ZOOM = 1.5
local CARD_ART_SHIFT = 0
local CARD_AMBIENT = Color3.fromRGB(215, 215, 215)
local CARD_LIGHT = Color3.fromRGB(255, 255, 255)
local CARD_PCT_COLOR = Color3.fromRGB(201, 205, 212) -- #C9CDD4
local CARD_MISSING = 0.45 -- skin pas encore possédé : rendu à 55 %
local CHECK_SIZE = 18
local CHECK_RIGHT = 18
local CHECK_TOP = 6
-- Voile de la salle (#480) : noir au passage dans la salle de l'ouverture, le temps que son éclairage Future s'installe
local ROOM_VEIL_HOLD = 0.3
local ROOM_VEIL_FADE = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
-- s pendant lesquels l'arme révélée reste dans la salle avant l'écran de résultat (un clic y va tout de suite). Non
-- mesuré sur une référence : à régler à l'œil
local REVEAL_HOLD = 1.5

local DEBUG_ATTRIBUTE = "DebugCrateOpening" -- Studio seulement, voir debugOpening
local BUY_TEXT = "ACHETER"
local BUYING_TEXT = "ACHAT…"
local TEST_TEXT = "OUVERTURE DE TEST"
local TAG_TEXT = { dollars = "CAISSE EN DOLLARS", gems = "CAISSE EN GEMMES" }
local SLAB_COLOR = { dollars = P.Slab.Shop, gems = P.Slab.ShopGems }
-- Motifs de refus du serveur (CrateService), affichés sous ACHETER
local REFUSALS = PurchaseStatus.labels({
	forbidden = "RÉSERVÉ",
	unknown = "CAISSE INCONNUE",
	empty = "CAISSE VIDE",
	owned = Rules.ALL_OWNED,
})

type Row = { frame: Frame, name: TextLabel, amount: TextLabel, thumb: Frame, art: GuiObject? }
type Card = { skin: string, art: ViewportFrame?, check: Frame }
type Content = { frame: Frame, cards: { Card }, cuts: { Frame }, skins: { string } }

local page: PodiumPage.Page
local current = 1
local shown = false -- page ouverte (onglet SHOP), même pendant une ouverture jouée dans la salle
local picked = false -- le joueur a choisi une caisse depuis l'ouverture de la page (analytics, #527)
local rows: { [number]: Row } = {}
local crateArts: { [number]: GuiObject } = {}
local contents: { [number]: Content } = {}
local artHolder: Frame
local contentHolder: Frame
local tagBox: Frame
local tagLabel: TextLabel
local nameLabel: TextLabel
local nameShadow: TextLabel
local subLabel: TextLabel
local headerLabel: TextLabel
local oddsBox: Frame
local oddsRow: Frame
local headerBox: Frame
local buyFill: Frame
local buyLabel: TextLabel
local buyIcon: Frame
local buyShape: Frame
local buyHit: TextButton
local buyTag: Frame
local buyTagLabel: TextLabel
local buyEnabled = true
local testBox: Frame
local testHit: TextButton
local statusBox: Frame
local statusLabel: TextLabel
local statusToken = 0
local packsLink: Frame
local veilGui: ScreenGui
local veil: Frame
local veilShow = 0
local requesting: string? = nil -- remote de la demande en vol (achat ou ouverture de test)
-- Remote de la dernière demande (ROUVRIR refait la même : achat, ou ouverture de test gratuite)
local lastRemote: string = NetworkProtocol.Names.BUY_CRATE
local opening = false -- ouverture jouée dans la salle (page masquée, barre du menu au-dessus)
-- Numéro de la vue affichée, augmenté à chaque changement (caisse, shop fermé) : une réponse arrivée après un
-- changement n'est plus jouée
local view = 0
-- Dernière réponse d'achat réussie arrivée sans que sa vue soit affichée (menu quitté pendant l'achat) : montrée une
-- fois au retour sur le shop, puis effacée (#400)
local pendingPurchase: { crateId: string, result: any }? = nil

-- Cette méthode permet de lire la monnaie (« dollars » ou « gems ») de la caisse `index` lorsque la page la groupe ou
-- la peint.
local function currencyOf(index: number): string
	local crate = ShopCatalog.CRATES[index]
	return if crate then ShopCatalog.currencyOf(crate) else WalletRules.GEMS
end

-- Cette méthode permet de poser l'icône Podium d'une monnaie (rectangle vert des dollars, losange bleu des gemmes, comme
-- la barre du menu) dans une rangée lorsque un prix est affiché ; renvoie le cadre et la forme (couleur).
local function currencyShape(parent: GuiObject, currency: string, order: number, color: Color3?): (Frame, Frame)
	local gem = currency == WalletRules.GEMS
	local diagonal = GEM_ICON * math.sqrt(2)
	local holder = UIKit.frame({
		Name = "Currency",
		BackgroundTransparency = 1,
		Size = if gem then UDim2.fromOffset(diagonal, diagonal) else UDim2.fromOffset(DOLLAR_ICON.X, DOLLAR_ICON.Y),
		LayoutOrder = order,
		ZIndex = 2,
		Parent = parent,
	})
	local shape = UIKit.frame({
		Name = "Shape",
		BackgroundColor3 = color or (if gem then PC.Gems else PC.Dollars),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = if gem then UDim2.fromOffset(GEM_ICON, GEM_ICON) else UDim2.fromScale(1, 1),
		Rotation = if gem then 45 else 0,
		ZIndex = 2,
		Parent = holder,
	})
	return holder, shape
end

-- Cette méthode permet de changer la forme d'une icône de monnaie (rectangle ou losange) lorsque la caisse choisie
-- change de monnaie.
local function setCurrencyShape(holder: Frame, shape: Frame, currency: string)
	local gem = currency == WalletRules.GEMS
	local diagonal = GEM_ICON * math.sqrt(2)
	holder.Size = if gem then UDim2.fromOffset(diagonal, diagonal) else UDim2.fromOffset(DOLLAR_ICON.X, DOLLAR_ICON.Y)
	shape.Size = if gem then UDim2.fromOffset(GEM_ICON, GEM_ICON) else UDim2.fromScale(1, 1)
	shape.Rotation = if gem then 45 else 0
end

-- Cette méthode permet de rendre une caisse du catalogue dans un ViewportFrame (vue de trois quarts, de haut, comme les
-- caisses de la maquette) lorsque la ligne ou le grand rendu de cette caisse s'affiche la première fois.
local function drawCrate(parent: GuiObject, index: number): ViewportFrame
	local viewport = UIKit.create("ViewportFrame", {
		Name = "Crate",
		BackgroundTransparency = 1,
		Ambient = Color3.fromRGB(150, 140, 130),
		LightColor = Color3.fromRGB(255, 244, 228),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
		Parent = parent,
	})
	local model = ShopScene.crateModel(index)
	if not model then
		return viewport
	end
	model.Parent = viewport
	local cf, size = model:GetBoundingBox()
	local center = cf.Position
	-- Trois quarts face, un peu de haut : façade, flanc droit et couvercle visibles
	local direction = Vector3.new(0.55, 0.8, 1).Unit
	local fov = 28
	local aspect = parent.AbsoluteSize.X / math.max(parent.AbsoluteSize.Y, 1)
	aspect = if aspect > 0 and aspect < 100 then aspect else 1.6
	-- La sphère englobante laisse une large marge autour d'une caisse plus large que haute : resserrée pour qu'elle
	-- remplisse son cadre comme les images de la maquette
	local radius = size.Magnitude / 2 * CRATE_FILL
	local distance = radius / math.tan(math.rad(fov / 2)) * math.max(1, 1.15 / aspect)
	local camera = UIKit.create("Camera", {
		FieldOfView = fov,
		CFrame = CFrame.lookAt(center + direction * distance, center),
		Parent = viewport,
	})
	viewport.CurrentCamera = camera
	viewport.LightDirection = Vector3.new(-0.35, -1, -0.45).Unit
	return viewport
end

-- Cette méthode permet de peindre les lignes de la colonne (choisie en blanc à texte d'encre, les autres en carte)
-- lorsque la caisse choisie change.
local function paintRows()
	for index, row in rows do
		local active = index == current
		row.frame.BackgroundColor3 = if active then PC.Text else PC.Card
		row.name.TextColor3 = if active then PC.Ink else PC.Text
		row.amount.TextColor3 = if active then PC.Ink else PC.Text
	end
end

-- Cette méthode permet d'afficher un message sous ACHETER (refus en rouge, `ok` en blanc) pendant STATUS_TIME lorsque le
-- serveur répond sans que l'ouverture se joue ; un message plus récent remplace le précédent.
local function showStatus(text: string, ok: boolean?, args: { [string]: any }?)
	statusToken += 1
	local mine = statusToken
	Locale.apply(statusLabel, text, args)
	statusLabel.TextColor3 = if ok then PC.Text else PC.Danger
	statusBox.Visible = true
	task.delay(STATUS_TIME, function()
		if mine == statusToken then
			statusBox.Visible = false
		end
	end)
end

-- Cette méthode permet de savoir si le joueur local peut ouvrir une caisse gratuitement (Studio, ou rôle Admin affiché
-- par le serveur) lorsque la fiche montre ou non l'ouverture de test ; le serveur revérifie de son côté.
local function canOpen(): boolean
	return RunService:IsStudio() or Players.LocalPlayer:GetAttribute("Role") == "Admin"
end

-- Cette méthode permet de savoir si les packs de gemmes peuvent s'ouvrir (joueur connu non restreint, vrais ids ou
-- Studio, page affichée sans demande ni ouverture, fenêtre fermée) lorsque PACKS DE GEMMES et le « + » se peignent.
local function packsAvailable(): boolean
	return shown
		and not opening
		and not ShopResult.isShown() -- maquette U-Ouverture : pas de « + » sur le résultat
		and requesting == nil
		and (GemPacks.isReady() or RunService:IsStudio())
		and LocalWallet.restricted() == false
		and not CreditPackWindow.isOpen()
end

local openPacks: () -> ()

-- Cette méthode permet de montrer PACKS DE GEMMES et le « + » de la barre lorsque les packs deviennent disponibles ou
-- non (page, demande, restriction, fenêtre).
local function paintPacks()
	if not packsLink then
		return
	end
	local available = packsAvailable()
	packsLink.Visible = available
	MainMenu.setGemPlus(available, openPacks)
end

-- Cette méthode permet de peindre ACHETER (actif, « ACHAT… » pendant un achat, atténué avec TOUT OBTENU ou la région),
-- l'ouverture de test et les packs lorsque la caisse s'affiche, qu'une demande part ou revient, ou que l'inventaire ou
-- la restriction change.
local function paintBuy()
	local crate = ShopCatalog.CRATES[current]
	if not (crate and buyLabel) then
		return
	end
	local content = contents[current]
	local skins = if content then content.skins else {}
	local owned = LocalInventory.owned()
	local n, total = Rules.ownedCount(skins, owned)
	local state = Rules.buyState({
		busy = requesting ~= nil,
		buying = requesting == NetworkProtocol.Names.BUY_CRATE,
		complete = total > 0 and n == total,
		-- Seule une caisse premium (objet aléatoire payant) est bloquée ; restriction pas encore connue : ACHETER reste
		-- ouvert, le serveur répond `region` s'il le faut
		region = ShopCatalog.isPaidRandom(crate) and LocalWallet.restricted() == true,
	})
	buyEnabled = state.enabled
	buyHit.Active = state.enabled
	buyFill.BackgroundColor3 = if state.enabled then PC.Signal else PC.Card2
	local ink = if state.enabled then PC.Ink else PC.Text3
	buyLabel.TextColor3 = ink
	buyShape.BackgroundColor3 = ink
	buyIcon.Visible = not state.buying
	Locale.bind(buyLabel, function()
		if state.buying then
			return Locale.t(BUYING_TEXT)
		end
		return Locale.t(BUY_TEXT) .. " · " .. ShopCatalog.priceLabel(crate)
	end)
	buyTag.Visible = state.tag ~= nil
	if state.tag then
		Locale.apply(buyTagLabel, state.tag)
	end
	testBox.Visible = canOpen()
	testHit.Active = requesting == nil
	-- ROUVRIR du résultat : même état qu'ACHETER, ou libre hors demande après une ouverture de test
	local test = lastRemote == NetworkProtocol.Names.OPEN_CRATE
	ShopResult.setReopen(if test then requesting == nil else state.enabled, requesting ~= nil)
	paintPacks()
end

-- Cette méthode permet de peindre le compte des skins possédés, les coches et l'opacité des cartes de la caisse
-- affichée lorsque la caisse ou l'inventaire change ; les rendus ne sont pas refaits.
local function paintOwned()
	local content = contents[current]
	if not content then
		return
	end
	local owned = LocalInventory.owned()
	local n, total = Rules.ownedCount(content.skins, owned)
	Locale.bind(headerLabel, function()
		-- « · n / N POSSÉDÉS » en blanc à 75 % (maquette), mélangé à l'encre de la pastille
		local soft = string.format(
			'<font color="#%s">%s</font>',
			PC.Text:Lerp(PC.Ink, 0.25):ToHex(),
			Locale.t("· {n} / {total} POSSÉDÉS", { n = n, total = total })
		)
		return Locale.t("CONTENU") .. " " .. soft
	end)
	for _, card in content.cards do
		local has = owned[card.skin] == true
		card.check.Visible = has
		if card.art then
			card.art.ImageTransparency = if has then 0 else CARD_MISSING
		end
	end
	paintBuy()
end

-- Cette méthode permet de construire la grille des cartes d'une caisse (barre de rareté, rendu de l'arme habillée,
-- nom, chance, coche) lorsque cette caisse s'affiche la première fois ; gardée ensuite.
-- Cette méthode permet de mesurer la largeur d'un texte d'une carte (px de maquette : sa taille de police est celle de
-- la racine à l'échelle) lorsque la carte place son nom et sa chance ; 0 si la mesure échoue.
local function textWidth(label: TextLabel): number
	local params = Instance.new("GetTextBoundsParams")
	params.Text = label.Text
	params.Font = label.FontFace
	params.Size = label.TextSize
	params.Width = 100000
	local ok, bounds = pcall(TextService.GetTextBoundsAsync, TextService, params)
	return if ok then bounds.X else 0
end

-- Cette méthode permet de poser la chance d'une carte sur la ligne du nom (maquette) quand les deux y tiennent, sinon
-- sur la ligne au-dessus, calée à droite (CUIR DE CORDOUE, PIED-DE-POULE) : le nom n'est jamais coupé ; refait au
-- changement de langue (la chance change d'écriture).
local function placeChance(name: TextLabel, chance: TextLabel, available: number, lineHeight: number)
	local function place()
		task.spawn(function()
			local inline = Rules.chanceOnNameLine(textWidth(name), textWidth(chance), available, CARD_NAME_GAP)
			chance.Position = UDim2.new(1, -CARD_TEXT_INSET, 1, -CARD_TEXT_INSET - (if inline then 0 else lineHeight))
		end)
	end
	chance:GetPropertyChangedSignal("Text"):Connect(place)
	place()
end

local function buildContent(index: number): Content
	local crate = ShopCatalog.CRATES[index]
	local frame = UIKit.frame({
		Name = "Cards" .. index,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, GRID_TOP),
		Size = UDim2.fromOffset(CONTENT_WIDTH, 2 * CARD_HEIGHT + CARD_GAP),
		Visible = false,
		ZIndex = 3,
		Parent = contentHolder,
	})
	local content: Content = { frame = frame, cards = {}, cuts = {}, skins = {} }
	if not crate then
		return content
	end
	local list = ShopCatalog.contents(crate, InventoryRules.ITEMS)
	local chances = ShopCatalog.chances(list)
	-- Maquette : du plus rare au plus courant
	local order = {}
	for i = #list, 1, -1 do
		table.insert(order, i)
	end
	local width = (CONTENT_WIDTH - (GRID_COLUMNS - 1) * CARD_GAP) / GRID_COLUMNS
	local slabColor = SLAB_COLOR[currencyOf(index)] or P.Slab.ShopGems
	for k, i in order do
		local row = list[i]
		local rarity = P.Rarity[PodiumRules.rarityKey(row.rarity)]
		local column = (k - 1) % GRID_COLUMNS
		local line = (k - 1) // GRID_COLUMNS
		local card = UIKit.frame({
			Name = "Card" .. k,
			BackgroundColor3 = PC.Ink,
			BackgroundTransparency = CARD_FILL,
			Position = UDim2.fromOffset(column * (width + CARD_GAP), line * (CARD_HEIGHT + CARD_GAP)),
			Size = UDim2.fromOffset(width, CARD_HEIGHT),
			ZIndex = 3,
			Parent = frame,
		})
		table.insert(content.cuts, UIKit.cutCorner(card, CARD_CUT, slabColor))
		UIKit.frame({
			Name = "RarityBar",
			BackgroundColor3 = rarity.text,
			Size = UDim2.new(0, CARD_BAR, 1, 0),
			ZIndex = 4,
			Parent = card,
		})
		-- Rendu agrandi de CARD_ART_ZOOM autour de la place de la maquette, calé à droite (crosse au bord droit) : une arme
		-- de profil est bien plus longue que haute, il faut qu'elle déborde à gauche (bout du canon coupé par la carte)
		-- pour atteindre la hauteur des images de la maquette
		local artWidth = (width - CARD_ART_LEFT - CARD_TEXT_INSET) * CARD_ART_ZOOM
		local artHeight = CARD_ART_HEIGHT * CARD_ART_ZOOM
		local art = UIKit.frame({
			Name = "Art",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -CARD_TEXT_INSET + CARD_ART_SHIFT, 0, CARD_ART_TOP + CARD_ART_HEIGHT / 2),
			Size = UDim2.fromOffset(artWidth, artHeight),
			ZIndex = 4,
			Parent = card,
		})
		-- Un effet de tir (#566) montre l'AWP dans le skin qui l'inspire ; canon à gauche comme la maquette
		local item = InventoryRules.item(row.skin)
		local artSkin = if item and item.type == InventoryRules.Type.EFFECT then item.inspiredBy else row.skin
		local viewport = UIKit.weaponSilhouette(art, row.viewmodel, artWidth / artHeight, true, artSkin, true, true)
		viewport.ZIndex = 4
		-- Plus clair que les cartes de l'Inventaire : sur l'encre à 72 % posée sur le bloc, les skins sortaient sombres
		viewport.Ambient = CARD_AMBIENT
		viewport.LightColor = CARD_LIGHT
		local textHeight = PodiumRules.lineHeight(CARD_TEXT_CSS, "body")
		local pct = UIKit.podiumText({
			Name = "Chance",
			Text = ShopCatalog.chanceLabel(chances[i] or 0),
			css = CARD_TEXT_CSS,
			FontFace = PF.BodyMedium,
			TextColor3 = CARD_PCT_COLOR,
			TextXAlignment = Enum.TextXAlignment.Right,
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, -CARD_TEXT_INSET, 1, -CARD_TEXT_INSET),
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, textHeight),
			ZIndex = 5,
			Parent = card,
		})
		Locale.bind(pct, function()
			return Locale.number(Locale.get(), ShopCatalog.chanceLabel(chances[i] or 0))
		end)
		local skinName = UIKit.podiumText({
			Name = "Name",
			Text = string.upper(row.name),
			css = CARD_TEXT_CSS,
			FontFace = PF.BodyBold,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, CARD_ART_LEFT, 1, -CARD_TEXT_INSET),
			Size = UDim2.new(1, -(CARD_ART_LEFT + CARD_TEXT_INSET), 0, textHeight),
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 5,
			Parent = card,
		})
		placeChance(skinName, pct, width - CARD_ART_LEFT - CARD_TEXT_INSET, textHeight)
		local check = UIKit.frame({
			Name = "Owned",
			BackgroundColor3 = PC.Signal,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -CHECK_RIGHT, 0, CHECK_TOP),
			Size = UDim2.fromOffset(CHECK_SIZE, CHECK_SIZE),
			Visible = false,
			ZIndex = 6,
			Parent = card,
		})
		UIKit.podiumText({
			Name = "Mark",
			Text = "✓",
			css = CARD_TEXT_CSS,
			FontFace = PF.BodyBold,
			TextColor3 = PC.Ink,
			TextXAlignment = Enum.TextXAlignment.Center,
			Size = UDim2.fromScale(1, 1),
			ZIndex = 6,
			Parent = check,
		})
		table.insert(content.cards, { skin = row.skin, art = viewport, check = check })
		table.insert(content.skins, row.skin)
	end
	return content
end

-- Cette méthode permet de peindre la légende des chances par rareté (losanges et pour cent) de la caisse affichée
-- lorsque la caisse ou la langue change.
local function paintOdds(crate: ShopCatalog.Crate)
	for _, child in oddsRow:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local list = ShopCatalog.contents(crate, InventoryRules.ITEMS)
	local chances = ShopCatalog.chances(list)
	local rarities = {}
	for i, row in list do
		rarities[i] = row.rarity.id
	end
	for order, entry in Rules.rarityOdds(rarities, chances) do
		local rarity = P.Rarity[entry.rarity]
		local item = UIKit.frame({
			Name = "Odds_" .. entry.rarity,
			BackgroundTransparency = 1,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, HEADER_HEIGHT),
			LayoutOrder = order,
			ZIndex = 4,
			Parent = oddsRow,
		})
		UIKit.create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, ODDS_INNER_GAP),
			Parent = item,
		})
		local diamonds =
			UIKit.frame({ Name = "Diamonds", BackgroundTransparency = 1, LayoutOrder = 1, ZIndex = 4, Parent = item })
		UIKit.diamonds(diamonds, rarity.diamonds, rarity.text, ODDS_DIAMOND_CSS)
		for _, diamond in diamonds:GetChildren() do
			if diamond:IsA("GuiObject") then
				diamond.ZIndex = 4
			end
		end
		UIKit.podiumText({
			Name = "Chance",
			Text = Locale.number(Locale.get(), ShopCatalog.chanceLabel(entry.hundredths)),
			css = ODDS_CSS,
			FontFace = PF.BodyBold,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, HEADER_HEIGHT),
			LayoutOrder = 2,
			ZIndex = 4,
			Parent = item,
		})
	end
end

-- Cette méthode permet de peindre la page pour la caisse choisie (bloc à la couleur de sa monnaie, rendu, fiche,
-- légende, cartes) lorsque le joueur choisit une caisse ou que la page s'ouvre ; les rendus d'une caisse sont faits la
-- première fois qu'elle s'affiche.
local function paintCrate()
	local crate = ShopCatalog.CRATES[current]
	if not crate then
		return
	end
	local currency = currencyOf(current)
	local slabColor = SLAB_COLOR[currency] or P.Slab.ShopGems
	page.slab.setColor(slabColor)
	paintRows()
	if not crateArts[current] then
		crateArts[current] = drawCrate(artHolder, current)
	end
	for index, art in crateArts do
		art.Visible = index == current
	end
	Locale.apply(tagLabel, TAG_TEXT[currency] or TAG_TEXT.gems)
	Locale.apply(nameLabel, crate.name)
	Locale.apply(nameShadow, crate.name)
	local amounts = {}
	for _, rarity in ShopCatalog.RARITIES do
		if (crate.contents[rarity.id] or {})[1] then
			table.insert(amounts, ShopCatalog.refund(rarity.id))
		end
	end
	local low, high = Rules.refundRange(amounts)
	Locale.apply(subLabel, "1 skin au hasard · un doublon rend {low} à {high} $", {
		low = WalletRules.format(low),
		high = WalletRules.format(high),
	})
	setCurrencyShape(buyIcon, buyShape, currency)
	paintOdds(crate)
	if not contents[current] then
		contents[current] = buildContent(current)
	end
	for index, content in contents do
		content.frame.Visible = index == current
		for _, cut in content.cuts do
			cut.BackgroundColor3 = SLAB_COLOR[currencyOf(index)] or P.Slab.ShopGems
		end
	end
	paintOwned()
end

-- Cette méthode permet de choisir la caisse `index` lorsque le joueur clique sa ligne (ou que Studio la force) ; figé
-- pendant une demande, la caisse affichée restant celle qui est payée.
local function selectCrate(index: number, byPlayer: boolean)
	if requesting or opening or not ShopCatalog.CRATES[index] then
		return
	end
	if byPlayer then
		picked = true
	end
	if index ~= current then
		view += 1
		current = index
	end
	paintCrate()
end

-- Cette méthode permet d'afficher un refus là où le joueur regarde (sous ACHETER, ou au-dessus des boutons du
-- résultat après ROUVRIR) lorsque le serveur répond sans que l'ouverture se joue.
local function notify(text: string)
	if ShopResult.isShown() then
		ShopResult.showStatus(text)
	else
		showStatus(text)
	end
end

-- Cette méthode permet de quitter la salle de l'ouverture (scène arrêtée, voile retiré) lorsque l'ouverture se
-- termine, ne peut pas se jouer ou que le shop se ferme ; `showPage` rend la page du shop (sinon le résultat suit).
local function leaveRoom(showPage: boolean)
	veilShow += 1
	veilGui.Enabled = false
	if opening then
		opening = false
		ShopScene.stop()
	end
	if shown and showPage then
		page.show()
	end
	paintBuy()
end

-- Cette méthode permet de jouer l'ouverture de la caisse affichée dans la salle de présentation (#332) avec le skin
-- `skinId` de rareté `rarityId` lorsque le serveur l'a tiré (ou que Studio la joue) : la page laisse place à la salle,
-- noire le temps que son éclairage s'installe ; `onDone` une fois l'arme révélée et tenue REVEAL_HOLD s, ou au clic qui
-- suit la révélation. Faux si elle ne peut pas se jouer (la page reste).
local function playInRoom(skinId: string, rarityId: string, onDone: () -> ()): boolean
	if opening or not shown then
		return false
	end
	opening = true
	veilShow += 1
	local myShow = veilShow
	veil.BackgroundTransparency = 0
	veilGui.Enabled = true
	page.hide()
	ShopResult.hide()
	paintPacks()
	ShopScene.start(current)
	-- Fin de l'ouverture une seule fois : clic après la révélation, ou révélation tenue REVEAL_HOLD s
	local function finish()
		if myShow ~= veilShow or not opening then
			return
		end
		leaveRoom(false)
		onDone()
	end
	local started = ShopScene.playOpening(skinId, rarityId, function()
		task.delay(REVEAL_HOLD, finish)
	end, finish)
	if not started then
		leaveRoom(true)
		return false
	end
	task.delay(ROOM_VEIL_HOLD, function()
		if myShow ~= veilShow then
			return
		end
		UIKit.tween(veil, ROOM_VEIL_FADE, { BackgroundTransparency = 1 })
	end)
	return true
end

-- Cette méthode permet d'afficher l'écran de résultat (U-Ouverture) d'un skin tiré lorsque l'ouverture se termine, ou
-- tout de suite si elle n'a pas pu se jouer (le serveur a déjà donné le skin ou remboursé).
local function showResultPage(result: ShopResult.Data)
	if not shown then
		return
	end
	page.hide()
	ShopResult.show(result)
	paintBuy()
end

-- Cette méthode permet de jouer une réponse réussie (achat ou ouverture de test `test`) : ouverture dans la salle,
-- puis l'écran de résultat, lorsque la page de la caisse payée est affichée.
local function presentResult(result: any, test: boolean)
	-- `replayed` : rejeu au verdict inconnu (#400), ni NOUVEAU ni DOUBLON ; sinon `added` (absent : obtenu)
	local data: ShopResult.Data = {
		crateIndex = current,
		skinId = result.skinId,
		rarityId = result.rarity,
		added = if result.replayed == true then nil else result.added ~= false,
		refund = if type(result.refund) == "number" then result.refund else 0,
		test = test,
	}
	local started = playInRoom(result.skinId, result.rarity, function()
		showResultPage(data)
	end)
	if not started then
		showResultPage(data)
	end
end

-- Cette méthode permet de montrer la réponse d'achat gardée lorsque le shop est ouvert (réponse arrivée shop fermé ou
-- vue changée) : la caisse payée s'affiche et s'ouvre, la réponse est consommée et ne revient pas (#400).
local function flushPending()
	local kept = pendingPurchase
	if not (kept and shown) or requesting or opening then
		return
	end
	for index, crate in ShopCatalog.CRATES do
		if crate.id == kept.crateId then
			pendingPurchase = nil
			current = index
			view += 1
			paintCrate()
			presentResult(kept.result, false)
			return
		end
	end
end

-- Cette méthode permet de demander la caisse affichée au serveur (`remoteName` : achat ou ouverture de test), puis de
-- jouer l'ouverture du skin reçu lorsque le joueur clique ; une demande à la fois, choix de la caisse figé jusqu'à la
-- réponse.
local function requestCrate(remoteName: string)
	local crate = ShopCatalog.CRATES[current]
	if requesting or opening or not crate then
		return
	end
	requesting = remoteName
	lastRemote = remoteName
	local seen = view
	paintBuy()
	task.spawn(function()
		local remote = ReplicatedStorage:FindFirstChild(remoteName)
		local ok, result = false, nil
		if remote and remote:IsA("RemoteFunction") then
			ok, result = pcall(function()
				return remote:InvokeServer(crate.id)
			end)
		end
		requesting = nil
		paintBuy()
		local revealed = ok and type(result) == "table" and result.ok == true and type(result.skinId) == "string"
		if not shown or view ~= seen then
			-- Shop fermé ou caisse changée pendant la demande : un achat réussi est gardé (payé, jamais montré sinon) et
			-- s'affiche au retour sur le shop (#400) ; un refus ou une ouverture de test ne sont pas rejoués
			if revealed and remoteName == NetworkProtocol.Names.BUY_CRATE then
				pendingPurchase = { crateId = crate.id, result = result }
				flushPending()
			end
			return
		end
		if not (ok and type(result) == "table") then
			notify(PurchaseStatus.text(REFUSALS, nil))
			return
		end
		if not result.ok then
			notify(PurchaseStatus.text(REFUSALS, result.reason))
			return
		end
		presentResult(result, remoteName == NetworkProtocol.Names.OPEN_CRATE)
	end)
end

-- Cette méthode permet de construire une ligne de caisse de la colonne (rendu, nom, prix et monnaie) lorsque la page se
-- construit ; le rendu de la caisse est fait à la première ouverture de la page.
local function buildRow(index: number, top: number)
	local crate = ShopCatalog.CRATES[index]
	local frame = UIKit.frame({
		Name = "Crate" .. index,
		BackgroundColor3 = PC.Card,
		Position = UDim2.fromOffset(0, top),
		Size = UDim2.fromOffset(ROW_WIDTH, Rules.ROW_HEIGHT),
		ZIndex = 3,
		Parent = page.column,
	})
	local thumb = UIKit.frame({
		Name = "Thumb",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, ROW_LEFT_PAD, 0.5, 0),
		Size = UDim2.fromOffset(ROW_THUMB.X, ROW_THUMB.Y),
		ZIndex = 3,
		Parent = frame,
	})
	local name = UIKit.podiumText({
		Name = "Name",
		Text = crate.name,
		css = ROW_NAME_CSS,
		kind = "display",
		Position = UDim2.fromOffset(ROW_NAME_X, 0),
		Size = UDim2.new(1, -(ROW_NAME_X + 180), 1, 0),
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 3,
		Parent = frame,
	})
	Locale.apply(name, crate.name)
	local price = UIKit.frame({
		Name = "Price",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -ROW_RIGHT_PAD, 0, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		ZIndex = 3,
		Parent = frame,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, ICON_GAP),
		Parent = price,
	})
	currencyShape(price, currencyOf(index), 1)
	local amount = UIKit.podiumText({
		Name = "Amount",
		Text = ShopCatalog.priceLabel(crate),
		css = ROW_PRICE_CSS,
		FontFace = PF.BodyBold,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		LayoutOrder = 2,
		ZIndex = 3,
		Parent = price,
	})
	local hit = PodiumPage.hitButton(frame)
	hit.MouseEnter:Connect(function()
		if index ~= current then
			frame.BackgroundColor3 = ROW_HOVER
		end
	end)
	hit.MouseLeave:Connect(function()
		frame.BackgroundColor3 = if index == current then PC.Text else PC.Card
	end)
	hit.Activated:Connect(function()
		selectCrate(index, true)
	end)
	page.onHide(function()
		frame.BackgroundColor3 = if index == current then PC.Text else PC.Card
	end)
	rows[index] = { frame = frame, name = name, amount = amount, thumb = thumb }
end

-- Cette méthode permet de construire la colonne (groupes de caisses par monnaie et leurs lignes, PACKS DE GEMMES en bas)
-- lorsque la page se construit.
local function buildColumn()
	local groups = Rules.groups(#ShopCatalog.CRATES, currencyOf)
	for g, place in Rules.layout(groups) do
		UIKit.podiumText({
			Name = "Group" .. g,
			Text = groups[g].label,
			css = GROUP_LABEL_CSS,
			kind = "display",
			FontFace = PF.DisplaySemi,
			TextColor3 = PC.Text2,
			Position = UDim2.fromOffset(0, place.labelTop),
			Size = UDim2.fromOffset(ROW_WIDTH, Rules.LABEL_HEIGHT),
			ZIndex = 3,
			Parent = page.column,
		})
		for k, index in groups[g].indices do
			buildRow(index, place.rows[k])
		end
	end
	local link, hit, reset = PodiumPage.ghost({
		Name = "GemPacks",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, PACKS_INSET, 1, 0),
		Size = UDim2.fromOffset(ROW_WIDTH - PACKS_INSET, PACKS_HEIGHT),
		Visible = false,
		ZIndex = 3,
		Parent = page.column,
	}, 3, PACKS_STROKE)
	packsLink = link
	page.onHide(reset)
	hit.Activated:Connect(function()
		openPacks()
	end)
	for _, side in { "left", "right" } do
		local right = side == "right"
		UIKit.podiumText({
			Name = if right then "See" else "Label",
			Text = if right then "VOIR →" else "PACKS DE GEMMES",
			css = PACKS_CSS,
			kind = "display",
			FontFace = PF.DisplaySemi,
			TextColor3 = if right then PC.Signal else PC.Text,
			TextXAlignment = if right then Enum.TextXAlignment.Right else Enum.TextXAlignment.Left,
			AnchorPoint = Vector2.new(if right then 1 else 0, 0),
			Position = if right then UDim2.new(1, -PACKS_PAD, 0, 0) else UDim2.fromOffset(PACKS_PAD, 0),
			Size = UDim2.new(0, 300, 1, 0),
			ZIndex = 4,
			Parent = packsLink,
		})
	end
end

-- Cette méthode permet de construire ACHETER (bloc jaune incliné à ombre d'encre décalée, « ACHETER · prix » et l'icône
-- de la monnaie, étiquette TOUT OBTENU ou de la région à cheval sur son coin) lorsque la fiche se construit.
local function buildBuy(row: Frame)
	local holder = UIKit.frame({
		Name = "Buy",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(2 * BUY_PAD, BUTTON_HEIGHT),
		LayoutOrder = 2,
		ZIndex = 3,
		Parent = row,
	})
	local shadow = UIKit.slant({
		Name = "Shadow",
		Color = PC.Ink,
		Position = UDim2.fromOffset(BUY_SHADOW, BUY_SHADOW),
		Size = UDim2.fromOffset(2 * BUY_PAD, BUTTON_HEIGHT),
		ZIndex = 3,
		Parent = holder,
	})
	local box
	box, buyFill = UIKit.slant({
		Name = "Block",
		Color = PC.Signal,
		Size = UDim2.fromOffset(2 * BUY_PAD, BUTTON_HEIGHT),
		ZIndex = 4,
		Parent = holder,
	})
	local content = UIKit.frame({
		Name = "Content",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, BUTTON_HEIGHT),
		ZIndex = 5,
		Parent = box,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, BUY_ICON_GAP),
		Parent = content,
	})
	buyLabel = UIKit.podiumText({
		Name = "Label",
		Text = BUY_TEXT,
		css = BUY_CSS,
		kind = "display",
		TextColor3 = PC.Ink,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, BUTTON_HEIGHT),
		LayoutOrder = 1,
		ZIndex = 5,
		Parent = content,
	})
	buyIcon, buyShape = currencyShape(content, WalletRules.GEMS, 2, PC.Ink)
	buyIcon.ZIndex = 5
	buyShape.ZIndex = 5
	UIKit.fitWidth(holder, content, 2 * BUY_PAD, function(width: number)
		-- `width` : le contenu seul, sans les marges
		box.Size = UDim2.fromOffset(width + 2 * BUY_PAD, BUTTON_HEIGHT)
		shadow.Size = UDim2.fromOffset(width + 2 * BUY_PAD, BUTTON_HEIGHT)
	end)
	buyHit = PodiumPage.hitButton(box, 6)
	buyHit.MouseEnter:Connect(function()
		if buyEnabled then
			buyFill.BackgroundColor3 = PC.SignalHover
		end
	end)
	buyHit.MouseLeave:Connect(function()
		buyFill.BackgroundColor3 = if buyEnabled then PC.Signal else PC.Card2
	end)
	buyHit.Activated:Connect(function()
		if buyEnabled then
			requestCrate(NetworkProtocol.Names.BUY_CRATE)
		end
	end)
	page.onHide(function()
		buyFill.BackgroundColor3 = if buyEnabled then PC.Signal else PC.Card2
	end)
	-- Étiquette TOUT OBTENU / région, à cheval sur le coin haut droit du bouton
	buyTag = UIKit.slant({
		Name = "Tag",
		Color = PC.Ink,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 12, 0, 0),
		Size = UDim2.fromOffset(2 * TAG_PAD, CHIP_TAG_HEIGHT),
		Visible = false,
		ZIndex = 7,
		Parent = holder,
	})
	buyTagLabel = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = CHIP_TAG_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = PC.Text2,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, CHIP_TAG_HEIGHT),
		ZIndex = 8,
		Parent = buyTag,
	})
	UIKit.fitWidth(buyTag, buyTagLabel, 2 * TAG_PAD)
end

-- Cette méthode permet de construire l'ouverture de test (admin et Studio, #332 : bouton secondaire à gauche
-- d'ACHETER, à la place du « OUVRIR LA TIENNE » de la maquette) lorsque la fiche se construit.
local function buildTestOpen(row: Frame)
	local fill
	testBox, fill = UIKit.slant({
		Name = "TestOpen",
		Color = PC.Ink,
		Transparency = TEST_FILL,
		Stroke = { Color = PC.Text, Thickness = 3 },
		Size = UDim2.fromOffset(2 * TEST_PAD, BUTTON_HEIGHT),
		LayoutOrder = 1,
		Visible = false,
		ZIndex = 3,
		Parent = row,
	})
	local label = UIKit.podiumText({
		Name = "Label",
		Text = TEST_TEXT,
		css = TEST_CSS,
		kind = "display",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, BUTTON_HEIGHT),
		ZIndex = 5,
		Parent = testBox,
	})
	UIKit.fitWidth(testBox, label, 2 * TEST_PAD)
	testHit = PodiumPage.hitButton(testBox, 6)
	testHit.MouseEnter:Connect(function()
		fill.BackgroundTransparency = TEST_FILL - 0.2
	end)
	testHit.MouseLeave:Connect(function()
		fill.BackgroundTransparency = TEST_FILL
	end)
	testHit.Activated:Connect(function()
		requestCrate(NetworkProtocol.Names.OPEN_CRATE)
	end)
	page.onHide(function()
		fill.BackgroundTransparency = TEST_FILL
	end)
end

-- Cette méthode permet de construire la fiche de la caisse (pastille de la monnaie, nom géant à ombre, ligne des
-- doublons, boutons, message) ancrée à droite lorsque la page se construit.
local function buildInfo()
	local info = UIKit.frame({
		Name = "Info",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -INFO_RIGHT, 0, INFO_TOP),
		Size = UDim2.fromOffset(INFO_WIDTH, STATUS_TOP + STATUS_HEIGHT),
		ZIndex = 3,
		Parent = page.root,
	})
	tagBox = UIKit.slant({
		Name = "Tag",
		Color = PC.Ink,
		Transparency = TAG_TRANSPARENCY,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(2 * TAG_PAD, TAG_HEIGHT),
		ZIndex = 3,
		Parent = info,
	})
	tagLabel = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = TAG_CSS,
		FontFace = PF.BodyBold,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, TAG_HEIGHT),
		ZIndex = 4,
		Parent = tagBox,
	})
	UIKit.fitWidth(tagBox, tagLabel, 2 * TAG_PAD)
	-- Ombre de la maquette (0 6px 0 noir à 25 %), sous le nom
	for _, isShadow in { true, false } do
		local label = UIKit.podiumText({
			Name = if isShadow then "NameShadow" else "Name",
			Text = "",
			css = NAME_CSS,
			kind = "display",
			TextColor3 = if isShadow then PC.Ink else PC.Text,
			TextTransparency = if isShadow then 0.75 else 0,
			TextXAlignment = Enum.TextXAlignment.Right,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, 0, 0, NAME_TOP + (if isShadow then NAME_SHADOW else 0)),
			Size = UDim2.fromOffset(INFO_WIDTH, NAME_CSS * NAME_LINE),
			ZIndex = if isShadow then 3 else 4,
			Parent = info,
		})
		if isShadow then
			nameShadow = label
		else
			nameLabel = label
		end
	end
	subLabel = UIKit.podiumText({
		Name = "Sub",
		Text = "",
		css = SUB_CSS,
		FontFace = PF.BodyBold,
		TextTransparency = 0.1,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, SUB_TOP),
		Size = UDim2.fromOffset(INFO_WIDTH, PodiumRules.lineHeight(SUB_CSS, "body")),
		ZIndex = 4,
		Parent = info,
	})
	local buttons = UIKit.frame({
		Name = "Buttons",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, BUTTONS_TOP),
		Size = UDim2.fromOffset(INFO_WIDTH, BUTTON_HEIGHT),
		ZIndex = 3,
		Parent = info,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, BUTTON_GAP),
		Parent = buttons,
	})
	buildTestOpen(buttons)
	buildBuy(buttons)
	statusBox = UIKit.slant({
		Name = "Status",
		Color = PC.Ink,
		Transparency = PILL_TRANSPARENCY,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -BUY_SHADOW, 0, STATUS_TOP),
		Size = UDim2.fromOffset(2 * TAG_PAD, STATUS_HEIGHT),
		Visible = false,
		ZIndex = 5,
		Parent = info,
	})
	statusLabel = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = STATUS_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = PC.Danger,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, STATUS_HEIGHT),
		ZIndex = 6,
		Parent = statusBox,
	})
	UIKit.fitWidth(statusBox, statusLabel, 2 * TAG_PAD)
end

-- Cette méthode permet de construire le bloc du contenu (en-tête « CONTENU · n / N POSSÉDÉS », légende des chances par
-- rareté, place des grilles de cartes) ancré en bas à droite lorsque la page se construit.
local function buildContentFrame()
	contentHolder = UIKit.frame({
		Name = "Content",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -CONTENT_RIGHT, 1, -CONTENT_BOTTOM),
		Size = UDim2.fromOffset(CONTENT_WIDTH, GRID_TOP + 2 * CARD_HEIGHT + CARD_GAP),
		ZIndex = 3,
		Parent = page.root,
	})
	headerBox = UIKit.slant({
		Name = "Header",
		Color = PC.Ink,
		Transparency = PILL_TRANSPARENCY,
		Size = UDim2.fromOffset(2 * HEADER_PAD, HEADER_HEIGHT),
		ZIndex = 3,
		Parent = contentHolder,
	})
	headerLabel = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = HEADER_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		RichText = true,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, HEADER_HEIGHT),
		ZIndex = 4,
		Parent = headerBox,
	})
	UIKit.fitWidth(headerBox, headerLabel, 2 * HEADER_PAD)
	oddsBox = UIKit.slant({
		Name = "Odds",
		Color = PC.Ink,
		Transparency = PILL_TRANSPARENCY,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(2 * HEADER_PAD, HEADER_HEIGHT),
		ZIndex = 3,
		Parent = contentHolder,
	})
	oddsRow = UIKit.frame({
		Name = "Row",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, HEADER_HEIGHT),
		ZIndex = 4,
		Parent = oddsBox,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, ODDS_GAP),
		Parent = oddsRow,
	})
	UIKit.fitWidth(oddsBox, oddsRow, 2 * HEADER_PAD)
end

-- Cette méthode permet de fermer la fenêtre des packs lorsque le joueur clique RETOUR, devient restreint ou quitte le
-- shop.
local function closePacks()
	CreditPackWindow.hide()
	paintPacks()
end

-- Cette méthode permet d'ouvrir la fenêtre des packs (#395) lorsque le joueur clique PACKS DE GEMMES ou le « + » de la
-- barre ; refusée pendant une demande ou une ouverture.
openPacks = function()
	if not packsAvailable() then
		return
	end
	CreditPackWindow.show()
	paintPacks()
end

-- Cette méthode permet, dans Studio, de piloter le shop par l'attribut DebugCrateOpening du joueur (MCP, docs/ui.md) :
-- « crate:N » choisit la caisse N, « status:motif » affiche le refus du serveur pour ce motif (« insufficient »…),
-- « skinId|rareté » joue l'ouverture sans passer par le serveur (rien n'est gagné), « skinId|rareté|N » comme un
-- doublon remboursé de N dollars (#393) ; préfixe « result: » : l'écran de résultat tout de suite, sans la salle.
local function debugOpening()
	local player = Players.LocalPlayer
	local value = player:GetAttribute(DEBUG_ATTRIBUTE)
	if type(value) ~= "string" then
		return
	end
	player:SetAttribute(DEBUG_ATTRIBUTE, nil)
	if not shown or CreditPackWindow.isOpen() then
		warn("[DebugCrateOpening] shop fermé ou fenêtre des packs ouverte : ouvrir l'onglet SHOP, fermer les packs")
		return
	end
	local index = string.match(value, "^crate:(%d+)$")
	if index then
		selectCrate(tonumber(index) :: number, true)
		return
	end
	local reason = string.match(value, "^status:(.+)$")
	if reason then
		notify(PurchaseStatus.text(REFUSALS, reason))
		return
	end
	local direct = string.match(value, "^result:(.+)$")
	local spec = direct or value
	local skinId, rarityId, refundText = string.match(spec, "^([^|]+)|([^|]+)|(%d+)$")
	if not skinId then
		skinId, rarityId = string.match(spec, "^([^|]+)|([^|]+)$")
	end
	if not (skinId and rarityId) then
		warn("[DebugCrateOpening] valeur invalide : " .. value)
		return
	end
	-- Comme une réponse d'achat : sans montant, un skin nouveau ; avec, un doublon remboursé de N dollars
	local result = {
		skinId = skinId,
		rarity = rarityId,
		added = refundText == nil,
		refund = if refundText then tonumber(refundText) or 0 else 0,
	}
	if direct then
		showResultPage({
			crateIndex = current,
			skinId = skinId,
			rarityId = rarityId,
			added = result.added,
			refund = result.refund,
			test = false,
		})
	else
		presentResult(result, false)
	end
	print("[DebugCrateOpening] " .. value)
end

-- Cette méthode permet de revenir de l'écran de résultat à la page du shop (caisse ouverte toujours choisie) lorsque le
-- joueur clique RETOUR AU SHOP.
local function backToShop()
	ShopResult.hide()
	if shown then
		page.show()
		paintCrate()
	end
end

-- Cette méthode permet d'ouvrir l'Inventaire sur l'item obtenu (son emplacement, sa carte regardée) lorsque le joueur
-- clique VOIR L'INVENTAIRE sur le résultat d'un doublon.
local function openInInventory(itemId: string)
	ShopResult.hide()
	MainMenu.open("inventory")
	InventoryScreen.focus(itemId)
end

-- Cette méthode permet de construire la page Shop (encre, grand bloc, colonne, rendu de la caisse, fiche, contenu, voile
-- de la salle) lorsque le client démarre ; rien n'est rendu avant la première ouverture de l'onglet.
function ShopScreen.init()
	page = PodiumPage.new("ShopScreen", P.Slab.ShopGems, "CAISSE", "SHOP", "Caisses de skins")
	artHolder = UIKit.frame({
		Name = "CrateArt",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -ART_RIGHT, 0, ART_TOP),
		Size = UDim2.fromOffset(ART_SIZE.X, ART_SIZE.Y),
		Rotation = ART_ROTATION,
		ZIndex = 2,
		Parent = page.root,
	})
	buildColumn()
	buildInfo()
	buildContentFrame()
	-- Voile de la salle de l'ouverture, sous la barre du menu (DisplayOrder 4), au-dessus du monde
	veilGui = UIKit.create("ScreenGui", {
		Name = "ShopOpeningVeil",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 2,
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	veil = UIKit.frame({ Name = "Veil", BackgroundColor3 = PC.Ink, Size = UDim2.fromScale(1, 1), Parent = veilGui })
	ShopResult.init({
		reopen = function()
			requestCrate(lastRemote)
		end,
		back = backToShop,
		inventory = openInInventory,
	})
	CreditPackWindow.init(closePacks)
	Players.LocalPlayer:GetAttributeChangedSignal("Role"):Connect(paintBuy)
	-- Skin obtenu (achat, ouverture de test, autre serveur) : coches, compte et TOUT OBTENU suivent, sans refaire les rendus
	LocalInventory.onChanged(function()
		if shown then
			paintOwned()
		end
	end)
	-- Restriction des objets aléatoires payants (#395) connue ou changée : ACHETER et les packs suivent
	LocalWallet.observeRestricted(function()
		if LocalWallet.restricted() == true and CreditPackWindow.isOpen() then
			closePacks()
		end
		paintBuy()
	end)
	Locale.onChanged(function()
		if shown then
			paintCrate()
		end
	end)
	if RunService:IsStudio() then
		Players.LocalPlayer:GetAttributeChangedSignal(DEBUG_ATTRIBUTE):Connect(debugOpening)
	end
end

-- Cette méthode permet d'ouvrir la page Shop sur la caisse choisie (rendus faits à la première ouverture) lorsque le
-- joueur touche l'onglet SHOP.
function ShopScreen.show()
	if not page or shown then
		return
	end
	shown = true
	picked = false
	page.show()
	for index, row in rows do
		if not row.art then
			row.art = drawCrate(row.thumb, index)
		end
	end
	paintCrate()
	-- Achat payé dont la réponse est arrivée shop fermé : son ouverture se joue maintenant (#400)
	flushPending()
end

-- Cette méthode permet de décrire la vue du shop pour les analytics (#527) lorsque le client relève son écran : fenêtre
-- des packs, ouverture d'une caisse, détail d'une caisse choisie, page ; nil shop fermé.
function ShopScreen.analyticsScreen(): string?
	if not shown then
		return nil
	end
	-- L'écran de résultat fait partie de l'ouverture
	local inOpening = opening or ShopScene.isOpening() or ShopResult.isShown()
	local key = Rules.analyticsKey(CreditPackWindow.isOpen(), inOpening, picked)
	return (AnalyticsRules.Screen :: any)[key]
end

-- Cette méthode permet de fermer le shop (page, fenêtre des packs, salle de l'ouverture) lorsque le joueur change
-- d'onglet ou que la partie démarre.
function ShopScreen.hide()
	if not page or not shown then
		return
	end
	shown = false
	view += 1
	page.hide()
	ShopResult.hide()
	closePacks()
	leaveRoom(false)
	statusBox.Visible = false
	MainMenu.setGemPlus(false)
end

return ShopScreen
