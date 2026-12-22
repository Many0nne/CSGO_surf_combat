-- MissionPanelRules (#731) : hauteur des tuiles du lobby selon l'échelle, agrandissement du panneau de Tab sur un
-- téléphone, missions montrées à la fin du round, textes d'avancée.
return function(T, Loader)
	local loader = Loader.new({})
	local Rules = loader:require("src/client/ui/MissionPanelRules")
	local Missions = loader:require("src/shared/MissionRules")

	-- Cette méthode permet de construire les missions affichées d'un jour, toutes en cours, lorsqu'un test part de là.
	local function entries()
		return Missions.view(Missions.encode(Missions.empty(), 0), 20809 * 86400 + 60).entries
	end

	T.describe("MissionPanelRules", function()
		T.it("tuiles : 69 px sur ordinateur, assez hautes pour le doigt sur téléphone, bornées", function()
			T.expectEqual(Rules.tileHeight(1), 69)
			T.expectEqual(Rules.tileHeight(0.7), 69)
			local phone = Rules.tileHeight(390 / 1080)
			T.expect(phone * 390 / 1080 >= 40, "40 px réels sur iPhone 13")
			T.expectEqual(Rules.tileHeight(0.2), Rules.TILE_MAX)
			T.expectEqual(Rules.tileHeight(0), 69, "échelle pas encore connue")
		end)

		T.it("tuile à récupérer : trois lignes sur téléphone, deux ailleurs", function()
			T.expect(Rules.stacksClaim(375 / 1080), "iPhone 7")
			T.expect(Rules.stacksClaim(390 / 1080), "iPhone 13")
			T.expect(not Rules.stacksClaim(1024 / 1920), "iPad")
			T.expect(not Rules.stacksClaim(1))
			T.expect(not Rules.stacksClaim(0), "échelle pas encore connue")
		end)

		T.it("hauteur totale : deux tuiles par rangée", function()
			T.expectEqual(Rules.tilesHeight(4, 69), 144)
			T.expectEqual(Rules.tilesHeight(3, 69), 144, "shop coupé : trois tuiles")
			T.expectEqual(Rules.tilesHeight(0, 69), 0)
		end)

		T.it("Tab : agrandi seulement sur un téléphone, dans la place libre", function()
			T.expectEqual(Rules.boardGrow(1, 1000), 1)
			T.expectEqual(Rules.boardGrow(0.36, 339), 1)
			T.expectEqual(Rules.boardGrow(0.36, 100), 1, "jamais rétréci")
			T.expectEqual(Rules.boardGrow(0.36, 339 * 1.2), 1.2)
			T.expectEqual(Rules.boardGrow(0.36, 5000), Rules.BOARD_GROW)
		end)

		T.it("fin de round : trois missions, les deux qui se jouent sur téléphone", function()
			T.expectEqual(#Rules.resultEntries(entries(), 1), 3)
			local small = Rules.resultEntries(entries(), 0.36)
			T.expectEqual(#small, 2)
			T.expect(small[1].mission.kind ~= "login" and small[2].mission.kind ~= "login")
		end)

		T.it("réponse à RÉCUPÉRER : refusée mais payée (minuit passé), pas un échec", function()
			T.expect(Rules.gavePayout({ ok = false, reason = "unknown", dollars = 5000, xp = 100, crates = 0 }))
			T.expect(Rules.gavePayout({ ok = false, dollars = 0, xp = 0, crates = 1 }))
			T.expect(not Rules.gavePayout({ ok = false, reason = "claimed" }))
			T.expect(not Rules.gavePayout({}))
		end)

		T.it("avancée écrite, coche une fois finie, rappel si une récompense attend", function()
			local list = entries()
			T.expectEqual(list[1].state, "ready", "se connecter")
			T.expectEqual(Rules.countText(list[1]), "✓")
			T.expectEqual(Rules.countText(list[2]), "0 / " .. list[2].mission.target)
			T.expect(Rules.anyReady(list))
			T.expect(not Rules.anyReady({ list[2], list[3] }))
		end)
	end)
end
