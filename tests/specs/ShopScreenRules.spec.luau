return function(T, Loader)
	local Rules = Loader.new():require("src/client/ui/ShopScreenRules")

	T.describe("ShopScreenRules.groups", function()
		T.it("range dollars puis gemmes, ordre du catalogue, sans groupe vide", function()
			local currencies = { "gems", "dollars", "gems", "dollars" }
			local groups = Rules.groups(4, function(i)
				return currencies[i]
			end)
			T.expectEqual(#groups, 2)
			T.expectEqual(groups[1].label, "CAISSES EN DOLLARS")
			T.expectEqual(table.concat(groups[1].indices, ","), "2,4")
			T.expectEqual(groups[2].label, "CAISSES EN GEMMES")
			T.expectEqual(table.concat(groups[2].indices, ","), "1,3")
		end)
		T.it("n'affiche que les gemmes quand aucune caisse n'est en dollars (catalogue actuel)", function()
			local groups = Rules.groups(4, function()
				return "gems"
			end)
			T.expectEqual(#groups, 1)
			T.expectEqual(groups[1].currency, "gems")
		end)
	end)

	T.describe("ShopScreenRules.layout", function()
		T.it("reprend les cotes de la maquette (deux caisses en dollars, quatre en gemmes)", function()
			local layout = Rules.layout({
				{ currency = "dollars", label = "", indices = { 1, 2 } },
				{ currency = "gems", label = "", indices = { 3, 4, 5, 6 } },
			})
			-- Colonne à y 126 : libellé à 201, lignes à 243 et 339, second libellé à 453, lignes à 495 … 783
			T.expectEqual(layout[1].labelTop + 126, 201)
			T.expectEqual(layout[1].rows[1] + 126, 243)
			T.expectEqual(layout[1].rows[2] + 126, 339)
			T.expectEqual(layout[2].labelTop + 126, 453)
			T.expectEqual(layout[2].rows[1] + 126, 495)
			T.expectEqual(layout[2].rows[4] + 126, 783)
		end)
	end)

	T.describe("ShopScreenRules.ownedCount", function()
		T.it("compte les skins possédés de la caisse", function()
			local n, total = Rules.ownedCount({ "a", "b", "c" }, { a = true, c = true, z = true })
			T.expectEqual(n, 2)
			T.expectEqual(total, 3)
		end)
	end)

	T.describe("ShopScreenRules.rarityOdds", function()
		T.it("additionne les chances par rareté, de la plus rare à la plus courante", function()
			local odds = Rules.rarityOdds({ "common", "common", "rare", "legendary" }, { 3600, 3600, 2000, 800 })
			T.expectEqual(#odds, 3)
			T.expectEqual(odds[1].rarity, "legendary")
			T.expectEqual(odds[1].hundredths, 800)
			T.expectEqual(odds[2].rarity, "rare")
			T.expectEqual(odds[3].rarity, "common")
			T.expectEqual(odds[3].hundredths, 7200)
		end)
	end)

	T.describe("ShopScreenRules.refundRange", function()
		T.it("donne le plus petit et le plus grand remboursement, 0 sans rareté", function()
			local low, high = Rules.refundRange({ 8000, 4000, 20000 })
			T.expectEqual(low, 4000)
			T.expectEqual(high, 20000)
			local none, zero = Rules.refundRange({})
			T.expectEqual(none, 0)
			T.expectEqual(zero, 0)
		end)
	end)

	T.describe("ShopScreenRules.buyState", function()
		T.it("actif sans demande, contenu manquant et joueur non restreint", function()
			local state = Rules.buyState({ busy = false, buying = false, complete = false, region = false })
			T.expectEqual(state.enabled, true)
			T.expectEqual(state.tag, nil)
		end)
		T.it("atténué avec TOUT OBTENU, la région l'emportant", function()
			local complete = Rules.buyState({ busy = false, buying = false, complete = true, region = false })
			T.expectEqual(complete.enabled, false)
			T.expectEqual(complete.tag, Rules.ALL_OWNED)
			local region = Rules.buyState({ busy = false, buying = false, complete = true, region = true })
			T.expectEqual(region.tag, Rules.REGION)
		end)
		T.it("pendant l'achat : atténué, ACHAT…, sans étiquette", function()
			local state = Rules.buyState({ busy = true, buying = true, complete = true, region = false })
			T.expectEqual(state.enabled, false)
			T.expectEqual(state.buying, true)
			T.expectEqual(state.tag, nil)
		end)
	end)

	T.describe("ShopScreenRules.analyticsKey", function()
		T.it("packs, ouverture, détail une fois une caisse choisie, sinon la page", function()
			T.expectEqual(Rules.analyticsKey(true, true, true), "CREDIT_PACKS")
			T.expectEqual(Rules.analyticsKey(false, true, false), "CRATE_OPENING")
			T.expectEqual(Rules.analyticsKey(false, false, true), "SHOP_DETAIL")
			T.expectEqual(Rules.analyticsKey(false, false, false), "SHOP")
		end)
	end)

	T.describe("ShopScreenRules.snapRow (#730)", function()
		-- Rangées de 96 px tous les 105 ; 41 cartes = 9 rangées, 2 visibles : défilement de 0 à 7 x 105 = 735
		local PITCH, MAX = 105, 735

		T.it(
			"un cran de molette plus court qu'une rangée avance d'une rangée entière, dans les deux sens",
			function()
				T.expectEqual(Rules.snapRow(50, 0, PITCH, MAX), 105)
				T.expectEqual(Rules.snapRow(155, 105, PITCH, MAX), 210)
				T.expectEqual(Rules.snapRow(160, 210, PITCH, MAX), 105)
				T.expectEqual(Rules.snapRow(10, 105, PITCH, MAX), 0)
			end
		)

		T.it("un cran plus long qu'une rangée (720p : rangée de 70 px) n'en saute pas deux", function()
			T.expectEqual(Rules.snapRow(100, 0, 70, 490), 70)
			T.expectEqual(Rules.snapRow(40, 140, 70, 490), 70)
		end)

		T.it("un défilement long se cale sur la rangée la plus proche, jamais au milieu", function()
			T.expectEqual(Rules.snapRow(500, 0, PITCH, MAX), 525)
			T.expectEqual(Rules.snapRow(500, 735, PITCH, MAX), 525)
			T.expectEqual(Rules.snapRow(440, 735, PITCH, MAX), 420)
			for y = 0, MAX, 7 do
				T.expectEqual(Rules.snapRow(y, 0, PITCH, MAX) % PITCH, 0, "position " .. y)
				T.expectEqual(Rules.snapRow(y, MAX, PITCH, MAX) % PITCH, 0, "position " .. y)
			end
		end)

		T.it("déjà calé : reste ; bornes : première et dernière rangée", function()
			T.expectEqual(Rules.snapRow(420, 420, PITCH, MAX), 420)
			T.expectEqual(Rules.snapRow(420.3, 420, PITCH, MAX), 420)
			T.expectEqual(Rules.snapRow(0, 0, PITCH, MAX), 0)
			T.expectEqual(Rules.snapRow(735, 630, PITCH, MAX), 735)
			T.expectEqual(Rules.snapRow(-20, 105, PITCH, MAX), 0)
			T.expectEqual(Rules.snapRow(900, 630, PITCH, MAX), 735)
			-- 47 cartes = 10 rangées : dernière position 8 x 105
			T.expectEqual(Rules.snapRow(800, 735, PITCH, 840), 840)
			T.expectEqual(Rules.snapRow(30, 0, PITCH, 0), 0, "grille sans défilement")
		end)
	end)

	T.describe("ShopScreenRules roulette", function()
		T.it("remplit chaque place sauf celle du gagnant, avec les skins de la caisse", function()
			local seed = 0
			local strip = Rules.rouletteStrip({ "a", "b", "c" }, { 70, 20, 10 }, function()
				seed = (seed + 0.37) % 1
				return seed
			end)
			for slot = 1, Rules.ROULETTE_COUNT do
				if slot == Rules.ROULETTE_WINNER then
					T.expectEqual(strip[slot], nil, "place du gagnant laissée au serveur")
				else
					local skin = strip[slot]
					T.expectEqual(skin == "a" or skin == "b" or skin == "c", true)
				end
			end
		end)
		T.it("suit les poids : un tirage à 0 donne le premier skin, juste sous 1 le dernier", function()
			local zero = Rules.rouletteStrip({ "a", "b" }, { 50, 50 }, function()
				return 0
			end)
			T.expectEqual(zero[1], "a")
			local top = Rules.rouletteStrip({ "a", "b" }, { 50, 50 }, function()
				return 0.999
			end)
			T.expectEqual(top[1], "b")
		end)
		T.it("arrête la carte gagnante sous le repère, décalage borné", function()
			local pitch, width = 217, 205
			local centred = Rules.rouletteDistance(pitch, width, 0)
			T.expectEqual(centred, (Rules.ROULETTE_WINNER - 1 - Rules.ROULETTE_LEAD) * pitch)
			T.expectEqual(Rules.rouletteDistance(pitch, width, 5), centred + Rules.ROULETTE_JITTER * width)
		end)
		T.it("part de 0, ralentit et s'arrête à la distance au bout du défilement", function()
			local d = 1000
			T.expectEqual(Rules.rouletteOffset(0, d), 0)
			T.expectEqual(Rules.rouletteOffset(Rules.ROULETTE_ROLL, d), d)
			T.expectEqual(Rules.rouletteOffset(Rules.ROULETTE_ROLL + 1, d), d)
			local half = Rules.rouletteOffset(Rules.ROULETTE_ROLL / 2, d)
			T.expectEqual(half > d / 2, true, "plus de la moitié parcourue à mi-temps : ralentissement")
		end)
		T.it("couvre la moitié d'un écran 32:9 de chaque côté du repère, au départ comme à l'arrêt", function()
			-- Cotes de ShopRoulette : cartes de 408 px tous les 424
			local left, right = Rules.rouletteReach(424, 408)
			T.expectEqual(left >= 1920, true, "départ : pas de vide à gauche (" .. left .. ")")
			T.expectEqual(right >= 1920, true, "arrêt décalé au plus : pas de vide à droite (" .. right .. ")")
		end)
		T.it("garde la carte gagnante dans la bande, avec des cartes après elle", function()
			T.expectEqual(Rules.ROULETTE_WINNER > Rules.ROULETTE_LEAD + 1, true)
			T.expectEqual(Rules.ROULETTE_WINNER < Rules.ROULETTE_COUNT, true)
		end)
		T.it("dure 4 s (5 s au plus) jusqu'au résultat, anneau à l'arrêt visible de la bande", function()
			-- Cotes de ShopRoulette (cartes de 408 px tous les 424), gagnant centré et décalé au plus
			for _, jitter in { 0, -1, 1 } do
				local d = Rules.rouletteDistance(424, 408, jitter)
				local settle = Rules.rouletteSettle(d)
				local total = settle + Rules.ROULETTE_HOLD
				T.expectEqual(math.abs(total - 4) <= 0.05, true, "total " .. total)
				T.expectEqual(total <= 5, true)
				T.expectEqual(d - Rules.rouletteOffset(settle, d) <= Rules.ROULETTE_SETTLE_PX + 1e-6, true, "immobile")
				T.expectEqual(
					d - Rules.rouletteOffset(settle - 0.1, d) > Rules.ROULETTE_SETTLE_PX,
					true,
					"bouge encore"
				)
				T.expectEqual(Rules.rouletteDone(total - 0.01, d), false)
				T.expectEqual(Rules.rouletteDone(total, d), true)
			end
		end)
		T.it(
			"allonge l'approche du gagnant : la dernière carte prend au moins 1,5 s, le départ reste rapide",
			function()
				-- Temps où il reste moins d'une carte, puis où 90 % de la course sont faits (ordre 4 sur 2,6 s : 0,9 s et
				-- 1,1 s, arrêt jugé trop rapide par l'utilisateur)
				local pitch = 424
				local d = Rules.rouletteDistance(pitch, 408, 0)
				local settle = Rules.rouletteSettle(d)
				local lastCard, ninety = nil, nil
				for step = 0, math.floor(settle * 100) do
					local t = step / 100
					local offset = Rules.rouletteOffset(t, d)
					if not ninety and offset >= 0.9 * d then
						ninety = t
					end
					if not lastCard and d - offset <= pitch then
						lastCard = t
					end
				end
				T.expectEqual(settle - (lastCard or settle) >= 1.5, true, "dernière carte")
				T.expectEqual((ninety or settle) <= 1.6, true, "90 % de la course en 1,6 s au plus")
			end
		)
	end)

	T.describe("ShopScreenRules.hasAccentedCapital", function()
		T.it("repère une capitale accentuée, pas les autres noms", function()
			T.expectEqual(Rules.hasAccentedCapital("ÉPURE"), true)
			T.expectEqual(Rules.hasAccentedCapital("DAMASSÉ"), true)
			T.expectEqual(Rules.hasAccentedCapital("ORAGE"), false)
			T.expectEqual(Rules.hasAccentedCapital("PAN !"), false)
		end)
	end)

	T.describe("ShopScreenRules.result", function()
		T.it("nouveau : pastille jaune NOUVEAU et ÉQUIPER", function()
			local r = Rules.result(true, 0, "0")
			T.expectEqual(r.badge, "NOUVEAU")
			T.expectEqual(r.signal, true)
			T.expectEqual(r.equip, true)
		end)
		T.it("doublon acheté : remboursement écrit, VOIR L'INVENTAIRE", function()
			local r = Rules.result(false, 4000, "4 000")
			T.expectEqual(r.badge, "DOUBLON")
			T.expectEqual(r.signal, false)
			T.expectEqual(r.equip, false)
			T.expectEqual(r.line, "Tu l'avais déjà · +{amount} $ remboursés")
			T.expectEqual(r.lineArgs and r.lineArgs.amount, "4 000")
		end)
		T.it("doublon de l'ouverture de test : rien de remboursé", function()
			T.expectEqual(Rules.result(false, 0, "0").line, "Tu l'avais déjà, il reste dans ton inventaire")
		end)
		T.it("achat rejoué au verdict inconnu (#400) : ni NOUVEAU ni DOUBLON", function()
			local r = Rules.result(nil, 0, "0")
			T.expectEqual(r.badge, "ACHAT ÉCRIT")
			T.expectEqual(r.equip, false)
		end)
	end)
end
