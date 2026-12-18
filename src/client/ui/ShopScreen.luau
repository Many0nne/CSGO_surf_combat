-- Shop de la refonte (#772, étape 7 ; docs/ui.md « Shop et ouverture », SPEC section 7) : page vitrine du menu, plus de
-- salle 3D (ShopScene n'est plus chargé). Cotes de docs/ui/refonte/sources/Shop.dc.html (bloc de 1280 x 720, ReadingPage).
-- Colonne de gauche : les caisses en vente par monnaie (« Caisses en gemmes », et « Caisses en dollars » si le catalogue
-- en a), une ligne de 248 x 76 par caisse (nom, prix et icône, image de la caisse), choix actif en os plein. Zone
-- principale : la caisse en grand, ou le skin regardé en grand avec « ‹ Voir la caisse » ; nom en Display 68, ligne
-- dessous (« 1 skin au hasard parmi {n} », ou losanges, rareté, chance et remboursement d'un doublon) ; à droite,
-- « Caisse {nom} » puis OUVRIR {prix} en ambre, « Il te manque N » (solde trop bas, non cliquable) ou le bouton
-- indisponible avec son motif (tout obtenu, joueur restreint). Puis « Contenu n / total possédés », les chances par
-- rareté, et la grille du contenu (UIKit.skinCard : nom et chance, coche des possédés), du plus rare au plus courant,
-- deux rangées visibles puis défilement. Un clic sur une carte la regarde (anneau, teinte du décor, fondu croisé), un
-- second clic ou « ‹ Voir la caisse » revient à la caisse. Décor du menu (MenuDecor, voile vitrine) teinté par la rareté
-- du skin regardé, sinon du skin le plus rare de la caisse. Le « + » du solde ouvre les packs de gemmes
-- (CreditPackWindow). OUVRIR demande l'achat au serveur (remote `BuyCrate`, #393 : débit, tirage, remboursement d'un
-- doublon en une écriture) ; l'ouverture de test gratuite (admin, Studio : remote `OpenCrate`) est un bouton secondaire.
-- Refus : message ponctuel à la place de la ligne sous le titre (4 s). Tenues (#543) absentes (OUTFITS_ENABLED coupé ;
-- elles reviendraient dans l'Inventaire, SPEC section 1).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AnalyticsRules = require(Shared:WaitForChild("AnalyticsRules"))
local GemPacks = require(Shared:WaitForChild("GemPacks"))
local InventoryRules = require(Shared:WaitForChild("InventoryRules"))
local Locale = require(Shared:WaitForChild("Locale"))
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))
local ShopCatalog = require(Shared:WaitForChild("ShopCatalog"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local WalletRules = require(Shared:WaitForChild("WalletRules"))
local LocalInventory = require(script.Parent.Parent.systems.inventory.LocalInventory)
local LocalWallet = require(script.Parent.Parent.systems.inventory.LocalWallet)
local CrateReel = require(script.Parent.CrateReel)
local CreditPackWindow = require(script.Parent.CreditPackWindow)
local InventoryScreenRules = require(script.Parent.InventoryScreenRules)
local MainMenu = require(script.Parent.MainMenu)
local MenuDecor = require(script.Parent.MenuDecor)
local ReadingPage = require(script.Parent.ReadingPage)
local ShopScreenRules = require(script.Parent.ShopScreenRules)
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts
local TS = UITheme.TextSize
local Motion = UITheme.Motion
local Rules = ShopScreenRules

local ShopScreen = {}

-- Cotes en px de maquette (bloc de 1280 x 720, sources/Shop.dc.html)
-- stylua: ignore
local L = {
	ColumnX      = 40,
	ColumnY      = 84,
	ColumnWidth  = 248,
	ColumnGap    = 8,
	HeaderHeight = 24,   -- en-tête d'un groupe de caisses (16 / 700, ligne de 24)
	SectionGap   = 8,    -- marge en plus avant l'en-tête d'un groupe suivant
	TestGap      = 16,   -- avant l'ouverture de test (admin, Studio), sous les caisses
	RowHeight    = 76,
	RowInset     = 12,   -- nom et prix à 12 px du bord gauche, 10 px du haut et du bas
	RowInsetY    = 10,
	RowLine      = 24,
	RowImage     = 82,   -- image de la caisse : 82 px de large, à 8 px du bord droit et 10 du haut
	RowImageRight = 8,
	RowPriceIcon = 18,
	RowPriceGap  = 6,
	CrateX       = 628,  -- caisse en grand : 312 x 212
	CrateY       = 84,
	CrateSize    = Vector2.new(312, 212),
	MainX        = 328,
	MainWidth    = 912,
	HeroY        = 90,   -- skin regardé en grand : centré dans 912 x 220
	HeroHeight   = 220,
	HeroSniper   = 860,  -- largeur de l'arme : AWP 860, M9 550 (maquette)
	HeroKnife    = 550,
	HeroFit      = 1.08, -- marge de UIKit.weaponSilhouette : cadre agrandi d'autant (comme l'Inventaire)
	BackY        = 80,   -- « ‹ Voir la caisse »
	BackHeight   = 44,
	TitleBottom  = 402,  -- bas du titre et du bouton (bloc de 100 px à y = 302, aligné en bas)
	NameHeight   = 74,   -- nom Display 68, ligne de 74
	MetaHeight   = 28,
	MetaGap      = 10,
	RefundGap    = 6,
	RefundIcon   = 22,
	NameGap      = 24,   -- entre le nom et le bouton
	BuyLabel     = 20,   -- « Caisse {nom} » 16 / 20, 6 px au-dessus du bouton
	BuyLabelGap  = 6,
	ButtonGap    = 12,
	ButtonPad    = 20,   -- marge du texte du bouton d'achat (au moins 220 de large)
	BuyIcon      = 24,
	BuyGap       = 10,   -- entre « OUVRIR » et le prix
	MissingPad   = 18,
	MissingIcon  = 22,
	ContentsY    = 426,  -- « Contenu n / total possédés » et chances par rareté, ligne de 40
	ContentsHeight = 40,
	OddsGap      = 20,
	OddsItemGap  = 8,
	GridY        = 474,
	CardHeight   = 106,
	CardGap      = 12,
	Columns      = 5,
	ScrollBar    = 4,
	GridBottomPad = 20,
}
local CARD_WIDTH = (L.MainWidth - (L.Columns - 1) * L.CardGap) / L.Columns
local NOTICE_TIME = 4 -- s d'un message ponctuel (SPEC section 5)
local KNIFE_SLOT = "knife"
local DEBUG_ATTRIBUTE = "DebugCrateOpening" -- Studio seulement, voir debugView
-- Motifs de refus du serveur (CrateService), en casse de phrase : messages ponctuels de la refonte
local REFUSALS = {
	rate = "Patiente un instant",
	region = "Indisponible dans ta région",
	failed = "Achat impossible, réessaie plus tard",
	busy = "Achat déjà en cours",
	loading = "Inventaire en chargement",
	insufficient = "Solde insuffisant",
	forbidden = "Réservé",
	unknown = "Caisse inconnue",
	empty = "Caisse vide",
	owned = "Tout obtenu",
	disabled = "Shop fermé",
}
local FALLBACK = "Échec de l'achat"
-- Motif du bouton indisponible, dans la ligne au-dessus (décision de l'étape 7)
local UNAVAILABLE = { owned = "Tout obtenu", region = "Indisponible dans ta région" }

type InfoLayer = { root: Frame, name: TextLabel, meta: Frame, parts: { Instance } }
type CrateRow = { choice: UIKit.Choice, price: TextLabel, icon: Frame }
type Grid = { frame: Frame, cards: { [string]: UIKit.SkinCard }, list: { ShopScreenRules.Card } }

local page: ReadingPage.Page
local decor: MenuDecor.Decor? = nil
local built = false
local current = 1 -- caisse montrée (rang dans ShopCatalog.CRATES)
local watched: string? = nil -- skin regardé (nil : la caisse)
local interacted = false -- le joueur a choisi une caisse ou regardé un skin depuis l'ouverture (analytics)
local crateRows: { [number]: CrateRow } = {}
local crateImage: ImageLabel
local heroBox: Frame
local heroViews: { [string]: ViewportFrame } = {}
local heroKey: string? = nil
local backButton: TextButton
local infoLayers: { InfoLayer } = {}
local activeLayer = 1
local infoKey: string? = nil
local notice: TextLabel
local noticeGeneration = 0
local buyLabel: TextLabel
local buyButton: UIKit.Control
local buyVerb: TextLabel
local buyAmount: TextLabel
local buyIcon: Frame
local missingBox: Frame
local missingLabel: TextLabel
local missingIcon: Frame
local testButton: UIKit.Control
local contentsCount: TextLabel
local odds: Frame
local scroller: ScrollingFrame
local grids: { [number]: Grid } = {}
local requesting: string? = nil -- remote de la demande en vol (achat ou ouverture de test)
-- Numéro de la vue affichée, augmenté à chaque changement (caisse, shop fermé) : une réponse arrivée après un
-- changement n'est plus jouée
local view = 0
-- Dernière réponse d'achat réussie arrivée sans que sa vue soit affichée (menu quitté pendant l'achat) : montrée une
-- fois au retour sur le shop, puis effacée (#400)
local pendingPurchase: { crateId: string, result: any }? = nil

-- Cette méthode permet de donner le viewmodel d'une arme (attribut du Tool, sinon son nom) lorsqu'elle est dessinée.
local function viewmodelOf(toolName: string): string
	local folder = ReplicatedStorage:FindFirstChild("Tools")
	local tool = folder and folder:FindFirstChild(toolName)
	local viewmodel = tool and tool:GetAttribute("ViewmodelName")
	return if type(viewmodel) == "string" then viewmodel else toolName
end

-- Cette méthode permet de lire la caisse montrée lorsque l'écran se peint.
local function crateAt(): ShopCatalog.Crate?
	return ShopCatalog.CRATES[current]
end

-- Cette méthode permet de savoir si le joueur local peut ouvrir une caisse gratuitement (Studio, ou rôle Admin affiché
-- par le serveur) lorsque l'ouverture de test se montre ou non ; le serveur revérifie de son côté.
local function canOpen(): boolean
	return RunService:IsStudio() or Players.LocalPlayer:GetAttribute("Role") == "Admin"
end

-- Cette méthode permet de lire les cartes de la caisse montrée (contenu, chances, possédés) lorsque l'écran se peint.
local function currentCards(): { ShopScreenRules.Card }
	local crate = crateAt()
	if not crate then
		return {}
	end
	return Rules.cards(crate, InventoryRules.ITEMS, LocalInventory.owned())
end

-- Cette méthode permet de poser un texte de la page (Titillium, os, sans ombre) lorsqu'un morceau de l'écran se construit.
local function bodyText(parent: Instance, props: { [string]: any }): TextLabel
	local defaults: { [string]: any } = {
		FontFace = F.BodySemi,
		TextSize = TS.Label,
		TextColor3 = C.Bone,
		Parent = parent,
	}
	for key, value in props do
		defaults[key] = value
	end
	return UIKit.text(defaults)
end

-- Cette méthode permet de poser une rangée horizontale (UIListLayout) lorsqu'un morceau de l'écran aligne des éléments.
local function hlist(parent: Instance, gap: number, align: Enum.HorizontalAlignment?): UIListLayout
	return UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = align or Enum.HorizontalAlignment.Left,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, gap),
		Parent = parent,
	})
end

-- Cette méthode permet de donner à un bouton du shop sa largeur (220 au moins, `min-width` de la maquette ; au-delà, le
-- contenu plus `pad` de chaque côté) lorsque son contenu change ; contenu centré par sa rangée. AutomaticSize avec une
-- UIPadding le faisait 260 px de large au lieu de 220 (mesuré sur la superposition de l'étape 7 A).
local function fitWidth(holder: GuiObject, layout: UIListLayout, pad: number)
	local function fit()
		-- Px écran ramenés en px de maquette (échelle du bloc et appui à 0,97 compris)
		local factor = holder.AbsoluteSize.Y / UIKit.KIT.ButtonSize.Y
		if factor <= 0 then
			return
		end
		local content = layout.AbsoluteContentSize.X / factor
		local width = math.max(UIKit.KIT.ButtonSize.X, math.ceil(content + 2 * pad))
		if holder.Size.X.Offset ~= width then
			holder.Size = UDim2.fromOffset(width, UIKit.KIT.ButtonSize.Y)
		end
	end
	holder.Size = UDim2.fromOffset(UIKit.KIT.ButtonSize.X, UIKit.KIT.ButtonSize.Y)
	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit)
	holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
end

-- Cette méthode permet de faire apparaître ou disparaître en fondu (Motion.Color, sans CanvasGroup) les textes, losanges
-- et icônes d'une couche de nom lorsque la caisse ou le skin regardé change ; `instant` pose l'état d'un coup.
local function fadeLayer(layer: InfoLayer, shown: boolean, instant: boolean)
	local target = if shown then 0 else 1
	local function set(inst: Instance, prop: string)
		if instant then
			(inst :: any)[prop] = target
		else
			UIKit.tween(inst, Motion.Color, { [prop] = target })
		end
	end
	set(layer.name, "TextTransparency")
	for _, item in layer.meta:GetDescendants() do
		if item:IsA("TextLabel") then
			set(item, "TextTransparency")
		elseif item:IsA("ImageLabel") then
			-- Ombre des icônes de monnaie : gardée à sa transparence au repos (0,35) quand la couche est montrée
			local rest = if item.Name == "IconShadow" then 0.35 else 0
			if instant then
				item.ImageTransparency = if shown then rest else 1
			else
				UIKit.tween(item, Motion.Color, { ImageTransparency = if shown then rest else 1 })
			end
		elseif item:IsA("Frame") and item.Name:match("^Diamond") then
			set(item, "BackgroundTransparency")
		end
	end
	layer.root.Visible = true
end

-- Cette méthode permet de construire une couche du nom (nom Display 68 coupé par « … », ligne de 28 px dessous) lorsque
-- l'écran s'initialise ; deux couches se relaient pour le fondu croisé.
local function buildInfoLayer(block: Frame, index: number): InfoLayer
	local width = L.MainWidth - UIKit.KIT.ButtonSize.X - L.NameGap
	local root = UIKit.frame({
		Name = "Info" .. index,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(L.MainX, L.TitleBottom - L.NameHeight - L.MetaHeight),
		Size = UDim2.fromOffset(width, L.NameHeight + L.MetaHeight),
		Parent = block,
	})
	local name = UIKit.text({
		Name = "Name",
		FontFace = F.Display,
		TextSize = TS.NameMin,
		TextColor3 = C.Bone,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Size = UDim2.new(1, 0, 0, L.NameHeight),
		Parent = root,
	})
	local meta = UIKit.frame({
		Name = "Meta",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, L.NameHeight),
		Size = UDim2.new(1, 0, 0, L.MetaHeight),
		Parent = root,
	})
	hlist(meta, L.MetaGap)
	return { root = root, name = name, meta = meta, parts = {} }
end

-- Cette méthode permet de remplir la ligne sous le nom d'une couche : pour la caisse « 1 skin au hasard parmi {n} » ;
-- pour un skin, ses losanges, sa rareté, « {x} de chance » et « Si doublon +{n} » suivi de la liasse (remboursement en
-- dollars, ShopCatalog.refund).
local function fillMeta(layer: InfoLayer, card: ShopScreenRules.Card?, total: number)
	for _, part in layer.parts do
		part:Destroy()
	end
	table.clear(layer.parts)
	local meta = layer.meta
	if not card then
		local line = bodyText(meta, {
			Name = "Count",
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, L.MetaHeight),
		})
		Locale.apply(line, "1 skin au hasard parmi {n}", { n = total })
		table.insert(layer.parts, line)
		return
	end
	table.insert(layer.parts, UIKit.rarityDiamonds(meta, card.rarity.id, { LayoutOrder = 1 }))
	local rarity = bodyText(meta, {
		Name = "Rarity",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, L.MetaHeight),
		LayoutOrder = 2,
	})
	Locale.apply(rarity, InventoryScreenRules.sentenceCase(card.rarity.label))
	table.insert(layer.parts, rarity)
	local chance = bodyText(meta, {
		Name = "Chance",
		TextColor3 = C.TextSoft,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, L.MetaHeight),
		LayoutOrder = 3,
	})
	Locale.apply(chance, "{chance} de chance", { chance = ShopCatalog.chanceLabel(card.chance) })
	table.insert(layer.parts, chance)
	local refund = UIKit.frame({
		Name = "Refund",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, L.MetaHeight),
		LayoutOrder = 4,
		Parent = meta,
	})
	hlist(refund, L.RefundGap)
	local amount = bodyText(refund, {
		Name = "Amount",
		TextColor3 = C.TextSoft,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, L.MetaHeight),
		LayoutOrder = 1,
	})
	Locale.apply(amount, "Si doublon +{n}", { n = WalletRules.format(ShopCatalog.refund(card.rarity.id)) })
	UIKit.dollarIcon(refund, L.RefundIcon, { LayoutOrder = 2 })
	table.insert(layer.parts, refund)
end

-- Cette méthode permet de montrer le nom et la ligne de la caisse ou du skin regardé en fondu croisé (couche entrante,
-- couche sortante) lorsqu'ils changent ; `instant` sans fondu.
local function showInfo(cards: { ShopScreenRules.Card }, instant: boolean)
	local crate = crateAt()
	local key = (if crate then crate.id else "") .. "|" .. (watched or "")
	if key == infoKey and not instant then
		return
	end
	infoKey = key
	local card = Rules.card(cards, watched)
	local incoming = if instant then activeLayer else 3 - activeLayer
	local outgoing = 3 - incoming
	local layer = infoLayers[incoming]
	if card then
		Locale.apply(layer.name, card.name)
	elseif crate then
		Locale.apply(layer.name, crate.name)
	else
		layer.name.Text = ""
	end
	fillMeta(layer, card, #cards)
	if not instant then
		fadeLayer(layer, false, true)
	end
	fadeLayer(layer, true, instant)
	fadeLayer(infoLayers[outgoing], false, instant)
	activeLayer = incoming
end

-- Cette méthode permet de montrer la caisse en grand, ou le skin regardé en grand (un rendu par viewmodel et par skin,
-- gardé une fois construit), en fondu croisé lorsque la caisse ou le skin regardé change.
local function showHero(cards: { ShopScreenRules.Card }, instant: boolean)
	local crate = crateAt()
	local card = Rules.card(cards, watched)
	local key = if card then card.viewmodel .. "|" .. card.skin else nil
	-- Caisse en grand : son image (ShopScreenRules.CRATE_IMAGES), visible sans skin regardé
	local image = if crate then Rules.CRATE_IMAGES[crate.id] else nil
	if image then
		crateImage.Image = image
	end
	local crateShown = card == nil and image ~= nil
	if instant then
		crateImage.ImageTransparency = if crateShown then 0 else 1
	else
		UIKit.tween(crateImage, Motion.Color, { ImageTransparency = if crateShown then 0 else 1 })
	end
	backButton.Visible = card ~= nil
	if key == heroKey then
		return
	end
	heroKey = key
	if card and key and not heroViews[key] then
		local weapon = crate and InventoryRules.item(crate.weapon)
		local width = if weapon and weapon.slot == KNIFE_SLOT then L.HeroKnife else L.HeroSniper
		local frame = UIKit.frame({
			Name = "Frame" .. key,
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(width * L.HeroFit, L.HeroHeight * L.HeroFit),
			Parent = heroBox,
		})
		local viewport =
			UIKit.weaponSilhouette(frame, viewmodelOf(card.viewmodel), width / L.HeroHeight, true, card.skin)
		UIKit.addEnvironmentSky(viewport)
		viewport.Name = "Hero" .. key
		viewport.ImageTransparency = 1
		viewport.Visible = false
		heroViews[key] = viewport
	end
	for name, viewport in heroViews do
		if name == key then
			viewport.Visible = true
			if instant then
				viewport.ImageTransparency = 0
			else
				UIKit.tween(viewport, Motion.Color, { ImageTransparency = 0 })
			end
		elseif viewport.Visible then
			if instant then
				viewport.ImageTransparency = 1
				viewport.Visible = false
			else
				UIKit.tween(viewport, Motion.Color, { ImageTransparency = 1 }).Completed:Once(function()
					if heroKey ~= name then
						viewport.Visible = false
					end
				end)
			end
		end
	end
end

-- Cette méthode permet de peindre le bouton d'achat (OUVRIR {prix}, « Il te manque N », ou indisponible avec son motif
-- au-dessus), l'ouverture de test et le « + » du solde lorsque la caisse, le solde, l'inventaire, la restriction ou une
-- demande changent.
local function paintBuy()
	local crate = crateAt()
	if not (built and crate) then
		return
	end
	local currency = ShopCatalog.currencyOf(crate)
	local owned = LocalInventory.owned()
	local state = Rules.buyState({
		allOwned = ShopCatalog.allOwned(crate, InventoryRules.ITEMS, owned),
		restricted = ShopCatalog.isPaidRandom(crate) and LocalWallet.restricted() == true,
		busy = requesting ~= nil,
		balance = LocalWallet.balance(currency),
		price = crate.price,
	})
	local reason = state.reason
	if reason then
		Locale.apply(buyLabel, UNAVAILABLE[reason] or reason)
	else
		Locale.bind(buyLabel, function()
			return Locale.t("Caisse {name}", { name = Rules.crateLabel(Locale.t(crate.name)) })
		end)
	end
	buyButton.Instance.Visible = state.kind ~= "missing"
	buyButton.setEnabled(state.enabled)
	buyAmount.Text = ShopCatalog.priceLabel(crate)
	UIKit.setCurrencyIcon(buyIcon, currency)
	missingBox.Visible = state.kind == "missing"
	if state.kind == "missing" then
		Locale.apply(missingLabel, "Il te manque {n}", { n = WalletRules.format(state.missing) })
		UIKit.setCurrencyIcon(missingIcon, currency)
	end
	testButton.Instance.Visible = canOpen()
	testButton.setEnabled(requesting == nil)
	MainMenu.setPacksButton(
		(page.isShown() or CreditPackWindow.isOpen())
			and requesting == nil
			and (GemPacks.isReady() or RunService:IsStudio())
			and LocalWallet.restricted() == false
	)
end

-- Cette méthode permet de peindre la ligne « Contenu n / total possédés » et les chances par rareté (losanges, nom,
-- pour cent ; une rareté absente n'est pas listée) lorsque la caisse ou l'inventaire changent.
local function paintContents(cards: { ShopScreenRules.Card })
	Locale.apply(contentsCount, "{n} / {total} possédés", { n = Rules.ownedCount(cards), total = #cards })
	for _, child in odds:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	for order, entry in Rules.odds(cards) do
		local item = UIKit.frame({
			Name = "Odds_" .. entry.rarity.id,
			BackgroundTransparency = 1,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, L.ContentsHeight),
			LayoutOrder = order,
			Parent = odds,
		})
		hlist(item, L.OddsItemGap)
		UIKit.rarityDiamonds(item, entry.rarity.id, { LayoutOrder = 1 })
		local name = bodyText(item, {
			Name = "Name",
			TextSize = TS.Detail,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, L.ContentsHeight),
			LayoutOrder = 2,
		})
		Locale.apply(name, InventoryScreenRules.sentenceCase(entry.rarity.label))
		bodyText(item, {
			Name = "Chance",
			Text = ShopCatalog.chanceLabel(entry.chance),
			TextSize = TS.Detail,
			TextColor3 = C.TextSoft,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, L.ContentsHeight),
			LayoutOrder = 3,
		})
	end
end

local paintView: (instant: boolean) -> ()

-- Cette méthode permet de regarder une carte (ou de revenir à la caisse si elle l'était déjà) lorsque le joueur la touche.
local function onCard(skin: string)
	watched = if watched == skin then nil else skin
	interacted = true
	paintView(false)
end

-- Cette méthode permet de construire (une fois par caisse) ou de montrer la grille du contenu de la caisse montrée
-- (cartes de 172,8 x 106, 5 par ligne, du plus rare au plus courant) et de marquer les possédées et la regardée,
-- lorsque la caisse, l'inventaire ou le regard changent.
local function paintGrid(cards: { ShopScreenRules.Card })
	local grid = grids[current]
	if not grid then
		local frame = UIKit.frame({
			Name = "Crate" .. current,
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(L.MainWidth, 0),
			Parent = scroller,
		})
		grid = { frame = frame, cards = {}, list = cards }
		for index, card in cards do
			local column, row = (index - 1) % L.Columns, (index - 1) // L.Columns
			local cardView = UIKit.skinCard(frame, {
				viewmodel = viewmodelOf(card.viewmodel),
				skinId = card.skin,
				rarity = card.rarity.id,
				name = InventoryScreenRules.skinLabel(card.name),
				detail = ShopCatalog.chanceLabel(card.chance),
				size = Vector2.new(CARD_WIDTH, L.CardHeight),
			}, {
				Name = "Card_" .. card.skin,
				Position = UDim2.fromOffset(column * (CARD_WIDTH + L.CardGap), row * (L.CardHeight + L.CardGap)),
			})
			local skin = card.skin
			cardView.onActivated(function()
				onCard(skin)
			end)
			grid.cards[skin] = cardView
		end
		local rows = math.ceil(#cards / L.Columns)
		frame.Size =
			UDim2.fromOffset(L.MainWidth, math.max(0, rows * L.CardHeight + (rows - 1) * L.CardGap) + L.GridBottomPad)
		grids[current] = grid
	end
	for index, other in grids do
		other.frame.Visible = index == current
	end
	scroller.CanvasSize = UDim2.fromOffset(0, grid.frame.Size.Y.Offset)
	for _, card in cards do
		local cardView = grid.cards[card.skin]
		if cardView then
			cardView.setWatched(card.skin == watched)
			cardView.setTag(if card.owned then "owned" else nil)
		end
	end
end

-- Cette méthode permet de marquer la caisse montrée dans la colonne (aplat os, texte Ground ; prix et nom suivent)
-- lorsqu'elle change.
local function paintColumn()
	for index, row in crateRows do
		local active = index == current
		row.choice.setActive(active)
		row.price.TextColor3 = if active then C.Ground else C.Bone
	end
end

-- Cette méthode permet de tout repeindre (colonne, grand rendu, nom, bouton, contenu, grille, teinte du décor) lorsque
-- la caisse, le skin regardé ou l'inventaire changent ; `instant` sans fondu.
paintView = function(instant: boolean)
	if not built then
		return
	end
	local cards = currentCards()
	if watched and not Rules.card(cards, watched) then
		watched = nil
	end
	paintColumn()
	showHero(cards, instant)
	showInfo(cards, instant)
	paintBuy()
	paintContents(cards)
	paintGrid(cards)
	if decor and page.isShown() then
		decor.setTint(Rules.tint(cards, watched), instant)
	end
end

-- Cette méthode permet de montrer une caisse (la caisse en grand, sans skin regardé, grille en haut) lorsque le joueur
-- la choisit dans la colonne.
local function selectCrate(index: number, instant: boolean?)
	if not ShopCatalog.CRATES[index] then
		return
	end
	if index ~= current then
		view += 1
	end
	current = index
	watched = nil
	scroller.CanvasPosition = Vector2.zero
	paintView(instant == true)
end

-- Cette méthode permet d'afficher un message ponctuel à la place de la ligne sous le titre (os, 4 s, SPEC section 5)
-- lorsque le serveur refuse un achat ou que le résultat d'une ouverture tient en une ligne ; `text` est le français.
local function showNotice(text: string, args: { [string]: any }?)
	noticeGeneration += 1
	local generation = noticeGeneration
	Locale.apply(notice, text, args)
	notice.Visible = true
	for _, layer in infoLayers do
		layer.meta.Visible = false
	end
	task.delay(NOTICE_TIME, function()
		if generation == noticeGeneration then
			notice.Visible = false
			for _, layer in infoLayers do
				layer.meta.Visible = true
			end
		end
	end)
end

-- Cette méthode permet de jouer l'ouverture d'une réponse réussie (bande qui défile puis résultat, CrateReel) lorsque le
-- serveur a donné le skin (ou remboursé le doublon) ; `replayed` (#400) : ni « Nouveau skin » ni « Déjà possédé ».
local function presentResult(crate: ShopCatalog.Crate, result: any)
	local added: boolean? = if result.replayed == true then nil else result.added ~= false
	CrateReel.play({
		crate = crate,
		skin = result.skinId,
		added = added,
		refund = if type(result.refund) == "number" then result.refund else 0,
		onClosed = function()
			if page.isShown() then
				paintView(false)
			end
		end,
	})
end

-- Cette méthode permet de montrer la réponse d'achat gardée lorsque le shop est ouvert (réponse arrivée shop fermé ou
-- vue changée) : la caisse payée est montrée, la réponse est consommée et ne revient pas (#400).
local function flushPending()
	local kept = pendingPurchase
	if not (kept and page and page.isShown()) or requesting then
		return
	end
	for index, crate in ShopCatalog.CRATES do
		if crate.id == kept.crateId then
			pendingPurchase = nil
			selectCrate(index, true)
			presentResult(crate, kept.result)
			return
		end
	end
end

-- Cette méthode permet de demander la caisse montrée au serveur (`remoteName` : achat ou ouverture de test), puis de
-- montrer le résultat lorsque le joueur clique ; une demande à la fois, bouton inactif jusqu'à la réponse.
local function requestCrate(remoteName: string)
	local crate = crateAt()
	if requesting or not crate then
		return
	end
	requesting = remoteName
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
		if not page.isShown() or view ~= seen then
			-- Shop fermé ou autre caisse montrée pendant la demande : un achat réussi est gardé (payé, jamais montré sinon)
			-- et s'affiche au retour sur le shop (#400) ; un refus ou une ouverture de test ne sont pas rejoués
			if revealed and remoteName == NetworkProtocol.Names.BUY_CRATE then
				pendingPurchase = { crateId = crate.id, result = result }
				flushPending()
			end
			return
		end
		if not (ok and type(result) == "table") then
			showNotice(FALLBACK)
			return
		end
		if not result.ok then
			showNotice(REFUSALS[result.reason] or FALLBACK)
			return
		end
		presentResult(crate, result)
	end)
end

-- Cette méthode permet de construire la colonne des caisses (un en-tête par monnaie présente, une ligne de 248 x 76 par
-- caisse : nom, prix et icône, image) lorsque l'écran s'initialise.
local function buildColumn(block: Frame)
	local column = UIKit.frame({
		Name = "Crates",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(L.ColumnX, L.ColumnY),
		Size = UDim2.fromOffset(L.ColumnWidth, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Parent = block,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, L.ColumnGap),
		Parent = column,
	})
	local order = 0
	for sectionIndex, section in Rules.sections(ShopCatalog.CRATES) do
		if sectionIndex > 1 then
			order += 1
			UIKit.frame({
				Name = "SectionGap",
				BackgroundTransparency = 1,
				Size = UDim2.fromOffset(1, L.SectionGap - L.ColumnGap),
				LayoutOrder = order,
				Parent = column,
			})
		end
		order += 1
		local header = bodyText(column, {
			Name = "Header_" .. section.currency,
			FontFace = F.BodyBold,
			TextSize = TS.Detail,
			TextColor3 = C.TextSoft,
			Size = UDim2.fromOffset(L.ColumnWidth, L.HeaderHeight),
			LayoutOrder = order,
		})
		Locale.apply(header, section.header)
		for _, index in section.crates do
			local crate = ShopCatalog.CRATES[index]
			order += 1
			local choice = UIKit.choice(column, "", {
				Name = "Crate_" .. crate.id,
				Size = UDim2.fromOffset(L.ColumnWidth, L.RowHeight),
				LayoutOrder = order,
			})
			local button = choice.Instance
			choice.Label.Position = UDim2.fromOffset(L.RowInset, L.RowInsetY)
			choice.Label.Size = UDim2.new(1, -2 * L.RowInset - L.RowImage, 0, L.RowLine)
			Locale.bind(choice.Label, function()
				return Rules.crateLabel(Locale.t(crate.name))
			end)
			local image = Rules.CRATE_IMAGES[crate.id]
			if image then
				UIKit.create("ImageLabel", {
					Name = "Image",
					Image = image,
					BackgroundTransparency = 1,
					ScaleType = Enum.ScaleType.Fit,
					AnchorPoint = Vector2.new(1, 0),
					Position = UDim2.new(1, -L.RowImageRight, 0, L.RowInsetY),
					Size = UDim2.fromOffset(L.RowImage, math.round(L.RowImage * L.CrateSize.Y / L.CrateSize.X)),
					ZIndex = button.ZIndex,
					Parent = button,
				})
			end
			local priceRow = UIKit.frame({
				Name = "Price",
				BackgroundTransparency = 1,
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.new(0, L.RowInset, 1, -L.RowInsetY),
				Size = UDim2.fromOffset(0, L.RowLine),
				AutomaticSize = Enum.AutomaticSize.X,
				ZIndex = button.ZIndex,
				Parent = button,
			})
			hlist(priceRow, L.RowPriceGap)
			local price = bodyText(priceRow, {
				Name = "Amount",
				Text = ShopCatalog.priceLabel(crate),
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, L.RowLine),
				LayoutOrder = 1,
			})
			local icon = UIKit.currencyIcon(ShopCatalog.currencyOf(crate), priceRow, L.RowPriceIcon, 0, {
				LayoutOrder = 2,
			})
			choice.onActivated(function()
				interacted = true
				if index ~= current or watched then
					selectCrate(index)
				end
			end)
			crateRows[index] = { choice = choice, price = price, icon = icon }
		end
	end
	-- Ouverture de test gratuite (admin, Studio) : bouton secondaire sous les caisses, hors de la zone du nom (à côté
	-- d'OUVRIR, il chevauchait la ligne d'un skin regardé)
	order += 1
	UIKit.frame({
		Name = "TestGap",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(1, L.TestGap - L.ColumnGap),
		LayoutOrder = order,
		Parent = column,
	})
	order += 1
	testButton = UIKit.secondaryButton(column, "OUVERTURE DE TEST", {
		Name = "TestOpen",
		TextSize = UITheme.css(20),
		Size = UDim2.fromOffset(L.ColumnWidth, UIKit.KIT.ButtonSize.Y),
		LayoutOrder = order,
	})
	Locale.apply(testButton.Instance, "OUVERTURE DE TEST")
	testButton.onActivated(function()
		requestCrate(NetworkProtocol.Names.OPEN_CRATE)
	end)
end

-- Cette méthode permet de construire la zone du haut (caisse en grand, skin en grand, « ‹ Voir la caisse », deux
-- couches de nom, message ponctuel) lorsque l'écran s'initialise.
local function buildHero(block: Frame)
	crateImage = UIKit.create("ImageLabel", {
		Name = "Crate",
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		Position = UDim2.fromOffset(L.CrateX, L.CrateY),
		Size = UDim2.fromOffset(L.CrateSize.X, L.CrateSize.Y),
		Parent = block,
	})
	heroBox = UIKit.frame({
		Name = "Hero",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(L.MainX + L.MainWidth / 2, L.HeroY + L.HeroHeight / 2),
		Size = UDim2.fromOffset(L.MainWidth * L.HeroFit, L.HeroHeight * L.HeroFit),
		Parent = block,
	})
	backButton = UIKit.button({
		Name = "BackToCrate",
		Text = "",
		FontFace = F.BodySemi,
		TextSize = TS.Label,
		TextColor3 = C.TextSoft,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Position = UDim2.fromOffset(L.MainX, L.BackY),
		Size = UDim2.fromOffset(0, L.BackHeight),
		Visible = false,
		ZIndex = 3,
		Parent = block,
	})
	Locale.apply(backButton, "‹ Voir la caisse")
	UIKit.setFocusRing(backButton)
	UIKit.hover(backButton, backButton, { TextColor3 = C.TextSoft }, { TextColor3 = C.Bone })
	backButton.Activated:Connect(function()
		if watched then
			watched = nil
			paintView(false)
		end
	end)
	for index = 1, 2 do
		infoLayers[index] = buildInfoLayer(block, index)
	end
	notice = bodyText(block, {
		Name = "Notice",
		Position = UDim2.fromOffset(L.MainX, L.TitleBottom - L.MetaHeight),
		Size = UDim2.fromOffset(L.MainWidth - UIKit.KIT.ButtonSize.X - L.NameGap, L.MetaHeight),
		Visible = false,
	})
end

-- Cette méthode permet de faire suivre au contenu du bouton d'achat (verbe, montant, icône) la couleur et la
-- transparence du texte que la charte donne au bouton (états survol, appui, indisponible) lorsqu'elles changent.
local function mirrorButtonText(button: TextButton, labels: { TextLabel }, icon: Frame)
	local function sync()
		for _, label in labels do
			label.TextColor3 = button.TextColor3
			label.TextTransparency = button.TextTransparency
		end
		for _, image in icon:GetChildren() do
			if image:IsA("ImageLabel") then
				image.ImageTransparency = if image.Name == "IconShadow"
					then 1
					else math.clamp(button.TextTransparency, 0, 1)
			end
		end
	end
	button:GetPropertyChangedSignal("TextColor3"):Connect(sync)
	button:GetPropertyChangedSignal("TextTransparency"):Connect(sync)
	sync()
end

-- Cette méthode permet de construire la zone d'achat à droite du nom (« Caisse {nom} » ou motif, puis l'ouverture de
-- test, OUVRIR {prix} en ambre ou « Il te manque N ») lorsque l'écran s'initialise.
local function buildBuy(block: Frame)
	local area = UIKit.frame({
		Name = "Buy",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.fromOffset(L.MainX + L.MainWidth, L.TitleBottom),
		Size = UDim2.fromOffset(L.MainWidth, L.BuyLabel + L.BuyLabelGap + UIKit.KIT.ButtonSize.Y),
		Parent = block,
	})
	buyLabel = bodyText(area, {
		Name = "Label",
		TextSize = TS.Detail,
		TextColor3 = C.TextSoft,
		TextXAlignment = Enum.TextXAlignment.Right,
		Size = UDim2.new(1, 0, 0, L.BuyLabel),
	})
	local row = UIKit.frame({
		Name = "Buttons",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, L.BuyLabel + L.BuyLabelGap),
		Size = UDim2.new(1, 0, 0, UIKit.KIT.ButtonSize.Y),
		Parent = area,
	})
	hlist(row, L.ButtonGap, Enum.HorizontalAlignment.Right)
	-- OUVRIR {prix} [icône] : verbe et prix dans le bouton (10 px d'écart, 6 entre le montant et l'icône), au moins 220
	buyButton = UIKit.primaryButton(row, "", {
		Name = "Open",
		LayoutOrder = 2,
	})
	local button = buyButton.Instance
	-- Largeur : 220 au moins (maquette : texte centré, environ 34 px de marge), plus large seulement si le texte et
	-- 20 px de marge de chaque côté ne tiennent pas
	fitWidth(button, hlist(button, L.BuyGap, Enum.HorizontalAlignment.Center), L.ButtonPad)
	buyVerb = UIKit.text({
		Name = "Verb",
		FontFace = F.Display,
		TextSize = TS.Button,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, UIKit.KIT.ButtonSize.Y),
		LayoutOrder = 1,
		ZIndex = button.ZIndex,
		Parent = button,
	})
	Locale.apply(buyVerb, "OUVRIR")
	local price = UIKit.frame({
		Name = "Price",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, UIKit.KIT.ButtonSize.Y),
		LayoutOrder = 2,
		ZIndex = button.ZIndex,
		Parent = button,
	})
	hlist(price, L.RowPriceGap)
	buyAmount = UIKit.text({
		Name = "Amount",
		FontFace = F.Display,
		TextSize = TS.Button,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, UIKit.KIT.ButtonSize.Y),
		LayoutOrder = 1,
		ZIndex = button.ZIndex,
		Parent = price,
	})
	buyIcon = UIKit.currencyIcon(WalletRules.GEMS, price, L.BuyIcon, 0, { LayoutOrder = 2 })
	mirrorButtonText(button, { buyVerb, buyAmount }, buyIcon)
	buyButton.onActivated(function()
		requestCrate(NetworkProtocol.Names.BUY_CRATE)
	end)
	-- « Il te manque N » : boîte non cliquable, Bone à 0,08, texte TextSoft 20
	missingBox = UIKit.frame({
		Name = "Missing",
		BackgroundColor3 = C.Bone,
		BackgroundTransparency = 0.92,
		Size = UDim2.fromOffset(0, UIKit.KIT.ButtonSize.Y),
		LayoutOrder = 3,
		Visible = false,
		Parent = row,
	})
	fitWidth(missingBox, hlist(missingBox, L.BuyGap, Enum.HorizontalAlignment.Center), L.MissingPad)
	missingLabel = bodyText(missingBox, {
		Name = "Label",
		TextSize = TS.PhraseMax,
		TextColor3 = C.TextSoft,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, UIKit.KIT.ButtonSize.Y),
		LayoutOrder = 1,
	})
	missingIcon = UIKit.currencyIcon(WalletRules.GEMS, missingBox, L.MissingIcon, 0, { LayoutOrder = 2 })
end

-- Cette méthode permet de construire la ligne « Contenu n / total possédés », la place des chances par rareté et la
-- grille défilante du contenu lorsque l'écran s'initialise.
local function buildContents(block: Frame)
	local head = UIKit.frame({
		Name = "ContentsHead",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(L.MainX, L.ContentsY),
		Size = UDim2.fromOffset(L.MainWidth, L.ContentsHeight),
		Parent = block,
	})
	local left = UIKit.frame({
		Name = "Count",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, L.ContentsHeight),
		Parent = head,
	})
	hlist(left, 5)
	local title = bodyText(left, {
		Name = "Title",
		FontFace = F.BodyBold,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, L.ContentsHeight),
		LayoutOrder = 1,
	})
	Locale.apply(title, "Contenu")
	contentsCount = bodyText(left, {
		Name = "Owned",
		TextSize = TS.Detail,
		TextColor3 = C.TextSoft,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, L.ContentsHeight),
		LayoutOrder = 2,
	})
	odds = UIKit.frame({
		Name = "Odds",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, L.ContentsHeight),
		Parent = head,
	})
	hlist(odds, L.OddsGap, Enum.HorizontalAlignment.Right)
	scroller = UIKit.create("ScrollingFrame", {
		Name = "Grid",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(L.MainX, L.GridY),
		Size = UDim2.fromOffset(L.MainWidth + L.CardGap, UITheme.Layout.ReferenceHeight - L.GridY),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = L.ScrollBar,
		ScrollBarImageColor3 = C.Bone,
		CanvasSize = UDim2.fromOffset(0, 0),
		Parent = block,
	})
end

-- Cette méthode permet d'afficher la page (fondu avec montée), puis de repeindre ses boutons à la fin du fondu lorsque
-- le shop s'ouvre : le fondu remet les transparences relevées à son début, fausses si l'état d'un bouton a changé entre
-- temps (inventaire ou solde arrivés pendant l'entrée : OUVRIR restait ambre à 0,92 de transparence, vu sur téléphone).
local function showPage()
	page.show()
	task.delay(Motion.Enter.Time + 0.05, function()
		if not page.isShown() then
			return
		end
		for _, control in { buyButton, testButton } do
			if control.refresh then
				control.refresh(true)
			end
		end
	end)
end

-- Cette méthode permet de fermer la page des packs et de revenir au shop lorsque le joueur clique RETOUR AU SHOP ou
-- devient restreint.
local function closePacks()
	if not CreditPackWindow.isOpen() then
		return
	end
	CreditPackWindow.hide()
	showPage()
	paintView(true)
end

-- Cette méthode permet d'ouvrir la page des packs de gemmes (le shop sort en fondu) lorsque le joueur clique le « + »
-- du solde ; refusée pendant une demande d'achat.
local function openPacks()
	if requesting or CreditPackWindow.isOpen() or not page.isShown() then
		return
	end
	CreditPackWindow.show()
	if CreditPackWindow.isOpen() then
		page.hide()
	end
end

-- Cette méthode permet, dans Studio, de piloter le shop par l'attribut DebugCrateOpening du joueur (contexte Client,
-- captures par le MCP, docs/ui.md) : « open » ouvre l'onglet Shop, « crate:N » montre la caisse N, « card:N » regarde
-- la N-ième carte de la grille,
-- « packs » ouvre les packs de gemmes.
local function debugView()
	local player = Players.LocalPlayer
	local value = player:GetAttribute(DEBUG_ATTRIBUTE)
	if type(value) ~= "string" then
		return
	end
	player:SetAttribute(DEBUG_ATTRIBUTE, nil)
	-- « open » : onglet Shop comme au clic (le clic simulé du MCP n'atteint pas la barre sur un téléphone simulé)
	if value == "open" then
		MainMenu.select("shop")
		print("[DebugCrateOpening] open")
		return
	end
	if not page.isShown() and value ~= "packs" then
		warn("[DebugCrateOpening] shop fermé : ouvrir l'onglet Shop")
		return
	end
	local crateIndex = string.match(value, "^crate:(%d+)$")
	local cardIndex = string.match(value, "^card:(%d+)$")
	if crateIndex then
		selectCrate(tonumber(crateIndex) :: number, true)
	elseif cardIndex then
		local card = currentCards()[tonumber(cardIndex) :: number]
		watched = if card then card.skin else nil
		paintView(true)
	elseif value == "packs" then
		openPacks()
	elseif string.find(value, "^skin%.") then
		-- « skinId|new », « skinId|dup|N », « skinId|replay » : ouverture jouée sans le serveur (rien n'est gagné)
		local parts = string.split(value, "|")
		local crate = crateAt()
		if not crate then
			return
		end
		local kind = parts[2] or "new"
		presentResult(crate, {
			skinId = parts[1],
			added = kind ~= "dup",
			replayed = kind == "replay",
			refund = tonumber(parts[3]) or 0,
		})
	else
		warn("[DebugCrateOpening] valeur inconnue : " .. value)
		return
	end
	print("[DebugCrateOpening] " .. value)
end

-- Cette méthode permet de construire la page (cachée) lorsque le client démarre ; elle suit ensuite l'inventaire, le
-- solde, le rôle et la restriction des objets aléatoires payants.
function ShopScreen.init()
	-- Sous les onglets du menu (4) et la page des packs (3)
	page = ReadingPage.new("ShopScreen", 2)
	decor = MainMenu.decor()
	local block = page.block
	buildColumn(block)
	buildHero(block)
	buildBuy(block)
	buildContents(block)
	built = true
	CreditPackWindow.init(closePacks)
	CrateReel.init()
	MainMenu.setPacksButton(false, openPacks)
	-- Skin obtenu (achat, ouverture de test, autre serveur) : coches, « possédés », « Tout obtenu »
	LocalInventory.onChanged(function()
		if page.isShown() then
			paintView(false)
		end
	end)
	local function repaintBuy()
		if page.isShown() or CreditPackWindow.isOpen() then
			paintBuy()
		end
	end
	Players.LocalPlayer:GetAttributeChangedSignal("Role"):Connect(repaintBuy)
	LocalWallet.observe(repaintBuy, WalletRules.DOLLARS)
	LocalWallet.observe(repaintBuy, WalletRules.GEMS)
	LocalWallet.observeRestricted(repaintBuy)
	if RunService:IsStudio() then
		Players.LocalPlayer:GetAttributeChangedSignal(DEBUG_ATTRIBUTE):Connect(debugView)
	end
	selectCrate(1, true)
end

-- Cette méthode permet d'ouvrir le shop (fondu avec montée, caisse montrée, teinte du décor, « + » du solde) lorsque le
-- joueur touche l'onglet Shop.
function ShopScreen.show()
	if not built or page.isShown() then
		return
	end
	interacted = false
	paintView(true)
	showPage()
	-- Teinte du décor en transition depuis celle de la page quittée (Motion.Tint), puis « + » du solde
	if decor then
		decor.setTint(Rules.tint(currentCards(), watched))
	end
	paintBuy()
	-- Achat payé dont la réponse est arrivée shop fermé : son résultat s'affiche maintenant (#400)
	flushPending()
end

-- Cette méthode permet de décrire la vue du shop pour les analytics (#527) lorsque le client relève son écran : page
-- des packs, caisse ou skin choisis par le joueur (détail), arrivée sur le shop ; nil shop fermé.
function ShopScreen.analyticsScreen(): string?
	if CrateReel.isOpen() then
		return AnalyticsRules.Screen.CRATE_OPENING
	end
	if CreditPackWindow.isOpen() then
		return AnalyticsRules.Screen.CREDIT_PACKS
	end
	if not (built and page.isShown()) then
		return nil
	end
	return if interacted then AnalyticsRules.Screen.SHOP_DETAIL else AnalyticsRules.Screen.SHOP
end

-- Cette méthode permet de fermer le shop et la page des packs (fondu de sortie) lorsque le joueur change d'onglet ou
-- que la partie démarre.
function ShopScreen.hide()
	if not built then
		return
	end
	CrateReel.close(true)
	CreditPackWindow.hide()
	MainMenu.setPacksButton(false)
	if page.isShown() then
		view += 1
		page.hide()
	end
end

return ShopScreen
