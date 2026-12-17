-- Réglages, refaits en #772 étape 4 (docs/ui.md « Réglages, Infos, Apprendre, Feedback » ; images
-- docs/ui/refonte/ecrans/Reglages.png, Reg-*.png, Jeu-Reglages.png ; cotes sources/Reglages.dc.html). Page à lire
-- (ReadingPage) : catégories dans la colonne de gauche, titre de la catégorie en capitales, lignes de 54 px dessous
-- (nom à gauche ; à droite segments côte à côte, curseur, pastilles de couleur ou touche), RÉTABLIR en bas (catégorie
-- ouverte seulement, jamais la langue ni la visée simplifiée). Deux présentations : « page » au menu (décor teinté et
-- barre du haut de MainMenu, pas de RETOUR) et « modal » en partie (InGameMenu pose le voile, libère la souris et route
-- les touches ; RETOUR à gauche de RÉTABLIR, chrono visible). Pour ajouter un réglage : une ligne dans `buildCategories`,
-- et un champ dans PlayerSettings s'il doit être conservé entre les sessions (LocalSettings, #100). Règles pures :
-- SettingsRules.
local Lighting = game:GetService("Lighting")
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
local ReadingPage = require(script.Parent.ReadingPage)
local SettingsRules = require(script.Parent.SettingsRules)
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts
local TS = UITheme.TextSize
local L = ReadingPage.L
local Rules = SettingsRules

export type Mode = SettingsRules.Mode

local SettingsMenu = {}

-- Hauteur visible des lignes d'une catégorie : jusqu'à 12 px au-dessus des boutons ; au-delà, la liste défile (Touches
-- avec beaucoup d'armes équipées)
local ROWS_HEIGHT = L.ButtonsY - L.RowsY - 12
local SCROLL_BAR = 4
-- Touche réglable (sources/Reglages.dc.html) : 48 px de large au moins, 40 de haut, 14 px de marge, BodyBold 20
local KEY_SIZE = Vector2.new(48, 40)
local KEY_PADDING = 14
local KEY_TEXT = UITheme.css(20)
-- Pastilles de couleur du viseur : 44 x 32, 14 px d'écart, 6 px de marge à droite ; choisie = anneau Veil de 3 px puis
-- anneau os de 3 px autour
local SWATCH_SIZE = Vector2.new(44, 32)
local SWATCH_GAP = 14
local SWATCH_RIGHT = 6
local SWATCH_RING = 3
local SWATCH_HIT = 44 -- hauteur de la zone cliquable d'une pastille (SPEC section 5 : 44 px au moins)
-- Aperçu du viseur (x = 1098 du bloc, 142 px) : « Aperçu », puis une case claire et une case sombre de 142 px, 8 px
-- d'écart ; viseur à sa taille réelle en px malgré l'échelle du bloc
local PREVIEW_X = 1098
local PREVIEW_WIDTH = 142
local PREVIEW_LABEL = 24
local PREVIEW_LABEL_GAP = 6
local PREVIEW_GAP = 8
local PREVIEW_LIGHT = Color3.fromRGB(221, 214, 202) -- #DDD6CA
local PREVIEW_DARK = Color3.fromRGB(29, 32, 36) -- #1D2024

-- `sync` montre une valeur reçue (chargement, autre écran) et applique son effet ; `reset` remet la valeur par défaut
type Row = { reset: () -> (), sync: (PlayerSettings.Settings) -> () }
type Category = { rows: ScrollingFrame, list: { Row }, rowCount: number, index: number }
-- Saisie d'une touche en cours : emplacement, rappel qui remet la ligne au repos
type Capture = { id: string, finish: () -> () }

local page: ReadingPage.Page?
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
local column: ReadingPage.Column
local setTitle: (fr: string) -> ()
local preview: Frame
local backButton: UIKit.Control
local selected = 1
local capture: Capture?
-- Traitement de la touche pressée pendant une saisie, par ligne de touche (KeyBinding.id)
local keyHandlers: { [string]: (Enum.KeyCode) -> () } = {}

-- Cette méthode permet d'enregistrer un réglage choisi par le joueur lorsqu'une ligne change de valeur à la souris, au
-- doigt, à la manette ou au clavier.
local function store(field: string, value: any)
	LocalSettings.update({ [field] = value })
end

-- Cette méthode permet de créer une ligne vide sous les lignes existantes d'une catégorie lorsqu'un réglage y est
-- ajouté ; renvoie la ligne et son nom.
local function makeRow(category: Category, name: string): (Frame, TextLabel)
	local index = category.rowCount
	category.rowCount += 1
	category.rows.CanvasSize = UDim2.fromOffset(0, Rules.rowY(category.rowCount))
	return ReadingPage.row(category.rows, name, Rules.rowY(index), nil, Rules.ROW_HEIGHT)
end

-- Cette méthode permet d'ajouter un réglage à curseur (piste, bouton rond, valeur à droite, saisissable au clavier) à
-- une catégorie lorsque l'écran est construit ; `field` est le champ de PlayerSettings, `effect` applique la valeur
-- (caméra) ; `decimals` règle l'affichage, `snap` garde aussi la valeur à cette précision.
local function addSlider(
	category: Category,
	name: string,
	field: string,
	range: { min: number, max: number, default: number },
	decimals: number,
	snap: boolean,
	effect: ((number) -> ())?
)
	local row = makeRow(category, name)
	local step = if snap then 10 ^ -decimals else nil
	local fmt = "%." .. decimals .. "f"
	local shown = range.default
	local slider: UIKit.Slider
	-- Cette méthode permet de poser une valeur et d'en appliquer l'effet lorsqu'elle change (joueur, chargement, RÉTABLIR).
	local function apply(value: number, save: boolean)
		shown = value
		if effect then
			effect(value)
		end
		if save then
			store(field, value)
		end
	end
	slider = UIKit.slider(row, {
		min = range.min,
		max = range.max,
		value = range.default,
		width = Rules.sliderWidth(category.index),
		step = step,
		format = function(value: number)
			return string.format(fmt, value)
		end,
		-- Valeur tapée (avec ou sans « % »), gardée à la précision affichée si `snap`
		parse = function(text: string): number?
			local typed = HUDRules.parsePercent(text)
			if typed and step then
				typed = math.round(typed / step) * step
			end
			return typed
		end,
		onChange = function(value: number)
			apply(value, true)
		end,
	}, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5) })
	table.insert(category.list, {
		reset = function()
			slider.setValue(range.default)
			apply(range.default, true)
		end,
		sync = function(settings)
			local value = (settings :: any)[field]
			if type(value) == "number" and value ~= shown then
				slider.setValue(value)
				apply(slider.getValue(), false)
			end
		end,
	})
end

-- Cette méthode permet d'ajouter un réglage à choix (toutes les options côte à côte, UIKit.optionPicker) à une catégorie
-- lorsque l'écran est construit ; `effect` applique la valeur (ombres) ; `keepOnReset` : RÉTABLIR ne touche pas à cette
-- ligne. Renvoie la ligne (sync) pour un suivi à part (langue, molette).
local function addPicker(
	category: Category,
	name: string,
	field: string,
	options: { SettingsRules.Option },
	default: any,
	effect: ((any) -> ())?,
	keepOnReset: boolean?
): Row
	local row = makeRow(category, name)
	local shown = default
	local picker: UIKit.OptionPicker
	-- Cette méthode permet de poser une valeur et d'en appliquer l'effet lorsqu'elle change (joueur, chargement, RÉTABLIR).
	local function apply(value: any, save: boolean)
		shown = value
		if effect then
			effect(value)
		end
		if save then
			store(field, value)
		end
	end
	picker = UIKit.optionPicker(row, options, default, function(value: any)
		apply(value, true)
	end, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5) })
	local entry: Row = {
		reset = function()
			if not keepOnReset then
				picker.setValue(default)
				apply(default, true)
			end
		end,
		-- Un champ resté à nil (ombres jamais choisies) garde la valeur affichée
		sync = function(settings)
			local value = Rules.optionValue(options, (settings :: any)[field])
			if value ~= nil and value ~= shown then
				picker.setValue(value)
				apply(value, false)
			end
		end,
	}
	table.insert(category.list, entry)
	return entry
end

-- Cette méthode permet d'ajouter la couleur du viseur (six pastilles, la choisie entourée d'un anneau os) à la catégorie
-- Viseur lorsque l'écran est construit.
local function addColorRow(category: Category)
	local row = makeRow(category, "Couleur")
	local palette = UITheme.CrosshairPalette
	local default = PlayerSettings.CROSSHAIR.color
	local count = #palette
	local holder = UIKit.frame({
		Name = "Swatches",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -SWATCH_RIGHT, 0.5, 0),
		Size = UDim2.fromOffset(count * SWATCH_SIZE.X + (count - 1) * SWATCH_GAP, SWATCH_HIT),
		Parent = row,
	})
	local shown = default
	local rings: { [string]: { Frame } } = {}
	-- Cette méthode permet d'entourer la pastille choisie lorsque la couleur change.
	local function paint()
		for id, frames in rings do
			for _, frame in frames do
				frame.Visible = id == shown
			end
		end
	end
	-- Cette méthode permet de poser une couleur lorsqu'elle change (joueur, chargement, RÉTABLIR).
	local function apply(id: string, save: boolean)
		shown = id
		paint()
		if save then
			store("crosshairColor", id)
		end
	end
	for index, entry in palette do
		local hit = UIKit.button({
			Name = entry.id,
			Text = "",
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset((index - 1) * (SWATCH_SIZE.X + SWATCH_GAP), 0),
			Size = UDim2.new(0, SWATCH_SIZE.X, 1, 0),
			Parent = holder,
		})
		local outer = SWATCH_RING * 2
		local ringBone = UIKit.frame({
			Name = "RingBone",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(SWATCH_SIZE.X + 2 * outer, SWATCH_SIZE.Y + 2 * outer),
			BackgroundColor3 = C.Bone,
			Visible = false,
			ZIndex = 1,
			Parent = hit,
		})
		local ringVeil = UIKit.frame({
			Name = "RingVeil",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(SWATCH_SIZE.X + 2 * SWATCH_RING, SWATCH_SIZE.Y + 2 * SWATCH_RING),
			BackgroundColor3 = C.Veil,
			Visible = false,
			ZIndex = 2,
			Parent = hit,
		})
		UIKit.frame({
			Name = "Swatch",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(SWATCH_SIZE.X, SWATCH_SIZE.Y),
			BackgroundColor3 = entry.color,
			ZIndex = 3,
			Parent = hit,
		})
		rings[entry.id] = { ringBone, ringVeil }
		UIKit.setFocusRing(hit)
		UIKit.bindStates(hit, function() end)
		hit.Activated:Connect(function()
			if shown ~= entry.id then
				apply(entry.id, true)
			end
		end)
	end
	paint()
	table.insert(category.list, {
		reset = function()
			apply(default, true)
		end,
		sync = function(settings)
			local id = settings.crosshairColor
			if rings[id] and id ~= shown then
				apply(id, false)
			end
		end,
	})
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

-- Ligne de touche réglable (emplacement d'arme, masquage du HUD) : `id` unique de la ligne, `current` donne la touche
-- affichée, `assign` le changement de réglages d'une touche choisie (ou nil et la raison du refus), `reset` celui du
-- retour aux touches par défaut.
type KeyBinding = {
	id: string,
	current: () -> string,
	assign: (keyName: string) -> ({ [string]: any }?, string?),
	reset: () -> { [string]: any },
}

-- Cette méthode permet d'ajouter une ligne de touche réglable (nom, touche en boîte os) lorsque l'écran est construit :
-- un clic sur la touche attend la suivante (« Appuie… » en ambre), Échap annule, une touche refusée affiche son motif
-- 1,5 s dans la boîte.
local function addKeyBinding(category: Category, name: string, binding: KeyBinding): (() -> (), Frame, TextLabel)
	local id = binding.id
	local row, label = makeRow(category, name)
	local box = UIKit.keyBox(row, LocalSettings.keyText(binding.current()), {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(KEY_SIZE.X, KEY_SIZE.Y),
		TextSize = KEY_TEXT,
	}, KEY_PADDING)

	-- Cette méthode permet de reposer la touche affichée lorsque les réglages changent, sauf pendant la saisie de la ligne.
	local function refresh()
		if not (capture and capture.id == id) then
			box.setKey(LocalSettings.keyText(binding.current()))
		end
	end

	box.onActivated(function()
		endCapture()
		capture = {
			id = id,
			finish = function()
				box.setWaiting(false)
				refresh()
			end,
		}
		box.setWaiting(true)
	end)

	-- Cette méthode permet de traiter la touche pressée pendant la saisie de cette ligne : touche acceptée (échange
	-- éventuel entre deux emplacements), ou motif du refus affiché un instant en gardant la saisie ouverte.
	keyHandlers[id] = function(keyCode: Enum.KeyCode)
		local patch, reason = binding.assign(keyCode.Name)
		if patch then
			endCapture()
			LocalSettings.update(patch)
			return
		end
		box.refuse(Rules.refusalText(reason))
	end

	table.insert(category.list, {
		reset = function()
			endCapture()
			LocalSettings.update(binding.reset())
		end,
		sync = function() end, -- suivi par LocalSettings.onChanged (refresh)
	})
	return refresh, row, label
end

-- Cette méthode permet de décrire la ligne d'un emplacement de la barre d'armes lorsque la catégorie Touches est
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

-- Cette méthode permet de lister les noms des armes équipées (#280 : une par emplacement) dans l'ordre de la barre
-- lorsque la catégorie Touches est construite ou que l'équipement change (MAX_ROWS au plus).
local function weaponNames(): { string }
	local ordered = LocalInventory.equippedTools()
	return table.move(ordered, 1, math.min(#ordered, PlayerSettings.MAX_ROWS), 1, {})
end

-- Cette méthode permet de créer une catégorie (lignes défilantes sous le titre) lorsque l'écran est construit.
local function addCategory(block: Frame): Category
	local index = #categories + 1
	local rows = UIKit.create("ScrollingFrame", {
		Name = Rules.CATEGORIES[index],
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(L.MainX, L.RowsY),
		Size = UDim2.fromOffset(Rules.rowWidth(index), ROWS_HEIGHT),
		CanvasSize = UDim2.fromOffset(0, 0),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = SCROLL_BAR,
		ScrollBarImageColor3 = C.Bone,
		VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar,
		Visible = false,
		Parent = block,
	}) :: ScrollingFrame
	local category: Category = { rows = rows, list = {}, rowCount = 0, index = index }
	categories[index] = category
	return category
end

-- Cette méthode permet de construire la catégorie Touches (molette sur une ligne, puis une touche par arme équipée et
-- celle du HUD) lorsque l'écran est initialisé ; les lignes de touches suivent chaque changement (échange entre deux
-- emplacements, chargement, RÉTABLIR, équipement).
local function buildKeysCategory(block: Frame)
	local keys = addCategory(block)
	-- Une seule ligne pour la molette (même réglage `wheel`, mêmes trois valeurs qu'avant la refonte)
	addPicker(keys, "Arme suivante à la molette", "wheel", Rules.WHEEL_OPTIONS, PlayerSettings.DEFAULT_WHEEL)
	local refreshers = {}
	local slotRows: { { row: Frame, label: TextLabel } } = {}
	local firstSlotRow = keys.rowCount
	for slot = 1, math.min(#InventoryRules.SLOTS, PlayerSettings.MAX_ROWS) do
		local refresh, row, label = addKeyBinding(keys, KEY_ROW_TEMPLATE, slotBinding(slot))
		table.insert(refreshers, refresh)
		table.insert(slotRows, { row = row, label = label })
	end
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
				entry.row.Position = UDim2.fromOffset(0, Rules.rowY(nextRow))
				nextRow += 1
			end
			if not name and capture and capture.id == "slot" .. slot then
				endCapture()
			end
			local weapon = if name then HUDRules.weaponLabel(name) else ""
			Locale.apply(entry.label, KEY_ROW_TEMPLATE, { slot = slot, name = weapon })
			entry.row.Name = Locale.translate("fr", KEY_ROW_TEMPLATE, { slot = slot, name = weapon })
		end
		hudRow.Position = UDim2.fromOffset(0, Rules.rowY(nextRow))
		keys.rows.CanvasSize = UDim2.fromOffset(0, Rules.rowY(nextRow + 1))
	end
	relabel()
	LocalInventory.onChanged(relabel)
	LocalSettings.onChanged(function()
		for _, refresh in refreshers do
			refresh()
		end
	end)
end

-- Cette méthode permet de construire l'aperçu du viseur (« Aperçu », case claire puis case sombre) à droite des lignes
-- de Viseur lorsque l'écran est initialisé ; le viseur y est à sa taille réelle en px malgré l'échelle du bloc.
local function buildCrosshairPreview(block: Frame)
	preview = UIKit.frame({
		Name = "Preview",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(PREVIEW_X, L.RowsY),
		Size = UDim2.fromOffset(PREVIEW_WIDTH, PREVIEW_LABEL + PREVIEW_LABEL_GAP + 2 * PREVIEW_WIDTH + PREVIEW_GAP),
		Visible = false,
		Parent = block,
	})
	local label = UIKit.text({
		Name = "Label",
		FontFace = F.BodyBold,
		TextSize = TS.Detail,
		TextColor3 = C.TextSoft,
		Size = UDim2.new(1, 0, 0, PREVIEW_LABEL),
		Parent = preview,
	})
	Locale.apply(label, "Aperçu")
	local redraws: { (PlayerSettings.Settings) -> () } = {}
	for i, background in { PREVIEW_LIGHT, PREVIEW_DARK } do
		local pane = UIKit.frame({
			Name = if i == 1 then "Light" else "Dark",
			Position = UDim2.fromOffset(0, PREVIEW_LABEL + PREVIEW_LABEL_GAP + (i - 1) * (PREVIEW_WIDTH + PREVIEW_GAP)),
			Size = UDim2.fromOffset(PREVIEW_WIDTH, PREVIEW_WIDTH),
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
		-- Cette méthode permet d'annuler l'échelle du bloc (attribut Scale de UIKit.menuBlock) sur le viseur de l'aperçu
		-- lorsque la fenêtre change.
		local function unscale()
			local s = block:GetAttribute("Scale")
			scale.Scale = if type(s) == "number" and s > 0 then 1 / s else 1
		end
		unscale()
		block:GetAttributeChangedSignal("Scale"):Connect(unscale)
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

-- Cette méthode permet de construire la catégorie Viseur (#251 : visée simplifiée, puis style du viseur) lorsque l'écran
-- est initialisé ; RÉTABLIR y remet le style d'origine sans couper la visée simplifiée.
local function buildCrosshairCategory(block: Frame)
	local crosshair = addCategory(block)
	local defaults = PlayerSettings.CROSSHAIR
	addPicker(crosshair, "Visée simplifiée", "simpleAim", Rules.toggle("Activée", "Coupée"), false, nil, true)
	addColorRow(crosshair)
	addSlider(crosshair, "Longueur", "crosshairLength", defaults.length, 0, true)
	addSlider(crosshair, "Épaisseur", "crosshairThickness", defaults.thickness, 0, true)
	addSlider(crosshair, "Écart central", "crosshairGap", defaults.gap, 0, true)
	local shown = Rules.toggle("Affiché", "Masqué")
	addPicker(crosshair, "Point central", "crosshairDot", shown, defaults.dot)
	addPicker(crosshair, "Contour", "crosshairOutline", shown, defaults.outline)
	addSlider(crosshair, "Opacité", "crosshairOpacity", defaults.opacity, 2, true)
	buildCrosshairPreview(block)
end

-- Cette méthode permet de construire les catégories et leurs réglages, dans l'ordre de SettingsRules.CATEGORIES,
-- lorsque l'écran est initialisé.
local function buildCategories(block: Frame)
	-- Général (#518) : langue (gardée par RÉTABLIR : rétablir l'affichage ne doit pas changer la langue sous les yeux du
	-- joueur ; sans choix, celle du compte Roblox), conseils de l'écran de mort (#291), démo de l'entraînement (#345)
	local general = addCategory(block)
	local languages = {}
	for i, language in Locale.LANGUAGES do
		languages[i] = { label = Rules.LANGUAGE_NAMES[language] or language, value = language }
	end
	local languageRow = addPicker(general, "Langue", "language", languages, Locale.get(), nil, true)
	-- La langue affichée peut changer sans le joueur (langue du compte au démarrage, réglages chargés) : la ligne la suit
	Locale.onChanged(function(language)
		languageRow.sync({ language = language } :: any)
	end)
	addPicker(
		general,
		"Conseils après une élimination",
		"deathTips",
		Rules.toggle("Activés", "Coupés"),
		PlayerSettings.DEFAULT_DEATH_TIPS
	)
	addPicker(
		general,
		"Démo d'entraînement",
		"trainingDemo",
		Rules.toggle("Affichée", "Masquée"),
		PlayerSettings.DEFAULT_TRAINING_DEMO
	)

	-- Souris : sensibilité, puis multiplicateur appliqué en plus du ratio du zoom (#115)
	local mouse = addCategory(block)
	addSlider(
		mouse,
		"Sensibilité",
		"sensitivity",
		{
			min = CameraConfig.SENS_MIN,
			max = CameraConfig.SENS_MAX,
			default = CameraConfig.DEFAULT_SENS,
		},
		2,
		false,
		function(v)
			if fpsCamRef then
				fpsCamRef.setSensitivity(v)
			end
		end
	)
	addSlider(
		mouse,
		"Multiplicateur lunette",
		"scopeMultiplier",
		{
			min = CameraConfig.SCOPE_SENS_MIN,
			max = CameraConfig.SCOPE_SENS_MAX,
			default = CameraConfig.SCOPE_SENS_MULT,
		},
		2,
		false,
		function(v)
			if fpsCamRef then
				fpsCamRef.setScopeMultiplier(v)
			end
		end
	)

	-- Manette : visée au stick droit (#276), multiplicateur de CameraConfig.GAMEPAD_TURN_RATE
	local gamepad = addCategory(block)
	addSlider(
		gamepad,
		"Sensibilité",
		"gamepadSensitivity",
		{
			min = CameraConfig.GAMEPAD_SENS_MIN,
			max = CameraConfig.GAMEPAD_SENS_MAX,
			default = CameraConfig.GAMEPAD_SENS,
		},
		2,
		false,
		function(v)
			if fpsCamRef then
				fpsCamRef.setGamepadSensitivity(v)
			end
		end
	)

	-- Mouvement : auto-bhop (#255), BhopSystem suit LocalSettings
	local movement = addCategory(block)
	addPicker(movement, "Auto-bhop", "autoBhop", Rules.toggle("Activé", "Coupé"), PlayerSettings.DEFAULT_AUTO_BHOP)

	-- Son (#249, #405, #146, #286) en pourcents entiers ; SoundChannels et MusicPlayer suivent LocalSettings
	local audio = addCategory(block)
	local volume = PlayerSettings.VOLUME
	addSlider(audio, "Volume général", "volumeMaster", volume, 0, true)
	addSlider(audio, "Volume des armes", "volumeWeapons", volume, 0, true)
	addSlider(audio, "Volume des annonces", "volumeAnnouncer", volume, 0, true)
	addSlider(audio, "Volume des pas", "volumeFootsteps", volume, 0, true)
	addPicker(audio, "Musique", "music", Rules.toggle("Activée", "Coupée"), PlayerSettings.DEFAULT_MUSIC)
	addSlider(audio, "Musique au menu", "volumeMusicMenu", PlayerSettings.MUSIC_MENU_VOLUME, 0, true)
	addSlider(audio, "Musique en partie", "volumeMusicGame", PlayerSettings.MUSIC_GAME_VOLUME, 0, true)

	buildKeysCategory(block)

	-- Graphismes : ombres du soleil sur ce poste (#88, défaut : l'état de la place), affichage des touches (#197),
	-- échelle du HUD (#250, relayée par init.client à UIKit.setHudScale)
	local graphics = addCategory(block)
	addPicker(graphics, "Ombres", "shadows", Rules.toggle("Activées", "Coupées"), Lighting.GlobalShadows, function(v)
		Lighting.GlobalShadows = v
	end)
	addPicker(
		graphics,
		"Affichage des touches",
		"keyDisplay",
		Rules.KEY_DISPLAY_OPTIONS,
		PlayerSettings.DEFAULT_KEY_DISPLAY
	)
	addSlider(graphics, "Échelle du HUD", "hudScale", PlayerSettings.HUD_SCALE, 0, true)

	buildCrosshairCategory(block)
end

-- Cette méthode permet d'afficher les lignes de la catégorie choisie, son titre et l'aperçu du viseur s'il le faut
-- lorsque le joueur clique sur une catégorie ou rouvre l'écran ; une saisie de touche en cours est annulée.
local function selectCategory(index: number)
	endCapture()
	selected = index
	for i, category in categories do
		category.rows.Visible = i == index
	end
	preview.Visible = index == Rules.CROSSHAIR_CATEGORY
	column.setActive(index)
	setTitle(Rules.CATEGORIES[index])
end

-- Cette méthode permet de remettre aux valeurs par défaut les réglages de la catégorie affichée lorsque le joueur clique
-- sur RÉTABLIR.
local function resetCategory()
	for _, row in categories[selected].list do
		row.reset()
	end
end

-- Cette méthode permet d'ouvrir ou fermer l'écran lorsque le joueur clique sur Réglages, RETOUR, ou que le menu le
-- ferme ; à la fermeture, le rappel de l'ouverture en cours puis celui du menu principal sont prévenus.
local function setOpen(state: boolean, mode: Mode?)
	local built = page
	if not built or state == open then
		return
	end
	open = state
	if state then
		backButton.Instance.Visible = Rules.showsBack(mode or "page")
		selectCategory(selected)
		built.show()
	else
		endCapture()
		built.hide()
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

-- Cette méthode permet de poser RETOUR (en partie seulement) puis RÉTABLIR, boutons secondaires à y = 632, lorsque
-- l'écran est construit.
local function buildButtons(block: Frame)
	local row = ReadingPage.buttonRow(block, L.MainX)
	backButton = UIKit.secondaryButton(row, "RETOUR", { Name = "Back", LayoutOrder = 1, Visible = false })
	Locale.apply(backButton.Instance, "RETOUR")
	backButton.onActivated(function()
		setOpen(false)
	end)
	local reset = UIKit.secondaryButton(row, "RÉTABLIR", { Name = "Reset", LayoutOrder = 2 })
	Locale.apply(reset.Instance, "RÉTABLIR")
	reset.onActivated(resetCategory)
end

-- Cette méthode permet de construire l'écran lorsque le client démarre (touches routées par InGameMenu).
function SettingsMenu.init(fpsCam: typeof(fpsCamRef))
	if page then
		return
	end
	fpsCamRef = fpsCam

	-- Au-dessus du voile du menu en partie (2), sous la barre du haut du menu (4)
	local built = ReadingPage.new("SettingsMenu", 3)
	page = built
	local block = built.block
	column = ReadingPage.column(block, Rules.CATEGORIES, selectCategory)
	local _, titleSetter = ReadingPage.title(block, UDim2.fromOffset(L.MainX, L.TitleY), L.MainWidth)
	setTitle = titleSetter
	buildCategories(block)
	buildButtons(block)
	selectCategory(1)
	-- Réglages arrivés du serveur, ou changés ailleurs (démo d'entraînement depuis le menu en partie) : chaque ligne les
	-- affiche et applique leur effet (caméra, ombres)
	-- Cette méthode permet de reporter des réglages sur toutes les lignes lorsqu'ils arrivent ou changent.
	local function syncAll(settings: PlayerSettings.Settings)
		for _, category in categories do
			for _, row in category.list do
				row.sync(settings)
			end
		end
	end
	LocalSettings.onLoaded(syncAll)
	LocalSettings.onChanged(syncAll)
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

-- Cette méthode permet d'ouvrir l'écran lorsque le joueur clique sur Réglages : `mode` « page » au menu (sans RETOUR),
-- « modal » en partie (avec RETOUR) ; `onClosed` est appelé une fois, à la fermeture de cette ouverture.
function SettingsMenu.open(mode: Mode, onClosed: (() -> ())?)
	if open then
		return
	end
	onceClosed = onClosed
	setOpen(true, mode)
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
