-- Menu principal (docs/ui.md) : on choisit à la souris système, rien ne se tire. Barre du haut de la charte « Podium »
-- (PodiumBar : INVENTAIRE · SHOP · INFOS · APPRENDRE · JOUER · RÉGLAGES · FEEDBACK, monnaies à droite), au-dessus des
-- écrans secondaires, qui s'ouvrent dessous. Le menu s'ouvre sur le lobby (JOUER, #523, LobbyScreen, page `LANDING`),
-- d'où LANCER fait entrer dans la manche. L'onglet INVENTAIRE (InventoryScreen, dans la racine de ce menu) et le lobby
-- sont sur fond d'encre opaque, grand bloc incliné, la scène 3D de l'accueil masquée (MenuScene.setHidden) ; les autres
-- pages gardent le personnage du jeu en pose sur une copie de la map (#253, MenuScene) derrière leur bloc. Récompense du
-- jour (#616, DailyRewardBlock) sous le solde, avec le shop. Chaque onglet passe par son rappel, qui ferme l'écran
-- ouvert (GameStateController).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local UITheme = require(Shared:WaitForChild("UITheme"))
local WalletRules = require(Shared:WaitForChild("WalletRules"))
local EconomyRules = require(Shared:WaitForChild("EconomyRules"))
local LocalWallet = require(script.Parent.Parent.systems.inventory.LocalWallet)
local MenuScene = require(script.Parent.Parent.systems.game.MenuScene)
local InventoryScreen = require(script.Parent.InventoryScreen)
local MenuCursor = require(script.Parent.MenuCursor)
local MenuPage = require(script.Parent.MenuPage)
local MenuShot = require(script.Parent.MenuShot)
local PodiumBar = require(script.Parent.PodiumBar)
local DailyRewardBlock = require(script.Parent.DailyRewardBlock)
local UIKit = require(script.Parent.UIKit)

export type Page = "inventory" | "shop" | "infos" | "learn" | "settings" | "feedback" | "lobby"

local MainMenu = {}

-- Page d'arrivée du menu : le lobby (maquette E-Accueil, décision de l'utilisateur)
MainMenu.LANDING = "lobby" :: Page

local EDGE = MenuPage.Edge -- marge de la maquette (px à 720 de haut), pour la récompense du jour
local NOTICE_TIME = 5 -- s d'affichage du message sous la barre (apparition impossible, #219)
-- Récompense du jour (#616), sous le solde sur toutes les pages (le « + » des packs est dans la barre depuis le Shop
-- Podium). Encore en cotes de 720 px de haut (charte d'avant Podium), dans sa propre racine
local REWARD_Y = 68
local BALANCE_COUNT_TIME = 0.6 -- s pour compter jusqu'au nouveau solde à l'arrivée des jetons
-- Onglets, de gauche à droite ; JOUER (le lobby, page d'arrivée) est l'appel à l'action, APPRENDRE juste avant (#285 :
-- on apprend le geste, puis on joue), SHOP à côté d'INVENTAIRE (#347 : les caisses donnent les skins).
-- JOUER : bloc jaune cerné de blanc quand le lobby est la page ouverte
local TABS = {
	{ key = "inventory", text = "INVENTAIRE" },
	{ key = "shop", text = "SHOP" },
	{ key = "infos", text = "INFOS" },
	{ key = "learn", text = "APPRENDRE" },
	{ key = "lobby", text = "JOUER" },
	{ key = "settings", text = "RÉGLAGES" },
	{ key = "feedback", text = "FEEDBACK" },
}
-- Shop masqué (#744, EconomyRules.SHOP_ENABLED) : ni onglet SHOP, ni récompense du jour, ni gemmes (inaccessibles sans
-- le shop) ; le solde en dollars reste (#736, EconomyRules.EARNING_ENABLED)
if not EconomyRules.SHOP_ENABLED then
	for i = #TABS, 1, -1 do
		if TABS[i].key == "shop" then
			table.remove(TABS, i)
		end
	end
end
local gui: ScreenGui
local tabsGui: ScreenGui
local content: Frame -- page Inventaire (charte Podium)
local bar: PodiumBar.Bar
local callbacks: { [string]: (() -> ())? } = {}
local currentPage: Page = MainMenu.LANDING
local noticeGeneration = 0
-- Solde affiché (#616) : figé pendant le vol des jetons de la récompense, puis compté jusqu'à la valeur reçue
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

-- Cette méthode permet d'aller sur un onglet lorsque le joueur le touche : son rappel ferme d'abord l'écran ouvert.
local function goTo(page: string)
	if page == currentPage then
		return
	end
	fire(page)
end

-- Cette méthode permet de suivre les gemmes (#755) dans la barre lorsqu'elles sont affichées (shop ouvert) : attribut
-- `Gems` (LocalWallet), « — » tant qu'il n'est pas chargé.
local function bindGems()
	local gems = bar.gems
	if not gems then
		return
	end
	LocalWallet.observe(function(balance: number?)
		gems.Text = WalletRules.format(balance)
	end, WalletRules.GEMS)
end

-- Cette méthode permet de suivre le solde en dollars de la barre (« — » tant qu'il n'est pas chargé) lorsque le menu
-- est initialisé ; il suit l'attribut `Dollars` (LocalWallet), compté par la récompense du jour (#616).
local function bindBalance()
	balanceScale = UIKit.create("UIScale", { Parent = bar.dollarIcon })
	-- Cette méthode permet d'écrire un montant du solde lorsque le solde change ou qu'il compte (#616).
	paintBalance = function(balance: number?)
		balanceShown = balance
		bar.dollars.Text = WalletRules.format(balance)
	end
	LocalWallet.observe(function(balance: number?)
		balanceLatest = balance
		if not balanceHeld then
			balanceCount += 1
			paintBalance(balance)
		end
	end)
	bindGems()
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

-- Cette méthode permet de faire battre l'icône des dollars lorsqu'un jeton de la récompense l'atteint.
local function pulseBalance()
	local scale = balanceScale
	if not scale then
		return
	end
	scale.Scale = 1.25
	UIKit.tween(scale, UITheme.Motion.Pop, { Scale = 1 })
end

-- Cette méthode permet de construire le bloc de la récompense du jour (#616) sous le solde lorsque le menu est
-- initialisé (shop ouvert) ; il garde les cotes de 720 px de haut, dans sa propre racine.
local function buildReward(root: Frame)
	DailyRewardBlock.build(root, EDGE, REWARD_Y, {
		root = root,
		target = function()
			return bar.dollarIcon
		end,
		holdBalance = holdBalance,
		releaseBalance = releaseBalance,
		pulseBalance = pulseBalance,
	})
end

-- Cette méthode permet de construire la page Inventaire (fond d'encre opaque, grand bloc, écran Inventaire) dans sa
-- racine Podium lorsque le menu est initialisé.
local function buildInventory()
	content = UIKit.podiumRoot(gui)
	InventoryScreen.build(content)
end

-- Cette méthode permet de passer les touches et la molette à l'Inventaire lorsque le joueur est sur cet onglet.
local function onWeaponInput(input: InputObject, processed: boolean)
	-- Saisie du chat (#541) : la molette y fait défiler le fil, pas les emplacements
	if processed or currentPage ~= "inventory" or UserInputService:GetFocusedTextBox() then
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

-- Cette méthode permet d'initialiser le menu et d'enregistrer les rappels lorsque le client démarre ; onPlay ouvre le
-- lobby (#523) ; onSettings, onInventory, onLearn et onShop sont optionnels (Réglages, onglet INVENTAIRE, écrans
-- Apprendre et Shop). Chaque rappel ferme l'écran ouvert avant d'ouvrir le sien.
function MainMenu.init(
	onPlay: () -> (),
	onInfos: () -> (),
	onFeedback: () -> (),
	onSettings: (() -> ())?,
	onInventory: (() -> ())?,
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
		inventory = onInventory,
	}

	gui = makeGui("MainMenu", 1)
	-- La barre passe au-dessus des écrans secondaires (DisplayOrder 2 et 3), qui s'ouvrent dessous
	tabsGui = makeGui("MenuTabs", 4)
	buildInventory()
	bar = PodiumBar.build(UIKit.podiumRoot(tabsGui), TABS, goTo, EconomyRules.SHOP_ENABLED)
	if EconomyRules.EARNING_ENABLED then
		bindBalance()
	else
		bar.wallet.Visible = false
	end
	if EconomyRules.SHOP_ENABLED then
		buildReward(UIKit.scaledRoot(tabsGui))
	end
	MainMenu.setPage(MainMenu.LANDING)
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

-- Cette méthode permet de changer la page active (onglet marqué, Inventaire affiché, scène 3D masquée derrière les pages
-- opaques) lorsque l'orchestrateur ouvre un onglet ; l'Inventaire repart sur SNIPER quand on le quitte.
function MainMenu.setPage(page: Page)
	if not gui then
		return
	end
	currentPage = page
	content.Visible = page == "inventory"
	bar.setActive(page)
	if page ~= "shop" then
		bar.setGemPlus(false)
	end
	-- Pages Podium (toutes, le shop compris depuis sa charte Podium) : fond opaque, la scène n'est plus rendue ; la salle
	-- du shop ne sert qu'à l'ouverture d'une caisse (ShopScene, qui prend alors la caméra)
	MenuScene.setCentered(page ~= "inventory")
	MenuScene.setHidden(true)
	-- Quitter l'Inventaire : la remise à zéro reste en attente (aucune grille reconstruite), repeinte au retour
	InventoryScreen.setActive(false)
	if page ~= "inventory" then
		InventoryScreen.reset()
	end
	InventoryScreen.setActive(page == "inventory")
end

-- Cette méthode permet d'afficher un message sous la barre pendant NOTICE_TIME lorsque l'orchestrateur doit
-- expliquer un retour au menu imprévu (apparition impossible, #219) ; un nouveau message remplace le précédent. `text` est le
-- gabarit français (`{nom}` + `args`), traduit dans la langue du joueur (#518).
function MainMenu.showNotice(text: string, args: { [string]: any }?)
	if not bar then
		return
	end
	noticeGeneration += 1
	local generation = noticeGeneration
	PodiumBar.setNotice(bar, text, args)
	task.delay(NOTICE_TIME, function()
		if generation == noticeGeneration then
			PodiumBar.setNotice(bar, nil)
		end
	end)
end

-- Cette méthode permet d'ouvrir une page du menu comme si le joueur touchait son onglet (l'écran ouvert se ferme)
-- lorsque un écran mène ailleurs (VOIR L'INVENTAIRE du résultat d'une caisse).
function MainMenu.open(page: Page)
	goTo(page)
end

-- Cette méthode permet de montrer ou masquer le « + » des packs de gemmes de la barre (et son action) lorsque la page Shop
-- s'affiche, se ferme ou que les packs deviennent disponibles ou non.
function MainMenu.setGemPlus(visible: boolean, action: (() -> ())?)
	if bar then
		bar.setGemPlus(visible, action)
	end
end

-- Cette méthode permet de lire la page active lorsque l'orchestrateur doit décider où mène une touche.
function MainMenu.getPage(): Page
	return currentPage
end

-- Cette méthode permet d'afficher le menu sur sa page d'arrivée et de lancer sa scène lorsque le joueur arrive au menu
-- (l'orchestrateur ouvre ensuite le lobby).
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
	MainMenu.setPage(MainMenu.LANDING)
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
		InventoryScreen.setActive(false)
		InventoryScreen.reset()
	end
	-- Verrou d'une action exclusive levé ici : sans cela, les choix du menu en partie et de ses Réglages restaient sans
	-- effet (#157). Aucun choix ne le pose plus depuis #523 (JOUER ouvre le lobby)
	MenuShot.reset()
	MenuScene.stop()
end

return MainMenu
