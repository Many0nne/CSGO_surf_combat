-- Simulation des caisses de saison (#730, docs/economie.md « Caisses de saison ») : nombre d'ouvertures, coût en dollars
-- (basique) ou en gemmes (premium) et dollars rendus par les doublons pour atteindre un objectif, tirés avec les vraies
-- règles (ShopCatalog.draw, refund, prix). Suite du script de #554 (tirage pondéré, remboursement d'un skin déjà
-- possédé, arrêt quand l'objectif est atteint). Lancer depuis la racine du dépôt :
-- lune run tools/economy/simulate_crates.luau
local Loader = require("../../tests/lib/Loader")

local loaded = Loader.new({})
local Shop = loaded:require("src/shared/ShopCatalog")
local Inventory = loaded:require("src/shared/InventoryRules")

local PLAYERS = 4000
-- Dollars gagnés par manche en partie moyenne (docs/economie.md, simulation de #736) : convertit un coût en manches
local DOLLARS_PER_ROUND = 21819
local SEED = 730

-- Objectif : rend vrai quand le joueur (`owned`, ids possédés) a ce qu'il cherche
type Goal = { name: string, crate: string, reached: (owned: { [string]: boolean }) -> boolean }

-- Cette méthode permet de lister les skins d'une caisse d'une rareté donnée (toutes si nil) lorsqu'un objectif se
-- compose.
local function skinsOf(crateId: string, rarityId: string?): { string }
	local list = {}
	for _, row in Shop.contents(Shop.crate(crateId), Inventory.ITEMS) do
		if rarityId == nil or row.rarity.id == rarityId then
			table.insert(list, row.skin)
		end
	end
	return list
end

-- Cette méthode permet de fabriquer l'objectif « posséder tous ces skins » lorsque la liste des objectifs se compose.
local function allOf(skins: { string }): (owned: { [string]: boolean }) -> boolean
	return function(owned)
		for _, skin in skins do
			if not owned[skin] then
				return false
			end
		end
		return true
	end
end

-- Cette méthode permet de fabriquer l'objectif « posséder au moins un de ces skins » lorsque la liste des objectifs se
-- compose.
local function anyOf(skins: { string }): (owned: { [string]: boolean }) -> boolean
	return function(owned)
		for _, skin in skins do
			if owned[skin] then
				return true
			end
		end
		return false
	end
end

local BASIC, PREMIUM = "crate.season1.basic", "crate.season1.premium"
local GOALS: { Goal } = {
	{ name = "basique : un exceptionnel précis", crate = BASIC, reached = allOf({ "skin.awp.requiem" }) },
	{ name = "basique : un exceptionnel quelconque", crate = BASIC, reached = anyOf(skinsOf(BASIC, "exceptional")) },
	{ name = "basique : tous les rares", crate = BASIC, reached = allOf(skinsOf(BASIC, "rare")) },
	{ name = "basique : collection complète (41)", crate = BASIC, reached = allOf(skinsOf(BASIC)) },
	{ name = "premium : un légendaire précis", crate = PREMIUM, reached = allOf({ "skin.awp.mosaique" }) },
	{
		name = "premium : un légendaire quelconque",
		crate = PREMIUM,
		reached = anyOf(skinsOf(PREMIUM, "legendary")),
	},
	{ name = "premium : collection complète (47)", crate = PREMIUM, reached = allOf(skinsOf(PREMIUM)) },
}

-- Cette méthode permet de simuler un joueur qui ouvre une caisse jusqu'à son objectif lorsque la simulation tourne :
-- renvoie le nombre d'ouvertures et les dollars rendus par les doublons.
local function play(goal: Goal): (number, number)
	local crate = Shop.crate(goal.crate)
	local owned: { [string]: boolean } = {}
	local openings, refunded = 0, 0
	while not goal.reached(owned) do
		openings += 1
		local row, skin = Shop.draw(crate, Inventory.ITEMS, math.random() * 100)
		assert(row and skin, "caisse vide")
		if owned[skin] then
			refunded += Shop.refund(row.rarity.id)
		else
			owned[skin] = true
		end
	end
	return openings, refunded
end

-- Cette méthode permet de lire le centile `p` (0 à 1) d'une liste triée lorsque le tableau donne la dispersion.
local function percentile(sorted: { number }, p: number): number
	return sorted[math.clamp(math.ceil(#sorted * p), 1, #sorted)]
end

-- Cette méthode permet d'écrire un montant avec des espaces entre milliers lorsque le tableau l'affiche.
local function thousands(n: number): string
	local digits = tostring(math.floor(n + 0.5))
	local out = string.reverse((string.gsub(string.reverse(digits), "(%d%d%d)", "%1 ")))
	return (string.gsub(out, "^ ", ""))
end

math.randomseed(SEED)
print(
	string.format(
		"%d joueurs par objectif, graine %d ; manche moyenne : %s $",
		PLAYERS,
		SEED,
		thousands(DOLLARS_PER_ROUND)
	)
)
print()
print(
	"| Objectif | Ouvertures (moy. / médiane / 9 sur 10) | Coût brut | Rendu en $ (doublons) | Coût net en $ | Manches |"
)
print("|---|---|---|---|---|---|")
for _, goal in GOALS do
	local crate = Shop.crate(goal.crate)
	local list, totalOpenings, totalRefund = {}, 0, 0
	for _ = 1, PLAYERS do
		local openings, refunded = play(goal)
		table.insert(list, openings)
		totalOpenings += openings
		totalRefund += refunded
	end
	table.sort(list)
	local meanOpenings = totalOpenings / PLAYERS
	local meanRefund = totalRefund / PLAYERS
	local isBasic = Shop.currencyOf(crate) == "dollars"
	local gross = meanOpenings * crate.price
	local net = if isBasic then gross - meanRefund else nil
	print(
		string.format(
			"| %s | %.0f / %d / %d | %s %s | %s $ | %s | %s |",
			goal.name,
			meanOpenings,
			percentile(list, 0.5),
			percentile(list, 0.9),
			thousands(gross),
			if isBasic then "$" else "gemmes",
			thousands(meanRefund),
			if net then thousands(net) .. " $" else "—",
			if net then string.format("%.0f", net / DOLLARS_PER_ROUND) else "—"
		)
	)
end

-- Remboursement moyen d'une ouverture quand tout est déjà possédé (régime établi) : chances de la caisse × refund
print()
print("| Caisse | Prix | Rendu moyen d'un doublon par ouverture (tout possédé) | Part du prix d'une basique |")
print("|---|---|---|---|")
for _, crateId in { BASIC, PREMIUM } do
	local crate = Shop.crate(crateId)
	local expected = 0
	for rarityId, chance in Shop.odds(crate) do
		expected += chance / 100 * Shop.refund(rarityId)
	end
	print(
		string.format(
			"| %s | %s %s | %s $ | %.1f %% |",
			crateId,
			thousands(crate.price),
			if Shop.currencyOf(crate) == "dollars" then "$" else "gemmes",
			thousands(expected),
			expected / Shop.BASIC_PRICE * 100
		)
	)
end
