-- Écran Shop en charte « Podium » (onglet SHOP du menu, maquette F-Shop, docs/ui.md « Shop (charte Podium) ») : page
-- d'encre opaque, colonne à gauche (« SHOP · Caisses de skins », caisses en vente groupées par monnaie, PACKS DE GEMMES
-- en bas), grand bloc incliné à la couleur de la monnaie de la caisse choisie (dollars orange, gemmes bleu) avec le mot
-- géant « CAISSE », la caisse rendue (ViewportFrame), sa fiche (monnaie, nom, ligne des doublons, ACHETER et l'ouverture
-- de test) et son contenu (un skin par carte, chance, coche des skins possédés, légende des chances par rareté).
-- ACHETER (#393, remote `BuyCrate`) : le serveur débite, tire et donne le skin (ou rembourse le doublon) en une écriture,
-- puis la roulette 2D (ShopRoulette, en plein écran par-dessus tout le menu) s'arrête sur le skin tiré et l'écran de
-- résultat (ShopResult, dans la page) suit.
-- Logique d'achat, de refus, de joueur restreint (#395), de réponse gardée (#400) et d'ouverture de test (remote
-- `OpenCrate`) inchangée. Caisse de palier du niveau de compte (#728, remote `OpenTierCrate`) : gratuite, de la gamme de
-- la caisse affichée, même roulette et même résultat qu'un achat ; pastille « n GAGNÉE » sur la ligne de la colonne.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AnalyticsRules = require(Shared:WaitForChild("AnalyticsRules"))
local GemPacks = require(Shared:WaitForChild("GemPacks"))
local InventoryRules = require(Shared:WaitForChild("InventoryRules"))
local Locale = require(Shared:WaitForChild("Locale"))
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))
local ShopCatalog = require(Shared:WaitForChild("ShopCatalog"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local WalletRules = require(Shared:WaitForChild("WalletRules"))
local WeaponConfig = require(Shared:WaitForChild("WeaponConfig"))
local CrateModel = require(script.Parent.Parent.systems.game.CrateModel)
local LocalInventory = require(script.Parent.Parent.systems.inventory.LocalInventory)
local LocalWallet = require(script.Parent.Parent.systems.inventory.LocalWallet)
local LocalLevel = require(script.Parent.Parent.systems.inventory.LocalLevel)
local LevelRules = require(Shared:WaitForChild("LevelRules"))
local CreditPackWindow = require(script.Parent.CreditPackWindow)
local InventoryScreen = require(script.Parent.InventoryScreen)
local MainMenu = require(script.Parent.MainMenu)
local PodiumPage = require(script.Parent.PodiumPage)
local PodiumRules = require(script.Parent.PodiumRules)
local PurchaseStatus = require(script.Parent.PurchaseStatus)
local ShopResult = require(script.Parent.ShopResult)
local ShopRoulette = require(script.Parent.ShopRoulette)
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
local CRATE_MARGIN = 1.06 -- marge autour de la caisse cadrée (coins de la boîte projetés), sans la couper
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
-- visibles ; une caisse de saison (#730, 41 ou 47 skins) défile verticalement, barre dans la marge de droite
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
local GRID_ROWS = 2 -- rangées visibles sans défiler
local SCROLL_GUTTER = 18 -- marge à droite des cartes, où passe la barre de défilement
local SCROLL_BAR = 6
-- Calage du défilement sur une rangée (#730) : attente sans mouvement, puis glissement court
local SNAP_DELAY = 0.12
local SNAP_TWEEN = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
-- Rendu des cartes (retour de relecture : armes plus petites et plus sombres que la maquette, 121 x 25 px contre
-- 135 x 40 sur TREMPE) : cadre agrandi, calé à droite, plus clair
local CARD_ART_ZOOM = 1.5
local CARD_ART_SHIFT = 0
local CARD_AMBIENT = Color3.fromRGB(215, 215, 215)
local CARD_LIGHT = Color3.fromRGB(255, 255, 255)
-- Bulle d'aperçu au survol d'une carte (arme en grand dans son skin, 330 x 165 au-dessus de la carte)
local PREVIEW_WIDTH = 330
local PREVIEW_HEIGHT = 180
local PREVIEW_PAD = 12
local PREVIEW_NAME = 27
local PREVIEW_TEXT_CSS = 20
local PREVIEW_GAP = 6
local PREVIEW_EDGE = 9
local PREVIEW_FILL = 0.08 -- encre à 92 %
local PREVIEW_TOUCH_TIME = 2.5 -- au doigt, la bulle se masque seule
local CARD_MISSING = 0.45 -- skin pas encore possédé : rendu à 55 %
local CHECK_SIZE = 18
local CHECK_RIGHT = 18
local CHECK_TOP = 6

local DEBUG_ATTRIBUTE = "DebugCrateOpening" -- Studio seulement, voir debugOpening
local BUY_TEXT = "ACHETER"
local BUYING_TEXT = "ACHAT…"
local TEST_TEXT = "OUVERTURE DE TEST"
-- Caisse de palier du niveau de compte (#728) : bouton d'ouverture et pastille de la ligne de la colonne
local TIER_TEXT = "OUVRIR GRATUITEMENT · {n}"
local TIER_CHIP_TEXT = "{n} GAGNÉE"
local TIER_CHIP_PLURAL = "{n} GAGNÉES"
local TAG_TEXT = { dollars = "CAISSE EN DOLLARS", gems = "CAISSE EN GEMMES" }
local SLAB_COLOR = { dollars = P.Slab.Shop, gems = P.Slab.ShopGems }
-- Motifs de refus du serveur (CrateService), affichés sous ACHETER
local REFUSALS = PurchaseStatus.labels({
	forbidden = "RÉSERVÉ",
	unknown = "CAISSE INCONNUE",
	empty = "CAISSE VIDE",
	owned = Rules.ALL_OWNED,
	none = "AUCUNE CAISSE GAGNÉE À OUVRIR", -- caisse de palier (#728) déjà ouverte, ici ou sur un autre serveur
})

type Row = {
	frame: Frame,
	name: TextLabel,
	amount: TextLabel,
	thumb: Frame,
	art: GuiObject?,
	tier: Frame,
	tierLabel: TextLabel,
}
type Card = { skin: string, art: ViewportFrame?, check: Frame }
type Content = { frame: ScrollingFrame, cards: { Card }, cuts: { Frame }, skins: { string } }

local page: PodiumPage.Page
local current = 1
local shown = false -- onglet SHOP ouvert (page, roulette ou résultat)
local picked = false -- le joueur a choisi une caisse depuis l'ouverture de la page (analytics, #527)
local rows: { [number]: Row } = {}
local crateArts: { [number]: GuiObject } = {}
local contents: { [number]: Content } = {}
local artHolder: Frame
local contentHolder: Frame
local preview: Frame? -- bulle d'aperçu d'un skin, posée sur la page (une seule, réutilisée)
local previewToken = 0 -- invalide le masquage différé d'un doigt lorsqu'une autre bulle s'affiche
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
-- Ouverture d'une caisse de palier gagnée (#728) : bouton à gauche d'ACHETER, visible s'il en reste de la gamme affichée
local tierBox: Frame
local tierHit: TextButton
local tierLabel: TextLabel
local infoFrame: Frame -- fiche de la caisse, masquée pendant la roulette
local requesting: string? = nil -- remote de la demande en vol (achat ou ouverture de test)
-- Remote de la dernière demande (ROUVRIR refait la même : achat, ou ouverture de test gratuite)
local lastRemote: string = NetworkProtocol.Names.BUY_CRATE
local opening = false -- roulette en cours (fiche, caisse et contenu masqués, choix de la caisse figé)
-- Numéro de la vue affichée, augmenté à chaque changement (caisse, shop fermé) : une réponse arrivée après un
-- changement n'est plus jouée
local view = 0
-- Dernière réponse d'achat réussie arrivée sans que sa vue soit affichée (menu quitté pendant l'achat) : montrée une
-- fois au retour sur le shop, puis effacée (#400)
local pendingPurchase: { crateId: string, result: any, tier: boolean }? = nil

-- Cette méthode permet de lire la monnaie (« dollars » ou « gems ») de la caisse `index` lorsque la page la groupe ou
-- la peint.
local function currencyOf(index: number): string
	local crate = ShopCatalog.CRATES[index]
	return if crate then ShopCatalog.currencyOf(crate) else WalletRules.GEMS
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
	local model = CrateModel.of(index)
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
	-- Les huit coins de la boîte, projetés sur les axes de la caméra, donnent la place réelle de la caisse : la sphère
	-- englobante resserrée coupait le bas (coin avant) d'une caisse vue de trois quarts, de haut
	local look = -direction
	local right = look:Cross(Vector3.yAxis).Unit
	local up = right:Cross(look).Unit
	local halfWidth, halfHeight, halfDepth = 0, 0, 0
	for x = -1, 1, 2 do
		for y = -1, 1, 2 do
			for z = -1, 1, 2 do
				local corner = cf:VectorToWorldSpace(Vector3.new(x, y, z) * size / 2)
				halfWidth = math.max(halfWidth, math.abs(corner:Dot(right)))
				halfHeight = math.max(halfHeight, math.abs(corner:Dot(up)))
				halfDepth = math.max(halfDepth, math.abs(corner:Dot(look)))
			end
		end
	end
	local tanHalf = math.tan(math.rad(fov / 2))
	-- Distance au centre : les coins les plus proches de la caméra paraissent plus grands, d'où la demi-profondeur ajoutée
	-- avant de dimensionner (un coin à (d - p) du capteur occupe halfHeight / (d - p))
	local distance = math.max(halfHeight / tanHalf, halfWidth / (tanHalf * aspect)) * CRATE_MARGIN + halfDepth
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

-- Cette méthode permet de compter les caisses de palier gagnées (#728) que le joueur peut ouvrir avec une caisse en
-- vente lorsque le shop peint son bouton ou la colonne : celles de la gamme de la caisse (basique ou premium).
local function tierCount(crate: any): number
	if not crate or not LevelRules.isKind(crate.range) then
		return 0
	end
	return LocalLevel.crates(crate.range)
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
	UIKit.setPodiumCurrencyColor(buyIcon, ink, not state.enabled)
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
	-- Caisse de palier gagnée (#728) de la gamme de cette caisse : bouton visible tant qu'il en reste
	local tiers = tierCount(crate)
	tierBox.Visible = tiers > 0
	tierHit.Active = requesting == nil
	Locale.apply(tierLabel, TIER_TEXT, { n = tiers })
	-- ROUVRIR du résultat : même état qu'ACHETER, libre hors demande après une ouverture de test, et tant qu'il reste
	-- une caisse gagnée après l'ouverture d'une caisse de palier
	local reopen = state.enabled
	if lastRemote == NetworkProtocol.Names.OPEN_CRATE then
		reopen = requesting == nil
	elseif lastRemote == NetworkProtocol.Names.OPEN_TIER_CRATE then
		reopen = requesting == nil and tiers > 0
	end
	ShopResult.setReopen(reopen, requesting ~= nil)
	paintPacks()
end

-- Cette méthode permet de peindre la pastille « n GAGNÉE(S) » de chaque ligne de la colonne (#728) lorsque les caisses
-- de palier à ouvrir changent ou que la page se construit.
local function paintTierChips()
	-- Les caisses gagnées d'une gamme s'ouvrent avec n'importe quelle caisse de cette gamme : la pastille ne va que sur
	-- la première ligne de chaque gamme, pour ne pas les compter deux fois
	local shownKinds: { [string]: boolean } = {}
	for index, crate in ShopCatalog.CRATES do
		local row = rows[index]
		if row then
			local count = tierCount(crate)
			local visible = count > 0 and not shownKinds[crate.range]
			row.tier.Visible = visible
			if visible then
				shownKinds[crate.range] = true
				Locale.apply(row.tierLabel, if count > 1 then TIER_CHIP_PLURAL else TIER_CHIP_TEXT, { n = count })
			end
		end
	end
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

-- Cette méthode permet de caler le défilement d'une grille sur une rangée entière (#730 : jamais de rangée coupée au
-- repos) lorsque la molette, le glisser tactile ou la barre s'arrêtent : SNAP_DELAY sans mouvement ni doigt posé, puis
-- glissement vers la rangée suivante dans le sens du mouvement (`Rules.snapRow`).
local function snapToRows(frame: ScrollingFrame, lines: number)
	-- CanvasPosition est en px de l'écran : pas et borne relus sur les tailles absolues (UIScale de la page)
	local canvasHeight = lines * CARD_HEIGHT + (lines - 1) * CARD_GAP
	local rest = 0 -- dernière position calée
	local token = 0
	local holding = false -- doigt ou bouton posé sur la grille (glisser, barre)
	local tween: Tween? = nil
	local function stopTween()
		if tween then
			tween:Cancel()
			tween = nil
		end
	end
	local function schedule()
		token += 1
		local mine = token
		task.delay(SNAP_DELAY, function()
			if mine ~= token or holding or tween then
				return
			end
			local y = frame.CanvasPosition.Y
			local scale = frame.AbsoluteCanvasSize.Y / canvasHeight
			local maxY = math.max(frame.AbsoluteCanvasSize.Y - frame.AbsoluteWindowSize.Y, 0)
			local target = Rules.snapRow(y, rest, (CARD_HEIGHT + CARD_GAP) * scale, maxY)
			rest = target
			if math.abs(target - y) < 0.5 then
				return
			end
			local playing = UIKit.tween(frame, SNAP_TWEEN, { CanvasPosition = Vector2.new(0, target) })
			tween = playing
			playing.Completed:Connect(function()
				if tween == playing then
					tween = nil
				end
			end)
		end)
	end
	frame:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
		if not tween then
			schedule()
		end
	end)
	frame.InputBegan:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.Touch or kind == Enum.UserInputType.MouseButton1 then
			holding = true
			stopTween()
		end
	end)
	frame.InputEnded:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.Touch or kind == Enum.UserInputType.MouseButton1 then
			holding = false
			schedule()
		end
	end)
	frame.InputChanged:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseWheel then
			stopTween()
		end
	end)
end

-- Cette méthode permet de masquer la bulle d'aperçu d'un skin lorsque le pointeur quitte la carte, que la grille défile
-- ou que la caisse change.
local function hidePreview()
	previewToken += 1
	if preview then
		preview.Visible = false
	end
end

-- Cette méthode permet d'afficher au-dessus d'une carte la bulle d'aperçu (arme en grand dans son skin, nom, barre de
-- rareté) lorsque le pointeur survole cette carte ou que le doigt la touche (masquée seule après PREVIEW_TOUCH_TIME) ;
-- la bulle, posée sur la page, n'est pas coupée par la grille qui défile.
local function showPreview(card: Frame, row: ShopCatalog.Row, artSkin: string?, rarityColor: Color3)
	previewToken += 1
	local mine = previewToken
	if not preview then
		preview = UIKit.frame({
			Name = "SkinPreview",
			BackgroundColor3 = PC.Ink,
			BackgroundTransparency = PREVIEW_FILL,
			Size = UDim2.fromOffset(PREVIEW_WIDTH, PREVIEW_HEIGHT),
			Visible = false,
			ZIndex = 30,
			Parent = page.root,
		})
	end
	local bubble = preview :: Frame
	bubble:ClearAllChildren()
	UIKit.frame({
		Name = "RarityBar",
		BackgroundColor3 = rarityColor,
		Size = UDim2.new(0, CARD_BAR, 1, 0),
		ZIndex = 31,
		Parent = bubble,
	})
	local art = UIKit.frame({
		Name = "Art",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(PREVIEW_PAD + CARD_BAR, PREVIEW_PAD),
		Size = UDim2.fromOffset(
			PREVIEW_WIDTH - 2 * PREVIEW_PAD - CARD_BAR,
			PREVIEW_HEIGHT - 2 * PREVIEW_PAD - PREVIEW_NAME
		),
		ZIndex = 31,
		Parent = bubble,
	})
	local viewport =
		UIKit.weaponSilhouette(art, row.viewmodel, art.Size.X.Offset / art.Size.Y.Offset, true, artSkin, true, true)
	viewport.ZIndex = 31
	viewport.Ambient = CARD_AMBIENT
	viewport.LightColor = CARD_LIGHT
	UIKit.podiumText({
		Name = "Name",
		Text = string.upper(row.name),
		css = PREVIEW_TEXT_CSS,
		FontFace = PF.BodyBold,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, PREVIEW_PAD + CARD_BAR, 1, -PREVIEW_PAD),
		Size = UDim2.new(1, -(2 * PREVIEW_PAD + CARD_BAR), 0, PREVIEW_NAME),
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 32,
		Parent = bubble,
	})
	-- Position dans les unités de la page (UIScale) : centrée sur la carte, au-dessus, retenue dans la page
	local root = page.root
	local scale = card.AbsoluteSize.X / math.max(card.Size.X.Offset, 1)
	scale = if scale > 0 then scale else 1
	local center = (card.AbsolutePosition + card.AbsoluteSize / 2 - root.AbsolutePosition) / scale
	local rootWidth = root.AbsoluteSize.X / scale
	local x = math.clamp(
		center.X - PREVIEW_WIDTH / 2,
		PREVIEW_EDGE,
		math.max(rootWidth - PREVIEW_WIDTH - PREVIEW_EDGE, PREVIEW_EDGE)
	)
	local y = math.max(center.Y - card.AbsoluteSize.Y / scale / 2 - PREVIEW_HEIGHT - PREVIEW_GAP, PREVIEW_EDGE)
	bubble.Position = UDim2.fromOffset(x, y)
	bubble.Visible = true
	if UserInputService.TouchEnabled and not UserInputService.MouseEnabled then
		task.delay(PREVIEW_TOUCH_TIME, function()
			if mine == previewToken then
				hidePreview()
			end
		end)
	end
end

-- Cette méthode permet de construire la grille des cartes d'une caisse (barre de rareté, rendu de l'arme habillée,
-- nom, coche ; chances par rareté dans la légende, pas par skin, #730) lorsque cette caisse s'affiche la première fois ;
-- gardée ensuite. Au-delà de deux rangées, la grille défile.
local function buildContent(index: number): Content
	local crate = ShopCatalog.CRATES[index]
	local list = if crate then ShopCatalog.contents(crate, InventoryRules.ITEMS) else {}
	local lines = math.max(math.ceil(#list / GRID_COLUMNS), 1)
	local frame = UIKit.create("ScrollingFrame", {
		Name = "Cards" .. index,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, GRID_TOP),
		Size = UDim2.fromOffset(CONTENT_WIDTH + SCROLL_GUTTER, GRID_ROWS * CARD_HEIGHT + (GRID_ROWS - 1) * CARD_GAP),
		CanvasSize = UDim2.fromOffset(0, lines * CARD_HEIGHT + (lines - 1) * CARD_GAP),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = SCROLL_BAR,
		ScrollBarImageColor3 = PC.Text,
		ScrollBarImageTransparency = 0.25,
		VerticalScrollBarInset = Enum.ScrollBarInset.None,
		ElasticBehavior = Enum.ElasticBehavior.Never,
		Visible = false,
		ZIndex = 3,
		Parent = contentHolder,
	})
	local content: Content = { frame = frame, cards = {}, cuts = {}, skins = {} }
	snapToRows(frame, lines)
	frame:GetPropertyChangedSignal("CanvasPosition"):Connect(hidePreview)
	if not crate then
		return content
	end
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
		-- Un couteau reste dans sa carte (zoom 1) : sa pointe qui dépassait faisait bizarre, contrairement au canon d'une arme
		local weaponCfg = WeaponConfig.Weapons[row.viewmodel]
		local zoom = if weaponCfg and weaponCfg.IsMelee then 1 else CARD_ART_ZOOM
		local artWidth = (width - CARD_ART_LEFT - CARD_TEXT_INSET) * zoom
		local artHeight = CARD_ART_HEIGHT * zoom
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
		UIKit.podiumText({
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
		-- Aperçu en grand au survol (souris) ou au toucher (doigt)
		card.MouseEnter:Connect(function()
			showPreview(card, row, artSkin, rarity.text)
		end)
		card.MouseLeave:Connect(hidePreview)
		card.InputBegan:Connect(function(input: InputObject)
			if input.UserInputType == Enum.UserInputType.Touch then
				showPreview(card, row, artSkin, rarity.text)
			end
		end)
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
	-- Chances par rareté calculées sur la caisse (somme exacte 100 %, #730), pas additionnées depuis les chances arrondies
	-- de chaque skin (72,01 % avec 17 communs)
	local rarities, chances = {}, {}
	for i, entry in ShopCatalog.rarityChances(ShopCatalog.contents(crate, InventoryRules.ITEMS)) do
		rarities[i] = entry.rarity.id
		chances[i] = entry.hundredths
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
	hidePreview()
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
	local odds = ShopCatalog.odds(crate)
	for _, rarity in ShopCatalog.RARITIES do
		if (odds[rarity.id] or 0) > 0 then
			table.insert(amounts, ShopCatalog.refund(rarity.id))
		end
	end
	local low, high = Rules.refundRange(amounts)
	Locale.apply(subLabel, "1 skin au hasard · un doublon rend {low} à {high} $", {
		low = WalletRules.format(low),
		high = WalletRules.format(high),
	})
	UIKit.setPodiumCurrency(buyIcon, currency)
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

-- Cette méthode permet de passer la page en mode roulette (commandes figées ; fiche, caisse et contenu masqués sous la
-- couche plein écran, leurs rendus ne coûtent rien) ou de la rendre lorsque la roulette commence ou se termine.
local function setRolling(value: boolean)
	opening = value
	hidePreview()
	infoFrame.Visible = not value
	artHolder.Visible = not value
	contentHolder.Visible = not value
	paintBuy()
end

-- Cette méthode permet de préparer la bande de la roulette pour la caisse affichée (cartes et rendus faits pendant la
-- demande au serveur) lorsque le joueur demande une ouverture.
local function prepareRoulette()
	ShopRoulette.prepare(current, SLAB_COLOR[currencyOf(current)] or P.Slab.ShopGems)
end

-- Cette méthode permet de jouer la roulette plein écran sur le skin tiré par le serveur, page Shop dessous (le résultat
-- éventuellement affiché laisse place à la page) lorsque la réponse arrive ; `onDone` à l'arrêt ou au clic qui passe.
-- Faux si elle ne peut pas se jouer (le résultat suit alors tout de suite).
local function playRoulette(skinId: string, onDone: () -> ()): boolean
	if opening or not shown then
		return false
	end
	ShopResult.hide()
	page.show()
	setRolling(true)
	local started = ShopRoulette.play(current, skinId, function()
		setRolling(false)
		onDone()
	end)
	if not started then
		setRolling(false)
	end
	return started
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

-- Cette méthode permet de jouer une réponse réussie (achat, ouverture de test `test` ou caisse de palier `tier`, #728) :
-- roulette, puis l'écran de résultat, lorsque la page de la caisse payée est affichée.
local function presentResult(result: any, test: boolean, tier: boolean?)
	-- `replayed` : rejeu au verdict inconnu (#400), ni NOUVEAU ni DOUBLON ; sinon `added` (absent : obtenu)
	local data: ShopResult.Data = {
		crateIndex = current,
		skinId = result.skinId,
		rarityId = result.rarity,
		added = if result.replayed == true then nil else result.added ~= false,
		refund = if type(result.refund) == "number" then result.refund else 0,
		test = test,
		tier = tier == true,
	}
	local started = playRoulette(result.skinId, function()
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
			prepareRoulette()
			presentResult(kept.result, false, kept.tier)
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
	-- La bande se fait pendant la demande : la roulette part dès la réponse
	prepareRoulette()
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
			ShopRoulette.cancel()
			-- Shop fermé ou caisse changée pendant la demande : un achat réussi ou une caisse de palier ouverte (#728) est
			-- gardé (donné, jamais montré sinon) et s'affiche au retour sur le shop (#400) ; un refus ou une ouverture de
			-- test ne sont pas rejoués
			local kept = remoteName == NetworkProtocol.Names.BUY_CRATE
				or remoteName == NetworkProtocol.Names.OPEN_TIER_CRATE
			if revealed and kept then
				pendingPurchase = {
					crateId = crate.id,
					result = result,
					tier = remoteName == NetworkProtocol.Names.OPEN_TIER_CRATE,
				}
				flushPending()
			end
			return
		end
		if not (ok and type(result) == "table") then
			ShopRoulette.cancel()
			notify(PurchaseStatus.text(REFUSALS, nil))
			return
		end
		if not result.ok then
			ShopRoulette.cancel()
			notify(PurchaseStatus.text(REFUSALS, result.reason))
			return
		end
		presentResult(
			result,
			remoteName == NetworkProtocol.Names.OPEN_CRATE,
			remoteName == NetworkProtocol.Names.OPEN_TIER_CRATE
		)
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
	-- Caisses de palier gagnées de cette gamme (#728) : pastille jaune avant le prix, peinte par paintTierChips
	local tier = UIKit.slant({
		Name = "Tier",
		Color = PC.Signal,
		Size = UDim2.fromOffset(2 * TAG_PAD, CHIP_TAG_HEIGHT),
		LayoutOrder = 0,
		Visible = false,
		ZIndex = 3,
		Parent = price,
	})
	local tierChipLabel = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = CHIP_TAG_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = PC.Ink,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, CHIP_TAG_HEIGHT),
		ZIndex = 4,
		Parent = tier,
	})
	UIKit.fitWidth(tier, tierChipLabel, 2 * TAG_PAD)
	UIKit.podiumCurrency(price, currencyOf(index), { LayoutOrder = 1, ZIndex = 2 })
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
	rows[index] = {
		frame = frame,
		name = name,
		amount = amount,
		thumb = thumb,
		tier = tier,
		tierLabel = tierChipLabel,
	}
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
	buyIcon = UIKit.podiumCurrency(content, WalletRules.GEMS, { LayoutOrder = 2, ZIndex = 5 }, PC.Ink)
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
		LayoutOrder = 0,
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

-- Cette méthode permet de construire l'ouverture d'une caisse de palier gagnée (#728 : bouton d'encre cerné de jaune,
-- texte jaune « OUVRIR GRATUITEMENT · n », à gauche d'ACHETER) lorsque la fiche se construit ; peint par paintBuy.
local function buildTierOpen(row: Frame)
	local fill
	tierBox, fill = UIKit.slant({
		Name = "TierOpen",
		Color = PC.Ink,
		Transparency = TEST_FILL,
		Stroke = { Color = PC.Signal, Thickness = 3 },
		Size = UDim2.fromOffset(2 * TEST_PAD, BUTTON_HEIGHT),
		LayoutOrder = 1,
		Visible = false,
		ZIndex = 3,
		Parent = row,
	})
	tierLabel = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = TEST_CSS,
		kind = "display",
		TextColor3 = PC.Signal,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, BUTTON_HEIGHT),
		ZIndex = 5,
		Parent = tierBox,
	})
	UIKit.fitWidth(tierBox, tierLabel, 2 * TEST_PAD)
	tierHit = PodiumPage.hitButton(tierBox, 6)
	tierHit.MouseEnter:Connect(function()
		fill.BackgroundTransparency = TEST_FILL - 0.2
	end)
	tierHit.MouseLeave:Connect(function()
		fill.BackgroundTransparency = TEST_FILL
	end)
	tierHit.Activated:Connect(function()
		requestCrate(NetworkProtocol.Names.OPEN_TIER_CRATE)
	end)
	page.onHide(function()
		fill.BackgroundTransparency = TEST_FILL
	end)
end

-- Cette méthode permet de construire la fiche de la caisse (pastille de la monnaie, nom géant à ombre, ligne des
-- doublons, boutons, message) ancrée à droite lorsque la page se construit.
local function buildInfo()
	infoFrame = UIKit.frame({
		Name = "Info",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -INFO_RIGHT, 0, INFO_TOP),
		Size = UDim2.fromOffset(INFO_WIDTH, STATUS_TOP + STATUS_HEIGHT),
		ZIndex = 3,
		Parent = page.root,
	})
	local info = infoFrame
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
		local label = UIKit.podiumTitle({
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
	buildTierOpen(buttons)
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
-- doublon remboursé de N dollars (#393) ; préfixe « result: » : l'écran de résultat tout de suite, sans la roulette.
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
		prepareRoulette()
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
	ShopRoulette.init()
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
	-- Caisses de palier gagnées (#728) : bouton d'ouverture et pastilles de la colonne suivent
	LocalLevel.observe(function()
		paintTierChips()
		paintBuy()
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
	local inOpening = opening or ShopRoulette.isRolling() or ShopResult.isShown()
	local key = Rules.analyticsKey(CreditPackWindow.isOpen(), inOpening, picked)
	return (AnalyticsRules.Screen :: any)[key]
end

-- Cette méthode permet de fermer le shop (page, roulette, résultat, fenêtre des packs) lorsque le joueur change d'onglet
-- ou que la partie démarre.
function ShopScreen.hide()
	if not page or not shown then
		return
	end
	shown = false
	view += 1
	ShopRoulette.cancel()
	setRolling(false)
	page.hide()
	ShopResult.hide()
	closePacks()
	statusBox.Visible = false
	MainMenu.setGemPlus(false)
end

return ShopScreen
