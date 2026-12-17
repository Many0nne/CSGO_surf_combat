return function(T, Loader)
	-- Même contexte : InfosRules, HUDRules et le test lisent la même instance de KeyBindings
	local loader = Loader.new()
	local InfosRules = loader:require("src/client/ui/InfosRules")
	local HUDRules = loader:require("src/client/ui/HUDRules")
	local KeyBindings = loader:require("src/shared/KeyBindings")

	-- Cette méthode permet de simuler LocalSettings.keyText lorsqu'un test choisit une disposition : le nom de touche
	-- QWERTY (KeyCode) est converti par `layout`, sinon gardé tel quel (AZERTY : W→Z, A→Q, Q→A).
	local function keyTextFor(layout: { [string]: string }): (string) -> string
		return function(name: string): string
			local digit = ({ One = "1", Two = "2", Three = "3" })[name]
			if digit then
				return digit
			end
			return layout[name] or string.upper(name)
		end
	end

	-- Cette méthode permet de remplir un gabarit français `{nom}` lorsqu'un test lit la légende telle qu'affichée en
	-- français.
	local function fill(text: string, args: { [string]: any }): string
		return (string.gsub(text, "{([%w_]+)}", function(name)
			return tostring(args[name])
		end))
	end

	local AZERTY = { W = "Z", A = "Q", Q = "A", Space = "SPACE" }

	-- Cette méthode permet de composer un contexte de test lorsqu'un cas a besoin de réglages précis.
	local function context(layout: { [string]: string }, fields: { [string]: any }?): any
		local ctx = {
			entries = HUDRules.keyDisplayEntries("full"),
			keyText = keyTextFor(layout),
			menuKey = "P",
			slotKeys = { "One", "Two", "Three" },
			defaultSlotKeys = { "One", "Two", "Three" },
			wheel = "previous",
		}
		for key, value in fields or {} do
			ctx[key] = value
		end
		return ctx
	end

	-- Cette méthode permet de trouver la case d'une action dans la grille de Commandes lorsqu'un test la vérifie ; renvoie
	-- la case et son rang.
	local function cellFor(grid: { [number]: any }, action: string): (any, number?)
		for index = 1, 12 do
			local cell = grid[index]
			if cell and string.find(cell.action, action, 1, true) then
				return cell, index
			end
		end
		return nil, nil
	end

	T.describe("InfosRules.commandGrid", function()
		T.it("range douze cases dans l'ordre de la maquette : deux colonnes de six", function()
			local grid = InfosRules.commandGrid(context(AZERTY, { hudKey = "H", slotCount = 2 }))
			local expected = {
				"Se déplacer",
				"Sauter / bhop",
				"S'accroupir",
				"Marche lente",
				"Tirer",
				"Lunette, ou estoc au couteau",
				"Inspecter l'arme",
				"Changer d'arme",
				"Changer d'arme",
				"Masquer ou afficher le HUD",
				"Classement",
				"Menu en partie",
			}
			T.expectEqual(#InfosRules.GRID_ORDER, 12)
			T.expectEqual(InfosRules.GRID_ROWS * 2, #InfosRules.GRID_ORDER)
			for index, action in expected do
				T.expectEqual(grid[index] and grid[index].action, action, "case " .. index)
			end
			T.expectEqual(grid[8].key, "1 – 2", "touches des armes équipées")
			T.expectEqual(grid[9].key, "Molette")
		end)

		T.it("écrit les touches dans la casse de la maquette", function()
			local grid = InfosRules.commandGrid(context(AZERTY, { hudKey = "H" }))
			T.expectEqual(cellFor(grid, "déplacer").key, "Z Q S D")
			T.expectEqual(cellFor(grid, "Tirer").key, "Clic gauche")
			T.expectEqual(cellFor(grid, "Lunette").key, "Clic droit")
			T.expectEqual(cellFor(grid, "Marche lente").key, "Maj")
			T.expectEqual(cellFor(grid, "accroupir").key, "Ctrl")
			T.expectEqual(cellFor(grid, "Sauter").key, "Espace")
			T.expectEqual(cellFor(grid, "Inspecter").key, "F")
			T.expectEqual(cellFor(grid, "Classement").key, "Tab")
			T.expectEqual(cellFor(grid, "Menu en partie").key, "P")
			T.expectEqual(cellFor(grid, "HUD").key, "H")
		end)

		T.it("liste les directions telles qu'imprimées : Z Q S D en AZERTY, W A S D en QWERTY", function()
			T.expectEqual(cellFor(InfosRules.commandGrid(context(AZERTY)), "déplacer").key, "Z Q S D")
			T.expectEqual(cellFor(InfosRules.commandGrid(context({})), "déplacer").key, "W A S D")
		end)

		T.it("prend la touche de chaque action lettre dans KeyBindings : la case porte l'action attendue", function()
			local grid = InfosRules.commandGrid(context({}))
			T.expectEqual(cellFor(grid, "Inspecter").key, string.upper(KeyBindings.KEYS.inspect[1]))
			T.expectEqual(KeyBindings.keyMap()[KeyBindings.KEYS.inspect[1]], "inspect")
		end)

		T.it("ne s'arrête qu'à la dernière arme équipée, toutes les touches sans ce nombre", function()
			T.expectEqual(InfosRules.commandGrid(context({}, { slotCount = 2 }))[8].key, "1 – 2")
			T.expectEqual(InfosRules.commandGrid(context({}))[8].key, "1 – 3")
		end)

		T.it("garde « ? » plutôt qu'une case vide sans touche d'arme", function()
			T.expectEqual(InfosRules.commandGrid(context({}, { slotKeys = {} }))[8].key, "?")
		end)

		T.it("suit les touches d'armes réglées par le joueur", function()
			T.expectEqual(InfosRules.commandGrid(context({}, { slotKeys = { "Q", "E", "T" } }))[8].key, "Q E T")
			T.expectEqual(InfosRules.commandGrid(context(AZERTY, { slotKeys = { "Q", "E", "T" } }))[8].key, "A E T")
		end)

		T.it("laisse vide la case de la molette coupée ou du HUD sans touche, sans décaler la grille", function()
			local grid = InfosRules.commandGrid(context({}, { wheel = "off" }))
			T.expectEqual(grid[9], nil, "molette coupée")
			T.expectEqual(grid[10], nil, "pas de touche du HUD")
			T.expectEqual(grid[11].action, "Classement", "la suite reste à sa place")
			T.expectEqual(grid[12].action, "Menu en partie")
		end)

		T.it("affiche la touche du HUD réglée, telle qu'imprimée sur le clavier", function()
			T.expectEqual(InfosRules.commandGrid(context(AZERTY, { hudKey = "Q" }))[10].key, "A")
		end)

		T.it("ne met aucune lettre de touche en dur : tout change avec la disposition", function()
			local weird = {}
			for _, name in { "W", "A", "S", "D", "R", "F", "P" } do
				weird[name] = "#" .. name
			end
			local grid = InfosRules.commandGrid(context(weird))
			T.expectEqual(cellFor(grid, "déplacer").key, "#W #A #S #D")
			T.expectEqual(cellFor(grid, "Inspecter").key, "#F")
			T.expectEqual(cellFor(grid, "Menu en partie").key, "#P")
		end)
	end)

	T.describe("InfosRules.demoClips", function()
		T.it("propose la démo bhop et air strafe, une par module de données", function()
			local clips = InfosRules.demoClips(context(AZERTY))
			T.expectEqual(#clips, 1)
			T.expectEqual(clips[1].id, "bhop")
			T.expectEqual(clips[1].title, "BHOP")
		end)

		T.it("cite les touches du clavier du joueur dans la légende", function()
			local clip = InfosRules.demoClips(context(AZERTY))[1]
			local caption = fill(clip.caption, clip.captionArgs)
			T.expect(string.find(caption, "Garde Espace (auto-bhop)", 1, true) ~= nil, "saut tenu")
			T.expect(
				string.find(caption, "Q en tournant la souris à gauche, D à droite", 1, true) ~= nil,
				"air strafe"
			)
			T.expect(string.find(caption, "sans Z", 1, true) ~= nil, "pas d'avant")
		end)

		T.it("suit le réglage auto-bhop : garder le saut, ou l'appuyer à chaque atterrissage", function()
			local onClip = InfosRules.demoClips(context(AZERTY, { autoBhop = true }))[1]
			local offClip = InfosRules.demoClips(context(AZERTY, { autoBhop = false }))[1]
			local on, off = fill(onClip.caption, onClip.captionArgs), fill(offClip.caption, offClip.captionArgs)
			T.expect(string.find(on, "Garde Espace (auto-bhop)", 1, true) ~= nil, on)
			T.expect(
				string.find(off, "Appuie sur Espace à chaque atterrissage (démo en auto-bhop)", 1, true) ~= nil,
				off
			)
			T.expect(string.find(off, "Garde", 1, true) == nil, off)
		end)
	end)
end
