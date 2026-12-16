-- Inventaire de la refonte (#772, étape 2) : une teinte de décor par rareté (RarityTints), noms en casse de phrase, ordre
-- des cartes (décision de l'utilisateur), filtres par rareté à partir de 5 cartes, modèles de couteau, double-clic.
return function(T, Loader)
	local roblox = require("@lune/roblox")
	-- TweenInfo absent de Lune : UITheme n'en fait que des constantes
	local fakeTweenInfo = {
		new = function(time)
			return { Time = time }
		end,
	}
	local globals = { Color3 = roblox.Color3, Font = roblox.Font, Enum = roblox.Enum, TweenInfo = fakeTweenInfo }
	local loader = Loader.new({}, globals)
	local Rules = loader:require("src/client/ui/InventoryScreenRules")
	local InventoryRules = loader:require("src/shared/InventoryRules")
	local RarityTints = loader:require("src/shared/RarityTints")
	local ShopCatalog = loader:require("src/shared/ShopCatalog")
	local UITheme = loader:require("src/shared/UITheme")

	-- Cette méthode permet de lister les skins d'une liste de cartes, « origin » pour la carte d'origine, lorsqu'un test
	-- compare un ordre.
	local function skins(list): string
		local out = {}
		for _, entry in list do
			table.insert(out, entry.skin or "origin")
		end
		return table.concat(out, ",")
	end

	-- Cette méthode permet de donner teinte (degrés), saturation et clarté HSL d'une couleur lorsqu'un test compare une
	-- teinte de décor à la couleur des losanges de sa rareté.
	local function hsl(color): (number, number, number)
		local r, g, b = color.R, color.G, color.B
		local high, low = math.max(r, g, b), math.min(r, g, b)
		local light, delta = (high + low) / 2, high - low
		if delta == 0 then
			return 0, 0, light
		end
		local hue
		if high == r then
			hue = ((g - b) / delta) % 6
		elseif high == g then
			hue = (b - r) / delta + 2
		else
			hue = (r - g) / delta + 4
		end
		return hue * 60, delta / (1 - math.abs(2 * light - 1)), light
	end

	T.describe("InventoryScreenRules : teinte du décor", function()
		T.it("chaque rareté de ShopCatalog.RARITIES a sa teinte, et aucune autre", function()
			local missing, known = {}, {}
			for _, rarity in ShopCatalog.RARITIES do
				known[rarity.id] = true
				if RarityTints[rarity.id] == nil then
					table.insert(missing, rarity.id)
				end
			end
			for id in RarityTints do
				if not known[id] then
					table.insert(missing, "orpheline " .. id)
				end
			end
			T.expectEqual(table.concat(missing, ", "), "", "raretés sans teinte")
		end)

		T.it("teinte = couleur des losanges, clarté 0,67 et saturation au plus 0,46 (texte os lisible)", function()
			for _, rarity in ShopCatalog.RARITIES do
				local tint = RarityTints[rarity.id]
				local source = roblox.Color3.fromRGB(rarity.color[1], rarity.color[2], rarity.color[3])
				local hue, saturation, light = hsl(tint)
				local sourceHue, sourceSaturation = hsl(source)
				local hueGap = math.abs(hue - sourceHue)
				T.expect(math.min(hueGap, 360 - hueGap) < 3, rarity.id .. " : teinte des losanges")
				T.expect(math.abs(light - 0.67) < 0.01, rarity.id .. " : clarté 0,67")
				T.expect(
					math.abs(saturation - math.min(sourceSaturation, 0.46)) < 0.02,
					rarity.id .. " : saturation bridée à 0,46"
				)
			end
		end)

		T.it("teinte de la rareté du skin, NeutralTint d'origine ou pour un id inconnu", function()
			T.expectEqual(Rules.tint("skin.awp.trempe"), RarityTints.legendary)
			T.expectEqual(Rules.tint("skin.awp.mosaique"), RarityTints.legendary)
			T.expectEqual(Rules.tint("skin.awp.irezumi"), RarityTints.exceptional)
			T.expectEqual(Rules.tint("skin.awp.remorqueur"), RarityTints.exceptional)
			T.expectEqual(Rules.tint(nil), UITheme.Colors.NeutralTint)
			T.expectEqual(Rules.tint("skin.awp.inconnu"), UITheme.Colors.NeutralTint)
			T.expectEqual(Rules.tint("weapon.awp"), UITheme.Colors.NeutralTint)
		end)

		T.it("chaque skin du catalogue a une rareté, donc une teinte de rareté", function()
			local missing = {}
			for _, item in InventoryRules.ITEMS do
				if item.type == "skin" and Rules.tint(item.id) == UITheme.Colors.NeutralTint then
					table.insert(missing, item.id)
				end
			end
			T.expectEqual(table.concat(missing, ", "), "", "skins sans rareté")
		end)
	end)

	T.describe("InventoryScreenRules : noms", function()
		T.it("noms du catalogue en casse de phrase, accents et noms propres compris", function()
			T.expectEqual(Rules.skinLabel("IREZUMI"), "Irezumi")
			T.expectEqual(Rules.skinLabel("ÉMAIL"), "Émail")
			T.expectEqual(Rules.skinLabel("GUILLOCHÉ"), "Guilloché")
			T.expectEqual(Rules.skinLabel("PAN !"), "Pan !")
			T.expectEqual(Rules.skinLabel("CUIR DE CORDOUE"), "Cuir de Cordoue")
			T.expectEqual(Rules.skinLabel("PIED-DE-POULE"), "Pied-de-poule")
			T.expectEqual(Rules.skinLabel("TÔLE LARMÉE"), "Tôle larmée")
			T.expectEqual(Rules.skinLabel(nil), "D'origine")
			T.expectEqual(Rules.sentenceCase("LÉGENDAIRE"), "Légendaire")
		end)

		T.it(
			"armes : sigle court gardé, nom en capitales passé en casse de phrase, nom court sur l'emplacement",
			function()
				T.expectEqual(Rules.weaponLabel("AWP"), "AWP")
				T.expectEqual(Rules.weaponLabel("M9 Bayonet"), "M9 Bayonet")
				T.expectEqual(Rules.weaponLabel("MIASMA"), "Miasma")
				T.expectEqual(Rules.shortWeapon("M9 Bayonet"), "M9")
				T.expectEqual(Rules.shortWeapon("Karambit"), "Karambit")
			end
		)

		T.it("une arme sans skin au catalogue (Karambit) se nomme elle-même", function()
			T.expectEqual(Rules.hasCatalogSkins("weapon.awp"), true)
			T.expectEqual(Rules.hasCatalogSkins("weapon.m9bayonet"), true)
			T.expectEqual(Rules.hasCatalogSkins("weapon.karambit"), false)
		end)
	end)

	T.describe("InventoryScreenRules : cartes", function()
		local owned = {
			["weapon.awp"] = true,
			["skin.awp.irezumi"] = true, -- exceptionnel
			["skin.awp.trempe"] = true, -- légendaire
			["skin.awp.ardoise"] = true, -- commun
			["skin.awp.mue"] = true, -- rare
			["skin.awp.ciselure"] = true, -- légendaire
		}

		T.it(
			"d'origine, puis l'équipée, puis du plus rare au plus courant, ordre du catalogue à rareté égale",
			function()
				local list = Rules.sort(Rules.entries(owned, "weapon.awp"), "skin.awp.irezumi")
				T.expectEqual(
					skins(list),
					"origin,skin.awp.irezumi,skin.awp.trempe,skin.awp.ciselure,skin.awp.mue,skin.awp.ardoise"
				)
			end
		)

		T.it("d'origine équipée : elle reste seule en tête", function()
			local list = Rules.sort(Rules.entries(owned, "weapon.awp"), nil)
			T.expectEqual(
				skins(list),
				"origin,skin.awp.trempe,skin.awp.ciselure,skin.awp.irezumi,skin.awp.mue,skin.awp.ardoise"
			)
		end)

		T.it("filtres à partir de 5 cartes : Tous, puis chaque rareté présente avec son nombre", function()
			local list = Rules.entries(owned, "weapon.awp")
			local parts = {}
			for _, filter in Rules.filters(list) do
				table.insert(parts, filter.id .. " " .. filter.count)
			end
			T.expectEqual(table.concat(parts, ","), "all 6,legendary 2,exceptional 1,rare 1,common 1")
			local four = Rules.entries({ ["skin.awp.mue"] = true, ["skin.awp.trempe"] = true }, "weapon.awp")
			T.expectEqual(#Rules.filters(four), 0, "3 cartes : pas de filtre")
		end)

		T.it("un filtre de rareté écarte la carte d'origine", function()
			local origin = { skin = nil, rarity = nil, order = 0 }
			T.expectEqual(Rules.matches(origin, "all"), true)
			T.expectEqual(Rules.matches(origin, "legendary"), false)
			T.expectEqual(Rules.matches({ skin = "x", rarity = "rare", order = 1 }, "rare"), true)
		end)
	end)

	T.describe("InventoryScreenRules : modèles et double-clic", function()
		T.it("modèles de couteau possédés dans l'ordre de la maquette", function()
			local admin = InventoryRules.resolve(nil, true)
			local ids = {}
			for _, item in Rules.models(admin, "knife") do
				table.insert(ids, item.id)
			end
			T.expectEqual(table.concat(ids, ","), "weapon.m9bayonet,weapon.karambit,weapon.balisong,weapon.miasma")
		end)

		T.it("double-clic : deux activations à moins de 0,4 s", function()
			T.expectEqual(Rules.isDoubleClick(nil, 1), false)
			T.expectEqual(Rules.isDoubleClick(1, 1.3), true)
			T.expectEqual(Rules.isDoubleClick(1, 1.5), false)
		end)
	end)
end
