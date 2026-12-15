-- Règles pures de l'achat d'une caisse (#393, deux gammes depuis #736) : opération de la transaction (débit dans la
-- monnaie de la caisse, skin ajouté ou doublon remboursé en dollars, refus sur le solde stocké) et réponse au client
-- (rejeu sans résultat, refus, échec). L'écriture elle-même (DataStore, deux serveurs, échecs) :
-- tests/specs/WalletStore.spec.luau, « Achat de caisse ».
return function(T, Loader)
	local Rules = Loader.new({}):require("src/server/CratePurchaseRules")
	local Wallet = Loader.new({}):require("src/shared/WalletRules")

	-- Cette méthode permet de construire un enregistrement stocké lorsqu'un test applique l'opération.
	local function record(dollars: number, gems: number, items: { string })
		local w = Wallet.empty()
		w.dollars = dollars
		w.gems = gems
		return { schemaVersion = 4, items = items, wallet = w }
	end

	-- Caisse basique (dollars) et premium (gemmes), doublon rare remboursé 40 % d'une caisse basique
	local ORDER = { price = 20000, currency = "dollars", skinId = "skin.awp.pan", refund = 8000 }
	local PREMIUM = { price = 100, currency = "gems", skinId = "skin.awp.pan", refund = 8000 }

	T.describe("CratePurchaseRules.operation", function()
		T.it("caisse basique, skin neuf : dollars débités, skin ajouté, gemmes intactes", function()
			local rec, applied = Rules.operation(ORDER)(record(25000, 300, { "skin.awp.balise" }))
			T.expect(rec ~= nil)
			T.expectEqual(rec.wallet.dollars, 5000)
			T.expectEqual(rec.wallet.gems, 300)
			T.expect(table.find(rec.items, "skin.awp.pan") ~= nil, "skin ajouté")
			T.expectEqual(applied.duplicate, false)
		end)

		T.it("caisse premium, skin neuf : gemmes débitées, dollars intacts", function()
			local rec, applied = Rules.operation(PREMIUM)(record(25000, 300, {}))
			T.expectEqual(rec.wallet.gems, 200)
			T.expectEqual(rec.wallet.dollars, 25000)
			T.expectEqual(applied.duplicate, false)
		end)

		T.it("doublon d'une caisse basique : débité puis remboursé en dollars, items inchangés", function()
			local rec, applied = Rules.operation(ORDER)(record(20000, 0, { "skin.awp.pan" }))
			T.expectEqual(rec.wallet.dollars, 8000)
			T.expectEqual(#rec.items, 1)
			T.expectEqual(applied.duplicate, true)
		end)

		T.it(
			"doublon d'une caisse premium : gemmes débitées, remboursement en dollars, jamais en gemmes (#736)",
			function()
				local rec = Rules.operation(PREMIUM)(record(0, 100, { "skin.awp.pan" }))
				T.expectEqual(rec.wallet.gems, 0, "aucune gemme rendue")
				T.expectEqual(rec.wallet.dollars, 8000)
			end
		)

		T.it(
			"solde insuffisant dans la monnaie de la caisse : refus `insufficient`, même riche dans l'autre",
			function()
				local rec, why = Rules.operation(ORDER)(record(19999, 1000000, {}))
				T.expectEqual(rec, nil)
				T.expectEqual(why, "insufficient")
				local _, gems = Rules.operation(PREMIUM)(record(1000000, 99, {}))
				T.expectEqual(gems, "insufficient")
			end
		)

		T.it("solde juste suffisant : passe à 0", function()
			local rec = Rules.operation(ORDER)(record(20000, 0, {}))
			T.expectEqual(rec.wallet.dollars, 0)
		end)

		T.it("pure : même résultat à chaque appel sur le même enregistrement", function()
			local op = Rules.operation(ORDER)
			local a = op(record(60000, 0, {}))
			local b = op(record(60000, 0, {}))
			T.expectEqual(a.wallet.dollars, b.wallet.dollars)
			T.expectEqual(#a.items, #b.items)
		end)

		T.it("remboursement négatif ignoré", function()
			local order = { price = 100, currency = "dollars", skinId = "s", refund = -50 }
			local rec = Rules.operation(order)(record(100, 0, { "s" }))
			T.expectEqual(rec.wallet.dollars, 0)
		end)
	end)

	T.describe("CratePurchaseRules.reply", function()
		T.it("achat écrit : skin, rareté, ajouté ou doublon avec son remboursement", function()
			local new = Rules.reply("ok", { duplicate = false }, ORDER, "rare", false)
			T.expectEqual(new.ok, true)
			T.expectEqual(new.skinId, "skin.awp.pan")
			T.expectEqual(new.rarity, "rare")
			T.expectEqual(new.added, true)
			T.expectEqual(new.refund, 0)
			local dup = Rules.reply("ok", { duplicate = true }, ORDER, "rare", false)
			T.expectEqual(dup.added, false)
			T.expectEqual(dup.refund, 8000)
		end)

		T.it(
			"achat rejoué (réponse perdue, pas de résultat) : doublon déduit de ce que la session possédait",
			function()
				local owned = Rules.reply("ok", nil, ORDER, "rare", true)
				T.expectEqual(owned.ok, true)
				T.expectEqual(owned.added, false)
				T.expectEqual(owned.refund, 8000)
			end
		)

		T.it("rejeu d'un skin pas possédé avant : jamais « obtenu », verdict neutre (#400)", function()
			-- Un autre serveur a pu donner le skin pendant l'écriture : doublon possible, non vérifiable
			local fresh = Rules.reply("ok", nil, ORDER, "rare", false)
			T.expectEqual(fresh.ok, true)
			T.expectEqual(fresh.skinId, "skin.awp.pan")
			T.expectEqual(fresh.replayed, true)
			T.expectEqual(fresh.added, nil, "ne pas affirmer OBTENU")
			T.expectEqual(fresh.refund, nil)
		end)

		T.it("refus et échecs", function()
			T.expectEqual(Rules.reply("rejected", "insufficient", ORDER, "rare", false).reason, "insufficient")
			T.expectEqual(Rules.reply("rejected", "invalid", ORDER, "rare", false).reason, "failed")
			T.expectEqual(Rules.reply("rejected", "error", ORDER, "rare", false).reason, "failed")
			T.expectEqual(Rules.reply("loading", nil, ORDER, "rare", false).reason, "loading")
			local failed = Rules.reply("failed", nil, ORDER, "rare", false)
			T.expectEqual(failed.ok, false)
			T.expectEqual(failed.reason, "failed")
			T.expectEqual(failed.skinId, nil, "rien de révélé")
		end)
	end)
end
