-- Page des packs de gemmes (#395, gemmes depuis #736 ; refonte #772 étape 7, docs/ui.md « Shop et ouverture ») : ouverte
-- par le « + » du solde, sur la page Shop. Page du menu de la refonte (ReadingPage : bloc de 1280 x 720 sous la barre du
-- haut), cotes de docs/ui/refonte/sources/Shop.dc.html (mode `packs`) : dégradé `Veil` par-dessus le décor, bloc à
-- x = 184 de 912 px, titre « GEMMES », quatre cartes de 250 px (gemme, montant, prix en Robux en bouton ambre : les packs
-- sont l'exception « quatre achats de même rang » de la charte), note sur le paiement, RETOUR AU SHOP. Un clic sur un
-- prix demande le prompt d'achat au serveur (remote `BuyCreditPack`), qui l'ouvre ou le refuse (joueur restreint) ; les
-- gemmes arrivent ensuite par ProcessReceipt. Refus et gemmes reçues : message ponctuel à la place de la ligne sous le
-- titre (4 s). Prix lus sur le Developer Product (GetProductInfo), sinon dans GemPacks, jamais écrits ici.
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GemPacks = require(Shared:WaitForChild("GemPacks"))
local Locale = require(Shared:WaitForChild("Locale"))
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))
local PurchaseGuard = require(Shared:WaitForChild("PurchaseGuard"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local WalletRules = require(Shared:WaitForChild("WalletRules"))
local LocalWallet = require(script.Parent.Parent.systems.inventory.LocalWallet)
local ReadingPage = require(script.Parent.ReadingPage)
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts
local TS = UITheme.TextSize
local css = UITheme.css

local CreditPackWindow = {}

-- Cotes en px de maquette (bloc de 1280 x 720, sources/Shop.dc.html, mode `packs`)
-- stylua: ignore
local L = {
	X           = 184,
	Y           = 120,
	Width       = 912,
	TitleHeight = 74,  -- « GEMMES » Display 68, ligne de 74
	LineHeight  = 28,  -- ligne sous le titre (sous-titre retiré tant que les missions #731 n'existent pas : place gardée
	                   -- pour les messages ponctuels)
	CardsGap    = 28,
	CardHeight  = 250,
	CardGap     = 12,
	CardPadTop  = 24,
	CardPadSide = 16,
	GemIcon     = 64,
	AmountGap   = 10,
	AmountLine  = 60,  -- montant Display 48, ligne de 60
	PriceHeight = 56,
	NoteGap     = 20,
	NoteHeight  = 26,
	ButtonGap   = 24,
	-- Dégradé du voile (maquette) : Veil de 0 à 40 px jusqu'à 0,82 à 130 px, puis 0,82 jusqu'en bas
	ShadeStart  = 40,
	ShadeFull   = 130,
	ShadeOpacity = 0.82,
	CardOpacity = 0.85, -- fond des cartes : Veil à 0,85 d'opacité
}
local CARD_WIDTH = (L.Width - 3 * L.CardGap) / 4
local NOTICE_TIME = 4 -- s d'un message ponctuel (SPEC section 5)
local NOTE_TEXT = "Paiement en Robux. Les gemmes arrivent dès que Roblox confirme l'achat."
-- Motifs de refus du serveur (ReceiptService), en casse de phrase (messages ponctuels de la refonte)
local REFUSALS = {
	rate = "Patiente un instant",
	region = "Indisponible dans ta région",
	failed = "Achat impossible, réessaie plus tard",
	busy = "Achat déjà en cours",
	insufficient = "Solde insuffisant",
	unknown = "Pack inconnu",
	unavailable = "Packs pas encore en vente",
	full = "Solde au maximum",
	loading = "Sauvegarde indisponible, réessaie plus tard",
}
local FALLBACK = "Échec de l'achat"

local page: ReadingPage.Page
local shade: Frame
local shadeParts: { [Frame]: number } = {} -- cadres du dégradé et leur transparence au repos
local notice: TextLabel
local noticeGeneration = 0
local onBack: () -> () = function() end
-- s après lesquels les prix sont rendus si le serveur n'a jamais confirmé l'ouverture du prompt (secours) ; un prompt
-- connu comme ouvert garde les prix inactifs jusqu'à sa fin (PurchaseGuard), pour qu'aucun second prompt ne s'ouvre dessus
local PROMPT_TIMEOUT = 120
local PROMPT_FINAL_TIMEOUT = 1800 -- s : au-delà, même un prompt connu ouvert rend les prix (fin jamais signalée)
-- Achat en cours, de la demande au serveur à la fin du prompt de Roblox (PromptProductPurchaseFinished) : les prix
-- restent inactifs, page fermée et rouverte comprise. Numéroté : une fin ou un délai d'un achat passé est ignoré
local guard = PurchaseGuard.new()
-- Gemmes du pack attendues après un prompt pas annulé : seule une hausse du solde de ce montant est annoncée
local awaitingCredits: number? = nil
local priceButtons: { UIKit.Control } = {}
local lastBalance: number? = nil

-- Cette méthode permet d'activer ou non les prix lorsqu'un achat commence ou se termine.
local function setPricesEnabled(enabled: boolean)
	for _, button in priceButtons do
		button.setEnabled(enabled)
	end
end

-- Prix lus sur les Developer Products (`PriceInRobux`), par productId : un appel réussi par produit, jamais répété
local fetchedPrices: { [number]: number } = {}
local fetching: { [number]: boolean } = {}
local priceLabels: { [number]: TextButton } = {}

-- Cette méthode permet de repeindre le prix d'un pack lorsque son prix lu arrive.
local function paintPrice(pack: GemPacks.Pack)
	local button = priceLabels[pack.productId]
	if button then
		button.Text = GemPacks.priceLabel(pack, fetchedPrices[pack.productId])
	end
end

-- Cette méthode permet de lire le prix d'un pack sur son Developer Product lorsque la page est construite ; une seule
-- tentative par produit, en différé, sans jamais bloquer ni afficher d'erreur : échec ou attente = config.
local function fetchPrice(pack: GemPacks.Pack)
	local productId = pack.productId
	if fetchedPrices[productId] or fetching[productId] then
		return
	end
	fetching[productId] = true
	task.spawn(function()
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfo(productId, Enum.InfoType.Product)
		end)
		fetching[productId] = nil
		local robux = if ok and type(info) == "table" then info.PriceInRobux else nil
		if GemPacks.displayRobux(pack, robux) == robux then
			fetchedPrices[productId] = robux
			paintPrice(pack)
		end
	end)
end

-- Cette méthode permet de terminer l'achat en cours (prix rendus) lorsque le prompt se ferme, que le serveur refuse ou
-- que le délai de secours passe ; `ended` vient de PurchaseGuard (faux : un autre achat a commencé, ou prompt ouvert).
local function endPurchase(ended: boolean)
	if ended then
		setPricesEnabled(true)
	end
end

-- Cette méthode permet d'afficher un message ponctuel à la place de la ligne sous le titre (os, 4 s, SPEC section 5)
-- lorsque le serveur refuse ou que les gemmes d'un pack arrivent ; `text` est le français, traduit.
local function showNotice(text: string, args: { [string]: any }?)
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

-- Cette méthode permet de demander au serveur le prompt d'achat d'un pack lorsque le joueur clique sur son prix ; une
-- demande à la fois, réponse affichée seulement en cas de refus (le prompt de Roblox suffit sinon).
local function requestPack(pack: GemPacks.Pack)
	-- Commencé avant l'appel : le serveur ouvre le prompt avant de répondre, sa fin peut arriver avant la réponse
	local id = PurchaseGuard.start(guard, pack.productId)
	if not id then
		return
	end
	awaitingCredits = pack.gems
	setPricesEnabled(false)
	task.delay(PROMPT_TIMEOUT, function()
		endPurchase(PurchaseGuard.timedOut(guard, id))
	end)
	-- Dernier recours : un prompt ouvert dont Roblox n'a jamais signalé la fin ne bloque pas les prix toute la session
	task.delay(PROMPT_FINAL_TIMEOUT, function()
		endPurchase(PurchaseGuard.timedOut(guard, id, true))
	end)
	task.spawn(function()
		local remote = ReplicatedStorage:FindFirstChild(NetworkProtocol.Names.BUY_CREDIT_PACK)
		local ok, result = false, nil
		if remote and remote:IsA("RemoteFunction") then
			ok, result = pcall(function()
				return remote:InvokeServer(pack.id)
			end)
		end
		if ok and type(result) == "table" and result.ok then
			-- prompt ouvert : l'achat se termine avec PromptProductPurchaseFinished (pas avant, même après le délai)
			PurchaseGuard.promptOpened(guard, id)
			return
		end
		if id == guard.current then
			awaitingCredits = nil
		end
		endPurchase(PurchaseGuard.refused(guard, id))
		local reason = if ok and type(result) == "table" then result.reason else nil
		showNotice(REFUSALS[reason] or FALLBACK)
	end)
end

-- Cette méthode permet de terminer l'achat en cours lorsque le prompt de Roblox se ferme (acheté ou annulé) ; une
-- annulation n'attend plus de gemmes.
local function onPromptFinished(userId: number, productId: number, isPurchased: boolean)
	if userId ~= Players.LocalPlayer.UserId or not PurchaseGuard.finished(guard, productId) then
		return
	end
	if not isPurchased then
		awaitingCredits = nil
	end
	endPurchase(true)
end

-- Cette méthode permet de construire la carte d'un pack (Veil à 0,85 : gemme de 64 px, montant Display 48, prix en
-- bouton ambre de 56 px sur toute la largeur) lorsque la page est construite.
local function buildPack(parent: Frame, pack: GemPacks.Pack, order: number)
	local card = UIKit.frame({
		Name = pack.id,
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = 1 - L.CardOpacity,
		Position = UDim2.fromOffset((order - 1) * (CARD_WIDTH + L.CardGap), 0),
		Size = UDim2.fromOffset(CARD_WIDTH, L.CardHeight),
		Parent = parent,
	})
	-- Sans ombre (maquette) : l'ombre noire décalée dessinait un carré autour de la gemme sur le fond des cartes
	UIKit.currencyIcon(WalletRules.GEMS, card, L.GemIcon, 0, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, L.CardPadTop),
	})
	UIKit.text({
		Name = "Amount",
		Text = WalletRules.format(pack.gems),
		FontFace = F.Display,
		TextSize = css(48),
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, L.CardPadTop + L.GemIcon + L.AmountGap),
		Size = UDim2.new(1, 0, 0, L.AmountLine),
		Parent = card,
	})
	local price = UIKit.primaryButton(card, GemPacks.priceLabel(pack), {
		Name = "Price",
		TextSize = css(22),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -L.CardPadSide),
		Size = UDim2.new(1, -2 * L.CardPadSide, 0, L.PriceHeight),
	})
	price.onActivated(function()
		requestPack(pack)
	end)
	table.insert(priceButtons, price)
	priceLabels[pack.productId] = price.Instance
	paintPrice(pack)
	fetchPrice(pack)
end

-- Cette méthode permet d'annoncer les gemmes d'un pack (message ponctuel) lorsque le solde monte de ce montant, page
-- ouverte, après un prompt pas annulé ; une autre hausse (autre serveur) n'est pas annoncée et n'efface pas l'attente.
local function onBalance(balance: number?)
	local opened = page ~= nil and page.isShown()
	local expected = awaitingCredits
	if opened and expected and balance and lastBalance and balance - lastBalance == expected then
		awaitingCredits = nil
		showNotice("+{amount} gemmes", { amount = WalletRules.format(expected) })
	end
	lastBalance = balance
end

-- Cette méthode permet de construire le dégradé du voile de la page (Veil transparent jusqu'à 40 px, 0,82 dès 130 px du
-- bloc, puis jusqu'en bas de l'écran) lorsque la page est construite ; calé sur le bloc à chaque placement.
local function buildShade(gui: ScreenGui, holder: Instance)
	shade = UIKit.frame({
		Name = "Shade",
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = 1 - L.ShadeOpacity,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 0,
		Parent = gui,
	})
	local ramp = UIKit.frame({
		Name = "Ramp",
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = 0,
		Size = UDim2.fromScale(1, 0),
		Parent = shade,
	})
	UIKit.create("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(1, 1 - L.ShadeOpacity),
		}),
		Parent = ramp,
	})
	-- Le cadre plein écran est découpé : transparent au-dessus de la rampe, rampe, puis plein jusqu'en bas
	local fill = UIKit.frame({
		Name = "Fill",
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = 1 - L.ShadeOpacity,
		Size = UDim2.fromScale(1, 1),
		Parent = shade,
	})
	shade.BackgroundTransparency = 1
	shadeParts = { [ramp] = 0, [fill] = 1 - L.ShadeOpacity }
	-- Cette méthode permet de caler la rampe et la partie pleine sur le bloc lorsque la fenêtre change.
	local function place()
		local block = page.block
		local scale = block:GetAttribute("Scale")
		local s = if type(scale) == "number" then scale else 1
		local top = block.Position.Y.Offset - (holder :: ScrollingFrame).CanvasPosition.Y
		local rampTop = math.floor(top + L.ShadeStart * s + 0.5)
		local rampHeight = math.floor((L.ShadeFull - L.ShadeStart) * s + 0.5)
		ramp.Position = UDim2.fromOffset(0, rampTop)
		ramp.Size = UDim2.new(1, 0, 0, rampHeight)
		fill.Position = UDim2.fromOffset(0, rampTop + rampHeight)
		fill.Size = UDim2.new(1, 0, 1, -(rampTop + rampHeight))
	end
	page.block:GetPropertyChangedSignal("Position"):Connect(place)
	page.block:GetAttributeChangedSignal("Scale"):Connect(place)
	place()
end

-- Cette méthode permet de faire entrer (Motion.Enter) ou sortir (Motion.Exit) le dégradé de la page en fondu, comme
-- son contenu, lorsqu'elle s'ouvre ou se ferme ; `instant` pose l'état d'un coup.
local function fadeShade(shown: boolean, instant: boolean?)
	for frame, rest in shadeParts do
		local goal = if shown then rest else 1
		if instant then
			frame.BackgroundTransparency = goal
		else
			if shown then
				frame.BackgroundTransparency = 1
			end
			UIKit.tween(frame, if shown then UITheme.Motion.Enter else UITheme.Motion.Exit, {
				BackgroundTransparency = goal,
			})
		end
	end
end

-- Cette méthode permet de construire la page (cachée) lorsque le menu est initialisé ; `back` ramène au shop (RETOUR AU
-- SHOP, joueur devenu restreint).
function CreditPackWindow.init(back: () -> ())
	onBack = back
	-- Au-dessus du shop (2), sous les onglets du menu (4) : le solde de la barre reste visible et suit les achats
	page = ReadingPage.new("CreditPackWindow", 3)
	buildShade(page.gui, page.holder)
	local block = page.block
	local title = UIKit.text({
		Name = "Title",
		Text = "GEMMES",
		FontFace = F.Display,
		TextSize = TS.NameMin,
		TextColor3 = C.Bone,
		Position = UDim2.fromOffset(L.X, L.Y),
		Size = UDim2.fromOffset(L.Width, L.TitleHeight),
		Parent = block,
	})
	Locale.apply(title, "GEMMES")
	notice = UIKit.text({
		Name = "Notice",
		FontFace = F.BodySemi,
		TextSize = TS.Label,
		TextColor3 = C.Bone,
		Position = UDim2.fromOffset(L.X, L.Y + L.TitleHeight),
		Size = UDim2.fromOffset(L.Width, L.LineHeight),
		Visible = false,
		Parent = block,
	})
	local cardsY = L.Y + L.TitleHeight + L.LineHeight + L.CardsGap
	local row = UIKit.frame({
		Name = "Packs",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(L.X, cardsY),
		Size = UDim2.fromOffset(L.Width, L.CardHeight),
		Parent = block,
	})
	for i, pack in GemPacks.onSale() do
		buildPack(row, pack, i)
	end
	local noteY = cardsY + L.CardHeight + L.NoteGap
	local note = UIKit.text({
		Name = "Note",
		FontFace = F.Body,
		TextSize = TS.Phrase,
		TextColor3 = C.TextSoft,
		Position = UDim2.fromOffset(L.X, noteY),
		Size = UDim2.fromOffset(L.Width, L.NoteHeight),
		Parent = block,
	})
	Locale.apply(note, NOTE_TEXT)
	local backButton = UIKit.secondaryButton(block, "RETOUR AU SHOP", {
		Name = "Back",
		Position = UDim2.fromOffset(L.X, noteY + L.NoteHeight + L.ButtonGap),
	})
	Locale.apply(backButton.Instance, "RETOUR AU SHOP")
	backButton.onActivated(function()
		onBack()
	end)
	LocalWallet.observe(onBalance, WalletRules.GEMS)
	MarketplaceService.PromptProductPurchaseFinished:Connect(onPromptFinished)
	-- Restriction connue après l'ouverture (ou changée en Studio) : retour au shop
	LocalWallet.observeRestricted(function(restricted: boolean?)
		if restricted ~= false and page.isShown() then
			onBack()
		end
	end)
end

-- Cette méthode permet d'ouvrir la page lorsque le joueur clique le « + » du solde ; refusée si le joueur n'est pas
-- connu comme non restreint (le « + » est alors masqué).
function CreditPackWindow.show()
	if not page or page.isShown() or LocalWallet.restricted() ~= false then
		return
	end
	noticeGeneration += 1
	notice.Visible = false
	lastBalance = LocalWallet.balance(WalletRules.GEMS)
	-- Un achat lancé avant la fermeture garde les prix inactifs jusqu'à la fin de son prompt (ou PROMPT_TIMEOUT)
	setPricesEnabled(not guard.active)
	fadeShade(true)
	page.show()
end

-- Cette méthode permet de fermer la page lorsque le joueur clique RETOUR AU SHOP, change d'onglet ou lance la partie ;
-- `instant` sans fondu.
function CreditPackWindow.hide(instant: boolean?)
	awaitingCredits = nil
	if page and page.isShown() then
		fadeShade(false, instant)
		page.hide(instant)
	end
end

-- Cette méthode permet de savoir si la page est ouverte lorsque le shop peint le « + » ou relève son écran.
function CreditPackWindow.isOpen(): boolean
	return page ~= nil and page.isShown()
end

return CreditPackWindow
