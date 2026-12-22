-- Catalogue du shop (#347, #424, #730) : saisons, caisses, contenu (un skin par ligne) lu dans le catalogue des items,
-- tirage, chances, rangement dans la vitrine.
return function(T, Loader)
	local Shop = Loader.new({}):require("src/shared/ShopCatalog")
	local Inventory = Loader.new({}):require("src/shared/InventoryRules")

	local BASIC = "crate.season1.basic"
	local PREMIUM = "crate.season1.premium"

	-- Rareté de chaque skin relevée avant la saison 1 (#730, caisses par arme et réserve) : les remboursements de
	-- doublons en dépendent, elle ne doit jamais changer
	local RARITY_BEFORE = {
		["skin.awp.balise"] = "exceptional",
		["skin.awp.trempe"] = "legendary",
		["skin.awp.ciselure"] = "legendary",
		["skin.awp.pan"] = "exceptional",
		["skin.awp.orage"] = "rare",
		["skin.awp.circuit"] = "rare",
		["skin.awp.maquis"] = "common",
		["skin.awp.mue"] = "rare",
		["skin.awp.remorqueur"] = "exceptional",
		["skin.awp.logogramme"] = "common",
		["skin.awp.epure"] = "common",
		["skin.awp.tartan"] = "common",
		["skin.awp.banche"] = "common",
		["skin.awp.parquet"] = "common",
		["skin.awp.cannage"] = "common",
		["skin.awp.tole"] = "common",
		["skin.awp.capiton"] = "rare",
		["skin.awp.vitrail"] = "rare",
		["skin.awp.laque"] = "rare",
		["skin.awp.velours"] = "exceptional",
		["skin.awp.requiem"] = "exceptional",
		["skin.awp.ardoise"] = "common",
		["skin.awp.irezumi"] = "exceptional",
		["skin.awp.mosaique"] = "legendary",
		["skin.m9bayonet.couchant"] = "legendary",
		["skin.m9bayonet.releve"] = "rare",
		["skin.m9bayonet.recuit"] = "exceptional",
		["skin.m9bayonet.email"] = "exceptional",
		["skin.m9bayonet.patrouille"] = "rare",
		["skin.m9bayonet.artdeco"] = "common",
		["skin.m9bayonet.hote"] = "rare",
		["skin.m9bayonet.sphinx"] = "rare",
		["skin.m9bayonet.leurre"] = "common",
		["skin.m9bayonet.chantier"] = "common",
		["skin.m9bayonet.topo"] = "common",
		["skin.m9bayonet.ceramique"] = "common",
		["skin.m9bayonet.guilloche"] = "rare",
		["skin.m9bayonet.piedpoule"] = "common",
		["skin.m9bayonet.tomette"] = "common",
		["skin.m9bayonet.azulejo"] = "common",
		["skin.m9bayonet.nacre"] = "rare",
		["skin.m9bayonet.damasse"] = "rare",
		["skin.m9bayonet.domino"] = "rare",
		["skin.m9bayonet.chinoiserie"] = "exceptional",
		["skin.m9bayonet.tapisserie"] = "exceptional",
		["skin.m9bayonet.cordoue"] = "legendary",
		["skin.m9bayonet.zone"] = "legendary",
	}

	-- Cette méthode permet de lister les noms d'une suite de lignes du contenu lorsqu'un test compare un ordre.
	local function names(rows): string
		local list = {}
		for _, row in rows do
			table.insert(list, row.name)
		end
		return table.concat(list, ",")
	end

	-- Cette méthode permet de compter les lignes du contenu par rareté et par arme (« common/AWP ») lorsqu'un test
	-- vérifie une composition.
	local function census(rows): { [string]: number }
		local counts = {}
		for _, row in rows do
			counts[row.rarity.id] = (counts[row.rarity.id] or 0) + 1
			local key = row.rarity.id .. "/" .. row.weapon
			counts[key] = (counts[key] or 0) + 1
		end
		return counts
	end

	-- Cette méthode permet de tirer une caisse du catalogue à un roll donné lorsqu'un test vérifie une borne (« rareté:id »).
	local function at(crateId: string, roll: number): string
		local row, skinId = Shop.draw(Shop.crate(crateId), Inventory.ITEMS, roll)
		return row.rarity.id .. ":" .. skinId
	end

	T.describe("ShopCatalog : catalogue", function()
		T.it("raretés : chances premium 72 / 20 / 6 / 2 (#554), remboursements 20 / 40 / 70 / 100", function()
			local total, ids, chances, refunds = 0, {}, {}, {}
			for _, rarity in Shop.RARITIES do
				total += rarity.chance
				table.insert(ids, rarity.id)
				table.insert(chances, rarity.chance)
				table.insert(refunds, rarity.refund)
			end
			T.expectNear(total, 100)
			T.expectEqual(table.concat(ids, ","), "common,rare,exceptional,legendary")
			T.expectEqual(table.concat(chances, ","), "72,20,6,2")
			T.expectEqual(table.concat(refunds, ","), "20,40,70,100")
			T.expectEqual(Shop.RARITIES[4].label, "LÉGENDAIRE")
		end)

		T.it(
			"une caisse de skins par gamme en vente : basique puis premium, toutes deux de la saison 1 (#730)",
			function()
				local ids = {}
				for _, crate in Shop.CRATES do
					table.insert(ids, crate.id)
				end
				T.expectEqual(table.concat(ids, ","), BASIC .. "," .. PREMIUM)
				local basic, premium = Shop.crate(BASIC), Shop.crate(PREMIUM)
				T.expectEqual(basic.range, "basic")
				T.expectEqual(basic.price, Shop.BASIC_PRICE)
				T.expectEqual(premium.range, "premium")
				T.expectEqual(premium.price, Shop.PREMIUM_PRICE)
				T.expectEqual(basic.season, "season1")
				T.expectEqual(premium.season, "season1")
				T.expectEqual(basic.name, "SAISON 1")
				T.expectEqual(premium.name, "SAISON 1")
				T.expect(table.concat(basic.stripe, ",") ~= table.concat(premium.stripe, ","), "bandes distinctes")
				T.expectEqual(Shop.crate("crate.awp.serie1"), nil, "anciennes caisses par arme retirées")
				T.expectEqual(Shop.crate("crate.m9.serie2"), nil, "anciennes caisses par arme retirées")
			end
		)

		T.it("chances par rareté de chaque caisse : total 100, basique 80 / 17 / 3 sans légendaire", function()
			for _, crate in Shop.CRATES do
				local total = 0
				for rarityId, chance in Shop.odds(crate) do
					T.expect(Shop.rarity(rarityId) ~= nil, crate.id .. " : rareté " .. rarityId)
					total += chance
				end
				T.expectNear(total, 100, 1e-9, crate.id)
			end
			local basic, premium = Shop.odds(Shop.crate(BASIC)), Shop.odds(Shop.crate(PREMIUM))
			T.expectEqual(basic.common, 80)
			T.expectEqual(basic.rare, 17)
			T.expectEqual(basic.exceptional, 3)
			T.expectEqual(basic.legendary, nil)
			for _, rarity in Shop.RARITIES do
				T.expectEqual(premium[rarity.id], rarity.chance, "premium : " .. rarity.id)
			end
		end)

		T.it("composition premium : 47 skins, 17 / 14 / 10 / 6, AWP et M9 mêlées", function()
			local rows = Shop.contents(Shop.crate(PREMIUM), Inventory.ITEMS)
			local c = census(rows)
			T.expectEqual(#rows, 47)
			T.expectEqual(c.common, 17)
			T.expectEqual(c.rare, 14)
			T.expectEqual(c.exceptional, 10)
			T.expectEqual(c.legendary, 6)
			T.expectEqual(c["common/AWP"], 9)
			T.expectEqual(c["common/M9"], 8)
			T.expectEqual(c["rare/AWP"], 6)
			T.expectEqual(c["rare/M9"], 8)
			T.expectEqual(c["exceptional/AWP"], 6)
			T.expectEqual(c["exceptional/M9"], 4)
			T.expectEqual(c["legendary/AWP"], 3)
			T.expectEqual(c["legendary/M9"], 3)
		end)

		T.it("composition basique : les communs, rares et exceptionnels de la premium, aucun légendaire", function()
			local basic = Shop.contents(Shop.crate(BASIC), Inventory.ITEMS)
			local c = census(basic)
			T.expectEqual(#basic, 41)
			T.expectEqual(c.common, 17)
			T.expectEqual(c.rare, 14)
			T.expectEqual(c.exceptional, 10)
			T.expectEqual(c.legendary, nil, "aucun légendaire en basique")
			local premium = {}
			for _, row in Shop.contents(Shop.crate(PREMIUM), Inventory.ITEMS) do
				premium[row.skin] = row.rarity.id
			end
			for _, row in basic do
				T.expectEqual(premium[row.skin], row.rarity.id, row.skin)
			end
		end)

		T.it("chaque skin de la saison est un skin connu de son arme, une seule fois", function()
			for _, crate in Shop.CRATES do
				local seen = {}
				for _, row in Shop.contents(crate, Inventory.ITEMS) do
					T.expectEqual(seen[row.skin], nil, crate.id .. " : " .. row.skin .. " en double")
					seen[row.skin] = true
					local item = Inventory.item(row.skin)
					T.expect(item ~= nil and item.type == "skin", row.skin)
					T.expectEqual(row.viewmodel, Inventory.item(item.weapon).tool, row.skin)
				end
			end
		end)

		-- Un skin n'est que dans une saison, une caisse d'arme ou la réserve : sinon rarityOf pourrait contredire la caisse
		-- qui l'affiche
		T.it("chaque apparence listée existe et n'est qu'une fois en saison, en caisse ou en réserve", function()
			local seen = {}
			local known = {}
			for _, rarity in Shop.RARITIES do
				known[rarity.id] = true
			end
			local function visit(where, weapon, contents, kind)
				local listed = 0
				for rarityId, appearances in contents do
					T.expect(known[rarityId] == true, where .. " : rareté " .. rarityId)
					for _, appearance in appearances do
						local key = (kind or "skin") .. "/" .. weapon .. "/" .. appearance
						T.expectEqual(seen[key], nil, where .. " : " .. key .. " déjà ailleurs")
						seen[key] = where
						listed += 1
					end
				end
				local probe = {
					id = where,
					name = "",
					weapon = weapon,
					stripe = { 0, 0, 0 },
					price = 1,
					contents = contents,
					kind = kind,
				}
				T.expectEqual(#Shop.contents(probe, Inventory.ITEMS), listed, where .. " : apparence inconnue")
			end
			for _, season in Shop.SEASONS do
				for _, weapon in season.weapons do
					visit(season.id .. " " .. weapon, weapon, season.skins[weapon] or {})
				end
				for weapon in season.skins do
					T.expect(
						table.find(season.weapons, weapon) ~= nil,
						season.id .. " : " .. weapon .. " hors `weapons`"
					)
				end
			end
			for _, list in { Shop.CRATES, Shop.OFF_SALE } do
				for _, crate in list do
					if crate.contents then
						visit(crate.id, crate.weapon, crate.contents, crate.kind)
					end
				end
			end
			for weapon, contents in Shop.RESERVE do
				visit("réserve " .. weapon, weapon, contents)
			end
		end)

		T.it("tous les skins du jeu sont dans une saison ou en réserve", function()
			for _, item in Inventory.ITEMS do
				if item.type == "skin" then
					T.expect(Shop.rarityOf(item) ~= nil, item.id .. " ni en saison ni en réserve")
				end
			end
		end)

		T.it("la saison 1 reprend tous les skins d'avant, caisses par arme et réserve (#730)", function()
			local premium = {}
			for _, row in Shop.contents(Shop.crate(PREMIUM), Inventory.ITEMS) do
				premium[row.skin] = true
			end
			for id in RARITY_BEFORE do
				T.expect(premium[id], id .. " absent de la caisse premium")
			end
		end)

		T.it("COUCHANT du karambit (#827) : légendaire en réserve, dans aucune caisse, admin seulement", function()
			local id = "skin.karambit.couchant"
			local item = assert(Inventory.item(id), id .. " absent du catalogue")
			T.expectEqual(item.name, "COUCHANT")
			T.expectEqual(assert(Shop.rarityOf(item)).id, "legendary")
			T.expect(table.find(Shop.RESERVE["weapon.karambit"].legendary, "couchant") ~= nil, "pas en réserve")
			for _, list in { Shop.CRATES, Shop.OFF_SALE } do
				for _, crate in list do
					for _, row in Shop.contents(crate, Inventory.ITEMS) do
						T.expect(row.skin ~= id, id .. " dans la caisse " .. crate.id)
					end
				end
			end
			T.expectEqual(Inventory.resolve(nil, false)[id], nil, "un joueur normal le possède")
			T.expectEqual(Inventory.resolve(nil, true)[id], true, "l'admin ne le possède pas")
		end)

		-- Caisse d'effets retirée de la vente (18/11/2026) : ni en vitrine, ni achetable (`crate` sert l'achat serveur)
		T.it("caisses hors vente : absentes de la vitrine et introuvables à l'achat", function()
			T.expect(#Shop.OFF_SALE > 0, "aucune caisse hors vente")
			for _, crate in Shop.OFF_SALE do
				T.expectEqual(Shop.crate(crate.id), nil, crate.id .. " encore achetable")
			end
			for _, crate in Shop.CRATES do
				T.expectEqual(Shop.isEffectCrate(crate), false, crate.id)
			end
		end)

		T.it(
			"caisse d'effets (#566, #567) : ÉCLAIR, BALISE, PAN ! et CIRCUIT, tous les effets du jeu, pochoir FX",
			function()
				local crate
				for _, c in Shop.OFF_SALE do
					crate = if c.id == "crate.fx.serie1" then c else crate
				end
				T.expectEqual(Shop.isEffectCrate(crate), true)
				T.expectEqual(Shop.isEffectCrate(Shop.crate(PREMIUM)), false)
				local rows = Shop.contents(crate, Inventory.ITEMS)
				T.expectEqual(names(rows), "ÉCLAIR,BALISE,PAN !,CIRCUIT")
				T.expectEqual(rows[1].skin, "effect.eclair")
				T.expectEqual(rows[1].rarity.id, "rare")
				T.expectEqual(rows[2].rarity.id, "rare")
				T.expectEqual(rows[3].rarity.id, "exceptional")
				T.expectEqual(rows[3].weapon, "FX")
				T.expectEqual(rows[3].viewmodel, "AWP")
				for _, item in Inventory.ITEMS do
					if item.type == "effect" then
						T.expect(Shop.rarityOf(item) ~= nil, item.id .. " sans rareté")
						local listed = false
						for _, row in rows do
							listed = listed or row.skin == item.id
						end
						T.expect(listed, item.id .. " absent de la caisse d'effets")
					end
				end
				T.expectEqual(Shop.stencil(crate), "S1-FX")
				T.expectEqual(select(2, Shop.subtitle(crate, Inventory.ITEMS)).n, 4)
				-- Chances sans `odds` : celles de RARITIES, rares 20 / 26, exceptionnels 6 / 26
				local odds = Shop.rarityChances(rows)
				T.expectEqual(#odds, 2)
				T.expectEqual(odds[1].hundredths + odds[2].hundredths, 10000)
				T.expectEqual(odds[1].hundredths, 7692)
				-- PAN ! reste un skin exceptionnel de la saison 1 : la caisse d'effets ne change pas sa rareté
				T.expectEqual(Shop.rarityOf(Inventory.item("skin.awp.pan")).id, "exceptional")
				T.expectEqual(Shop.rarityOf(Inventory.item("skin.awp.trempe")).id, "legendary")
			end
		)

		T.it("trouve une caisse et une saison par leur id", function()
			T.expectEqual(Shop.crate(PREMIUM).range, "premium")
			T.expectEqual(Shop.crate(BASIC).range, "basic")
			T.expectEqual(Shop.crate("crate.inconnue"), nil)
			T.expectEqual(Shop.season("season1").name, "SAISON 1")
			T.expectEqual(Shop.season("season1").number, 1)
			T.expectEqual(Shop.season("inconnue"), nil)
			T.expectEqual(Shop.season(nil), nil)
		end)
	end)

	T.describe("ShopCatalog.contents", function()
		T.it("un skin par ligne, par rareté, puis par arme (AWP puis M9), puis dans l'ordre de la saison", function()
			local rows = Shop.contents(Shop.crate(PREMIUM), Inventory.ITEMS)
			T.expectEqual(
				names(rows),
				table.concat({
					"MAQUIS,ÉPURE,TARTAN,BANCHE,ARDOISE,PARQUET,CANNAGE,TÔLE LARMÉE,LOGOGRAMME",
					"ART DÉCO,LEURRE,CHANTIER,CÉRAMIQUE,TOPO,AZULEJO,PIED-DE-POULE,TOMETTE",
					"MUE,ORAGE,CIRCUIT,CAPITON,VITRAIL,LAQUE",
					"PATROUILLE,RELEVÉ,GUILLOCHÉ,DAMASSÉ,DOMINO,NACRE,SPHINX,HÔTE",
					"BALISE,PAN !,IREZUMI,MARQUETERIE,REMORQUEUR,REQUIEM",
					"ÉMAIL,RECUIT,CHINOISERIE,TAPISSERIE",
					"TREMPE,CISELURE,MOSAÏQUE",
					"COUCHANT,CUIR DE CORDOUE,ZONE",
				}, ",")
			)
			T.expectEqual(rows[1].skin, "skin.awp.maquis")
			T.expectEqual(rows[1].weapon, "AWP")
			T.expectEqual(rows[1].viewmodel, "AWP")
			T.expectEqual(rows[1].chance, 72)
			T.expectEqual(rows[10].skin, "skin.m9bayonet.artdeco")
			T.expectEqual(rows[10].weapon, "M9")
			T.expectEqual(rows[10].viewmodel, "M9Bayonet")
			T.expectEqual(rows[47].skin, "skin.m9bayonet.zone")
			T.expectEqual(rows[47].rarity.label, "LÉGENDAIRE")
			local basic = Shop.contents(Shop.crate(BASIC), Inventory.ITEMS)
			T.expectEqual(basic[1].chance, 80)
			T.expectEqual(basic[41].skin, "skin.m9bayonet.tapisserie")
		end)

		T.it("omet un skin qui n'existe pas", function()
			local crate = {
				id = "x",
				name = "X",
				weapon = "weapon.awp",
				stripe = { 0, 0, 0 },
				price = 1,
				contents = { common = { "absent", "balise" } },
			}
			T.expectEqual(names(Shop.contents(crate, Inventory.ITEMS)), "BALISE")
		end)

		T.it("une saison inconnue ou sans skins ne donne rien", function()
			local crate = { id = "x", name = "X", season = "inconnue", stripe = { 0, 0, 0 }, price = 1 }
			T.expectEqual(#Shop.contents(crate, Inventory.ITEMS), 0)
			local row, skinId = Shop.draw(crate, Inventory.ITEMS, 50)
			T.expectEqual(row, nil)
			T.expectEqual(skinId, nil)
		end)

		T.it("nomme une arme hors table comme le pochoir (#455)", function()
			local crate = {
				id = "crate.ak.neon",
				name = "AK · NEON",
				weapon = "weapon.ak47",
				stripe = { 0, 0, 0 },
				price = 1,
				contents = { common = { "neon" } },
			}
			local items = { { id = "skin.ak.neon", type = "skin", appearance = "neon", weapon = "weapon.ak47" } }
			local rows = Shop.contents(crate, items)
			T.expectEqual(rows[1].weapon, "AK47")
			T.expectEqual(Shop.stencil(crate), "NN-" .. rows[1].weapon)
		end)

		T.it("compose la ligne sous le nom", function()
			local template, args = Shop.subtitle(Shop.crate(PREMIUM), Inventory.ITEMS)
			T.expectEqual(template, "CAISSE  ·  {n} SKINS  ·  UN PAR OUVERTURE")
			T.expectEqual(args.n, 47)
			T.expectEqual(select(2, Shop.subtitle(Shop.crate(BASIC), Inventory.ITEMS)).n, 41)
		end)
	end)

	T.describe("ShopCatalog.draw (#332, #424, #730)", function()
		T.it("premium : rareté 72 / 20 / 6 / 2, puis un skin de la saison à parts égales", function()
			-- Communs : 72 / 17 = 4,235 % chacun ; rares 20 / 14 = 1,429 % ; exceptionnels 0,6 % ; légendaires 1 / 3 %
			T.expectEqual(at(PREMIUM, 0), "common:skin.awp.maquis")
			T.expectEqual(at(PREMIUM, 4.23), "common:skin.awp.maquis")
			T.expectEqual(at(PREMIUM, 4.24), "common:skin.awp.epure")
			T.expectEqual(at(PREMIUM, 38.2), "common:skin.m9bayonet.artdeco")
			T.expectEqual(at(PREMIUM, 71.99), "common:skin.m9bayonet.tomette")
			T.expectEqual(at(PREMIUM, 72.01), "rare:skin.awp.mue")
			T.expectEqual(at(PREMIUM, 91.99), "rare:skin.m9bayonet.hote")
			T.expectEqual(at(PREMIUM, 92.01), "exceptional:skin.awp.balise")
			T.expectEqual(at(PREMIUM, 95.7), "exceptional:skin.m9bayonet.email")
			T.expectEqual(at(PREMIUM, 97.99), "exceptional:skin.m9bayonet.tapisserie")
			T.expectEqual(at(PREMIUM, 98.01), "legendary:skin.awp.trempe")
			T.expectEqual(at(PREMIUM, 98.33), "legendary:skin.awp.trempe")
			T.expectEqual(at(PREMIUM, 98.34), "legendary:skin.awp.ciselure")
			T.expectEqual(at(PREMIUM, 99.01), "legendary:skin.m9bayonet.couchant")
			T.expectEqual(at(PREMIUM, 99.999), "legendary:skin.m9bayonet.zone")
		end)

		T.it("basique : rareté 80 / 17 / 3, jamais de légendaire, même au roll le plus haut", function()
			-- Communs : 80 / 17 = 4,706 % ; rares 17 / 14 = 1,214 % ; exceptionnels 3 / 10 = 0,3 %
			T.expectEqual(at(BASIC, 0), "common:skin.awp.maquis")
			T.expectEqual(at(BASIC, 4.7), "common:skin.awp.maquis")
			T.expectEqual(at(BASIC, 4.71), "common:skin.awp.epure")
			T.expectEqual(at(BASIC, 79.99), "common:skin.m9bayonet.tomette")
			T.expectEqual(at(BASIC, 80.01), "rare:skin.awp.mue")
			T.expectEqual(at(BASIC, 96.99), "rare:skin.m9bayonet.hote")
			T.expectEqual(at(BASIC, 97.01), "exceptional:skin.awp.balise")
			T.expectEqual(at(BASIC, 99.999), "exceptional:skin.m9bayonet.tapisserie")
			T.expectEqual(at(BASIC, 100), "exceptional:skin.m9bayonet.tapisserie")
			for i = 0, 9999 do
				local row = Shop.draw(Shop.crate(BASIC), Inventory.ITEMS, i / 100)
				T.expect(row.rarity.id ~= "legendary", "légendaire tiré en basique au roll " .. i / 100)
			end
		end)

		T.it("ramène un roll hors bornes ou invalide dans [0, 100)", function()
			local crate = Shop.crate(PREMIUM)
			T.expectEqual(Shop.draw(crate, Inventory.ITEMS, -5).rarity.id, "common")
			T.expectEqual(Shop.draw(crate, Inventory.ITEMS, 100).rarity.id, "legendary")
			T.expectEqual(Shop.draw(crate, Inventory.ITEMS, 1e9).rarity.id, "legendary")
			T.expectEqual(Shop.draw(crate, Inventory.ITEMS, 0 / 0).rarity.id, "common")
		end)

		T.it("suit les chances affichées (à un centième près) sur un balayage régulier du roll", function()
			for _, c in Shop.CRATES do
				local rows = Shop.contents(c, Inventory.ITEMS)
				local hundredths = Shop.chances(rows)
				local counts = {}
				for i = 0, 9999 do
					local _, skinId = Shop.draw(c, Inventory.ITEMS, i / 100)
					counts[skinId] = (counts[skinId] or 0) + 1
				end
				for i, row in rows do
					-- Une chance qui ne tombe pas juste sur un centième (72 / 17 = 4,235 %) est arrondie à 1 centième près
					T.expect(math.abs((counts[row.skin] or 0) - hundredths[i]) <= 1, c.id .. " : " .. row.skin)
				end
			end
		end)

		T.it("suit les chances par rareté sur un balayage régulier du roll", function()
			for _, c in Shop.CRATES do
				local counts = {}
				for i = 0, 9999 do
					local row = Shop.draw(c, Inventory.ITEMS, i / 100)
					counts[row.rarity.id] = (counts[row.rarity.id] or 0) + 1
				end
				for rarityId, chance in Shop.odds(c) do
					T.expect(math.abs((counts[rarityId] or 0) - chance * 100) <= 1, c.id .. " : " .. rarityId)
				end
			end
		end)

		T.it("exclut une rareté sans skin et renormalise les chances restantes", function()
			-- Rare absente : commun 72 / (72 + 6) (92,31 %), exceptionnel 6 / 78
			local partial = {
				id = "x",
				name = "X",
				weapon = "weapon.awp",
				stripe = { 0, 0, 0 },
				price = 1,
				contents = { common = { "balise" }, rare = { "absent" }, exceptional = { "orage" } },
			}
			T.expectEqual(Shop.draw(partial, Inventory.ITEMS, 0).rarity.id, "common")
			T.expectEqual(Shop.draw(partial, Inventory.ITEMS, 92.3).rarity.id, "common")
			T.expectEqual(Shop.draw(partial, Inventory.ITEMS, 92.32).rarity.id, "exceptional")
			T.expectEqual(Shop.draw(partial, Inventory.ITEMS, 99.99).rarity.id, "exceptional")
			-- Même règle pour une caisse de saison dont une rareté n'a aucun skin connu : 80 / (80 + 3)
			local items = {}
			for _, item in Inventory.ITEMS do
				local rarity = Shop.rarityOf(item)
				if not (item.type == "skin" and rarity and rarity.id == "rare") then
					table.insert(items, item)
				end
			end
			local basic = Shop.crate(BASIC)
			T.expectEqual(#Shop.contents(basic, items), 27)
			T.expectEqual(Shop.draw(basic, items, 96.3).rarity.id, "common")
			T.expectEqual(Shop.draw(basic, items, 96.4).rarity.id, "exceptional")
			local odds = Shop.rarityChances(Shop.contents(basic, items))
			T.expectEqual(odds[1].hundredths, 9639)
			T.expectEqual(odds[2].hundredths, 361)
		end)

		T.it("ne tire rien d'une caisse sans aucun skin connu", function()
			local empty = {
				id = "x",
				name = "X",
				weapon = "weapon.awp",
				stripe = { 0, 0, 0 },
				price = 1,
				contents = { common = { "absent" } },
			}
			local row, skinId = Shop.draw(empty, Inventory.ITEMS, 10)
			T.expectEqual(row, nil)
			T.expectEqual(skinId, nil)
		end)
	end)

	T.describe("ShopCatalog.slots", function()
		T.it("range deux caisses au centre de la rangée du haut", function()
			local slots = Shop.slots(2)
			T.expectEqual(#slots, 2)
			T.expectEqual(slots[1].row, 1)
			T.expectEqual(slots[1].column, -0.5)
			T.expectEqual(slots[2].column, 0.5)
		end)

		T.it("répartit à parts égales entre les rangées, celle du haut servie d'abord (#433)", function()
			local function layout(n)
				local per = {}
				for _, s in Shop.slots(n) do
					per[s.row] = (per[s.row] or 0) + 1
				end
				return table.concat(per, "+")
			end
			T.expectEqual(layout(3), "3")
			T.expectEqual(layout(4), "2+2")
			T.expectEqual(layout(5), "3+2")
			T.expectEqual(layout(6), "3+3")
			local slots = Shop.slots(4) -- série 1 en haut, FILM en bas, chacune centrée
			T.expectEqual(slots[2].row, 1)
			T.expectEqual(slots[2].column, 0.5)
			T.expectEqual(slots[3].row, 2)
			T.expectEqual(slots[3].column, -0.5)
			T.expectEqual(slots[4].index, 4)
		end)

		T.it("ne range pas au-delà de la capacité", function()
			T.expectEqual(#Shop.slots(9), Shop.PER_ROW * Shop.ROWS)
			T.expectEqual(#Shop.slots(0), 0)
		end)

		T.it("liste les rangées vides à garnir", function()
			T.expectEqual(table.concat(Shop.emptyRows(2), ","), "2")
			T.expectEqual(table.concat(Shop.emptyRows(4), ","), "")
			T.expectEqual(table.concat(Shop.emptyRows(0), ","), "1,2")
		end)
	end)

	T.describe("ShopCatalog : navigation et prix", function()
		T.it("passe à la caisse voisine en boucle", function()
			T.expectEqual(Shop.cycle(1, 1, 2), 2)
			T.expectEqual(Shop.cycle(2, 1, 2), 1)
			T.expectEqual(Shop.cycle(1, -1, 2), 2)
			T.expectEqual(Shop.cycle(1, 1, 0), 1)
		end)

		T.it("écrit le prix et donne sa monnaie (donc son icône) selon la gamme (#736, #755)", function()
			local premium = Shop.crate(PREMIUM)
			T.expectEqual(Shop.priceLabel(premium), "100")
			T.expectEqual(Shop.currencyOf(premium), "gems")
			local basic = Shop.crate(BASIC)
			T.expectEqual(Shop.priceLabel(basic), "20 000")
			T.expectEqual(Shop.currencyOf(basic), "dollars")
		end)

		T.it(
			"caisse basique payée en dollars, premium en gemmes : seule la premium est un objet aléatoire payant",
			function()
				T.expectEqual(Shop.currencyOf({ range = "basic" }), "dollars")
				T.expectEqual(Shop.currencyOf({ range = "premium" }), "gems")
				T.expectEqual(Shop.currencyOf({}), "gems", "gamme inconnue : la plus prudente")
				T.expectEqual(Shop.isPaidRandom(Shop.crate(BASIC)), false)
				T.expectEqual(Shop.isPaidRandom(Shop.crate(PREMIUM)), true)
				for _, crate in Shop.CRATES do
					T.expect(crate.range == "basic" or crate.range == "premium", "gamme : " .. crate.id)
					T.expect(crate.price > 0 and crate.price == math.floor(crate.price), "prix : " .. crate.id)
				end
			end
		)
	end)

	-- Cette méthode permet de fabriquer des lignes de contenu de raretés distinctes aux chances données lorsqu'un test
	-- vérifie l'arrondi.
	local function rowsWith(chances: { number })
		local rows = {}
		for i, chance in chances do
			table.insert(rows, {
				rarity = { id = "r" .. i, label = "R" .. i, chance = chance, color = { 0, 0, 0 }, refund = 0 },
				name = "",
				skin = "skin." .. i,
				weapon = "",
				viewmodel = "",
			})
		end
		return rows
	end

	-- Cette méthode permet de sommer une liste de nombres lorsqu'un test vérifie un total.
	local function sum(values: { number }): number
		local total = 0
		for _, value in values do
			total += value
		end
		return total
	end

	T.describe("ShopCatalog : achat (#393)", function()
		T.it(
			"doublon remboursé en dollars, part du prix d'une caisse basique quelle que soit la gamme (#736)",
			function()
				T.expectEqual(Shop.BASIC_PRICE, 20000)
				T.expectEqual(Shop.refund("common"), 4000)
				T.expectEqual(Shop.refund("rare"), 8000)
				T.expectEqual(Shop.refund("exceptional"), 14000)
				T.expectEqual(Shop.refund("legendary"), 20000, "100 % : une caisse basique entière")
				T.expectEqual(Shop.refund("inconnue"), 0)
				for _, rarity in Shop.RARITIES do
					T.expect(rarity.refund >= 0 and rarity.refund <= 100, "part en pour cent : " .. rarity.id)
				end
			end
		)

		T.it("chances par skin, total exactement 100 % (un légendaire précis : 2 % / 6 en premium)", function()
			for _, crate in Shop.CRATES do
				T.expectEqual(sum(Shop.chances(Shop.contents(crate, Inventory.ITEMS))), 10000, crate.id)
			end
			local rows = Shop.contents(Shop.crate(PREMIUM), Inventory.ITEMS)
			local premium = Shop.chances(rows)
			T.expectEqual(rows[1].rarity.id, "common")
			T.expect(premium[1] == 423 or premium[1] == 424, "commun : 72 / 17 = 4,24 %")
			T.expect(premium[47] == 33 or premium[47] == 34, "légendaire : 2 / 6 = 0,33 %")
			T.expectEqual(Shop.chanceLabel(33), "0,33 %")
		end)

		T.it("chances par rareté affichées : somme exacte 100 %, celles de la caisse (#730)", function()
			local function odds(crateId: string): string
				local list = {}
				for _, entry in Shop.rarityChances(Shop.contents(Shop.crate(crateId), Inventory.ITEMS)) do
					table.insert(list, entry.rarity.id .. "=" .. entry.hundredths)
				end
				return table.concat(list, ",")
			end
			T.expectEqual(odds(PREMIUM), "common=7200,rare=2000,exceptional=600,legendary=200")
			T.expectEqual(odds(BASIC), "common=8000,rare=1700,exceptional=300")
			T.expectEqual(#Shop.rarityChances({}), 0)
		end)

		T.it("arrondi au plus fort reste : la somme fait toujours 100,0 %", function()
			for _, chances in
				{
					{ 1, 1, 1 },
					{ 2, 1 },
					{ 70, 25 },
					{ 0.3, 0.3, 0.4 },
					{ 1, 2, 3, 4, 5, 6, 7 },
					{ 99.99, 0.005, 0.005 },
					{ 80, 16, 3.2, 0.8 },
				}
			do
				local tenths = Shop.chances(rowsWith(chances))
				T.expectEqual(#tenths, #chances)
				T.expectEqual(sum(tenths), 10000, "somme pour " .. table.concat(chances, "/"))
			end
			-- Tiers : 333,3 x 3 → le reste va à la première ligne (la plus courante)
			T.expectEqual(table.concat(Shop.chances(rowsWith({ 1, 1, 1 })), ","), "3334,3333,3333")
			T.expectEqual(Shop.chanceLabel(3334), "33,34 %")
			T.expectEqual(Shop.chanceLabel(107), "1,07 %")
			T.expectEqual(Shop.chanceLabel(160), "1,6 %")
			T.expectEqual(Shop.chanceLabel(8000), "80 %")
			-- Rareté absente (caisse sans skin rare) : proportions renormalisées comme le tirage
			T.expectEqual(table.concat(Shop.chances(rowsWith({ 70, 5 })), ","), "9333,667")
			T.expectEqual(#Shop.chances({}), 0)
			T.expectEqual(#Shop.chances(rowsWith({ 0, 0 })), 0)
		end)

		T.it(
			"tout obtenu seulement si tous les skins de la caisse sont possédés ; basique sans les légendaires",
			function()
				local premium, basic = Shop.crate(PREMIUM), Shop.crate(BASIC)
				local owned = {}
				for _, row in Shop.contents(premium, Inventory.ITEMS) do
					if row.rarity.id ~= "legendary" then
						owned[row.skin] = true
					end
				end
				T.expectEqual(
					Shop.allOwned(basic, Inventory.ITEMS, owned),
					true,
					"basique : tout sauf les légendaires suffit"
				)
				T.expectEqual(Shop.allOwned(premium, Inventory.ITEMS, owned), false, "premium : légendaires manquants")
				owned["skin.awp.trempe"] = true
				owned["skin.awp.ciselure"] = true
				owned["skin.awp.mosaique"] = true
				owned["skin.m9bayonet.couchant"] = true
				owned["skin.m9bayonet.cordoue"] = true
				T.expectEqual(Shop.allOwned(premium, Inventory.ITEMS, owned), false, "un légendaire manquant")
				owned["skin.m9bayonet.zone"] = true
				T.expectEqual(Shop.allOwned(premium, Inventory.ITEMS, owned), true)
				owned["skin.m9bayonet.hote"] = nil
				T.expectEqual(Shop.allOwned(basic, Inventory.ITEMS, owned), false, "un rare manquant")
				local empty = table.clone(premium)
				empty.season = "inconnue"
				T.expectEqual(Shop.allOwned(empty, Inventory.ITEMS, owned), false, "caisse vide : refusée comme vide")
			end
		)

		T.it("rareté des 47 skins inchangée par la saison 1 (remboursements des doublons)", function()
			local count = 0
			for id, expected in RARITY_BEFORE do
				local item = Inventory.item(id)
				T.expect(item ~= nil, id .. " inconnu")
				local rarity = Shop.rarityOf(item)
				T.expectEqual(rarity and rarity.id, expected, id)
				count += 1
			end
			T.expectEqual(count, 47)
			T.expectEqual(Shop.rarityOf({ weapon = "weapon.m9bayonet", appearance = "orage" }), nil, "autre arme")
			T.expectEqual(Shop.rarityOf(Inventory.item("weapon.awp")), nil, "une arme n'a pas de rareté")
		end)

		T.it("chaque skin d'une caisse a la rareté de sa ligne", function()
			for _, crate in Shop.CRATES do
				for _, row in Shop.contents(crate, Inventory.ITEMS) do
					local rarity = Shop.rarityOf(Inventory.item(row.skin))
					T.expectEqual(rarity and rarity.id, row.rarity.id, row.skin)
				end
			end
		end)
	end)

	T.describe("ShopCatalog : pochoir du couvercle (#434)", function()
		T.it("caisse de saison : numéro de la saison (#730) ; caisse d'arme : série et arme", function()
			T.expectEqual(Shop.stencil(Shop.crate(BASIC)), "S1")
			T.expectEqual(Shop.stencil(Shop.crate(PREMIUM)), "S1")
			T.expectEqual(Shop.stencil({ id = "crate.awp.serie1", weapon = "weapon.awp" }), "S1-AWP")
			T.expectEqual(Shop.stencil({ id = "crate.m9.serie1", weapon = "weapon.m9bayonet" }), "S1-M9")
			T.expectEqual(Shop.stencil({ id = "crate.awp.serie2", weapon = "weapon.awp" }), "S2-AWP")
			T.expectEqual(Shop.stencil({ id = "crate.awp.film", weapon = "weapon.awp" }), "FM-AWP")
			T.expectEqual(Shop.stencil({ id = "crate.m9.film", weapon = "weapon.m9bayonet" }), "FM-M9")
		end)

		-- Les deux gammes d'une saison partagent leur pochoir (« S1 ») : la bande, de la couleur de la monnaie, les distingue
		T.it(
			"chaque caisse du catalogue a un pochoir, et deux caisses au même pochoir n'ont pas la même bande",
			function()
				local seen = {}
				for _, crate in Shop.CRATES do
					local text = Shop.stencil(crate)
					T.expect(text ~= "", crate.id .. " : pochoir vide")
					local key = text .. "/" .. table.concat(crate.stripe, ",")
					T.expect(not seen[key], crate.id .. " : même pochoir et même bande qu'une autre caisse")
					seen[key] = true
				end
			end
		)

		T.it("id de série avec séparateurs : le code garde la série", function()
			T.expectEqual(Shop.stencil({ id = "crate.awp.serie-2", weapon = "weapon.awp" }), "S2-AWP")
			T.expectEqual(Shop.stencil({ id = "crate.awp.dragon_lore", weapon = "weapon.awp" }), "DE-AWP")
		end)

		T.it("nouvelle série ou nouvelle arme : texte dérivé sans table à compléter", function()
			T.expectEqual(Shop.stencil({ id = "crate.awp.serie12", weapon = "weapon.awp" }), "S12-AWP")
			T.expectEqual(Shop.stencil({ id = "crate.ak.neon", weapon = "weapon.ak47" }), "NN-AK47")
		end)

		T.it("code de série explicite prioritaire sur l'id (#454)", function()
			-- `foam` donnerait « FM » comme `film` : le champ lève la collision sans renommer l'id
			T.expectEqual(Shop.stencil({ id = "crate.awp.foam", weapon = "weapon.awp", series = "FO" }), "FO-AWP")
			T.expectEqual(Shop.stencil({ id = "crate.awp.foam", weapon = "weapon.awp" }), "FM-AWP")
			T.expectEqual(Shop.stencil({ id = "crate.awp.serie", weapon = "weapon.awp", series = "s0" }), "S0-AWP")
			T.expectEqual(Shop.stencil({ id = "crate.awp", weapon = "weapon.awp", series = "X1" }), "X1-AWP")
			T.expectEqual(Shop.stencil({ id = "crate.awp.film", weapon = "weapon.awp", series = "" }), "FM-AWP")
			T.expectEqual(Shop.stencil({ series = "FO" }), "FO")
		end)

		T.it("code de série explicite du catalogue : capitales et chiffres, court", function()
			for _, crate in Shop.CRATES do
				if crate.series ~= nil then
					T.expect(
						string.match(crate.series, "^[%u%d]+$") ~= nil and #crate.series <= 4,
						crate.id .. " : series attendu en capitales ou chiffres, 4 au plus (" .. crate.series .. ")"
					)
				end
			end
		end)

		T.it("caisse sans série, sans arme ou inconnue : repli sans erreur", function()
			T.expectEqual(Shop.stencil({ id = "crate.awp", weapon = "weapon.awp" }), "AWP")
			T.expectEqual(Shop.stencil({ id = "autre", weapon = "weapon.m9bayonet" }), "M9")
			T.expectEqual(Shop.stencil({ id = "crate.awp.film" }), "FM")
			T.expectEqual(Shop.stencil({}), "")
			T.expectEqual(Shop.stencil(nil), "")
		end)
	end)
end
