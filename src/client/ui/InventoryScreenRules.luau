-- Règles pures de l'écran Inventaire (charte « Podium », docs/ui.md) : ordre des cartes, filtres de rareté et leurs
-- compteurs, textes de la fiche. Testées dans InventoryScreenRules.spec.
local InventoryScreenRules = {}

-- Une carte de la grille : arme (id du catalogue), skin (nil : d'origine), rareté (clé de UITheme.Podium.Rarity,
-- « origin » pour un skin d'origine ou hors caisse), rang dans le catalogue (ordre à rareté égale)
export type Tile = { weapon: string, skin: string?, rarity: string, order: number }
export type Loadout = { weapon: string?, skin: string? }

-- Filtres de la maquette, dans l'ordre : Tous, puis du plus rare au plus courant (le d'origine n'a pas de filtre)
InventoryScreenRules.FILTERS = { "all", "legendary", "exceptional", "rare", "common" }

-- Rang des raretés, du plus courant au plus rare (losanges de la maquette)
local RANK = { origin = 0, common = 1, rare = 2, exceptional = 3, legendary = 4 }

-- Cette méthode permet de savoir si une carte est l'équipement d'un emplacement lorsque la grille ou la fiche marque
-- l'équipé.
function InventoryScreenRules.isEquipped(tile: Loadout, equipped: Loadout?): boolean
	return equipped ~= nil and equipped.weapon == tile.weapon and equipped.skin == tile.skin
end

-- Cette méthode permet de donner le groupe de tri d'une carte (0 : d'origine, 1 : équipée, 2 : les autres) lorsque la
-- grille est rangée.
local function group(tile: Tile, equipped: Loadout?): number
	if tile.skin == nil then
		return 0
	end
	return if InventoryScreenRules.isEquipped(tile, equipped) then 1 else 2
end

-- Cette méthode permet de ranger les cartes d'un emplacement lorsque la grille se construit (décision de l'utilisateur) :
-- les d'origine (un par arme possédée, ordre du catalogue), l'équipée, puis du plus rare au plus courant, ordre du
-- catalogue à rareté égale. Renvoie une copie.
function InventoryScreenRules.sort(tiles: { Tile }, equipped: Loadout?): { Tile }
	local sorted = table.clone(tiles)
	table.sort(sorted, function(a, b)
		local ga, gb = group(a, equipped), group(b, equipped)
		if ga ~= gb then
			return ga < gb
		end
		local ra, rb = RANK[a.rarity] or 0, RANK[b.rarity] or 0
		if ra ~= rb then
			return ra > rb
		end
		return a.order < b.order
	end)
	return sorted
end

-- Cette méthode permet de compter les cartes par filtre (« all » et chaque rareté) lorsque la rangée de filtres affiche
-- ses compteurs.
function InventoryScreenRules.counts(tiles: { Tile }): { [string]: number }
	local counts = { all = #tiles, legendary = 0, exceptional = 0, rare = 0, common = 0 }
	for _, tile in tiles do
		if counts[tile.rarity] then
			counts[tile.rarity] += 1
		end
	end
	return counts
end

-- Cette méthode permet de garder les cartes d'un filtre (« all » : toutes) lorsque le joueur en choisit un.
function InventoryScreenRules.filter(tiles: { Tile }, key: string): { Tile }
	if key == "all" then
		return table.clone(tiles)
	end
	local kept = {}
	for _, tile in tiles do
		if tile.rarity == key then
			table.insert(kept, tile)
		end
	end
	return kept
end

-- Cette méthode permet de nommer une carte lorsque la grille ou la fiche l'affiche : le nom du skin ; pour un d'origine,
-- « D'ORIGINE » quand l'emplacement n'a qu'une arme, sinon le nom du modèle (KARAMBIT…), décision de l'utilisateur.
function InventoryScreenRules.tileName(skinName: string?, weaponName: string, weaponsInSlot: number): string
	if skinName then
		return skinName
	end
	return if weaponsInSlot > 1 then string.upper(weaponName) else "D'ORIGINE"
end

-- Cette méthode permet de passer en minuscules les capitales accentuées du latin (UTF-8, À à Þ sauf ×) lorsque
-- `string.lower`, qui ne les connaît pas, doit les traiter.
local function lowerUtf8(text: string): string
	local lowered = string.lower(text)
	return (
		string.gsub(lowered, "\195([\128-\158])", function(byte: string)
			local code = string.byte(byte)
			if code == 0x97 then
				return "\195" .. byte -- ×
			end
			return "\195" .. string.char(code + 32)
		end)
	)
end

-- Cette méthode permet d'écrire un nom en capitales en minuscules avec sa première lettre en capitale (« IREZUMI » →
-- « Irezumi », « ÉPURE » → « Épure ») lorsque l'emplacement affiche le skin équipé sous son nom, comme la maquette.
function InventoryScreenRules.sentenceCase(text: string): string
	local lowered = lowerUtf8(text)
	local first = string.match(lowered, "^[%z\1-\127\194-\244][\128-\191]*") or ""
	local rest = string.sub(lowered, #first + 1)
	local upperFirst = string.upper(first)
	if #first == 2 and string.byte(first, 1) == 195 then
		local code = string.byte(first, 2)
		if code >= 0xA0 and code <= 0xBE and code ~= 0xB7 then
			upperFirst = "\195" .. string.char(code - 32)
		end
	end
	return upperFirst .. rest
end

-- Cette méthode permet d'écrire la ligne d'un emplacement sous son nom lorsque l'emplacement est peint : skin équipé
-- (`skinName`, nil : d'origine, écrit `originLabel`), précédé du modèle quand l'emplacement a plusieurs armes
-- (« M9 Bayonet Couchant » ; un d'origine n'y donne que le modèle).
function InventoryScreenRules.slotLine(
	skinName: string?,
	originLabel: string,
	weaponName: string,
	weaponsInSlot: number
): string
	if weaponsInSlot > 1 then
		return if skinName then weaponName .. " " .. InventoryScreenRules.sentenceCase(skinName) else weaponName
	end
	return InventoryScreenRules.sentenceCase(skinName or originLabel)
end

return InventoryScreenRules
