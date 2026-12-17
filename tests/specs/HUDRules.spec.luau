return function(T, Loader)
	-- Même contexte pour les deux : HUDRules et le test lisent la même instance de KeyBindings
	local loader = Loader.new()
	local HUDRules = loader:require("src/client/ui/HUDRules")
	local KeyBindings = loader:require("src/shared/KeyBindings")

	T.describe("HUDRules.speedTier", function()
		T.it("place chaque vitesse dans le bon palier, seuils inclus", function()
			T.expectEqual(HUDRules.speedTier(0), 1)
			T.expectEqual(HUDRules.speedTier(29.9), 1)
			T.expectEqual(HUDRules.speedTier(30), 2)
			T.expectEqual(HUDRules.speedTier(69), 2)
			T.expectEqual(HUDRules.speedTier(70), 3)
			T.expectEqual(HUDRules.speedTier(120), 4)
			T.expectEqual(HUDRules.speedTier(180), 5)
			T.expectEqual(HUDRules.speedTier(1000), 5)
		end)
	end)

	-- Cette méthode permet de composer un état du HUD (HUDState) lorsqu'un test de visibilité en a besoin : en partie,
	-- menu fermé, sans lunette, sauf champs donnés.
	local function hud(fields: { [string]: any }?): HUDRules.HUDSnapshot
		local result = { gameState = "IN_ROUND", menuOpen = false, scoped = false }
		for key, value in fields or {} do
			(result :: any)[key] = value
		end
		return result
	end

	T.describe("HUDRules.crosshairVisible", function()
		T.it("n'affiche le crosshair que réglage actif, en partie, sans lunette ni menu ouvert", function()
			T.expectEqual(HUDRules.crosshairVisible(hud(), true), true)
			T.expectEqual(HUDRules.crosshairVisible(hud(), false), false, "réglage coupé")
			T.expectEqual(HUDRules.crosshairVisible(hud({ scoped = true }), true), false, "lunette")
			T.expectEqual(HUDRules.crosshairVisible(hud({ menuOpen = true }), true), false, "menu en partie ouvert")
		end)

		T.it("masque le crosshair hors partie : mort, menu principal, réapparition, résultat", function()
			for _, state in { "DEAD", "MENU", "INFOS", "SPAWNING", "RESULT" } do
				T.expectEqual(HUDRules.crosshairVisible(hud({ gameState = state }), true), false, state)
			end
		end)

		T.it("affiche le crosshair d'un rejeu au menu (#586), sauf à la lunette", function()
			T.expectEqual(HUDRules.crosshairVisible(hud({ gameState = "MENU", replay = true }), true), true)
			T.expectEqual(HUDRules.crosshairVisible(hud({ gameState = "MENU", replay = true }), false), false)
			T.expectEqual(
				HUDRules.crosshairVisible(hud({ gameState = "MENU", replay = true, scoped = true }), true),
				false,
				"lunette du joueur rejoué"
			)
		end)
	end)

	T.describe("HUDRules.keyDisplayEntries", function()
		local function ids(mode: string): string
			local list = {}
			for _, entry in HUDRules.keyDisplayEntries(mode) do
				table.insert(list, entry.id)
			end
			return table.concat(list, ",")
		end

		T.it("n'a aucune touche désactivé ou pour un mode inconnu", function()
			T.expectEqual(ids("off"), "")
			T.expectEqual(ids("nimporte"), "")
		end)

		T.it("simple : les quatre directions et le saut, sans accroupi ni actions", function()
			T.expectEqual(ids("simple"), "forward,left,back,right,jump")
		end)

		T.it("complet : simple plus accroupi, marche lente, tir, visée et inspection, sans armes", function()
			T.expectEqual(ids("full"), "forward,left,back,right,jump,fire,aim,inspect,crouch,walk")
		end)

		T.it("place chaque touche sur une case libre de la grille", function()
			for _, mode in { "simple", "full" } do
				local taken = {}
				for _, entry in HUDRules.keyDisplayEntries(mode) do
					for col = entry.col, entry.col + entry.width - 1 do
						local cell = col .. ":" .. entry.row
						T.expectEqual(
							taken[cell],
							nil,
							mode .. " " .. entry.id .. " chevauche " .. tostring(taken[cell])
						)
						taken[cell] = entry.id
					end
				end
			end
		end)

		T.it("lie chaque touche à un clavier ou à un bouton de souris", function()
			for _, entry in HUDRules.keyDisplayEntries("full") do
				T.expectEqual(entry.keys ~= nil or entry.mouse ~= nil, true, entry.id)
			end
		end)

		T.it("libelle chaque touche à la manette (#276) : flèches du stick, puis boutons", function()
			local labels = {}
			for _, entry in HUDRules.keyDisplayEntries("full") do
				local label = HUDRules.gamepadLabel(entry)
				T.expectEqual(label ~= "", true, entry.id)
				labels[entry.id] = label
			end
			T.expectEqual(labels.forward, "▲")
			T.expectEqual(labels.right, "▶")
			T.expectEqual(labels.jump, "A")
			T.expectEqual(labels.crouch, "B")
			T.expectEqual(labels.inspect, "Y")
			T.expectEqual(labels.walk, "L3")
			T.expectEqual(labels.fire, "RT")
			T.expectEqual(labels.aim, "LT")
		end)

		T.it("tire chaque action affichée des liaisons d'InputModule (KeyBindings, #224)", function()
			local keyMap = KeyBindings.keyMap()
			for _, entry in HUDRules.keyDisplayEntries("full") do
				if entry.mouse then
					T.expectEqual(entry.mouse, KeyBindings.MOUSE[entry.id], entry.id)
				else
					T.expectEqual(entry.keys, KeyBindings.KEYS[entry.id], entry.id)
					for _, key in entry.keys or {} do
						T.expectEqual(keyMap[key], entry.id, entry.id .. " " .. key)
					end
				end
			end
		end)
	end)

	T.describe("HUDRules.keyDisplayVisible", function()
		T.it("n'affiche les touches que mode actif, en partie, menu fermé", function()
			T.expectEqual(HUDRules.keyDisplayVisible(hud(), "simple"), true)
			T.expectEqual(HUDRules.keyDisplayVisible(hud(), "full"), true)
			T.expectEqual(HUDRules.keyDisplayVisible(hud(), "off"), false, "réglage coupé")
			T.expectEqual(HUDRules.keyDisplayVisible(hud({ menuOpen = true }), "full"), false, "menu en partie ouvert")
		end)

		T.it("garde les touches en lunette, les masque hors partie (mort comprise)", function()
			T.expectEqual(HUDRules.keyDisplayVisible(hud({ scoped = true }), "simple"), true, "lunette")
			for _, state in { "DEAD", "MENU", "INFOS", "SPAWNING", "RESULT" } do
				T.expectEqual(HUDRules.keyDisplayVisible(hud({ gameState = state }), "simple"), false, state)
			end
		end)

		T.it("masque les touches quand le joueur a masqué le HUD", function()
			T.expectEqual(HUDRules.keyDisplayVisible(hud({ hidden = true }), "full"), false)
			T.expectEqual(HUDRules.keyDisplayVisible(hud({ hidden = false }), "full"), true)
		end)
	end)

	T.describe("HUDRules.hudHidden", function()
		T.it("applique le masquage choisi par le joueur en partie, vivant ou mort", function()
			T.expectEqual(HUDRules.hudHidden(hud({ hidden = true })), true)
			T.expectEqual(HUDRules.hudHidden(hud({ hidden = true, gameState = "DEAD" })), true, "mort")
			T.expectEqual(HUDRules.hudHidden(hud({ hidden = true, scoped = true })), true, "lunette")
			T.expectEqual(HUDRules.hudHidden(hud({ hidden = true, menuOpen = true })), true, "menu en partie ouvert")
		end)

		T.it("n'applique rien sans masquage ni hors partie (menus, fin de manche, apparition)", function()
			T.expectEqual(HUDRules.hudHidden(hud()), false, "champ absent")
			T.expectEqual(HUDRules.hudHidden(hud({ hidden = false })), false)
			for _, state in { "MENU", "INFOS", "SPAWNING", "RESULT" } do
				T.expectEqual(HUDRules.hudHidden(hud({ hidden = true, gameState = state })), false, state)
			end
		end)

		T.it("ne touche pas au viseur : le crosshair reste visible HUD masqué", function()
			T.expectEqual(HUDRules.crosshairVisible(hud({ hidden = true }), true), true)
		end)
	end)

	T.describe("HUDRules.hudToggleAllowed", function()
		T.it("accepte la touche du HUD en partie, vivant ou mort, menu en partie fermé", function()
			T.expectEqual(HUDRules.hudToggleAllowed(hud()), true)
			T.expectEqual(HUDRules.hudToggleAllowed(hud({ gameState = "DEAD" })), true, "mort")
			T.expectEqual(HUDRules.hudToggleAllowed(hud({ menuOpen = true })), false, "menu en partie ouvert")
			for _, state in { "MENU", "INFOS", "SPAWNING", "RESULT" } do
				T.expectEqual(HUDRules.hudToggleAllowed(hud({ gameState = state })), false, state)
			end
		end)
	end)

	T.describe("HUDRules.keyDisplayMode (#291)", function()
		T.it("affiche le mode complet à un débutant, quel que soit son réglage", function()
			for _, setting in { "off", "simple", "full" } do
				T.expectEqual(HUDRules.keyDisplayMode(setting, true), "full", setting)
			end
			T.expectEqual(HUDRules.keyDisplayVisible(hud(), HUDRules.keyDisplayMode("off", true)), true)
		end)

		T.it("rend son réglage au joueur qui n'est plus débutant", function()
			for _, setting in { "off", "simple", "full" } do
				T.expectEqual(HUDRules.keyDisplayMode(setting, false), setting, setting)
				T.expectEqual(HUDRules.keyDisplayMode(setting, false, "keyboard"), setting, setting)
				T.expectEqual(HUDRules.keyDisplayMode(setting, false, "gamepad"), setting, setting)
			end
		end)

		T.it("masque le clavier affiché au tactile, débutant compris (#772 étape 6)", function()
			for _, setting in { "off", "simple", "full" } do
				T.expectEqual(HUDRules.keyDisplayMode(setting, true, "touch"), "off", setting)
				T.expectEqual(HUDRules.keyDisplayMode(setting, false, "touch"), "off", setting)
			end
			T.expectEqual(HUDRules.keyDisplayVisible(hud(), HUDRules.keyDisplayMode("full", true, "touch")), false)
		end)
	end)

	T.describe("HUDRules.keyDisplayGridSize", function()
		T.it("mesure le clavier projeté : 3 colonnes en simple, 6 en full, 3 rangées, rien en off", function()
			-- Largeur : (colonnes - écart + 2 x marge de plaque) x 44 px, arrondie, + 2 x 4 px de marge
			local w, h = HUDRules.keyDisplayGridSize("simple")
			T.expectEqual(w, 151)
			-- Hauteur : profondeur x sin 58° + (touche + plaque) x cos 58°, mêmes unités
			T.expectEqual(h, 144)
			T.expectEqual((HUDRules.keyDisplayGridSize("full")), 283)
			local offW, offH = HUDRules.keyDisplayGridSize("off")
			T.expectEqual(offW, 0)
			T.expectEqual(offH, 0)
		end)

		T.it("garde des touches de la taille d'avant : la largeur suit la grille plate plus la plaque", function()
			local view = HUDRules.KEY_DISPLAY_VIEW
			local flat = 6 * 44 - 4
			local plate = math.ceil(2 * view.plateMargin * 44 * view.scale) + 2 * view.pad
			T.expectEqual((HUDRules.keyDisplayGridSize("full")) - flat <= plate, true)
		end)
	end)

	T.describe("HUDRules.roundTimerOverMenu", function()
		T.it("passe le timer au-dessus du menu en partie ouvert, vivant ou mort, lunette ou non", function()
			T.expectEqual(HUDRules.roundTimerOverMenu(hud({ menuOpen = true })), true)
			T.expectEqual(HUDRules.roundTimerOverMenu(hud({ menuOpen = true, gameState = "DEAD" })), true, "mort")
			T.expectEqual(HUDRules.roundTimerOverMenu(hud({ menuOpen = true, scoped = true })), true, "lunette")
		end)

		T.it("laisse le timer dans le HUD menu fermé", function()
			T.expectEqual(HUDRules.roundTimerOverMenu(hud()), false)
			T.expectEqual(HUDRules.roundTimerOverMenu(hud({ gameState = "DEAD" })), false, "mort")
		end)
	end)

	T.describe("HUDRules.gameHudVisible", function()
		T.it("n'affiche le HUD de jeu qu'en partie avec un personnage vivant", function()
			T.expectEqual(HUDRules.gameHudVisible("IN_ROUND"), true)
			for _, state in { "MENU", "INFOS", "SPAWNING", "DEAD", "RESULT" } do
				T.expectEqual(HUDRules.gameHudVisible(state), false)
			end
		end)
	end)

	T.describe("HUDRules.killFeedVisible", function()
		T.it("affiche le kill feed en partie, vivant ou mort", function()
			T.expectEqual(HUDRules.killFeedVisible("IN_ROUND"), true)
			T.expectEqual(HUDRules.killFeedVisible("DEAD"), true)
			for _, state in { "MENU", "INFOS", "SPAWNING", "RESULT" } do
				T.expectEqual(HUDRules.killFeedVisible(state), false)
			end
		end)
	end)

	T.describe("HUDRules.killDetail", function()
		-- Texte et icône de tête rendus ensemble, en une chaîne comparable
		local function detail(killer: string?, weapon: string?, headshot: boolean): string
			local text, icon = HUDRules.killDetail(killer, weapon, headshot)
			return text .. (if icon then " +icône" else "")
		end

		T.it(
			"donne l'arme, l'icône de tête (à la place du mot TÊTE) si tir à la tête, et Chute sans tueur",
			function()
				T.expectEqual(detail("Kev", "AWP", false), "AWP")
				T.expectEqual(detail("Kev", "AWP", true), "AWP +icône")
				T.expectEqual(detail("Kev", "M9Bayonet", false), "M9 Bayonet", "casse de la refonte (#772)")
				T.expectEqual(detail("Kev", nil, true), " +icône", "tête sans arme connue : l'icône seule")
				T.expectEqual(detail(nil, "AWP", true), "Chute", "pas d'icône sans tueur")
			end
		)
	end)

	T.describe("HUDRules.feedSilhouetteWidth (#772 étape 5)", function()
		T.it("donne 58 px au sniper, 44 au couteau, rien sans arme", function()
			T.expectEqual(HUDRules.feedSilhouetteWidth("AWP"), 58)
			T.expectEqual(HUDRules.feedSilhouetteWidth("M9Bayonet"), 44)
			T.expectEqual(HUDRules.feedSilhouetteWidth("Karambit"), 44)
			T.expectEqual(HUDRules.feedSilhouetteWidth(nil), nil)
			T.expectEqual(HUDRules.feedSilhouetteWidth(""), nil)
		end)

		T.it("donne la largeur du sniper à une arme hors catalogue", function()
			T.expectEqual(HUDRules.feedSilhouetteWidth("ArmeInconnue"), 58)
		end)
	end)

	T.describe("HUDRules.ordinal (#772 étape 5)", function()
		-- Cette méthode permet de recoller chiffre et suffixe lorsqu'un test compare un ordinal complet.
		local function ordinal(rank: number, language: string): string
			local digits, suffix = HUDRules.ordinal(rank, language)
			return digits .. suffix
		end

		T.it("écrit 1er puis 2e, 3e… en français", function()
			T.expectEqual(ordinal(1, "fr"), "1er")
			T.expectEqual(ordinal(2, "fr"), "2e")
			T.expectEqual(ordinal(3, "fr"), "3e")
			T.expectEqual(ordinal(11, "fr"), "11e")
			T.expectEqual(ordinal(21, "fr"), "21e")
		end)

		T.it("écrit 1st, 2nd, 3rd, 4th en anglais, et 11th à 13th", function()
			T.expectEqual(ordinal(1, "en"), "1st")
			T.expectEqual(ordinal(2, "en"), "2nd")
			T.expectEqual(ordinal(3, "en"), "3rd")
			T.expectEqual(ordinal(4, "en"), "4th")
			T.expectEqual(ordinal(11, "en"), "11th")
			T.expectEqual(ordinal(12, "en"), "12th")
			T.expectEqual(ordinal(13, "en"), "13th")
			T.expectEqual(ordinal(21, "en"), "21st")
			T.expectEqual(ordinal(22, "en"), "22nd")
			T.expectEqual(ordinal(23, "en"), "23rd")
			T.expectEqual(ordinal(111, "en"), "111th")
		end)

		T.it("garde le chiffre à part du suffixe (écrit plus petit)", function()
			local digits, suffix = HUDRules.ordinal(12, "fr")
			T.expectEqual(digits, "12")
			T.expectEqual(suffix, "e")
		end)
	end)

	T.describe("HUDRules.scoreboardFirstRow (#772 étape 5)", function()
		T.it("montre le haut tant que tout tient ou que ta ligne est visible", function()
			T.expectEqual(HUDRules.scoreboardFirstRow(3, 8), 1)
			T.expectEqual(HUDRules.scoreboardFirstRow(9, 12), 1, "9e : dernière ligne visible")
			T.expectEqual(HUDRules.scoreboardFirstRow(nil, 12), 1, "pas de ligne à toi")
		end)

		T.it("fait défiler jusqu'à ta ligne, en dernière ligne visible, sans dépasser la fin", function()
			T.expectEqual(HUDRules.scoreboardFirstRow(10, 12), 2)
			T.expectEqual(HUDRules.scoreboardFirstRow(12, 12), 4)
			T.expectEqual(HUDRules.scoreboardFirstRow(12, 20), 4)
		end)

		T.it("fin de round : 8 lignes visibles (#772 étape 6)", function()
			T.expectEqual(HUDRules.scoreboardFirstRow(8, 12, HUDRules.RESULT_VISIBLE), 1)
			T.expectEqual(HUDRules.scoreboardFirstRow(9, 12, HUDRules.RESULT_VISIBLE), 2)
			T.expectEqual(HUDRules.scoreboardFirstRow(12, 12, HUDRules.RESULT_VISIBLE), 5)
			T.expectEqual(HUDRules.scoreboardFirstRow(5, 8, HUDRules.RESULT_VISIBLE), 1)
		end)
	end)

	T.describe("HUDRules.scoreRowText (#772 étape 6)", function()
		T.it("la taille du texte suit la hauteur de ligne", function()
			local tab = HUDRules.scoreRowText(HUDRules.SCOREBOARD_ROW)
			T.expectEqual(tab.figure, 22)
			T.expectEqual(tab.text, 20)
			local result = HUDRules.scoreRowText(HUDRules.RESULT_ROW)
			T.expectEqual(result.figure, 20, "rang et kills Oswald 20 (Fin.dc.html)")
			T.expectEqual(result.text, 18, "nom, morts, K/M 18")
			T.expectEqual(HUDRules.scoreRowText(40).figure, 22, "autre hauteur : celles de Tab")
		end)

		T.it("garde des lignes de 52 px sous Tab et de 32 px en fin de round", function()
			T.expectEqual(HUDRules.SCOREBOARD_ROW, 52)
			T.expectEqual(HUDRules.RESULT_ROW, 32)
		end)
	end)

	T.describe("HUDRules : classement tenu (#772 étape 5)", function()
		T.it("masque viseur, affichage des touches, vitesse, armes et fil des kills", function()
			local held = hud({ scoreboard = true })
			T.expectEqual(HUDRules.scoreboardHeld(held), true)
			T.expectEqual(HUDRules.crosshairVisible(held, true), false, "viseur")
			T.expectEqual(HUDRules.keyDisplayVisible(held, "full"), false, "affichage des touches")
			T.expectEqual(HUDRules.edgeHidden(held), true, "vitesse, barre d'armes, fil des kills")
		end)

		T.it("garde le chrono au-dessus du voile", function()
			T.expectEqual(HUDRules.roundTimerOverMenu(hud({ scoreboard = true })), true)
			T.expectEqual(HUDRules.roundTimerOverMenu(hud({ scoreboard = true, gameState = "DEAD" })), true, "mort")
		end)

		T.it("ne masque rien relâché", function()
			local released = hud({ scoreboard = false })
			T.expectEqual(HUDRules.scoreboardHeld(released), false)
			T.expectEqual(HUDRules.crosshairVisible(released, true), true)
			T.expectEqual(HUDRules.keyDisplayVisible(released, "full"), true)
			T.expectEqual(HUDRules.edgeHidden(released), false)
			T.expectEqual(HUDRules.roundTimerOverMenu(released), false)
		end)

		T.it("cache aussi vitesse, armes et fil quand le joueur masque le HUD", function()
			T.expectEqual(HUDRules.edgeHidden(hud({ hidden = true })), true)
			T.expectEqual(HUDRules.edgeHidden(hud({ hidden = true, gameState = "MENU" })), false, "au menu")
		end)
	end)

	T.describe("HUDRules.pushKillFeed / pruneKillFeed", function()
		local function entry(victim: string, at: number)
			return { killer = "Kev", victim = victim, weapon = "AWP", headshot = false, mine = false, at = at }
		end

		T.it("met la mort la plus récente en premier et garde KILL_FEED_MAX lignes", function()
			local feed = {}
			for i = 1, HUDRules.KILL_FEED_MAX + 2 do
				feed = HUDRules.pushKillFeed(feed, entry("V" .. i, i * 0.1), i * 0.1)
			end
			T.expectEqual(#feed, HUDRules.KILL_FEED_MAX)
			T.expectEqual(feed[1].victim, "V" .. (HUDRules.KILL_FEED_MAX + 2))
			T.expectEqual(feed[HUDRules.KILL_FEED_MAX].victim, "V3")
		end)

		T.it("retire les lignes affichées depuis KILL_FEED_DURATION", function()
			local feed = { entry("Récent", 10), entry("Ancien", 10 - HUDRules.KILL_FEED_DURATION) }
			local kept = HUDRules.pruneKillFeed(feed, 10)
			T.expectEqual(#kept, 1)
			T.expectEqual(kept[1].victim, "Récent")
			T.expectEqual(#HUDRules.pushKillFeed(feed, entry("Neuf", 10), 10), 2)
		end)
	end)

	T.describe("HUDRules.acceptsRoundResult", function()
		T.it("n'accepte le résultat de round qu'en partie (vivant ou mort)", function()
			T.expectEqual(HUDRules.acceptsRoundResult("IN_ROUND"), true)
			T.expectEqual(HUDRules.acceptsRoundResult("DEAD"), true)
			for _, state in { "MENU", "INFOS", "SPAWNING", "RESULT" } do
				T.expectEqual(HUDRules.acceptsRoundResult(state), false)
			end
		end)
	end)

	T.describe("HUDRules.speedFill", function()
		T.it("remplit la ligne proportionnellement, pleine au dernier palier, bornée à 0 et 1", function()
			T.expectEqual(HUDRules.speedFill(0), 0)
			T.expectEqual(HUDRules.speedFill(90), 0.5)
			T.expectEqual(HUDRules.speedFill(180), 1)
			T.expectEqual(HUDRules.speedFill(1000), 1)
			T.expectEqual(HUDRules.speedFill(-5), 0)
		end)
	end)

	T.describe("HUDRules.formatTimer", function()
		T.it("formate en m:ss et borne à zéro", function()
			T.expectEqual(HUDRules.formatTimer(300), "5:00")
			T.expectEqual(HUDRules.formatTimer(65), "1:05")
			T.expectEqual(HUDRules.formatTimer(9.7), "0:09")
			T.expectEqual(HUDRules.formatTimer(-3), "0:00")
		end)

		T.it("passe en alerte à 30 s et moins", function()
			T.expectEqual(HUDRules.isLowTime(31), false)
			T.expectEqual(HUDRules.isLowTime(30), true)
		end)
	end)

	T.describe("HUDRules.sortScores / rankOf", function()
		local scores = {
			[1] = { name = "manyonne", kills = 0, deaths = 3 },
			[2] = { name = "Specter", kills = 3, deaths = 2 },
			[3] = { name = "Ramsey", kills = 3, deaths = 1 },
			[4] = { name = "Volkov", kills = 3, deaths = 2 },
		}

		T.it("trie par kills, puis morts, puis nom", function()
			local sorted = HUDRules.sortScores(scores)
			T.expectEqual(sorted[1].name, "Ramsey")
			T.expectEqual(sorted[2].name, "Specter")
			T.expectEqual(sorted[3].name, "Volkov")
			T.expectEqual(sorted[4].name, "manyonne")
		end)

		T.it("retrouve le rang du joueur local, nil s'il est absent", function()
			local sorted = HUDRules.sortScores(scores)
			T.expectEqual(HUDRules.rankOf(sorted, "manyonne"), 4)
			T.expectEqual(HUDRules.rankOf(sorted, "Inconnu"), nil)
		end)
	end)

	T.describe("HUDRules.formatKD / secondsLeft", function()
		T.it("calcule le K/D sans division par zéro", function()
			T.expectEqual(HUDRules.formatKD(3, 2), "1.50")
			T.expectEqual(HUDRules.formatKD(1, 0), "1.00")
			T.expectEqual(HUDRules.formatKD(0, 3), "0.00")
		end)

		T.it("arrondit le compte à rebours à la seconde supérieure", function()
			T.expectEqual(HUDRules.secondsLeft(12.5, 10), 3)
			T.expectEqual(HUDRules.secondsLeft(12, 10), 2)
			T.expectEqual(HUDRules.secondsLeft(10, 12), 0)
		end)
	end)

	T.describe("HUDRules.cycleSlot", function()
		T.it("passe à l'emplacement voisin en bouclant dans les deux sens", function()
			T.expectEqual(HUDRules.cycleSlot(1, 3, 1), 2)
			T.expectEqual(HUDRules.cycleSlot(3, 3, 1), 1)
			T.expectEqual(HUDRules.cycleSlot(1, 3, -1), 3)
			T.expectEqual(HUDRules.cycleSlot(2, 2, -1), 1)
		end)

		T.it("part d'un bout sans arme en main, et ne renvoie rien sans arme", function()
			T.expectEqual(HUDRules.cycleSlot(nil, 3, 1), 1)
			T.expectEqual(HUDRules.cycleSlot(nil, 3, -1), 3)
			T.expectEqual(HUDRules.cycleSlot(nil, 0, 1), nil)
			T.expectEqual(HUDRules.cycleSlot(1, 0, -1), nil)
		end)
	end)

	T.describe("HUDRules.weaponName (#772 étape 5)", function()
		T.it("espace les mots d'un nom d'outil sans forcer les capitales", function()
			T.expectEqual(HUDRules.weaponName("AWP"), "AWP")
			T.expectEqual(HUDRules.weaponName("M9Bayonet"), "M9 Bayonet")
			T.expectEqual(HUDRules.weaponName("Karambit"), "Karambit")
		end)
	end)

	T.describe("HUDRules.weaponLabel", function()
		T.it("sépare les mots collés et passe en majuscules", function()
			T.expectEqual(HUDRules.weaponLabel("M9Bayonet"), "M9 BAYONET")
			T.expectEqual(HUDRules.weaponLabel("AWP"), "AWP")
			T.expectEqual(HUDRules.weaponLabel("DesertEagle"), "DESERT EAGLE")
		end)
	end)

	T.describe("HUDRules.slotOrder", function()
		T.it("range SNIPER puis COUTEAU (#280) sans modifier la liste reçue", function()
			local names = { "M9Bayonet", "AWP" }
			local sorted = HUDRules.slotOrder(names)
			T.expectEqual(sorted[1], "AWP")
			T.expectEqual(sorted[2], "M9Bayonet")
			T.expectEqual(names[1], "M9Bayonet")
		end)

		T.it("un outil hors catalogue passe après les emplacements, même s'il précède dans l'alphabet", function()
			T.expectEqual(
				table.concat(HUDRules.slotOrder({ "Inconnu", "Karambit", "AWP" }), ","),
				"AWP,Karambit,Inconnu"
			)
		end)
	end)

	T.describe("HUDRules : annonce de mort (#137)", function()
		T.it("lit les noms et drapeaux bot sans Player", function()
			local death = HUDRules.readDeath({
				victimId = 7,
				victimName = "Alice",
				victimIsBot = false,
				killerId = -1,
				killerName = "Marcel",
				killerIsBot = true,
				weapon = "AWP",
				headshot = true,
			}, 7)
			T.expectEqual(death.victim, "Alice")
			T.expectEqual(death.killer, "Marcel")
			T.expectEqual(death.killerIsBot, true)
			T.expectEqual(death.victimIsBot, false)
			T.expectEqual(death.mine, true, "le joueur local est la victime")
		end)

		T.it("reconnaît le joueur local tueur d'un bot", function()
			local death = HUDRules.readDeath(
				{ victimId = -2, victimName = "Lucie", victimIsBot = true, killerId = 7, killerName = "Alice" },
				7
			)
			T.expectEqual(death.mine, true)
			T.expectEqual(death.victimIsBot, true)
			T.expectEqual(death.killerIsBot, false)
		end)

		T.it("traite une mort sans tueur comme une chute", function()
			local death = HUDRules.readDeath({ victimId = -2, victimName = "Lucie", victimIsBot = true }, 7)
			T.expectEqual(death.killer, nil)
			T.expectEqual(death.killerId, nil)
			T.expectEqual(death.mine, false)
			T.expectEqual(HUDRules.killDetail(death.killer, death.weapon, death.headshot), "Chute")
		end)

		T.it("refuse une annonce mal formée", function()
			T.expectEqual(HUDRules.readDeath(nil, 7), nil)
			T.expectEqual(HUDRules.readDeath({ victimId = 7 }, 7), nil, "sans nom de victime")
		end)

		T.it("ne prend pas un bot homonyme pour le joueur local au classement", function()
			local sorted = {
				{ name = "Alice", isBot = true, kills = 3, deaths = 0 },
				{ name = "Alice", isBot = false, kills = 1, deaths = 0 },
			}
			T.expectEqual(HUDRules.rankOf(sorted, "Alice"), 2)
		end)

		T.it("échappe un nom pour le RichText", function()
			T.expectEqual(HUDRules.escapeRichText("<a&b>"), "&lt;a&amp;b&gt;")
		end)
	end)

	T.describe("HUDRules : fiche de statistiques de l'accueil (#301)", function()
		T.it("vue non chargée : « — » partout, ratio compris", function()
			local view = HUDRules.statsView(nil)
			for _, key in { "kills", "deaths", "ratio", "roundsPlayed", "roundsWon" } do
				T.expectEqual(view[key], HUDRules.STATS_UNKNOWN, key)
			end
			T.expectEqual(HUDRules.STATS_UNKNOWN, "—")
		end)

		T.it("ratio : deux décimales comme le classement, sans mort il vaut les kills", function()
			T.expectEqual(HUDRules.statsRatio(0, 0), "0.00")
			T.expectEqual(HUDRules.statsRatio(7, 0), "7.00")
			T.expectEqual(HUDRules.statsRatio(3, 2), "1.50")
			T.expectEqual(HUDRules.statsRatio(2, 3), "0.67")
			T.expectEqual(HUDRules.statsRatio(250, 0), "250", "à partir de 100, sans décimale")
			T.expectEqual(
				HUDRules.statsRatio(19999, 200),
				"100",
				"99.995 arrondi à 100 : sans décimale, pas « 100.00 »"
			)
			T.expectEqual(HUDRules.statsRatio(19899, 200), "99.50", "même arrondi que le classement")
			T.expectEqual(HUDRules.statsRatio(3, 2), HUDRules.formatKD(3, 2), "identique au classement sous 100")
			T.expectEqual(HUDRules.statsRatio(25000, 0), "25.0k")
		end)

		T.it("grands nombres : chiffres complets sous 10 000, puis k et M tronqués", function()
			T.expectEqual(HUDRules.formatCount(0), "0")
			T.expectEqual(HUDRules.formatCount(999), "999")
			T.expectEqual(HUDRules.formatCount(1000), "1 000")
			T.expectEqual(HUDRules.formatCount(9999), "9 999")
			T.expectEqual(HUDRules.formatCount(10000), "10.0k")
			T.expectEqual(HUDRules.formatCount(12345), "12.3k")
			T.expectEqual(HUDRules.formatCount(99999), "99.9k", "tronqué : jamais 100.0k")
			T.expectEqual(HUDRules.formatCount(123456), "123k")
			T.expectEqual(HUDRules.formatCount(999999), "999k")
			T.expectEqual(HUDRules.formatCount(1000000), "1.0M")
			T.expectEqual(HUDRules.formatCount(1250000), "1.2M")
			T.expectEqual(HUDRules.formatCount(123456789), "123M")
		end)

		T.it("vue chargée : compteurs mis en forme", function()
			local view = HUDRules.statsView({ kills = 12345, deaths = 0, roundsPlayed = 40, roundsWon = 9 })
			T.expectEqual(view.kills, "12.3k")
			T.expectEqual(view.deaths, "0")
			T.expectEqual(view.ratio, "12.3k")
			T.expectEqual(view.roundsPlayed, "40")
			T.expectEqual(view.roundsWon, "9")
		end)
	end)

	T.describe("HUDRules.readRoundResult (#295, #772 étape 6)", function()
		local ME = 42
		-- Cette méthode permet de composer un score envoyé par RoundResult lorsqu'un test décrit une fin de manche.
		local function entry(id: number, name: string, kills: number, deaths: number, isBot: boolean?)
			return { id = id, name = name, isBot = isBot == true, kills = kills, deaths = deaths }
		end
		local scores = {
			entry(1, "Ramsey", 3, 1),
			entry(-1, "Marcel", 5, 2, true),
			entry(ME, "manyonne", 0, 3),
			entry(2, "Specter", 3, 2),
			entry(3, "Volkov", 1, 0),
		}

		-- Cette méthode permet de lister les lignes de l'écran de fin lorsqu'un test vérifie leur ordre.
		local function rowNames(view): string
			local names = {}
			for _, row in view.rows do
				table.insert(names, row.rank .. ":" .. row.score.name)
			end
			return table.concat(names, ",")
		end

		T.it("montre tous les joueurs dans l'ordre du classement de Tab", function()
			local view = HUDRules.readRoundResult({ outcome = "winner", winnerId = -1, scores = scores }, ME)
			T.expectEqual(rowNames(view), "1:Marcel,2:Ramsey,3:Specter,4:Volkov,5:manyonne")
			local sorted = HUDRules.sortScores(scores)
			for i, row in view.rows do
				T.expectEqual(row.score.id, sorted[i].id)
			end
		end)

		T.it("donne la ligne du joueur local, où qu'elle soit (colonne « Ton round »)", function()
			local view = HUDRules.readRoundResult({ outcome = "winner", winnerId = -1, scores = scores }, ME)
			T.expect(view.me ~= nil, "joueur dernier")
			T.expectEqual(view.me and view.me.rank, 5)
			T.expectEqual(view.me and view.me.score.kills, 0)
			T.expectEqual(view.me and view.me.score.deaths, 3)
			T.expectEqual(#view.rows, 5, "« sur 5 »")
			local first = { entry(ME, "manyonne", 9, 1), entry(-1, "Marcel", 5, 2, true) }
			local top = HUDRules.readRoundResult({ outcome = "winner", winnerId = ME, scores = first }, ME)
			T.expectEqual(top.me and top.me.rank, 1, "premier : ligne quand même donnée")
			T.expectEqual(top.me and top.me.isMe, true)
		end)

		T.it("résout un bot vainqueur par son id : « BOT Marcel remporte le round »", function()
			local view = HUDRules.readRoundResult({ outcome = "winner", winnerId = -1, scores = scores }, ME)
			T.expectEqual(view.hasWinner, true)
			T.expectEqual(view.meWins, false)
			local heading = HUDRules.resultHeading(view)
			T.expectEqual(heading.title, "BOT Marcel")
			T.expectEqual(heading.translate, false)
			T.expectEqual(heading.subtitle, "remporte le round")
		end)

		T.it("victoire du joueur local : « Victoire / Tu remportes le round », sans ligne en double", function()
			local mine = { entry(ME, "manyonne", 4, 0), entry(-1, "manyonne", 1, 1, true) }
			local view = HUDRules.readRoundResult({ outcome = "winner", winnerId = ME, scores = mine }, ME)
			T.expectEqual(view.meWins, true)
			T.expectEqual(view.rows[1].isMe, true)
			T.expectEqual(view.rows[2].isMe, false, "bot homonyme")
			local heading = HUDRules.resultHeading(view)
			T.expectEqual(heading.title, "VICTOIRE")
			T.expectEqual(heading.translate, true)
			T.expectEqual(heading.subtitle, "Tu remportes le round")
		end)

		T.it("égalité : ex æquo relus avec ScoreRules.compare, sous-titre composé à part", function()
			local tie = {
				entry(-1, "Simone", 20, 10, true),
				entry(-2, "Odette", 20, 15, true),
				entry(ME, "manyonne", 20, 10),
				entry(-3, "Lucie", 13, 12, true),
			}
			local view = HUDRules.readRoundResult({ outcome = "tie", scores = tie }, ME)
			T.expectEqual(#view.tied, 2, "Odette a plus de morts : pas ex æquo")
			-- Ordre du tableau (sortScores : à égalité parfaite, ordre alphabétique)
			T.expectEqual(view.tied[1].score.name, "Simone")
			T.expectEqual(view.tied[2].score.name, "manyonne")
			T.expectEqual(view.hasWinner, false)
			local heading = HUDRules.resultHeading(view)
			T.expectEqual(heading.title, "ÉGALITÉ")
			T.expectEqual(heading.subtitle, nil)
			T.expectEqual(HUDRules.resultName(view.tied[2], "(toi)"), "manyonne (toi)", "ton nom comme dans le tableau")
			T.expectEqual(HUDRules.resultName(view.tied[1], "(toi)"), "BOT Simone")
		end)

		T.it("aucun vainqueur : titre seul ; pas d'ex æquo hors égalité", function()
			local none = HUDRules.readRoundResult({ outcome = "none", scores = scores }, ME)
			local heading = HUDRules.resultHeading(none)
			T.expectEqual(heading.title, "AUCUN VAINQUEUR")
			T.expectEqual(heading.subtitle, nil)
			T.expectEqual(none.hasWinner, false)
			T.expectEqual(#none.tied, 0)
		end)

		T.it("ne donne pas de ligne à un joueur absent de la manche (revenu au menu)", function()
			local view = HUDRules.readRoundResult({ outcome = "winner", winnerId = 1, scores = scores }, 999)
			T.expectEqual(view.me, nil)
			T.expectEqual(#view.rows, 5)
		end)

		T.it("ignore un vainqueur absent des scores et les entrées mal formées", function()
			local view = HUDRules.readRoundResult({
				outcome = "winner",
				winnerId = 7,
				scores = { entry(1, "Ramsey", 1, 0), { name = "sans id", kills = 1, deaths = 0 }, "x" },
			}, ME)
			T.expectEqual(HUDRules.resultHeading(view).title, "AUCUN VAINQUEUR")
			T.expectEqual(#view.rows, 1)
			local empty = HUDRules.readRoundResult(nil, ME)
			T.expectEqual(HUDRules.resultHeading(empty).title, "AUCUN VAINQUEUR")
			T.expectEqual(#empty.rows, 0)
		end)
	end)

	T.describe("HUDRules.joinNames (#772 étape 6)", function()
		T.it("deux noms : « a et b » / « a and b »", function()
			T.expectEqual(HUDRules.joinNames({ "BOT Simone", "BOT Odette" }, "fr"), "BOT Simone et BOT Odette")
			T.expectEqual(HUDRules.joinNames({ "BOT Simone", "BOT Odette" }, "en"), "BOT Simone and BOT Odette")
		end)

		T.it("trois noms ou plus : « a, b et c » / « a, b and c »", function()
			T.expectEqual(HUDRules.joinNames({ "a", "b", "c" }, "fr"), "a, b et c")
			T.expectEqual(HUDRules.joinNames({ "a", "b", "c" }, "en"), "a, b and c")
			T.expectEqual(HUDRules.joinNames({ "a", "b", "c", "d" }, "fr"), "a, b, c et d")
		end)

		T.it("un nom seul ou aucun", function()
			T.expectEqual(HUDRules.joinNames({ "a" }, "fr"), "a")
			T.expectEqual(HUDRules.joinNames({}, "en"), "")
		end)
	end)

	T.describe("HUDRules.flooredTextSize", function()
		T.it("garde la taille de base tant qu'elle reste au-dessus du plancher à l'écran", function()
			T.expectEqual(HUDRules.flooredTextSize(50, 0.5), 50)
			T.expectEqual(HUDRules.flooredTextSize(13, 0.75), 13, "plus petit texte à 100 %, plus petit écran")
			T.expectEqual(HUDRules.flooredTextSize(16, 1), 16)
			T.expectEqual(HUDRules.flooredTextSize(18, 0.5), 18, "pile au plancher")
		end)

		T.it("relève un texte réduit sous le plancher jusqu'à 9 px à l'écran", function()
			T.expectEqual(HUDRules.flooredTextSize(16, 0.5), 18)
			T.expectEqual(HUDRules.flooredTextSize(13, 0.5), 18)
			T.expectEqual(HUDRules.flooredTextSize(12, 0.375), 24, "cas de l'issue : 4,5 px avant")
			T.expectEqual(HUDRules.flooredTextSize(16, 0.375), 24)
			T.expectEqual(HUDRules.flooredTextSize(13, 0.7), 13, "13 x 0,7 = 9,1")
			T.expectEqual(HUDRules.flooredTextSize(13, 0.6), 15, "ceil(9 / 0,6)")
		end)

		T.it("ne change rien à 100 % quelle que soit l'échelle d'écran (0,75 à 1,6)", function()
			for _, base in { 13, 16, 17, 18, 22, 26, 34, 50, 56 } do
				for _, screen in { 0.75, 1, 1.5, 1.6 } do
					T.expectEqual(HUDRules.flooredTextSize(base, screen), base, base .. " px x " .. screen)
				end
			end
		end)

		T.it("accepte un plancher donné et ignore une échelle nulle", function()
			T.expectEqual(HUDRules.flooredTextSize(10, 0.5, 12), 24)
			T.expectEqual(HUDRules.flooredTextSize(10, 0), 10)
		end)
	end)

	T.describe("HUDRules.percentText / parsePercent", function()
		T.it("affiche des pourcents entiers suivis de « % »", function()
			T.expectEqual(HUDRules.percentText(50), "50 %")
			T.expectEqual(HUDRules.percentText(100), "100 %")
			T.expectEqual(HUDRules.percentText(72.6), "73 %")
		end)

		T.it("relit une saisie avec ou sans « % »", function()
			T.expectEqual(HUDRules.parsePercent("50 %"), 50)
			T.expectEqual(HUDRules.parsePercent("75%"), 75)
			T.expectEqual(HUDRules.parsePercent(" 80 "), 80)
			T.expectEqual(HUDRules.parsePercent(HUDRules.percentText(65)), 65)
			T.expectEqual(HUDRules.parsePercent("abc"), nil)
			T.expectEqual(HUDRules.parsePercent("%"), nil)
		end)
	end)

	T.describe("HUDRules.nextMapName", function()
		T.it("annonce la map suivante en majuscules, rien si elle manque ou ne change pas", function()
			T.expectEqual(HUDRules.nextMapName("Radoub", "Dizzy"), "Radoub")
			T.expectEqual(HUDRules.nextMapName("Dizzy", "Dizzy"), nil)
			T.expectEqual(HUDRules.nextMapName(nil, "Dizzy"), nil)
			T.expectEqual(HUDRules.nextMapName("", "Dizzy"), nil)
		end)
	end)

	T.describe("HUDRules.mapTitle", function()
		T.it("affiche la map à la première manche et à chaque changement, pas à une réapparition", function()
			T.expectEqual(HUDRules.mapTitle("Dizzy", nil), "DIZZY")
			T.expectEqual(HUDRules.mapTitle("Dizzy", "Dizzy"), nil)
			T.expectEqual(HUDRules.mapTitle("Radoub", "Dizzy"), "RADOUB")
			T.expectEqual(HUDRules.mapTitle(nil, "Dizzy"), nil)
		end)
	end)
end
