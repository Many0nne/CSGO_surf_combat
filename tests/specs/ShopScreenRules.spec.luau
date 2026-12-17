-- Shop de la refonte (#772, étape 7) : colonne par monnaie, nom de caisse en casse de phrase, cartes du plus rare au
-- plus courant avec leur chance (somme 100 %), chances par rareté, état du bouton d'achat (tout obtenu, région, solde
-- trop bas, demande en vol), teinte du décor, image de chaque caisse en vente.
return function(T, Loader)
	local roblox = require("@lune/roblox")
	-- TweenInfo absent de Lune : UITheme n'en fait que des constantes
	local fakeTweenInfo = {
		new = function(time)
			return { Time = time }
		end,
	}
	-- `script.Parent.InventoryScreenRules` : le Loader résout un chemin donné en texte
	local fakeScript = { Parent = { InventoryScreenRules = "src/client/ui/InventoryScreenRules" } }
	local globals = {
		Color3 = roblox.Color3,
		Font = roblox.Font,
		Enum = roblox.Enum,
		TweenInfo = fakeTweenInfo,
		script = fakeScript,
	}
	local loader = Loader.new({}, globals)
	local Rules = loader:require("src/client/ui/ShopScreenRules")
	local InventoryRules = loader:require("src/shared/InventoryRules")
	local RarityTints = loader:require("src/shared/RarityTints")
	local ShopCatalog = loader:require("src/shared/ShopCatalog")
	local UITheme = loader:require("src/shared/UITheme")

	local awp1 = ShopCatalog.crate("crate.awp.serie1") :: any
	local m92 = ShopCatalog.crate("crate.m9.serie2") :: any

	-- Cette méthode permet de lister les raretés d'une liste de cartes lorsqu'un test compare un ordre.
	local function rarities(cards): string
		local out = {}
		for _, card in cards do
			table.insert(out, card.rarity.id)
		end
		return table.concat(out, ",")
	end

	T.describe("ShopScreenRules : colonne et noms (#772, étape 7)", function()
		T.it("un groupe par monnaie présente, dollars d'abord ; pas d'en-tête sans caisse", function()
			local sections = Rules.sections(ShopCatalog.CRATES)
			T.expectEqual(#sections, 1, "toutes les caisses en vente sont en gemmes")
			T.expectEqual(sections[1].currency, "gems")
			T.expectEqual(sections[1].header, "Caisses en gemmes")
			T.expectEqual(#sections[1].crates, #ShopCatalog.CRATES)
			local basic = table.clone(awp1)
			basic.range = "basic"
			local mixed = Rules.sections({ awp1, basic, m92 })
			T.expectEqual(#mixed, 2)
			T.expectEqual(mixed[1].header, "Caisses en dollars")
			T.expectEqual(table.concat(mixed[1].crates, ","), "2")
			T.expectEqual(table.concat(mixed[2].crates, ","), "1,3")
		end)

		T.it("nom de caisse : l'arme garde ses capitales, le reste en minuscules (maquette)", function()
			T.expectEqual(Rules.crateLabel("AWP · SÉRIE 1"), "AWP · série 1")
			T.expectEqual(Rules.crateLabel("M9 · SERIES 2"), "M9 · series 2")
			T.expectEqual(Rules.crateLabel("BASE"), "BASE")
		end)

		T.it("chaque caisse en vente a son image publiée", function()
			for _, crate in ShopCatalog.CRATES do
				local image = Rules.CRATE_IMAGES[crate.id]
				T.expect(type(image) == "string" and string.match(image, "^rbxassetid://%d+$") ~= nil, crate.id)
			end
		end)
	end)

	T.describe("ShopScreenRules : contenu d'une caisse", function()
		T.it("cartes du plus rare au plus courant, chances de ShopCatalog.chances (somme 100 %)", function()
			local cards = Rules.cards(awp1, InventoryRules.ITEMS, {})
			T.expectEqual(#cards, 10)
			T.expectEqual(
				rarities(cards),
				"legendary,exceptional,exceptional,rare,rare,rare,common,common,common,common"
			)
			T.expectEqual(cards[1].name, "TREMPE")
			local total = 0
			for _, card in cards do
				total += card.chance
			end
			T.expectEqual(total, 10000)
			T.expectEqual(cards[1].chance, 200)
			T.expectEqual(cards[2].chance, 300)
			T.expectEqual(cards[7].chance, 1800)
		end)

		T.it("chances par rareté = somme de leurs skins, du plus rare au plus courant (2 / 6 / 20 / 72 %)", function()
			local odds = Rules.odds(Rules.cards(m92, InventoryRules.ITEMS, {}))
			local out = {}
			for _, entry in odds do
				table.insert(out, entry.rarity.id .. "=" .. ShopCatalog.chanceLabel(entry.chance))
			end
			T.expectEqual(table.concat(out, ","), "legendary=2 %,exceptional=6 %,rare=20 %,common=72 %")
		end)

		T.it("une rareté absente de la caisse n'est pas listée", function()
			local partial = table.clone(awp1)
			partial.contents = { common = awp1.contents.common, legendary = awp1.contents.legendary }
			local odds = Rules.odds(Rules.cards(partial, InventoryRules.ITEMS, {}))
			T.expectEqual(#odds, 2)
			T.expectEqual(odds[1].rarity.id, "legendary")
			T.expectEqual(odds[2].rarity.id, "common")
		end)

		T.it("possédés comptés et marqués", function()
			local owned = {}
			local all = Rules.cards(awp1, InventoryRules.ITEMS, {})
			owned[all[1].skin] = true
			owned[all[10].skin] = true
			local cards = Rules.cards(awp1, InventoryRules.ITEMS, owned)
			T.expectEqual(Rules.ownedCount(cards), 2)
			T.expect(cards[1].owned and cards[10].owned and not cards[5].owned)
		end)

		T.it("libellés : chance d'un skin et remboursement d'un doublon (en dollars)", function()
			local cards = Rules.cards(awp1, InventoryRules.ITEMS, {})
			T.expectEqual(ShopCatalog.chanceLabel(cards[1].chance), "2 %")
			T.expectEqual(ShopCatalog.chanceLabel(cards[4].chance), "6,67 %")
			T.expectEqual(ShopCatalog.refund(cards[2].rarity.id), 14000)
			T.expectEqual(ShopCatalog.refund(cards[7].rarity.id), 4000)
		end)
	end)

	T.describe("ShopScreenRules : bouton d'achat", function()
		local base = { allOwned = false, restricted = false, busy = false, balance = 320, price = 100 }
		-- Cette méthode permet de copier l'état de base en changeant quelques champs lorsqu'un test le varie.
		local function with(changes)
			local copy = table.clone(base)
			for key, value in changes do
				copy[key] = value
			end
			return copy
		end

		T.it("solde suffisant : OUVRIR actif, inactif pendant une demande", function()
			local state = Rules.buyState(base)
			T.expectEqual(state.kind, "buy")
			T.expectEqual(state.enabled, true)
			T.expectEqual(Rules.buyState(with({ busy = true })).enabled, false)
		end)

		T.it("solde trop bas : « Il te manque N », non cliquable ; solde inconnu : OUVRIR", function()
			local state = Rules.buyState(with({ balance = 40 }))
			T.expectEqual(state.kind, "missing")
			T.expectEqual(state.missing, 60)
			T.expectEqual(state.enabled, false)
			T.expectEqual(Rules.buyState(with({ balance = 100 })).kind, "buy")
			T.expectEqual(Rules.buyState(with({ balance = nil })).kind, "buy")
		end)

		T.it("tout obtenu, puis joueur restreint : bouton indisponible avec son motif, avant le solde", function()
			local owned = Rules.buyState(with({ allOwned = true, restricted = true, balance = 0 }))
			T.expectEqual(owned.kind, "unavailable")
			T.expectEqual(owned.reason, "owned")
			local region = Rules.buyState(with({ restricted = true, balance = 0 }))
			T.expectEqual(region.kind, "unavailable")
			T.expectEqual(region.reason, "region")
		end)
	end)

	T.describe("ShopScreenRules : teinte du décor", function()
		T.it("skin regardé : sa rareté ; sinon le skin le plus rare de la caisse ; caisse vide : neutre", function()
			local cards = Rules.cards(awp1, InventoryRules.ITEMS, {})
			T.expectEqual(Rules.tint(cards, nil), RarityTints.legendary)
			T.expectEqual(Rules.tint(cards, cards[5].skin), RarityTints.rare)
			T.expectEqual(Rules.tint(cards, "skin.inconnu"), RarityTints.legendary)
			T.expectEqual(Rules.tint({}, nil), UITheme.Colors.NeutralTint)
		end)
	end)
end
