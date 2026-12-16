-- Inventaire (#772, étape 2 de la refonte ; docs/ui.md « Inventaire »), page d'arrivée du menu : remplace l'écran
-- d'équipement de l'onglet ARMES (#280, #308). Derrière, le décor de rampes teinté par le skin regardé (MenuDecor) ;
-- devant, le bloc de 1280 x 720 centré (UIKit.menuBlock), cotes de docs/ui/refonte/sources/Inventaire.dc.html.
-- Le décor est celui du menu (MainMenu, #772 étape 3). Colonne de gauche : emplacements 1 Sniper et 2 Couteau (choix actif en os plein) et, sous Couteau, les modèles de
-- couteau possédés. Zone principale : grand rendu de l'arme regardée, son nom, losanges, rareté et arme, ÉQUIPER (ou la
-- coche « ÉQUIPÉ »), puis la grille de cartes (UIKit.skinCard) et ses filtres par rareté. Un clic regarde une carte
-- (anneau, teinte du décor, fondu croisé de l'arme et du nom) ; ÉQUIPER ou un double-clic l'équipe (remote EquipItem,
-- l'écran suit la réponse du serveur). Tenues (#521) et effets (#566) restent masqués (InventoryRules.OUTFITS_ENABLED,
-- EconomyRules.SHOP_ENABLED) : s'ils reviennent, ils s'ajoutent en emplacements 3 et 4 de la colonne (SPEC section 1),
-- pas encore construits. Caisses (tuile, pastille) : à venir avec leur logique (#730, #731).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local InventoryRules = require(Shared:WaitForChild("InventoryRules"))
local Locale = require(Shared:WaitForChild("Locale"))
local PlayerSettings = require(Shared:WaitForChild("PlayerSettings"))
local ShopCatalog = require(Shared:WaitForChild("ShopCatalog"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local WeaponConfig = require(Shared:WaitForChild("WeaponConfig"))
local LocalInventory = require(script.Parent.Parent.systems.inventory.LocalInventory)
local LocalSettings = require(script.Parent.Parent.systems.settings.LocalSettings)
local MenuScene = require(script.Parent.Parent.systems.game.MenuScene)
local HUDRules = require(script.Parent.HUDRules)
local InventoryScreenRules = require(script.Parent.InventoryScreenRules)
local MenuDecor = require(script.Parent.MenuDecor)
local MenuShot = require(script.Parent.MenuShot)
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts
local TS = UITheme.TextSize
local Motion = UITheme.Motion
local Rules = InventoryScreenRules

local InventoryScreen = {}

-- Cotes en px de maquette (bloc de 1280 x 720)
-- stylua: ignore
local L = {
	ColumnX       = 40,   -- colonne de gauche (SPEC section 6)
	ColumnTop     = 96,   -- premier emplacement (sources/Inventaire.dc.html)
	ColumnWidth   = 248,
	ColumnGap     = 12,
	SlotHeight    = 116,
	SlotInset     = 10,   -- marge du numéro, du nom et de la ligne de l'arme
	SlotKey       = 24,   -- boîte du numéro de l'emplacement
	SlotKeyGap    = 8,
	SlotArt       = Vector2.new(166, 49), -- rendu de l'arme équipée, calé à droite (330 / 97, comme les cartes)
	SlotArtRight  = 8,
	SlotArtTop    = 36,
	SlotLine      = 24,   -- ligne « AWP Irezumi », 8 px au-dessus du bas
	SlotLineBottom = 8,
	ModelHeight   = 46,   -- modèle de couteau, sous l'emplacement Couteau
	ModelGap      = 6,
	ModelPadding  = 12,
	ModelArt      = Vector2.new(84, 28),
	MainX         = 328,  -- zone principale
	MainWidth     = 912,
	HeroY         = 84,   -- grand rendu de l'arme regardée, centré dans 912 x 240
	HeroHeight    = 240,
	HeroFit       = 1.08, -- marge de UIKit.weaponSilhouette : cadre agrandi d'autant, l'arme remplit la zone
	HeroKnifeWidth = 610, -- un couteau est moins large que la zone (maquette Inv-Couteau : M9 de 610 px)
	NameY         = 326,  -- nom (Display 72, ligne de 80), puis losanges, rareté et arme (ligne de 28)
	NameHeight    = 80,
	MetaHeight    = 28,
	MetaGap       = 10,
	NameGap       = 16,   -- entre le nom et le bouton ÉQUIPER
	EquippedIcon  = Vector2.new(20, 16),
	EquippedGap   = 10,
	HeadY         = 438,  -- « Skins » et filtres
	HeadHeight    = 34,
	GridY         = 480,
	GridBottomPad = 20,
	CardHeight    = 100,
	CardGap       = 12,
	Columns       = 5,
	ScrollBar     = 4,
	LonelyHeight  = 27,
	ArtFaded      = 0.1,  -- rendu d'un emplacement inactif : opacité 0,9
	KeyRest       = 0.8,  -- boîte du numéro d'un emplacement inactif : os à 0,2
}
local CARD_WIDTH = (L.MainWidth - (L.Columns - 1) * L.CardGap) / L.Columns -- 172,8 : 5 cartes sur 912 px
local SLOT_LABELS = { sniper = "Sniper", knife = "Couteau" }
local KNIFE_SLOT = "knife"

type SlotView = {
	slot: InventoryRules.Slot,
	choice: UIKit.Choice,
	key: Frame,
	line: TextLabel,
	art: Frame,
	artKey: string?,
	viewport: ViewportFrame?,
}
type ModelView = { id: string, choice: UIKit.Choice, art: ViewportFrame }
type InfoLayer = { root: Frame, name: TextLabel, row: Frame, rarity: TextLabel, weapon: TextLabel, diamonds: Frame? }
type CardView = { card: UIKit.SkinCard, entry: InventoryScreenRules.Entry }

local built = false
local pageOpen = true -- page Inventaire ouverte : elle donne la teinte du décor
local decor: MenuDecor.Decor
local slotViews: { SlotView } = {}
local modelList: Frame
local modelViews: { ModelView } = {}
local modelSignature = ""
local heroBox: Frame
local heroViews: { [string]: ViewportFrame } = {}
local heroKey: string? = nil
local infoLayers: { InfoLayer } = {}
local activeLayer = 1
local infoKey: string? = nil
local equipButton: UIKit.Control
local equippedMark: Frame
local head: Frame
local filterBar: UIKit.TabBar? = nil
local filterSignature = ""
local scroller: ScrollingFrame
local grid: Frame
local lonely: TextLabel
local cards: { CardView } = {}
local cardSignature = ""
local lastTap: { key: string, time: number }? = nil

local selectedSlot = 1 -- emplacement actif
local currentModel: string? = nil -- arme montrée de l'emplacement actif (id), choisie dans la liste des modèles
local viewed: string? = nil -- skin regardé (nil : d'origine)
-- Le regard suit l'équipement (arrivée, emplacement choisi, modèle équipé choisi) tant que le joueur n'a pas touché une
-- carte ou un autre modèle : l'équipement du serveur peut arriver après la construction de l'écran
local following = true
local filterId = "all"

-- Cette méthode permet de donner le viewmodel d'une arme (attribut du Tool, sinon son nom) lorsqu'elle est dessinée.
local function viewmodelOf(toolName: string): string
	local folder = ReplicatedStorage:FindFirstChild("Tools")
	local tool = folder and folder:FindFirstChild(toolName)
	local viewmodel = tool and tool:GetAttribute("ViewmodelName")
	return if type(viewmodel) == "string" then viewmodel else toolName
end

-- Cette méthode permet de donner le nom d'une arme (nom de WeaponConfig, sinon nom du Tool espacé) lorsqu'une ligne de
-- l'Inventaire la nomme ; la casse est ensuite réglée par InventoryScreenRules.
local function weaponName(toolName: string): string
	local cfg = WeaponConfig.Weapons[toolName]
	return if cfg and cfg.Name then cfg.Name else HUDRules.weaponLabel(toolName)
end

-- Cette méthode permet de lire l'arme (fiche du catalogue) et le skin équipés d'un emplacement par son rang lorsque
-- l'écran les affiche.
local function equippedAt(index: number): (InventoryRules.Item?, string?)
	local loadout = LocalInventory.equipped()[InventoryRules.SLOTS[index]]
	if not loadout then
		return nil, nil
	end
	return InventoryRules.item(loadout.weapon), loadout.skin
end

-- Cette méthode permet de savoir si un skin (nil : d'origine) de l'arme montrée est celui qui est équipé lorsqu'une
-- carte, le bouton ÉQUIPER ou la coche se peignent.
local function isEquipped(skin: string?): boolean
	local weapon, equippedSkin = equippedAt(selectedSlot)
	return weapon ~= nil and weapon.id == currentModel and equippedSkin == skin
end

-- Cette méthode permet d'échapper un texte posé dans un libellé RichText lorsqu'un nom y est écrit.
local function escape(text: string): string
	local escaped = string.gsub(string.gsub(string.gsub(text, "&", "&amp;"), "<", "&lt;"), ">", "&gt;")
	return escaped
end

-- Cette méthode permet de faire apparaître ou disparaître en fondu (Motion.Color, sans CanvasGroup) les textes et les
-- losanges d'une couche de nom lorsque le skin regardé change ; `instant` pose l'état d'un coup.
local function fadeLayer(layer: InfoLayer, shown: boolean, instant: boolean)
	local target = if shown then 0 else 1
	local function set(inst: Instance, prop: string)
		if instant then
			(inst :: any)[prop] = target
		else
			UIKit.tween(inst, Motion.Color, { [prop] = target })
		end
	end
	for _, label in { layer.name, layer.rarity, layer.weapon } do
		set(label, "TextTransparency")
	end
	if layer.diamonds then
		for _, diamond in layer.diamonds:GetChildren() do
			if diamond:IsA("Frame") then
				set(diamond, "BackgroundTransparency")
			end
		end
	end
end

-- Cette méthode permet de construire une couche du nom de l'arme regardée (nom en Display 72, puis losanges, rareté et
-- arme) lorsque l'écran s'initialise ; deux couches se relaient pour le fondu croisé.
local function buildInfoLayer(parent: Instance, index: number): InfoLayer
	local root = UIKit.frame({
		Name = "Info" .. index,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(L.MainX, L.NameY),
		Size = UDim2.fromOffset(L.MainWidth - UIKit.KIT.ButtonSize.X - L.NameGap, L.NameHeight + L.MetaHeight),
		Parent = parent,
	})
	local name = UIKit.text({
		Name = "Name",
		FontFace = F.Display,
		TextSize = TS.Name,
		TextColor3 = C.Bone,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Size = UDim2.new(1, 0, 0, L.NameHeight),
		Parent = root,
	})
	local row = UIKit.frame({
		Name = "Meta",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, L.NameHeight),
		Size = UDim2.new(1, 0, 0, L.MetaHeight),
		Parent = root,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, L.MetaGap),
		Parent = row,
	})
	local function metaText(textName: string, color: Color3, order: number): TextLabel
		return UIKit.text({
			Name = textName,
			FontFace = F.BodySemi,
			TextSize = TS.Label,
			TextColor3 = color,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, L.MetaHeight),
			LayoutOrder = order,
			Parent = row,
		})
	end
	return {
		root = root,
		name = name,
		row = row,
		rarity = metaText("Rarity", C.Bone, 2),
		weapon = metaText("Weapon", C.TextSoft, 3),
		diamonds = nil,
	}
end

-- Cette méthode permet de remplir une couche de nom (nom, losanges, rareté, arme) lorsqu'elle va apparaître.
local function fillInfoLayer(layer: InfoLayer, nameFr: string, rarity: ShopCatalog.Rarity?, metaFr: string)
	Locale.bind(layer.name, function()
		return Locale.t(nameFr)
	end)
	if layer.diamonds then
		layer.diamonds:Destroy()
		layer.diamonds = nil
	end
	layer.rarity.Visible = rarity ~= nil
	if rarity then
		layer.diamonds = UIKit.rarityDiamonds(layer.row, rarity.id, { LayoutOrder = 1 })
		Locale.apply(layer.rarity, Rules.sentenceCase(rarity.label))
	end
	Locale.apply(layer.weapon, metaFr)
end

-- Cette méthode permet de montrer le nom, la rareté et l'arme du skin regardé en fondu croisé (couche entrante, couche
-- sortante) lorsque le skin ou l'arme montrés changent.
local function showInfo(instant: boolean)
	local weapon = currentModel and InventoryRules.item(currentModel)
	local key = (currentModel or "") .. "|" .. (viewed or "")
	if key == infoKey and not instant then
		return
	end
	infoKey = key
	local nameFr, metaFr, rarity = "", "", nil
	if weapon then
		local toolName = weaponName(weapon.tool or "")
		if Rules.hasCatalogSkins(weapon.id) then
			local skin = viewed and InventoryRules.item(viewed)
			nameFr = if skin and skin.name then skin.name else "D'ORIGINE"
			metaFr = Rules.weaponLabel(toolName)
			rarity = if skin then ShopCatalog.rarityOf(skin) else nil
		else
			-- Arme sans skin au catalogue (Karambit…) : son nom en grand, « D'origine » dessous (maquette Inv-SansSkin)
			nameFr = string.upper(toolName)
			metaFr = "D'origine"
		end
	end
	local incoming = if instant then activeLayer else 3 - activeLayer
	local outgoing = 3 - incoming
	fillInfoLayer(infoLayers[incoming], nameFr, rarity, metaFr)
	if not instant then
		fadeLayer(infoLayers[incoming], false, true)
	end
	fadeLayer(infoLayers[incoming], true, instant)
	fadeLayer(infoLayers[outgoing], false, instant)
	activeLayer = incoming
end

-- Cette méthode permet de montrer le grand rendu de l'arme regardée, habillée de son skin, en fondu croisé avec le
-- précédent (un rendu par viewmodel et par skin, gardé une fois construit) lorsque le skin ou l'arme montrés changent.
local function showHero(instant: boolean)
	local weapon = currentModel and InventoryRules.item(currentModel)
	local viewmodel = weapon and weapon.tool and viewmodelOf(weapon.tool)
	local key = viewmodel and (viewmodel .. "|" .. (viewed or ""))
	if key == heroKey then
		return
	end
	heroKey = key
	if viewmodel and key and not heroViews[key] then
		-- Un cadre par rendu, à la largeur de son arme (sniper : toute la zone, couteau : 610 px), centré dans la zone
		local width = if weapon and weapon.slot == KNIFE_SLOT then L.HeroKnifeWidth else L.MainWidth
		local frame = UIKit.frame({
			Name = "Frame" .. key,
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(width * L.HeroFit, L.HeroHeight * L.HeroFit),
			Parent = heroBox,
		})
		local viewport = UIKit.weaponSilhouette(frame, viewmodel, width / L.HeroHeight, true, viewed)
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

-- Cette méthode permet de montrer ÉQUIPER (bouton principal) ou la coche « ÉQUIPÉ » à sa place lorsque le skin regardé
-- ou l'équipement change.
local function paintEquip()
	local on = isEquipped(viewed)
	equippedMark.Visible = on
	equipButton.Instance.Visible = not on
end

-- Cette méthode permet de marquer la carte regardée (anneau) et l'équipée (étiquette) lorsque le regard ou
-- l'équipement change.
local function paintCards()
	for _, view in cards do
		view.card.setWatched(view.entry.skin == viewed)
		view.card.setTag(if isEquipped(view.entry.skin) then "equipped" else nil)
	end
end

-- Cette méthode permet de peindre tout ce qui suit le skin regardé (rendu, nom, bouton, cartes, teinte du décor)
-- lorsqu'il change.
local function paintView(instant: boolean)
	showHero(instant)
	showInfo(instant)
	paintEquip()
	paintCards()
	-- Teinte du décor du menu : seulement sur la page Inventaire (ailleurs, le sniper équipé la donne, MainMenu)
	if pageOpen then
		decor.setTint(Rules.tint(viewed), instant)
	end
end

-- Cette méthode permet de demander au serveur d'équiper le skin regardé (ou `skin`) de l'arme montrée lorsque le joueur
-- touche ÉQUIPER ou double-clique une carte ; l'écran suit la réponse du serveur (LocalInventory.onChanged).
local function equip(skin: string?)
	local slot = InventoryRules.SLOTS[selectedSlot]
	if not (slot and currentModel) or isEquipped(skin) or MenuShot.isBusy() then
		return
	end
	LocalInventory.equip(slot, currentModel, skin)
end

-- Cette méthode permet de regarder une carte (anneau, rendu, nom, teinte du décor) lorsque le joueur la touche ; deux
-- touches rapprochées sur la même carte l'équipent.
local function onCard(entry: InventoryScreenRules.Entry)
	local key = entry.skin or ""
	local now = os.clock()
	local double = lastTap ~= nil and lastTap.key == key and Rules.isDoubleClick(lastTap.time, now)
	lastTap = if double then nil else { key = key, time = now }
	if viewed ~= entry.skin then
		viewed = entry.skin
		following = false
		paintView(false)
	end
	if double then
		equip(entry.skin)
	end
end

-- Cette méthode permet de placer les cartes qui passent le filtre (5 par ligne, 12 px d'écart), la phrase du couteau
-- sans skin dessous, et la hauteur défilable, lorsque la grille, son ordre ou son filtre changent.
local function layoutCards()
	local entries = {}
	for _, view in cards do
		table.insert(entries, view.entry)
	end
	local slot = InventoryRules.SLOTS[selectedSlot]
	local weapon, equippedSkin = equippedAt(selectedSlot)
	Rules.sort(entries, if weapon and weapon.id == currentModel then equippedSkin else nil)
	local order: { [InventoryScreenRules.Entry]: number } = {}
	local shown = 0
	for _, entry in entries do
		if Rules.matches(entry, filterId) then
			shown += 1
			order[entry] = shown
		end
	end
	for _, view in cards do
		local index = order[view.entry]
		view.card.Instance.Visible = index ~= nil
		if index then
			local column, row = (index - 1) % L.Columns, (index - 1) // L.Columns
			view.card.Instance.Position =
				UDim2.fromOffset(column * (CARD_WIDTH + L.CardGap), row * (L.CardHeight + L.CardGap))
		end
	end
	local rows = math.ceil(shown / L.Columns)
	local height = math.max(0, rows * L.CardHeight + (rows - 1) * L.CardGap) + L.GridBottomPad
	lonely.Visible = slot == KNIFE_SLOT and #cards == 1
	lonely.Position = UDim2.fromOffset(0, height)
	if lonely.Visible then
		height += L.LonelyHeight
	end
	grid.Size = UDim2.fromOffset(L.MainWidth, height)
	scroller.CanvasSize = UDim2.fromOffset(0, height)
end

-- Cette méthode permet de reconstruire les cartes de l'arme montrée (d'origine, puis ses skins possédés) lorsque l'arme
-- ou les skins possédés changent ; sinon les cartes existantes sont gardées.
local function rebuildCards()
	local entries = if currentModel then Rules.entries(LocalInventory.owned(), currentModel) else {}
	local parts = { currentModel or "" }
	for _, entry in entries do
		table.insert(parts, entry.skin or "")
	end
	local signature = table.concat(parts, ",")
	if signature == cardSignature then
		return
	end
	cardSignature = signature
	for _, view in cards do
		view.card.Instance:Destroy()
	end
	table.clear(cards)
	local weapon = currentModel and InventoryRules.item(currentModel)
	local viewmodel = viewmodelOf(weapon and weapon.tool or "")
	for _, entry in entries do
		local item = entry.skin and InventoryRules.item(entry.skin)
		local card = UIKit.skinCard(grid, {
			viewmodel = viewmodel,
			skinId = entry.skin,
			rarity = entry.rarity,
			name = Rules.skinLabel(item and item.name),
			size = Vector2.new(CARD_WIDTH, L.CardHeight),
		}, { Name = "Card_" .. (entry.skin or "origin") })
		card.onActivated(function()
			onCard(entry)
		end)
		table.insert(cards, { card = card, entry = entry })
	end
end

-- Cette méthode permet de poser les filtres (Tous, puis chaque rareté présente avec son nombre) au-dessus de la grille
-- lorsqu'elle compte au moins 5 cartes, et de marquer le filtre actif.
local function paintFilters()
	local entries = {}
	for _, view in cards do
		table.insert(entries, view.entry)
	end
	local filters = Rules.filters(entries)
	local parts = {}
	for _, filter in filters do
		table.insert(parts, filter.id .. ":" .. filter.count)
	end
	local signature = table.concat(parts, ",")
	if signature ~= filterSignature then
		filterSignature = signature
		if filterBar then
			filterBar.Instance:Destroy()
			filterBar = nil
		end
		if #filters > 0 then
			local items: { UIKit.TabItem } = {}
			for _, filter in filters do
				local rarity = if filter.id == "all" then nil else ShopCatalog.rarity(filter.id)
				table.insert(items, {
					id = filter.id,
					label = if rarity then Rules.sentenceCase(rarity.label) else "Tous",
					rarity = if rarity then filter.id else nil,
					count = filter.count,
				})
			end
			local bar = UIKit.filters(head, items, {
				Name = "Filters",
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromScale(1, 0.5),
			})
			bar.onSelect(function(id: string)
				if id ~= filterId then
					filterId = id
					bar.setActive(id)
					scroller.CanvasPosition = Vector2.zero
					layoutCards()
				end
			end)
			filterBar = bar
		end
	end
	if filterBar then
		filterBar.setActive(filterId)
	end
end

-- Cette méthode permet de peindre un emplacement de la colonne (actif en os plein, numéro, rendu de l'arme équipée et
-- ligne « AWP Irezumi ») lorsque l'emplacement actif ou l'équipement change.
local function paintSlot(view: SlotView, index: number)
	local active = index == selectedSlot
	view.choice.setActive(active)
	local ink = if active then C.Ground else C.Bone
	view.key.BackgroundColor3 = if active then C.Ground else C.Bone
	view.key.BackgroundTransparency = if active then 0 else L.KeyRest
	view.line.TextColor3 = ink
	local weapon, skin = equippedAt(index)
	local toolName = weapon and weapon.tool
	local viewmodel = toolName and viewmodelOf(toolName)
	local artKey = viewmodel and (viewmodel .. "|" .. (skin or ""))
	if artKey ~= view.artKey then
		view.artKey = artKey
		if view.viewport then
			view.viewport:Destroy()
			view.viewport = nil
		end
		if viewmodel then
			-- Arme entière dans l'emplacement (retour de l'utilisateur : canon de l'AWP coupé ; gardé sur les cartes)
			local aspect = L.SlotArt.X / L.SlotArt.Y
			view.viewport = UIKit.weaponSilhouette(view.art, viewmodel, aspect, true, skin, true, true)
			UIKit.addEnvironmentSky(view.viewport :: ViewportFrame)
		end
	end
	if view.viewport then
		view.viewport.ImageTransparency = if active then 0 else L.ArtFaded
	end
	if not toolName then
		view.line.Text = ""
		return
	end
	local skinItem = skin and InventoryRules.item(skin)
	Locale.bind(view.line, function()
		local short = Locale.t(Rules.shortWeapon(weaponName(toolName)))
		local skinText = if skinItem then Rules.skinLabel(skinItem.name) else Locale.t("d'origine")
		return string.format("%s <b>%s</b>", escape(short), escape(skinText))
	end)
end

-- Cette méthode permet de construire un emplacement de la colonne (choix de 248 x 116 : numéro en boîte, nom, rendu de
-- l'arme équipée, ligne de l'arme) lorsque l'écran s'initialise ; le toucher rend l'emplacement actif.
local function buildSlot(parent: Instance, index: number, slot: InventoryRules.Slot, onPick: () -> ()): SlotView
	local choice = UIKit.choice(parent, SLOT_LABELS[slot] or slot, {
		Name = "Slot_" .. slot,
		Size = UDim2.fromOffset(L.ColumnWidth, L.SlotHeight),
		LayoutOrder = 2 * index,
	})
	local button = choice.Instance
	local labelX = L.SlotInset + L.SlotKey + L.SlotKeyGap
	choice.Label.TextSize = TS.Detail
	choice.Label.Position = UDim2.fromOffset(labelX, L.SlotInset)
	choice.Label.Size = UDim2.new(1, -labelX - L.SlotInset, 0, L.SlotKey)
	local key = UIKit.frame({
		Name = "Key",
		BackgroundColor3 = C.Bone,
		BackgroundTransparency = L.KeyRest,
		Position = UDim2.fromOffset(L.SlotInset, L.SlotInset),
		Size = UDim2.fromOffset(L.SlotKey, L.SlotKey),
		Parent = button,
	})
	UIKit.text({
		Name = "Number",
		Text = tostring(index),
		FontFace = F.BodyBold,
		TextSize = TS.Detail,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
		Parent = key,
	})
	local art = UIKit.frame({
		Name = "Art",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -L.SlotArtRight, 0, L.SlotArtTop),
		Size = UDim2.fromOffset(L.SlotArt.X, L.SlotArt.Y),
		Parent = button,
	})
	local line = UIKit.text({
		Name = "Weapon",
		FontFace = F.BodySemi,
		TextSize = TS.Label,
		TextColor3 = C.Bone,
		RichText = true,
		TextTruncate = Enum.TextTruncate.AtEnd,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, L.SlotInset, 1, -L.SlotLineBottom),
		Size = UDim2.new(1, -2 * L.SlotInset, 0, L.SlotLine),
		Parent = button,
	})
	choice.onActivated(onPick)
	return { slot = slot, choice = choice, key = key, line = line, art = art, artKey = nil, viewport = nil }
end

-- Cette méthode permet de marquer le modèle de couteau montré (aplat os, silhouette Ground) dans la liste sous
-- l'emplacement lorsque le modèle ou l'emplacement change.
local function paintModels()
	modelList.Visible = InventoryRules.SLOTS[selectedSlot] == KNIFE_SLOT and #modelViews > 0
	for _, view in modelViews do
		local active = view.id == currentModel
		view.choice.setActive(active)
		view.art.ImageColor3 = if active then C.Ground else C.Bone
	end
end

local selectModel: (weaponId: string) -> ()

-- Cette méthode permet de reconstruire la liste des modèles de couteau possédés (choix de 248 x 46 : nom, silhouette
-- plate) lorsque les armes possédées changent.
local function rebuildModels()
	local models = Rules.models(LocalInventory.owned(), KNIFE_SLOT)
	local ids = {}
	for _, item in models do
		table.insert(ids, item.id)
	end
	local signature = table.concat(ids, ",")
	if signature == modelSignature then
		return
	end
	modelSignature = signature
	for _, view in modelViews do
		view.choice.Instance:Destroy()
	end
	table.clear(modelViews)
	for order, item in models do
		local toolName = item.tool or ""
		local choice = UIKit.choice(modelList, Rules.weaponLabel(weaponName(toolName)), {
			Name = "Model_" .. toolName,
			Size = UDim2.fromOffset(L.ColumnWidth, L.ModelHeight),
			LayoutOrder = order,
		})
		choice.Label.FontFace = F.BodySemi
		choice.Label.TextSize = TS.Detail
		choice.Label.Position = UDim2.fromOffset(L.ModelPadding, 0)
		choice.Label.Size = UDim2.new(1, -2 * L.ModelPadding - L.ModelArt.X - L.ModelGap, 1, 0)
		local holder = UIKit.frame({
			Name = "Art",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -L.ModelPadding, 0.5, 0),
			Size = UDim2.fromOffset(L.ModelArt.X, L.ModelArt.Y),
			Parent = choice.Instance,
		})
		local art = UIKit.weaponSilhouette(holder, viewmodelOf(toolName), L.ModelArt.X / L.ModelArt.Y)
		UIKit.addEnvironmentSky(art)
		local id = item.id
		choice.onActivated(function()
			selectModel(id)
		end)
		table.insert(modelViews, { id = id, choice = choice, art = art })
	end
end

-- Cette méthode permet de tout repeindre (colonne, grille, filtres, arme regardée) lorsque l'emplacement, le modèle ou
-- l'inventaire changent.
local function paintAll(instant: boolean)
	for index, view in slotViews do
		paintSlot(view, index)
	end
	rebuildModels()
	paintModels()
	rebuildCards()
	paintFilters()
	layoutCards()
	paintView(instant)
end

-- Cette méthode permet de montrer un modèle de couteau (son skin équipé s'il est équipé, sinon sa carte d'origine,
-- filtre « Tous ») lorsque le joueur le touche dans la liste sous l'emplacement.
selectModel = function(weaponId: string)
	if weaponId == currentModel then
		return
	end
	currentModel = weaponId
	local weapon, skin = equippedAt(selectedSlot)
	following = weapon ~= nil and weapon.id == weaponId
	viewed = if following then skin else nil
	filterId = "all"
	scroller.CanvasPosition = Vector2.zero
	paintAll(false)
end

-- Cette méthode permet de rendre un emplacement actif (son arme équipée et son skin regardés, filtre « Tous », grille
-- en haut) lorsque le joueur le touche ou tape sa touche, ou que la page revient à son état d'arrivée (`instant`).
local function selectSlot(index: number, instant: boolean?)
	if not InventoryRules.SLOTS[index] then
		return
	end
	selectedSlot = index
	local weapon, skin = equippedAt(index)
	currentModel = weapon and weapon.id
	viewed = skin
	following = true
	filterId = "all"
	scroller.CanvasPosition = Vector2.zero
	paintAll(instant == true)
end

-- Cette méthode permet de mettre dans les mains du personnage du menu le sniper équipé lorsque l'Inventaire s'ouvre,
-- se referme ou que l'équipement change : les autres pages le montrent ainsi (le décor le cache sur l'Inventaire).
local function holdEquipped()
	local weapon, skin = equippedAt(1)
	if weapon and weapon.tool then
		MenuScene.holdTool(weapon.tool, skin)
	end
end

-- Cette méthode permet de suivre la réponse du serveur (inventaire ou équipement changés) lorsque les attributs
-- arrivent : le regard suit l'équipement tant que le joueur n'a rien touché, sinon modèle et skin regardés sont gardés
-- s'ils sont encore possédés.
local function onInventoryChanged()
	local owned = LocalInventory.owned()
	local weapon, skin = equippedAt(selectedSlot)
	if following or (currentModel and not owned[currentModel]) then
		currentModel = weapon and weapon.id
		viewed = skin
		following = true
	elseif viewed and not owned[viewed] then
		viewed = nil
	end
	paintAll(false)
	holdEquipped()
end

-- Cette méthode permet de construire la colonne de gauche (emplacements, puis modèles de couteau sous Couteau)
-- lorsque l'écran s'initialise.
local function buildColumn(block: Frame)
	local column = UIKit.frame({
		Name = "Column",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(L.ColumnX, L.ColumnTop),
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
	local knifeIndex = 0
	for index, slot in InventoryRules.SLOTS do
		slotViews[index] = buildSlot(column, index, slot, function()
			if index ~= selectedSlot then
				selectSlot(index)
			end
		end)
		if slot == KNIFE_SLOT then
			knifeIndex = index
		end
	end
	modelList = UIKit.frame({
		Name = "Models",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(L.ColumnWidth, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 2 * knifeIndex + 1,
		Visible = false,
		Parent = column,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, L.ModelGap),
		Parent = modelList,
	})
end

-- Cette méthode permet de construire la zone de l'arme regardée (grand rendu, deux couches de nom, ÉQUIPER et coche
-- « ÉQUIPÉ ») lorsque l'écran s'initialise.
local function buildHero(block: Frame)
	heroBox = UIKit.frame({
		Name = "Hero",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(L.MainX + L.MainWidth / 2, L.HeroY + L.HeroHeight / 2),
		Size = UDim2.fromOffset(L.MainWidth * L.HeroFit, L.HeroHeight * L.HeroFit),
		Parent = block,
	})
	for index = 1, 2 do
		infoLayers[index] = buildInfoLayer(block, index)
	end
	local buttonSize = UIKit.KIT.ButtonSize
	local bottom = L.NameY + L.NameHeight + L.MetaHeight -- bouton calé sur le bas du nom (maquette : flex-end)
	local position = UDim2.fromOffset(L.MainX + L.MainWidth - buttonSize.X, bottom - buttonSize.Y)
	equipButton = UIKit.primaryButton(block, "ÉQUIPER", { Name = "Equip", Position = position })
	equipButton.onActivated(function()
		equip(viewed)
	end)
	equippedMark = UIKit.frame({
		Name = "Equipped",
		BackgroundTransparency = 1,
		Position = position,
		Size = UDim2.fromOffset(buttonSize.X, buttonSize.Y),
		Visible = false,
		Parent = block,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, L.EquippedGap),
		Parent = equippedMark,
	})
	-- Coche de la maquette (viewBox 12 x 10 tracée en 20 x 16, trait de 2 unités)
	local icon = UIKit.frame({
		Name = "Check",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(L.EquippedIcon.X, L.EquippedIcon.Y),
		LayoutOrder = 1,
		Parent = equippedMark,
	})
	local sx, sy = L.EquippedIcon.X / 12, L.EquippedIcon.Y / 10
	UIKit.line(icon, 1 * sx, 5 * sy, 4.5 * sx, 8.5 * sy, 2 * sy, C.Bone)
	UIKit.line(icon, 4.5 * sx, 8.5 * sy, 11 * sx, 1 * sy, 2 * sy, C.Bone)
	UIKit.text({
		Name = "Label",
		Text = "ÉQUIPÉ",
		FontFace = F.Display,
		TextSize = TS.Button,
		TextColor3 = C.Bone,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, buttonSize.Y),
		LayoutOrder = 2,
		Parent = equippedMark,
	})
end

-- Cette méthode permet de construire l'en-tête de la grille (« Skins », place des filtres) et la grille défilante
-- (cartes, phrase du couteau sans skin) lorsque l'écran s'initialise.
local function buildGrid(block: Frame)
	head = UIKit.frame({
		Name = "GridHead",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(L.MainX, L.HeadY),
		Size = UDim2.fromOffset(L.MainWidth, L.HeadHeight),
		Parent = block,
	})
	UIKit.text({
		Name = "Title",
		Text = "Skins",
		FontFace = F.BodyBold,
		TextSize = TS.Label,
		TextColor3 = C.Bone,
		Size = UDim2.new(0, 200, 1, 0),
		Parent = head,
	})
	local blockHeight = UITheme.Layout.ReferenceHeight
	scroller = UIKit.create("ScrollingFrame", {
		Name = "Grid",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(L.MainX, L.GridY),
		Size = UDim2.fromOffset(L.MainWidth + L.CardGap, blockHeight - L.GridY),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = L.ScrollBar,
		ScrollBarImageColor3 = C.Bone,
		CanvasSize = UDim2.fromOffset(0, 0),
		Parent = block,
	})
	grid = UIKit.frame({
		Name = "Cards",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(L.MainWidth, 0),
		Parent = scroller,
	})
	lonely = UIKit.text({
		Name = "NoOtherSkin",
		Text = "Pas encore d'autre skin pour ce couteau.",
		FontFace = F.Body,
		TextSize = TS.Label,
		TextColor3 = C.TextSoft,
		Size = UDim2.fromOffset(L.MainWidth, L.LonelyHeight),
		Visible = false,
		Parent = grid,
	})
end

-- Cette méthode permet de construire l'Inventaire (bloc centré) dans `parent`, un cadre plein écran sans échelle, devant
-- le décor teinté du menu (`sharedDecor`, MainMenu : il ne bouge pas d'une page à l'autre), lorsque le menu s'initialise ;
-- il suit ensuite chaque changement d'inventaire. Renvoie le bloc, que le menu fait entrer et sortir en fondu.
function InventoryScreen.build(parent: Instance, sharedDecor: MenuDecor.Decor): UIKit.MenuBlock
	decor = sharedDecor
	local page = UIKit.menuBlock(parent)
	page.onLayout(decor.place)
	buildColumn(page.block)
	buildHero(page.block)
	buildGrid(page.block)
	built = true
	selectSlot(1, true)
	holdEquipped()
	LocalInventory.onChanged(onInventoryChanged)
	return page
end

-- Cette méthode permet de changer d'emplacement actif au clavier (touches des emplacements réglées par le joueur, 1 et 2
-- par défaut) ou à la manette (R1 / L1 : suivant / précédent) lorsque le joueur est sur l'Inventaire.
function InventoryScreen.onInput(input: InputObject)
	if not built then
		return
	end
	if input.UserInputType == Enum.UserInputType.Keyboard then
		local index = PlayerSettings.slotForKey(LocalSettings.get().slotKeys, input.KeyCode.Name)
		if index and InventoryRules.SLOTS[index] and index ~= selectedSlot then
			selectSlot(index)
		end
	elseif input.KeyCode == Enum.KeyCode.ButtonR1 or input.KeyCode == Enum.KeyCode.ButtonL1 then
		local step = if input.KeyCode == Enum.KeyCode.ButtonR1 then 1 else -1
		selectSlot((selectedSlot - 1 + step) % #InventoryRules.SLOTS + 1)
	end
end

-- Cette méthode permet de dire à l'Inventaire s'il est la page ouverte lorsque le menu change de page : ouvert, il
-- reprend la teinte du décor (skin regardé).
function InventoryScreen.setActive(value: boolean)
	pageOpen = value
	if value and built then
		decor.setTint(Rules.tint(viewed))
	end
end

-- Cette méthode permet de remettre l'Inventaire à l'arrivée (Sniper actif, skin équipé regardé, filtre « Tous », grille
-- en haut) lorsque le joueur le quitte ou revient au menu ; le personnage du menu reprend le sniper équipé.
function InventoryScreen.reset()
	if not built then
		return
	end
	lastTap = nil
	selectSlot(1, true)
	holdEquipped()
end

return InventoryScreen
