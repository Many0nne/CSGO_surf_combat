return function(T, Loader)
	local Rules = Loader.new({}):require("src/shared/MapVoteRules")
	local MapSelection = Loader.new({ ReplicatedStorage = {} }):require("src/shared/MapSelection")

	local MAPS = { "Dizzy", "Radoub", "Ski2" }

	-- Cette méthode permet de fabriquer un tirage au sort déterministe lorsqu'un test d'égalité le demande : renvoie
	-- toujours `pick`, et retient les bornes demandées.
	local function fixedRandom(pick: number)
		local calls = {}
		return function(low: number, high: number): number
			table.insert(calls, { low, high })
			return pick
		end,
			calls
	end

	T.describe("MapVoteRules.shouldOpen", function()
		T.it("s'ouvre avec au moins deux maps et un joueur, sans map forcée", function()
			T.expect(Rules.shouldOpen(3, 1, nil))
			T.expect(not Rules.shouldOpen(1, 4, nil), "une seule map : rien à choisir")
			T.expect(not Rules.shouldOpen(3, 0, nil), "aucun joueur humain en jeu : personne ne regarde le bandeau")
			T.expect(not Rules.shouldOpen(3, 2, "Radoub"), "DebugMap prime sur le vote")
		end)
	end)

	T.describe("MapVoteRules.cardSize (#772 étape 6)", function()
		T.it("trois maps : cartes de 296 x 184 de la maquette", function()
			local width, height = Rules.cardSize(3)
			T.expectEqual(width, 296)
			T.expectEqual(height, 184)
		end)

		T.it("plus de trois : une rangée de 912 px partagée, 12 px d'écart, même rapport", function()
			local width, height = Rules.cardSize(4)
			T.expectEqual(width, 219)
			T.expect(math.abs(height - 219 * 184 / 296) < 1e-9, "même rapport")
			T.expectEqual(4 * width + 3 * 12, 912)
		end)

		T.it("moins de trois : cartes de 296 x 184 au plus, l'écran ne déborde pas", function()
			local width, height = Rules.cardSize(2)
			T.expectEqual(width, 296)
			T.expectEqual(height, 184)
		end)
	end)

	T.describe("MapVoteRules : dépouillement", function()
		T.it("retient la map la plus votée", function()
			local vote = Rules.new(MAPS, { 1, 2, 3 }, "Radoub")
			Rules.cast(vote, 1, "Ski2")
			Rules.cast(vote, 2, "Ski2")
			Rules.cast(vote, 3, "Dizzy")
			T.expectEqual(Rules.close(vote), "Ski2")
		end)

		T.it("sans aucun vote, retient la map de la rotation", function()
			local vote = Rules.new(MAPS, { 1, 2 }, "Radoub")
			T.expectEqual(Rules.close(vote), "Radoub")
		end)

		T.it("sans vote et sans map de rotation proposée, retient la première option", function()
			T.expectEqual(Rules.close(Rules.new(MAPS, { 1 }, nil)), "Dizzy")
			T.expectEqual(Rules.close(Rules.new(MAPS, { 1 }, "Absente")), "Dizzy")
		end)

		T.it("égalité : tirage au sort parmi les seules maps à égalité, dans l'ordre des options", function()
			local vote = Rules.new(MAPS, { 1, 2 }, "Dizzy")
			Rules.cast(vote, 1, "Ski2")
			Rules.cast(vote, 2, "Radoub")
			local random, calls = fixedRandom(2)
			T.expectEqual(Rules.close(vote, random), "Ski2")
			T.expectEqual(#calls, 1)
			T.expectEqual(calls[1][1], 1)
			T.expectEqual(calls[1][2], 2, "deux maps à égalité, pas trois")
			local again = Rules.new(MAPS, { 1, 2 }, "Dizzy")
			Rules.cast(again, 1, "Ski2")
			Rules.cast(again, 2, "Radoub")
			T.expectEqual(Rules.close(again, (fixedRandom(1))), "Radoub")
		end)

		T.it("égalité : chaque map à égalité peut sortir avec le vrai tirage", function()
			local seen = {}
			for _ = 1, 200 do
				local vote = Rules.new(MAPS, { 1, 2, 3 }, "Dizzy")
				Rules.cast(vote, 1, "Dizzy")
				Rules.cast(vote, 2, "Radoub")
				Rules.cast(vote, 3, "Ski2")
				seen[Rules.close(vote) :: string] = true
			end
			T.expect(seen.Dizzy and seen.Radoub and seen.Ski2, "les trois maps doivent sortir en 200 tirages")
		end)

		T.it("pas de tirage sans égalité", function()
			local vote = Rules.new(MAPS, { 1, 2, 3 }, "Dizzy")
			Rules.cast(vote, 1, "Ski2")
			Rules.cast(vote, 2, "Ski2")
			Rules.cast(vote, 3, "Radoub")
			local random, calls = fixedRandom(1)
			T.expectEqual(Rules.close(vote, random), "Ski2")
			T.expectEqual(#calls, 0)
		end)
	end)

	T.describe("MapVoteRules.cast", function()
		T.it("un vote changé remplace le précédent", function()
			local vote = Rules.new(MAPS, { 1 }, "Dizzy")
			T.expect(Rules.cast(vote, 1, "Radoub"))
			T.expect(Rules.cast(vote, 1, "Ski2"))
			local counts = Rules.counts(vote)
			T.expectEqual(counts.Radoub, 0)
			T.expectEqual(counts.Ski2, 1)
			T.expectEqual(Rules.close(vote), "Ski2")
		end)

		T.it("refuse un vote après la fermeture, sans changer le résultat", function()
			local vote = Rules.new(MAPS, { 1, 2 }, "Dizzy")
			Rules.cast(vote, 1, "Radoub")
			T.expectEqual(Rules.close(vote), "Radoub")
			local ok, reason = Rules.cast(vote, 2, "Ski2")
			T.expect(not ok)
			T.expectEqual(reason, "closed")
			T.expectEqual(Rules.counts(vote).Ski2, 0)
		end)

		T.it("refuse un bot ou un joueur absent du bandeau", function()
			local vote = Rules.new(MAPS, { 1 }, "Dizzy")
			local ok, reason = Rules.cast(vote, -5, "Radoub")
			T.expect(not ok)
			T.expectEqual(reason, "voter")
		end)

		T.it("refuse une map absente ou un nom illisible", function()
			local vote = Rules.new({ "Dizzy", "Ski2" }, { 1 }, "Dizzy")
			for _, name in { "Radoub", "", 42, nil, {} } :: { any } do
				local ok, reason = Rules.cast(vote, 1, name)
				T.expect(not ok)
				T.expectEqual(reason, "map")
			end
			T.expectEqual(Rules.counts(vote).Radoub, nil, "map absente : pas de compteur")
		end)
	end)

	T.describe("MapVoteRules : fermeture anticipée", function()
		T.it("se ferme plus tôt seulement quand chaque joueur a voté", function()
			local vote = Rules.new(MAPS, { 1, 2 }, "Dizzy")
			T.expect(not Rules.allVoted(vote))
			Rules.cast(vote, 1, "Ski2")
			T.expect(not Rules.allVoted(vote))
			Rules.cast(vote, 2, "Ski2")
			T.expect(Rules.allVoted(vote))
		end)

		T.it("un vote refusé ne compte pas pour la fermeture", function()
			local vote = Rules.new(MAPS, { 1 }, "Dizzy")
			Rules.cast(vote, 1, "Absente")
			T.expect(not Rules.allVoted(vote))
		end)

		T.it("joueur parti pendant le vote : son vote est retiré et il n'est plus attendu", function()
			local vote = Rules.new(MAPS, { 1, 2 }, "Dizzy")
			Rules.cast(vote, 1, "Ski2")
			Rules.cast(vote, 2, "Radoub")
			Rules.removeVoter(vote, 1)
			T.expectEqual(Rules.counts(vote).Ski2, 0)
			T.expectEqual(Rules.close(vote), "Radoub")
			local waiting = Rules.new(MAPS, { 1, 2 }, "Dizzy")
			Rules.cast(waiting, 2, "Radoub")
			T.expect(not Rules.allVoted(waiting))
			Rules.removeVoter(waiting, 1)
			T.expect(Rules.allVoted(waiting), "le seul joueur qui n'avait pas voté est parti")
		end)

		T.it("plus aucun joueur : le vote peut se fermer", function()
			local vote = Rules.new(MAPS, { 1 }, "Dizzy")
			Rules.removeVoter(vote, 1)
			T.expect(Rules.allVoted(vote))
			T.expectEqual(Rules.close(vote), "Dizzy")
		end)
	end)

	T.describe("MapVoteRules : messages lus par le client", function()
		T.it("lit l'ouverture, sans doublon ni compteur d'une map non proposée", function()
			local opening = Rules.readOpening({
				options = { "Dizzy", "Radoub", "Dizzy", 3 },
				counts = { Dizzy = 0, Radoub = 0, Autre = 4 },
				duration = 10,
			})
			T.expect(opening ~= nil)
			local o = opening :: Rules.Opening
			T.expectEqual(#o.options, 2)
			T.expectEqual(o.counts.Autre, nil)
			T.expectEqual(o.duration, 10)
		end)

		T.it("pas d'ouverture sans vote ou illisible", function()
			T.expectEqual(Rules.readOpening(nil), nil)
			T.expectEqual(Rules.readOpening({ options = { "Dizzy" }, duration = 10 }), nil)
			T.expectEqual(Rules.readOpening({ options = { "Dizzy", "Ski2" } }), nil)
			T.expectEqual(Rules.readOpening({ options = { "Dizzy", "Ski2" }, duration = 0 }), nil)
		end)

		T.it("lit les compteurs et la map gagnante, refuse le reste", function()
			local update =
				Rules.readMessage({ phase = Rules.UPDATE, counts = { Ski2 = 2, Dizzy = -1 } }) :: Rules.Message
			T.expectEqual(update.counts.Ski2, 2)
			T.expectEqual(update.counts.Dizzy, nil)
			T.expectEqual(update.winner, nil)
			local closed = Rules.readMessage({ phase = Rules.CLOSED, counts = {}, winner = "Ski2" }) :: Rules.Message
			T.expectEqual(closed.winner, "Ski2")
			T.expectEqual(Rules.readMessage({ phase = Rules.CLOSED, counts = {} }), nil)
			T.expectEqual(Rules.readMessage("x"), nil)
		end)

		T.it("décompte en secondes entières, jamais négatif", function()
			T.expectEqual(Rules.secondsLeft(10, 0), 10)
			T.expectEqual(Rules.secondsLeft(10, 0.2), 10)
			T.expectEqual(Rules.secondsLeft(10, 9.5), 1)
			T.expectEqual(Rules.secondsLeft(10, 12), 0)
		end)
	end)

	T.describe("MapSelection.order (maps proposées au vote)", function()
		T.it("les maps de la rotation dans l'ordre, map absente sautée, map hors rotation à la fin", function()
			local order = MapSelection.order(MAPS, { "Ski2", "Zeta", "Dizzy", "Alpha" })
			T.expectEqual(table.concat(order, ","), "Dizzy,Ski2,Alpha,Zeta")
		end)
	end)
end
