-- DailyRewardRules (#616) : récupération une fois par jour UTC, crédits dans `earned` hors plafond du jour, plafond du
-- solde, attribut relu par le client, état et temps restant affichés par le menu.
return function(T, Loader)
	local Loaded = Loader.new({})
	local Reward = Loaded:require("src/shared/DailyRewardRules")
	local Wallet = Loaded:require("src/shared/WalletRules")

	local DAY = 20421

	T.describe("DailyRewardRules : récupération", function()
		T.it("nouveau joueur : solde de départ 0, la récompense donne 250 le premier jour", function()
			T.expectEqual(Wallet.STARTING_BALANCE, 0)
			local w = Wallet.empty()
			T.expectEqual(w.rewardDay, 0)
			local claimed, amount = Reward.claim(w, DAY)
			T.expect(claimed ~= nil)
			T.expectEqual(amount, 250)
			T.expectEqual(Wallet.balance(claimed :: any), 250)
			T.expectEqual((claimed :: any).earned, 250, "dans les gagnés")
			T.expectEqual((claimed :: any).rewardDay, DAY)
			T.expectEqual((claimed :: any).dayEarned, 0, "hors plafond des gains en jouant")
			T.expectEqual(w.earned, 0, "pure : l'original ne change pas")
		end)

		T.it("une seule fois par jour, de nouveau le lendemain", function()
			local w = Reward.claim(Wallet.empty(), DAY) :: any
			local again, reason = Reward.claim(w, DAY)
			T.expectEqual(again, nil)
			T.expectEqual(reason, "claimed")
			local tomorrow = Reward.claim(w, DAY + 1) :: any
			T.expectEqual(Wallet.balance(tomorrow), 500)
			T.expectEqual(tomorrow.rewardDay, DAY + 1)
		end)

		T.it("jour passé (horloge d'un serveur en retard) : refusé, jamais deux fois", function()
			local w = Reward.claim(Wallet.empty(), DAY) :: any
			local _, reason = Reward.claim(w, DAY - 1)
			T.expectEqual(reason, "claimed")
		end)

		T.it("jour invalide refusé", function()
			local _, reason = Reward.claim(Wallet.empty(), -1)
			T.expectEqual(reason, "invalid")
			local _, fraction = Reward.claim(Wallet.empty(), 1.5)
			T.expectEqual(fraction, "invalid")
		end)

		T.it("écrêtée au plafond du solde", function()
			local w = Wallet.empty()
			w.earned = Wallet.MAX_BALANCE - 100
			local claimed, amount = Reward.claim(w, DAY)
			T.expectEqual(amount, 100)
			T.expectEqual(Wallet.balance(claimed :: any), Wallet.MAX_BALANCE)
		end)
	end)

	T.describe("DailyRewardRules : portefeuille relu", function()
		T.it("garde le jour récupéré, l'ignore s'il est absent (portefeuille d'avant #616)", function()
			T.expectEqual(Wallet.read({ earned = 10, purchased = 0, rewardDay = DAY }).rewardDay, DAY)
			T.expectEqual(Wallet.read({ earned = 10, purchased = 0 }).rewardDay, 0)
		end)

		T.it("jour récupéré illisible : portefeuille non réécrivable", function()
			T.expect(not Wallet.isWritable({ earned = 10, purchased = 0, rewardDay = -3 }))
			T.expect(not Wallet.isWritable({ earned = 10, purchased = 0, rewardDay = "x" }))
		end)
	end)

	T.describe("DailyRewardRules : affichage", function()
		local noon = DAY * 86400 + 12 * 3600

		T.it("attribut absent : bloc masqué", function()
			T.expectEqual(Reward.view(nil, noon).state, "hidden")
			T.expectEqual(Reward.view("x", noon).state, "hidden")
		end)

		T.it("jamais récupérée ou jour passé : à récupérer", function()
			T.expectEqual(Reward.view(0, noon).state, "ready")
			T.expectEqual(Reward.view(DAY - 1, noon).state, "ready")
		end)

		T.it("récupérée aujourd'hui : temps jusqu'à minuit UTC", function()
			local view = Reward.view(DAY, noon)
			T.expectEqual(view.state, "wait")
			T.expectEqual(view.secondsLeft, 12 * 3600)
		end)

		T.it("temps restant en heures et minutes, minute entamée comptée", function()
			local text, args = Reward.countdown(9 * 3600 + 11 * 60 + 5)
			T.expectEqual(text, "PROCHAINE DANS {h} H {m}")
			T.expectEqual(args.h, 9)
			T.expectEqual(args.m, "12")
			local _, padded = Reward.countdown(3600 + 30)
			T.expectEqual(padded.m, "01")
			local short, minutes = Reward.countdown(59 * 60)
			T.expectEqual(short, "PROCHAINE DANS {m} MIN")
			T.expectEqual(minutes.m, 59)
			local _, last = Reward.countdown(5)
			T.expectEqual(last.m, 1, "jamais 0 MIN")
		end)
	end)
end
