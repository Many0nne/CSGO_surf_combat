-- Réglages du joueur (#100) : valeurs par défaut, validation et règles pures, partagées par le client (écran Réglages,
-- barre d'armes) et le serveur (SettingsStore, qui valide ce que le client envoie avant de le sauvegarder).
-- Les touches sont stockées par nom d'Enum.KeyCode (« One », « Q », « F5 ») : une chaîne passe dans un DataStore.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CameraConfig = require(ReplicatedStorage.Shared.CameraConfig)
local KeyBindings = require(ReplicatedStorage.Shared.KeyBindings)
local Locale = require(ReplicatedStorage.Shared.Locale)

export type WheelMode = "previous" | "next" | "off"

-- Affichage des touches (#197) : « off » (défaut), « simple » (directions et saut), « full » (plus accroupi et actions)
export type KeyDisplayMode = "off" | "simple" | "full"

export type Settings = {
	sensitivity: number,
	scopeMultiplier: number,
	-- Visée au stick droit de la manette (#276) : multiplicateur de CameraConfig.GAMEPAD_TURN_RATE
	gamepadSensitivity: number,
	-- nil : ombres de la place (Lighting.GlobalShadows d'origine), le joueur n'a rien choisi
	shadows: boolean?,
	wheel: WheelMode,
	-- Visée simplifiée (#195) : crosshair au centre de l'écran, désactivé par défaut
	simpleAim: boolean,
	keyDisplay: KeyDisplayMode,
	-- Auto-bhop (#255) : saut automatique tant qu'Espace est maintenu ; activé par défaut (DEFAULT_AUTO_BHOP)
	autoBhop: boolean,
	-- Viseur (#251) : style du crosshair de la visée simplifiée (couleur : id de CROSSHAIR_COLORS, tailles en px,
	-- opacité de 0 à 1) ; affiché seulement si simpleAim. Défauts = rendu d'origine (#195)
	crosshairColor: string,
	crosshairLength: number,
	crosshairThickness: number,
	crosshairGap: number,
	crosshairDot: boolean,
	crosshairOutline: boolean,
	crosshairOpacity: number,
	-- Lunette des armes à scope : fils et point central (couleurs : ids de SCOPE_COLORS, tailles en px de la maquette
	-- 1080p, à l'échelle de l'écran comme la lunette), séparés du viseur. Défauts = rendu d'origine (SCOPE)
	scopeColor: string,
	scopeThickness: number,
	scopeGap: number,
	scopeDot: boolean,
	scopeDotSize: number,
	scopeDotColor: string,
	-- Volume (#249) en pourcents entiers : général (tous les sons) et canal armes (en plus du général)
	volumeMaster: number,
	volumeWeapons: number,
	-- Canal annonces (#405) : voix de l'annonceur de kills, en plus du général
	volumeAnnouncer: number,
	-- Canal pas : bruits de pas (#146, les siens et ceux des autres), en plus du général
	volumeFootsteps: number,
	-- Musique de fond (#286) : désactivée par défaut (DEFAULT_MUSIC), absent = désactivée ; volumes en pourcents
	-- entiers (en plus du général), l'un dans les écrans du menu, l'autre en partie
	music: boolean,
	volumeMusicMenu: number,
	volumeMusicGame: number,
	-- Échelle du HUD (#250) en pourcents entiers (50 à 100) : éléments de bord du HUD de partie, hors réticule et hitmarker
	hudScale: number,
	-- Conseils de l'écran de mort des débutants (#291) ; activés par défaut (DEFAULT_DEATH_TIPS), absent = activés
	deathTips: boolean,
	-- Démo du coin sur le serveur d'entraînement (#345) ; affichée par défaut (DEFAULT_TRAINING_DEMO), absent = affichée
	trainingDemo: boolean,
	-- une touche par emplacement de la barre d'armes, dans l'ordre des emplacements
	slotKeys: { string },
	-- Touche qui masque ou montre le HUD en partie (nom d'Enum.KeyCode), distincte des touches d'armes
	hudKey: string,
	-- Langue du jeu (#518) : nil tant que le joueur n'a rien choisi (langue de son compte Roblox, cf. Locale.resolve)
	language: Locale.Language?,
}

local PlayerSettings = {}

-- Emplacements gérés par la barre d'armes ; l'écran Réglages n'en montre qu'autant que d'armes (MAX_ROWS au plus)
PlayerSettings.SLOT_COUNT = 9
PlayerSettings.MAX_ROWS = 7
PlayerSettings.DEFAULT_SLOT_KEYS = { "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine" }
-- Molette vers le haut : arme précédente (comportement d'origine de la barre)
PlayerSettings.DEFAULT_WHEEL = "previous" :: WheelMode
PlayerSettings.WHEEL_MODES = { "previous", "next", "off" } :: { WheelMode }
PlayerSettings.DEFAULT_KEY_DISPLAY = "off" :: KeyDisplayMode
PlayerSettings.KEY_DISPLAY_MODES = { "off", "simple", "full" } :: { KeyDisplayMode }
-- Auto-bhop activé par défaut (#255) ; remplace l'ancienne constante MovementConfig.AUTO_BHOP
PlayerSettings.DEFAULT_AUTO_BHOP = true
-- Viseur (#251) : palette fermée (ids ; les couleurs sont dans UITheme.CrosshairPalette, même ordre), bornes et
-- défauts. Les défauts redonnent le crosshair d'origine (#195) : os, traits de 9 px, épaisseur 2, écart 5, contour.
PlayerSettings.CROSSHAIR_COLORS = { "bone", "white", "amber", "red", "green", "cyan" }
PlayerSettings.CROSSHAIR = {
	color = "bone",
	length = { min = 2, max = 20, default = 9 },
	thickness = { min = 1, max = 6, default = 2 },
	gap = { min = 0, max = 15, default = 5 },
	dot = false,
	outline = true,
	opacity = { min = 0.2, max = 1, default = 1 },
}
-- Lunette : palette des fils et du point (ids ; couleurs dans UITheme.ScopePalette, même ordre) : le noir d'origine,
-- puis celles du viseur. Défauts = lunette d'origine : fils noirs de 3 px d'un bord à l'autre, sans écart ni point ; le
-- point, coupé, est rouge une fois affiché. Écart : px entre le centre et le début de chaque fil (centre creux).
PlayerSettings.SCOPE_COLORS = table.clone(PlayerSettings.CROSSHAIR_COLORS)
table.insert(PlayerSettings.SCOPE_COLORS, 1, "black")
PlayerSettings.SCOPE = {
	color = "black",
	thickness = { min = 1, max = 6, default = 3 },
	gap = { min = 0, max = 30, default = 0 },
	dot = false,
	-- Côté du point, à part de l'épaisseur des fils (choix de l'utilisateur : à 3 px, le point se voyait à peine)
	dotSize = { min = 2, max = 12, default = 6 },
	dotColor = "red",
}
-- Volume (#249) : pourcents entiers, 100 par défaut (volume d'origine des sons). Volume effectif d'une arme =
-- général × armes (SoundChannels).
PlayerSettings.VOLUME = { min = 0, max = 100, default = 100 }
-- Musique de fond (#286) : désactivée par défaut, y compris pour un réglage sauvegardé avant elle
PlayerSettings.DEFAULT_MUSIC = false
-- Volumes de la musique (#286) : pleine au menu, plus basse en partie pour garder les pas et les tirs audibles
PlayerSettings.MUSIC_MENU_VOLUME = { min = 0, max = 100, default = 100 }
PlayerSettings.MUSIC_GAME_VOLUME = { min = 0, max = 100, default = 35 }
-- Échelle du HUD (#250) : pourcents entiers, 100 par défaut = HUD d'origine (pas d'agrandissement)
PlayerSettings.HUD_SCALE = { min = 50, max = 100, default = 100 }
-- Conseils de l'écran de mort des débutants (#291) : activés par défaut, y compris pour un réglage sauvegardé avant eux
PlayerSettings.DEFAULT_DEATH_TIPS = true
-- Démo du coin sur le serveur d'entraînement (#345) : affichée par défaut ; masquée par le menu en partie ou les Réglages,
-- le choix est retenu d'une arrivée sur l'entraînement à l'autre
PlayerSettings.DEFAULT_TRAINING_DEMO = true
-- Touche du menu en partie (#157 : reprendre, réglages, retour au menu principal), nom d'Enum.KeyCode ; au menu
-- principal elle ouvre les Réglages. Seule source de cette touche : InGameMenu, l'écran Infos et la liste des réservées.
PlayerSettings.MENU_KEY = "P"
-- Touche par défaut du masquage du HUD en partie ; réglable (Réglages > TOUCHES), jamais en double avec une touche d'arme
PlayerSettings.DEFAULT_HUD_KEY = "H"

local DIGITS = {
	Zero = "0",
	One = "1",
	Two = "2",
	Three = "3",
	Four = "4",
	Five = "5",
	Six = "6",
	Seven = "7",
	Eight = "8",
	Nine = "9",
}

-- Touches proposées : lettres, chiffres de la rangée du haut et touches F (hors réservées). Une liste fermée garde des
-- libellés courts dans la barre et écarte les touches système (Échap, Tab, Espace, Maj, Ctrl, Alt, « / » du chat).
local BINDABLE: { [string]: boolean } = {}
for code = string.byte("A"), string.byte("Z") do
	BINDABLE[string.char(code)] = true
end
for name in DIGITS do
	BINDABLE[name] = true
end
for n = 1, 12 do
	BINDABLE["F" .. n] = true
end

-- Touches déjà prises par le jeu (liaisons de KeyBindings parmi les touches proposées : déplacement,
-- inspection ; menu, classement, F3/F4 de debug) ou par Roblox (F9 console, F11 plein écran, F12 capture) : refusées
-- pour un emplacement. Espace, Ctrl et Maj, liés aussi, ne sont pas proposés (refus « invalid »).
local RESERVED = {
	[PlayerSettings.MENU_KEY] = true,
	F3 = true,
	F4 = true,
	F9 = true,
	F11 = true,
	F12 = true,
}
for _, keys in KeyBindings.KEYS do
	for _, key in keys do
		if BINDABLE[key] then
			RESERVED[key] = true
		end
	end
end
for name in RESERVED do
	BINDABLE[name] = nil
end

-- Cette méthode permet de donner un jeu de réglages neuf aux valeurs par défaut lorsqu'un joueur n'a rien sauvegardé
-- ou que ses données sont illisibles.
function PlayerSettings.defaults(): Settings
	return {
		sensitivity = CameraConfig.DEFAULT_SENS,
		scopeMultiplier = CameraConfig.SCOPE_SENS_MULT,
		gamepadSensitivity = CameraConfig.GAMEPAD_SENS,
		shadows = nil,
		wheel = PlayerSettings.DEFAULT_WHEEL,
		simpleAim = false,
		keyDisplay = PlayerSettings.DEFAULT_KEY_DISPLAY,
		autoBhop = PlayerSettings.DEFAULT_AUTO_BHOP,
		crosshairColor = PlayerSettings.CROSSHAIR.color,
		crosshairLength = PlayerSettings.CROSSHAIR.length.default,
		crosshairThickness = PlayerSettings.CROSSHAIR.thickness.default,
		crosshairGap = PlayerSettings.CROSSHAIR.gap.default,
		crosshairDot = PlayerSettings.CROSSHAIR.dot,
		crosshairOutline = PlayerSettings.CROSSHAIR.outline,
		crosshairOpacity = PlayerSettings.CROSSHAIR.opacity.default,
		scopeColor = PlayerSettings.SCOPE.color,
		scopeThickness = PlayerSettings.SCOPE.thickness.default,
		scopeGap = PlayerSettings.SCOPE.gap.default,
		scopeDot = PlayerSettings.SCOPE.dot,
		scopeDotSize = PlayerSettings.SCOPE.dotSize.default,
		scopeDotColor = PlayerSettings.SCOPE.dotColor,
		volumeMaster = PlayerSettings.VOLUME.default,
		volumeWeapons = PlayerSettings.VOLUME.default,
		volumeAnnouncer = PlayerSettings.VOLUME.default,
		volumeFootsteps = PlayerSettings.VOLUME.default,
		music = PlayerSettings.DEFAULT_MUSIC,
		volumeMusicMenu = PlayerSettings.MUSIC_MENU_VOLUME.default,
		volumeMusicGame = PlayerSettings.MUSIC_GAME_VOLUME.default,
		hudScale = PlayerSettings.HUD_SCALE.default,
		deathTips = PlayerSettings.DEFAULT_DEATH_TIPS,
		trainingDemo = PlayerSettings.DEFAULT_TRAINING_DEMO,
		slotKeys = table.clone(PlayerSettings.DEFAULT_SLOT_KEYS),
		hudKey = PlayerSettings.DEFAULT_HUD_KEY,
		language = nil,
	}
end

-- Cette méthode permet de savoir si une touche (nom d'Enum.KeyCode) peut être donnée à un emplacement lorsque le
-- joueur la choisit ou que le serveur valide des réglages reçus.
function PlayerSettings.isBindable(keyName: any): boolean
	return type(keyName) == "string" and BINDABLE[keyName] == true
end

-- Cette méthode permet de savoir si une touche est refusée parce que le jeu s'en sert déjà lorsque le joueur la choisit.
function PlayerSettings.isReserved(keyName: string): boolean
	return RESERVED[keyName] == true
end

-- Touches essayées, dans l'ordre, pour la touche du HUD quand la sienne est absente ou prise : H, puis les lettres et les
-- touches F (les non proposées sont sautées)
local HUD_KEY_FALLBACKS = { PlayerSettings.DEFAULT_HUD_KEY }
for code = string.byte("A"), string.byte("Z") do
	table.insert(HUD_KEY_FALLBACKS, string.char(code))
end
for n = 1, 12 do
	table.insert(HUD_KEY_FALLBACKS, "F" .. n)
end

-- Cette méthode permet de choisir la touche du HUD lorsque la sienne manque ou qu'une arme la prend : H s'il est libre,
-- sinon la première touche proposée qu'aucune arme n'utilise.
function PlayerSettings.freeHudKey(slotKeys: { string }): string
	for _, key in HUD_KEY_FALLBACKS do
		if PlayerSettings.isBindable(key) and not table.find(slotKeys, key) then
			return key
		end
	end
	return PlayerSettings.DEFAULT_HUD_KEY
end

-- Cette méthode permet de borner un nombre reçu (type, NaN, bornes) lorsque des réglages sont validés.
local function clampNumber(value: any, minVal: number, maxVal: number, default: number): number
	if type(value) ~= "number" or value ~= value then
		return default
	end
	return math.clamp(value, minVal, maxVal)
end

type Range = { min: number, max: number, default: number }

-- Cette méthode permet de borner une taille du viseur en px entiers lorsque des réglages sont validés.
local function clampPixels(value: any, range: Range): number
	return math.round(clampNumber(value, range.min, range.max, range.default))
end

-- Cette méthode permet de valider les touches reçues lorsque des réglages sont chargés ou envoyés : une touche absente,
-- non autorisée ou en double remet toutes les touches par défaut, pour ne jamais laisser deux emplacements sur une touche.
local function sanitizeKeys(raw: any): { string }
	if type(raw) ~= "table" then
		return table.clone(PlayerSettings.DEFAULT_SLOT_KEYS)
	end
	local keys, used = {}, {}
	for i = 1, PlayerSettings.SLOT_COUNT do
		local key = raw[i]
		if not PlayerSettings.isBindable(key) or used[key] then
			return table.clone(PlayerSettings.DEFAULT_SLOT_KEYS)
		end
		used[key] = true
		keys[i] = key
	end
	return keys
end

-- Cette méthode permet de construire des réglages sûrs à partir de données quelconques (DataStore, client) lorsque le
-- serveur les charge ou les reçoit : tout champ invalide reprend sa valeur par défaut, les champs inconnus sont ignorés.
function PlayerSettings.sanitize(raw: any): Settings
	local settings = PlayerSettings.defaults()
	if type(raw) ~= "table" then
		return settings
	end
	settings.sensitivity =
		clampNumber(raw.sensitivity, CameraConfig.SENS_MIN, CameraConfig.SENS_MAX, CameraConfig.DEFAULT_SENS)
	settings.scopeMultiplier = clampNumber(
		raw.scopeMultiplier,
		CameraConfig.SCOPE_SENS_MIN,
		CameraConfig.SCOPE_SENS_MAX,
		CameraConfig.SCOPE_SENS_MULT
	)
	settings.gamepadSensitivity = clampNumber(
		raw.gamepadSensitivity,
		CameraConfig.GAMEPAD_SENS_MIN,
		CameraConfig.GAMEPAD_SENS_MAX,
		CameraConfig.GAMEPAD_SENS
	)
	if type(raw.shadows) == "boolean" then
		settings.shadows = raw.shadows
	end
	if table.find(PlayerSettings.WHEEL_MODES, raw.wheel) then
		settings.wheel = raw.wheel
	end
	if type(raw.simpleAim) == "boolean" then
		settings.simpleAim = raw.simpleAim
	end
	if table.find(PlayerSettings.KEY_DISPLAY_MODES, raw.keyDisplay) then
		settings.keyDisplay = raw.keyDisplay
	end
	if type(raw.autoBhop) == "boolean" then
		settings.autoBhop = raw.autoBhop
	end
	if table.find(PlayerSettings.CROSSHAIR_COLORS, raw.crosshairColor) then
		settings.crosshairColor = raw.crosshairColor
	end
	local crosshair = PlayerSettings.CROSSHAIR
	settings.crosshairLength = clampPixels(raw.crosshairLength, crosshair.length)
	settings.crosshairThickness = clampPixels(raw.crosshairThickness, crosshair.thickness)
	settings.crosshairGap = clampPixels(raw.crosshairGap, crosshair.gap)
	if type(raw.crosshairDot) == "boolean" then
		settings.crosshairDot = raw.crosshairDot
	end
	if type(raw.crosshairOutline) == "boolean" then
		settings.crosshairOutline = raw.crosshairOutline
	end
	local opacity = crosshair.opacity
	-- Au centième, comme le curseur : la valeur dessinée est celle affichée
	local rawOpacity = clampNumber(raw.crosshairOpacity, opacity.min, opacity.max, opacity.default)
	settings.crosshairOpacity = math.round(rawOpacity * 100) / 100
	local scope = PlayerSettings.SCOPE
	if table.find(PlayerSettings.SCOPE_COLORS, raw.scopeColor) then
		settings.scopeColor = raw.scopeColor
	end
	settings.scopeThickness = clampPixels(raw.scopeThickness, scope.thickness)
	settings.scopeGap = clampPixels(raw.scopeGap, scope.gap)
	if type(raw.scopeDot) == "boolean" then
		settings.scopeDot = raw.scopeDot
	end
	settings.scopeDotSize = clampPixels(raw.scopeDotSize, scope.dotSize)
	if table.find(PlayerSettings.SCOPE_COLORS, raw.scopeDotColor) then
		settings.scopeDotColor = raw.scopeDotColor
	end
	settings.volumeMaster = clampPixels(raw.volumeMaster, PlayerSettings.VOLUME)
	settings.volumeWeapons = clampPixels(raw.volumeWeapons, PlayerSettings.VOLUME)
	settings.volumeAnnouncer = clampPixels(raw.volumeAnnouncer, PlayerSettings.VOLUME)
	settings.volumeFootsteps = clampPixels(raw.volumeFootsteps, PlayerSettings.VOLUME)
	if type(raw.music) == "boolean" then
		settings.music = raw.music
	end
	settings.volumeMusicMenu = clampPixels(raw.volumeMusicMenu, PlayerSettings.MUSIC_MENU_VOLUME)
	settings.volumeMusicGame = clampPixels(raw.volumeMusicGame, PlayerSettings.MUSIC_GAME_VOLUME)
	settings.hudScale = clampPixels(raw.hudScale, PlayerSettings.HUD_SCALE)
	if type(raw.deathTips) == "boolean" then
		settings.deathTips = raw.deathTips
	end
	if type(raw.trainingDemo) == "boolean" then
		settings.trainingDemo = raw.trainingDemo
	end
	settings.slotKeys = sanitizeKeys(raw.slotKeys)
	-- Touche du HUD : valide et libre, sinon une touche libre (H d'abord) ; les touches d'armes ne bougent jamais (une
	-- sauvegarde d'avant le réglage peut avoir une arme sur H)
	if PlayerSettings.isBindable(raw.hudKey) and not table.find(settings.slotKeys, raw.hudKey) then
		settings.hudKey = raw.hudKey
	else
		settings.hudKey = PlayerSettings.freeHudKey(settings.slotKeys)
	end
	if Locale.isLanguage(raw.language) then
		settings.language = raw.language
	end
	return settings
end

-- Cette méthode permet de convertir l'échelle du HUD (pourcents) en facteur multiplicatif lorsque le HUD l'applique ;
-- une valeur absente ou hors plage retombe sur une valeur valide (bornée, ou 1 si ce n'est pas un nombre).
function PlayerSettings.hudScaleFactor(percent: any): number
	return clampPixels(percent, PlayerSettings.HUD_SCALE) / 100
end

-- Cette méthode permet de donner une touche à un emplacement lorsque le joueur la choisit dans l'écran Réglages :
-- si un autre emplacement l'avait, les deux échangent leurs touches. Renvoie les nouvelles touches, ou nil et la raison
-- (« reserved » : le jeu s'en sert, « invalid » : touche non proposée, « hud » : c'est la touche du HUD `hudKey`).
function PlayerSettings.assignKey(
	keys: { string },
	slot: number,
	keyName: string,
	hudKey: string?
): ({ string }?, string?)
	if PlayerSettings.isReserved(keyName) then
		return nil, "reserved"
	end
	if keyName == hudKey then
		return nil, "hud"
	end
	if not PlayerSettings.isBindable(keyName) or not keys[slot] then
		return nil, "invalid"
	end
	local result = table.clone(keys)
	local other = table.find(result, keyName)
	if other and other ~= slot then
		result[other] = result[slot]
	end
	result[slot] = keyName
	return result
end

-- Cette méthode permet de donner une touche au masquage du HUD lorsque le joueur la choisit dans l'écran Réglages.
-- Renvoie la touche, ou nil et la raison (« reserved » : le jeu s'en sert, « invalid » : touche non proposée,
-- « slot » : une arme l'utilise déjà).
function PlayerSettings.assignHudKey(slotKeys: { string }, keyName: string): (string?, string?)
	if PlayerSettings.isReserved(keyName) then
		return nil, "reserved"
	end
	if not PlayerSettings.isBindable(keyName) then
		return nil, "invalid"
	end
	if table.find(slotKeys, keyName) then
		return nil, "slot"
	end
	return keyName
end

-- Cette méthode permet de retrouver l'emplacement d'une touche lorsque le joueur appuie dessus en partie.
function PlayerSettings.slotForKey(keys: { string }, keyName: string): number?
	return table.find(keys, keyName)
end

-- Cette méthode permet de traduire un cran de molette en pas d'arme (-1 précédente, 1 suivante, nil sans effet)
-- lorsque la molette tourne ; `delta` > 0 vers le haut.
function PlayerSettings.wheelStep(mode: WheelMode, delta: number): number?
	if mode == "off" or delta == 0 then
		return nil
	end
	local up = delta > 0
	if mode == "next" then
		return up and 1 or -1
	end
	return up and -1 or 1
end

-- Cette méthode permet de donner le libellé court d'une touche (« 1 », « Q », « F5 ») lorsqu'elle est affichée et que
-- la disposition du clavier n'en donne pas (chiffres, touches F).
function PlayerSettings.keyLabel(keyName: string): string
	return DIGITS[keyName] or keyName
end

-- Cette méthode permet de savoir si une touche est un chiffre de la rangée du haut lorsque son libellé est choisi :
-- sur un clavier AZERTY, la disposition donnerait « & » ou « é » au lieu du chiffre.
function PlayerSettings.isDigit(keyName: string): boolean
	return DIGITS[keyName] ~= nil
end

return PlayerSettings
