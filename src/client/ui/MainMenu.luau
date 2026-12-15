-- Menu principal (docs/ui.md) : derrière, le personnage du jeu en pose sur une copie de la map (#253, MenuScene) ; on
-- choisit à la souris système, rien ne se tire. Titre en haut à gauche, onglets ARMES · SHOP · INFOS · APPRENDRE · JOUER ·
-- RÉGLAGES · FEEDBACK en haut au centre (au-dessus des écrans secondaires, qui s'ouvrent dessous ; l'onglet ouvert est
-- souligné d'ambre, #308), statistiques du joueur en bas à droite (#301, StatsCard). L'onglet ARMES est l'écran
-- d'équipement (#280, disposition de #308, EquipmentScreen) : tout
-- à gauche (titre, arme montrée, onglets des emplacements, grille de cartes), le personnage à droite tient l'arme
-- survolée ou celle de l'emplacement actif. Solde de crédits (#391) en haut à droite, sur toutes les pages du menu,
-- avec dessous la récompense du jour (#616, DailyRewardBlock).
-- JOUER ouvre le lobby (#523, LobbyScreen) : page du menu comme les autres, d'où LANCER fait entrer dans la manche.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Locale = require(Shared:WaitForChild("Locale"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local WalletRules = require(Shared:WaitForChild("WalletRules"))
local EconomyRules = require(Shared:WaitForChild("EconomyRules"))
local LocalWallet = require(script.Parent.Parent.systems.inventory.LocalWallet)
local MenuScene = require(script.Parent.Parent.systems.game.MenuScene)
local EquipmentScreen = require(script.Parent.EquipmentScreen)
local MenuCursor = require(script.Parent.MenuCursor)
local MenuPage = require(script.Parent.MenuPage)
local MenuShot = require(script.Parent.MenuShot)
local StatsCard = require(script.Parent.StatsCard)
local DailyRewardBlock = require(script.Parent.DailyRewardBlock)
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts

export type Page = "home" | "shop" | "infos" | "learn" | "settings" | "feedback" | "lobby"

local MainMenu = {}

local EDGE = MenuPage.Edge -- marge de la maquette (px à 720 de haut)
-- Sous les boutons Roblox du coin haut gauche (plus bas si la fenêtre est petite, MenuPage.followTopbar)
local TITLE_Y = MenuPage.GameTitleY
local TABS_Y = 18
local NOTICE_Y = 72 -- message sous les onglets (apparition impossible, #219)
local NOTICE_TIME = 5 -- s d'affichage de ce message
-- Solde de crédits (#391), à droite à hauteur des onglets : jeton puis montant
local BALANCE_ICON = 26
local BALANCE_SIZE = 24
-- Gains du jour (#394), sous le solde, sur la page SHOP seulement : « GAINS DU JOUR » en ambre, « N / 250 » en os
local DAILY_Y = TABS_Y + 50
local DAILY_SIZE = 18
-- Récompense du jour (#616), sous le solde sur toutes les pages ; au shop, sous « + CRÉDITS » (ShopScreen, 100 à 134)
local REWARD_Y = TABS_Y + 50
local REWARD_SHOP_Y = 148
local BALANCE_COUNT_TIME = 0.6 -- s pour compter jusqu'au nouveau solde à l'arrivée des jetons
-- Onglets, de gauche à droite ; ARMES est l'accueil (le personnage et son arme), JOUER l'appel à l'action, APPRENDRE
-- juste avant (#285 : on apprend le geste, puis on joue), SHOP à côté d'ARMES (#347 : les caisses donnent les skins).
-- JOUER ouvre le lobby (#523) : page soulignée comme les autres une fois ouverte
local TABS = {
	{ key = "home", text = "ARMES" },
	{ key = "shop", text = "SHOP" },
	{ key = "infos", text = "INFOS" },
	{ key = "learn", text = "APPRENDRE" },
	{ key = "lobby", text = "JOUER" },
	{ key = "settings", text = "RÉGLAGES" },
	{ key = "feedback", text = "FEEDBACK" },
}
-- Shop et monnaie masqués (#744, EconomyRules.SHOP_ENABLED) : ni onglet SHOP, ni solde, ni gains ou récompense du jour
if not EconomyRules.SHOP_ENABLED then
	for i = #TABS, 1, -1 do
		if TABS[i].key == "shop" then
			table.remove(TABS, i)
		end
	end
end
local gui: ScreenGui
local tabsGui: ScreenGui
local content: Frame
local tabs: { [string]: MenuShot.Choice } = {}
local underlines: { [string]: Frame } = {}
local choices: { MenuShot.Choice } = {}
local callbacks: { [string]: (() -> ())? } = {}
local currentPage: Page = "home"
local notice: TextLabel
local noticeShadow: TextLabel
local noticeGeneration = 0
local dailyRow: Frame
local paintDaily: () -> () = function() end
local rewardBlock: DailyRewardBlock.Block?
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

-- Cette méthode permet d'aller sur un onglet lorsque le joueur le touche : l'écran ouvert se ferme d'abord.
local function goTo(page: string)
	if page == currentPage then
		return
	end
	if currentPage ~= "home" then
		fire("home")
	end
	if page ~= "home" then
		fire(page)
	end
end

-- Cette méthode permet de construire le titre du jeu en haut à gauche, visible sur toutes les pages du menu, lorsque
-- celui-ci est initialisé.
local function buildTitle(root: Frame)
	UIKit.shadowedText(root, {
		Name = "Title",
		Text = "SURF FFA",
		FontFace = F.Display,
		TextSize = 34,
		TextColor3 = C.Bone,
		Position = UDim2.fromOffset(EDGE, TITLE_Y),
		Size = UDim2.fromOffset(240, 38),
		ZIndex = 2,
	}, 3)
	UIKit.accentLabel(root, {
		Name = "Subtitle",
		Text = "COMBAT DE SURF",
		Position = UDim2.fromOffset(EDGE + 1, TITLE_Y + 38),
		Size = UDim2.fromOffset(240, 18),
	})
end

-- Cette méthode permet de construire la barre d'onglets lorsque le menu est initialisé : onglets en texte séparés par
-- des filets, l'onglet ouvert en os vif souligné d'ambre (#308), JOUER plus grand ; il ouvre le lobby (#523), souligné
-- comme les autres pages une fois ouvert (sur un serveur d'entraînement, il lance la partie directement).
local function buildTabs(root: Frame)
	local bar = UIKit.frame({
		Name = "Tabs",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, TABS_Y),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 48),
		Parent = root,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 22),
		Parent = bar,
	})
	for i, tab in TABS do
		if i > 1 then
			UIKit.frame({
				Name = "Separator",
				LayoutOrder = 2 * i - 1,
				Size = UDim2.fromOffset(1, 16),
				BackgroundColor3 = C.TextSoft,
				BackgroundTransparency = 0.7,
				Parent = bar,
			})
		end
		local isPlay = tab.key == "lobby"
		local choice = MenuShot.textChoice({
			text = tab.text,
			font = if isPlay then F.Display else F.DisplayMedium,
			size = if isPlay then 28 else 18,
			color = if isPlay then C.Bone else C.TextSoft,
			selectedColor = C.Bone,
			layoutOrder = 2 * i,
			parent = bar,
			action = function()
				goTo(tab.key)
			end,
		})
		-- Soulignement ambré de l'onglet ouvert (« là où je suis »), montré par MainMenu.setPage
		underlines[tab.key] = UIKit.frame({
			Name = "Underline",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 0, 1, 6),
			Size = UDim2.new(1, 0, 0, 3),
			BackgroundColor3 = C.Accent,
			Visible = false,
			ZIndex = 3,
			Parent = choice.button,
		})
		tabs[tab.key] = choice
		table.insert(choices, choice)
	end
	-- Message ponctuel sous les onglets (MainMenu.showNotice), visible sur toutes les pages du menu
	notice, noticeShadow = UIKit.shadowedText(root, {
		Name = "Notice",
		FontFace = F.DisplayMedium,
		TextSize = 16,
		TextColor3 = C.HitRed,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, NOTICE_Y),
		Size = UDim2.fromOffset(640, 20),
		Visible = false,
	}, 2)
end

-- Cette méthode permet de construire le solde de crédits en haut à droite (jeton, montant en os à ombre, « — » tant
-- qu'il n'est pas chargé) lorsque le menu est initialisé ; il suit l'attribut `Credits` (LocalWallet).
local function buildBalance(root: Frame)
	local row = UIKit.frame({
		Name = "Balance",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -EDGE, 0, TABS_Y),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 48),
		Parent = root,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 8),
		Parent = row,
	})
	balanceIcon = UIKit.creditIcon(row, BALANCE_ICON, 2, { LayoutOrder = 1 })
	balanceScale = UIKit.create("UIScale", { Parent = balanceIcon })
	local amount = UIKit.frame({
		Name = "Amount",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, BALANCE_SIZE + 4),
		LayoutOrder = 2,
		Parent = row,
	})
	local text, shadow = UIKit.shadowedText(amount, {
		Name = "Value",
		FontFace = F.Display,
		TextSize = BALANCE_SIZE,
		TextColor3 = C.Bone,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		ZIndex = 2,
	}, 2)
	-- Cette méthode permet d'écrire un montant du solde lorsque le solde change ou qu'il compte (#616).
	paintBalance = function(balance: number?)
		balanceShown = balance
		local value = WalletRules.format(balance)
		text.Text = value
		shadow.Text = value
	end
	LocalWallet.observe(function(balance: number?)
		balanceLatest = balance
		if not balanceHeld then
			balanceCount += 1
			paintBalance(balance)
		end
	end)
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

-- Cette méthode permet de faire battre le jeton du solde lorsqu'un jeton de la récompense l'atteint.
local function pulseBalance()
	local scale = balanceScale
	if not scale then
		return
	end
	scale.Scale = 1.25
	UIKit.tween(scale, UITheme.Motion.Pop, { Scale = 1 })
end

-- Cette méthode permet de construire le bloc de la récompense du jour (#616) sous le solde lorsque le menu est initialisé.
local function buildReward(root: Frame)
	rewardBlock = DailyRewardBlock.build(root, EDGE, REWARD_Y, {
		root = root,
		target = function()
			return balanceIcon
		end,
		holdBalance = holdBalance,
		releaseBalance = releaseBalance,
		pulseBalance = pulseBalance,
	})
end

-- Cette méthode permet de construire la ligne des gains du jour sous le solde (#394, page SHOP seulement) lorsque le
-- menu est initialisé ; elle suit l'attribut `DailyCredits` (« — » tant qu'il n'est pas chargé, 0 après minuit UTC).
local function buildDaily(root: Frame)
	dailyRow = UIKit.frame({
		Name = "DailyCredits",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -EDGE, 0, DAILY_Y),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, DAILY_SIZE + 4),
		Visible = false,
		Parent = root,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 10),
		Parent = dailyRow,
	})
	-- Chaque texte et son ombre dans un cadre : posés directement dans la liste, ils seraient rangés côte à côte
	local labelBox = UIKit.frame({
		Name = "Label",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		LayoutOrder = 1,
		Parent = dailyRow,
	})
	UIKit.accentLabel(labelBox, {
		Name = "Text",
		Text = "GAINS DU JOUR",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
	})
	local valueBox = UIKit.frame({
		Name = "Value",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		LayoutOrder = 2,
		Parent = dailyRow,
	})
	local text, shadow = UIKit.shadowedText(valueBox, {
		Name = "Text",
		FontFace = F.Display,
		TextSize = DAILY_SIZE,
		TextColor3 = C.Bone,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		ZIndex = 2,
	}, 2)
	-- Cette méthode permet de réécrire « N / 250 » lorsque l'attribut change, que le jour UTC change (LocalWallet) ou
	-- que le shop s'ouvre.
	paintDaily = function()
		local value = EconomyRules.dailyLabel(LocalWallet.dailyEarned())
		text.Text = value
		shadow.Text = value
	end
	LocalWallet.observeDaily(paintDaily)
end

-- Cette méthode permet de poser le titre du jeu avec les onglets, au-dessus des écrans secondaires (#308 : il reste
-- affiché sur toutes les pages, hors du fond de coin de ces écrans), lorsque le menu est initialisé.
local function buildTitleColumn(root: Frame)
	local titleColumn =
		UIKit.frame({ Name = "TitleColumn", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = root })
	buildTitle(titleColumn)
	MenuPage.followTopbar(root, titleColumn)
end

-- Cette méthode permet de construire l'accueil (statistiques, écran d'équipement) lorsque le menu est initialisé.
local function buildContent(root: Frame)
	content = UIKit.frame({ Name = "Content", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = root })
	-- Colonne de gauche, décalée d'un bloc sous la barre de Roblox dans les petites fenêtres (#306)
	local column =
		UIKit.frame({ Name = "LeftColumn", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = content })
	local statsCard = StatsCard.build(content)
	EquipmentScreen.build(content, column, statsCard, StatsCard.Reserved)
	MenuPage.followTopbar(root, column)
end

-- Cette méthode permet de passer les touches et la molette à l'écran d'équipement lorsque le joueur est sur l'accueil.
local function onWeaponInput(input: InputObject, processed: boolean)
	-- Saisie du chat (#541) : la molette y fait défiler le fil, pas les emplacements
	if processed or currentPage ~= "home" or UserInputService:GetFocusedTextBox() then
		return
	end
	EquipmentScreen.onInput(input)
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

-- Cette méthode permet d'initialiser le menu et d'enregistrer les rappels lorsque le client démarre ; onPlay ouvre le
-- lobby (#523) ; onSettings, onHome, onLearn et onShop sont optionnels (navigation vers Settings, retour à l'accueil,
-- écrans Apprendre et Shop).
function MainMenu.init(
	onPlay: () -> (),
	onInfos: () -> (),
	onFeedback: () -> (),
	onSettings: (() -> ())?,
	onHome: (() -> ())?,
	onLearn: (() -> ())?,
	onShop: (() -> ())?
)
	callbacks = {
		lobby = onPlay,
		infos = onInfos,
		learn = onLearn,
		shop = onShop,
		feedback = onFeedback,
		settings = onSettings,
		home = onHome,
	}

	gui = makeGui("MainMenu", 1)
	-- Les onglets passent au-dessus des écrans secondaires (DisplayOrder 2 et 3), qui s'ouvrent dessous
	tabsGui = makeGui("MenuTabs", 4)
	buildContent(UIKit.scaledRoot(gui))
	local tabsRoot = UIKit.scaledRoot(tabsGui)
	buildTitleColumn(tabsRoot)
	buildTabs(tabsRoot)
	if EconomyRules.SHOP_ENABLED then
		buildBalance(tabsRoot)
		buildDaily(tabsRoot)
		buildReward(tabsRoot)
	end
	MainMenu.setPage("home")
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

-- Cette méthode permet de changer la page active (onglet en os, fiche et équipement sur l'accueil seulement) lorsque
-- l'orchestrateur ouvre un écran secondaire ou revient à l'accueil ; l'équipement repart sur SNIPER en partant.
function MainMenu.setPage(page: Page)
	if not gui then
		return
	end
	currentPage = page
	content.Visible = page == "home"
	for key, tab in tabs do
		tab.setSelected(key == page)
	end
	for key, underline in underlines do
		underline.Visible = key == page
	end
	if dailyRow then
		dailyRow.Visible = page == "shop"
		paintDaily()
	end
	if rewardBlock then
		rewardBlock.setTop(if page == "shop" then REWARD_SHOP_Y else REWARD_Y)
	end
	-- Hors de l'onglet ARMES, le personnage repasse au centre, derrière le bloc de l'écran ouvert
	MenuScene.setCentered(page ~= "home")
	if page ~= "home" then
		EquipmentScreen.reset()
	end
end

-- Cette méthode permet d'afficher un message sous les onglets pendant NOTICE_TIME lorsque l'orchestrateur doit
-- expliquer un retour au menu (apparition impossible, #219) ; un nouveau message remplace le précédent. `text` est le
-- gabarit français (`{nom}` + `args`), traduit dans la langue du joueur (#518).
function MainMenu.showNotice(text: string, args: { [string]: any }?)
	if not notice then
		return
	end
	noticeGeneration += 1
	local generation = noticeGeneration
	Locale.apply(notice, text, args)
	Locale.apply(noticeShadow, text, args)
	notice.Visible = true
	noticeShadow.Visible = true
	task.delay(NOTICE_TIME, function()
		if generation == noticeGeneration then
			notice.Visible = false
			noticeShadow.Visible = false
		end
	end)
end

-- Cette méthode permet de lire la page active lorsque l'orchestrateur doit décider où mène une touche.
function MainMenu.getPage(): Page
	return currentPage
end

-- Cette méthode permet d'afficher le menu et de lancer sa scène lorsque le joueur arrive au menu.
function MainMenu.show()
	if not gui then
		return
	end
	if not gui.Enabled then
		MenuShot.reset()
	end
	gui.Enabled = true
	tabsGui.Enabled = true
	MenuCursor.show()
	MainMenu.setPage("home")
	task.spawn(MenuScene.start)
end

-- Cette méthode permet de masquer le menu et sa scène lorsque la partie démarre.
function MainMenu.hide()
	if not gui then
		return
	end
	-- Menu déjà masqué (réapparition après une mort, entrée en partie après les volets) : rien n'a pu y changer depuis, les
	-- entrées n'y vont que s'il est affiché. Remettre l'équipement à zéro reconstruisait sa grille à chaque réapparition,
	-- 44 ms dans la frame de l'apparition (#618)
	local wasOpen = gui.Enabled or tabsGui.Enabled
	gui.Enabled = false
	tabsGui.Enabled = false
	MenuCursor.hide()
	if wasOpen then
		for _, choice in choices do
			choice.reset()
		end
		EquipmentScreen.reset()
	end
	-- Verrou d'une action exclusive levé ici : sans cela, les choix du menu en partie et de ses Réglages restaient sans
	-- effet (#157). Aucun choix ne le pose plus depuis #523 (JOUER ouvre le lobby)
	MenuShot.reset()
	MenuScene.stop()
end

return MainMenu
