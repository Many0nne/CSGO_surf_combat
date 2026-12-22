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

	-- Cette méthode permet de trouver la ligne d'une action dans les lignes de COMMANDES lorsqu'un test la vérifie.
	local function rowFor(rows: { any }, action: string): any
		for _, row in rows do
			if string.find(row.action, action, 1, true) then
				return row
			end
		end
		return nil
	end

	T.describe("InfosRules.commandRows", function()
		T.it("liste les directions telles qu'imprimées : Z Q S D en AZERTY, W A S D en QWERTY", function()
			T.expectEqual(rowFor(InfosRules.commandRows(context(AZERTY)), "déplacer").key, "Z Q S D")
			T.expectEqual(rowFor(InfosRules.commandRows(context({})), "déplacer").key, "W A S D")
		end)

		T.it("couvre chaque action de l'affichage des touches, clic droit, marche lente et armes compris", function()
			local rows = InfosRules.commandRows(context(AZERTY))
			T.expectEqual(rowFor(rows, "Tirer").key, "CLIC GAUCHE")
			T.expectEqual(rowFor(rows, "lunette").key, "CLIC DROIT")
			T.expectEqual(rowFor(rows, "Marche lente").key, "MAJ")
			T.expectEqual(rowFor(rows, "accroupir").key, "CTRL")
			T.expectEqual(rowFor(rows, "Sauter").key, "ESPACE")
			T.expectEqual(rowFor(rows, "Inspecter").key, "F")
			T.expectEqual(rowFor(rows, "Changer d'arme").key, "1 – 3")
			T.expectEqual(rowFor(rows, "Classement").key, "TAB")
			T.expectEqual(rowFor(rows, "Menu en partie").key, "P")
		end)

		T.it("prend la touche de chaque action lettre dans KeyBindings : la ligne porte l'action attendue", function()
			local rows = InfosRules.commandRows(context({}))
			T.expectEqual(rowFor(rows, "Inspecter").key, string.upper(KeyBindings.KEYS.inspect[1]))
			T.expectEqual(KeyBindings.keyMap()[KeyBindings.KEYS.inspect[1]], "inspect")
		end)

		T.it("donne une ligne à chaque action de l'affichage des touches (pas d'action oubliée)", function()
			local rows = InfosRules.commandRows(context({}))
			T.expectEqual(#rows >= #HUDRules.keyDisplayEntries("full") - 3, true, "directions regroupées en une ligne")
			for _, entry in HUDRules.keyDisplayEntries("full") do
				if not table.find({ "forward", "left", "back", "right" }, entry.id) then
					local wanted = entry.mouse and (entry.mouse == 1 and "CLIC GAUCHE" or "CLIC DROIT")
						or entry.label
						or string.upper(entry.keys[1])
					local found = false
					for _, row in rows do
						found = found or row.key == wanted
					end
					T.expectEqual(found, true, entry.id)
				end
			end
		end)

		T.it("garde « ? » plutôt qu'une case vide sans touche d'arme", function()
			T.expectEqual(rowFor(InfosRules.commandRows(context({}, { slotKeys = {} })), "Changer d'arme").key, "?")
		end)

		T.it("suit les touches d'armes réglées par le joueur", function()
			local custom = context({}, { slotKeys = { "Q", "E", "T" } })
			T.expectEqual(rowFor(InfosRules.commandRows(custom), "Changer d'arme").key, "Q E T")
			local azertyCustom = context(AZERTY, { slotKeys = { "Q", "E", "T" } })
			T.expectEqual(rowFor(InfosRules.commandRows(azertyCustom), "Changer d'arme").key, "A E T")
		end)

		T.it("masque la ligne molette quand elle est coupée", function()
			local on, off = InfosRules.commandRows(context({})), InfosRules.commandRows(context({}, { wheel = "off" }))
			T.expectEqual(#off + 1, #on)
			for _, row in off do
				T.expectEqual(row.key ~= "MOLETTE", true)
			end
		end)

		T.it("affiche la touche du HUD réglée, telle qu'imprimée sur le clavier", function()
			T.expectEqual(rowFor(InfosRules.commandRows(context({}, { hudKey = "H" })), "HUD").key, "H")
			T.expectEqual(rowFor(InfosRules.commandRows(context(AZERTY, { hudKey = "Q" })), "HUD").key, "A")
			T.expectEqual(rowFor(InfosRules.commandRows(context({})), "HUD"), nil, "sans touche du HUD : pas de ligne")
		end)

		T.it("ne met aucune lettre de touche en dur : tout change avec la disposition", function()
			local weird = {}
			for _, name in { "W", "A", "S", "D", "R", "F", "P" } do
				weird[name] = "#" .. name
			end
			local rows = InfosRules.commandRows(context(weird))
			T.expectEqual(rowFor(rows, "déplacer").key, "#W #A #S #D")
			T.expectEqual(rowFor(rows, "Inspecter").key, "#F")
			T.expectEqual(rowFor(rows, "Menu en partie").key, "#P")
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
			T.expect(string.find(caption, "Garde ESPACE (auto-bhop)", 1, true) ~= nil, "saut tenu")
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
			T.expect(string.find(on, "Garde ESPACE (auto-bhop)", 1, true) ~= nil, on)
			T.expect(
				string.find(off, "Appuie sur ESPACE à chaque atterrissage (démo en auto-bhop)", 1, true) ~= nil,
				off
			)
			T.expect(string.find(off, "Garde", 1, true) == nil, off)
		end)
	end)

	T.describe("InfosRules.learnSteps", function()
		T.it("découpe le geste de la démo en trois étapes aux touches du joueur", function()
			local steps = InfosRules.learnSteps(context(AZERTY))
			T.expectEqual(#steps, 3)
			T.expectEqual(fill(steps[1].title, steps[1].args), "GARDE ESPACE")
			T.expectEqual(fill(steps[2].title, steps[2].args), "EN L'AIR, Q + SOURIS À GAUCHE")
			T.expectEqual(fill(steps[3].title, steps[3].args), "PUIS D + SOURIS À DROITE")
			T.expect(string.find(fill(steps[3].text, steps[3].args), "toucher Z", 1, true) ~= nil, "pas d'avant")
		end)

		T.it("suit le clavier QWERTY", function()
			local steps = InfosRules.learnSteps(context({}))
			T.expectEqual(fill(steps[2].title, steps[2].args), "EN L'AIR, A + SOURIS À GAUCHE")
		end)

		T.it("sans auto-bhop, dit d'appuyer à chaque atterrissage", function()
			local step = InfosRules.learnSteps(context(AZERTY, { autoBhop = false }))[1]
			T.expectEqual(fill(step.title, step.args), "APPUIE SUR ESPACE")
		end)
	end)

	T.describe("InfosRules.stepFor", function()
		T.it("allume l'étape du côté tenu, garde la précédente entre deux virages", function()
			T.expectEqual(InfosRules.stepFor(true, false, 1, false), 2)
			T.expectEqual(InfosRules.stepFor(false, true, 2, false), 3)
			T.expectEqual(InfosRules.stepFor(false, false, 3, false), 3)
			T.expectEqual(InfosRules.stepFor(true, true, 2, false), 2)
		end)

		T.it("revient à la première étape quand la boucle repart", function()
			T.expectEqual(InfosRules.stepFor(false, false, 3, true), 1)
			T.expectEqual(InfosRules.stepFor(true, false, 3, true), 2)
		end)
	end)
end
