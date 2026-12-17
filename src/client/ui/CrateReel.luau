-- Ouverture d'une caisse de la refonte (#772, étape 7 ; SPEC section 7.1, docs/ui.md « Shop et ouverture ») : une bande
-- plate qui défile, à la place de la scène 3D (CrateOpening, ShopScene : plus chargés). Écran à part, au-dessus de la
-- barre du menu (maquette `Ouverture.png` : ni onglets ni solde), avec son propre décor (MenuDecor) : teinte neutre et
-- voile à 0,55 pendant le défilement ; caisse de 150 x 102 et son nom ; bande de 40 cartes (220 x 168, pas de 232, 8
-- cadres recyclés, CrateReelRules) dont le gagnant est la 35e ; repère central ; PASSER. 5,2 s en Quint Out, arrêt au
-- hasard à ± 0,35 carte, 0,7 s de pause, puis le résultat : décor teinté par la rareté gagnée, arme en grand, « Nouveau
-- skin » ou « Déjà possédé » et le remboursement, nom en 88 px, rareté et arme, ÉQUIPER (puis la coche « ÉQUIPÉ ») et
-- CONTINUER. Le skin vient toujours du serveur ; la bande ne fait que le montrer. Mouvement réduit : le résultat
-- directement. Coût : les rendus des cartes sont construits avant le défilement, un par cadre et par skin, et seuls les
-- huit cadres sont posés à chaque image.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local InventoryRules = require(Shared:WaitForChild("InventoryRules"))
local Locale = require(Shared:WaitForChild("Locale"))
local RarityTints = require(Shared:WaitForChild("RarityTints"))
local ShopCatalog = require(Shared:WaitForChild("ShopCatalog"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local WalletRules = require(Shared:WaitForChild("WalletRules"))
local WeaponConfig = require(Shared:WaitForChild("WeaponConfig"))
local LocalInventory = require(script.Parent.Parent.systems.inventory.LocalInventory)
local CrateReelRules = require(script.Parent.CrateReelRules)
local HUDRules = require(script.Parent.HUDRules)
local InventoryScreenRules = require(script.Parent.InventoryScreenRules)
local LobbyScreenRules = require(script.Parent.LobbyScreenRules)
local MenuDecor = require(script.Parent.MenuDecor)
local ShopScreenRules = require(script.Parent.ShopScreenRules)
local UIKit = require(script.Parent.UIKit)
local UIKitRules = require(script.Parent.UIKitRules)

local C = UITheme.Colors
local F = UITheme.Fonts
local TS = UITheme.TextSize
local Motion = UITheme.Motion
local css = UITheme.css
local Rules = CrateReelRules

local CrateReel = {}

-- Cotes en px de maquette (bloc de 1280 x 720, sources/Ouverture.dc.html)
-- stylua: ignore
local L = {
	SpinVeil     = 0.55, -- voile Veil pendant le défilement
	CrateY       = 96,   -- caisse de 150 x 102, nom Display 40 (ligne de 52) dessous
	CrateSize    = Vector2.new(150, 102),
	CrateName    = 52,
	StripY       = 280,  -- bande : 196 px de haut, Veil à 0,8, filets os à 0,25 en haut et en bas
	StripHeight  = 196,
	StripOpacity = 0.8,
	CardsY       = 14,
	CardHeight   = 168,
	CardArt      = Vector2.new(208, 61), -- rendu de l'arme : 6 px du bord, 46 du haut (330 / 97, comme les cartes)
	CardArtX     = 6,
	CardArtY     = 46,
	CardInset    = 12,
	CardName     = 22,
	EdgeWidth    = 260,  -- dégradés de bord : Veil 0,9 vers 0
	EdgeOpacity  = 0.9,
	MarkerX      = 638,  -- repère : 4 x 220 à y = 268, cerné de 2 px Veil à 0,7, triangles de 28 x 18 aux bouts
	MarkerY      = 268,
	MarkerSize   = Vector2.new(4, 220),
	MarkerRing   = 2,
	Triangle     = Vector2.new(28, 18),
	TriangleTopY = 258,
	TriangleBottomY = 480,
	SkipY        = 548,
	ShadeFrom    = 250,  -- résultat : Veil de 0 à 250 px jusqu'à 0,8 à 560 px
	ShadeTo      = 560,
	ShadeOpacity = 0.8,
	HeroY        = 84,   -- arme en grand : centrée dans 1280 x 290 ; AWP 1060 px, M9 690 px
	HeroHeight   = 290,
	HeroSniper   = 1060,
	HeroKnife    = 690,
	HeroFit      = 1.08,
	ResultY      = 396,  -- étiquette (36), nom (96), rareté et arme (28), 8 px d'écart ; boutons 20 px plus bas
	TagRow       = 36,
	TagHeight    = 32,
	TagPad       = 12,
	ResultGap    = 8,
	NameHeight   = 96,
	MetaHeight   = 28,
	ButtonsGap   = 20,
	ButtonGap    = 16,
	RefundIcon   = 30,
	EquippedIcon = Vector2.new(20, 16),
}
local NAME_SCALE = 88 * UITheme.CssText / TS.NameHero -- 88 px CSS = 131 voulus, TextSize plafonné à 100 : UIScale
-- (docs/ui.md ; `css(88)` est déjà plafonné à 100 et donnait 1)
local KNIFE_SLOT = "knife"
local DEBUG_TIME_ATTRIBUTE = "DebugCrateOpeningTime" -- Studio : fige le défilement au temps donné (captures)
local NEUTRAL_TEXT = "Achat écrit" -- achat rejoué au verdict inconnu (#400) : ni « Nouveau skin » ni « Déjà possédé »

export type Options = {
	crate: ShopCatalog.Crate,
	skin: string,
	added: boolean?, -- nil : achat rejoué (#400)
	refund: number, -- dollars rendus pour un doublon (0 : ouverture de test ou nouveau skin)
	onClosed: (() -> ())?,
}

type Slot = {
	frame: Frame,
	art: Frame,
	views: { [string]: ViewportFrame },
	shown: ViewportFrame?,
	diamonds: Frame?,
	name: TextLabel,
	card: number?,
}

local gui: ScreenGui
local holder: ScrollingFrame
local decor: MenuDecor.Decor
local spinVeil: Frame
local spinGroup: Frame
local crateImage: ImageLabel
local crateName: TextLabel
local slots: { Slot } = {}
local resultGroup: Frame
local heroBox: Frame
local heroViews: { [string]: ViewportFrame } = {}
local tag: TextLabel
local refundRow: Frame
local refundLabel: TextLabel
local nameLabel: TextLabel
local metaRow: Frame
local metaParts: { Instance } = {}
local equipButton: UIKit.Control
local equippedMark: Frame
local open = false
local current: Options? = nil
local strip: { string } = {}
local rows: { [string]: ShopCatalog.Row } = {}
local stop = CrateReelRules.WINNER
local started = 0
local stepper: RBXScriptConnection? = nil
local token = 0 -- numéro de l'ouverture affichée : un délai d'une ouverture passée n'agit plus
local cachedWeapon: string? = nil -- arme dont les rendus des cadres sont gardés

-- Cette méthode permet de donner le viewmodel d'une arme (attribut du Tool, sinon son nom) lorsqu'elle est dessinée.
local function viewmodelOf(toolName: string): string
	local folder = ReplicatedStorage:FindFirstChild("Tools")
	local tool = folder and folder:FindFirstChild(toolName)
	local viewmodel = tool and tool:GetAttribute("ViewmodelName")
	return if type(viewmodel) == "string" then viewmodel else toolName
end

-- Cette méthode permet de nommer l'arme d'une caisse (« AWP », « M9 Bayonet ») lorsque la ligne du résultat l'écrit.
local function weaponLabel(crate: ShopCatalog.Crate): string
	local item = InventoryRules.item(crate.weapon)
	local tool = item and item.tool or ""
	local cfg = WeaponConfig.Weapons[tool]
	return InventoryScreenRules.weaponLabel(if cfg and cfg.Name then cfg.Name else HUDRules.weaponLabel(tool))
end

-- Cette méthode permet de lire l'emplacement de l'arme d'une caisse (sniper, couteau) lorsque le résultat propose de
-- l'équiper.
local function slotOfCrate(crate: ShopCatalog.Crate): InventoryRules.Slot?
	local item = InventoryRules.item(crate.weapon)
	return item and item.slot
end

-- Cette méthode permet de savoir si le skin gagné est équipé lorsque le résultat peint ÉQUIPER ou la coche.
local function isEquipped(options: Options): boolean
	local slot = slotOfCrate(options.crate)
	local loadout = slot and LocalInventory.equipped()[slot]
	return loadout ~= nil and loadout.weapon == options.crate.weapon and loadout.skin == options.skin
end

-- Cette méthode permet de dessiner un triangle os plein (28 x 18) par bandes d'un pixel lorsque le repère de la bande
-- est construit : pointe en bas (`down`) au-dessus de la bande, en haut au-dessous.
local function triangle(parent: Instance, y: number, down: boolean)
	local box = UIKit.frame({
		Name = if down then "TriangleTop" else "TriangleBottom",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(L.MarkerX + L.MarkerSize.X / 2 - L.Triangle.X / 2, y),
		Size = UDim2.fromOffset(L.Triangle.X, L.Triangle.Y),
		ZIndex = 6,
		Parent = parent,
	})
	for row = 0, L.Triangle.Y - 1 do
		local fraction = if down then 1 - row / L.Triangle.Y else (row + 1) / L.Triangle.Y
		local width = math.max(1, math.round(L.Triangle.X * fraction))
		UIKit.frame({
			Name = "Row" .. row,
			BackgroundColor3 = C.Bone,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, row),
			Size = UDim2.fromOffset(width, 1),
			ZIndex = 6,
			Parent = box,
		})
	end
end

-- Cette méthode permet de construire un cadre recyclé de la bande (fond de rareté, losanges, rendu, nom) lorsque
-- l'écran s'initialise ; son contenu change avec la carte qu'il montre.
local function buildSlot(parent: Instance, index: number): Slot
	local frame = UIKit.frame({
		Name = "Card" .. index,
		BackgroundColor3 = C.CardCommon,
		Size = UDim2.fromOffset(Rules.CARD_WIDTH, L.CardHeight),
		Position = UDim2.fromOffset(-1000, L.CardsY),
		ClipsDescendants = true,
		Parent = parent,
	})
	local art = UIKit.frame({
		Name = "Art",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(L.CardArtX, L.CardArtY),
		Size = UDim2.fromOffset(L.CardArt.X, L.CardArt.Y),
		Parent = frame,
	})
	local name = UIKit.text({
		Name = "SkinName",
		FontFace = F.BodySemi,
		TextSize = TS.Label,
		TextColor3 = C.Bone,
		TextTruncate = Enum.TextTruncate.AtEnd,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, L.CardInset, 1, -L.CardInset),
		Size = UDim2.new(1, -2 * L.CardInset, 0, L.CardName),
		ZIndex = 3,
		Parent = frame,
	})
	return { frame = frame, art = art, views = {}, shown = nil, diamonds = nil, name = name, card = nil }
end

-- Cette méthode permet de donner (en le construisant une fois) le rendu d'un skin dans un cadre recyclé lorsque la bande
-- se prépare ; caché tant que le cadre ne montre pas ce skin.
local function slotView(slot: Slot, skin: string): ViewportFrame
	local view = slot.views[skin]
	if view then
		return view
	end
	local row = rows[skin]
	local holderFrame = UIKit.frame({
		Name = "View_" .. skin,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		Parent = slot.art,
	})
	view = UIKit.weaponSilhouette(
		holderFrame,
		viewmodelOf(row and row.viewmodel or ""),
		L.CardArt.X / L.CardArt.Y,
		true,
		skin,
		true
	)
	slot.views[skin] = view
	return view
end

-- Cette méthode permet de montrer la carte `index` de la bande dans son cadre recyclé (fond, losanges, rendu, nom)
-- lorsque ce cadre passe à une nouvelle carte.
local function dressSlot(slot: Slot, index: number)
	slot.card = index
	local skin = strip[index]
	local row = rows[skin]
	local rarity = row and row.rarity.id
	slot.frame.BackgroundColor3 = UIKitRules.cardBackground(rarity)
	if slot.diamonds then
		slot.diamonds:Destroy()
	end
	slot.diamonds = UIKit.rarityDiamonds(slot.frame, rarity, {
		Position = UDim2.fromOffset(L.CardInset, L.CardInset),
		ZIndex = 3,
	})
	slot.name.Text = InventoryScreenRules.skinLabel(row and row.name)
	local view = slotView(slot, skin)
	if slot.shown ~= view then
		if slot.shown and slot.shown.Parent then
			(slot.shown.Parent :: GuiObject).Visible = false
		end
		if view.Parent then
			(view.Parent :: GuiObject).Visible = true
		end
		slot.shown = view
	end
end

-- Cette méthode permet de poser la bande quand la carte `at` est au centre (huit cadres, CrateReelRules.visible)
-- lorsque le défilement avance ou qu'une capture le fige.
local function layoutStrip(at: number)
	for _, index in Rules.visible(at) do
		local slot = slots[Rules.slotOf(index)]
		if slot.card ~= index then
			dressSlot(slot, index)
		end
		slot.frame.Position = UDim2.fromOffset(math.round(Rules.cardX(index, at)), L.CardsY)
	end
end

-- Cette méthode permet de construire le défilement (voile, caisse et nom, bande, dégradés de bord, repère, PASSER)
-- lorsque l'écran s'initialise.
local function buildSpin(block: Frame)
	spinGroup = UIKit.frame({
		Name = "Spin",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Parent = block,
	})
	crateImage = UIKit.create("ImageLabel", {
		Name = "Crate",
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromOffset(Rules.CENTER, L.CrateY),
		Size = UDim2.fromOffset(L.CrateSize.X, L.CrateSize.Y),
		Parent = spinGroup,
	})
	crateName = UIKit.text({
		Name = "CrateName",
		FontFace = F.Display,
		TextSize = css(40),
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, L.CrateY + L.CrateSize.Y),
		Size = UDim2.fromOffset(UITheme.Layout.ReferenceWidth, L.CrateName),
		Parent = spinGroup,
	})
	-- Fond de la bande : prolongé hors du bloc (écran plus large que 16:9), les cartes restent dans le bloc
	local band = UIKit.frame({
		Name = "Band",
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = 1 - L.StripOpacity,
		Position = UDim2.fromOffset(-2000, L.StripY),
		Size = UDim2.fromOffset(UITheme.Layout.ReferenceWidth + 4000, L.StripHeight),
		Parent = spinGroup,
	})
	for _, y in { 0, L.StripHeight - 1 } do
		UIKit.frame({
			Name = "Rule",
			BackgroundColor3 = C.Bone,
			BackgroundTransparency = 0.75,
			Position = UDim2.fromOffset(0, y),
			Size = UDim2.new(1, 0, 0, 1),
			ZIndex = 2,
			Parent = band,
		})
	end
	local cards = UIKit.frame({
		Name = "Cards",
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Position = UDim2.fromOffset(0, L.StripY),
		Size = UDim2.fromOffset(UITheme.Layout.ReferenceWidth, L.StripHeight),
		ZIndex = 2,
		Parent = spinGroup,
	})
	for index = 1, Rules.SLOTS do
		slots[index] = buildSlot(cards, index)
	end
	for _, left in { true, false } do
		local edge = UIKit.frame({
			Name = if left then "EdgeLeft" else "EdgeRight",
			BackgroundColor3 = C.Veil,
			AnchorPoint = Vector2.new(if left then 0 else 1, 0),
			Position = UDim2.fromScale(if left then 0 else 1, 0),
			Size = UDim2.fromOffset(L.EdgeWidth, L.StripHeight),
			ZIndex = 4,
			Parent = cards,
		})
		UIKit.create("UIGradient", {
			Rotation = if left then 0 else 180,
			Transparency = NumberSequence.new(1 - L.EdgeOpacity, 1),
			Parent = edge,
		})
	end
	UIKit.frame({
		Name = "MarkerRing",
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = 0.3,
		Position = UDim2.fromOffset(L.MarkerX - L.MarkerRing, L.MarkerY - L.MarkerRing),
		Size = UDim2.fromOffset(L.MarkerSize.X + 2 * L.MarkerRing, L.MarkerSize.Y + 2 * L.MarkerRing),
		ZIndex = 5,
		Parent = spinGroup,
	})
	UIKit.frame({
		Name = "Marker",
		BackgroundColor3 = C.Bone,
		Position = UDim2.fromOffset(L.MarkerX, L.MarkerY),
		Size = UDim2.fromOffset(L.MarkerSize.X, L.MarkerSize.Y),
		ZIndex = 6,
		Parent = spinGroup,
	})
	triangle(spinGroup, L.TriangleTopY, true)
	triangle(spinGroup, L.TriangleBottomY, false)
	local skip = UIKit.secondaryButton(spinGroup, "PASSER", {
		Name = "Skip",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromOffset(Rules.CENTER, L.SkipY),
	})
	Locale.apply(skip.Instance, "PASSER")
	skip.onActivated(function()
		CrateReel.skip()
	end)
end

-- Cette méthode permet de poser un texte de la ligne du résultat (Titillium, 20 px) lorsqu'elle se remplit.
local function resultText(parent: Instance, props: { [string]: any }): TextLabel
	local defaults: { [string]: any } = {
		FontFace = F.BodyBold,
		TextSize = css(20),
		TextColor3 = C.Bone,
		AutomaticSize = Enum.AutomaticSize.X,
		Parent = parent,
	}
	for key, value in props do
		defaults[key] = value
	end
	return UIKit.text(defaults)
end

-- Cette méthode permet de poser une rangée centrée (UIListLayout horizontal) lorsque le résultat se construit.
local function centeredRow(parent: Instance, name: string, y: number, height: number, gap: number): Frame
	local row = UIKit.frame({
		Name = name,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, y),
		Size = UDim2.fromOffset(UITheme.Layout.ReferenceWidth, height),
		Parent = parent,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, gap),
		Parent = row,
	})
	return row
end

-- Cette méthode permet de construire le résultat (dégradé, arme en grand, étiquette, nom, rareté et arme, ÉQUIPER ou la
-- coche, CONTINUER) lorsque l'écran s'initialise.
local function buildResult(block: Frame)
	resultGroup = UIKit.frame({
		Name = "Result",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		Parent = block,
	})
	-- Dégradé du bas, prolongé hors du bloc (côtés et dessous) à sa valeur de bord
	local ramp = UIKit.frame({
		Name = "Shade",
		BackgroundColor3 = C.Veil,
		Position = UDim2.fromOffset(-2000, L.ShadeFrom),
		Size = UDim2.fromOffset(UITheme.Layout.ReferenceWidth + 4000, L.ShadeTo - L.ShadeFrom),
		Parent = resultGroup,
	})
	UIKit.create("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new(1, 1 - L.ShadeOpacity),
		Parent = ramp,
	})
	UIKit.frame({
		Name = "ShadeBelow",
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = 1 - L.ShadeOpacity,
		Position = UDim2.fromOffset(-2000, L.ShadeTo),
		Size = UDim2.fromOffset(UITheme.Layout.ReferenceWidth + 4000, 2000),
		Parent = resultGroup,
	})
	heroBox = UIKit.frame({
		Name = "Hero",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, L.HeroY),
		Size = UDim2.fromOffset(UITheme.Layout.ReferenceWidth, L.HeroHeight),
		Parent = resultGroup,
	})
	local y = L.ResultY
	local tagRow = centeredRow(resultGroup, "TagRow", y, L.TagRow, 10)
	tag = resultText(tagRow, {
		Name = "Tag",
		TextColor3 = C.Ground,
		BackgroundColor3 = C.Bone,
		BackgroundTransparency = 0,
		Size = UDim2.fromOffset(0, L.TagHeight),
		LayoutOrder = 1,
	})
	UIKit.padding(tag, 0, L.TagPad, 0, L.TagPad)
	refundRow = UIKit.frame({
		Name = "Refund",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, L.TagRow),
		LayoutOrder = 2,
		Parent = tagRow,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 8),
		Parent = refundRow,
	})
	refundLabel = resultText(refundRow, { Name = "Amount", Size = UDim2.fromOffset(0, L.TagRow), LayoutOrder = 1 })
	UIKit.dollarIcon(refundRow, L.RefundIcon, { LayoutOrder = 2 })
	y += L.TagRow + L.ResultGap
	-- Nom en 88 px CSS : TextSize 100 et une UIScale sur un cadre ancré au centre (sinon il glisse en grandissant)
	local nameBox = UIKit.frame({
		Name = "NameBox",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(Rules.CENTER, y + L.NameHeight / 2),
		Size = UDim2.fromOffset(UITheme.Layout.ReferenceWidth / NAME_SCALE, L.NameHeight / NAME_SCALE),
		Parent = resultGroup,
	})
	UIKit.create("UIScale", { Scale = NAME_SCALE, Parent = nameBox })
	nameLabel = UIKit.text({
		Name = "Name",
		FontFace = F.Display,
		TextSize = TS.NameHero,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Size = UDim2.fromScale(1, 1),
		Parent = nameBox,
	})
	y += L.NameHeight + L.ResultGap
	metaRow = centeredRow(resultGroup, "Meta", y, L.MetaHeight, 10)
	y += L.MetaHeight + L.ResultGap + L.ButtonsGap
	local buttons = centeredRow(resultGroup, "Buttons", y, UIKit.KIT.ButtonSize.Y, L.ButtonGap)
	equipButton = UIKit.primaryButton(buttons, "ÉQUIPER", { Name = "Equip", LayoutOrder = 1 })
	Locale.apply(equipButton.Instance, "ÉQUIPER")
	equipButton.onActivated(function()
		local options = current
		local slot = options and slotOfCrate(options.crate)
		if options and slot and not isEquipped(options) then
			LocalInventory.equip(slot, options.crate.weapon, options.skin)
		end
	end)
	equippedMark = UIKit.frame({
		Name = "Equipped",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(UIKit.KIT.ButtonSize.X, UIKit.KIT.ButtonSize.Y),
		LayoutOrder = 1,
		Visible = false,
		Parent = buttons,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 10),
		Parent = equippedMark,
	})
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
	local equippedText = UIKit.text({
		Name = "Label",
		FontFace = F.Display,
		TextSize = TS.Button,
		TextColor3 = C.Bone,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, UIKit.KIT.ButtonSize.Y),
		LayoutOrder = 2,
		Parent = equippedMark,
	})
	Locale.apply(equippedText, "ÉQUIPÉ")
	local continue = UIKit.secondaryButton(buttons, "CONTINUER", { Name = "Continue", LayoutOrder = 2 })
	Locale.apply(continue.Instance, "CONTINUER")
	continue.onActivated(function()
		CrateReel.close()
	end)
end

-- Cette méthode permet de montrer ÉQUIPER ou la coche « ÉQUIPÉ » à sa place lorsque le résultat s'affiche ou que
-- l'équipement change (réponse du serveur).
local function paintEquip()
	local options = current
	local on = options ~= nil and isEquipped(options)
	equippedMark.Visible = on
	equipButton.Instance.Visible = not on
end

-- Cette méthode permet de montrer l'arme gagnée en grand (un rendu par skin, gardé, avec le ciel neutre des grands
-- rendus) lorsque le résultat s'affiche.
local function showHero(options: Options)
	local row = rows[options.skin]
	local key = options.skin
	for name, view in heroViews do
		if view.Parent then
			(view.Parent :: GuiObject).Visible = name == key
		end
	end
	if heroViews[key] or not row then
		return
	end
	local width = if slotOfCrate(options.crate) == KNIFE_SLOT then L.HeroKnife else L.HeroSniper
	local frame = UIKit.frame({
		Name = "Hero_" .. key,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(width * L.HeroFit, L.HeroHeight * L.HeroFit),
		Parent = heroBox,
	})
	local view = UIKit.weaponSilhouette(frame, viewmodelOf(row.viewmodel), width / L.HeroHeight, true, options.skin)
	UIKit.addEnvironmentSky(view)
	heroViews[key] = view
end

-- Cette méthode permet de remplir le résultat (étiquette et remboursement, nom, rareté et arme) lorsque la bande s'est
-- posée ou que le joueur passe.
local function fillResult(options: Options)
	local row = rows[options.skin]
	local verdict = Rules.verdict(options.added)
	if verdict == "new" then
		Locale.apply(tag, "Nouveau skin")
		tag.BackgroundColor3 = C.Bone
	elseif verdict == "owned" then
		Locale.apply(tag, "Déjà possédé")
		tag.BackgroundColor3 = C.TextSoft
	else
		Locale.apply(tag, NEUTRAL_TEXT)
		tag.BackgroundColor3 = C.TextSoft
	end
	refundRow.Visible = verdict == "owned" and options.refund > 0
	refundLabel.Text = "+" .. WalletRules.format(options.refund)
	Locale.bind(nameLabel, function()
		return LobbyScreenRules.upper(Locale.t(if row then row.name else ""))
	end)
	for _, part in metaParts do
		part:Destroy()
	end
	table.clear(metaParts)
	if row then
		table.insert(metaParts, UIKit.rarityDiamonds(metaRow, row.rarity.id, { LayoutOrder = 1 }))
		local rarity = resultText(metaRow, {
			Name = "Rarity",
			Size = UDim2.fromOffset(0, L.MetaHeight),
			LayoutOrder = 2,
		})
		Locale.apply(rarity, InventoryScreenRules.sentenceCase(row.rarity.label))
		table.insert(metaParts, rarity)
	end
	table.insert(
		metaParts,
		resultText(metaRow, {
			Name = "Weapon",
			Text = weaponLabel(options.crate),
			TextColor3 = C.TextSoft,
			Size = UDim2.fromOffset(0, L.MetaHeight),
			LayoutOrder = 3,
		})
	)
	showHero(options)
	paintEquip()
end

-- Cette méthode permet d'arrêter le défilement et de montrer le résultat (décor teinté par la rareté gagnée, voile levé,
-- fondu d'entrée) lorsque la bande s'est posée, que le joueur passe ou que le mouvement est réduit.
local function showResult(instant: boolean)
	local options = current
	if not (open and options) or resultGroup.Visible then
		return
	end
	if stepper then
		stepper:Disconnect()
		stepper = nil
	end
	spinGroup.Visible = false
	fillResult(options)
	local row = rows[options.skin]
	decor.setTint((row and RarityTints[row.rarity.id]) or C.NeutralTint, instant)
	if instant then
		spinVeil.BackgroundTransparency = 1
	else
		UIKit.tween(spinVeil, Motion.Tint, { BackgroundTransparency = 1 })
	end
	resultGroup.Visible = true
	if not instant then
		UIKit.fadeIn(resultGroup, Motion.Enter)
		-- Le fondu remet les transparences relevées à son début : ÉQUIPER est repeint après (Shop, #783)
		task.delay(Motion.Enter.Time + 0.05, function()
			if equipButton.refresh then
				equipButton.refresh(true)
			end
		end)
	end
end

-- Cette méthode permet d'avancer la bande à chaque image (ou de la figer au temps de debug, Studio) lorsque le
-- défilement tourne ; la pause passée, le résultat s'affiche.
local function step()
	local frozen = Players.LocalPlayer:GetAttribute(DEBUG_TIME_ATTRIBUTE)
	local t = if RunService:IsStudio() and type(frozen) == "number" then frozen else os.clock() - started
	layoutStrip(Rules.position(t, stop))
	if type(frozen) ~= "number" and t >= Rules.SPIN_TIME + Rules.PAUSE_TIME then
		showResult(false)
	end
end

-- Cette méthode permet de construire l'écran (caché) lorsque le client démarre.
function CrateReel.init()
	-- Au-dessus de la barre du menu (4) : la maquette n'a ni onglets ni solde pendant l'ouverture
	gui = UIKit.create("ScreenGui", {
		Name = "CrateReel",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 5,
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	-- Fond plein écran qui retient les clics (rien du menu dessous ne doit réagir)
	local backdrop = UIKit.frame({
		Name = "Backdrop",
		BackgroundTransparency = 1,
		Active = true,
		Size = UDim2.fromScale(1, 1),
		Parent = gui,
	})
	decor = MenuDecor.build(backdrop)
	decor.setVeil(nil, true)
	spinVeil = UIKit.frame({
		Name = "SpinVeil",
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = 1 - L.SpinVeil,
		Size = UDim2.fromScale(1, 1),
		Parent = backdrop,
	})
	local menu = UIKit.menuBlock(gui)
	holder = menu.Instance
	buildSpin(menu.block)
	buildResult(menu.block)
	LocalInventory.onChanged(function()
		if open and resultGroup.Visible then
			paintEquip()
		end
	end)
end

-- Cette méthode permet de jouer l'ouverture d'un skin déjà donné par le serveur lorsque le shop reçoit sa réponse
-- (achat, ouverture de test, achat gardé #400, debug) : bande tirée selon les chances, gagnant en 35e, puis résultat.
function CrateReel.play(options: Options)
	if not gui then
		return
	end
	token += 1
	current = options
	open = true
	table.clear(rows)
	for _, row in ShopCatalog.contents(options.crate, InventoryRules.ITEMS) do
		rows[row.skin] = row
	end
	-- Rendus des cadres gardés pour une même arme, refaits pour une autre (pas d'accumulation d'une caisse à l'autre)
	if cachedWeapon ~= options.crate.weapon then
		for _, slot in slots do
			for _, view in slot.views do
				if view.Parent then
					view.Parent:Destroy()
				end
			end
			table.clear(slot.views)
			slot.shown = nil
		end
		cachedWeapon = options.crate.weapon
	end
	local random = Random.new()
	strip = Rules.strip(options.crate, InventoryRules.ITEMS, options.skin, function()
		return random:NextNumber()
	end)
	stop = Rules.stopAt(random:NextNumber())
	-- Rendus construits avant le défilement : aucune création pendant qu'il tourne
	for index, skin in strip do
		slotView(slots[Rules.slotOf(index)], skin)
	end
	for _, slot in slots do
		slot.card = nil
	end
	local image = ShopScreenRules.CRATE_IMAGES[options.crate.id]
	crateImage.Image = image or ""
	Locale.bind(crateName, function()
		return Locale.t(options.crate.name)
	end)
	decor.setTint(C.NeutralTint, true)
	spinVeil.BackgroundTransparency = 1 - L.SpinVeil
	resultGroup.Visible = false
	spinGroup.Visible = true
	holder.Interactable = true
	gui.Enabled = true
	if UIKit.reducedMotion() then
		showResult(true)
		return
	end
	layoutStrip(Rules.START)
	UIKit.fadeIn(spinGroup, Motion.Enter)
	started = os.clock()
	if stepper then
		stepper:Disconnect()
	end
	stepper = RunService.RenderStepped:Connect(step)
end

-- Cette méthode permet de passer directement au résultat lorsque le joueur clique PASSER.
function CrateReel.skip()
	showResult(false)
end

-- Cette méthode permet de fermer l'ouverture (fondu de sortie, d'un coup si `instant`) lorsque le joueur clique
-- CONTINUER, que le shop se ferme ou que la partie démarre ; le shop est prévenu (`onClosed`).
function CrateReel.close(instant: boolean?)
	if not open then
		return
	end
	open = false
	token += 1
	local mine = token
	if stepper then
		stepper:Disconnect()
		stepper = nil
	end
	local options = current
	current = nil
	holder.Interactable = false
	if instant then
		gui.Enabled = false
	else
		UIKit.fadeOut(holder, Motion.Exit, function()
			if token == mine then
				gui.Enabled = false
			end
		end)
	end
	if options and options.onClosed then
		options.onClosed()
	end
end

-- Cette méthode permet de savoir si une ouverture est affichée lorsque le shop ou les analytics en dépendent.
function CrateReel.isOpen(): boolean
	return open
end

return CrateReel
