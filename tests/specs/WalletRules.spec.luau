-- WalletRules (#391, #396, deux monnaies depuis #736) : montants valides, portefeuille relu (format de `wallet` dans
-- PlayerInventory_v1, crédits d'avant #736 relus à 0), lots de dollars fusionnés (lot rejoué, deux sessions, plafond),
-- débit et crédit dans une monnaie (jamais négatif, jamais de conversion), attributs et affichage.
return function(T, Loader)
	local Wallet = Loader.new({}):require("src/shared/WalletRules")

	-- Cette méthode permet de construire un portefeuille stocké lorsqu'un test part d'un état donné.
	local function wallet(dollars: number, gems: number?)
		local w = Wallet.empty()
		w.dollars = dollars
		w.gems = gems or 0
		return w
	end

	T.describe("WalletRules : montants", function()
		T.it("accepte un solde entier entre 0 et le plafond", function()
			T.expect(Wallet.isBalance(0))
			T.expect(Wallet.isBalance(Wallet.MAX_BALANCE))
			T.expect(not Wallet.isBalance(-1))
			T.expect(not Wallet.isBalance(1.5))
			T.expect(not Wallet.isBalance(Wallet.MAX_BALANCE + 1))
			T.expect(not Wallet.isBalance(math.huge))
			T.expect(not Wallet.isBalance(0 / 0))
			T.expect(not Wallet.isBalance("10"))
		end)

		T.it("refuse un montant nul, négatif, fractionnaire ou infini", function()
			T.expect(Wallet.isAmount(1))
			T.expect(Wallet.isAmount(20000))
			T.expect(not Wallet.isAmount(0))
			T.expect(not Wallet.isAmount(-5))
			T.expect(not Wallet.isAmount(2.5))
			T.expect(not Wallet.isAmount(math.huge))
			T.expect(not Wallet.isAmount(nil))
		end)

		T.it("deux monnaies seulement", function()
			T.expect(Wallet.isCurrency("dollars"))
			T.expect(Wallet.isCurrency("gems"))
			T.expect(not Wallet.isCurrency("credits"))
			T.expect(not Wallet.isCurrency(nil))
		end)
	end)

	T.describe("WalletRules : format", function()
		T.it("portefeuille absent : départ à 0 dans les deux monnaies, réécrivable", function()
			T.expect(Wallet.isWritable(nil))
			local w = Wallet.read(nil)
			T.expectEqual(Wallet.balance(w, "dollars"), Wallet.STARTING_BALANCE)
			T.expectEqual(Wallet.balance(w, "gems"), 0)
			T.expectEqual(#w.receipts, 0)
			T.expectEqual(#w.writes, 0)
		end)

		T.it("relit les deux soldes, les reçus (#395) et les marques", function()
			local w = Wallet.read({
				dollars = 30000,
				gems = 220,
				rewardDay = 20400,
				receipts = { "achat-1", 12, "achat-2" },
				writes = { { session = "a", seq = 3 }, "x" },
			})
			T.expectEqual(Wallet.balance(w, "dollars"), 30000)
			T.expectEqual(Wallet.balance(w, "gems"), 220)
			T.expectEqual(w.rewardDay, 20400)
			T.expectEqual(table.concat(w.receipts, ","), "achat-1,achat-2")
			T.expectEqual(#w.writes, 1)
			T.expectEqual(Wallet.appliedSeq(w, "a"), 3)
			T.expectEqual(Wallet.appliedSeq(w, "b"), 0)
		end)

		T.it(
			"portefeuille de crédits d'avant #736 : achetés en gemmes (÷ 5, au supérieur), gagnés perdus",
			function()
				local raw = {
					earned = 300,
					purchased = 500,
					day = 20400,
					dayEarned = 50,
					rewardDay = 20399,
					receipts = { "achat-1" },
					writes = { { session = "a", seq = 2 } },
				}
				T.expect(Wallet.isWritable(raw), "format connu : réécrit en deux monnaies")
				local w = Wallet.read(raw)
				T.expectEqual(w.dollars, 0)
				T.expectEqual(w.gems, 100, "500 crédits achetés = 100 gemmes, les 300 gagnés ne sont pas convertis")
				T.expectEqual(Wallet.read({ earned = 0, purchased = 501 }).gems, 101, "arrondi au supérieur")
				T.expectEqual(Wallet.read({ earned = 40, purchased = 0 }).gems, 0)
				T.expectEqual(Wallet.legacyGems({ dollars = 0, gems = 7, purchased = 500 }), 0, "déjà converti")
				T.expectEqual(Wallet.read(Wallet.read(raw)).gems, 100, "relu après sa propre écriture")
				T.expectEqual(w.rewardDay, 20399)
				T.expectEqual(w.receipts[1], "achat-1", "un reçu déjà accordé ne l'est jamais deux fois")
				T.expectEqual(Wallet.appliedSeq(w, "a"), 2)
				T.expectEqual((w :: any).earned, nil, "anciens champs non recopiés")
				T.expectEqual((w :: any).dayEarned, nil)
			end
		)

		T.it("borne les reçus retenus aux plus récents", function()
			local receipts = {}
			for i = 1, Wallet.MAX_RECEIPTS + 5 do
				table.insert(receipts, "r" .. i)
			end
			local w = Wallet.read({ dollars = 0, gems = 0, receipts = receipts })
			T.expectEqual(#w.receipts, Wallet.MAX_RECEIPTS)
			T.expectEqual(w.receipts[#w.receipts], "r" .. (Wallet.MAX_RECEIPTS + 5))
		end)

		T.it("refuse un portefeuille d'une forme inconnue", function()
			for _, raw in
				{
					"texte",
					{},
					{ earned = 10 },
					{ dollars = 10 },
					{ gems = 10 },
					{ dollars = -1, gems = 0 },
					{ dollars = 1.5, gems = 0 },
					{ dollars = 0, gems = Wallet.MAX_BALANCE + 1 },
					{ dollars = 0, gems = 0, rewardDay = -1 },
					{ dollars = 0, gems = 0, receipts = "x" },
					{ dollars = 0, gems = 0, writes = "x" },
				}
			do
				T.expect(not Wallet.isWritable(raw), tostring(raw))
				T.expectEqual(Wallet.balance(Wallet.read(raw), "dollars"), Wallet.STARTING_BALANCE)
			end
		end)
	end)

	T.describe("WalletRules : lots de dollars", function()
		T.it("ajoute les lots aux dollars et avance la marque de la session, gemmes intactes", function()
			local w = Wallet.applyBatches(
				wallet(10000, 40),
				"a",
				{ { seq = 1, dollars = 2500 }, { seq = 2, dollars = 5000 } },
				2
			)
			T.expectEqual(w.dollars, 17500)
			T.expectEqual(w.gems, 40, "gemmes intactes")
			T.expectEqual(Wallet.appliedSeq(w, "a"), 2)
		end)

		T.it("un lot rejoué n'est pas recompté", function()
			local first = Wallet.applyBatches(wallet(0), "a", { { seq = 1, dollars = 4000 } }, 1)
			local again = Wallet.applyBatches(first, "a", { { seq = 1, dollars = 4000 } }, 1)
			T.expectEqual(again.dollars, 4000)
			-- Lot 1 renvoyé avec le lot 2 (réponse du premier perdue) : seul le 2 compte
			local both =
				Wallet.applyBatches(first, "a", { { seq = 1, dollars = 4000 }, { seq = 2, dollars = 1000 } }, 2)
			T.expectEqual(both.dollars, 5000)
		end)

		T.it("deux sessions additionnent leurs gains, sans plafond par jour (#736)", function()
			local a = Wallet.applyBatches(wallet(100000), "a", { { seq = 1, dollars = 40000 } }, 1)
			local b = Wallet.applyBatches(a, "b", { { seq = 1, dollars = 40000 } }, 1)
			T.expectEqual(b.dollars, 180000)
			T.expectEqual(#b.writes, 2)
		end)

		T.it("écrête au plafond du solde de dollars", function()
			local w = Wallet.applyBatches(wallet(Wallet.MAX_BALANCE - 10, 5), "a", { { seq = 1, dollars = 100 } }, 1)
			T.expectEqual(Wallet.balance(w, "dollars"), Wallet.MAX_BALANCE)
			T.expectEqual(w.gems, 5)
		end)

		T.it("une marque sans lot (transaction) avance aussi, sans rien ajouter", function()
			local w = Wallet.applyBatches(wallet(10), "a", {}, 4)
			T.expectEqual(w.dollars, 10)
			T.expectEqual(Wallet.appliedSeq(w, "a"), 4)
		end)

		T.it("ne retient que les dernières sessions, sans modifier l'entrée", function()
			T.expect(Wallet.MAX_WRITE_MARKS >= 20 and Wallet.MAX_WRITE_MARKS <= 50, "borne entre 20 et 50 (#408)")
			local w = wallet(0)
			for i = 1, Wallet.MAX_WRITE_MARKS + 3 do
				w = Wallet.applyBatches(w, "s" .. i, { { seq = 1, dollars = 1 } }, 1)
			end
			T.expectEqual(#w.writes, Wallet.MAX_WRITE_MARKS)
			T.expectEqual(w.writes[#w.writes].session, "s" .. (Wallet.MAX_WRITE_MARKS + 3))
			T.expectEqual(w.dollars, Wallet.MAX_WRITE_MARKS + 3)
			local source = wallet(5)
			Wallet.applyBatches(source, "a", { { seq = 1, dollars = 1 } }, 1)
			T.expectEqual(source.dollars, 5, "pure")
			T.expectEqual(#source.writes, 0, "pure")
		end)
	end)

	T.describe("WalletRules : débit et crédit", function()
		T.it("débite la seule monnaie demandée", function()
			local paidDollars = Wallet.debit(wallet(30000, 100), 20000, "dollars")
			assert(paidDollars)
			T.expectEqual(paidDollars.dollars, 10000)
			T.expectEqual(paidDollars.gems, 100)
			local paidGems = Wallet.debit(wallet(30000, 100), 100, "gems")
			assert(paidGems)
			T.expectEqual(paidGems.gems, 0)
			T.expectEqual(paidGems.dollars, 30000)
		end)

		T.it("refuse un solde insuffisant dans la monnaie, même riche dans l'autre (pas de conversion)", function()
			local source = wallet(1000000, 99)
			local w, reason = Wallet.debit(source, 100, "gems")
			T.expectEqual(w, nil)
			T.expectEqual(reason, "insufficient")
			local _, invalid = Wallet.debit(source, -5, "gems")
			T.expectEqual(invalid, "invalid")
			local _, unknown = Wallet.debit(source, 5, "credits" :: any)
			T.expectEqual(unknown, "invalid")
			T.expectEqual(source.gems, 99, "pure")
			local exact = Wallet.debit(source, 99, "gems")
			assert(exact)
			T.expectEqual(exact.gems, 0, "jamais négatif")
		end)

		T.it("crédite une monnaie, écrêté au plafond, pur", function()
			local source = wallet(5, 5)
			local w, added = Wallet.credit(source, 4000, "dollars")
			T.expectEqual(w.dollars, 4005)
			T.expectEqual(added, 4000)
			T.expectEqual(source.dollars, 5, "pure")
			local full, none = Wallet.credit(wallet(0, Wallet.MAX_BALANCE - 3), 10, "gems")
			T.expectEqual(full.gems, Wallet.MAX_BALANCE)
			T.expectEqual(none, 3)
			local _, zero = Wallet.credit(source, -1, "gems")
			T.expectEqual(zero, 0)
		end)
	end)

	T.describe("WalletRules : attributs et affichage", function()
		T.it("un attribut par monnaie", function()
			T.expectEqual(Wallet.attributeOf("dollars"), "Dollars")
			T.expectEqual(Wallet.attributeOf("gems"), "Gems")
		end)

		T.it("décode l'attribut : nil s'il est absent ou invalide", function()
			T.expectEqual(Wallet.decode(250), 250)
			T.expectEqual(Wallet.decode(0), 0)
			T.expectEqual(Wallet.decode(nil), nil)
			T.expectEqual(Wallet.decode(-1), nil)
			T.expectEqual(Wallet.decode("250"), nil)
		end)

		T.it("groupe les chiffres par trois et écrit l'unité", function()
			T.expectEqual(Wallet.format(0), "0")
			T.expectEqual(Wallet.format(500), "500")
			T.expectEqual(Wallet.format(1500), "1 500")
			T.expectEqual(Wallet.format(12500), "12 500")
			T.expectEqual(Wallet.format(999999), "999 999")
			T.expectEqual(Wallet.format(Wallet.MAX_BALANCE), "999 999 999 999")
			T.expectEqual(Wallet.format(nil), "—")
		end)

		T.it("donne une icône d'image distincte à chaque monnaie, plus de jeton (#755)", function()
			T.expectEqual(Wallet.ICONS.dollars, Wallet.DOLLAR_ICON)
			T.expectEqual(Wallet.ICONS.gems, Wallet.GEM_ICON)
			T.expectEqual(Wallet.GEM_ICON, "rbxassetid://70960725607923")
			T.expect(Wallet.DOLLAR_ICON ~= Wallet.GEM_ICON, "une icône par monnaie")
			T.expectEqual(Wallet.ICON, nil, "le jeton est retiré")
		end)
	end)
end
