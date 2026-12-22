-- BountyRules (#825) : mise à prix dès 5 kills sans mourir, un seul marqué (la plus longue série, l'actuel à égalité),
-- série perdue à la mort, textes des annonces en français et en anglais.
return function(T, Loader)
	local loader = Loader.new({})
	local Rules = loader:require("src/shared/BountyRules")
	local Locale = loader:require("src/shared/Locale")

	-- Cette méthode permet de compter `count` kills à un participant lorsqu'un test monte une série.
	local function kills(state, id: number, count: number)
		for _ = 1, count do
			Rules.onKill(state, id)
		end
	end

	-- Cette méthode permet d'écrire une annonce dans une langue lorsqu'un test vérifie son texte.
	local function text(language: string, message: any, localUserId: number): string?
		local template, params = Rules.describe(message, localUserId)
		return if template then Locale.translate(language, template, params) else nil
	end

	T.describe("BountyRules : marqué", function()
		T.it("personne sous 5 kills, marqué au 5e", function()
			local state = Rules.new()
			kills(state, 1, 4)
			T.expectEqual(state.marked, nil)
			kills(state, 1, 1)
			T.expectEqual(state.marked, 1)
			T.expectEqual(Rules.streakOf(state, 1), 5)
		end)

		T.it("égalité : le marqué actuel le reste ; une série plus longue le remplace", function()
			local state = Rules.new()
			kills(state, 1, 5)
			kills(state, -1, 5)
			T.expectEqual(state.marked, 1)
			kills(state, -1, 1)
			T.expectEqual(state.marked, -1)
		end)

		T.it("série finie : longueur rendue pour le marqué seulement, la suivante prend la marque", function()
			local state = Rules.new()
			kills(state, 1, 8)
			kills(state, 2, 5)
			kills(state, 3, 6)
			T.expectEqual(Rules.endStreak(state, 2), nil, "pas marqué : rien à annoncer")
			T.expectEqual(Rules.endStreak(state, 1), 8)
			T.expectEqual(state.marked, 3)
			T.expectEqual(Rules.endStreak(state, 3), 6)
			T.expectEqual(state.marked, nil)
			T.expectEqual(Rules.endStreak(state, 3), nil, "déjà finie")
		end)

		T.it("marque libérée avec deux séries égales : la première arrivée à cette longueur", function()
			for _, order in { { 2, 3 }, { 3, 2 } } do
				local state = Rules.new()
				kills(state, 1, 9)
				kills(state, order[1], 6)
				kills(state, order[2], 6)
				Rules.endStreak(state, 1)
				T.expectEqual(state.marked, order[1])
			end
		end)
	end)

	T.describe("BountyRules : annonces", function()
		local alice = { id = 1, name = "Alice", isBot = false }
		local marcel = { id = -1, name = "Marcel", isBot = true }

		T.it("marquage : nom pour les autres, 2e personne pour le marqué, préfixe pour un bot", function()
			local message = Rules.markedMessage(alice, 5)
			T.expectEqual(text("fr", message, 2), "Alice EST MIS À PRIX")
			T.expectEqual(text("en", message, 2), "Alice HAS A BOUNTY")
			T.expectEqual(text("fr", message, 1), "TU ES MIS À PRIX")
			T.expectEqual(text("en", message, 1), "YOU HAVE A BOUNTY")
			T.expectEqual(text("fr", Rules.markedMessage(marcel, 5), 1), "BOT Marcel EST MIS À PRIX")
		end)

		T.it("chute : série et nom du tueur ; sans tueur, la série seule", function()
			local message = Rules.brokenMessage(alice, 7, marcel)
			T.expectEqual(text("fr", message, 1), "SÉRIE DE 7 BRISÉE PAR BOT Marcel")
			T.expectEqual(text("en", message, 2), "STREAK OF 7 BROKEN BY BOT Marcel")
			T.expectEqual(text("fr", Rules.brokenMessage(alice, 7, nil), 2), "SÉRIE DE 7 BRISÉE")
		end)

		T.it("annonce mal formée : aucun texte", function()
			for _, bad in { 5, {}, { kind = "marked" }, { kind = "autre", id = 1, name = "A" } } :: { any } do
				T.expectEqual((Rules.describe(bad, 1)), nil)
			end
			T.expectEqual((Rules.describe(nil, 1)), nil)
		end)
	end)
end
