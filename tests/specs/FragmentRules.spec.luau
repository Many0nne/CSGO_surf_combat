-- FragmentRules (#729) : fragments par place parmi les vrais joueurs (aucun seul contre des bots, ni en AFK), part minimale
-- sans kill, plafond par jour UTC et changement de jour, conversion de 10 fragments en caisse, format enregistré.
return function(T, Loader)
	local loaded = Loader.new({})
	local Rules = loaded:require("src/shared/FragmentRules")
	local Economy = loaded:require("src/shared/EconomyRules")
	local DAY = 20809

	-- Cette méthode permet de fabriquer un bilan de manche jouée lorsqu'un test calcule des fragments.
	local function summary(place: number?, players: number?, kills: number?)
		return { played = true, playerKills = kills or 1, botKills = 0, place = place, players = players }
	end

	T.describe("FragmentRules : fragments d'une manche", function()
		T.it("dégressif selon la place, tout le monde gagne", function()
			local previous = math.huge
			for place = 1, 8 do
				local gain = Rules.roundGain(summary(place, 8))
				T.expect(gain >= 1, "place " .. place)
				T.expect(gain <= previous, "jamais plus que la place d'avant")
				previous = gain
			end
			T.expectEqual(Rules.roundGain(summary(1, 8)), Rules.BY_PLACE[1])
			T.expectEqual(Rules.roundGain(summary(8, 8)), Rules.OTHERS)
		end)

		T.it("sous le minimum de vrais joueurs (seul contre des bots) : rien, même premier avec 30 kills", function()
			local alone = { played = true, playerKills = 0, botKills = 30, place = 1, players = 1 }
			T.expectEqual(Rules.roundGain(alone), 0)
			T.expectEqual(Rules.roundGain(summary(1, Rules.MIN_PLAYERS - 1)), 0)
			T.expect(Rules.roundGain(summary(1, Rules.MIN_PLAYERS)) > 0)
			T.expectEqual(Rules.roundGain(summary(1, nil)), 0, "nombre inconnu")
		end)

		T.it("AFK (manche non jouée) ou sans score : rien", function()
			local afk = summary(1, 8)
			afk.played = false
			T.expectEqual(Rules.roundGain(afk), 0)
			T.expectEqual(Rules.roundGain(summary(nil, 8)), 0)
		end)

		T.it("sans kill : part des dernières places, même premier à égalité", function()
			T.expectEqual(Rules.roundGain(summary(1, 2, 0)), Rules.OTHERS)
		end)

		T.it("shop coupé : rien (pas de caisse à ouvrir)", function()
			Economy.SHOP_ENABLED = false
			local gain = Rules.roundGain(summary(1, 8))
			Economy.SHOP_ENABLED = true
			T.expectEqual(gain, 0)
		end)
	end)

	T.describe("FragmentRules : plafond du jour et conversion", function()
		T.it("10 fragments donnent une caisse, le reste est gardé", function()
			local f, applied = Rules.add({ count = 8, day = DAY, today = 0 }, { amount = 4, day = DAY }, 999)
			T.expectEqual(applied.gained, 4)
			T.expectEqual(applied.crates, 1)
			T.expectEqual(f.count, 2)
			T.expectEqual(f.today, 4)
		end)

		T.it("plafond du jour : gain écrêté, puis plus rien le même jour", function()
			local near = { count = 0, day = DAY, today = Rules.DAILY_CAP - 1 }
			local f, applied = Rules.add(near, { amount = 4, day = DAY }, 999)
			T.expectEqual(applied.gained, 1)
			T.expectEqual(f.today, Rules.DAILY_CAP)
			local after, none = Rules.add(f, { amount = 4, day = DAY }, 999)
			T.expectEqual(none.gained, 0)
			T.expectEqual(after.count, f.count)
		end)

		T.it("jour suivant : plafond remis à zéro, fragments gardés", function()
			local full = { count = 7, day = DAY, today = Rules.DAILY_CAP }
			local f, applied = Rules.add(full, { amount = 2, day = DAY + 1 }, 999)
			T.expectEqual(applied.gained, 2)
			T.expectEqual(f.count, 9)
			T.expectEqual(f.day, DAY + 1)
			T.expectEqual(f.today, 2)
			T.expectEqual(full.today, Rules.DAILY_CAP, "pure : copie")
		end)

		T.it("serveur en retard d'un jour : compté sur le jour stocké, plafond pas rouvert", function()
			local full = { count = 0, day = DAY, today = Rules.DAILY_CAP }
			local f, applied = Rules.add(full, { amount = 4, day = DAY - 1 }, 999)
			T.expectEqual(applied.gained, 0)
			T.expectEqual(f.day, DAY)
		end)

		T.it("caisses en attente au maximum : fragments gardés, convertis plus tard", function()
			local f, applied = Rules.add({ count = 9, day = DAY, today = 0 }, { amount = 4, day = DAY }, 0)
			T.expectEqual(applied.crates, 0)
			T.expectEqual(f.count, 13)
			local _, later = Rules.add(f, { amount = 1, day = DAY }, 1)
			T.expectEqual(later.crates, 1)
		end)
	end)

	T.describe("FragmentRules : barème validé et bilan publié", function()
		T.it("barème de l'utilisateur (22/12/2026) : 4 / 3 / 2 / 1, 2 joueurs, 40 par jour, 10 par caisse", function()
			T.expectEqual(table.concat(Rules.BY_PLACE, ","), "4,3,2")
			T.expectEqual(Rules.OTHERS, 1)
			T.expectEqual(Rules.MIN_PLAYERS, 2)
			T.expectEqual(Rules.DAILY_CAP, 40)
			T.expectEqual(Rules.PER_CRATE, 10)
		end)

		T.it("raison : pas assez de vrais joueurs ; rien à dire en AFK ou avec un gain", function()
			T.expectEqual(Rules.refusal(summary(1, 1)), "players")
			T.expectEqual(Rules.refusal(summary(1, 2)), nil)
			local afk = summary(1, 1)
			afk.played = false
			T.expectEqual(Rules.refusal(afk), nil)
		end)

		T.it("attribut : gain, caisse, plafond et raison relus tels quels, illisible ignoré", function()
			local round = Rules.decodeRound(Rules.encodeRound({ gained = 4, crates = 1 }))
			assert(round)
			T.expectEqual(round.gained, 4)
			T.expectEqual(round.crates, 1)
			T.expectEqual(round.reason, nil)
			T.expectEqual(Rules.decodeRound(Rules.encodeRound({ gained = 0, crates = 0 })).reason, "cap")
			T.expectEqual(Rules.decodeRound(Rules.encodeRound(nil, "players")).reason, "players")
			T.expectEqual(Rules.encodeRound(nil), nil)
			T.expectEqual(Rules.decodeRound("x"), nil)
			T.expectEqual(Rules.decodeRound(nil), nil)
		end)
	end)

	T.describe("FragmentRules : format enregistré", function()
		T.it("absents : aucun fragment, réécrivable", function()
			T.expect(Rules.isWritable(nil))
			T.expectEqual(Rules.read(nil).count, 0)
		end)

		T.it("mal formés : non réécrivables", function()
			for _, bad in
				{ "texte", {}, { count = -1, day = 0, today = 0 }, { count = 1.5, day = 0, today = 0 } } :: { any }
			do
				T.expect(not Rules.isWritable(bad))
			end
			T.expect(Rules.isWritable({ count = 3, day = DAY, today = 3 }))
		end)
	end)
end
