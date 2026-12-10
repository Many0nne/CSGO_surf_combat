-- Réglages (MenuPage) : bloc centré sur un voile, titre, catégories en onglets en boîte (#308), lignes de réglages
-- dessous (nom, contrôle, valeur), RÉTABLIR et RETOUR en bas au centre. Deux présentations du même écran : « page » à
-- même la scène du menu principal et « modal », ouverte depuis le menu en partie
-- (InGameMenu, #157, qui pose le voile sombre, libère la souris et route les touches), toutes deux à la souris système
-- (#130). Pour ajouter un réglage : une entrée dans `buildCategories`, et un champ dans PlayerSettings s'il doit être
-- conservé entre les sessions (LocalSettings, #100).
local Lighting = game:GetService("Lighting")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CameraConfig = require(ReplicatedStorage.Shared.CameraConfig)
local InventoryRules = require(ReplicatedStorage.Shared.InventoryRules)
local Locale = require(ReplicatedStorage.Shared.Locale)
local PlayerSettings = require(ReplicatedStorage.Shared.PlayerSettings)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local LocalInventory = require(script.Parent.Parent.systems.inventory.LocalInventory)
local LocalSettings = require(script.Parent.Parent.systems.settings.LocalSettings)
local Crosshair = require(script.Parent.Crosshair)
local HUDRules = require(script.Parent.HUDRules)
local MenuPage = require(script.Parent.MenuPage)
local MenuShot = require(script.Parent.MenuShot)
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts
local Motion = UITheme.Motion

export type Mode = "page" | "modal"

local SettingsMenu = {}

-- Lignes sous les onglets (px à 720 de haut), sur toute la largeur du bloc ; celles de VISEUR laissent à droite la
-- place de l'aperçu
local ROWS_TOP = MenuPage.ContentTop
local ROW_WIDTH = MenuPage.BlockWidth
local ROW_HEIGHT = 46 -- 9 lignes au plus avant les actions (MenuPage.ContentBottom)
local NAME_WIDTH = 246
local VALUE_WIDTH = 70
local VALUE_SIZE = 26
local VALUE_SHADOW = 3
local PICK_WIDTH = 120
-- Ombre des icônes de molette (#254) : 1 px, à 2 ou 3 px (ombre des valeurs) le chevron se lisait en double
local ICON_SHADOW = 1
local KEY_HINT_TIME = 1.5 -- s d'affichage du refus d'une touche (« RÉSERVÉE AU JEU »)
-- Aperçu du viseur (#251), à droite des lignes : deux cases, fond clair et fond sombre, viseur à sa vraie taille en px
local PREVIEW_GAP_X = 24 -- px entre les lignes et l'aperçu
local PREVIEW_SIZE = 100 -- 75 px à l'échelle minimale (0,75) : le plus grand viseur (36 px du centre) y tient
local PREVIEW_GAP = 6
local PREVIEW_LIGHT = Color3.fromRGB(222, 214, 200) -- sable clair, comme un ciel ou une rampe éclairée
local PREVIEW_DARK = Color3.fromRGB(28, 30, 34) -- mur ou sol dans l'ombre

-- `sync` reporte sur la ligne les réglages sauvegardés, une fois arrivés du serveur
type Row = { reset: () -> (), sync: (PlayerSettings.Settings) -> () }
type Category = { title: string, rows: Frame, width: number, list: { Row }, rowCount: number }
-- Saisie d'une touche en cours : emplacement, choix affiché, rappel qui remet la ligne au repos
type Capture = { id: string, finish: () -> () }

local page: MenuPage.Page?
local open = false
local onClosedCallback: (() -> ())?
-- Rappel de fermeture propre à l'ouverture en cours (retour au menu en partie), oublié une fois appelé
local onceClosed: (() -> ())?
local fpsCamRef: {
	setSensitivity: (number) -> (),
	getSensitivity: () -> number,
	setScopeMultiplier: (number) -> (),
	getScopeMultiplier: () -> number,
	setGamepadSensitivity: (number) -> (),
}?
local categories: { Category } = {}
-- Marque l'onglet de la catégorie affichée (MenuPage.tabs), une fois les onglets posés
local markCategory: ((number) -> ())?
local selected = 1
-- Vrai pendant la construction et le report des réglages chargés : les lignes appliquent leur valeur sans la renvoyer
-- comme un choix du joueur (LocalSettings garderait sinon les valeurs par défaut à la place des réglages sauvegardés)
local syncing = false
local capture: Capture?
-- Cadre mis à l'échelle de l'écran (UIKit.scaledRoot) : l'aperçu du viseur annule son échelle
local scaledRoot: Frame?
-- Traitement de la touche pressée pendant une saisie, par ligne de touche (KeyBinding.id)
local keyHandlers: { [string]: (Enum.KeyCode) -> () } = {}

-- Cette méthode permet d'enregistrer un réglage choisi par le joueur lorsqu'une ligne change de valeur, sauf pendant
-- la construction de l'écran ou le report des réglages chargés.
local function store(field: string, value: any)
	if not syncing then
		LocalSettings.update({ [field] = value })
	end
end

-- Cette méthode permet de doubler la valeur d'une ligne d'une ombre noire décalée qui suit son texte lorsqu'elle est construite.
local function shadowValue(value: TextBox | TextLabel)
	local shadow = UIKit.text({
		Name = value.Name .. "Shadow",
		Text = value.Text,
		FontFace = value.FontFace,
		TextSize = value.TextSize,
		TextColor3 = C.Black,
		TextTransparency = 0.35,
		TextXAlignment = value.TextXAlignment,
		AnchorPoint = value.AnchorPoint,
		Position = value.Position + UDim2.fromOffset(VALUE_SHADOW, VALUE_SHADOW),
		Size = value.Size,
		ZIndex = value.ZIndex - 1,
		Parent = value.Parent,
	})
	value:GetPropertyChangedSignal("Text"):Connect(function()
		shadow.Text = value.Text
	end)
end

-- Cette méthode permet de créer une ligne vide (nom à gauche, filet en bas) sous les lignes existantes d'une catégorie
-- lorsqu'un réglage y est ajouté ; renvoie la ligne et son nom.
local function makeRow(category: Category, name: string): (Frame, TextLabel)
	local index = category.rowCount
	category.rowCount += 1
	local row = UIKit.frame({
		Name = name,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, index * ROW_HEIGHT),
		Size = UDim2.fromOffset(category.width, ROW_HEIGHT),
		Parent = category.rows,
	})
	UIKit.frame({
		Name = "Rule",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = C.Bone,
		BackgroundTransparency = 0.88,
		Parent = row,
	})
	local label = UIKit.text({
		Name = "Name",
		Text = name,
		FontFace = F.DisplayMedium,
		TextSize = 22,
		TextColor3 = C.Bone,
		Size = UDim2.new(0, NAME_WIDTH, 1, 0),
		Parent = row,
	})
	return row, label
end

-- Cette méthode permet d'ajouter un réglage à curseur (trace, poignée en impact, valeur éditable) à une catégorie lorsque
-- l'écran est construit : un clic place la valeur, puis la poignée se glisse ; `field` est le champ de
-- PlayerSettings où la valeur est conservée ; `snap` garde la valeur à la précision affichée ; `percent` affiche
-- « 50 % » (pourcents entiers, #282).
local function addSlider(
	category: Category,
	name: string,
	field: string,
	minVal: number,
	maxVal: number,
	default: number,
	decimals: number,
	onChange: (number) -> (),
	snap: boolean?,
	percent: boolean?
)
	local fmt = "%." .. decimals .. "f"
	-- Cette méthode permet d'écrire la valeur du curseur lorsqu'elle est affichée, suivie de « % » s'il est en pourcents.
	local function display(v: number): string
		return if percent then HUDRules.percentText(v) else string.format(fmt, v)
	end
	local currentVal = default
	local row, label = makeRow(category, name)

	local valBox = UIKit.create("TextBox", {
		Name = "Value",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(VALUE_WIDTH, 36),
		BackgroundTransparency = 1,
		FontFace = F.Display,
		TextSize = VALUE_SIZE,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Right,
		ClearTextOnFocus = false,
		Text = display(default),
		ZIndex = 2,
		Parent = row,
	})
	shadowValue(valBox)
	local valLine = UIKit.frame({
		Name = "Underline",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = C.Accent,
		BackgroundTransparency = 1,
		Parent = valBox,
	})
	valBox.Focused:Connect(function()
		UIKit.tween(valLine, Motion.Hover, { BackgroundTransparency = 0 })
	end)

	-- Trace entre le nom et la valeur : zone cliquable haute contenant le trait, la traînée ambrée et l'impact
	local hit = UIKit.button({
		Name = "Track",
		Text = "",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, NAME_WIDTH + 10, 0.5, 0),
		Size = UDim2.new(1, -(NAME_WIDTH + 10 + VALUE_WIDTH + 16), 0, 34),
		BackgroundTransparency = 1,
		Parent = row,
	})
	local track = UIKit.frame({
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(1, 0, 0, 3),
		BackgroundColor3 = C.Bone,
		BackgroundTransparency = 0.65,
		Parent = hit,
	})
	local fill = UIKit.frame({ Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.Accent, Parent = track })
	local handle = UIKit.frame({
		Name = "Handle",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(14, 14),
		BackgroundColor3 = C.Bone,
		ZIndex = 2,
		Parent = track,
	})
	UIKit.create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = handle })
	UIKit.stroke(handle, C.Black, 1.5)
	local handleScale = UIKit.create("UIScale", { Parent = handle })
	UIKit.hover(hit, handleScale, { Scale = 1 }, { Scale = 1.25 })
	UIKit.hover(hit, handle, { BackgroundColor3 = C.Bone }, { BackgroundColor3 = C.HitRed })
	UIKit.hover(hit, label, { TextColor3 = C.Bone }, { TextColor3 = C.HitRed })

	local function applyValue(v: number)
		-- `snap` (viseur) : valeur gardée à la précision affichée ; les sensibilités gardent la leur (valeurs sauvegardées)
		if snap then
			v = math.round(v * 10 ^ decimals) / 10 ^ decimals
		end
		v = math.clamp(v, minVal, maxVal)
		currentVal = v
		local t = (v - minVal) / (maxVal - minVal)
		fill.Size = UDim2.fromScale(t, 1)
		handle.Position = UDim2.fromScale(t, 0.5)
		valBox.Text = display(v)
		onChange(v)
		store(field, v)
	end

	valBox.FocusLost:Connect(function()
		UIKit.tween(valLine, Motion.Hover, { BackgroundTransparency = 1 })
		local num = if percent then HUDRules.parsePercent(valBox.Text) else tonumber(valBox.Text)
		if num then
			applyValue(num)
		else
			valBox.Text = display(currentVal)
		end
	end)

	local function valueFromMouse(inputPos: Vector3): number
		local absPos = track.AbsolutePosition
		local absSize = track.AbsoluteSize
		local t = math.clamp((inputPos.X - absPos.X) / absSize.X, 0, 1)
		return minVal + (maxVal - minVal) * t
	end

	local dragging = false
	hit.InputBegan:Connect(function(inp)
		if inp.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = true
			applyValue(valueFromMouse(inp.Position))
		end
	end)
	UserInputService.InputChanged:Connect(function(inp)
		if dragging and inp.UserInputType == Enum.UserInputType.MouseMovement then
			applyValue(valueFromMouse(inp.Position))
		end
	end)
	UserInputService.InputEnded:Connect(function(inp)
		if inp.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = false
		end
	end)

	applyValue(default)
	table.insert(category.list, {
		reset = function()
			applyValue(default)
		end,
		sync = function(settings)
			applyValue((settings :: any)[field])
		end,
	})
end

-- Cette méthode permet d'ajouter un réglage à choix fermé (« ‹ VALEUR › », flèches à cliquer, en boucle) à une catégorie
-- lorsque l'écran est construit ; `options` (libellé, valeur, couleur ou icône en option), `field` (champ de PlayerSettings),
-- `width` (PICK_WIDTH par défaut) ; `keepOnReset` : RÉTABLIR ne touche pas à cette ligne.
local function addPicker(
	category: Category,
	name: string,
	field: string,
	options: { { label: string, value: any, color: Color3?, icon: UIKit.MouseIconKind? } },
	initial: number,
	default: number,
	onChange: (any) -> (),
	width: number?,
	keepOnReset: boolean?
)
	local current = initial
	local row = makeRow(category, name)
	local picker = UIKit.frame({
		Name = "Picker",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 36),
		Parent = row,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = picker,
	})
	local holder = UIKit.frame({
		Name = "ValueHolder",
		BackgroundTransparency = 1,
		LayoutOrder = 2,
		Size = UDim2.fromOffset(width or PICK_WIDTH, 36),
		Parent = picker,
	})
	local value = UIKit.text({
		Name = "Value",
		FontFace = F.Display,
		TextSize = 22,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
		Parent = holder,
	})
	shadowValue(value)
	-- Option dessinée (#254, gestes de molette) : icône os à ombre décalée à la place du libellé, gardé comme nom
	local icons: { [number]: Frame } = {}
	for i, option in options do
		if option.icon then
			local icon = UIKit.frame({
				Name = option.label,
				BackgroundTransparency = 1,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(UIKit.MouseIconSize.X, UIKit.MouseIconSize.Y),
				Visible = false,
				Parent = holder,
			})
			local shadow = UIKit.mouseIcon(icon, option.icon, C.Black, 0.35)
			shadow.Position = UDim2.fromOffset(ICON_SHADOW, ICON_SHADOW)
			shadow.ZIndex = 1
			UIKit.mouseIcon(icon, option.icon, C.Bone).ZIndex = 2
			icons[i] = icon
		end
	end

	local function apply(index: number)
		current = (index - 1) % #options + 1
		Locale.apply(value, if options[current].icon then "" else options[current].label)
		for i, icon in icons do
			icon.Visible = i == current
		end
		value.TextColor3 = options[current].color or C.Bone
		onChange(options[current].value)
		store(field, options[current].value)
	end

	assert(page, "SettingsMenu : la page doit exister avant ses lignes")
	for _, arrow in { { text = "‹", step = -1, order = 1 }, { text = "›", step = 1, order = 3 } } do
		local choice = page.choice({
			text = arrow.text,
			size = 22,
			layoutOrder = arrow.order,
			parent = picker,
			action = function()
				apply(current + arrow.step)
			end,
		})
		UIKit.padding(choice.button :: any, 0, 8, 2, 8)
	end

	apply(initial)
	table.insert(category.list, {
		reset = function()
			if not keepOnReset then
				apply(default)
			end
		end,
		-- Un champ resté à nil (ombres jamais choisies) garde la valeur affichée
		sync = function(settings)
			for i, option in options do
				if option.value == (settings :: any)[field] then
					apply(i)
				end
			end
		end,
	})
end

-- Cette méthode permet de remplacer le texte d'un choix et de son ombre lorsque la touche affichée change ; le texte
-- (« APPUIE… », nom de touche) est traduit et suit la langue.
local function setChoiceText(choice: MenuShot.Choice, text: string)
	for _, child in choice.button:GetChildren() do
		if child:IsA("TextLabel") then
			Locale.apply(child, text)
		end
	end
end

-- Cette méthode permet de terminer la saisie de touche en cours (la ligne revient à sa touche) lorsque le joueur a
-- choisi, annule, clique ailleurs ou ferme l'écran.
local function endCapture()
	local active = capture
	capture = nil
	if active then
		active.finish()
	end
end

-- Gabarit français (clé de traduction) de la ligne d'un emplacement de la barre : « Arme 1 · AWP »
local KEY_ROW_TEMPLATE = "Arme {slot} · {name}"

-- Cette méthode permet de nommer en français la ligne d'un emplacement de la barre (« Arme 1 · AWP ») lorsqu'elle est
-- créée ; son texte affiché est ensuite posé traduit par `relabel`.
local function keyRowName(slot: number, weaponLabel: string): string
	return Locale.translate("fr", KEY_ROW_TEMPLATE, { slot = slot, name = weaponLabel })
end

-- Raison d'un refus de touche (PlayerSettings.assignKey / assignHudKey) → message affiché un instant sur la ligne ;
-- toute autre raison : TOUCHE NON PROPOSÉE
local KEY_REFUSALS = {
	reserved = "RÉSERVÉE AU JEU",
	hud = "PRISE PAR LE HUD",
	slot = "PRISE PAR UNE ARME",
}

-- Ligne de touche réglable (emplacement d'arme, masquage du HUD) : `id` unique de la ligne, `current` donne la touche
-- affichée, `assign` le changement de réglages d'une touche choisie (ou nil et la raison du refus), `reset` celui du
-- retour aux touches par défaut.
type KeyBinding = {
	id: string,
	current: () -> string,
	assign: (keyName: string) -> ({ [string]: any }?, string?),
	reset: () -> { [string]: any },
}

-- Cette méthode permet d'ajouter une ligne de touche réglable (nom, touche à cliquer) lorsque l'écran est construit : un
-- clic sur la touche attend la suivante, Échap annule, une touche refusée (jeu, autre action) affiche la raison.
local function addKeyBinding(category: Category, name: string, binding: KeyBinding): (() -> (), Frame, TextLabel)
	assert(page, "SettingsMenu : la page doit exister avant ses lignes")
	local id = binding.id
	local row, label = makeRow(category, name)
	local choice: MenuShot.Choice
	local hint = UIKit.text({
		Name = "Hint",
		Text = "",
		FontFace = F.DisplayMedium,
		TextSize = 17,
		TextColor3 = C.HitRed,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -(VALUE_WIDTH + 50), 0.5, 0),
		Size = UDim2.fromOffset(180, 24),
		Parent = row,
	})
	local hintToken = 0

	-- Cette méthode permet de reposer la touche affichée lorsque les réglages changent, sauf pendant la saisie de la ligne.
	local function refresh()
		if not (capture and capture.id == id) then
			setChoiceText(choice, LocalSettings.keyText(binding.current()))
		end
	end

	choice = page.choice({
		text = LocalSettings.keyText(binding.current()),
		size = VALUE_SIZE,
		anchor = Vector2.new(1, 0.5),
		position = UDim2.fromScale(1, 0.5),
		parent = row,
		action = function()
			endCapture()
			capture = {
				id = id,
				finish = function()
					hint.Text = ""
					choice.setSelected(false)
					refresh()
				end,
			}
			choice.setSelected(true)
			setChoiceText(choice, "APPUIE…")
		end,
	})

	-- Cette méthode permet de traiter la touche pressée pendant la saisie de cette ligne : touche acceptée (échange
	-- éventuel entre deux emplacements), ou refus affiché un instant en gardant la saisie ouverte.
	local function onKey(keyCode: Enum.KeyCode)
		local patch, reason = binding.assign(keyCode.Name)
		if patch then
			endCapture()
			LocalSettings.update(patch)
			return
		end
		hintToken += 1
		local token = hintToken
		Locale.apply(hint, (KEY_REFUSALS :: any)[reason] or "TOUCHE NON PROPOSÉE")
		task.delay(KEY_HINT_TIME, function()
			if token == hintToken then
				hint.Text = ""
			end
		end)
	end

	table.insert(category.list, {
		reset = function()
			endCapture()
			LocalSettings.update(binding.reset())
		end,
		sync = function() end, -- suivi par LocalSettings.onChanged (refresh)
	})
	keyHandlers[id] = onKey
	return refresh, row, label
end

-- Cette méthode permet de décrire la ligne d'un emplacement de la barre d'armes lorsque la catégorie TOUCHES est
-- construite : une touche refusée si le jeu ou le HUD s'en sert, échangée si un autre emplacement l'avait.
local function slotBinding(slot: number): KeyBinding
	return {
		id = "slot" .. slot,
		current = function()
			return LocalSettings.get().slotKeys[slot]
		end,
		assign = function(keyName)
			local settings = LocalSettings.get()
			local keys, reason = PlayerSettings.assignKey(settings.slotKeys, slot, keyName, settings.hudKey)
			return if keys then { slotKeys = keys } else nil, reason
		end,
		-- Toutes les touches ensemble : remettre un seul emplacement pourrait laisser un doublon après des échanges ; la
		-- touche du HUD revient à la sienne si une touche d'arme par défaut l'occupait
		reset = function()
			local patch: { [string]: any } = { slotKeys = table.clone(PlayerSettings.DEFAULT_SLOT_KEYS) }
			if table.find(PlayerSettings.DEFAULT_SLOT_KEYS, LocalSettings.get().hudKey) then
				patch.hudKey = PlayerSettings.freeHudKey(PlayerSettings.DEFAULT_SLOT_KEYS)
			end
			return patch
		end,
	}
end

-- Ligne de la touche qui masque le HUD en partie (HudToggle) : refusée si le jeu ou une arme s'en sert. RÉTABLIR passe
-- d'abord les lignes d'armes (touches par défaut), puis celle-ci reprend H (PlayerSettings.freeHudKey).
local HUD_BINDING: KeyBinding = {
	id = "hud",
	current = function()
		return LocalSettings.get().hudKey
	end,
	assign = function(keyName)
		local key, reason = PlayerSettings.assignHudKey(LocalSettings.get().slotKeys, keyName)
		return if key then { hudKey = key } else nil, reason
	end,
	reset = function()
		return { hudKey = PlayerSettings.freeHudKey(LocalSettings.get().slotKeys) }
	end,
}

-- Cette méthode permet d'afficher les lignes de la catégorie choisie et de marquer son onglet (boîte ambrée) lorsque le
-- joueur clique sur une catégorie ou rouvre l'écran.
local function selectCategory(index: number)
	selected = index
	for i, category in categories do
		category.rows.Visible = i == index
	end
	if markCategory then
		markCategory(index)
	end
end

-- Cette méthode permet de créer une catégorie (conteneur de lignes sous les onglets) lorsque l'écran est construit ; les
-- onglets sont posés ensuite, une fois toutes les catégories connues (buildTabs). `width` : largeur des lignes
-- (ROW_WIDTH par défaut).
local function addCategory(block: Frame, title: string, width: number?): Category
	local index = #categories + 1
	local rows = UIKit.frame({
		Name = title,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, ROWS_TOP),
		Size = UDim2.new(0, ROW_WIDTH, 1, -ROWS_TOP),
		Visible = false,
		Parent = block,
	})
	local category: Category = { title = title, rows = rows, width = width or ROW_WIDTH, list = {}, rowCount = 0 }
	categories[index] = category
	return category
end

-- Cette méthode permet de lister les noms des armes équipées (#280 : une par emplacement) dans l'ordre de la barre
-- lorsque la catégorie TOUCHES est construite ou que l'équipement change (MAX_ROWS au plus).
local function weaponNames(): { string }
	local ordered = LocalInventory.equippedTools()
	return table.move(ordered, 1, math.min(#ordered, PlayerSettings.MAX_ROWS), 1, {})
end

-- Cette méthode permet de construire la catégorie TOUCHES (molette, puis une touche par arme) lorsque l'écran est
-- initialisé ; les lignes de touches suivent chaque changement (échange entre deux emplacements, chargement, RÉTABLIR).
local function buildKeysCategory(block: Frame)
	local keys = addCategory(block, "TOUCHES")
	-- Une ligne par action, la valeur est le geste : les deux lignes portent le même réglage (`wheel`) vu de chaque
	-- côté, et suivent l'une l'autre (HAUT sur l'une met BAS sur l'autre, AUCUNE coupe la molette)
	local wheelRows = {
		{
			name = "Arme suivante",
			options = {
				{ label = "MOLETTE BAS", value = "previous", icon = "wheelDown" },
				{ label = "MOLETTE HAUT", value = "next", icon = "wheelUp" },
				{ label = "AUCUNE", value = "off" },
			},
		},
		{
			name = "Arme précédente",
			options = {
				{ label = "MOLETTE HAUT", value = "previous", icon = "wheelUp" },
				{ label = "MOLETTE BAS", value = "next", icon = "wheelDown" },
				{ label = "AUCUNE", value = "off" },
			},
		},
	}
	local wheelSyncs = {}
	for _, wheelRow in wheelRows do
		local default = 1
		for i, option in wheelRow.options do
			if option.value == PlayerSettings.DEFAULT_WHEEL then
				default = i
			end
		end
		addPicker(keys, wheelRow.name, "wheel", wheelRow.options, default, default, function() end, 150)
		table.insert(wheelSyncs, keys.list[#keys.list].sync)
	end
	LocalSettings.onChanged(function(settings)
		local wasSyncing = syncing
		syncing = true
		for _, sync in wheelSyncs do
			sync(settings)
		end
		syncing = wasSyncing
	end)
	-- Une ligne par emplacement (#280 : SNIPER, COUTEAU), nommée d'après l'arme équipée et masquée sans arme : l'équipement
	-- peut arriver ou changer après la construction
	local refreshers = {}
	local slotRows: { { row: Frame, label: TextLabel } } = {}
	local firstSlotRow = keys.rowCount
	for slot = 1, math.min(#InventoryRules.SLOTS, PlayerSettings.MAX_ROWS) do
		local refresh, row, label = addKeyBinding(keys, keyRowName(slot, ""), slotBinding(slot))
		table.insert(refreshers, refresh)
		table.insert(slotRows, { row = row, label = label })
	end
	-- Touche qui masque le HUD en partie (HudToggle), après les armes : jamais une touche d'arme, ni l'inverse
	local hudRefresh, hudRow = addKeyBinding(keys, "Masquer le HUD", HUD_BINDING)
	table.insert(refreshers, hudRefresh)
	-- Cette méthode permet de nommer chaque ligne d'après l'arme équipée de son emplacement lorsque l'équipement change ;
	-- les lignes montrées se suivent sans trou (ligne du HUD comprise), une saisie sur une ligne masquée est annulée.
	local function relabel()
		local names = weaponNames()
		local nextRow = firstSlotRow
		for slot, entry in slotRows do
			local name = names[slot]
			entry.row.Visible = name ~= nil
			if name then
				entry.row.Position = UDim2.fromOffset(0, nextRow * ROW_HEIGHT)
				nextRow += 1
			end
			if not name and capture and capture.id == "slot" .. slot then
				endCapture()
			end
			local weapon = if name then HUDRules.weaponLabel(name) else ""
			Locale.apply(entry.label, KEY_ROW_TEMPLATE, { slot = slot, name = weapon })
			entry.row.Name = keyRowName(slot, weapon)
		end
		hudRow.Position = UDim2.fromOffset(0, nextRow * ROW_HEIGHT)
	end
	relabel()
	LocalInventory.onChanged(relabel)
	LocalSettings.onChanged(function()
		for _, refresh in refreshers do
			refresh()
		end
	end)
end

-- Cette méthode permet de construire l'aperçu du viseur (une case claire, une case sombre, l'une sous l'autre) à
-- droite des lignes lorsque la catégorie VISEUR est construite ; le viseur y est à sa taille réelle en px malgré la
-- mise à l'échelle de l'écran. Posé dans le conteneur de la catégorie : il n'apparaît qu'avec elle.
local function buildCrosshairPreview(category: Category)
	local preview = UIKit.frame({
		Name = "Preview",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(category.width + PREVIEW_GAP_X, 0),
		Size = UDim2.fromOffset(PREVIEW_SIZE, 26 + PREVIEW_SIZE * 2 + PREVIEW_GAP),
		Parent = category.rows,
	})
	UIKit.accentLabel(preview, {
		Name = "Label",
		Text = "APERÇU",
		Size = UDim2.new(1, 0, 0, 20),
	})
	-- Mise à l'échelle de l'écran (UIKit.scaledRoot, attribut Scale) compensée : le viseur garde ses px comme en jeu
	local root = scaledRoot
	local redraws: { (PlayerSettings.Settings) -> () } = {}
	for i, background in { PREVIEW_LIGHT, PREVIEW_DARK } do
		local pane = UIKit.frame({
			Name = if i == 1 then "Light" else "Dark",
			Position = UDim2.fromOffset(0, 26 + (i - 1) * (PREVIEW_SIZE + PREVIEW_GAP)),
			Size = UDim2.fromOffset(PREVIEW_SIZE, PREVIEW_SIZE),
			BackgroundColor3 = background,
			ClipsDescendants = true,
			Parent = preview,
		})
		local unscaled = UIKit.frame({
			Name = "Unscaled",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(0, 0),
			Parent = pane,
		})
		local scale = UIKit.create("UIScale", { Parent = unscaled })
		-- Cette méthode permet d'annuler l'échelle de l'écran sur le viseur de l'aperçu lorsque la résolution change.
		local function unscale()
			local s = root and root:GetAttribute("Scale")
			scale.Scale = if type(s) == "number" and s > 0 then 1 / s else 1
		end
		unscale()
		if root then
			root:GetAttributeChangedSignal("Scale"):Connect(unscale)
		end
		redraws[i] = Crosshair.mount(unscaled)
	end

	-- Cette méthode permet de redessiner l'aperçu lorsque le style du viseur change (curseur glissé, choix, chargement).
	local function redraw(settings: PlayerSettings.Settings)
		for _, redrawPane in redraws do
			redrawPane(settings)
		end
	end
	redraw(LocalSettings.get())
	LocalSettings.onChanged(redraw)
end

-- Cette méthode permet de construire la catégorie VISEUR (#251 : visée simplifiée, puis style du crosshair et son
-- aperçu) lorsque l'écran est initialisé ; RÉTABLIR y remet le style d'origine sans couper la visée simplifiée.
local function buildCrosshairCategory(block: Frame): Category
	local crosshair = addCategory(block, "VISEUR", ROW_WIDTH - PREVIEW_GAP_X - PREVIEW_SIZE)
	local defaults = PlayerSettings.CROSSHAIR
	-- Visée simplifiée (#195) : affiche le crosshair, coupée par défaut ; Crosshair suit LocalSettings
	local aimOptions = { { label = "ACTIVÉE", value = true }, { label = "COUPÉE", value = false } }
	addPicker(crosshair, "Visée simplifiée", "simpleAim", aimOptions, 2, 2, function() end, nil, true)

	local colorOptions = {}
	local colorDefault = 1
	for i, entry in UITheme.CrosshairPalette do
		colorOptions[i] = { label = entry.label, value = entry.id, color = entry.color }
		if entry.id == defaults.color then
			colorDefault = i
		end
	end
	addPicker(crosshair, "Couleur", "crosshairColor", colorOptions, colorDefault, colorDefault, function() end)
	for _, size in
		{
			{ name = "Longueur", field = "crosshairLength", range = defaults.length },
			{ name = "Épaisseur", field = "crosshairThickness", range = defaults.thickness },
			{ name = "Écart central", field = "crosshairGap", range = defaults.gap },
		}
	do
		local range = size.range
		addSlider(crosshair, size.name, size.field, range.min, range.max, range.default, 0, function() end, true)
	end
	local showOptions = { { label = "AFFICHÉ", value = true }, { label = "MASQUÉ", value = false } }
	local dotDefault = if defaults.dot then 1 else 2
	addPicker(crosshair, "Point central", "crosshairDot", showOptions, dotDefault, dotDefault, function() end)
	local outlineDefault = if defaults.outline then 1 else 2
	addPicker(crosshair, "Contour", "crosshairOutline", showOptions, outlineDefault, outlineDefault, function() end)
	local opacity = defaults.opacity
	addSlider(
		crosshair,
		"Opacité",
		"crosshairOpacity",
		opacity.min,
		opacity.max,
		opacity.default,
		2,
		function() end,
		true
	)
	return crosshair
end

-- Cette méthode permet de construire les catégories et leurs réglages lorsque l'écran est initialisé ; une catégorie
-- sans réglage n'est pas créée.
local function buildCategories(block: Frame)
	-- GÉNÉRAL (#518) : en tête, ouvert par défaut, réglages qui ne sont ni des contrôles, ni du son, ni de l'affichage
	-- (choix de l'utilisateur : la langue n'avait rien à faire dans GRAPHISMES, les aides non plus)
	local general = addCategory(block, "GÉNÉRAL")
	-- Langue du jeu (#518) : français ou anglais, chaque nom écrit dans sa langue ; sans choix, celle du compte Roblox
	-- (LocalSettings). Gardée par RÉTABLIR : rétablir l'affichage ne doit pas changer la langue sous les yeux du joueur
	local languageOptions = {}
	for i, language in Locale.LANGUAGES do
		languageOptions[i] = { label = Locale.NAMES[language], value = language }
	end
	local languageIndex = table.find(Locale.LANGUAGES, Locale.get()) or 1
	addPicker(general, "Langue", "language", languageOptions, languageIndex, languageIndex, function() end, 150, true)
	-- La langue affichée peut changer sans le joueur (langue du compte au démarrage, réglages chargés) : la ligne la suit
	local languageRow = general.list[#general.list]
	Locale.onChanged(function(language)
		local wasSyncing = syncing
		syncing = true
		languageRow.sync({ language = language } :: any)
		syncing = wasSyncing
	end)
	-- Conseils de l'écran de mort des débutants (#291) ; GameStateController suit LocalSettings
	local tipOptions = { { label = "ACTIVÉS", value = true }, { label = "COUPÉS", value = false } }
	local tipDefault = if PlayerSettings.DEFAULT_DEATH_TIPS then 1 else 2
	addPicker(general, "Conseils", "deathTips", tipOptions, tipDefault, tipDefault, function() end, 150)
	-- Démo du coin sur le serveur d'entraînement (#345), aussi basculée par le menu en partie ; TrainingClient suit
	-- LocalSettings
	local demoOptions = { { label = "AFFICHÉE", value = true }, { label = "MASQUÉE", value = false } }
	local demoDefault = if PlayerSettings.DEFAULT_TRAINING_DEMO then 1 else 2
	addPicker(
		general,
		"Démo d'entraînement",
		"trainingDemo",
		demoOptions,
		demoDefault,
		demoDefault,
		function() end,
		150
	)

	local mouse = addCategory(block, "SOURIS")
	addSlider(
		mouse,
		"Sensibilité",
		"sensitivity",
		CameraConfig.SENS_MIN,
		CameraConfig.SENS_MAX,
		CameraConfig.DEFAULT_SENS,
		2,
		function(v)
			if fpsCamRef then
				fpsCamRef.setSensitivity(v)
			end
		end
	)
	-- Multiplicateur appliqué en plus du ratio du zoom (#115) : 1.00 = même vitesse à l'écran qu'au hip-fire
	local scopeMin, scopeMax = CameraConfig.SCOPE_SENS_MIN, CameraConfig.SCOPE_SENS_MAX
	local scopeDefault = CameraConfig.SCOPE_SENS_MULT
	addSlider(mouse, "Multiplicateur lunette", "scopeMultiplier", scopeMin, scopeMax, scopeDefault, 2, function(v)
		if fpsCamRef then
			fpsCamRef.setScopeMultiplier(v)
		end
	end)

	-- Visée au stick droit (#276) : multiplicateur de la vitesse de rotation (CameraConfig.GAMEPAD_TURN_RATE)
	local gamepad = addCategory(block, "MANETTE")
	addSlider(
		gamepad,
		"Sensibilité",
		"gamepadSensitivity",
		CameraConfig.GAMEPAD_SENS_MIN,
		CameraConfig.GAMEPAD_SENS_MAX,
		CameraConfig.GAMEPAD_SENS,
		2,
		function(v)
			if fpsCamRef then
				fpsCamRef.setGamepadSensitivity(v)
			end
		end
	)

	-- Auto-bhop (#255) : saut automatique tant qu'Espace est maintenu, activé par défaut ; BhopSystem suit LocalSettings
	local bhopOptions = { { label = "ACTIVÉ", value = true }, { label = "COUPÉ", value = false } }
	local movement = addCategory(block, "MOUVEMENT")
	local bhopDefault = if PlayerSettings.DEFAULT_AUTO_BHOP then 1 else 2
	addPicker(movement, "Auto-bhop", "autoBhop", bhopOptions, bhopDefault, bhopDefault, function() end, 150)

	-- Volume (#249) en pourcents entiers : général (tous les sons), armes, annonces et pas (en plus du général) ; SoundChannels suit LocalSettings
	local audio = addCategory(block, "SON")
	local volume = PlayerSettings.VOLUME
	addSlider(
		audio,
		"Volume général",
		"volumeMaster",
		volume.min,
		volume.max,
		volume.default,
		0,
		function() end,
		true
	)
	addSlider(
		audio,
		"Volume des armes",
		"volumeWeapons",
		volume.min,
		volume.max,
		volume.default,
		0,
		function() end,
		true
	)
	-- Voix de l'annonceur de kills (#405) : canal à part, en plus du général
	addSlider(
		audio,
		"Volume des annonces",
		"volumeAnnouncer",
		volume.min,
		volume.max,
		volume.default,
		0,
		function() end,
		true
	)
	-- Bruits de pas (#146) : les siens et ceux des autres, canal à part, en plus du général
	addSlider(
		audio,
		"Volume des pas",
		"volumeFootsteps",
		volume.min,
		volume.max,
		volume.default,
		0,
		function() end,
		true
	)
	-- Musique de fond (#286) : coupée par défaut, un volume au menu et un en partie (en plus du général) ; MusicPlayer
	-- suit LocalSettings
	local musicOptions = { { label = "ACTIVÉE", value = true }, { label = "COUPÉE", value = false } }
	local musicDefault = if PlayerSettings.DEFAULT_MUSIC then 1 else 2
	addPicker(audio, "Musique", "music", musicOptions, musicDefault, musicDefault, function() end, 150)
	local musicMenu, musicGame = PlayerSettings.MUSIC_MENU_VOLUME, PlayerSettings.MUSIC_GAME_VOLUME
	addSlider(
		audio,
		"Musique au menu",
		"volumeMusicMenu",
		musicMenu.min,
		musicMenu.max,
		musicMenu.default,
		0,
		function() end,
		true
	)
	addSlider(
		audio,
		"Musique en partie",
		"volumeMusicGame",
		musicGame.min,
		musicGame.max,
		musicGame.default,
		0,
		function() end,
		true
	)

	buildKeysCategory(block)

	local graphics = addCategory(block, "GRAPHISMES")
	-- Ombres du soleil sur ce poste seulement (#88) : la passe d'ombres est le plus gros coût GPU de la map ;
	-- par défaut, l'état de la place
	local shadowOptions = { { label = "ACTIVÉES", value = true }, { label = "COUPÉES", value = false } }
	local shadowDefault = if Lighting.GlobalShadows then 1 else 2
	addPicker(graphics, "Ombres", "shadows", shadowOptions, shadowDefault, shadowDefault, function(v)
		Lighting.GlobalShadows = v
	end)
	-- Affichage des touches (#197) : désactivé par défaut ; KeyDisplay suit LocalSettings
	local keyDisplayOptions = {
		{ label = "DÉSACTIVÉ", value = "off" },
		{ label = "SIMPLE", value = "simple" },
		{ label = "COMPLET", value = "full" },
	}
	addPicker(graphics, "Affichage des touches", "keyDisplay", keyDisplayOptions, 1, 1, function() end, 150)
	-- Échelle du HUD (#250) en pourcents entiers : éléments de bord du HUD ; init.client la relaie à UIKit.setHudScale
	local hudScale = PlayerSettings.HUD_SCALE
	addSlider(
		graphics,
		"Échelle du HUD",
		"hudScale",
		hudScale.min,
		hudScale.max,
		hudScale.default,
		0,
		function() end,
		true,
		true
	)

	buildCrosshairPreview(buildCrosshairCategory(block))
end

-- Cette méthode permet de poser les onglets des catégories sous le titre lorsque toutes les catégories sont créées ;
-- changer de catégorie annule une saisie de touche en cours.
local function buildTabs(built: MenuPage.Page)
	local titles = {}
	for i, category in categories do
		titles[i] = category.title
	end
	markCategory = built.tabs(titles, function(index: number)
		endCapture()
		selectCategory(index)
	end)
end

-- Cette méthode permet de remettre aux valeurs par défaut les réglages de la catégorie affichée lorsque le joueur clique
-- sur RÉTABLIR.
local function resetCategory()
	for _, row in categories[selected].list do
		row.reset()
	end
end

-- Cette méthode permet d'ouvrir ou fermer l'écran lorsque le joueur clique sur RÉGLAGES, RETOUR, ou que le menu le
-- ferme ; à la fermeture, le rappel de l'ouverture en cours puis celui du menu principal sont prévenus.
local function setOpen(state: boolean)
	if not page or state == open then
		return
	end
	open = state
	if state then
		page.show()
		selectCategory(selected)
	else
		endCapture()
		page.hide()
		local once = onceClosed
		onceClosed = nil
		if once then
			once()
		end
		if onClosedCallback then
			onClosedCallback()
		end
	end
end

-- Cette méthode permet de poser RÉTABLIR puis RETOUR (action principale, en os vif) en bas au centre lorsque l'écran
-- est construit.
local function buildActions(built: MenuPage.Page)
	built.action("RÉTABLIR", resetCategory)
	built
		.action("RETOUR", function()
			setOpen(false)
		end)
		.setSelected(true)
end

-- Cette méthode permet de construire l'écran lorsque le client démarre (touches routées par InGameMenu).
function SettingsMenu.init(fpsCam: typeof(fpsCamRef))
	if page then
		return
	end
	fpsCamRef = fpsCam

	local built = MenuPage.new("SettingsMenu", 3, "RÉGLAGES")
	page = built
	scaledRoot = built.group.Parent :: Frame

	syncing = true
	buildCategories(built.block)
	syncing = false
	buildTabs(built)
	buildActions(built)
	selectCategory(1)
	-- Réglages sauvegardés arrivés du serveur : chaque ligne les affiche et les applique (caméra, ombres)
	LocalSettings.onLoaded(function(settings)
		syncing = true
		for _, category in categories do
			for _, row in category.list do
				row.sync(settings)
			end
		end
		syncing = false
	end)
end

-- Cette méthode permet de donner à la saisie de touche en cours la priorité sur une entrée (InGameMenu l'appelle
-- d'abord) : la touche pressée va à l'emplacement, Échap ou un clic ailleurs annule ; renvoie true si l'entrée est prise.
function SettingsMenu.handleCaptureInput(inp: InputObject): boolean
	local active = capture
	if not active then
		return false
	end
	if inp.KeyCode == Enum.KeyCode.Escape then
		endCapture()
		return true
	elseif inp.UserInputType == Enum.UserInputType.Keyboard then
		keyHandlers[active.id](inp.KeyCode)
		return true
	elseif inp.UserInputType == Enum.UserInputType.MouseButton1 then
		-- Le clic annule la saisie et garde son effet (autre choix cliqué)
		endCapture()
	end
	return false
end

-- Cette méthode permet d'enregistrer une action à exécuter à chaque fermeture de l'écran
-- lorsque le menu doit revenir à l'accueil.
function SettingsMenu.setOnClosed(callback: () -> ())
	onClosedCallback = callback
end

-- Cette méthode permet d'ouvrir l'écran lorsque le joueur clique sur RÉGLAGES (`_mode` dit d'où : même rendu depuis
-- #308) ; `onClosed` est appelé une fois, à la fermeture de cette ouverture (retour au menu en partie).
function SettingsMenu.open(_mode: Mode, onClosed: (() -> ())?)
	if open then
		return
	end
	onceClosed = onClosed
	setOpen(true)
end

-- Cette méthode permet de fermer l'écran s'il est ouvert lorsque le joueur quitte la page ou lance une partie.
function SettingsMenu.close()
	setOpen(false)
end

-- Cette méthode permet de savoir si l'écran est ouvert lorsqu'un module doit s'y adapter.
function SettingsMenu.isOpen(): boolean
	return open
end

return SettingsMenu
