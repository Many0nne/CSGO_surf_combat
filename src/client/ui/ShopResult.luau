-- Résultat d'une ouverture de caisse en charte « Podium » (maquette U-Ouverture, docs/ui.md « Shop (charte Podium) ») :
-- page d'encre opaque sous la barre du menu, grand bloc à la couleur de la rareté obtenue avec le nom du skin en mot
-- géant, l'arme habillée en grand ; colonne : caisse ouverte, pastille NOUVEAU (jaune) ou DOUBLON (blanche), arme, nom,
-- rareté, ligne d'explication (remboursement d'un doublon acheté), compte des skins de la caisse possédés ; ÉQUIPER
-- (skin nouveau, remote EquipItem, l'écran suit la réponse du serveur) ou VOIR L'INVENTAIRE, puis ROUVRIR · prix et
-- RETOUR AU SHOP. Les actions sont menées par ShopScreen (rappels de `init`).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local InventoryRules = require(Shared:WaitForChild("InventoryRules"))
local Locale = require(Shared:WaitForChild("Locale"))
local ShopCatalog = require(Shared:WaitForChild("ShopCatalog"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local WalletRules = require(Shared:WaitForChild("WalletRules"))
local ShopScene = require(script.Parent.Parent.systems.game.ShopScene)
local LocalInventory = require(script.Parent.Parent.systems.inventory.LocalInventory)
local PodiumPage = require(script.Parent.PodiumPage)
local PodiumRules = require(script.Parent.PodiumRules)
local Rules = require(script.Parent.ShopScreenRules)
local UIKit = require(script.Parent.UIKit)

local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts

local ShopResult = {}

-- Cotes de la maquette (px à 1080p, U-Ouverture.html), relatives au haut de la colonne (y 126) : éléments empilés tous
-- les 18 px
local CRATE_SIZE = 81
local CRATE_LABEL_X = 99 -- 81 + 18
local CRATE_LABEL_CSS = 22
local BADGE_TOP = 144 -- 81 + 18 + 45
local BADGE_HEIGHT = 45
local BADGE_PAD = 21
local BADGE_CSS = 24
local WEAPON_TOP = 207
local WEAPON_CSS = 24
local NAME_TOP = 238 -- 207 + 28 + 18 − 15
local ACCENT_DROP = 14 -- nom à capitale accentuée (ÉPURE) : mesuré dans Studio, l'accent touchait « AWP »
local NAME_CSS = 144
local NAME_LINE = 0.92
local NAME_MAX = 720
local RARITY_TOP = 389
local RARITY_HEIGHT = 44
local RARITY_BAR = Vector2.new(54, 9)
local RARITY_GAP = 15
local RARITY_CSS = 30
local LINE_TOP = 451
local LINE_CSS = 24
local LINE_COLOR = Color3.fromRGB(201, 205, 212) -- #C9CDD4
local OWNED_TOP = 497
local OWNED_CSS = 20
local OWNED_COLOR = Color3.fromRGB(138, 144, 155) -- #8A909B
local MAIN_HEIGHT = 90
local MAIN_CSS = 33
local SECOND_HEIGHT = 75
local SECOND_WIDTH = 351
local SECOND_GAP = 18
local SECOND_CSS = 24
local STATUS_HEIGHT = 30
local STATUS_CSS = 18
local STATUS_TIME = 3
local ICON_GAP = 12
-- Grand rendu (left 900, top 255, 960 x 450), ombre d'encre à 45 % décalée de 24 / 27 (drop-shadow de la maquette)
local HERO_LEFT = 900
local HERO_TOP = 255
local HERO_SIZE = Vector2.new(960, 450)
local HERO_SHADOW = Vector2.new(24, 27)
local HERO_GROW = 1.09
local HERO_SHADOW_TRANSPARENCY = 0.55
local EQUIPPED_FILL = 0.45 -- ✓ ÉQUIPÉ : encre à 55 % cernée de blanc, comme l'Inventaire

export type Data = {
	crateIndex: number,
	skinId: string,
	rarityId: string,
	added: boolean?,
	refund: number,
	test: boolean, -- ouverture de test (admin, Studio) : ROUVRIR la refait gratuitement
}
export type Actions = {
	reopen: () -> (),
	back: () -> (),
	inventory: (itemId: string) -> (),
}

local page: PodiumPage.Page
local actions: Actions
local data: Data? = nil
local crateArt: Frame
local crateLabel: TextLabel
local badgeBox: Frame
local badgeFill: Frame
local badgeLabel: TextLabel
local weaponLabel: TextLabel
local nameLabel: TextLabel
local rarityFill: Frame
local rarityLabel: TextLabel
local lineLabel: TextLabel
local ownedLabel: TextLabel
local heroHolder: Frame
local equipBox: Frame
local equippedBox: Frame
local inventoryBox: Frame
local reopenFill: Frame
local reopenLabel: TextLabel
local reopenIcon: Frame
local reopenShape: Frame
local reopenHit: TextButton
local reopenEnabled = true
local statusBox: Frame
local statusLabel: TextLabel
local statusToken = 0
local nameFit = 0

-- Cette méthode permet de lire l'item affiché et l'emplacement qui l'équipe (arme du skin, ou EFFET) lorsque l'écran
-- peint ÉQUIPER ou équipe ; nil si l'item est inconnu.
local function slotOf(itemId: string): (InventoryRules.Item?, string?)
	local item = InventoryRules.item(itemId)
	if not item then
		return nil, nil
	end
	if item.type == InventoryRules.Type.EFFECT then
		return item, InventoryRules.EFFECT_SLOT
	end
	local weapon = item.weapon and InventoryRules.item(item.weapon)
	return item, weapon and weapon.slot
end

-- Cette méthode permet de savoir si l'item affiché est équipé (réponse du serveur, attribut EquippedItems) lorsque le
-- bouton principal se peint.
local function isEquipped(itemId: string): boolean
	local item, slot = slotOf(itemId)
	if not (item and slot) then
		return false
	end
	local equipped = LocalInventory.equipped()
	if slot == InventoryRules.EFFECT_SLOT then
		return InventoryRules.effectOf(equipped) == item.id
	end
	local loadout = equipped[slot]
	return loadout ~= nil and loadout.weapon == item.weapon and loadout.skin == item.id
end

-- Cette méthode permet de peindre le bouton principal (ÉQUIPER, ✓ ÉQUIPÉ ou VOIR L'INVENTAIRE) et le compte des skins
-- de la caisse possédés lorsque l'écran s'affiche ou que l'inventaire change.
local function paintState()
	local shown = data
	if not shown then
		return
	end
	local result = Rules.result(shown.added, shown.refund, WalletRules.format(shown.refund))
	local equipped = result.equip and isEquipped(shown.skinId)
	equipBox.Visible = result.equip and not equipped
	equippedBox.Visible = result.equip and equipped
	inventoryBox.Visible = not result.equip
	local crate = ShopCatalog.CRATES[shown.crateIndex]
	if crate then
		local skins = {}
		for _, row in ShopCatalog.contents(crate, InventoryRules.ITEMS) do
			table.insert(skins, row.skin)
		end
		local n, total = Rules.ownedCount(skins, LocalInventory.owned())
		Locale.apply(ownedLabel, "{n} / {total} skins de la caisse", { n = n, total = total })
	end
end

-- Cette méthode permet d'ajuster la taille du nom géant pour qu'il tienne dans la colonne (720 px) lorsque son texte
-- change (CUIR DE CORDOUE) ; une mesure dépassée par un nom plus récent est ignorée.
local function fitName(text: string)
	nameFit += 1
	local generation = nameFit
	local grow = nameLabel:FindFirstChild("PodiumGrow")
	local factor = if grow and grow:IsA("UIScale") then grow.Scale else 1
	task.spawn(function()
		local params = Instance.new("GetTextBoundsParams")
		params.Text = text
		params.Font = PF.Display
		params.Size = P.MaxTextSize
		params.Width = 100000
		local ok, bounds = pcall(TextService.GetTextBoundsAsync, TextService, params)
		if not ok or generation ~= nameFit then
			return
		end
		local width = bounds.X * factor
		nameLabel.TextSize = if width > NAME_MAX then math.floor(P.MaxTextSize * NAME_MAX / width) else P.MaxTextSize
	end)
end

-- Cette méthode permet de poser un bouton incliné de l'écran (principal jaune, ✓ ÉQUIPÉ, ou secondaire à contour blanc
-- à 40 %) lorsque l'écran se construit ; renvoie la boîte, son remplissage, son bouton et son libellé.
local function slantButton(
	parent: GuiObject,
	name: string,
	text: string,
	kind: "primary" | "equipped" | "ghost",
	position: UDim2,
	size: Vector2,
	css: number
): (Frame, Frame, TextButton, TextLabel)
	local box, fill = UIKit.slant({
		Name = name,
		Color = if kind == "primary" then PC.Signal else PC.Ink,
		Transparency = if kind == "primary" then 0 elseif kind == "equipped" then EQUIPPED_FILL else 1,
		Stroke = if kind == "primary"
			then nil
			else { Color = PC.Text, Thickness = 3, Transparency = if kind == "ghost" then 0.6 else 0 },
		Position = position,
		Size = UDim2.fromOffset(size.X, size.Y),
		ZIndex = 3,
		Parent = parent,
	})
	local content = UIKit.frame({
		Name = "Content",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, size.Y),
		ZIndex = 4,
		Parent = box,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, ICON_GAP),
		Parent = content,
	})
	local label = UIKit.podiumText({
		Name = "Label",
		Text = text,
		css = css,
		kind = "display",
		TextColor3 = if kind == "primary" then PC.Ink else PC.Text,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, size.Y),
		LayoutOrder = 1,
		ZIndex = 4,
		Parent = content,
	})
	local hit = PodiumPage.hitButton(box, 6)
	hit.MouseEnter:Connect(function()
		if kind == "primary" then
			fill.BackgroundColor3 = PC.SignalHover
		elseif kind == "ghost" and hit.Active then
			fill.BackgroundTransparency = 0.92
		end
	end)
	hit.MouseLeave:Connect(function()
		if kind == "primary" then
			fill.BackgroundColor3 = PC.Signal
		elseif kind == "ghost" then
			fill.BackgroundTransparency = 1
		end
	end)
	page.onHide(function()
		if kind == "primary" then
			fill.BackgroundColor3 = PC.Signal
		elseif kind == "ghost" then
			fill.BackgroundTransparency = 1
		end
	end)
	return box, fill, hit, label
end

-- Cette méthode permet de construire la colonne (caisse ouverte, pastille, arme, nom, rareté, lignes) lorsque l'écran se
-- construit.
local function buildColumn(column: Frame)
	crateArt = UIKit.frame({
		Name = "Crate",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(CRATE_SIZE, CRATE_SIZE),
		ZIndex = 3,
		Parent = column,
	})
	crateLabel = UIKit.podiumText({
		Name = "CrateName",
		Text = "",
		css = CRATE_LABEL_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		TextColor3 = PC.Text2,
		Position = UDim2.fromOffset(CRATE_LABEL_X, 0),
		Size = UDim2.fromOffset(600, CRATE_SIZE),
		ZIndex = 3,
		Parent = column,
	})
	badgeBox, badgeFill = UIKit.slant({
		Name = "Badge",
		Color = PC.Signal,
		Position = UDim2.fromOffset(0, BADGE_TOP),
		Size = UDim2.fromOffset(2 * BADGE_PAD, BADGE_HEIGHT),
		ZIndex = 3,
		Parent = column,
	})
	badgeLabel = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = BADGE_CSS,
		kind = "display",
		TextColor3 = PC.Ink,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, BADGE_HEIGHT),
		ZIndex = 4,
		Parent = badgeBox,
	})
	UIKit.fitWidth(badgeBox, badgeLabel, 2 * BADGE_PAD)
	weaponLabel = UIKit.podiumText({
		Name = "Weapon",
		Text = "",
		css = WEAPON_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = PC.Text2,
		Position = UDim2.fromOffset(0, WEAPON_TOP),
		Size = UDim2.fromOffset(NAME_MAX, PodiumRules.lineHeight(WEAPON_CSS, "body")),
		ZIndex = 3,
		Parent = column,
	})
	nameLabel = UIKit.podiumText({
		Name = "Name",
		Text = "",
		css = NAME_CSS,
		kind = "display",
		Position = UDim2.fromOffset(0, NAME_TOP),
		Size = UDim2.fromOffset(NAME_MAX, NAME_CSS * NAME_LINE),
		ZIndex = 3,
		Parent = column,
	})
	local rarityRow = UIKit.frame({
		Name = "Rarity",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, RARITY_TOP),
		Size = UDim2.fromOffset(NAME_MAX, RARITY_HEIGHT),
		ZIndex = 3,
		Parent = column,
	})
	local _, fill = UIKit.slant({
		Name = "Bar",
		Angle = 20,
		Color = PC.Text,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(RARITY_BAR.X, RARITY_BAR.Y),
		ZIndex = 3,
		Parent = rarityRow,
	})
	rarityFill = fill
	rarityLabel = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = RARITY_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		Position = UDim2.fromOffset(RARITY_BAR.X + RARITY_GAP, 0),
		Size = UDim2.new(1, -(RARITY_BAR.X + RARITY_GAP), 1, 0),
		ZIndex = 3,
		Parent = rarityRow,
	})
	lineLabel = UIKit.podiumText({
		Name = "Line",
		Text = "",
		css = LINE_CSS,
		TextColor3 = LINE_COLOR,
		Position = UDim2.fromOffset(0, LINE_TOP),
		Size = UDim2.fromOffset(NAME_MAX, PodiumRules.lineHeight(LINE_CSS, "body")),
		ZIndex = 3,
		Parent = column,
	})
	ownedLabel = UIKit.podiumText({
		Name = "Owned",
		Text = "",
		css = OWNED_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = OWNED_COLOR,
		Position = UDim2.fromOffset(0, OWNED_TOP),
		Size = UDim2.fromOffset(NAME_MAX, PodiumRules.lineHeight(OWNED_CSS, "body")),
		ZIndex = 3,
		Parent = column,
	})
end

-- Cette méthode permet de construire les boutons en bas de la colonne (ÉQUIPER / ✓ ÉQUIPÉ / VOIR L'INVENTAIRE, puis
-- ROUVRIR · prix et RETOUR AU SHOP) et la ligne des refus lorsque l'écran se construit.
local function buildButtons(column: Frame)
	local mainTop = UDim2.new(0, 0, 1, -(SECOND_HEIGHT + SECOND_GAP + MAIN_HEIGHT))
	local mainSize = Vector2.new(NAME_MAX, MAIN_HEIGHT)
	local equip, _, equipHit = slantButton(column, "Equip", "ÉQUIPER", "primary", mainTop, mainSize, MAIN_CSS)
	equipBox = equip
	equippedBox = slantButton(column, "Equipped", "✓ ÉQUIPÉ", "equipped", mainTop, mainSize, MAIN_CSS)
	equippedBox.Visible = false
	local inventory, _, inventoryHit =
		slantButton(column, "Inventory", "VOIR L'INVENTAIRE", "primary", mainTop, mainSize, MAIN_CSS)
	inventoryBox = inventory
	equipHit.Activated:Connect(function()
		local shown = data
		if not shown then
			return
		end
		local item, slot = slotOf(shown.skinId)
		if not (item and slot) then
			return
		end
		-- Pas d'affichage optimiste : ✓ ÉQUIPÉ suit la réponse du serveur (LocalInventory.onChanged)
		if slot == InventoryRules.EFFECT_SLOT then
			LocalInventory.equip(slot :: any, item.id, nil)
		else
			LocalInventory.equip(slot :: InventoryRules.Slot, item.weapon or "", item.id)
		end
	end)
	inventoryHit.Activated:Connect(function()
		if data then
			actions.inventory(data.skinId)
		end
	end)
	local secondTop = UDim2.new(0, 0, 1, -SECOND_HEIGHT)
	local secondSize = Vector2.new(SECOND_WIDTH, SECOND_HEIGHT)
	local _, rFill, rHit, rLabel = slantButton(column, "Reopen", "ROUVRIR", "ghost", secondTop, secondSize, SECOND_CSS)
	reopenFill, reopenHit, reopenLabel = rFill, rHit, rLabel
	local diagonal = 16 * math.sqrt(2)
	reopenIcon = UIKit.frame({
		Name = "Currency",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(diagonal, diagonal),
		LayoutOrder = 2,
		ZIndex = 4,
		Parent = reopenLabel.Parent,
	})
	reopenShape = UIKit.frame({
		Name = "Shape",
		BackgroundColor3 = PC.Text,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(16, 16),
		Rotation = 45,
		ZIndex = 4,
		Parent = reopenIcon,
	})
	reopenHit.Activated:Connect(function()
		if reopenEnabled then
			actions.reopen()
		end
	end)
	local _, _, backHit = slantButton(
		column,
		"Back",
		"RETOUR AU SHOP",
		"ghost",
		UDim2.new(0, SECOND_WIDTH + SECOND_GAP, 1, -SECOND_HEIGHT),
		secondSize,
		SECOND_CSS
	)
	backHit.Activated:Connect(function()
		actions.back()
	end)
	statusBox = UIKit.slant({
		Name = "Status",
		Color = PC.Ink,
		Transparency = 0,
		Position = UDim2.new(0, 0, 1, -(SECOND_HEIGHT + SECOND_GAP + MAIN_HEIGHT + 9 + STATUS_HEIGHT)),
		Size = UDim2.fromOffset(36, STATUS_HEIGHT),
		Visible = false,
		ZIndex = 5,
		Parent = column,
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
	UIKit.fitWidth(statusBox, statusLabel, 36)
end

-- Cette méthode permet de construire l'écran (page Podium, colonne, boutons, place du grand rendu) lorsque le shop
-- s'initialise ; `actions` : rouvrir, revenir au shop, voir l'item dans l'Inventaire.
function ShopResult.init(callbacks: Actions)
	actions = callbacks
	page = PodiumPage.new("ShopResult", P.Rarity.rare.slab, "", "", "")
	heroHolder = UIKit.frame({
		Name = "Hero",
		BackgroundTransparency = 1,
		-- Cadre agrandi de HERO_GROW autour de celui de la maquette : le rendu garde une marge (comme l'Inventaire)
		Position = UDim2.fromOffset(
			HERO_LEFT - HERO_SIZE.X * (HERO_GROW - 1) / 2,
			HERO_TOP - HERO_SIZE.Y * (HERO_GROW - 1) / 2
		),
		Size = UDim2.fromOffset(HERO_SIZE.X * HERO_GROW, HERO_SIZE.Y * HERO_GROW),
		ZIndex = 2,
		Parent = page.root,
	})
	-- Le gabarit pose un titre et un sous-titre vides en tête de colonne : la caisse ouverte prend leur place
	for _, child in page.column:GetChildren() do
		if child:IsA("GuiObject") then
			child.Visible = false
		end
	end
	buildColumn(page.column)
	buildButtons(page.column)
	LocalInventory.onChanged(function()
		if page.gui.Enabled then
			paintState()
		end
	end)
	-- Le gabarit remet le mot géant traduit (vide) au changement de langue : le nom du skin le reprend
	Locale.onChanged(function()
		if data then
			local item = InventoryRules.item(data.skinId)
			page.slab.setWord(if item and item.name then item.name else "")
		end
	end)
end

-- Cette méthode permet d'afficher le résultat d'une ouverture (bloc à la couleur de la rareté, rendus, textes, boutons)
-- lorsque l'ouverture dans la salle se termine, ou tout de suite si elle n'a pas pu se jouer.
function ShopResult.show(shown: Data)
	data = shown
	statusBox.Visible = false
	local crate = ShopCatalog.CRATES[shown.crateIndex]
	local item = InventoryRules.item(shown.skinId)
	local rarityKey = PodiumRules.rarityKey(ShopCatalog.rarity(shown.rarityId))
	local rarity = P.Rarity[rarityKey]
	local name = if item and item.name then item.name else shown.skinId
	page.slab.setColor(rarity.slab)
	page.slab.setWord(name)
	-- Caisse ouverte (petit rendu) et nom
	for _, child in crateArt:GetChildren() do
		child:Destroy()
	end
	if crate then
		local model = ShopScene.crateModel(shown.crateIndex)
		local viewport = UIKit.create("ViewportFrame", {
			Name = "Crate",
			BackgroundTransparency = 1,
			Ambient = Color3.fromRGB(150, 140, 130),
			LightColor = Color3.fromRGB(255, 244, 228),
			LightDirection = Vector3.new(-0.35, -1, -0.45).Unit,
			Size = UDim2.fromScale(1, 1),
			ZIndex = 3,
			Parent = crateArt,
		})
		if model then
			model.Parent = viewport
			local cf, size = model:GetBoundingBox()
			local distance = size.Magnitude / 2 * 0.8 / math.tan(math.rad(14))
			viewport.CurrentCamera = UIKit.create("Camera", {
				FieldOfView = 28,
				CFrame = CFrame.lookAt(cf.Position + Vector3.new(0.55, 0.8, 1).Unit * distance, cf.Position),
				Parent = viewport,
			})
		end
		Locale.bind(crateLabel, function()
			return Locale.t("CAISSE") .. " " .. Locale.t(crate.name)
		end)
	end
	-- Pastille, arme, nom, rareté, ligne
	local result = Rules.result(shown.added, shown.refund, WalletRules.format(shown.refund))
	Locale.apply(badgeLabel, result.badge)
	badgeFill.BackgroundColor3 = if result.signal then PC.Signal else PC.Text
	local isEffect = item ~= nil and item.type == InventoryRules.Type.EFFECT
	local weaponText = "AWP"
	if crate then
		for _, row in ShopCatalog.contents(crate, InventoryRules.ITEMS) do
			if row.skin == shown.skinId then
				weaponText = row.weapon
			end
		end
	end
	if isEffect then
		Locale.apply(weaponLabel, "EFFET DE TIR")
	else
		weaponLabel.Text = weaponText
	end
	nameLabel.Text = name
	-- L'accent d'une capitale (ÉPURE) monte au-dessus des capitales et touchait la ligne de l'arme : nom descendu d'autant
	local drop = if Rules.hasAccentedCapital(name) then ACCENT_DROP else 0
	nameLabel.Position = UDim2.fromOffset(0, NAME_TOP + drop)
	fitName(name)
	rarityFill.BackgroundColor3 = rarity.text
	Locale.apply(rarityLabel, rarity.label)
	rarityLabel.TextColor3 = rarity.text
	Locale.apply(lineLabel, result.line, result.lineArgs)
	-- Grand rendu de l'arme habillée (un effet : l'AWP dans le skin qui l'inspire), canon à gauche, et son ombre
	for _, child in heroHolder:GetChildren() do
		child:Destroy()
	end
	local weaponItem = item and item.weapon and InventoryRules.item(item.weapon)
	local viewmodel = if isEffect then "AWP" elseif weaponItem and weaponItem.tool then weaponItem.tool else "AWP"
	local skin = if isEffect and item then item.inspiredBy else shown.skinId
	local aspect = HERO_SIZE.X / HERO_SIZE.Y
	local shadowHolder = UIKit.frame({
		Name = "Shadow",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(HERO_SHADOW.X, HERO_SHADOW.Y),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
		Parent = heroHolder,
	})
	local shadow = UIKit.weaponSilhouette(shadowHolder, viewmodel, aspect, false, nil, true, false)
	shadow.ImageColor3 = PC.Ink
	shadow.ImageTransparency = HERO_SHADOW_TRANSPARENCY
	local art = UIKit.frame({
		Name = "Art",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
		Parent = heroHolder,
	})
	local viewport = UIKit.weaponSilhouette(art, viewmodel, aspect, true, skin, true, false)
	UIKit.addEnvironmentSky(viewport)
	paintState()
	page.show()
end

-- Cette méthode permet de peindre ROUVRIR (« ROUVRIR · prix » et la monnaie, « ROUVRIR (TEST) » après une ouverture de
-- test, « ACHAT… » pendant la demande ; atténué si la caisse ne peut plus s'acheter) lorsque l'écran s'affiche ou que
-- l'état d'achat change.
function ShopResult.setReopen(enabled: boolean, busy: boolean)
	local shown = data
	if not (shown and reopenLabel) then
		return
	end
	local crate = ShopCatalog.CRATES[shown.crateIndex]
	reopenEnabled = enabled
	reopenHit.Active = enabled
	reopenLabel.TextColor3 = if enabled then PC.Text else PC.Text3
	reopenShape.BackgroundColor3 = reopenLabel.TextColor3
	reopenIcon.Visible = not (busy or shown.test)
	if crate then
		local gem = ShopCatalog.currencyOf(crate) == WalletRules.GEMS
		local diagonal = 16 * math.sqrt(2)
		reopenIcon.Size = if gem then UDim2.fromOffset(diagonal, diagonal) else UDim2.fromOffset(24, 16)
		reopenShape.Size = if gem then UDim2.fromOffset(16, 16) else UDim2.fromScale(1, 1)
		reopenShape.Rotation = if gem then 45 else 0
	end
	if not enabled then
		reopenFill.BackgroundTransparency = 1
	end
	Locale.bind(reopenLabel, function()
		if busy then
			return Locale.t("ACHAT…")
		elseif shown.test or not crate then
			return Locale.t("ROUVRIR (TEST)")
		end
		return Locale.t("ROUVRIR") .. " · " .. ShopCatalog.priceLabel(crate)
	end)
end

-- Cette méthode permet d'afficher un refus du serveur au-dessus des boutons pendant STATUS_TIME lorsque ROUVRIR est
-- refusé (solde insuffisant…).
function ShopResult.showStatus(text: string, args: { [string]: any }?)
	statusToken += 1
	local mine = statusToken
	Locale.apply(statusLabel, text, args)
	statusBox.Visible = true
	task.delay(STATUS_TIME, function()
		if mine == statusToken then
			statusBox.Visible = false
		end
	end)
end

-- Cette méthode permet de savoir si le résultat est affiché lorsque le shop route un message ou relève son écran.
function ShopResult.isShown(): boolean
	return page ~= nil and page.gui.Enabled
end

-- Cette méthode permet de retirer le résultat (page masquée, rendus libérés) lorsque le joueur rouvre, revient au shop
-- ou quitte le shop.
function ShopResult.hide()
	if not page then
		return
	end
	page.hide()
	data = nil
	for _, child in heroHolder:GetChildren() do
		child:Destroy()
	end
end

return ShopResult
