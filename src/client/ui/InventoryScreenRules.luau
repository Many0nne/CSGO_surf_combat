-- Règles pures de l'Inventaire (#772, étape 2 ; docs/ui/refonte/SPEC.md sections 4 et 7) : teinte du décor par rareté,
-- noms affichés (capitales réservées aux titres), cartes d'une arme triées, filtres par rareté, double-clic.
-- Sans Instance (modules requis : UITheme, RarityTints, InventoryRules, ShopCatalog). Testées sous Lune
-- (tests/specs/InventoryScreenRules.spec.luau).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local InventoryRules = require(Shared:WaitForChild("InventoryRules"))
local RarityTints = require(Shared:WaitForChild("RarityTints"))
local ShopCatalog = require(Shared:WaitForChild("ShopCatalog"))
local UITheme = require(Shared:WaitForChild("UITheme"))

local InventoryScreenRules = {}

-- Filtres affichés à partir de ce nombre de cartes (SPEC section 7)
InventoryScreenRules.FILTER_MIN = 5
-- Deux activations d'une même carte plus rapprochées que ce délai (s) l'équipent
InventoryScreenRules.DOUBLE_CLICK = 0.4
-- Raretés, de la plus rare à la plus courante : ordre des cartes et des filtres
InventoryScreenRules.RARITY_ORDER = { "legendary", "exceptional", "rare", "common" }

-- Carte d'une arme : skin (nil : d'origine), rareté (id de ShopCatalog.RARITIES) et rang dans le catalogue
export type Entry = { skin: string?, rarity: string?, order: number }
-- Filtre de la grille : « all » ou une rareté, avec son nombre de cartes
export type Filter = { id: string, count: number }

-- Mots gardés avec leur capitale dans un nom passé en minuscules (noms propres, maquette sources/Inventaire)
local PROPER_WORDS = { CORDOUE = true }

local rank: { [string]: number } = {}
for index, id in InventoryScreenRules.RARITY_ORDER do
	rank[id] = #InventoryScreenRules.RARITY_ORDER - index + 1
end

local catalogOrder: { [string]: number } = {}
for index, entry in InventoryRules.ITEMS do
	catalogOrder[entry.id] = index
end

-- Cette méthode permet de donner la teinte du décor pour un skin (regardé ; hors Inventaire, le sniper équipé) lorsqu'il
-- change : celle de sa rareté (RarityTints), NeutralTint d'origine, sans rareté ou pour un id inconnu.
function InventoryScreenRules.tint(skinId: string?): Color3
	local item = skinId and InventoryRules.item(skinId)
	local rarity = if item and item.type == "skin" then ShopCatalog.rarityOf(item) else nil
	return (rarity and RarityTints[rarity.id]) or UITheme.Colors.NeutralTint
end

-- Cette méthode permet de donner la minuscule d'un caractère (point de code) lorsqu'un nom est passé en minuscules :
-- ASCII, capitales accentuées de Latin-1 (À à Þ, sauf ×) et Œ ; string.lower ne touche qu'à l'ASCII.
local function lowerCode(code: number): number
	if code >= 65 and code <= 90 then
		return code + 32
	elseif code >= 0xC0 and code <= 0xDE and code ~= 0xD7 then
		return code + 32
	elseif code == 0x152 then
		return 0x153
	end
	return code
end

-- Cette méthode permet de passer un texte en minuscules, lettres accentuées comprises, lorsqu'un nom du catalogue en
-- capitales est affiché hors d'un titre.
local function lower(text: string): string
	local out = {}
	for _, code in utf8.codes(text) do
		table.insert(out, utf8.char(lowerCode(code)))
	end
	return table.concat(out)
end

InventoryScreenRules.lower = lower

-- Cette méthode permet d'écrire un mot en minuscules sauf sa première lettre lorsqu'un nom est remis en casse de phrase.
local function capitalized(word: string): string
	local second = utf8.offset(word, 2)
	if not second then
		return word
	end
	return string.sub(word, 1, second - 1) .. lower(string.sub(word, second))
end

-- Cette méthode permet de mettre un nom du catalogue en capitales (« CUIR DE CORDOUE ») en casse de phrase (« Cuir de
-- Cordoue ») lorsqu'une carte, un filtre ou une ligne l'affiche (SPEC section 2 : capitales pour les titres seulement).
function InventoryScreenRules.sentenceCase(text: string): string
	local words = string.split(text, " ")
	for index, word in words do
		if index == 1 or PROPER_WORDS[word] then
			words[index] = capitalized(word)
		else
			words[index] = lower(word)
		end
	end
	return table.concat(words, " ")
end

-- Cette méthode permet de nommer un skin sur une carte ou une ligne (« Irezumi », « D'origine » sans skin) lorsque
-- l'Inventaire l'affiche ; `name` est le nom du catalogue, en capitales.
function InventoryScreenRules.skinLabel(name: string?): string
	if not name or name == "" then
		return "D'origine"
	end
	return InventoryScreenRules.sentenceCase(name)
end

-- Cette méthode permet de nommer une arme (« AWP », « M9 Bayonet », « Miasma ») lorsque l'Inventaire l'affiche : un mot
-- de plus de trois lettres tout en capitales passe en casse de phrase, un sigle court (AWP) reste tel quel.
function InventoryScreenRules.weaponLabel(name: string): string
	local words = string.split(name, " ")
	for index, word in words do
		if utf8.len(word) and (utf8.len(word) :: number) > 3 and lower(word) ~= word and string.upper(word) == word then
			words[index] = capitalized(word)
		end
	end
	return table.concat(words, " ")
end

-- Cette méthode permet de donner le nom court d'une arme sur son emplacement (« M9 » pour « M9 Bayonet ») lorsque la
-- colonne de gauche écrit l'arme équipée : son premier mot.
function InventoryScreenRules.shortWeapon(name: string): string
	return string.split(InventoryScreenRules.weaponLabel(name), " ")[1]
end

-- Cette méthode permet de savoir si une arme a des skins au catalogue lorsque l'Inventaire nomme son rendu : sans skin
-- (Karambit), le grand nom est celui de l'arme et la ligne dit « D'origine ».
function InventoryScreenRules.hasCatalogSkins(weaponId: string): boolean
	for _, entry in InventoryRules.ITEMS do
		if entry.type == "skin" and entry.weapon == weaponId then
			return true
		end
	end
	return false
end

-- Ordre des modèles d'un emplacement dans la colonne (maquette Inv-Couteau : M9 Bayonet, Karambit, Balisong, Miasma) ;
-- un modèle absent de cette liste vient après, par nom de Tool
InventoryScreenRules.MODEL_ORDER = { "weapon.m9bayonet", "weapon.karambit", "weapon.balisong", "weapon.miasma" }

-- Cette méthode permet de lister les modèles possédés d'un emplacement (couteaux) dans l'ordre de la maquette lorsque
-- la colonne de gauche les montre sous leur emplacement.
function InventoryScreenRules.models(owned: InventoryRules.Owned, slot: InventoryRules.Slot): { InventoryRules.Item }
	local list = InventoryRules.weaponsForSlot(owned, slot)
	local function position(item: InventoryRules.Item): number
		return table.find(InventoryScreenRules.MODEL_ORDER, item.id) or math.huge
	end
	table.sort(list, function(a, b)
		local pa, pb = position(a), position(b)
		if pa ~= pb then
			return pa < pb
		end
		return (a.tool or a.id) < (b.tool or b.id)
	end)
	return list
end

-- Cette méthode permet de lister les cartes d'une arme (d'origine, puis ses skins possédés avec leur rareté) lorsque
-- l'Inventaire construit sa grille ; non triées.
function InventoryScreenRules.entries(owned: InventoryRules.Owned, weaponId: string): { Entry }
	local list: { Entry } = { { skin = nil, rarity = nil, order = 0 } }
	for _, skin in InventoryRules.skinsFor(owned, weaponId) do
		local rarity = ShopCatalog.rarityOf(skin)
		table.insert(
			list,
			{ skin = skin.id, rarity = rarity and rarity.id, order = catalogOrder[skin.id] or math.huge }
		)
	end
	return list
end

-- Cette méthode permet de trier les cartes d'une arme lorsque la grille se construit (décision de l'utilisateur) :
-- d'origine, puis l'équipée, puis du plus rare au plus courant, dans l'ordre du catalogue à rareté égale.
function InventoryScreenRules.sort(list: { Entry }, equippedSkin: string?): { Entry }
	table.sort(list, function(a, b)
		if (a.skin == nil) ~= (b.skin == nil) then
			return a.skin == nil
		end
		local aEquipped = equippedSkin ~= nil and a.skin == equippedSkin
		local bEquipped = equippedSkin ~= nil and b.skin == equippedSkin
		if aEquipped ~= bEquipped then
			return aEquipped
		end
		local aRank = if a.rarity then rank[a.rarity] or 0 else 0
		local bRank = if b.rarity then rank[b.rarity] or 0 else 0
		if aRank ~= bRank then
			return aRank > bRank
		end
		return a.order < b.order
	end)
	return list
end

-- Cette méthode permet de lister les filtres d'une grille (Tous, puis chaque rareté présente avec son nombre, de la plus
-- rare à la plus courante) lorsqu'elle compte assez de cartes ; liste vide en dessous de FILTER_MIN.
function InventoryScreenRules.filters(list: { Entry }): { Filter }
	if #list < InventoryScreenRules.FILTER_MIN then
		return {}
	end
	local counts: { [string]: number } = {}
	for _, entry in list do
		if entry.rarity then
			counts[entry.rarity] = (counts[entry.rarity] or 0) + 1
		end
	end
	local filters: { Filter } = { { id = "all", count = #list } }
	for _, id in InventoryScreenRules.RARITY_ORDER do
		if counts[id] then
			table.insert(filters, { id = id, count = counts[id] })
		end
	end
	return filters
end

-- Cette méthode permet de savoir si une carte passe le filtre actif lorsque la grille est filtrée (« all » : toutes ;
-- une rareté : la carte d'origine, sans rareté, est écartée).
function InventoryScreenRules.matches(entry: Entry, filterId: string): boolean
	return filterId == "all" or entry.rarity == filterId
end

-- Cette méthode permet de savoir si une activation de carte est un double-clic (même carte activée il y a moins de
-- DOUBLE_CLICK s) lorsqu'elle est cliquée ou touchée.
function InventoryScreenRules.isDoubleClick(previous: number?, now: number): boolean
	return previous ~= nil and now - previous >= 0 and now - previous < InventoryScreenRules.DOUBLE_CLICK
end

return InventoryScreenRules
