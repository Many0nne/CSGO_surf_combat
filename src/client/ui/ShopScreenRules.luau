-- Règles pures du Shop de la refonte (#772, étape 7 ; docs/ui/refonte/SPEC.md section 7, « Contenu d'une caisse ») :
-- colonne des caisses par monnaie, nom de caisse en casse de phrase, cartes du contenu du plus rare au plus courant avec
-- leur chance, chances par rareté, état du bouton d'achat, teinte du décor. Sans Instance (modules requis : WalletRules,
-- ShopCatalog, RarityTints, UITheme, InventoryScreenRules). Testées sous Lune
-- (tests/specs/ShopScreenRules.spec.luau).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RarityTints = require(Shared:WaitForChild("RarityTints"))
local ShopCatalog = require(Shared:WaitForChild("ShopCatalog"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local WalletRules = require(Shared:WaitForChild("WalletRules"))
local InventoryScreenRules = require(script.Parent.InventoryScreenRules)

local ShopScreenRules = {}

-- Images des caisses (docs/ui/refonte/assets/caisse_*.png, publiées le 17/12/2026 ; ids d'image, pas de Decal) par id de
-- caisse. Une caisse sans image garde sa place vide (la caisse de base en dollars n'est pas publiée, #730)
ShopScreenRules.CRATE_IMAGES = {
	["crate.awp.serie1"] = "rbxassetid://107961134763711", -- Decal 120195447167064
	["crate.awp.serie2"] = "rbxassetid://115198162258945", -- Decal 78312109545612
	["crate.m9.serie1"] = "rbxassetid://118928486324447", -- Decal 86005535273332
	["crate.m9.serie2"] = "rbxassetid://126272675308732", -- Decal 134629855994126
} :: { [string]: string }

-- Ordre des monnaies dans la colonne (maquette : caisses en dollars puis en gemmes) et en-tête de chaque groupe
ShopScreenRules.SECTIONS = {
	{ currency = WalletRules.DOLLARS, header = "Caisses en dollars" },
	{ currency = WalletRules.GEMS, header = "Caisses en gemmes" },
} :: { { currency: WalletRules.Currency, header: string } }

-- Raretés du plus rare au plus courant : ordre des cartes et des chances par rareté (maquette)
ShopScreenRules.RARITY_ORDER = InventoryScreenRules.RARITY_ORDER

export type Section = { currency: WalletRules.Currency, header: string, crates: { number } }
-- Carte du contenu : skin, nom du catalogue, rareté, chance en centièmes de pour cent, possédé
export type Card = {
	skin: string,
	name: string,
	rarity: ShopCatalog.Rarity,
	chance: number,
	owned: boolean,
	viewmodel: string,
	weapon: string,
}
export type Odds = { rarity: ShopCatalog.Rarity, chance: number }
-- Bouton d'achat : `buy` (OUVRIR en ambre, `enabled` faux pendant une demande), `missing` (« Il te manque N », solde trop
-- bas, non cliquable) ou `unavailable` (bouton indisponible de la charte, motif `reason` dans la ligne au-dessus)
export type BuyState = { kind: "buy" | "missing" | "unavailable", enabled: boolean, reason: string?, missing: number? }

local rank: { [string]: number } = {}
for index, id in ShopScreenRules.RARITY_ORDER do
	rank[id] = index
end

-- Cette méthode permet de ranger les caisses en vente par monnaie (dollars puis gemmes, ordre du catalogue dans chaque
-- groupe) lorsque la colonne du shop se construit ; un groupe sans caisse n'est pas renvoyé (pas d'en-tête vide).
function ShopScreenRules.sections(crates: { ShopCatalog.Crate }): { Section }
	local result: { Section } = {}
	for _, section in ShopScreenRules.SECTIONS do
		local indices = {}
		for index, crate in crates do
			if ShopCatalog.currencyOf(crate) == section.currency then
				table.insert(indices, index)
			end
		end
		if #indices > 0 then
			table.insert(result, { currency = section.currency, header = section.header, crates = indices })
		end
	end
	return result
end

-- Cette méthode permet d'écrire le nom d'une caisse en casse de phrase (« AWP · série 1 », maquette) lorsque la colonne
-- ou la ligne au-dessus du bouton la nomme : `name` est le nom déjà traduit, en capitales ; le premier mot (l'arme)
-- garde ses capitales, le reste passe en minuscules.
function ShopScreenRules.crateLabel(name: string): string
	local first, rest = string.match(name, "^(%S+)%s(.*)$")
	if not first then
		return name
	end
	return first .. " " .. InventoryScreenRules.lower(rest)
end

-- Cette méthode permet de lister le contenu d'une caisse en cartes, du plus rare au plus courant puis dans l'ordre du
-- catalogue, avec la chance de chaque skin (ShopCatalog.chances, somme exacte 100 %) et s'il est possédé, lorsque la
-- grille du shop se remplit.
function ShopScreenRules.cards(crate: ShopCatalog.Crate, items: { any }, owned: { [string]: boolean }): { Card }
	local rows = ShopCatalog.contents(crate, items)
	local chances = ShopCatalog.chances(rows)
	local cards: { Card } = {}
	local position: { [Card]: number } = {}
	for i, row in rows do
		local card = {
			skin = row.skin,
			name = row.name,
			rarity = row.rarity,
			chance = chances[i] or 0,
			owned = owned[row.skin] == true,
			viewmodel = row.viewmodel,
			weapon = row.weapon,
		}
		position[card] = i
		table.insert(cards, card)
	end
	table.sort(cards, function(a, b)
		local ra, rb = rank[a.rarity.id] or math.huge, rank[b.rarity.id] or math.huge
		if ra ~= rb then
			return ra < rb
		end
		return position[a] < position[b]
	end)
	return cards
end

-- Cette méthode permet de donner la chance de chaque rareté présente dans la caisse (somme des chances de ses skins), du
-- plus rare au plus courant, lorsque la ligne « Contenu » l'affiche ; une rareté absente de la caisse n'est pas listée.
function ShopScreenRules.odds(cards: { Card }): { Odds }
	local sums: { [string]: number } = {}
	local byId: { [string]: ShopCatalog.Rarity } = {}
	for _, card in cards do
		sums[card.rarity.id] = (sums[card.rarity.id] or 0) + card.chance
		byId[card.rarity.id] = card.rarity
	end
	local result: { Odds } = {}
	for _, id in ShopScreenRules.RARITY_ORDER do
		if byId[id] then
			table.insert(result, { rarity = byId[id], chance = sums[id] })
		end
	end
	return result
end

-- Cette méthode permet de compter les skins possédés d'une caisse lorsque la ligne « Contenu {n} / {total} possédés »
-- s'écrit.
function ShopScreenRules.ownedCount(cards: { Card }): number
	local count = 0
	for _, card in cards do
		if card.owned then
			count += 1
		end
	end
	return count
end

-- Cette méthode permet de choisir l'état du bouton d'achat lorsque la caisse, le solde, l'inventaire ou une demande
-- changent : tout possédé (« Tout obtenu ») puis joueur restreint (`region`) en bouton indisponible ; solde connu trop
-- bas : « Il te manque N » ; sinon OUVRIR, inactif pendant une demande (`busy`). Solde inconnu : OUVRIR, le serveur
-- répond. Rien n'est décidé ici que le serveur ne revérifie.
function ShopScreenRules.buyState(options: {
	allOwned: boolean,
	restricted: boolean,
	busy: boolean,
	balance: number?,
	price: number,
}): BuyState
	if options.allOwned then
		return { kind = "unavailable", enabled = false, reason = "owned" }
	end
	if options.restricted then
		return { kind = "unavailable", enabled = false, reason = "region" }
	end
	local balance = options.balance
	if balance and balance < options.price then
		return { kind = "missing", enabled = false, missing = options.price - balance }
	end
	return { kind = "buy", enabled = not options.busy }
end

-- Cette méthode permet de donner la teinte du décor du shop lorsque la caisse ou la carte regardée change : rareté du
-- skin regardé, sinon celle du skin le plus rare de la caisse (SPEC section 4, teinte = rareté de l'étape 2) ;
-- NeutralTint pour une caisse vide.
function ShopScreenRules.tint(cards: { Card }, watched: string?): Color3
	for _, card in cards do
		if card.skin == watched then
			return RarityTints[card.rarity.id] or UITheme.Colors.NeutralTint
		end
	end
	local rarest = cards[1]
	return (rarest and RarityTints[rarest.rarity.id]) or UITheme.Colors.NeutralTint
end

-- Cette méthode permet de lire la rareté et le nom du catalogue d'un skin d'une caisse lorsque la vue d'un skin s'affiche
-- (nil si le skin n'est pas dans la caisse).
function ShopScreenRules.card(cards: { Card }, skin: string?): Card?
	for _, card in cards do
		if card.skin == skin then
			return card
		end
	end
	return nil
end

return ShopScreenRules
