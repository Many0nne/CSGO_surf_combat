-- Ouverture de la refonte (#772, étape 7) : bande de 40 cartes, gagnant en 35e, autres cartes selon les vraies chances,
-- arrêt à ± 0,35 carte, Quint Out sur 5,2 s, huit cadres recyclés, étiquette du résultat.
return function(T, Loader)
	local loader = Loader.new({})
	local Rules = loader:require("src/client/ui/CrateReelRules")
	local InventoryRules = loader:require("src/shared/InventoryRules")
	local ShopCatalog = loader:require("src/shared/ShopCatalog")
	local crate = ShopCatalog.crate("crate.awp.serie1") :: any

	-- Cette méthode permet de fabriquer un générateur pseudo-aléatoire reproductible lorsqu'un test tire beaucoup de
	-- bandes (congruence linéaire, valeurs dans [0, 1)).
	local function seeded(seed: number): () -> number
		local state = seed
		return function()
			state = (state * 1103515245 + 12345) % 2147483648
			return state / 2147483648
		end
	end

	T.describe("CrateReelRules : bande", function()
		T.it("40 cartes, le gagnant du serveur au 35e rang, les autres dans la caisse", function()
			local rows = ShopCatalog.contents(crate, InventoryRules.ITEMS)
			local inCrate = {}
			for _, row in rows do
				inCrate[row.skin] = true
			end
			local strip = Rules.strip(crate, InventoryRules.ITEMS, "skin.awp.trempe", seeded(7))
			T.expectEqual(#strip, 40)
			T.expectEqual(strip[35], "skin.awp.trempe")
			for _, skin in strip do
				T.expect(inCrate[skin], "skin hors de la caisse : " .. tostring(skin))
			end
		end)

		T.it("les 39 autres cartes suivent les chances de la caisse (72 / 20 / 6 / 2 %)", function()
			local rarityOf = {}
			for _, row in ShopCatalog.contents(crate, InventoryRules.ITEMS) do
				rarityOf[row.skin] = row.rarity.id
			end
			local counts = { common = 0, rare = 0, exceptional = 0, legendary = 0 }
			local random = seeded(42)
			local total = 0
			for _ = 1, 400 do
				local strip = Rules.strip(crate, InventoryRules.ITEMS, "skin.awp.trempe", random)
				for index, skin in strip do
					if index ~= 35 then
						counts[rarityOf[skin]] += 1
						total += 1
					end
				end
			end
			T.expectNear(counts.common / total, 0.72, 0.02)
			T.expectNear(counts.rare / total, 0.20, 0.02)
			T.expectNear(counts.exceptional / total, 0.06, 0.01)
			T.expectNear(counts.legendary / total, 0.02, 0.006)
		end)
	end)

	T.describe("CrateReelRules : mouvement", function()
		T.it("arrêt à ± 0,35 carte du gagnant, jamais sur une voisine", function()
			T.expectNear(Rules.stopAt(0), 34.65)
			T.expectNear(Rules.stopAt(0.5), 35)
			T.expectNear(Rules.stopAt(0.9999), 35.35, 0.001)
			T.expectNear(Rules.stopAt(2), 35.35)
			local random = seeded(3)
			for _ = 1, 200 do
				local stop = Rules.stopAt(random())
				T.expect(math.abs(stop - 35) <= 0.35 + 1e-9, "arrêt hors de ± 0,35 : " .. stop)
				-- Le repère reste sur la carte gagnante (220 px sur un pas de 232)
				local left = Rules.cardX(35, stop)
				T.expect(left < 640 and left + 220 > 640, "repère hors du gagnant")
			end
		end)

		T.it("Quint Out sur 5,2 s : départ rapide, arrivée douce, arrêt exact", function()
			T.expectEqual(Rules.progress(0), 0)
			T.expectEqual(Rules.progress(5.2), 1)
			T.expectEqual(Rules.progress(9), 1)
			T.expectNear(Rules.progress(2.6), 1 - 0.5 ^ 5)
			T.expectEqual(Rules.position(0, 35.2), 3)
			T.expectNear(Rules.position(5.2, 35.2), 35.2)
		end)

		T.it("carte centrée sur le repère, huit cadres pour huit cartes consécutives", function()
			T.expectEqual(Rules.cardX(35, 35), 530)
			T.expectEqual(Rules.cardX(36, 35), 762)
			local slots = {}
			for _, index in Rules.visible(20.4) do
				slots[Rules.slotOf(index)] = true
			end
			local count = 0
			for _ in slots do
				count += 1
			end
			T.expectEqual(count, 8)
			-- Toute carte visible sur les 1280 px est posée
			for _, at in { 3, 12.7, 34.65, 35.35 } do
				local posed = {}
				for _, index in Rules.visible(at) do
					posed[index] = true
				end
				for index = 1, 40 do
					local x = Rules.cardX(index, at)
					if x + 220 > 0 and x < 1280 then
						T.expect(posed[index], "carte " .. index .. " visible mais non posée à " .. at)
					end
				end
			end
		end)
	end)

	T.describe("CrateReelRules : résultat", function()
		T.it("nouveau skin, déjà possédé, ou neutre pour un achat rejoué (#400)", function()
			T.expectEqual(Rules.verdict(true), "new")
			T.expectEqual(Rules.verdict(false), "owned")
			T.expectEqual(Rules.verdict(nil), "neutral")
		end)
	end)
end
