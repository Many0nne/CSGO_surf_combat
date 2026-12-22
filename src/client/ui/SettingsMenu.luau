-- Réglages : logique de l'écran (valeurs, enregistrement, saisie des touches), dessinée par deux habillages
-- (SettingsRules.Skin) qui portent chacun leurs propres lignes. « page » : onglet RÉGLAGES du menu principal, charte
-- « Podium » (SettingsPodium, maquette H-Reglages). « modal » : ouvert depuis le menu en partie (InGameMenu, #157, qui
-- pose le voile sombre, libère la souris et route les touches), présentation d'avant Podium (SettingsModal) jusqu'à la
-- refonte du menu en partie. Les deux à la souris système (#130). Pour ajouter un réglage : une entrée dans
-- `buildCategories`, et un champ dans PlayerSettings s'il doit être conservé entre les sessions (LocalSettings, #100).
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
local ScopeOverlay = require(script.Parent.ScopeOverlay)
local SettingsModal = require(script.Parent.SettingsModal)
local SettingsPodium = require(script.Parent.SettingsPodium)
local SettingsRules = require(script.Parent.SettingsRules)
local UIKit = require(script.Parent.UIKit)

export type Mode = "page" | "modal"

local SettingsMenu = {}

local KEY_HINT_TIME = 1.5 -- s d'affichage du refus d'une touche (« RÉSERVÉE AU JEU »)

-- `sync` reporte sur la ligne les réglages sauvegardés (chargement, ouverture d'un habillage) ; `visible` dit si la
-- ligne est montrée (compte d'options)
type Row = { reset: () -> (), sync: (PlayerSettings.Settings) -> (), frame: Frame }
type Category = {
	title: string,
	box: SettingsRules.CategoryFrame,
	list: { Row },
	rowCount: number,
	hasKeys: boolean,
	hasChoices: boolean,
}
-- Une présentation construite : son habillage, ses catégories, la catégorie affichée et de quoi la marquer
type View = {
	skin: SettingsRules.Skin,
	categories: { Category },
	selected: number,
	mark: ((number, string?) -> ())?,
}
-- Saisie d'une touche en cours : ligne (habillage compris), rappel qui remet la ligne au repos
type Capture = { id: string, finish: () -> () }

local views: { [string]: View } = {} -- par Mode
local current: View? -- présentation construite en ce moment (buildCategories), puis celle qui est ouverte
local openMode: Mode? = nil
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
-- Vrai pendant la construction et le report des réglages chargés : les lignes appliquent leur valeur sans la renvoyer
-- comme un choix du joueur (LocalSettings garderait sinon les valeurs par défaut à la place des réglages sauvegardés)
local syncing = false
local capture: Capture?
-- Traitement de la touche pressée pendant une saisie, par ligne de touche (habillage + KeyBinding.id)
local keyHandlers: { [string]: (Enum.KeyCode) -> () } = {}

-- Cette méthode permet d'enregistrer un réglage choisi par le joueur lorsqu'une ligne change de valeur, sauf pendant
-- la construction de l'écran ou le report des réglages chargés.
local function store(field: string, value: any)
	if not syncing then
		LocalSettings.update({ [field] = value })
	end
end

-- Cette méthode permet de lancer `fn` sans que les lignes n'enregistrent rien lorsque des réglages sont reportés
-- (chargement, autre habillage, langue).
local function quietly(fn: () -> ())
	local was = syncing
	syncing = true
	fn()
	syncing = was
end

-- Cette méthode permet de renvoyer la présentation en construction lorsqu'une ligne s'y ajoute.
local function view(): View
	assert(current, "SettingsMenu : aucune présentation en construction")
	return current
end

-- Cette méthode permet de créer une ligne vide sous les lignes existantes d'une catégorie lorsqu'un réglage y est
-- ajouté ; renvoie la ligne et son nom.
local function makeRow(category: Category, name: string): (Frame, TextLabel)
	local index = category.rowCount
	category.rowCount += 1
	return view().skin.row(category.box, index, name)
end

-- Cette méthode permet d'ajouter un réglage à curseur à une catégorie lorsque l'écran est construit : un clic place la
-- valeur, puis la poignée se glisse, la valeur s'édite aussi au clavier ; `field` est le champ de PlayerSettings où la
-- valeur est conservée ; `snap` garde la valeur à la précision affichée ; `percent` affiche « 50 % » (pourcents
-- entiers, #282).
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
	local parts = view().skin.slider(row, label)
	local valBox = parts.valueBox

	-- Cette méthode permet d'appliquer une valeur (bornée, arrondie si `snap`) lorsque le joueur glisse, clique, tape
	-- une valeur ou que des réglages sont reportés.
	local function applyValue(v: number)
		-- `snap` (viseur) : valeur gardée à la précision affichée ; les sensibilités gardent la leur (valeurs sauvegardées)
		if snap then
			v = math.round(v * 10 ^ decimals) / 10 ^ decimals
		end
		v = math.clamp(v, minVal, maxVal)
		currentVal = v
		parts.paint(SettingsRules.fraction(v, minVal, maxVal))
		valBox.Text = display(v)
		onChange(v)
		store(field, v)
	end

	valBox.FocusLost:Connect(function()
		local num = if percent then HUDRules.parsePercent(valBox.Text) else tonumber(valBox.Text)
		if num then
			applyValue(num)
		else
			valBox.Text = display(currentVal)
		end
	end)

	-- Cette méthode permet de lire la valeur sous la souris (bord gauche du repère = minimum) lorsqu'elle clique ou glisse.
	local function valueFromMouse(inputPos: Vector3): number
		local absPos = parts.track.AbsolutePosition
		local absSize = parts.track.AbsoluteSize
		local t = math.clamp((inputPos.X - absPos.X) / absSize.X, 0, 1)
		return minVal + (maxVal - minVal) * t
	end

	local dragging = false
	parts.hit.InputBegan:Connect(function(inp)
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
		frame = row,
		reset = function()
			applyValue(default)
		end,
		sync = function(settings)
			local value = (settings :: any)[field]
			if type(value) == "number" then
				applyValue(value)
			end
		end,
	})
end

-- Cette méthode permet d'ajouter un réglage à choix fermé (« ‹ VALEUR › », en boucle) à une catégorie lorsque l'écran
-- est construit ; `options` (libellé, valeur, couleur ou icône en option), `field` (champ de PlayerSettings), `width`
-- (largeur de la valeur dans la présentation modale) ; `keepOnReset` : RÉTABLIR ne touche pas à cette ligne ; `keycap` :
-- la page Podium montre la valeur en touche (gestes de molette de TOUCHES).
local function addPicker(
	category: Category,
	name: string,
	field: string,
	options: { SettingsRules.PickerOption },
	initial: number,
	default: number,
	onChange: (any) -> (),
	width: number?,
	keepOnReset: boolean?,
	keycap: boolean?
)
	local currentIndex = initial
	local row = makeRow(category, name)
	local show: (number) -> ()

	-- Cette méthode permet d'afficher et d'appliquer l'option `index` (en boucle) lorsque le joueur clique une flèche ou
	-- que des réglages sont reportés.
	local function apply(index: number)
		currentIndex = (index - 1) % #options + 1
		show(currentIndex)
		onChange(options[currentIndex].value)
		store(field, options[currentIndex].value)
	end

	show = view().skin.picker(row, options, width, keycap == true, function(step: number)
		apply(currentIndex + step)
	end)
	if keycap then
		category.hasKeys = true
	else
		category.hasChoices = true
	end
	apply(initial)
	table.insert(category.list, {
		frame = row,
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
	local skin = view().skin
	local id = skin.name .. ":" .. binding.id
	local row, label = makeRow(category, name)
	category.hasKeys = true
	local parts: SettingsRules.KeyParts
	local hintToken = 0

	-- Cette méthode permet de reposer la touche affichée lorsque les réglages changent, sauf pendant la saisie de la ligne.
	local function refresh()
		if not (capture and capture.id == id) then
			parts.setText(LocalSettings.keyText(binding.current()))
		end
	end

	parts = skin.key(row, LocalSettings.keyText(binding.current()), function()
		endCapture()
		capture = {
			id = id,
			finish = function()
				parts.setHint("")
				parts.setSelected(false)
				refresh()
			end,
		}
		parts.setSelected(true)
		parts.setText("APPUIE…")
	end)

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
		parts.setHint((KEY_REFUSALS :: any)[reason] or "TOUCHE NON PROPOSÉE")
		task.delay(KEY_HINT_TIME, function()
			if token == hintToken then
				parts.setHint("")
			end
		end)
	end

	table.insert(category.list, {
		frame = row,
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

-- Cette méthode permet de compter les lignes montrées d'une catégorie et de l'écrire dans la colonne lorsqu'elle est
-- posée ou qu'une ligne apparaît ou disparaît.
local function updateCount(target: View, index: number)
	local count = 0
	for _, row in target.categories[index].list do
		if row.frame.Visible then
			count += 1
		end
	end
	target.skin.setCount(index, count)
end

-- Cette méthode permet de donner l'aide d'une catégorie (touches à cliquer, choix ‹ ›) lorsqu'elle est affichée.
local function hintOf(category: Category): string?
	return SettingsRules.hint(category.hasKeys, category.hasChoices)
end

-- Cette méthode permet d'afficher les lignes de la catégorie choisie et de la marquer lorsque le joueur clique sur une
-- catégorie ou rouvre l'écran.
local function selectCategory(target: View, index: number)
	target.selected = index
	for i, category in target.categories do
		category.box.frame.Visible = i == index
	end
	if target.mark then
		target.mark(index, hintOf(target.categories[index]))
	end
end

-- Cette méthode permet de créer une catégorie (conteneur de lignes de l'habillage) lorsque l'écran est construit ; ses
-- lignes sont posées ensuite. `preview` : VISEUR, qui fait de la place à l'aperçu.
local function addCategory(title: string, preview: boolean?): Category
	local target = view()
	local category: Category = {
		title = title,
		box = target.skin.category(title, preview == true),
		list = {},
		rowCount = 0,
		hasKeys = false,
		hasChoices = false,
	}
	table.insert(target.categories, category)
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
local function buildKeysCategory()
	local target = view()
	local keys = addCategory("TOUCHES")
	local keysIndex = #target.categories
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
		addPicker(keys, wheelRow.name, "wheel", wheelRow.options, default, default, function() end, 150, false, true)
		table.insert(wheelSyncs, keys.list[#keys.list].sync)
	end
	LocalSettings.onChanged(function(settings)
		quietly(function()
			for _, sync in wheelSyncs do
				sync(settings)
			end
		end)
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
				entry.row.Position = UDim2.fromOffset(0, target.skin.rowY(keys.box, nextRow))
				nextRow += 1
			end
			if not name and capture and capture.id == target.skin.name .. ":slot" .. slot then
				endCapture()
			end
			local weapon = if name then HUDRules.weaponLabel(name) else ""
			Locale.apply(entry.label, KEY_ROW_TEMPLATE, { slot = slot, name = weapon })
			entry.row.Name = keyRowName(slot, weapon)
		end
		hudRow.Position = UDim2.fromOffset(0, target.skin.rowY(keys.box, nextRow))
		updateCount(target, keysIndex)
	end
	relabel()
	LocalInventory.onChanged(relabel)
	LocalSettings.onChanged(function()
		for _, refresh in refreshers do
			refresh()
		end
	end)
end

-- Cette méthode permet de construire l'aperçu du viseur (une case claire, une case sombre) lorsque la catégorie VISEUR
-- est construite ; le viseur y est à sa taille réelle en px malgré la mise à l'échelle de l'écran.
local function buildCrosshairPreview(category: Category)
	-- Mise à l'échelle de l'écran (attribut Scale de la racine de l'habillage) compensée : le viseur garde ses px comme en jeu
	local root = view().skin.root
	local redraws: { (PlayerSettings.Settings) -> () } = {}
	for i, center in view().skin.preview(category.box) do
		local scale = UIKit.create("UIScale", { Parent = center })
		-- Cette méthode permet d'annuler l'échelle de l'écran sur le viseur de l'aperçu lorsque la résolution change.
		local function unscale()
			local s = root:GetAttribute("Scale")
			scale.Scale = if type(s) == "number" and s > 0 then 1 / s else 1
		end
		unscale()
		root:GetAttributeChangedSignal("Scale"):Connect(unscale)
		redraws[i] = Crosshair.mount(center)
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
local function buildCrosshairCategory(): Category
	local crosshair = addCategory("VISEUR", true)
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

-- Cette méthode permet de poser une ligne de couleur de la lunette (palette UITheme.ScopePalette, libellé dans sa
-- teinte, le noir en blanc) lorsque la catégorie LUNETTE est construite.
local function addScopeColor(category: Category, name: string, field: string, default: string)
	local options = {}
	local index = 1
	for i, entry in UITheme.ScopePalette do
		options[i] = { label = entry.label, value = entry.id, color = if entry.plain then nil else entry.color }
		if entry.id == default then
			index = i
		end
	end
	addPicker(category, name, field, options, index, index, function() end)
end

-- Cette méthode permet de construire la catégorie LUNETTE (fils et point de la lunette des armes à scope, séparés du
-- viseur) et son aperçu lorsque l'écran est initialisé ; RÉTABLIR y remet la lunette d'origine.
local function buildScopeCategory()
	local scope = addCategory("LUNETTE", true)
	local defaults = PlayerSettings.SCOPE
	addScopeColor(scope, "Couleur des fils", "scopeColor", defaults.color)
	for _, size in
		{
			{ name = "Épaisseur", field = "scopeThickness", range = defaults.thickness },
			{ name = "Écart central", field = "scopeGap", range = defaults.gap },
		}
	do
		local range = size.range
		addSlider(scope, size.name, size.field, range.min, range.max, range.default, 0, function() end, true)
	end
	local showOptions = { { label = "AFFICHÉ", value = true }, { label = "MASQUÉ", value = false } }
	local dotDefault = if defaults.dot then 1 else 2
	addPicker(scope, "Point central", "scopeDot", showOptions, dotDefault, dotDefault, function() end)
	local dotSize = defaults.dotSize
	addSlider(
		scope,
		"Taille du point",
		"scopeDotSize",
		dotSize.min,
		dotSize.max,
		dotSize.default,
		0,
		function() end,
		true
	)
	addScopeColor(scope, "Couleur du point", "scopeDotColor", defaults.dotColor)

	-- Aperçu : le centre de la lunette à sa taille en jeu (la lunette et les Réglages ont la même échelle Podium), fils
	-- d'un bord à l'autre de chaque case, sur fond clair et sombre
	local redraws: { (PlayerSettings.Settings) -> () } = {}
	for i, center in view().skin.preview(scope.box) do
		redraws[i] = ScopeOverlay.mount(center.Parent :: GuiObject)
	end
	-- Cette méthode permet de redessiner l'aperçu de la lunette lorsque son réglage change (curseur, choix, chargement).
	local function redraw(settings: PlayerSettings.Settings)
		for _, redrawPane in redraws do
			redrawPane(settings)
		end
	end
	redraw(LocalSettings.get())
	LocalSettings.onChanged(redraw)
end

-- Cette méthode permet de construire les catégories et leurs réglages de la présentation en construction lorsque
-- l'écran est initialisé ; une catégorie sans réglage n'est pas créée.
local function buildCategories()
	-- GÉNÉRAL (#518) : en tête, ouvert par défaut, réglages qui ne sont ni des contrôles, ni du son, ni de l'affichage
	-- (choix de l'utilisateur : la langue n'avait rien à faire dans GRAPHISMES, les aides non plus)
	local general = addCategory("GÉNÉRAL")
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
		quietly(function()
			languageRow.sync({ language = language } :: any)
		end)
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

	local mouse = addCategory("SOURIS")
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
	local gamepad = addCategory("MANETTE")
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
	local movement = addCategory("MOUVEMENT")
	local bhopDefault = if PlayerSettings.DEFAULT_AUTO_BHOP then 1 else 2
	addPicker(movement, "Auto-bhop", "autoBhop", bhopOptions, bhopDefault, bhopDefault, function() end, 150)

	-- Volume (#249) en pourcents entiers : général (tous les sons), armes, annonces et pas (en plus du général) ; SoundChannels suit LocalSettings
	local audio = addCategory("SON")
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

	buildKeysCategory()

	local graphics = addCategory("GRAPHISMES")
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

	buildCrosshairPreview(buildCrosshairCategory())
	buildScopeCategory()
end

-- Cette méthode permet de remettre aux valeurs par défaut les réglages de la catégorie affichée lorsque le joueur clique
-- sur RÉTABLIR.
local function resetCategory(target: View)
	for _, row in target.categories[target.selected].list do
		row.reset()
	end
end

-- Cette méthode permet de reporter les réglages en cours sur toutes les lignes d'une présentation lorsqu'ils arrivent
-- du serveur ou qu'elle s'ouvre (l'autre présentation a pu les changer), sans rien renvoyer au serveur.
local function syncView(target: View, settings: PlayerSettings.Settings)
	quietly(function()
		for _, category in target.categories do
			for _, row in category.list do
				row.sync(settings)
			end
		end
	end)
end

-- Cette méthode permet d'ouvrir une présentation, ou de fermer celle qui est ouverte (`nil`), lorsque le joueur clique
-- sur RÉGLAGES, RETOUR, ou que le menu la ferme ; à la fermeture, le rappel de l'ouverture en cours puis celui du menu
-- principal sont prévenus.
local function setOpen(mode: Mode?)
	if mode == openMode then
		return
	end
	local previous = openMode and views[openMode]
	if previous then
		endCapture()
		previous.skin.hide()
		openMode = nil
		current = nil
		local once = onceClosed
		onceClosed = nil
		if once then
			once()
		end
		if onClosedCallback then
			onClosedCallback()
		end
	end
	local target = mode and views[mode]
	if target then
		openMode = mode
		current = target
		syncView(target, LocalSettings.get())
		target.skin.show()
		selectCategory(target, target.selected)
	end
end

-- Cette méthode permet de construire une présentation (son habillage, ses catégories, leurs lignes et leur colonne)
-- lorsque l'écran s'initialise.
local function buildView(skin: SettingsRules.Skin): View
	local target: View = { skin = skin, categories = {}, selected = 1, mark = nil }
	current = target
	quietly(buildCategories)
	local titles = {}
	for i, category in target.categories do
		titles[i] = category.title
	end
	target.mark = skin.tabs(titles, function(index: number)
		endCapture()
		selectCategory(target, index)
	end)
	for index in target.categories do
		updateCount(target, index)
	end
	skin.actions(function()
		resetCategory(target)
	end, function()
		setOpen(nil)
	end)
	selectCategory(target, 1)
	current = nil
	return target
end

-- Cette méthode permet de construire les deux présentations lorsque le client démarre (touches routées par InGameMenu).
function SettingsMenu.init(fpsCam: typeof(fpsCamRef))
	if views.page then
		return
	end
	fpsCamRef = fpsCam
	views.page = buildView(SettingsPodium.new())
	views.modal = buildView(SettingsModal.new())
	-- Réglages sauvegardés arrivés du serveur : chaque ligne les affiche et les applique (caméra, ombres)
	LocalSettings.onLoaded(function(settings)
		for _, target in views do
			syncView(target, settings)
		end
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

-- Cette méthode permet d'ouvrir l'écran lorsque le joueur clique sur RÉGLAGES : `mode` « page » (onglet du menu
-- principal, charte Podium) ou « modal » (menu en partie) ; `onClosed` est appelé une fois, à la fermeture de cette
-- ouverture (retour au menu en partie).
function SettingsMenu.open(mode: Mode, onClosed: (() -> ())?)
	if openMode then
		return
	end
	onceClosed = onClosed
	setOpen(mode)
end

-- Cette méthode permet de fermer l'écran s'il est ouvert lorsque le joueur quitte la page ou lance une partie.
function SettingsMenu.close()
	setOpen(nil)
end

-- Cette méthode permet de savoir si l'écran est ouvert lorsqu'un module doit s'y adapter.
function SettingsMenu.isOpen(): boolean
	return openMode ~= nil
end

return SettingsMenu
