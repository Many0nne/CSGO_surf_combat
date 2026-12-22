-- Écran Inventaire, page d'accueil du menu (charte « Podium », maquette D-Podium, docs/ui.md « Inventaire ») : fond
-- d'encre opaque, colonne à gauche (titre et compte, emplacements, filtres de rareté, grille de cartes qui défile),
-- grand bloc incliné à droite à la couleur de la rareté du skin regardé, avec son nom en contour géant, l'arme rendue
-- par un ViewportFrame, son nom, sa rareté et ÉQUIPÉ ou le bouton ÉQUIPER. Un clic sur une carte la regarde, ÉQUIPER
-- l'équipe (remote EquipItem) ; l'écran ne change qu'à la réponse du serveur. Seuls les items possédés apparaissent.
-- Emplacement COUTEAU : une carte d'origine par couteau possédé, nommée par le modèle, puis leurs skins. TENUE (#521) en
-- 3e emplacement tant que `InventoryRules.OUTFITS_ENABLED`. EFFET (effets de tir, #566) en dernier emplacement tant que
-- `EconomyRules.SHOP_ENABLED` (les effets viennent des caisses) : une carte AUCUN puis les effets possédés.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local EconomyRules = require(Shared:WaitForChild("EconomyRules"))
local InventoryRules = require(Shared:WaitForChild("InventoryRules"))
local Locale = require(Shared:WaitForChild("Locale"))
local PlayerSettings = require(Shared:WaitForChild("PlayerSettings"))
local ShopCatalog = require(Shared:WaitForChild("ShopCatalog"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local LocalInventory = require(script.Parent.Parent.systems.inventory.LocalInventory)
local LocalSettings = require(script.Parent.Parent.systems.settings.LocalSettings)
local MenuScene = require(script.Parent.Parent.systems.game.MenuScene)
local PodiumRules = require(script.Parent.PodiumRules)
local Rules = require(script.Parent.InventoryScreenRules)
local UIKit = require(script.Parent.UIKit)
local WeaponLabels = require(script.Parent.WeaponLabels)

local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts

local InventoryScreen = {}

-- Cotes de la maquette (px à 1080p, D-Podium.html), relatives au haut de la colonne pour la colonne
local COLUMN_BOTTOM = 24 -- la colonne finit à 24 px du bas (126 + 930 = 1056)
local TITLE_CSS = 51
local TITLE_CENTER = 28 -- centre des capitales d'INVENTAIRE
local META_CSS = 21
local META_GAP = 18
local META_CENTER = 41 -- même ligne de base que le titre
local SLOTS_TOP = 72
local SLOT_HEIGHT = 84
local SLOT_GAP = 18
local SLOT_INSET = 9
local SLOT_PAD = 24
local SLOT_NUMBER_CSS = 39
local SLOT_LABEL_CSS = 27
local SLOT_SUB_CSS = 18
local SLOT_TEXT_LEFT = 57 -- après le numéro (24 de marge, chiffre, 15 d'écart)
local SLOT_ART = Vector2.new(168, 51)
local SLOT_ART_RIGHT = 33
local FILTERS_TOP = 177
local FILTER_HEIGHT = 51
local FILTER_PAD = 18
local FILTER_GAP = 3
local FILTER_INNER_GAP = 9
local FILTER_CSS = 20
local FILTER_DIAMOND_CSS = 14
local FILTER_BAR = 4
local FILTER_BORDER = 1.5
local GRID_TOP = 250
local COLUMNS = 3
local CARD_HEIGHT = 135
local CARD_GAP = 12
local CARD_CUT = 24
local CARD_BAR = 6
local CARD_ART_LEFT = 21
local CARD_ART_TOP = 18
local CARD_ART_HEIGHT = 66
local CARD_NAME_CSS = 20
local CARD_NAME_BOTTOM = 14
local CARD_DIAMOND_CSS = 12
local CARD_DIAMOND_RIGHT = 15
local CARD_DIAMOND_BOTTOM = 19
local BADGE_CSS = 16 -- 15 sur la maquette, plancher du texte
local BADGE_PAD = Vector2.new(10, 3)
local RING = 3
local HOVER_LIFT = 3
local SCROLL_BAR = 4
local SCROLL_GAP = 8
local HERO_LEFT = 900
local HERO_TOP = 285
local HERO_WIDTH = 1020
local HERO_HEIGHT = 330
local HERO_ROTATION = -7
-- Le rendu garde une marge (UIKit.weaponSilhouette) : cadre agrandi autour du centre de la maquette pour que l'arme
-- couvre la même longueur (1005 px mesurés sur D-Podium.png contre 916 sans)
local HERO_GROW = 1.09
local SHEET_RIGHT = 66
local SHEET_BOTTOM = 60
local NAME_CSS = 156
local NAME_LINE = 0.9
local NAME_MAX = 920 -- largeur au-delà de laquelle le nom rétrécit (CUIR DE CORDOUE) : du bord du bloc à la marge droite
local NAME_GAP_TOP = 12
local NAME_GAP_BOTTOM = 27
local NAME_SHADOW = 6
local CHIP_CSS = 20
local CHIP_DIAMOND_CSS = 15
local CHIP_HEIGHT = 36
local CHIP_PAD = 18
local CHIP_GAP = 12
local CHIP_TRANSPARENCY = 0.18 -- encre à 82 % (LISEZMOI section 2)
local EQUIPPED_HEIGHT = 78
local EQUIPPED_PAD = 45
local EQUIPPED_CSS = 30
local EQUIPPED_FILL = 0.45 -- encre à 55 %
local EQUIP_HEIGHT = 84
local EQUIP_PAD = 60
local EQUIP_CSS = 33
local SLOT_LABELS = { sniper = "SNIPER", knife = "COUTEAU", outfit = "TENUE", effect = "EFFET" }
local OUTFIT = "outfit" -- arme fictive des cartes de tenue
local EFFECT = "effect" -- arme fictive des cartes d'effet de tir (#566)
local NO_EFFECT = "AUCUN" -- carte et emplacement sans effet (rayon ordinaire)
local EFFECT_WEAPON = "weapon.awp" -- arme qui montre un effet (dans le skin qui l'inspire), comme le shop
-- À partir de trois emplacements (EFFET avec le shop), un emplacement ne fait plus que 225 px : son rendu n'y tient plus
-- à côté du nom, seuls le nom et l'équipé restent
local SLOTS_WITH_ART = 2

type Card = { tile: Rules.Tile, button: TextButton, stroke: UIStroke, top: number }
type Slot = {
	fill: Frame,
	number: TextLabel,
	label: TextLabel,
	sub: TextLabel,
	art: Frame,
	arts: { [string]: GuiObject },
}

local slotNames: { string } = table.clone(InventoryRules.SLOTS) :: { string }
if InventoryRules.OUTFITS_ENABLED then
	table.insert(slotNames, InventoryRules.OUTFIT_SLOT)
end
if EconomyRules.SHOP_ENABLED then
	table.insert(slotNames, InventoryRules.EFFECT_SLOT)
end

local catalogOrder: { [string]: number } = {}
for i, entry in InventoryRules.ITEMS do
	catalogOrder[entry.id] = i
end

local selectedSlot = 1
local screenActive = true -- faux tant que l'Inventaire n'est pas affiché (menu fermé ou autre page) : aucun repaint
local dirty = false -- vrai si l'inventaire ou la langue a changé pendant que l'écran n'était pas affiché
local filterKey = "all"
local selection: Rules.Loadout? = nil -- carte regardée (arme et skin, tenue : arme OUTFIT)
local tiles: { Rules.Tile } = {}
local weaponCount = 1 -- nombre d'armes possédées de l'emplacement actif
local cards: { Card } = {}
local slots: { Slot } = {}
local filterButtons: { [string]: { label: TextLabel, count: TextLabel, bar: Frame, diamonds: Frame? } } = {}
local slab: UIKit.PodiumSlab
local scroller: ScrollingFrame
local grid: Frame
local title: TextLabel
local meta: TextLabel
local heroHolder: Frame
local heroes: { [string]: GuiObject } = {}
local chip: Frame
local chipDiamonds: Frame
local chipLabel: TextLabel
local nameLabel: TextLabel
local nameShadow: TextLabel
local nameBox: Frame
local equippedBox: Frame
local equipBox: Frame
local nameFit = 0 -- génération de la mesure du nom (une mesure plus ancienne est ignorée)

local weaponName = WeaponLabels.weaponName
local viewmodelOf = WeaponLabels.viewmodelOf

-- Cette méthode permet de lire l'équipement (arme et skin, tenue) d'un emplacement par son rang lorsque l'écran marque
-- l'équipé.
local function equippedAt(index: number): Rules.Loadout?
	local slot = slotNames[index]
	local equipped = LocalInventory.equipped()
	if slot == InventoryRules.OUTFIT_SLOT then
		return { weapon = OUTFIT, skin = InventoryRules.outfitOf(equipped) }
	end
	if slot == InventoryRules.EFFECT_SLOT then
		return { weapon = EFFECT, skin = InventoryRules.effectOf(equipped) }
	end
	local loadout = equipped[slot]
	return if loadout then { weapon = loadout.weapon, skin = loadout.skin } else nil
end

-- Cette méthode permet de lire la rareté Podium d'un item (skin ou tenue ; d'origine sans item) lorsque sa carte est
-- posée.
local function rarityOf(itemId: string?): string
	local item = itemId and InventoryRules.item(itemId)
	return PodiumRules.rarityKey(if item then ShopCatalog.rarityOf(item) else nil)
end

-- Cette méthode permet de lister les cartes possédées d'un emplacement (d'origine de chaque arme et ses skins, ou
-- tenues) dans l'ordre de la maquette lorsque l'emplacement est ouvert ou que l'inventaire change.
local function collectTiles(index: number): { Rules.Tile }
	local slot = slotNames[index]
	local owned = LocalInventory.owned()
	local list: { Rules.Tile } = {}
	if slot == InventoryRules.OUTFIT_SLOT then
		weaponCount = 1
		table.insert(list, { weapon = OUTFIT, skin = nil, rarity = "origin", order = 0 })
		for _, outfit in InventoryRules.outfits() do
			if owned[outfit.id] then
				local tile = { weapon = OUTFIT, skin = outfit.id, rarity = rarityOf(outfit.id), order = 0 }
				tile.order = catalogOrder[outfit.id] or 0
				table.insert(list, tile)
			end
		end
		return Rules.sort(list, equippedAt(index))
	end
	if slot == InventoryRules.EFFECT_SLOT then
		weaponCount = 1
		table.insert(list, { weapon = EFFECT, skin = nil, rarity = "origin", order = 0 })
		for _, effect in InventoryRules.effects() do
			if owned[effect.id] then
				table.insert(list, {
					weapon = EFFECT,
					skin = effect.id,
					rarity = rarityOf(effect.id),
					order = catalogOrder[effect.id] or 0,
				})
			end
		end
		return Rules.sort(list, equippedAt(index))
	end
	local weapons = InventoryRules.weaponsForSlot(owned, slot :: InventoryRules.Slot)
	weaponCount = math.max(#weapons, 1)
	for _, weapon in weapons do
		table.insert(list, { weapon = weapon.id, skin = nil, rarity = "origin", order = catalogOrder[weapon.id] or 0 })
		for _, skin in InventoryRules.skinsFor(owned, weapon.id) do
			table.insert(list, {
				weapon = weapon.id,
				skin = skin.id,
				rarity = rarityOf(skin.id),
				order = catalogOrder[skin.id] or 0,
			})
		end
	end
	return Rules.sort(list, equippedAt(index))
end

-- Cette méthode permet de nommer une carte (skin, tenue, ou d'origine selon l'emplacement) dans la langue du joueur
-- lorsqu'une carte ou la fiche l'affiche.
local function tileName(tile: Rules.Loadout): string
	local item = tile.skin and InventoryRules.item(tile.skin)
	local skinName = item and item.name or nil
	if tile.weapon == OUTFIT then
		return skinName or Locale.t("D'ORIGINE")
	end
	if tile.weapon == EFFECT then
		return skinName or Locale.t(NO_EFFECT)
	end
	return Locale.t(Rules.tileName(skinName, weaponName(tile.weapon or ""), weaponCount))
end

-- Cette méthode permet de trouver le rang de la carte regardée dans la liste lorsque la fiche se peint (nil : plus
-- possédée).
local function selectedTile(): Rules.Tile?
	if not selection then
		return nil
	end
	for _, tile in tiles do
		if tile.weapon == selection.weapon and tile.skin == selection.skin then
			return tile
		end
	end
	return nil
end

-- Cette méthode permet de dessiner une arme habillée de son skin (ou le buste d'une tenue) dans un cadre lorsque une
-- carte, un emplacement ou la fiche la montre ; `sky` : ciel neutre pour les grands rendus ; `lie` : arme debout couchée
-- (Karambit), pour les cartes et les emplacements seulement (le grand rendu la garde debout, validé par l'utilisateur).
local function drawArt(parent: GuiObject, tile: Rules.Loadout, aspect: number, sky: boolean, lie: boolean): GuiObject
	if tile.weapon == OUTFIT then
		return UIKit.outfitPortrait(parent, tile.skin, aspect)
	end
	local weapon, skin = tile.weapon or "", tile.skin
	if tile.weapon == EFFECT then
		-- Effet de tir (#566) : l'AWP dans le skin qui l'inspire, comme le shop ; AUCUN n'a pas de rendu
		local item = tile.skin and InventoryRules.item(tile.skin)
		if not item then
			return UIKit.frame({ Name = "NoEffect", BackgroundTransparency = 1, Parent = parent })
		end
		weapon, skin = EFFECT_WEAPON, item.inspiredBy
	end
	-- Canon à gauche, comme les rendus de la maquette
	local viewport = UIKit.weaponSilhouette(parent, viewmodelOf(weapon), aspect, true, skin, true, lie)
	if sky then
		UIKit.addEnvironmentSky(viewport)
	end
	return viewport
end

-- Cette méthode permet de montrer le grand rendu de la carte regardée (un rendu par arme et skin, gardé) lorsque la
-- fiche se peint.
local function showHero(tile: Rules.Loadout?)
	local key = if tile then (tile.weapon or "") .. "|" .. (tile.skin or "") else nil
	if tile and key and not heroes[key] then
		local holder = UIKit.frame({
			Name = "Hero",
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			Parent = heroHolder,
		})
		-- Cadrage de la maquette (1020 x 330) : sur un écran plus large, l'arme garde sa taille, centrée
		drawArt(holder, tile, HERO_WIDTH / HERO_HEIGHT, true, false)
		heroes[key] = holder
	end
	for name, holder in heroes do
		holder.Visible = name == key
	end
end

-- Cette méthode permet d'ajuster la taille du nom géant pour qu'il tienne en NAME_MAX px lorsque son texte change (la
-- mesure attend le moteur de texte ; une mesure dépassée par un nom plus récent est ignorée).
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
		local size = if width > NAME_MAX then math.floor(P.MaxTextSize * NAME_MAX / width) else P.MaxTextSize
		nameLabel.TextSize = size
		nameShadow.TextSize = size
	end)
end

-- Cette méthode permet de peindre la fiche du skin regardé (couleur du bloc, mot géant, rendu, rareté, nom, ÉQUIPÉ ou
-- ÉQUIPER) lorsque la sélection, l'emplacement, l'équipement ou la langue change.
local function paintSheet()
	local tile = selectedTile()
	local rarity = P.Rarity[if tile then tile.rarity else "origin"]
	slab.setColor(rarity.slab)
	local name = if tile then tileName(tile) else ""
	slab.setWord(name)
	nameLabel.Text = name
	nameShadow.Text = name
	fitName(name)
	showHero(tile)
	local slot = slotNames[selectedSlot]
	local kind = if slot == InventoryRules.OUTFIT_SLOT
		then Locale.t("TENUE")
		elseif slot == InventoryRules.EFFECT_SLOT then Locale.t("EFFET DE TIR")
		elseif tile then string.upper(weaponName(tile.weapon))
		else ""
	UIKit.diamonds(chipDiamonds, rarity.diamonds, rarity.text, CHIP_DIAMOND_CSS)
	-- AUCUN (pas d'effet de tir) n'a pas de rareté : la pastille ne dit que « EFFET DE TIR »
	local noEffect = slot == InventoryRules.EFFECT_SLOT and tile ~= nil and tile.skin == nil
	chipDiamonds.Visible = not noEffect
	chipLabel.Text = if noEffect then kind else Locale.t(rarity.label) .. " · " .. kind
	local equipped = tile ~= nil and Rules.isEquipped(tile, equippedAt(selectedSlot))
	equippedBox.Visible = tile ~= nil and equipped
	equipBox.Visible = tile ~= nil and not equipped
	-- Le nom et la pastille remontent au-dessus du bouton affiché (ÉQUIPÉ est moins haut qu'ÉQUIPER)
	local buttonHeight = if equipped then EQUIPPED_HEIGHT else EQUIP_HEIGHT
	nameBox.Position = UDim2.new(1, 0, 1, -(buttonHeight + NAME_GAP_BOTTOM))
	chip.Position = UDim2.new(1, 0, 1, -(buttonHeight + NAME_GAP_BOTTOM + NAME_CSS * NAME_LINE + NAME_GAP_TOP))
end

-- Cette méthode permet de peindre les cartes (anneau blanc sur la regardée, fond plus clair) lorsque la sélection change.
local function paintCards()
	for _, card in cards do
		local selected = selection ~= nil and card.tile.weapon == selection.weapon and card.tile.skin == selection.skin
		card.stroke.Enabled = selected
		card.button.BackgroundColor3 = if selected then PC.TileSelected else PC.Tile
	end
end

-- Cette méthode permet de regarder une carte (fiche, bloc, anneau) lorsque le joueur la clique ; rien n'est équipé.
local function look(tile: Rules.Tile)
	selection = { weapon = tile.weapon, skin = tile.skin }
	paintCards()
	paintSheet()
end

-- Cette méthode permet de poser une carte de la grille (coin coupé, barre et losanges de rareté, rendu, nom, pastille
-- ÉQUIPÉ) lorsque la grille se construit.
local function buildCard(tile: Rules.Tile, x: number, y: number, width: number, equipped: Rules.Loadout?)
	local rarity = P.Rarity[tile.rarity]
	local button = UIKit.create("TextButton", {
		Name = "Card",
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = PC.Tile,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(width, CARD_HEIGHT),
		Parent = grid,
	})
	local stroke = UIKit.create("UIStroke", {
		Color = PC.Text,
		Thickness = RING,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Enabled = false,
		Parent = button,
	})
	pcall(function()
		(stroke :: any).BorderStrokePosition = (Enum :: any).BorderStrokePosition.Inner
	end)
	UIKit.cutCorner(button, CARD_CUT, PC.Ink)
	-- Anneau de la carte regardée prolongé le long du coin coupé (retour de l'utilisateur, #802 : les deux bouts se
	-- rejoignent), allumé avec lui
	local cutEdge = UIKit.cutCornerEdge(button, CARD_CUT, RING, PC.Text)
	cutEdge.Visible = false
	stroke:GetPropertyChangedSignal("Enabled"):Connect(function()
		cutEdge.Visible = stroke.Enabled
	end)
	UIKit.frame({
		Name = "RarityBar",
		BackgroundColor3 = rarity.text,
		Size = UDim2.new(0, CARD_BAR, 1, 0),
		ZIndex = 2,
		Parent = button,
	})
	local art = UIKit.frame({
		Name = "Art",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(CARD_ART_LEFT, CARD_ART_TOP),
		Size = UDim2.fromOffset(width - CARD_ART_LEFT - 15, CARD_ART_HEIGHT),
		Parent = button,
	})
	drawArt(art, tile, (width - CARD_ART_LEFT - 15) / CARD_ART_HEIGHT, false, true)
	local nameSize = PodiumRules.lineHeight(CARD_NAME_CSS, "body")
	local label = UIKit.podiumText({
		Name = "Name",
		Text = "",
		css = CARD_NAME_CSS,
		FontFace = PF.BodyBold,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, CARD_ART_LEFT, 1, -CARD_NAME_BOTTOM),
		Size = UDim2.new(1, -(CARD_ART_LEFT + 70), 0, nameSize),
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 2,
		Parent = button,
	})
	label.Text = string.upper(tileName(tile))
	local diamonds = UIKit.frame({
		Name = "Diamonds",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -CARD_DIAMOND_RIGHT, 1, -CARD_DIAMOND_BOTTOM),
		ZIndex = 2,
		Parent = button,
	})
	UIKit.diamonds(diamonds, rarity.diamonds, rarity.text, CARD_DIAMOND_CSS)
	if Rules.isEquipped(tile, equipped) then
		local badge = UIKit.frame({
			Name = "Equipped",
			BackgroundColor3 = PC.Signal,
			Position = UDim2.fromOffset(CARD_BAR, 0),
			AutomaticSize = Enum.AutomaticSize.XY,
			Size = UDim2.fromOffset(0, 0),
			ZIndex = 3,
			Parent = button,
		})
		UIKit.padding(badge, BADGE_PAD.Y, BADGE_PAD.X, BADGE_PAD.Y, BADGE_PAD.X)
		UIKit.podiumText({
			Name = "Text",
			Text = "ÉQUIPÉ",
			css = BADGE_CSS,
			FontFace = PF.BodyBold,
			TextColor3 = PC.Ink,
			AutomaticSize = Enum.AutomaticSize.XY,
			Size = UDim2.fromOffset(0, 0),
			ZIndex = 3,
			Parent = badge,
		})
	end
	local card = { tile = tile, button = button, stroke = stroke, top = y }
	button.MouseEnter:Connect(function()
		button.Position = UDim2.fromOffset(x, y - HOVER_LIFT)
		if not stroke.Enabled then
			button.BackgroundColor3 = PC.CardHover
		end
	end)
	button.MouseLeave:Connect(function()
		button.Position = UDim2.fromOffset(x, y)
		button.BackgroundColor3 = if stroke.Enabled then PC.TileSelected else PC.Tile
	end)
	button.Activated:Connect(function()
		look(tile)
	end)
	table.insert(cards, card)
end

-- Cette méthode permet de reconstruire la grille du filtre actif (la position de défilement est gardée) lorsque
-- l'emplacement, le filtre, l'inventaire ou la langue change.
local function rebuildGrid()
	for _, child in grid:GetChildren() do
		child:Destroy()
	end
	cards = {}
	local shown = Rules.filter(tiles, filterKey)
	local width = (P.ColumnWidth - (COLUMNS - 1) * CARD_GAP) / COLUMNS
	local equipped = equippedAt(selectedSlot)
	for i, tile in shown do
		local column = (i - 1) % COLUMNS
		local row = (i - 1) // COLUMNS
		buildCard(tile, column * (width + CARD_GAP), HOVER_LIFT + row * (CARD_HEIGHT + CARD_GAP), width, equipped)
	end
	local rows = math.ceil(#shown / COLUMNS)
	local height = HOVER_LIFT + math.max(rows * (CARD_HEIGHT + CARD_GAP) - CARD_GAP, 0)
	grid.Size = UDim2.fromOffset(P.ColumnWidth, height)
	scroller.CanvasSize = UDim2.fromOffset(0, height)
	paintCards()
end

-- Cette méthode permet de peindre le compte du titre (« 10 skins · AWP ») et les compteurs et l'état des filtres
-- lorsque l'emplacement, le filtre ou l'inventaire change.
local function paintCounts()
	local counts = Rules.counts(tiles)
	local slot = slotNames[selectedSlot]
	local equipped = equippedAt(selectedSlot)
	local subject = if slot == InventoryRules.OUTFIT_SLOT or weaponCount > 1
		then Locale.t(SLOT_LABELS[slot] or string.upper(slot))
		elseif equipped and equipped.weapon then weaponName(equipped.weapon)
		else ""
	if slot == InventoryRules.EFFECT_SLOT then
		-- Effets possédés, sans la carte AUCUN
		local owned = counts.all - 1
		Locale.apply(meta, if owned == 1 then "{n} effet de tir" else "{n} effets de tir", { n = owned })
	else
		Locale.apply(meta, if counts.all == 1 then "{n} skin · {weapon}" else "{n} skins · {weapon}", {
			n = counts.all,
			weapon = subject,
		})
	end
	for key, entry in filterButtons do
		local active = key == filterKey
		entry.count.Text = tostring(counts[key] or 0)
		entry.label.TextColor3 = if active then PC.Text else PC.Text2
		entry.bar.Visible = active
	end
end

-- Cette méthode permet de peindre les emplacements (actif en blanc à texte d'encre, skin équipé et son rendu) lorsque
-- l'emplacement actif ou l'équipement change.
local function paintSlots()
	for index, slot in slots do
		local active = index == selectedSlot
		slot.fill.BackgroundColor3 = if active then PC.Text else PC.Card2
		slot.number.TextColor3 = if active then PC.Ink else PC.Text2
		slot.label.TextColor3 = if active then PC.Ink else PC.Text
		slot.sub.TextColor3 = if active then PC.Ink else PC.SubText
		local equipped = equippedAt(index)
		local slotName = slotNames[index]
		local fictive = slotName == InventoryRules.OUTFIT_SLOT or slotName == InventoryRules.EFFECT_SLOT
		local count = if fictive
			then 1
			else #InventoryRules.weaponsForSlot(LocalInventory.owned(), slotName :: InventoryRules.Slot)
		if equipped then
			local item = equipped.skin and InventoryRules.item(equipped.skin)
			local model = if fictive then "" else weaponName(equipped.weapon or "")
			local origin = if slotName == InventoryRules.EFFECT_SLOT then Locale.t(NO_EFFECT) else Locale.t("D'ORIGINE")
			slot.sub.Text = Rules.slotLine(item and item.name or nil, origin, model, count)
			local key = (equipped.weapon or "") .. "|" .. (equipped.skin or "")
			if slot.art.Visible and not slot.arts[key] then
				local holder = UIKit.frame({
					Name = "Art",
					BackgroundTransparency = 1,
					Size = UDim2.fromScale(1, 1),
					Parent = slot.art,
				})
				drawArt(holder, equipped, SLOT_ART.X / SLOT_ART.Y, true, true)
				slot.arts[key] = holder
			end
			for name, holder in slot.arts do
				holder.Visible = name == key
			end
		else
			slot.sub.Text = ""
		end
	end
end

-- Cette méthode permet de tout repeindre à partir de l'inventaire (cartes, compteurs, emplacements, fiche) lorsque
-- l'emplacement, l'inventaire ou la langue change ; une carte regardée qui n'est plus possédée cède la place à l'équipée.
local function refresh()
	-- Écran non affiché : reconstruire la grille (un ViewportFrame par carte) coûtait une saccade en partie, on repeint à l'affichage
	if not screenActive then
		dirty = true
		return
	end
	dirty = false
	tiles = collectTiles(selectedSlot)
	if not selectedTile() then
		selection = equippedAt(selectedSlot)
		if not selectedTile() then
			local first = tiles[1]
			selection = if first then { weapon = first.weapon, skin = first.skin } else nil
		end
	end
	rebuildGrid()
	paintCounts()
	paintSlots()
	paintSheet()
end

-- Cette méthode permet d'ouvrir un emplacement (ses cartes, l'équipé regardé, filtre Tous, grille en haut) lorsque le
-- joueur clique son bouton ou tape sa touche.
local function selectSlot(index: number)
	selectedSlot = index
	filterKey = "all"
	selection = equippedAt(index)
	scroller.CanvasPosition = Vector2.zero
	refresh()
end

-- Cette méthode permet de choisir un filtre de rareté lorsque le joueur le clique ; la grille repart du haut.
local function selectFilter(key: string)
	filterKey = key
	scroller.CanvasPosition = Vector2.zero
	rebuildGrid()
	paintCounts()
end

-- Cette méthode permet de construire le titre « INVENTAIRE » et son compte lorsque la colonne se construit.
local function buildTitle(column: Frame)
	local titleSize = PodiumRules.lineHeight(TITLE_CSS, "display")
	title = UIKit.podiumText({
		Name = "Title",
		Text = "INVENTAIRE",
		css = TITLE_CSS,
		kind = "display",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(0, TITLE_CENTER),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, titleSize),
		Parent = column,
	})
	meta = UIKit.podiumText({
		Name = "Meta",
		Text = "",
		css = META_CSS,
		TextColor3 = PC.Text2,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(0, META_CENTER),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, PodiumRules.lineHeight(META_CSS, "body")),
		Parent = column,
	})
	-- Le compte suit la largeur du titre (langue)
	UIKit.fitWidth(
		UIKit.frame({ Name = "TitleWidth", BackgroundTransparency = 1, Parent = column }),
		title,
		0,
		function(width: number)
			meta.Position = UDim2.fromOffset(width + META_GAP, META_CENTER)
		end
	)
end

-- Cette méthode permet de poser les boutons d'emplacement inclinés (numéro, nom, skin équipé, rendu) lorsque la colonne
-- se construit.
local function buildSlots(column: Frame)
	local count = #slotNames
	local width = (P.ColumnWidth - SLOT_INSET - (count - 1) * SLOT_GAP) / count
	local withArt = count <= SLOTS_WITH_ART
	local artRoom = if withArt then SLOT_ART.X + SLOT_ART_RIGHT else SLOT_PAD
	for index, slotName in slotNames do
		local holder, fill = UIKit.slant({
			Name = "Slot" .. index,
			Color = PC.Card2,
			Position = UDim2.fromOffset(SLOT_INSET + (index - 1) * (width + SLOT_GAP), SLOTS_TOP),
			Size = UDim2.fromOffset(width, SLOT_HEIGHT),
			Parent = column,
		})
		local number = UIKit.podiumText({
			Name = "Number",
			Text = "",
			css = SLOT_NUMBER_CSS,
			kind = "display",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, SLOT_PAD, 0.5, 0),
			Size = UDim2.fromOffset(30, PodiumRules.lineHeight(SLOT_NUMBER_CSS, "display")),
			Parent = holder,
		})
		number.Text = tostring(index)
		local label = UIKit.podiumText({
			Name = "Label",
			Text = SLOT_LABELS[slotName] or string.upper(slotName),
			css = SLOT_LABEL_CSS,
			kind = "display",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, SLOT_TEXT_LEFT, 0.5, -10),
			Size = UDim2.fromOffset(200, PodiumRules.lineHeight(SLOT_LABEL_CSS, "display")),
			Parent = holder,
		})
		local sub = UIKit.podiumText({
			Name = "Sub",
			Text = "",
			css = SLOT_SUB_CSS,
			FontFace = PF.BodyMedium,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, SLOT_TEXT_LEFT, 0.5, 15),
			Size = UDim2.new(1, -(SLOT_TEXT_LEFT + artRoom), 0, PodiumRules.lineHeight(SLOT_SUB_CSS, "body")),
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = holder,
		})
		local art = UIKit.frame({
			Name = "ArtHolder",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -SLOT_ART_RIGHT, 0.5, 0),
			Size = UDim2.fromOffset(SLOT_ART.X, SLOT_ART.Y),
			Visible = withArt,
			Parent = holder,
		})
		local hit = UIKit.create("TextButton", {
			Name = "Hit",
			Text = "",
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			ZIndex = 5,
			Parent = holder,
		})
		hit.Activated:Connect(function()
			selectSlot(index)
		end)
		slots[index] = { fill = fill, number = number, label = label, sub = sub, art = art, arts = {} }
	end
end

-- Cette méthode permet de poser la rangée des filtres (Tous, puis chaque rareté en losanges, avec leur compteur, trait
-- jaune sous l'actif) lorsque la colonne se construit.
local function buildFilters(column: Frame)
	local row = UIKit.frame({
		Name = "Filters",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, FILTERS_TOP),
		Size = UDim2.fromOffset(P.ColumnWidth, FILTER_HEIGHT),
		Parent = column,
	})
	UIKit.frame({
		Name = "Border",
		BackgroundColor3 = PC.Text,
		BackgroundTransparency = 0.92,
		Position = UDim2.fromOffset(0, FILTERS_TOP + FILTER_HEIGHT),
		Size = UDim2.fromOffset(P.ColumnWidth, FILTER_BORDER),
		Parent = column,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, FILTER_GAP),
		Parent = row,
	})
	for order, key in Rules.FILTERS do
		local button = UIKit.create("TextButton", {
			Name = "Filter_" .. key,
			Text = "",
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(2 * FILTER_PAD, FILTER_HEIGHT),
			LayoutOrder = order,
			Parent = row,
		})
		local content = UIKit.frame({
			Name = "Content",
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(FILTER_PAD, 0),
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromScale(0, 1),
			Parent = button,
		})
		UIKit.create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, FILTER_INNER_GAP),
			Parent = content,
		})
		local textSize = PodiumRules.lineHeight(FILTER_CSS, "body")
		local diamonds = nil
		if key ~= "all" then
			local rarity = P.Rarity[key]
			diamonds = UIKit.frame({ Name = "Diamonds", BackgroundTransparency = 1, LayoutOrder = 1, Parent = content })
			UIKit.diamonds(diamonds :: Frame, rarity.diamonds, rarity.text, FILTER_DIAMOND_CSS)
		end
		local label = UIKit.podiumText({
			Name = "Label",
			Text = if key == "all" then "TOUS" else "",
			css = FILTER_CSS,
			FontFace = PF.BodyBold,
			TextColor3 = PC.Text2,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, textSize),
			LayoutOrder = 2,
			Visible = key == "all",
			Parent = content,
		})
		local count = UIKit.podiumText({
			Name = "Count",
			Text = "",
			css = FILTER_CSS,
			TextColor3 = PC.Text2,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, textSize),
			LayoutOrder = 3,
			Parent = content,
		})
		local bar = UIKit.frame({
			Name = "Bar",
			BackgroundColor3 = PC.Signal,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, FILTER_PAD, 1, FILTER_BORDER / 2),
			Size = UDim2.fromOffset(0, FILTER_BAR),
			Visible = false,
			ZIndex = 2,
			Parent = button,
		})
		UIKit.fitWidth(button, content, 2 * FILTER_PAD, function(width: number)
			bar.Size = UDim2.fromOffset(width, FILTER_BAR)
		end)
		button.MouseEnter:Connect(function()
			label.TextColor3 = PC.Text
		end)
		button.MouseLeave:Connect(function()
			label.TextColor3 = if key == filterKey then PC.Text else PC.Text2
		end)
		button.Activated:Connect(function()
			selectFilter(key)
		end)
		filterButtons[key] = { label = label, count = count, bar = bar, diamonds = diamonds }
	end
end

-- Cette méthode permet de poser la grille défilante des cartes lorsque la colonne se construit.
local function buildGrid(column: Frame)
	scroller = UIKit.create("ScrollingFrame", {
		Name = "Grid",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, GRID_TOP - HOVER_LIFT),
		Size = UDim2.new(0, P.ColumnWidth + SCROLL_GAP + SCROLL_BAR, 1, -(GRID_TOP - HOVER_LIFT)),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = SCROLL_BAR,
		ScrollBarImageColor3 = PC.Text,
		ScrollBarImageTransparency = 0.75,
		CanvasSize = UDim2.fromOffset(0, 0),
		Parent = column,
	})
	grid = UIKit.frame({
		Name = "Cards",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(P.ColumnWidth, 0),
		Parent = scroller,
	})
end

-- Cette méthode permet de poser un bouton incliné de la fiche (ÉQUIPÉ en contour, ÉQUIPER en jaune) dont la largeur
-- suit son texte lorsque la fiche se construit ; renvoie la boîte, son remplissage et son texte.
local function sheetButton(
	parent: Frame,
	name: string,
	text: string,
	height: number,
	pad: number,
	css: number,
	primary: boolean
): (Frame, Frame, TextLabel)
	local holder, fill = UIKit.slant({
		Name = name,
		Color = if primary then PC.Signal else PC.Ink,
		Transparency = if primary then 0 else EQUIPPED_FILL,
		Stroke = if primary then nil else { Color = PC.Text, Thickness = 3 },
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.fromScale(1, 1),
		Size = UDim2.fromOffset(2 * pad, height),
		Visible = false,
		Parent = parent,
	})
	local label = UIKit.podiumText({
		Name = "Label",
		Text = text,
		css = css,
		kind = "display",
		TextColor3 = if primary then PC.Ink else PC.Text,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, PodiumRules.lineHeight(css, "display")),
		ZIndex = 2,
		Parent = holder,
	})
	UIKit.fitWidth(holder, label, 2 * pad)
	return holder, fill, label
end

-- Cette méthode permet de construire la fiche du skin regardé (pastille de rareté, nom géant, ÉQUIPÉ / ÉQUIPER) en bas à
-- droite du bloc lorsque l'écran se construit.
local function buildSheet(root: Frame)
	local sheet = UIKit.frame({
		Name = "Sheet",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -SHEET_RIGHT, 1, -SHEET_BOTTOM),
		Size = UDim2.fromOffset(NAME_MAX, 400),
		ZIndex = 3,
		Parent = root,
	})
	chip = UIKit.slant({
		Name = "Chip",
		Color = PC.Ink,
		Transparency = CHIP_TRANSPARENCY,
		AnchorPoint = Vector2.new(1, 1),
		Size = UDim2.fromOffset(2 * CHIP_PAD, CHIP_HEIGHT),
		Parent = sheet,
	})
	local chipContent = UIKit.frame({
		Name = "Content",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		ZIndex = 2,
		Parent = chip,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, CHIP_GAP),
		Parent = chipContent,
	})
	chipDiamonds = UIKit.frame({ Name = "Diamonds", BackgroundTransparency = 1, LayoutOrder = 1, Parent = chipContent })
	chipLabel = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = CHIP_CSS,
		FontFace = PF.BodyBold,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, PodiumRules.lineHeight(CHIP_CSS, "body")),
		LayoutOrder = 2,
		Parent = chipContent,
	})
	UIKit.fitWidth(chip, chipContent, 2 * CHIP_PAD)
	nameBox = UIKit.frame({
		Name = "NameBox",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 1),
		Size = UDim2.fromOffset(NAME_MAX, NAME_CSS * NAME_LINE),
		Parent = sheet,
	})
	-- Ombre portée de la maquette (0 6px 0 noir à 25 %), sous le nom ; lettres en image au-delà de 100 px (#803)
	for _, shadow in { true, false } do
		local label = UIKit.podiumTitle({
			Name = if shadow then "NameShadow" else "Name",
			Text = "",
			css = NAME_CSS,
			kind = "display",
			TextColor3 = if shadow then PC.Ink else PC.Text,
			TextTransparency = if shadow then 0.75 else 0,
			TextXAlignment = Enum.TextXAlignment.Right,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, 0, 0.5, if shadow then NAME_SHADOW else 0),
			Size = UDim2.fromOffset(NAME_MAX, NAME_CSS * NAME_LINE),
			ZIndex = if shadow then 1 else 2,
			Parent = nameBox,
		})
		if shadow then
			nameShadow = label
		else
			nameLabel = label
		end
	end
	equippedBox = sheetButton(sheet, "Equipped", "✓ ÉQUIPÉ", EQUIPPED_HEIGHT, EQUIPPED_PAD, EQUIPPED_CSS, false)
	local equipFill: Frame
	equipBox, equipFill = sheetButton(sheet, "Equip", "ÉQUIPER", EQUIP_HEIGHT, EQUIP_PAD, EQUIP_CSS, true)
	local hit = UIKit.create("TextButton", {
		Name = "Hit",
		Text = "",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 5,
		Parent = equipBox,
	})
	hit.MouseEnter:Connect(function()
		equipFill.BackgroundColor3 = PC.SignalHover
	end)
	hit.MouseLeave:Connect(function()
		equipFill.BackgroundColor3 = PC.Signal
	end)
	hit.Activated:Connect(function()
		local tile = selectedTile()
		if not tile then
			return
		end
		-- Pas d'affichage optimiste : l'écran suit la réponse du serveur (LocalInventory.onChanged)
		if tile.weapon == OUTFIT then
			LocalInventory.equip(InventoryRules.OUTFIT_SLOT :: any, tile.skin or "", nil)
		elseif tile.weapon == EFFECT then
			LocalInventory.equip(InventoryRules.EFFECT_SLOT :: any, tile.skin or InventoryRules.EFFECT_NONE, nil)
		else
			LocalInventory.equip(slotNames[selectedSlot] :: InventoryRules.Slot, tile.weapon, tile.skin)
		end
	end)
end

-- Cette méthode permet de faire défiler la grille d'une rangée par cran de molette lorsque la souris est ailleurs sur
-- l'écran ; sur la grille, la zone défilante s'en charge seule.
local function scrollGrid(direction: number)
	local mouse = UserInputService:GetMouseLocation()
	local origin, size = scroller.AbsolutePosition, scroller.AbsoluteSize
	local inside = mouse.X >= origin.X
		and mouse.X <= origin.X + size.X
		and mouse.Y >= origin.Y
		and mouse.Y <= origin.Y + size.Y
	local canvas = scroller.AbsoluteCanvasSize.Y
	local height = scroller.CanvasSize.Y.Offset
	if inside or direction == 0 or canvas <= 0 or height <= 0 then
		return
	end
	-- CanvasPosition est en pixels écran : le pas suit l'échelle de l'écran (docs/ui.md, « ScrollingFrame sous un UIScale »)
	local step = (CARD_HEIGHT + CARD_GAP) * canvas / height
	local bottom = math.max(0, canvas - scroller.AbsoluteWindowSize.Y)
	scroller.CanvasPosition = Vector2.new(0, math.clamp(scroller.CanvasPosition.Y - direction * step, 0, bottom))
end

-- Cette méthode permet de construire l'écran dans la racine Podium de l'accueil (fond d'encre, grand bloc, rendu, fiche,
-- colonne) lorsque le menu s'initialise ; il suit ensuite l'inventaire et la langue.
function InventoryScreen.build(root: Frame)
	UIKit.frame({
		Name = "Ink",
		BackgroundColor3 = PC.Ink,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 0,
		Parent = root,
	})
	slab = UIKit.podiumSlab(root, P.Rarity.origin.slab)
	heroHolder = UIKit.frame({
		Name = "HeroArt",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(
			HERO_LEFT - HERO_WIDTH * (HERO_GROW - 1) / 2,
			HERO_TOP - HERO_HEIGHT * (HERO_GROW - 1) / 2
		),
		Size = UDim2.new(1, -HERO_LEFT + HERO_WIDTH * (HERO_GROW - 1), 0, HERO_HEIGHT * HERO_GROW),
		Rotation = HERO_ROTATION,
		ZIndex = 2,
		Parent = root,
	})
	buildSheet(root)
	local column = UIKit.frame({
		Name = "Column",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(P.Edge, P.ColumnTop),
		Size = UDim2.new(0, P.ColumnWidth + SCROLL_GAP + SCROLL_BAR, 1, -(P.ColumnTop + COLUMN_BOTTOM)),
		ZIndex = 3,
		Parent = root,
	})
	buildTitle(column)
	buildSlots(column)
	buildFilters(column)
	buildGrid(column)
	selectSlot(1)
	LocalInventory.onChanged(refresh)
	Locale.onChanged(function()
		refresh()
	end)
end

-- Cette méthode permet de changer d'emplacement au clavier (touches réglées par le joueur, 1 et 2 par défaut) ou à la
-- manette (R1 / L1), ou de faire défiler la grille à la molette, lorsque le joueur est sur l'Inventaire.
function InventoryScreen.onInput(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseWheel then
		scrollGrid(math.sign(input.Position.Z))
	elseif input.UserInputType == Enum.UserInputType.Keyboard then
		local index = PlayerSettings.slotForKey(LocalSettings.get().slotKeys, input.KeyCode.Name)
		if index and InventoryRules.SLOTS[index] then
			selectSlot(index)
		end
	elseif input.KeyCode == Enum.KeyCode.ButtonR1 or input.KeyCode == Enum.KeyCode.ButtonL1 then
		-- Manette (#276) : R1 / L1 passent à l'emplacement suivant / précédent, comme la barre d'armes en partie
		local step = if input.KeyCode == Enum.KeyCode.ButtonR1 then 1 else -1
		selectSlot((selectedSlot - 1 + step) % #slotNames + 1)
	end
end

-- Cette méthode permet d'ouvrir l'emplacement d'un item possédé (skin d'une arme, ou effet de tir) et d'en regarder la
-- carte lorsque un autre écran y mène (VOIR L'INVENTAIRE du résultat d'une caisse) ; sans effet pour un item inconnu.
function InventoryScreen.focus(itemId: string)
	local item = InventoryRules.item(itemId)
	if not (item and scroller) then
		return
	end
	local slot, weapon
	if item.type == InventoryRules.Type.EFFECT then
		slot, weapon = InventoryRules.EFFECT_SLOT, EFFECT
	else
		local weaponItem = item.weapon and InventoryRules.item(item.weapon)
		slot, weapon = weaponItem and weaponItem.slot, item.weapon
	end
	local index = slot and table.find(slotNames, slot)
	if not (index and weapon) then
		return
	end
	selectSlot(index)
	if selectedSlot == index then
		look({ weapon = weapon, skin = item.id, rarity = rarityOf(item.id), order = 0 })
	end
end

-- Cette méthode permet de savoir à l'écran s'il est affiché lorsque le menu change de page ou se ferme ; en le
-- ré-affichant, il se repeint une seule fois si l'inventaire, la langue ou la sélection ont changé entre-temps.
function InventoryScreen.setActive(value: boolean)
	screenActive = value
	if value and dirty and scroller then
		refresh()
	end
end

-- Cette méthode permet de remettre l'écran à l'arrivée (SNIPER, équipé regardé, filtre Tous, grille en haut) et de
-- rendre au personnage des autres pages son sniper équipé lorsque le joueur quitte l'Inventaire ou revient au menu.
function InventoryScreen.reset()
	if not scroller then
		return
	end
	local equipped = equippedAt(1)
	-- Déjà à l'arrivée (SNIPER, équipé regardé, filtre Tous) : rien à reconstruire, seule la grille remonte
	local atDefault = selectedSlot == 1
		and filterKey == "all"
		and selection ~= nil
		and equipped ~= nil
		and selection.weapon == equipped.weapon
		and selection.skin == equipped.skin
	if atDefault then
		scroller.CanvasPosition = Vector2.zero
	else
		selectSlot(1)
	end
	local item = equipped and equipped.weapon and InventoryRules.item(equipped.weapon)
	if item and item.tool then
		MenuScene.holdTool(item.tool, equipped and equipped.skin)
	end
end

return InventoryScreen
