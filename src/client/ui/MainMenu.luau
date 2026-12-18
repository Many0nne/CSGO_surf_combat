-- Menu principal (docs/ui.md « Charte de la refonte », #772 étape 3). Barre du haut de la refonte (SPEC section 6) :
-- onglets Inventaire · Shop · Infos · Apprendre · JOUER · Réglages · Feedback à partir de x = 268 du bloc (après les
-- boutons Roblox), JOUER en Display 26 sans boîte, trait os de 3 px sous l'onglet ouvert qui glisse d'un onglet à
-- l'autre (Motion.Nav) ; solde dollars puis gemmes à droite (marge 40). Dessous, un seul décor teinté pour tout le menu
-- (MenuDecor) : il ne bouge pas quand la page change, seul le contenu entre en fondu avec 12 px de montée
-- (Motion.Enter) pendant que l'ancien sort (Motion.Exit). Pages refaites : Inventaire (InventoryScreen), Jouer
-- (LobbyScreen, page d'arrivée du menu) et les pages à lire (Réglages, Infos, Apprendre, Feedback : ReadingPage, voile
-- uniforme) et le Shop (ShopScreen, étape 7 : page vitrine, « + » des packs de gemmes dans le solde). On choisit à la
-- souris système, rien ne se tire. Récompense du jour (#616, DailyRewardBlock) inchangée : masquée tant que le shop
-- l'est, et absente de la page Shop.
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Locale = require(Shared:WaitForChild("Locale"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local WalletRules = require(Shared:WaitForChild("WalletRules"))
local EconomyRules = require(Shared:WaitForChild("EconomyRules"))
local InventoryRules = require(Shared:WaitForChild("InventoryRules"))
local LocalInventory = require(script.Parent.Parent.systems.inventory.LocalInventory)
local LocalWallet = require(script.Parent.Parent.systems.inventory.LocalWallet)
local MenuScene = require(script.Parent.Parent.systems.game.MenuScene)
local InventoryScreen = require(script.Parent.InventoryScreen)
local InventoryScreenRules = require(script.Parent.InventoryScreenRules)
local MenuCursor = require(script.Parent.MenuCursor)
local MenuDecor = require(script.Parent.MenuDecor)
local MenuShot = require(script.Parent.MenuShot)
local DailyRewardBlock = require(script.Parent.DailyRewardBlock)
local UIKit = require(script.Parent.UIKit)
local UIKitRules = require(script.Parent.UIKitRules)

local C = UITheme.Colors
local F = UITheme.Fonts
local TS = UITheme.TextSize
local Motion = UITheme.Motion

export type Page = "home" | "shop" | "infos" | "learn" | "settings" | "feedback" | "lobby"

local MainMenu = {}

-- Pages refaites (#772) : décor teinté du menu et barre du haut immobiles, contenu en fondu (toutes depuis l'étape 7)
local REFONTE_PAGES: { [string]: boolean } =
	{ home = true, lobby = true, settings = true, infos = true, learn = true, feedback = true, shop = true }
-- Pages à lire (étape 4) : voile uniforme à 0,62 sur le décor (SPEC section 4)
local READING_PAGES: { [string]: boolean } = { settings = true, infos = true, learn = true, feedback = true }
-- Pages vitrine : voile vertical (SPEC section 4) ; elles teintent elles-mêmes le décor (skin ou caisse regardés)
local SHOWCASE_PAGES: { [string]: boolean } = { home = true, shop = true }
-- « + » du solde (SPEC section 6, sur le Shop seulement) : 44 x 40, 4 px de marge en plus de l'écart de la ligne, croix
-- de 16 px en trait de 3 (sources/Shop.dc.html)
local PLUS_SIZE = Vector2.new(44, 40)
local PLUS_MARGIN = 4
local PLUS_CROSS = 16
local PLUS_STROKE = 3
-- Montée du contenu qui entre (px de maquette, SPEC section 5)
local ENTER_RISE = 12
-- Barre du haut (px de maquette) : onglets de 44 px centrés dans la barre de 60, solde à droite (marge 40, y = 20)
local TAB_HEIGHT = 44
local BALANCE_RIGHT = 40
local BALANCE_TOP = 20
local BALANCE_HEIGHT = 40
local BALANCE_GAP = 8
local GEM_MARGIN = 10 -- marge avant le montant des gemmes, en plus de l'écart de la ligne
-- Icônes du solde (WalletRules) : côté du carré, l'image y tient en entier (substituts de la maquette : 30 x 22, 26 x 24)
local BALANCE_ICON_SIZE = 32
-- Message ponctuel des pages non refaites (apparition impossible, #219 ; entraînement), sous la barre du haut
local NOTICE_Y = 72
local NOTICE_TIME = 4
-- Récompense du jour (#616), sous le solde ; absente de la page Shop (#772 étape 7, maquette), logique inchangée
local REWARD_Y = 68
local EDGE = 28 -- marge de la récompense du jour (gabarit des anciens écrans)
local BALANCE_COUNT_TIME = 0.6 -- s pour compter jusqu'au nouveau solde à l'arrivée des jetons
-- Onglets, de gauche à droite (SPEC section 6) ; JOUER ouvre le lobby (#523), page d'arrivée du menu
local TABS: { UIKit.TabItem } = {
	{ id = "home", label = "Inventaire" },
	{ id = "shop", label = "Shop" },
	{ id = "infos", label = "Infos" },
	{ id = "learn", label = "Apprendre" },
	{ id = "lobby", label = "JOUER", font = F.Display, textSize = TS.PlayTab },
	{ id = "settings", label = "Réglages" },
	{ id = "feedback", label = "Feedback" },
}
-- Shop masqué (#744, EconomyRules.SHOP_ENABLED) : ni onglet Shop, ni récompense du jour ; le solde en dollars reste
-- (#736, EconomyRules.EARNING_ENABLED)
if not EconomyRules.shopEnabled() then
	for i = #TABS, 1, -1 do
		if TABS[i].id == "shop" then
			table.remove(TABS, i)
		end
	end
end

local gui: ScreenGui
local tabsGui: ScreenGui
local decor: MenuDecor.Decor
local decorRoot: Frame
local inventoryContent: Frame
local inventoryBlock: UIKit.MenuBlock
local tabBar: UIKit.TabBar
local topBar: Frame
local topBarScale: UIScale
local balanceRow: Frame?
local balanceRowScale: UIScale?
local overlay: Frame
local callbacks: { [string]: (() -> ())? } = {}
local pageNotices: { [string]: (text: string, args: { [string]: any }?) -> () } = {}
local currentPage: Page = "home"
local notice: TextLabel
local noticeGeneration = 0
local rewardHolder: Frame?
-- « + » du solde (packs de gemmes) : visible sur le Shop quand celui-ci le demande, action donnée par le Shop
local plusButton: TextButton?
local plusWanted = false
local plusAction: (() -> ())? = nil
-- Solde affiché (#616) : figé pendant le vol des jetons de la récompense, puis compté jusqu'à la valeur reçue
local balanceIcon: Frame?
local balanceScale: UIScale?
local balanceHeld = false
local balanceShown: number? = nil
local balanceLatest: number? = nil
local balanceCount = 0
local paintBalance: (number?) -> () = function() end

-- Cette méthode permet d'appeler un rappel enregistré lorsqu'un choix du menu est confirmé.
local function fire(name: string)
	local fn = callbacks[name]
	if fn then
		fn()
	end
end

-- Cette méthode permet d'aller sur un onglet lorsque le joueur le touche : l'écran ouvert se ferme d'abord (sans repasser
-- par l'Inventaire), puis la page demandée s'ouvre.
local function goTo(page: string)
	if page == currentPage then
		return
	end
	if page == "home" then
		fire("home")
		return
	end
	fire("leave")
	fire(page)
end

-- Cette méthode permet de montrer le « + » du solde (et sa marge) lorsque la page ou la demande du Shop change : sur la
-- page Shop seulement, quand le Shop le demande.
local function paintPlus()
	local plus = plusButton
	if not plus then
		return
	end
	local shown = plusWanted and currentPage == "shop"
	plus.Visible = shown
	local gap = plus.Parent and plus.Parent:FindFirstChild("PlusGap")
	if gap and gap:IsA("GuiObject") then
		gap.Visible = shown
	end
end

-- Cette méthode permet de lire la teinte du décor hors Inventaire (rareté du sniper équipé, SPEC section 4 et
-- décision de l'étape 2) lorsque Jouer s'affiche ou que l'équipement change.
local function equippedTint(): Color3
	local loadout = LocalInventory.equipped()[InventoryRules.SLOTS[1]]
	return InventoryScreenRules.tint(loadout and loadout.skin)
end

-- Cette méthode permet de resserrer les onglets de la barre du haut lorsque la barre déborderait sur le solde (téléphone :
-- onglets poussés à droite par les boutons Roblox) : marge de UIKitRules.tabPadding, 13 sur PC, jamais sous le plancher.
local function fitTabs()
	local scale = topBarScale and topBarScale.Scale or 0
	if not (tabBar and topBar) or scale <= 0 then
		return
	end
	local row = balanceRow
	local available = if row then (row.AbsolutePosition.X - topBar.AbsolutePosition.X) / scale else math.huge
	tabBar.setPadding(UIKitRules.tabPadding(available, tabBar.textWidth(), tabBar.count()))
end

-- Cette méthode permet de placer la barre du haut et le solde (px écran, à l'échelle du bloc) lorsque la fenêtre ou la
-- barre de Roblox change : ils restent fixes quand la page défile (téléphone).
local function placeTopBar()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local viewport = camera.ViewportSize
	local inset = GuiService.TopbarInset
	local layout = UIKitRules.menuLayout(viewport.X, viewport.Y, inset.Max.Y)
	local x, y = UIKitRules.topBarPosition(layout, inset.Min.X)
	topBarScale.Scale = layout.scale
	topBar.Position = UDim2.fromOffset(x, y)
	local row, rowScale = balanceRow, balanceRowScale
	if row and rowScale then
		rowScale.Scale = layout.scale
		local right = layout.x + (UITheme.Layout.ReferenceWidth - BALANCE_RIGHT) * layout.scale
		row.Position =
			UDim2.fromOffset(math.floor(right + 0.5), math.floor(layout.y + BALANCE_TOP * layout.scale + 0.5))
	end
	MenuScene.setLayout(layout)
	task.defer(fitTabs)
end

-- Cette méthode permet de construire la barre d'onglets du haut (UIKit.tabs : TextSoft au repos, os au survol et
-- ouvert, trait os qui glisse) lorsque le menu est initialisé.
local function buildTabs(root: Instance)
	topBar = UIKit.frame({
		Name = "TopBar",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(0, UIKitRules.TOP_BAR_HEIGHT),
		AutomaticSize = Enum.AutomaticSize.X,
		Parent = root,
	})
	topBarScale = UIKit.create("UIScale", { Parent = topBar })
	tabBar = UIKit.tabs(topBar, TABS, { height = TAB_HEIGHT }, {
		Position = UDim2.fromOffset(0, (UIKitRules.TOP_BAR_HEIGHT - TAB_HEIGHT) / 2),
	})
	tabBar.onSelect(goTo)
	-- Pastille de l'onglet Inventaire (caisses à ouvrir) : masquée tant que le stock de caisses n'existe pas (#730)
end

-- Cette méthode permet de poser un montant du solde (BodySemi 20, os, sans ombre : SPEC section 2) dans la ligne du
-- solde lorsque celle-ci est construite ; renvoie le texte.
local function amountLabel(row: Frame, name: string, order: number): TextLabel
	return UIKit.text({
		Name = name,
		Text = WalletRules.format(nil),
		FontFace = F.BodySemi,
		TextSize = TS.PhraseMax,
		TextColor3 = C.Bone,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, BALANCE_HEIGHT),
		LayoutOrder = order,
		Parent = row,
	})
end

-- Cette méthode permet de construire le solde en haut à droite (dollars puis gemmes, chacun suivi de son icône,
-- WalletRules.DOLLAR_ICON et GEM_ICON) lorsque le menu est initialisé ; il suit les attributs `Dollars` et `Gems`
-- (LocalWallet), « — » tant qu'ils ne sont pas chargés.
local function buildBalance(root: Instance)
	local row = UIKit.frame({
		Name = "Balance",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, BALANCE_HEIGHT),
		Parent = root,
	})
	balanceRow = row
	balanceRowScale = UIKit.create("UIScale", { Parent = row })
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, BALANCE_GAP),
		Parent = row,
	})
	local dollars = amountLabel(row, "Dollars", 1)
	balanceIcon = UIKit.currencyIcon(WalletRules.DOLLARS, row, BALANCE_ICON_SIZE, 0, { LayoutOrder = 2 })
	balanceScale = UIKit.create("UIScale", { Parent = balanceIcon })
	UIKit.frame({
		Name = "GemGap",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(math.max(0, GEM_MARGIN - BALANCE_GAP), 1),
		LayoutOrder = 3,
		Parent = row,
	})
	local gems = amountLabel(row, "Gems", 4)
	UIKit.currencyIcon(WalletRules.GEMS, row, BALANCE_ICON_SIZE, 0, { LayoutOrder = 5 })
	-- « + » des packs de gemmes (Shop seulement) : aplat du bouton secondaire, croix os
	UIKit.frame({
		Name = "PlusGap",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(math.max(0, PLUS_MARGIN), 1),
		LayoutOrder = 6,
		Visible = false,
		Parent = row,
	})
	local plus = UIKit.button({
		Name = "GemPacks",
		Text = "",
		Size = UDim2.fromOffset(PLUS_SIZE.X, PLUS_SIZE.Y),
		BackgroundColor3 = C.Bone,
		LayoutOrder = 7,
		Visible = false,
		Parent = row,
	})
	local cross = UIKit.frame({
		Name = "Cross",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(PLUS_CROSS, PLUS_CROSS),
		Parent = plus,
	})
	for _, horizontal in { true, false } do
		UIKit.frame({
			Name = if horizontal then "Horizontal" else "Vertical",
			BackgroundColor3 = C.Bone,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = if horizontal
				then UDim2.fromOffset(PLUS_CROSS - 2, PLUS_STROKE)
				else UDim2.fromOffset(PLUS_STROKE, PLUS_CROSS - 2),
			Parent = cross,
		})
	end
	UIKit.setFocusRing(plus)
	local binding = UIKit.bindStates(plus, function(state, instant)
		local look = UIKitRules.buttonVisual("secondary", state)
		if instant then
			plus.BackgroundTransparency = look.backgroundTransparency
		else
			UIKit.tween(plus, Motion.Hover, { BackgroundTransparency = look.backgroundTransparency })
		end
	end)
	plus.Activated:Connect(function()
		local action = plusAction
		if action and binding.isEnabled() then
			action()
		end
	end)
	plusButton = plus
	-- Cette méthode permet d'écrire un montant du solde lorsque le solde change ou qu'il compte (#616).
	paintBalance = function(balance: number?)
		balanceShown = balance
		dollars.Text = WalletRules.format(balance)
	end
	LocalWallet.observe(function(balance: number?)
		balanceLatest = balance
		if not balanceHeld then
			balanceCount += 1
			paintBalance(balance)
		end
	end)
	LocalWallet.observe(function(balance: number?)
		gems.Text = WalletRules.format(balance)
	end, WalletRules.GEMS)
end

-- Cette méthode permet de figer le solde affiché lorsque la récompense du jour est demandée (l'attribut arrive avant
-- la réponse du serveur, les jetons doivent l'apporter).
local function holdBalance()
	balanceHeld = true
end

-- Cette méthode permet de rendre le solde affiché lorsque les jetons arrivent (`animate` : compte jusqu'au nouveau
-- montant en BALANCE_COUNT_TIME) ou que la récupération échoue (valeur posée tout de suite).
local function releaseBalance(animate: boolean)
	balanceHeld = false
	balanceCount += 1
	local generation = balanceCount
	local from, to = balanceShown, balanceLatest
	if not (animate and from and to and to > from) then
		paintBalance(to)
		return
	end
	local started = os.clock()
	task.spawn(function()
		while generation == balanceCount do
			local t = math.min((os.clock() - started) / BALANCE_COUNT_TIME, 1)
			local eased = 1 - (1 - t) ^ 2
			paintBalance(math.floor(from + (to - from) * eased + 0.5))
			if t >= 1 then
				break
			end
			task.wait()
		end
	end)
end

-- Cette méthode permet de faire battre l'icône des dollars (Pop) lorsqu'un jeton de la récompense l'atteint.
local function pulseBalance()
	local scale = balanceScale
	if not scale or UIKit.reducedMotion() then
		return
	end
	scale.Scale = 1.25
	UIKit.tween(scale, Motion.Pop, { Scale = 1 })
end

-- Cette méthode permet de construire le bloc de la récompense du jour (#616) sous le solde lorsque le menu est initialisé.
local function buildReward(root: Frame)
	-- Dans un cadre à elle : masquée sur le Shop sans toucher à sa propre visibilité (état de la récompense)
	local holder =
		UIKit.frame({ Name = "RewardHolder", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = root })
	rewardHolder = holder
	DailyRewardBlock.build(holder, EDGE, REWARD_Y, {
		root = root,
		target = function()
			return balanceIcon
		end,
		holdBalance = holdBalance,
		releaseBalance = releaseBalance,
		pulseBalance = pulseBalance,
	})
end

-- Cette méthode permet de construire le message ponctuel des pages non refaites (os, centré sous la barre du haut)
-- lorsque le menu est initialisé ; Jouer montre les siens à la place de sa phrase (MainMenu.setPageNotice).
local function buildNotice(root: Frame)
	notice = UIKit.text({
		Name = "Notice",
		FontFace = F.BodySemi,
		TextSize = TS.Phrase,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, NOTICE_Y),
		Size = UDim2.fromOffset(900, 28),
		Visible = false,
		Parent = root,
	})
end

-- Cette méthode permet de construire le décor teinté et l'Inventaire (bloc centré à sa propre échelle, hors de l'échelle
-- des anciens écrans) lorsque le menu est initialisé ; la scène 3D suit la teinte du décor (fond de Jouer).
local function buildContent(container: ScreenGui)
	decorRoot =
		UIKit.frame({ Name = "Decor", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = container })
	decor = MenuDecor.build(decorRoot)
	decor.onTint(MenuScene.setBackdropTint)
	inventoryContent =
		UIKit.frame({ Name = "Content", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = container })
	inventoryBlock = InventoryScreen.build(inventoryContent, decor)
end

-- Cette méthode permet de passer les touches des emplacements à l'Inventaire lorsque le joueur y est.
local function onWeaponInput(input: InputObject, processed: boolean)
	-- Saisie du chat (#541) : les touches y écrivent, elles ne changent pas d'emplacement
	if processed or currentPage ~= "home" or UserInputService:GetFocusedTextBox() then
		return
	end
	InventoryScreen.onInput(input)
end

-- Cette méthode permet de créer un ScreenGui du menu lorsque celui-ci est initialisé.
local function makeGui(name: string, displayOrder: number): ScreenGui
	return UIKit.create("ScreenGui", {
		Name = name,
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = displayOrder,
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
end

-- Cette méthode permet de montrer ou masquer l'Inventaire (fondu avec montée à l'entrée, fondu de sortie) lorsque la
-- page change ; `instant` à l'ouverture et à la fermeture du menu. Une fois sorti, il revient à son arrivée (Sniper,
-- skin équipé regardé).
local function showInventory(shown: boolean, instant: boolean)
	local holder = inventoryBlock.Instance
	if shown then
		inventoryContent.Visible = true
		holder.Interactable = true
		if not instant then
			UIKit.reveal(holder, 0, ENTER_RISE)
		end
	elseif inventoryContent.Visible then
		holder.Interactable = false
		if instant then
			inventoryContent.Visible = false
			InventoryScreen.reset()
		else
			UIKit.fadeOut(holder, Motion.Exit, function()
				if currentPage ~= "home" then
					inventoryContent.Visible = false
					InventoryScreen.reset()
				end
			end)
		end
	end
end

-- Cette méthode permet d'initialiser le menu et d'enregistrer les rappels lorsque le client démarre ; onPlay ouvre le
-- lobby (#523) ; onSettings, onHome, onLearn et onShop sont optionnels (Réglages, Inventaire, Apprendre et Shop) ;
-- onLeave ferme l'écran ouvert avant qu'un onglet en ouvre un autre.
function MainMenu.init(
	onPlay: () -> (),
	onInfos: () -> (),
	onFeedback: () -> (),
	onSettings: (() -> ())?,
	onHome: (() -> ())?,
	onLearn: (() -> ())?,
	onShop: (() -> ())?,
	onLeave: (() -> ())?
)
	callbacks = {
		lobby = onPlay,
		infos = onInfos,
		learn = onLearn,
		shop = onShop,
		feedback = onFeedback,
		settings = onSettings,
		home = onHome,
		leave = onLeave,
	}

	gui = makeGui("MainMenu", 1)
	-- La barre du haut passe au-dessus des écrans secondaires (DisplayOrder 2 et 3), qui s'ouvrent dessous
	tabsGui = makeGui("MenuTabs", 4)
	buildContent(gui)
	local bars =
		UIKit.frame({ Name = "Bars", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = tabsGui })
	overlay = UIKit.scaledRoot(tabsGui)
	buildTabs(bars)
	if EconomyRules.EARNING_ENABLED then
		buildBalance(bars)
	end
	if EconomyRules.shopEnabled() then
		buildReward(overlay)
	end
	buildNotice(overlay)
	placeTopBar()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(placeTopBar)
	end
	GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(placeTopBar)
	-- Solde qui s'allonge (montant, « + » du Shop) ou onglets retraduits : la marge des onglets suit
	local function refit()
		task.defer(fitTabs)
	end
	if balanceRow then
		balanceRow:GetPropertyChangedSignal("AbsoluteSize"):Connect(refit)
	end
	Locale.onChanged(refit)
	-- Textes mesurés tard (police chargée) : la barre change de taille ; une marge déjà juste ne change plus rien
	topBar:GetPropertyChangedSignal("AbsoluteSize"):Connect(refit)
	LocalInventory.onChanged(function()
		if REFONTE_PAGES[currentPage] and not SHOWCASE_PAGES[currentPage] then
			decor.setTint(equippedTint())
		end
	end)
	MainMenu.setPage("home", true)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if gui.Enabled then
			onWeaponInput(input, processed)
		end
	end)
	UserInputService.InputChanged:Connect(function(input: InputObject, processed: boolean)
		if gui.Enabled then
			onWeaponInput(input, processed)
		end
	end)
end

-- Cette méthode permet de changer la page active lorsque l'orchestrateur ouvre une page ou revient à l'Inventaire :
-- onglet souligné, décor (image et voile vitrine sur l'Inventaire ; sur Jouer, l'image passe dans la scène 3D derrière
-- le personnage ; absent des pages non refaites, qui montrent la copie de la map), mode de la scène 3D, fondu du
-- contenu de l'Inventaire. `instant` : sans fondu (ouverture ou fermeture du menu).
function MainMenu.setPage(page: Page, instant: boolean?)
	if not gui then
		return
	end
	local now = instant == true
	currentPage = page
	tabBar.setActive(page)
	local refonte = REFONTE_PAGES[page] == true
	decorRoot.Visible = refonte
	decor.setImageVisible(page ~= "lobby")
	local veil: MenuDecor.VeilKind? = if SHOWCASE_PAGES[page]
		then "showcase"
		elseif READING_PAGES[page] then "reading"
		else nil
	decor.setVeil(veil, now or not refonte)
	InventoryScreen.setActive(page == "home")
	showInventory(page == "home", now)
	-- Hors pages vitrine (qui teintent selon le skin ou la caisse regardés) : rareté du sniper équipé (SPEC section 4,
	-- décision de l'étape 2)
	if refonte and not SHOWCASE_PAGES[page] then
		decor.setTint(equippedTint(), now)
	end
	MenuScene.setMode(if refonte then "backdrop" else "map")
	if rewardHolder then
		rewardHolder.Visible = page ~= "shop"
	end
	paintPlus()
	if page ~= "lobby" then
		MenuScene.setParty({})
	end
end

-- Cette méthode permet au Shop de montrer ou masquer le « + » du solde (packs de gemmes) et de lui donner son action
-- lorsqu'il s'ouvre ou que le joueur devient restreint ; le « + » n'apparaît que sur la page Shop.
function MainMenu.setPacksButton(visible: boolean, action: (() -> ())?)
	plusWanted = visible
	if action then
		plusAction = action
	end
	paintPlus()
end

-- Cette méthode permet de donner le décor teinté du menu à une page vitrine construite hors du menu (Shop) lorsqu'elle
-- s'initialise : elle le teinte elle-même et cale son voile sur son bloc.
function MainMenu.decor(): MenuDecor.Decor
	return decor
end

-- Cette méthode permet de confier les messages ponctuels d'une page refaite à cette page (Jouer : ils remplacent la
-- phrase sous le titre pendant 4 s, SPEC section 5) lorsque l'orchestrateur la construit.
function MainMenu.setPageNotice(page: Page, show: (text: string, args: { [string]: any }?) -> ())
	pageNotices[page] = show
end

-- Cette méthode permet d'afficher un message ponctuel lorsque l'orchestrateur doit expliquer un retour au menu
-- (apparition impossible, #219) ou un refus : sur Jouer, à la place de sa phrase ; ailleurs, sous la barre du haut
-- pendant NOTICE_TIME. `text` est le gabarit français (`{nom}` + `args`), traduit dans la langue du joueur (#518).
function MainMenu.showNotice(text: string, args: { [string]: any }?)
	local handler = pageNotices[currentPage]
	if handler then
		handler(text, args)
		return
	end
	if not notice then
		return
	end
	noticeGeneration += 1
	local generation = noticeGeneration
	Locale.apply(notice, text, args)
	notice.Visible = true
	task.delay(NOTICE_TIME, function()
		if generation == noticeGeneration then
			notice.Visible = false
		end
	end)
end

-- Cette méthode permet de lire la page active lorsque l'orchestrateur doit décider où mène une touche.
function MainMenu.getPage(): Page
	return currentPage
end

-- Cette méthode permet d'aller sur une page comme par son onglet lorsqu'un lien d'une page y mène (Infos → Réglages).
function MainMenu.select(page: Page)
	goTo(page)
end

-- Cette méthode permet d'afficher le menu et de lancer sa scène lorsque le joueur arrive au menu, ouvert d'un coup sur
-- `page` (défaut : Inventaire) ; déjà affiché, seule la page change (si elle est donnée).
function MainMenu.show(page: Page?)
	if not gui then
		return
	end
	if gui.Enabled then
		if page and page ~= currentPage then
			MainMenu.setPage(page)
		end
		return
	end
	MenuShot.reset()
	gui.Enabled = true
	tabsGui.Enabled = true
	MenuCursor.show()
	MainMenu.setPage(page or "home", true)
	task.spawn(MenuScene.start)
end

-- Cette méthode permet de masquer le menu et sa scène lorsque la partie démarre.
function MainMenu.hide()
	if not gui then
		return
	end
	-- Menu déjà masqué (réapparition après une mort, entrée en partie après les volets) : rien n'a pu y changer depuis, les
	-- entrées n'y vont que s'il est affiché. Remettre l'Inventaire à zéro reconstruisait sa grille à chaque réapparition,
	-- 44 ms dans la frame de l'apparition (#618)
	local wasOpen = gui.Enabled or tabsGui.Enabled
	gui.Enabled = false
	tabsGui.Enabled = false
	MenuCursor.hide()
	if wasOpen then
		InventoryScreen.reset()
	end
	-- Verrou d'une action exclusive levé ici : sans cela, les choix du menu en partie et de ses Réglages restaient sans
	-- effet (#157). Aucun choix ne le pose plus depuis #523 (JOUER ouvre le lobby)
	MenuShot.reset()
	MenuScene.stop()
end

return MainMenu
