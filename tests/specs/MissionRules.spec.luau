-- MissionRules (#731) : tirage du jour, avancée d'après les faits d'un kill et d'une manche, remise à zéro à minuit UTC,
-- récompenses versées une seule fois (cumul avec la récompense du jour d'avant compris), format enregistré, attribut lu par
-- le client.
return function(T, Loader)
	local Loaded = Loader.new({})
	local Rules = Loaded:require("src/shared/MissionRules")
	local Economy = Loaded:require("src/shared/EconomyRules")
	local Level = Loaded:require("src/shared/LevelRules")
	local Wallet = Loaded:require("src/shared/WalletRules")

	local DAY = 20809 -- 22/12/2026
	local NOON = DAY * 86400 + 12 * 3600

	-- Cette méthode permet de construire un kill ordinaire (AWP, au sol, à l'arrêt) lorsqu'un test n'en change qu'un trait.
	local function facts(changes: { [string]: any }?)
		local kill = { weapon = "AWP", melee = false, headshot = false, airborne = false, speed = 0, streak = 0 }
		for key, value in changes or {} do
			kill[key] = value
		end
		return kill
	end

	-- Cette méthode permet de construire la part de l'enregistrement que les récompenses changent lorsqu'un test en verse.
	local function account(missions: any?, rewardDay: number?)
		local wallet = Wallet.empty()
		wallet.rewardDay = rewardDay or 0
		return { wallet = wallet, progress = Level.empty(), missions = missions or Rules.empty() }
	end

	-- Cette méthode permet de construire des missions dont les deux missions à faire de `day` sont finies.
	local function finished(day: number)
		local missions = Rules.empty()
		missions.day = day
		for _, mission in Rules.ofDay(day) do
			if mission.kind ~= "login" then
				missions.counts[mission.id] = mission.target
			end
		end
		return missions
	end

	T.describe("MissionRules : tirage du jour", function()
		T.it("trois missions : se connecter, une facile, une d'adresse, identiques à chaque appel", function()
			for day = DAY, DAY + 40 do
				local list = Rules.ofDay(day)
				T.expectEqual(#list, 3)
				T.expectEqual(list[1].id, "login")
				T.expectEqual(list[2].kind, "easy")
				T.expectEqual(list[3].kind, "skill")
				local again = Rules.ofDay(day)
				T.expectEqual(again[2].id, list[2].id)
				T.expectEqual(again[3].id, list[3].id)
			end
		end)

		T.it("jamais la même deux jours de suite, chaque mission sort sur un cycle", function()
			local pairsSeen = {}
			for day = DAY, DAY + 400 do
				local today, tomorrow = Rules.ofDay(day), Rules.ofDay(day + 1)
				T.expect(today[2].id ~= tomorrow[2].id, "facile répétée le jour " .. day)
				T.expect(today[3].id ~= tomorrow[3].id, "adresse répétée le jour " .. day)
				pairsSeen[today[2].id .. "+" .. today[3].id] = true
			end
			local count = 0
			for _ in pairsSeen do
				count += 1
			end
			T.expectEqual(count, 16, "toutes les paires finissent par sortir")
			local seen = {}
			for day = DAY - DAY % 4, DAY - DAY % 4 + 3 do
				seen[Rules.ofDay(day)[2].id] = true
				seen[Rules.ofDay(day)[3].id] = true
			end
			for _, pool in { Rules.EASY, Rules.SKILL } do
				for _, mission in pool do
					T.expect(seen[mission.id], mission.id .. " absente du cycle")
				end
			end
		end)

		T.it("ids uniques, objectifs et gains décidés pour #731", function()
			local seen = {}
			for _, pool in { Rules.EASY, Rules.SKILL } do
				T.expectEqual(#pool, 4)
				for _, mission in pool do
					T.expect(not seen[mission.id], mission.id)
					seen[mission.id] = mission.target
					T.expectEqual(mission.dollars, 5000)
					T.expectEqual(mission.xp, 100)
				end
			end
			T.expectEqual(seen.rounds, 2)
			T.expectEqual(seen.kills, 10)
			T.expectEqual(seen.knifeKills, 2)
			T.expectEqual(seen.topThree, 1)
			T.expectEqual(seen.airKills, 3)
			T.expectEqual(seen.fastKill, 1)
			T.expectEqual(seen.awpHeadshots, 2)
			T.expectEqual(seen.streak, 3)
			T.expectEqual(Rules.LOGIN.dollars, 10000)
			T.expectEqual(Rules.LOGIN.xp, 0)
		end)
	end)

	T.describe("MissionRules : avancée", function()
		T.it("kill ordinaire : compte seulement comme kill", function()
			local counts = Rules.killCounts(facts())
			T.expectEqual(counts.kills, 1)
			for _, id in { "knifeKills", "airKills", "fastKill", "awpHeadshots", "streak" } do
				T.expectEqual(counts[id], nil, id)
			end
		end)

		T.it("couteau, en l'air, vitesse, tête à l'AWP, série : chacun son compteur", function()
			T.expectEqual(Rules.killCounts(facts({ weapon = "M9Bayonet", melee = true })).knifeKills, 1)
			T.expectEqual(Rules.killCounts(facts({ airborne = true })).airKills, 1)
			T.expectEqual(Rules.killCounts(facts({ speed = 150 })).fastKill, nil, "150 pile ne suffit pas")
			T.expectEqual(Rules.killCounts(facts({ speed = 150.1 })).fastKill, 1)
			T.expectEqual(Rules.killCounts(facts({ headshot = true })).awpHeadshots, 1)
			T.expectEqual(Rules.killCounts(facts({ headshot = true, weapon = "Autre" })).awpHeadshots, nil)
			T.expectEqual(Rules.killCounts(facts({ streak = 2 })).streak, 2)
		end)

		T.it("manche : jouée et dans les trois premiers ; AFK, rien", function()
			local top = Rules.roundCounts(true, 3)
			T.expectEqual(top.rounds, 1)
			T.expectEqual(top.topThree, 1)
			T.expectEqual(Rules.roundCounts(true, 4).topThree, nil)
			T.expectEqual(Rules.roundCounts(true, nil).topThree, nil)
			T.expectEqual(next(Rules.roundCounts(false, 1)), nil, "manche AFK")
		end)

		T.it("seules les missions du jour sont gardées", function()
			local everything = {}
			for _, pool in { Rules.EASY, Rules.SKILL } do
				for _, mission in pool do
					everything[mission.id] = 1
				end
			end
			everything.login = 1
			local delta = Rules.forDay(DAY, everything)
			local today = Rules.ofDay(DAY)
			local count = 0
			for id in delta.counts do
				count += 1
				T.expect(id == today[2].id or id == today[3].id, id)
			end
			T.expectEqual(count, 2)
			T.expectEqual(Rules.forDay(DAY, {}), nil)
			T.expectEqual(Rules.forDay(DAY, { login = 1 }), nil)
		end)

		-- Cette méthode permet de trouver un jour où une mission est tirée lorsqu'un test a besoin de celle-ci.
		local function dayOf(id: string): number
			for day = DAY, DAY + 8 do
				if Rules.find(day, id) then
					return day
				end
			end
			error(id .. " jamais tirée")
		end

		T.it("kills additionnés et bornés à l'objectif ; série : la meilleure, pas la somme", function()
			local killDay = dayOf("kills")
			local missions = Rules.empty()
			for _ = 1, 3 do
				missions = Rules.apply(missions, 0, { day = killDay, counts = { kills = 4 } })
			end
			T.expectEqual(missions.counts.kills, 10)
			local streakDay = dayOf("streak")
			local streak = Rules.empty()
			for _, n in { 1, 2, 1 } do
				streak = Rules.apply(streak, 0, { day = streakDay, counts = { streak = n } })
			end
			T.expectEqual(streak.counts.streak, 2, "mort après deux kills, puis un : pas trois d'affilée")
			streak = Rules.apply(streak, 0, { day = streakDay, counts = { streak = 3 } })
			T.expectEqual(streak.counts.streak, 3)
			local merged = Rules.mergeDeltas(
				{ day = streakDay, counts = { streak = 2 } },
				{ day = streakDay, counts = { streak = 1 } }
			)
			T.expectEqual(merged.counts.streak, 2)
		end)

		T.it("pure : les missions données ne changent pas", function()
			local killDay = dayOf("kills")
			local before = Rules.empty()
			Rules.apply(before, 0, { day = killDay, counts = { kills = 1 } })
			T.expectEqual(before.day, 0)
			T.expectEqual(next(before.counts), nil)
		end)

		T.it("avancée d'un jour passé ignorée", function()
			local killDay = dayOf("kills")
			local missions = Rules.empty()
			missions.day = killDay + 1
			local after = Rules.apply(missions, 0, { day = killDay, counts = { kills = 5 } })
			T.expectEqual(after.day, killDay + 1)
			T.expectEqual(after.counts.kills, nil)
		end)
	end)

	T.describe("MissionRules : récompenses", function()
		T.it("se connecter : 10 000 $, une fois par jour, de nouveau le lendemain", function()
			local paid, result = Rules.pay(account(), "login", DAY)
			T.expectEqual(result.dollars, 10000)
			T.expectEqual(result.xp, 0)
			T.expectEqual(paid.wallet.dollars, 10000)
			T.expectEqual(paid.wallet.gems, 0)
			T.expectEqual(paid.wallet.rewardDay, DAY)
			local again, reason = Rules.pay(paid, "login", DAY)
			T.expectEqual(again, nil)
			T.expectEqual(reason, "claimed")
			local tomorrow = Rules.pay(paid, "login", DAY + 1)
			T.expectEqual(tomorrow.wallet.dollars, 20000)
		end)

		T.it("jour de la publication : récompense du jour déjà prise, se connecter refusée", function()
			-- Enregistrement d'avant #731 : pas de `missions`, mais `rewardDay` du jour
			local before = account(nil, DAY)
			before.missions = nil
			local none, reason = Rules.pay(before, "login", DAY)
			T.expectEqual(none, nil)
			T.expectEqual(reason, "claimed")
			T.expectEqual(before.wallet.dollars, 0)
		end)

		T.it("mission pas finie, inconnue ou d'un autre jour : refusée, rien changé", function()
			local today = Rules.ofDay(DAY)
			local _, unfinished = Rules.pay(account(), today[2].id, DAY)
			T.expectEqual(unfinished, "unfinished")
			local _, unknown = Rules.pay(account(), "inventee", DAY)
			T.expectEqual(unknown, "unknown")
			for _, mission in Rules.EASY do
				if mission.id ~= today[2].id then
					local _, other = Rules.pay(account(finished(DAY)), mission.id, DAY)
					T.expectEqual(other, "unknown", mission.id)
				end
			end
			local _, invalid = Rules.pay(account(), "login", -1)
			T.expectEqual(invalid, "invalid")
		end)

		T.it("les trois récupérées : 20 000 $, 200 XP et une seule caisse basique, avec la dernière", function()
			local today = Rules.ofDay(DAY)
			for _, order in { { 1, 2, 3 }, { 3, 2, 1 }, { 2, 1, 3 } } do
				local acc = account(finished(DAY))
				for step, index in order do
					local result
					acc, result = Rules.pay(acc, today[index].id, DAY)
					T.expectEqual(result.crates, if step == 3 then 1 else 0)
				end
				T.expectEqual(acc.wallet.dollars, 20000)
				T.expectEqual(acc.progress.xp, 200)
				T.expectEqual(acc.progress.crates.basic, 1)
				T.expectEqual(acc.progress.crates.premium, 0)
				for _, mission in today do
					local again, reason = Rules.pay(acc, mission.id, DAY)
					T.expectEqual(again, nil)
					T.expectEqual(reason, "claimed")
				end
			end
		end)

		T.it("shop coupé : dollars et XP, pas de caisse", function()
			Economy.SHOP_ENABLED = false
			local acc = account(finished(DAY))
			for _, mission in Rules.ofDay(DAY) do
				acc = Rules.pay(acc, mission.id, DAY)
			end
			Economy.SHOP_ENABLED = true
			T.expectEqual(acc.wallet.dollars, 20000)
			T.expectEqual(acc.progress.crates.basic, 0)
		end)

		T.it("XP d'une mission : passage de niveau et caisse de palier rendus", function()
			local acc = account(finished(DAY))
			acc.progress.xp = Level.totalFor(5) - 100
			acc.progress.rewarded = 4
			local paid, result = Rules.pay(acc, Rules.ofDay(DAY)[2].id, DAY)
			T.expectEqual(result.level.levelAfter, 5)
			T.expectEqual(paid.progress.crates.basic, 1, "caisse du niveau 5")
			T.expectEqual(result.crates, 0, "pas celle des missions")
		end)

		T.it("dollars écrêtés au plafond du solde", function()
			local acc = account()
			acc.wallet.dollars = Wallet.MAX_BALANCE - 100
			local paid, result = Rules.pay(acc, "login", DAY)
			T.expectEqual(result.dollars, 100)
			T.expectEqual(paid.wallet.dollars, Wallet.MAX_BALANCE)
		end)

		T.it("caisses en attente au plafond : la caisse reste due, versée plus tard", function()
			local acc = account(finished(DAY))
			acc.progress.crates.basic = Level.MAX_CRATES
			for _, mission in Rules.ofDay(DAY) do
				acc = Rules.pay(acc, mission.id, DAY)
			end
			T.expectEqual(acc.progress.crates.basic, Level.MAX_CRATES)
			T.expectEqual(acc.missions.owed.crates, 1)
			acc.progress.crates.basic -= 1
			local later, result = Rules.pay(acc, nil, DAY)
			T.expectEqual(result.crates, 1)
			T.expectEqual(later.missions.owed.crates, 0)
		end)
	end)

	T.describe("MissionRules : minuit UTC", function()
		T.it("remise à zéro : compteurs et récompenses récupérées repartent", function()
			local acc = account(finished(DAY))
			for _, mission in Rules.ofDay(DAY) do
				acc = Rules.pay(acc, mission.id, DAY)
			end
			local missions, rewardDay = Rules.advance(acc.missions, acc.wallet.rewardDay, DAY + 1)
			T.expectEqual(missions.day, DAY + 1)
			T.expectEqual(next(missions.counts), nil)
			T.expectEqual(#missions.claimed, 0)
			T.expectEqual(missions.owed.dollars + missions.owed.xp + missions.owed.crates, 0, "tout était récupéré")
			T.expectEqual(rewardDay, DAY)
		end)

		T.it("finies sans être récupérées : dues, versées une seule fois", function()
			T.expect(Rules.hasOwed(finished(DAY), 0, DAY + 1))
			T.expect(not Rules.hasOwed(finished(DAY), 0, DAY), "encore à récupérer aujourd'hui")
			local acc, result = Rules.pay(account(finished(DAY)), nil, DAY + 1)
			T.expectEqual(result.id, nil)
			T.expectEqual(result.owedDollars, 20000, "se connecter comprise : il a joué ce jour-là")
			T.expectEqual(result.xp, 200)
			T.expectEqual(result.crates, 1)
			local again, reason = Rules.pay(acc, nil, DAY + 1)
			T.expectEqual(again, nil)
			T.expectEqual(reason, "nothing")
			T.expectEqual(acc.wallet.rewardDay, DAY, "se connecter du nouveau jour reste à récupérer")
		end)

		T.it("versement d'office puis visites sans jouer : « Se connecter » n'est pas versée toute seule", function()
			local acc = Rules.pay(account(finished(DAY)), nil, DAY + 1)
			for day = DAY + 2, DAY + 4 do
				T.expect(not Rules.hasOwed(acc.missions, acc.wallet.rewardDay, day), "jour " .. day)
				local none, reason = Rules.pay(acc, nil, day)
				T.expectEqual(none, nil)
				T.expectEqual(reason, "nothing")
			end
			T.expectEqual(acc.wallet.dollars, 20000)
		end)

		T.it("déjà récupérées en partie : seul le reste est dû", function()
			local today = Rules.ofDay(DAY)
			local acc = Rules.pay(account(finished(DAY)), "login", DAY)
			acc = Rules.pay(acc, today[2].id, DAY)
			local later, result = Rules.pay(acc, "login", DAY + 1)
			T.expectEqual(result.owedDollars, 5000)
			T.expectEqual(result.dollars, 10000)
			T.expectEqual(result.crates, 1)
			T.expectEqual(later.wallet.dollars, 10000 + 5000 + 5000 + 10000)
			T.expectEqual(later.wallet.rewardDay, DAY + 1)
		end)

		T.it("mission en cours à minuit : rien pour elle", function()
			local today = Rules.ofDay(DAY)
			local missions = finished(DAY)
			missions.counts[today[3].id] = nil
			local _, result = Rules.pay(account(missions, DAY), nil, DAY + 1)
			T.expectEqual(result.owedDollars, 5000)
			T.expectEqual(result.crates, 0)
		end)

		T.it("récompense de la veille demandée après minuit : versée comme due, demande refusée", function()
			local yesterday = Rules.ofDay(DAY)[2].id
			local acc, result = Rules.pay(account(finished(DAY), DAY), yesterday, DAY + 1)
			T.expect(acc ~= nil)
			T.expectEqual(result.id, nil)
			T.expect(result.reason ~= nil)
			T.expectEqual(result.owedDollars, 10000)
		end)

		T.it("serveur en retard d'un jour : rien de récupérable deux fois", function()
			local acc = Rules.pay(account(), "login", DAY + 1)
			local none = Rules.pay(acc, "login", DAY)
			T.expectEqual(none, nil)
		end)
	end)

	T.describe("MissionRules : format enregistré", function()
		T.it("absent : missions neuves ; relu à l'identique", function()
			T.expect(Rules.isWritable(nil))
			T.expectEqual(Rules.read(nil).day, 0)
			local stored =
				{ day = DAY, counts = { kills = 4 }, claimed = { "kills" }, owed = { dollars = 5, xp = 6, crates = 1 } }
			T.expect(Rules.isWritable(stored))
			local read = Rules.read(stored)
			T.expectEqual(read.day, DAY)
			T.expectEqual(read.counts.kills, 4)
			T.expectEqual(read.claimed[1], "kills")
			T.expectEqual(read.owed.crates, 1)
			read.counts.kills = 9
			T.expectEqual(stored.counts.kills, 4, "copie")
		end)

		T.it("mal formé : pas réécrivable", function()
			for i, bad in
				{
					"texte",
					{},
					{ day = -1 },
					{ day = 1.5 },
					{ day = DAY, counts = "x" },
					{ day = DAY, counts = { kills = -1 } },
					{ day = DAY, claimed = 3 },
					{ day = DAY, owed = { dollars = -5 } },
				} :: { any }
			do
				T.expect(not Rules.isWritable(bad), "cas " .. i)
			end
		end)
	end)

	T.describe("MissionRules : lecture par le client", function()
		T.it("attribut absent ou illisible : rien à montrer", function()
			T.expectEqual(Rules.view(nil, NOON), nil)
			T.expectEqual(Rules.view("", NOON), nil)
			T.expectEqual(Rules.view("x|y", NOON), nil)
		end)

		T.it("états en cours, à récupérer, récupérée ; temps jusqu'à minuit UTC", function()
			local today = Rules.ofDay(DAY)
			local missions = finished(DAY)
			missions.counts[today[3].id] = nil
			table.insert(missions.claimed, today[2].id)
			local view = Rules.view(Rules.encode(missions, 0), NOON)
			T.expectEqual(#view.entries, 3)
			T.expectEqual(view.entries[1].state, "ready")
			T.expectEqual(view.entries[2].state, "claimed")
			T.expectEqual(view.entries[2].count, today[2].target)
			T.expectEqual(view.entries[3].state, "open")
			T.expectEqual(view.entries[3].count, 0)
			T.expectEqual(view.complete, false)
			T.expectEqual(view.secondsLeft, 12 * 3600)
		end)

		T.it("nouveau joueur et lendemain : missions neuves, se connecter à récupérer", function()
			for _, attribute in { Rules.encode(Rules.empty(), 0), Rules.encode(finished(DAY - 1), DAY - 1) } do
				local view = Rules.view(attribute, NOON)
				T.expectEqual(view.entries[1].state, "ready")
				T.expectEqual(view.entries[2].state, "open")
				T.expectEqual(view.entries[2].count, 0)
			end
		end)

		T.it("temps restant en heures et minutes, minute entamée comptée", function()
			local text, args = Rules.countdown(9 * 3600 + 11 * 60 + 5)
			T.expectEqual(text, "NOUVELLES DANS {h} H {m}")
			T.expectEqual(args.h, 9)
			T.expectEqual(args.m, "12")
			local short, minutes = Rules.countdown(59 * 60)
			T.expectEqual(short, "NOUVELLES DANS {m} MIN")
			T.expectEqual(minutes.m, 59)
			local _, last = Rules.countdown(5)
			T.expectEqual(last.m, 1, "jamais 0 MIN")
		end)
	end)

	T.describe("Portefeuille : jour de « Se connecter » (#616)", function()
		T.it("gardé à la relecture, 0 s'il est absent, illisible refusé", function()
			T.expectEqual(Wallet.read({ dollars = 10, gems = 0, rewardDay = DAY }).rewardDay, DAY)
			T.expectEqual(Wallet.read({ dollars = 10, gems = 0 }).rewardDay, 0)
			T.expect(not Wallet.isWritable({ dollars = 10, gems = 0, rewardDay = -3 }))
			T.expect(not Wallet.isWritable({ dollars = 10, gems = 0, rewardDay = "x" }))
		end)
	end)
end
