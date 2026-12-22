return function(T, Loader)
	local PlayerSettings = Loader.new():require("src/shared/PlayerSettings")
	local CameraConfig = Loader.new():require("src/shared/CameraConfig")

	local function keysOf(keys: { string }): string
		return table.concat(keys, ",")
	end

	T.describe("PlayerSettings.sanitize", function()
		T.it("donne les valeurs par défaut pour des données absentes ou illisibles", function()
			for _, raw in { nil, 42, "x", {} } do
				local s = PlayerSettings.sanitize(raw)
				T.expectEqual(s.sensitivity, CameraConfig.DEFAULT_SENS)
				T.expectEqual(s.scopeMultiplier, CameraConfig.SCOPE_SENS_MULT)
				T.expectEqual(s.shadows, nil)
				T.expectEqual(s.wheel, "previous")
				T.expectEqual(s.simpleAim, false)
				T.expectEqual(s.keyDisplay, "off")
				T.expectEqual(s.autoBhop, PlayerSettings.DEFAULT_AUTO_BHOP)
				T.expectEqual(s.music, false, "musique coupée par défaut (#286)")
				T.expectEqual(s.volumeMusicMenu, PlayerSettings.MUSIC_MENU_VOLUME.default)
				T.expectEqual(s.volumeMusicGame, PlayerSettings.MUSIC_GAME_VOLUME.default)
				T.expectEqual(keysOf(s.slotKeys), keysOf(PlayerSettings.DEFAULT_SLOT_KEYS))
			end
		end)

		T.it("garde des réglages valides", function()
			local keys = table.clone(PlayerSettings.DEFAULT_SLOT_KEYS)
			keys[1], keys[2] = "Q", "E"
			local s = PlayerSettings.sanitize({
				sensitivity = 0.25,
				scopeMultiplier = 1.5,
				shadows = false,
				wheel = "next",
				simpleAim = true,
				keyDisplay = "full",
				slotKeys = keys,
			})
			T.expectEqual(s.simpleAim, true)
			T.expectEqual(s.keyDisplay, "full")
			T.expectEqual(s.sensitivity, 0.25)
			T.expectEqual(s.scopeMultiplier, 1.5)
			T.expectEqual(s.shadows, false)
			T.expectEqual(s.wheel, "next")
			T.expectEqual(keysOf(s.slotKeys), keysOf(keys))
		end)

		T.it("borne les nombres et écarte NaN et les mauvais types", function()
			T.expectEqual(PlayerSettings.sanitize({ sensitivity = 50 }).sensitivity, CameraConfig.SENS_MAX)
			T.expectEqual(PlayerSettings.sanitize({ sensitivity = -1 }).sensitivity, CameraConfig.SENS_MIN)
			T.expectEqual(PlayerSettings.sanitize({ sensitivity = 0 / 0 }).sensitivity, CameraConfig.DEFAULT_SENS)
			T.expectEqual(
				PlayerSettings.sanitize({ scopeMultiplier = "2" }).scopeMultiplier,
				CameraConfig.SCOPE_SENS_MULT
			)
			T.expectEqual(PlayerSettings.sanitize({}).gamepadSensitivity, CameraConfig.GAMEPAD_SENS)
			T.expectEqual(PlayerSettings.sanitize({ gamepadSensitivity = 1.6 }).gamepadSensitivity, 1.6)
			T.expectEqual(
				PlayerSettings.sanitize({ gamepadSensitivity = 99 }).gamepadSensitivity,
				CameraConfig.GAMEPAD_SENS_MAX
			)
			T.expectEqual(
				PlayerSettings.sanitize({ gamepadSensitivity = "1" }).gamepadSensitivity,
				CameraConfig.GAMEPAD_SENS
			)
			T.expectEqual(PlayerSettings.sanitize({ shadows = "oui" }).shadows, nil)
			T.expectEqual(PlayerSettings.sanitize({ wheel = "haut" }).wheel, "previous")
			for _, bad in { "oui", 1, {} } do
				T.expectEqual(PlayerSettings.sanitize({ simpleAim = bad }).simpleAim, false)
			end
			for _, bad in { "non", 0, {} } do
				T.expectEqual(PlayerSettings.sanitize({ autoBhop = bad }).autoBhop, true)
			end
			for _, bad in { "non", 0, {} } do
				T.expectEqual(PlayerSettings.sanitize({ deathTips = bad }).deathTips, true, "conseils (#291)")
			end
			T.expectEqual(PlayerSettings.sanitize({ autoBhop = false }).autoBhop, false)
			for _, bad in { "oui", 1, {} } do
				T.expectEqual(PlayerSettings.sanitize({ music = bad }).music, false, "musique (#286)")
			end
			T.expectEqual(PlayerSettings.sanitize({ music = true }).music, true)
			T.expectEqual(PlayerSettings.sanitize({ sensitivity = 0.3 }).music, false) -- sauvegarde d'avant #286
			T.expectEqual(PlayerSettings.sanitize({ volumeMusicMenu = 140 }).volumeMusicMenu, 100)
			T.expectEqual(PlayerSettings.sanitize({ volumeMusicGame = -5 }).volumeMusicGame, 0)
			T.expectEqual(PlayerSettings.sanitize({ volumeMusicGame = 33.6 }).volumeMusicGame, 34)
			T.expectEqual(
				PlayerSettings.sanitize({ volumeMusicGame = "50" }).volumeMusicGame,
				PlayerSettings.MUSIC_GAME_VOLUME.default
			)
			T.expectEqual(PlayerSettings.sanitize({ sensitivity = 0.3 }).autoBhop, true) -- ancienne sauvegarde
			for _, bad in { true, 1, "complet", "FULL", {} } do
				T.expectEqual(PlayerSettings.sanitize({ keyDisplay = bad }).keyDisplay, "off")
			end
			for _, mode in { "off", "simple", "full" } do
				T.expectEqual(PlayerSettings.sanitize({ keyDisplay = mode }).keyDisplay, mode)
			end
		end)

		T.it("remet toutes les touches par défaut si une touche est en double, réservée ou manquante", function()
			local default = keysOf(PlayerSettings.DEFAULT_SLOT_KEYS)
			local double = table.clone(PlayerSettings.DEFAULT_SLOT_KEYS)
			double[2] = "One"
			local reserved = table.clone(PlayerSettings.DEFAULT_SLOT_KEYS)
			reserved[1] = "W"
			local short = { "One", "Two" }
			for label, keys in { double = double, reserved = reserved, short = short } do
				T.expectEqual(keysOf(PlayerSettings.sanitize({ slotKeys = keys }).slotKeys), default, label)
			end
		end)
	end)

	T.describe("PlayerSettings.sanitize : viseur (#251)", function()
		local C = PlayerSettings.CROSSHAIR

		T.it("donne le crosshair d'origine par défaut, y compris pour une sauvegarde d'avant le viseur", function()
			for _, raw in { {}, { sensitivity = 0.3, simpleAim = true } } do
				local s = PlayerSettings.sanitize(raw)
				T.expectEqual(s.crosshairColor, "bone")
				T.expectEqual(s.crosshairLength, 9)
				T.expectEqual(s.crosshairThickness, 2)
				T.expectEqual(s.crosshairGap, 5)
				T.expectEqual(s.crosshairDot, false)
				T.expectEqual(s.crosshairOutline, true)
				T.expectEqual(s.crosshairOpacity, 1)
			end
			T.expectEqual(PlayerSettings.sanitize({ simpleAim = true }).simpleAim, true)
		end)

		T.it("garde un style valide", function()
			local s = PlayerSettings.sanitize({
				crosshairColor = "cyan",
				crosshairLength = 14,
				crosshairThickness = 1,
				crosshairGap = 0,
				crosshairDot = true,
				crosshairOutline = false,
				crosshairOpacity = 0.6,
			})
			T.expectEqual(s.crosshairColor, "cyan")
			T.expectEqual(s.crosshairLength, 14)
			T.expectEqual(s.crosshairThickness, 1)
			T.expectEqual(s.crosshairGap, 0)
			T.expectEqual(s.crosshairDot, true)
			T.expectEqual(s.crosshairOutline, false)
			T.expectEqual(s.crosshairOpacity, 0.6)
		end)

		T.it("borne les tailles en px entiers et l'opacité, écarte NaN et les mauvais types", function()
			local high = PlayerSettings.sanitize({
				crosshairLength = 500,
				crosshairThickness = 99,
				crosshairGap = 1e9,
				crosshairOpacity = 3,
			})
			T.expectEqual(high.crosshairLength, C.length.max)
			T.expectEqual(high.crosshairThickness, C.thickness.max)
			T.expectEqual(high.crosshairGap, C.gap.max)
			T.expectEqual(high.crosshairOpacity, C.opacity.max)
			local low = PlayerSettings.sanitize({
				crosshairLength = -4,
				crosshairThickness = 0,
				crosshairGap = -1,
				crosshairOpacity = 0,
			})
			T.expectEqual(low.crosshairLength, C.length.min)
			T.expectEqual(low.crosshairThickness, C.thickness.min)
			T.expectEqual(low.crosshairGap, C.gap.min)
			T.expectEqual(low.crosshairOpacity, C.opacity.min, "un viseur invisible n'est pas permis")
			T.expectEqual(PlayerSettings.sanitize({ crosshairLength = 7.6 }).crosshairLength, 8, "px entiers")
			T.expectEqual(PlayerSettings.sanitize({ crosshairOpacity = 0.3333 }).crosshairOpacity, 0.33, "au centième")
			local bad = PlayerSettings.sanitize({
				crosshairLength = 0 / 0,
				crosshairThickness = "3",
				crosshairOpacity = {},
				crosshairDot = "oui",
				crosshairOutline = 0,
			})
			T.expectEqual(bad.crosshairLength, C.length.default)
			T.expectEqual(bad.crosshairThickness, C.thickness.default)
			T.expectEqual(bad.crosshairOpacity, C.opacity.default)
			T.expectEqual(bad.crosshairDot, false)
			T.expectEqual(bad.crosshairOutline, true)
		end)

		T.it("refuse une couleur hors de la palette", function()
			for _, bad in { "pink", "BONE", "#ff00ff", 1, true, {} } do
				T.expectEqual(PlayerSettings.sanitize({ crosshairColor = bad }).crosshairColor, "bone")
			end
			for _, id in PlayerSettings.CROSSHAIR_COLORS do
				T.expectEqual(PlayerSettings.sanitize({ crosshairColor = id }).crosshairColor, id)
			end
		end)

		T.it("palette de 6 à 8 teintes dont la couleur par défaut, alignée sur UITheme.CrosshairPalette", function()
			local ids = PlayerSettings.CROSSHAIR_COLORS
			T.expectEqual(#ids >= 6 and #ids <= 8, true)
			T.expectEqual(table.find(ids, C.color) ~= nil, true)
			local roblox = require("@lune/roblox")
			-- TweenInfo absent de Lune : UITheme n'en fait que des constantes
			local fakeTweenInfo = {
				new = function()
					return {}
				end,
			}
			local globals =
				{ Color3 = roblox.Color3, Font = roblox.Font, Enum = roblox.Enum, TweenInfo = fakeTweenInfo }
			local UITheme = Loader.new({}, globals):require("src/shared/UITheme")
			T.expectEqual(#UITheme.CrosshairPalette, #ids)
			for i, entry in UITheme.CrosshairPalette do
				T.expectEqual(entry.id, ids[i], "même ordre")
			end
		end)
	end)

	T.describe("PlayerSettings.sanitize : lunette", function()
		local S = PlayerSettings.SCOPE

		T.it(
			"donne la lunette d'origine par défaut (fils noirs de 3 px, sans écart ni point), sauvegarde ancienne comprise",
			function()
				for _, raw in { nil, 42, {}, { crosshairColor = "cyan", crosshairGap = 9 } } do
					local s = PlayerSettings.sanitize(raw)
					T.expectEqual(s.scopeColor, "black")
					T.expectEqual(s.scopeThickness, 3)
					T.expectEqual(s.scopeGap, 0)
					T.expectEqual(s.scopeDot, false)
					T.expectEqual(s.scopeDotColor, S.dotColor)
					T.expectEqual(s.scopeDotSize, 6)
				end
				T.expectEqual(PlayerSettings.defaults().scopeThickness, 3)
			end
		)

		T.it("garde un réglage valide, séparé de celui du viseur", function()
			local s = PlayerSettings.sanitize({
				scopeColor = "green",
				scopeThickness = 2,
				scopeGap = 12,
				scopeDot = true,
				scopeDotSize = 9,
				scopeDotColor = "cyan",
			})
			T.expectEqual(s.scopeDotSize, 9)
			T.expectEqual(s.scopeColor, "green")
			T.expectEqual(s.scopeThickness, 2)
			T.expectEqual(s.scopeGap, 12)
			T.expectEqual(s.scopeDot, true)
			T.expectEqual(s.scopeDotColor, "cyan")
			T.expectEqual(s.crosshairColor, PlayerSettings.CROSSHAIR.color, "le viseur ne bouge pas")
			T.expectEqual(s.crosshairGap, PlayerSettings.CROSSHAIR.gap.default)
		end)

		T.it("borne épaisseur et écart en px entiers, écarte NaN et les mauvais types", function()
			local high = PlayerSettings.sanitize({ scopeThickness = 99, scopeGap = 1e9 })
			T.expectEqual(high.scopeThickness, S.thickness.max)
			T.expectEqual(high.scopeGap, S.gap.max)
			local low = PlayerSettings.sanitize({ scopeThickness = 0, scopeGap = -5 })
			T.expectEqual(low.scopeThickness, S.thickness.min, "des fils invisibles ne sont pas permis")
			T.expectEqual(low.scopeGap, S.gap.min)
			T.expectEqual(PlayerSettings.sanitize({ scopeGap = 7.6 }).scopeGap, 8, "px entiers")
			local bad = PlayerSettings.sanitize({ scopeThickness = 0 / 0, scopeGap = "4", scopeDot = "oui" })
			T.expectEqual(bad.scopeThickness, S.thickness.default)
			T.expectEqual(bad.scopeGap, S.gap.default)
			T.expectEqual(bad.scopeDot, false)
		end)

		T.it("borne la taille du point en px entiers, à part de l'épaisseur des fils", function()
			local D = S.dotSize
			T.expectEqual(PlayerSettings.sanitize({ scopeDotSize = 99 }).scopeDotSize, D.max)
			T.expectEqual(PlayerSettings.sanitize({ scopeDotSize = 0 }).scopeDotSize, D.min, "point invisible refusé")
			T.expectEqual(PlayerSettings.sanitize({ scopeDotSize = 4.4 }).scopeDotSize, 4, "px entiers")
			for _, bad in { 0 / 0, "8", true, {} } do
				T.expectEqual(PlayerSettings.sanitize({ scopeDotSize = bad }).scopeDotSize, D.default)
			end
			local s = PlayerSettings.sanitize({ scopeThickness = 1, scopeDotSize = 10 })
			T.expectEqual(s.scopeThickness, 1)
			T.expectEqual(s.scopeDotSize, 10, "indépendante de l'épaisseur")
		end)

		T.it("refuse une couleur hors de la palette, pour les fils comme pour le point", function()
			for _, bad in { "pink", "BLACK", "#ff0000", 1, true, {} } do
				local s = PlayerSettings.sanitize({ scopeColor = bad, scopeDotColor = bad })
				T.expectEqual(s.scopeColor, S.color)
				T.expectEqual(s.scopeDotColor, S.dotColor)
			end
			for _, id in PlayerSettings.SCOPE_COLORS do
				local s = PlayerSettings.sanitize({ scopeColor = id, scopeDotColor = id })
				T.expectEqual(s.scopeColor, id)
				T.expectEqual(s.scopeDotColor, id)
			end
			T.expectEqual(
				table.find(PlayerSettings.CROSSHAIR_COLORS, "black"),
				nil,
				"le noir reste propre à la lunette"
			)
		end)

		T.it("palette : le noir puis celles du viseur, alignée sur UITheme.ScopePalette", function()
			local ids = PlayerSettings.SCOPE_COLORS
			T.expectEqual(ids[1], "black")
			T.expectEqual(#ids, #PlayerSettings.CROSSHAIR_COLORS + 1)
			T.expectEqual(table.find(ids, S.color) ~= nil and table.find(ids, S.dotColor) ~= nil, true)
			local roblox = require("@lune/roblox")
			local fakeTweenInfo = {
				new = function()
					return {}
				end,
			}
			local globals =
				{ Color3 = roblox.Color3, Font = roblox.Font, Enum = roblox.Enum, TweenInfo = fakeTweenInfo }
			local UITheme = Loader.new({}, globals):require("src/shared/UITheme")
			T.expectEqual(#UITheme.ScopePalette, #ids)
			for i, entry in UITheme.ScopePalette do
				T.expectEqual(entry.id, ids[i], "même ordre")
			end
			local black = UITheme.ScopePalette[1].color
			T.expectEqual(black.R + black.G + black.B, 0, "noir pur, celui d'origine")
		end)
	end)

	T.describe("PlayerSettings.sanitize : volume (#249)", function()
		local V = PlayerSettings.VOLUME

		T.it("donne 100 % par défaut, y compris pour une sauvegarde d'avant le volume", function()
			for _, raw in { nil, 42, {}, { sensitivity = 0.3 } } do
				local s = PlayerSettings.sanitize(raw)
				T.expectEqual(s.volumeMaster, 100)
				T.expectEqual(s.volumeWeapons, 100)
			end
		end)

		T.it("volume des annonces (#405) : 100 % par défaut, gardé, arrondi et borné", function()
			T.expectEqual(PlayerSettings.sanitize(nil).volumeAnnouncer, 100)
			for _, raw in { 42, {}, { volumeMaster = 10 } } do
				T.expectEqual(PlayerSettings.sanitize(raw).volumeAnnouncer, 100)
			end
			T.expectEqual(PlayerSettings.defaults().volumeAnnouncer, 100)
			T.expectEqual(PlayerSettings.sanitize({ volumeAnnouncer = 0 }).volumeAnnouncer, 0, "0 % (muet) est permis")
			T.expectEqual(PlayerSettings.sanitize({ volumeAnnouncer = 42.6 }).volumeAnnouncer, 43)
			T.expectEqual(PlayerSettings.sanitize({ volumeAnnouncer = 500 }).volumeAnnouncer, V.max)
			T.expectEqual(PlayerSettings.sanitize({ volumeAnnouncer = -20 }).volumeAnnouncer, V.min)
			for _, bad in { 0 / 0, "50", true, {} } do
				T.expectEqual(PlayerSettings.sanitize({ volumeAnnouncer = bad }).volumeAnnouncer, V.default)
			end
		end)

		T.it("volume des pas (#146) : 100 % par défaut, gardé, arrondi et borné", function()
			T.expectEqual(PlayerSettings.sanitize(nil).volumeFootsteps, 100)
			for _, raw in { 42, {}, { volumeMaster = 10 } } do
				T.expectEqual(PlayerSettings.sanitize(raw).volumeFootsteps, 100)
			end
			T.expectEqual(PlayerSettings.defaults().volumeFootsteps, 100)
			T.expectEqual(PlayerSettings.sanitize({ volumeFootsteps = 0 }).volumeFootsteps, 0, "0 % (muet) est permis")
			T.expectEqual(PlayerSettings.sanitize({ volumeFootsteps = 42.6 }).volumeFootsteps, 43)
			T.expectEqual(PlayerSettings.sanitize({ volumeFootsteps = 500 }).volumeFootsteps, V.max)
			T.expectEqual(PlayerSettings.sanitize({ volumeFootsteps = -20 }).volumeFootsteps, V.min)
			for _, bad in { 0 / 0, "50", true, {} } do
				T.expectEqual(PlayerSettings.sanitize({ volumeFootsteps = bad }).volumeFootsteps, V.default)
			end
		end)

		T.it("garde un volume valide et arrondit au pourcent", function()
			local s = PlayerSettings.sanitize({ volumeMaster = 35, volumeWeapons = 0 })
			T.expectEqual(s.volumeMaster, 35)
			T.expectEqual(s.volumeWeapons, 0, "0 % (muet) est permis")
			T.expectEqual(PlayerSettings.sanitize({ volumeMaster = 42.6 }).volumeMaster, 43)
		end)

		T.it("borne les volumes et écarte NaN et les mauvais types", function()
			T.expectEqual(PlayerSettings.sanitize({ volumeMaster = 500 }).volumeMaster, V.max)
			T.expectEqual(PlayerSettings.sanitize({ volumeWeapons = -20 }).volumeWeapons, V.min)
			for _, bad in { 0 / 0, "50", true, {} } do
				T.expectEqual(PlayerSettings.sanitize({ volumeMaster = bad }).volumeMaster, V.default)
				T.expectEqual(PlayerSettings.sanitize({ volumeWeapons = bad }).volumeWeapons, V.default)
			end
		end)
	end)

	T.describe("PlayerSettings : échelle du HUD (#250)", function()
		local H = PlayerSettings.HUD_SCALE

		T.it("donne 100 % par défaut, y compris pour une sauvegarde d'avant le réglage", function()
			T.expectEqual(PlayerSettings.defaults().hudScale, 100)
			for _, raw in { nil, 42, {}, { sensitivity = 0.3 } } do
				T.expectEqual(PlayerSettings.sanitize(raw).hudScale, 100)
			end
		end)

		T.it("garde une valeur valide et l'arrondit au pourcent", function()
			T.expectEqual(PlayerSettings.sanitize({ hudScale = 50 }).hudScale, 50)
			T.expectEqual(PlayerSettings.sanitize({ hudScale = 72.4 }).hudScale, 72)
		end)

		T.it("borne à 50-100 % et retombe sur 100 % pour NaN et les mauvais types", function()
			T.expectEqual(PlayerSettings.sanitize({ hudScale = 10 }).hudScale, H.min)
			T.expectEqual(PlayerSettings.sanitize({ hudScale = 250 }).hudScale, H.max)
			for _, bad in { 0 / 0, "70", true, {} } do
				T.expectEqual(PlayerSettings.sanitize({ hudScale = bad }).hudScale, H.default)
			end
		end)

		T.it("convertit en facteur borné entre 0,5 et 1", function()
			T.expectEqual(PlayerSettings.hudScaleFactor(100), 1)
			T.expectEqual(PlayerSettings.hudScaleFactor(50), 0.5)
			T.expectEqual(PlayerSettings.hudScaleFactor(0), 0.5)
			T.expectEqual(PlayerSettings.hudScaleFactor(300), 1)
			T.expectEqual(PlayerSettings.hudScaleFactor(nil), 1)
			T.expectEqual(PlayerSettings.hudScaleFactor("x"), 1)
		end)
	end)

	T.describe("PlayerSettings : conseils de l'écran de mort (#291)", function()
		T.it("active les conseils par défaut, y compris pour un réglage sauvegardé avant eux", function()
			T.expectEqual(PlayerSettings.DEFAULT_DEATH_TIPS, true)
			T.expectEqual(PlayerSettings.defaults().deathTips, true)
			T.expectEqual(PlayerSettings.sanitize({ sensitivity = 0.25 }).deathTips, true, "champ absent")
		end)

		T.it("garde le choix du joueur", function()
			T.expectEqual(PlayerSettings.sanitize({ deathTips = false }).deathTips, false)
			T.expectEqual(PlayerSettings.sanitize({ deathTips = true }).deathTips, true)
		end)
	end)

	T.describe("PlayerSettings : démo de l'entraînement (#345)", function()
		T.it("affiche la démo par défaut, y compris pour un réglage sauvegardé avant elle", function()
			T.expectEqual(PlayerSettings.DEFAULT_TRAINING_DEMO, true)
			T.expectEqual(PlayerSettings.defaults().trainingDemo, true)
			T.expectEqual(PlayerSettings.sanitize({ sensitivity = 0.25 }).trainingDemo, true, "champ absent")
			T.expectEqual(PlayerSettings.sanitize({ trainingDemo = "non" }).trainingDemo, true, "valeur abîmée")
		end)

		T.it("garde le choix du joueur", function()
			T.expectEqual(PlayerSettings.sanitize({ trainingDemo = false }).trainingDemo, false)
			T.expectEqual(PlayerSettings.sanitize({ trainingDemo = true }).trainingDemo, true)
		end)
	end)

	T.describe("PlayerSettings.assignKey", function()
		local defaults = PlayerSettings.DEFAULT_SLOT_KEYS

		T.it("donne une touche libre à l'emplacement sans toucher aux autres", function()
			local keys = PlayerSettings.assignKey(defaults, 1, "Q")
			T.expectEqual(keys and keys[1], "Q")
			T.expectEqual(keys and keys[2], "Two")
			T.expectEqual(defaults[1], "One", "la table d'origine n'est pas modifiée")
		end)

		T.it("échange les touches quand un autre emplacement avait déjà celle-ci", function()
			local keys = PlayerSettings.assignKey(defaults, 1, "Two")
			T.expectEqual(keys and keys[1], "Two")
			T.expectEqual(keys and keys[2], "One")
		end)

		T.it("accepte de redonner sa propre touche à un emplacement", function()
			local keys = PlayerSettings.assignKey(defaults, 3, "Three")
			T.expectEqual(keys and keysOf(keys), keysOf(defaults))
		end)

		T.it("refuse les touches du jeu et les touches non proposées", function()
			for _, key in { "W", "A", "S", "D", "F", "P", "F3", "F4" } do
				local keys, reason = PlayerSettings.assignKey(defaults, 1, key)
				T.expectEqual(keys, nil, key)
				T.expectEqual(reason, "reserved", key)
			end
			for _, key in { "Space", "Tab", "Escape", "LeftShift", "Slash", "Unknown" } do
				local keys, reason = PlayerSettings.assignKey(defaults, 1, key)
				T.expectEqual(keys, nil, key)
				T.expectEqual(reason, "invalid", key)
			end
		end)

		T.it("refuse la touche du HUD pour une arme (une touche = une action)", function()
			local keys, reason = PlayerSettings.assignKey(defaults, 1, "H", "H")
			T.expectEqual(keys, nil)
			T.expectEqual(reason, "hud")
			local moved = PlayerSettings.assignKey(defaults, 1, "H", "G")
			T.expectEqual(moved and moved[1], "H", "touche du HUD ailleurs : H est libre")
		end)
	end)

	T.describe("PlayerSettings : touche du HUD (hudKey)", function()
		local defaults = PlayerSettings.DEFAULT_SLOT_KEYS

		T.it("vaut H par défaut, touche libre (ni réservée, ni d'arme)", function()
			T.expectEqual(PlayerSettings.DEFAULT_HUD_KEY, "H")
			T.expectEqual(PlayerSettings.defaults().hudKey, "H")
			T.expectEqual(PlayerSettings.isBindable("H"), true)
			T.expectEqual(table.find(defaults, "H"), nil)
			T.expectEqual(PlayerSettings.sanitize(nil).hudKey, "H")
			T.expectEqual(PlayerSettings.sanitize({ sensitivity = 0.25 }).hudKey, "H", "champ absent")
		end)

		T.it("garde une touche valide et libre", function()
			T.expectEqual(PlayerSettings.sanitize({ hudKey = "G" }).hudKey, "G")
			T.expectEqual(PlayerSettings.sanitize({ hudKey = "F6" }).hudKey, "F6")
		end)

		T.it("remet H pour une touche réservée, non proposée ou d'un autre type", function()
			for _, key in { "W", "P", "F3", "Space", "Tab", "Unknown", 42, true } do
				T.expectEqual(PlayerSettings.sanitize({ hudKey = key }).hudKey, "H", tostring(key))
			end
		end)

		T.it("remet H si une arme a la même touche, sans toucher aux armes", function()
			local keys = table.clone(defaults)
			keys[1] = "G"
			local s = PlayerSettings.sanitize({ hudKey = "G", slotKeys = keys })
			T.expectEqual(s.hudKey, "H")
			T.expectEqual(keysOf(s.slotKeys), keysOf(keys))
		end)

		T.it("garde les touches d'armes d'une sauvegarde d'avant le réglage qui a une arme sur H", function()
			local keys = table.clone(defaults)
			keys[1] = "H"
			for _, raw in { { slotKeys = keys }, { hudKey = "H", slotKeys = keys }, { hudKey = "W", slotKeys = keys } } do
				local s = PlayerSettings.sanitize(raw)
				T.expectEqual(keysOf(s.slotKeys), keysOf(keys), "touches d'armes intactes")
				-- A est réservée (déplacement) : première touche libre après H
				T.expectEqual(s.hudKey, "B")
			end
			-- Arme sur H et touche du HUD libre ailleurs : rien ne change
			local kept = PlayerSettings.sanitize({ hudKey = "G", slotKeys = keys })
			T.expectEqual(kept.hudKey, "G")
			T.expectEqual(keysOf(kept.slotKeys), keysOf(keys))
		end)

		T.it("freeHudKey : H s'il est libre, sinon la première touche proposée qu'aucune arme n'utilise", function()
			T.expectEqual(PlayerSettings.freeHudKey(defaults), "H")
			T.expectEqual(PlayerSettings.freeHudKey({ "H", "B", "C" }), "E")
		end)

		T.it("assignHudKey : accepte une touche libre, refuse réservée, non proposée ou d'arme", function()
			T.expectEqual((PlayerSettings.assignHudKey(defaults, "G")), "G")
			T.expectEqual((PlayerSettings.assignHudKey(defaults, "H")), "H")
			for _, case in { { "W", "reserved" }, { "P", "reserved" }, { "Space", "invalid" }, { "One", "slot" } } do
				local key, reason = PlayerSettings.assignHudKey(defaults, case[1])
				T.expectEqual(key, nil, case[1])
				T.expectEqual(reason, case[2], case[1])
			end
		end)
	end)

	T.describe("PlayerSettings.wheelStep", function()
		T.it("molette vers le haut : arme précédente par défaut, suivante si inversée, rien si coupée", function()
			T.expectEqual(PlayerSettings.wheelStep("previous", 1), -1)
			T.expectEqual(PlayerSettings.wheelStep("previous", -1), 1)
			T.expectEqual(PlayerSettings.wheelStep("next", 1), 1)
			T.expectEqual(PlayerSettings.wheelStep("next", -1), -1)
			T.expectEqual(PlayerSettings.wheelStep("off", 1), nil)
			T.expectEqual(PlayerSettings.wheelStep("previous", 0), nil)
		end)
	end)

	T.describe("PlayerSettings.keyLabel et slotForKey", function()
		T.it("affiche les chiffres en chiffres et retrouve l'emplacement d'une touche", function()
			T.expectEqual(PlayerSettings.keyLabel("One"), "1")
			T.expectEqual(PlayerSettings.keyLabel("Zero"), "0")
			T.expectEqual(PlayerSettings.keyLabel("F5"), "F5")
			T.expectEqual(PlayerSettings.slotForKey(PlayerSettings.DEFAULT_SLOT_KEYS, "Three"), 3)
			T.expectEqual(PlayerSettings.slotForKey(PlayerSettings.DEFAULT_SLOT_KEYS, "Q"), nil)
		end)
	end)
end
