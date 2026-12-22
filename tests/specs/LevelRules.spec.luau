-- LevelRules (#728) : XP d'une manche (AFK, kills de bots à moitié, place sans autre vrai joueur, sans plafond même
-- quand les dollars de la manche sont plafonnés), courbe linéaire 400 + 40 XP par niveau, paliers (basique tous les
-- 5 niveaux, premium aux multiples de 25), titres, format enregistré, crédit idempotent d'une manche, caisse retirée.
return function(T, Loader)
	local loaded = Loader.new({})
	local Rules = loaded:require("src/shared/LevelRules")
	local Economy = loaded:require("src/shared/EconomyRules")

	-- Cette méthode permet de fabriquer un bilan de manche lorsqu'un test calcule une XP.
	local function summary(played: boolean, playerKills: number?, botKills: number?, beaten: number?)
		return { played = played, playerKills = playerKills or 0, botKills = botKills or 0, beaten = beaten or 0 }
	end

	T.describe("LevelRules : XP d'une manche", function()
		T.it("AFK (manche non jouée) : 0 XP, même avec des kills ou une place comptés par erreur", function()
			T.expectEqual(Rules.roundXp(summary(false)), 0)
			T.expectEqual(Rules.roundXp(summary(false, 3, 5, 2)), 0)
		end)

		T.it("manche jouée sans rien d'autre : 100 XP", function()
			T.expectEqual(Rules.roundXp(summary(true)), 100)
		end)

		T.it("kills de joueurs décroissants : 20, 18, 16…", function()
			T.expectEqual(Rules.roundXp(summary(true, 1)), 120)
			T.expectEqual(Rules.roundXp(summary(true, 2)), 138)
			T.expectEqual(Rules.roundXp(summary(true, 3)), 154) -- 20 + 18 + 16,2 → 16
		end)

		T.it("un kill de bot vaut la moitié d'un kill de joueur, et le farm des bots plafonne vite", function()
			T.expectEqual(Rules.roundXp(summary(true, 0, 1)), 110)
			T.expectEqual(Rules.roundXp(summary(true, 0, 1)) - 100, (Rules.roundXp(summary(true, 1)) - 100) / 2)
			local thirty = Rules.roundXp(summary(true, 0, 30)) - 100
			local hundred = Rules.roundXp(summary(true, 0, 100)) - 100
			T.expect(thirty <= 70, "30 kills de bots : ~67 XP au plus, obtenu " .. thirty)
			T.expectEqual(hundred, thirty, "au-delà, un kill de bot arrondi à 0 ne rapporte plus rien")
		end)

		T.it("place : 25 XP par humain battu, 7 au plus ; 0 sans autre vrai joueur (beaten = 0)", function()
			T.expectEqual(Rules.roundXp(summary(true, 0, 0, 1)), 125)
			T.expectEqual(Rules.roundXp(summary(true, 0, 0, 7)), 275)
			T.expectEqual(Rules.roundXp(summary(true, 0, 0, 12)), 275)
			-- Seul avec des bots : DollarGains ne compte aucun humain battu, la place ne rapporte rien
			T.expectEqual(Rules.roundXp(summary(true, 0, 20, 0)), Rules.roundXp(summary(true, 0, 20)))
		end)

		T.it("prime de mise à prix (#825) : moitié moins à chaque rang, bot à moitié d'un joueur", function()
			for rank, expected in { 100, 50, 25, 13 } do
				T.expectEqual(Rules.bountyXp(rank, false), expected)
			end
			for rank, expected in { 50, 25, 13 } do
				T.expectEqual(Rules.bountyXp(rank, true), expected)
			end
			T.expectEqual(Rules.bountyXp(20, false), 0, "finit à zéro")
		end)

		T.it("prime de mise à prix (#825) : en plus du reste de la manche ; rien en AFK", function()
			local base = Rules.roundXp(summary(true, 1, 1))
			local one = summary(true, 1, 1)
			one.bountyXp = 150
			T.expectEqual(Rules.roundXp(one) - base, 150)
			one.played = false
			T.expectEqual(Rules.roundXp(one), 0)
		end)

		T.it("XP sans plafond quand les dollars de la manche sont plafonnés (très grosse manche)", function()
			-- 40 kills de joueurs : les dollars atteignent ROUND_CAP, l'XP continue de monter avec chaque kill
			local dollars = 0
			for rank = 1, 40 do
				dollars += Economy.capRound(Economy.killGain(false, rank), dollars)
			end
			dollars += Economy.capRound(Economy.ROUND_PLAYED + Economy.winGain(3) + Economy.placeGain(3), dollars)
			T.expectEqual(dollars, Economy.ROUND_CAP, "dollars de la manche au plafond")
			local atCap = Rules.roundXp(summary(true, 40, 0, 7))
			T.expect(atCap > Rules.roundXp(summary(true, 20, 0, 7)), "l'XP passe le plafond des dollars")
			T.expect(atCap > 300, "obtenu " .. atCap)
		end)
	end)

	T.describe("LevelRules : courbe", function()
		T.it("niveau n → n + 1 coûte 400 + 40 (n − 1)", function()
			T.expectEqual(Rules.levelCost(1), 400)
			T.expectEqual(Rules.levelCost(2), 440)
			T.expectEqual(Rules.levelCost(100), 4360)
		end)

		T.it(
			"XP cumulée des niveaux de la simulation : 5 → 1 840, 10 → 5 040, 20 → 14 440, 50 → 66 640, 100 → 233 640",
			function()
				T.expectEqual(Rules.totalFor(1), 0)
				T.expectEqual(Rules.totalFor(2), 400)
				T.expectEqual(Rules.totalFor(5), 1840)
				T.expectEqual(Rules.totalFor(10), 5040)
				T.expectEqual(Rules.totalFor(20), 14440)
				T.expectEqual(Rules.totalFor(50), 66640)
				T.expectEqual(Rules.totalFor(100), 233640)
			end
		)

		T.it("levelOf : niveau, XP dans le niveau et coût, juste avant et juste au passage", function()
			local level, into, cost = Rules.levelOf(0)
			T.expectEqual(level, 1)
			T.expectEqual(into, 0)
			T.expectEqual(cost, 400)
			level, into = Rules.levelOf(399)
			T.expectEqual(level, 1)
			T.expectEqual(into, 399)
			level, into, cost = Rules.levelOf(400)
			T.expectEqual(level, 2)
			T.expectEqual(into, 0)
			T.expectEqual(cost, 440)
			T.expectEqual((Rules.levelOf(1839)), 4)
			T.expectEqual((Rules.levelOf(1840)), 5)
			T.expectEqual((Rules.levelOf(233640)), 100)
			T.expectEqual((Rules.levelOf(233639)), 99)
		end)

		T.it("levelOf juste sur chaque palier jusqu'au niveau 3 000 (pas d'erreur d'arrondi)", function()
			for level = 1, 3000 do
				local total = Rules.totalFor(level)
				T.expectEqual((Rules.levelOf(total)), level)
				if level > 1 then
					T.expectEqual((Rules.levelOf(total - 1)), level - 1)
				end
			end
		end)

		T.it("XP invalide (négative, fractionnaire, texte) : niveau 1 vide", function()
			for _, bad in { -5, 12.5, "400", math.huge } do
				local level, into = Rules.levelOf(bad)
				T.expectEqual(level, 1)
				T.expectEqual(into, 0)
			end
		end)
	end)

	T.describe("LevelRules : paliers et titres", function()
		T.it("caisse basique tous les 5 niveaux, premium à la place aux multiples de 25", function()
			T.expectEqual(Rules.crateAt(4), nil)
			T.expectEqual(Rules.crateAt(5), "basic")
			T.expectEqual(Rules.crateAt(10), "basic")
			T.expectEqual(Rules.crateAt(20), "basic")
			T.expectEqual(Rules.crateAt(25), "premium")
			T.expectEqual(Rules.crateAt(50), "premium")
			T.expectEqual(Rules.crateAt(51), nil)
		end)

		T.it("titres choisis : RECRUE, SURFEUR (10), TIREUR (20) … LÉGENDE (100)", function()
			T.expectEqual(Rules.titleOf(1), "RECRUE")
			T.expectEqual(Rules.titleOf(9), "RECRUE")
			T.expectEqual(Rules.titleOf(10), "SURFEUR")
			T.expectEqual(Rules.titleOf(29), "TIREUR")
			T.expectEqual(Rules.titleOf(30), "VÉTÉRAN")
			T.expectEqual(Rules.titleOf(40), "ÉLITE")
			T.expectEqual(Rules.titleOf(74), "AS")
			T.expectEqual(Rules.titleOf(75), "MAÎTRE")
			T.expectEqual(Rules.titleOf(250), "LÉGENDE")
		end)
	end)

	T.describe("LevelRules : progression enregistrée", function()
		T.it("absente (schéma 4) : progression de départ, réécrivable", function()
			T.expect(Rules.isWritable(nil))
			local p = Rules.read(nil)
			T.expectEqual(p.xp, 0)
			T.expectEqual(p.rewarded, 1)
			T.expectEqual(p.crates.basic, 0)
			T.expectEqual(p.crates.premium, 0)
			T.expectEqual(#p.rounds, 0)
		end)

		T.it("mal formée : non réécrivable (sauvegarde coupée plutôt qu'écrasée)", function()
			T.expect(not Rules.isWritable("texte"))
			T.expect(not Rules.isWritable({}))
			T.expect(not Rules.isWritable({ xp = -1 }))
			T.expect(not Rules.isWritable({ xp = 1.5 }))
			T.expect(not Rules.isWritable({ xp = 10, crates = { basic = -1 } }))
			T.expect(not Rules.isWritable({ xp = 10, crates = "x" }))
			T.expect(not Rules.isWritable({ xp = 10, rounds = 3 }))
			T.expect(Rules.isWritable({ xp = 10 }))
		end)

		T.it("relecture : clés de manche invalides retirées, les 20 plus récentes gardées", function()
			local rounds = { 5, "", string.rep("x", 65) }
			for i = 1, 25 do
				table.insert(rounds, "k" .. i)
			end
			local p = Rules.read({ xp = 3, rounds = rounds })
			T.expectEqual(#p.rounds, Rules.MAX_ROUND_KEYS)
			T.expectEqual(p.rounds[1], "k6")
			T.expectEqual(p.rounds[#p.rounds], "k25")
		end)
	end)

	T.describe("LevelRules : crédit d'une manche", function()
		T.it("ajoute l'XP et rend le passage de niveau", function()
			local p, applied = Rules.applyRound(nil, "srv:1", 450)
			assert(p)
			T.expectEqual(p.xp, 450)
			T.expectEqual(applied.gained, 450)
			T.expectEqual(applied.levelBefore, 1)
			T.expectEqual(applied.levelAfter, 2)
			T.expectEqual(#applied.crates, 0)
		end)

		T.it("même manche rejouée : refusée `duplicate`, rien n'est recrédité", function()
			local p = Rules.applyRound(nil, "srv:1", 450)
			local again, why = Rules.applyRound(p, "srv:1", 450)
			T.expectEqual(again, nil)
			T.expectEqual(why, "duplicate")
			local other = Rules.applyRound(p, "srv:2", 450)
			assert(other)
			T.expectEqual(other.xp, 900)
		end)

		T.it("gain nul, négatif ou clé invalide : refusé `invalid`", function()
			for _, case in { { "k", 0 }, { "k", -10 }, { "k", 1.5 }, { "", 10 }, { 7, 10 } } do
				local p, why = Rules.applyRound(nil, case[1], case[2])
				T.expectEqual(p, nil)
				T.expectEqual(why, "invalid")
			end
		end)

		T.it("palier franchi : une caisse basique au niveau 5, aucune avant", function()
			local p = Rules.applyRound(nil, "a", Rules.totalFor(5) - 1)
			assert(p)
			T.expectEqual(p.crates.basic, 0)
			local after, applied = Rules.applyRound(p, "b", 1)
			assert(after)
			T.expectEqual(after.crates.basic, 1)
			T.expectEqual(applied.crates[1], "basic")
			T.expectEqual(after.rewarded, 5)
		end)

		T.it("plusieurs paliers d'un coup : 4 basiques et une premium jusqu'au niveau 25", function()
			local p, applied = Rules.applyRound(nil, "a", Rules.totalFor(25))
			assert(p)
			T.expectEqual(p.crates.basic, 4)
			T.expectEqual(p.crates.premium, 1)
			T.expectEqual(#applied.crates, 5)
			T.expectEqual(applied.crates[5], "premium")
		end)

		T.it("un niveau déjà récompensé ne redonne jamais de caisse (rewarded)", function()
			-- XP relue plus basse que le palier récompensé (courbe changée, restauration) : rien n'est redonné
			local p = Rules.applyRound(
				{ xp = 0, rewarded = 10, crates = { basic = 0, premium = 0 } },
				"a",
				Rules.totalFor(10)
			)
			assert(p)
			T.expectEqual(p.crates.basic, 0)
			T.expectEqual(p.rewarded, 10)
		end)

		T.it("au plafond de caisses en attente : palier différé, caisse donnée après une ouverture", function()
			local full = { xp = Rules.totalFor(4), rewarded = 4, crates = { basic = Rules.MAX_CRATES, premium = 0 } }
			local p, applied = Rules.applyRound(full, "a", Rules.totalFor(6) - Rules.totalFor(4))
			assert(p)
			T.expectEqual(p.crates.basic, Rules.MAX_CRATES)
			T.expectEqual(#applied.crates, 0)
			T.expectEqual(p.rewarded, 4, "niveau 5 pas marqué récompensé")
			local opened = Rules.takeCrate(p, "basic")
			local after = Rules.applyRound(opened, "b", 1)
			assert(after)
			T.expectEqual(after.crates.basic, Rules.MAX_CRATES, "caisse du niveau 5 donnée à la manche suivante")
			T.expectEqual(after.rewarded, 6)
		end)

		T.it("fragments (#729) : crédités avec l'XP, une seule fois, caisse ajoutée à celles de palier", function()
			local stored = { xp = Rules.totalFor(5) - 1, rewarded = 4, fragments = { count = 9, day = 1, today = 9 } }
			local p, applied = Rules.applyRound(stored, "a", 1, { amount = 3, day = 1 })
			assert(p)
			T.expectEqual(applied.fragments.gained, 3)
			T.expectEqual(applied.fragments.crates, 1)
			T.expectEqual(p.fragments.count, 2)
			T.expectEqual(p.crates.basic, 2, "palier 5 et 10 fragments")
			T.expectEqual((Rules.applyRound(p, "a", 1, { amount = 3, day = 1 })), nil, "manche rejouée")
			local opened = Rules.takeCrate(p, "basic")
			assert(opened)
			T.expectEqual(opened.fragments.count, 2, "gardés à l'ouverture d'une caisse")
			T.expect(not Rules.isWritable({ xp = 1, fragments = { count = -1 } }))
		end)

		T.it("clés de manche gardées aux 20 dernières", function()
			local p = nil
			for i = 1, 25 do
				p = Rules.applyRound(p, "k" .. i, 10)
			end
			assert(p)
			T.expectEqual(#p.rounds, Rules.MAX_ROUND_KEYS)
			T.expectEqual(p.xp, 250)
		end)

		T.it("pure : la progression reçue n'est pas modifiée", function()
			local stored = { xp = 100, rewarded = 1, crates = { basic = 0, premium = 0 }, rounds = {} }
			Rules.applyRound(stored, "k", Rules.totalFor(5))
			T.expectEqual(stored.xp, 100)
			T.expectEqual(#stored.rounds, 0)
			T.expectEqual(stored.crates.basic, 0)
		end)
	end)

	T.describe("LevelRules : caisse de palier retirée", function()
		T.it("une caisse de la gamme demandée retirée, refus `none` sans caisse", function()
			local stored = { xp = 0, crates = { basic = 1, premium = 0 } }
			local p, why = Rules.takeCrate(stored, "basic")
			assert(p)
			T.expectEqual(why, nil)
			T.expectEqual(p.crates.basic, 0)
			T.expectEqual(stored.crates.basic, 1, "copie")
			local none, reason = Rules.takeCrate(p, "basic")
			T.expectEqual(none, nil)
			T.expectEqual(reason, "none")
			T.expectEqual((Rules.takeCrate(stored, "premium")), nil)
			T.expectEqual((Rules.takeCrate(stored, "autre" :: any)), nil)
		end)
	end)

	T.describe("LevelRules : jauge (menu, fin de manche)", function()
		T.it("part remplie du niveau en cours", function()
			local level, part = Rules.gauge(200)
			T.expectEqual(level, 1)
			T.expectNear(part, 0.5)
			level, part = Rules.gauge(400)
			T.expectEqual(level, 2)
			T.expectEqual(part, 0)
		end)

		T.it("gain dans le même niveau : un segment de l'XP d'avant à celle d'après", function()
			local steps = Rules.gaugeSteps(100, 300)
			T.expectEqual(#steps, 1)
			T.expectEqual(steps[1].level, 1)
			T.expectNear(steps[1].from, 0.25)
			T.expectNear(steps[1].to, 0.75)
		end)

		T.it("passage de niveau : jauge pleine, puis vide au niveau suivant", function()
			local steps = Rules.gaugeSteps(300, 620)
			T.expectEqual(#steps, 2)
			T.expectEqual(steps[1].level, 1)
			T.expectEqual(steps[1].to, 1)
			T.expectEqual(steps[2].level, 2)
			T.expectEqual(steps[2].from, 0)
			T.expectNear(steps[2].to, 220 / 440)
		end)

		T.it("très gros gain : les derniers niveaux seulement, le dernier toujours joué", function()
			local steps = Rules.gaugeSteps(0, Rules.totalFor(10) + 10, 3)
			T.expectEqual(#steps, 3)
			T.expectEqual(steps[3].level, 10)
			T.expectEqual(steps[1].level, 8)
		end)

		T.it("caisses gagnées entre deux XP, dans l'ordre des niveaux", function()
			T.expectEqual(#Rules.cratesBetween(0, Rules.totalFor(4)), 0)
			local kinds = Rules.cratesBetween(Rules.totalFor(4), Rules.totalFor(25))
			T.expectEqual(table.concat(kinds, ","), "basic,basic,basic,basic,premium")
		end)
	end)
end
