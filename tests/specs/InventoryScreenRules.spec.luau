return function(T, Loader)
	local Rules = Loader.new():require("src/client/ui/InventoryScreenRules")

	-- Cette méthode permet de lire les noms (arme:skin) d'une liste de cartes lorsqu'on compare un ordre.
	local function names(tiles)
		local out = {}
		for _, tile in tiles do
			table.insert(out, tile.weapon .. ":" .. (tile.skin or "-"))
		end
		return table.concat(out, " ")
	end

	local AWP = "weapon.awp"
	local TILES = {
		{ weapon = AWP, skin = "mue", rarity = "rare", order = 5 },
		{ weapon = AWP, skin = "trempe", rarity = "legendary", order = 3 },
		{ weapon = AWP, skin = nil, rarity = "origin", order = 1 },
		{ weapon = AWP, skin = "ardoise", rarity = "common", order = 9 },
		{ weapon = AWP, skin = "irezumi", rarity = "exceptional", order = 7 },
		{ weapon = AWP, skin = "ciselure", rarity = "legendary", order = 2 },
		{ weapon = AWP, skin = "vitrail", rarity = "rare", order = 4 },
	}

	T.describe("InventoryScreenRules.sort", function()
		T.it("range d'origine, équipé, puis du plus rare au plus courant, catalogue à rareté égale", function()
			local sorted = Rules.sort(TILES, { weapon = AWP, skin = "irezumi" })
			T.expectEqual(
				names(sorted),
				"weapon.awp:- weapon.awp:irezumi weapon.awp:ciselure weapon.awp:trempe weapon.awp:vitrail "
					.. "weapon.awp:mue weapon.awp:ardoise"
			)
		end)

		T.it("garde le d'origine en tête même équipé, sans modifier la liste reçue", function()
			local sorted = Rules.sort(TILES, { weapon = AWP })
			T.expectEqual(sorted[1].skin, nil)
			T.expectEqual(sorted[2].skin, "ciselure")
			T.expectEqual(TILES[1].skin, "mue")
		end)

		T.it("met un d'origine par couteau possédé en tête, dans l'ordre du catalogue", function()
			local sorted = Rules.sort({
				{ weapon = "weapon.m9", skin = "couchant", rarity = "rare", order = 30 },
				{ weapon = "weapon.m9", skin = nil, rarity = "origin", order = 12 },
				{ weapon = "weapon.karambit", skin = nil, rarity = "origin", order = 11 },
			}, { weapon = "weapon.m9", skin = "couchant" })
			T.expectEqual(names(sorted), "weapon.karambit:- weapon.m9:- weapon.m9:couchant")
		end)
	end)

	T.describe("InventoryScreenRules.counts et filter", function()
		T.it("compte toutes les cartes et chaque rareté, d'origine compris dans Tous seulement", function()
			local counts = Rules.counts(TILES)
			T.expectEqual(counts.all, 7)
			T.expectEqual(counts.legendary, 2)
			T.expectEqual(counts.exceptional, 1)
			T.expectEqual(counts.rare, 2)
			T.expectEqual(counts.common, 1)
		end)

		T.it("garde les cartes d'une rareté, toutes pour Tous", function()
			T.expectEqual(#Rules.filter(TILES, "all"), 7)
			T.expectEqual(names(Rules.filter(TILES, "legendary")), "weapon.awp:trempe weapon.awp:ciselure")
			T.expectEqual(#Rules.filter(TILES, "common"), 1)
		end)

		T.it("propose les filtres de la maquette dans l'ordre", function()
			T.expectEqual(table.concat(Rules.FILTERS, ","), "all,legendary,exceptional,rare,common")
		end)
	end)

	T.describe("InventoryScreenRules : textes", function()
		T.it("nomme un d'origine par son modèle quand l'emplacement a plusieurs armes", function()
			T.expectEqual(Rules.tileName(nil, "Karambit", 3), "KARAMBIT")
			T.expectEqual(Rules.tileName(nil, "AWP", 1), "D'ORIGINE")
			T.expectEqual(Rules.tileName("IREZUMI", "AWP", 1), "IREZUMI")
		end)

		T.it("écrit les noms en capitales avec une seule capitale, accents compris", function()
			T.expectEqual(Rules.sentenceCase("IREZUMI"), "Irezumi")
			T.expectEqual(Rules.sentenceCase("ÉPURE"), "Épure")
			T.expectEqual(Rules.sentenceCase("RELEVÉ"), "Relevé")
			T.expectEqual(Rules.sentenceCase("D'ORIGINE"), "D'origine")
			T.expectEqual(Rules.sentenceCase("CUIR DE CORDOUE"), "Cuir de cordoue")
		end)

		T.it("précède le skin du modèle quand l'emplacement a plusieurs armes", function()
			T.expectEqual(Rules.slotLine("IREZUMI", "D'ORIGINE", "AWP", 1), "Irezumi")
			T.expectEqual(Rules.slotLine(nil, "D'ORIGINE", "AWP", 1), "D'origine")
			T.expectEqual(Rules.slotLine("COUCHANT", "D'ORIGINE", "M9 Bayonet", 2), "M9 Bayonet Couchant")
			T.expectEqual(Rules.slotLine(nil, "D'ORIGINE", "Karambit", 2), "Karambit")
		end)

		T.it("reconnaît l'équipé à son arme et à son skin", function()
			T.expectEqual(Rules.isEquipped({ weapon = AWP, skin = nil }, { weapon = AWP }), true)
			T.expectEqual(Rules.isEquipped({ weapon = AWP, skin = "mue" }, { weapon = AWP }), false)
			T.expectEqual(Rules.isEquipped({ weapon = AWP }, nil), false)
		end)
	end)
end
