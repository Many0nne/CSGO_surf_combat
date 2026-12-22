-- Règles pures de l'écran Shop en charte « Podium » (maquette F-Shop, docs/ui.md « Shop (charte Podium) ») : groupes de
-- caisses par monnaie et leur place dans la colonne, compte des skins possédés, chances par rareté de la légende,
-- remboursement d'un doublon, état d'ACHETER. Testées dans ShopScreenRules.spec.
local ShopScreenRules = {}

export type Group = { currency: string, label: string, indices: { number } }
export type GroupLayout = { labelTop: number, rows: { number } }
export type Odds = { rarity: string, hundredths: number }
export type BuyInput = { busy: boolean, buying: boolean, complete: boolean, region: boolean }
export type BuyState = { enabled: boolean, buying: boolean, tag: string? }

-- Cotes de la liste (px à 1080p, F-Shop.html), relatives au haut de la colonne (y 126) : titre (51) + 9 + 15 d'écart
ShopScreenRules.LIST_TOP = 75
ShopScreenRules.LABEL_HEIGHT = 33 -- libellé du groupe (Oswald 600 21, interligne normal)
ShopScreenRules.LABEL_GAP = 9
ShopScreenRules.ROW_HEIGHT = 87
ShopScreenRules.ROW_GAP = 9
ShopScreenRules.GROUP_GAP = 27 -- marge du groupe (12) + écart de la colonne (15)

-- Ordre de la maquette : caisses en dollars, puis en gemmes
local GROUPS = {
	{ currency = "dollars", label = "CAISSES EN DOLLARS" },
	{ currency = "gems", label = "CAISSES EN GEMMES" },
}
-- Raretés de la légende, de la plus rare à la plus courante (maquette : ◆◆◆◆ 0,5 % … ◆ 85 %)
local ODDS_ORDER = { "legendary", "exceptional", "rare", "common" }

ShopScreenRules.ALL_OWNED = "TOUT OBTENU"
ShopScreenRules.REGION = "INDISPONIBLE DANS TA RÉGION"

-- Cette méthode permet de ranger les caisses en vente par monnaie (dollars puis gemmes, ordre du catalogue dans chaque
-- groupe) lorsque la colonne du shop se construit ; un groupe sans caisse n'est pas affiché. `currencyOf(i)` donne la
-- monnaie de la caisse `i`.
function ShopScreenRules.groups(count: number, currencyOf: (number) -> string): { Group }
	local result = {}
	for _, def in GROUPS do
		local indices = {}
		for i = 1, count do
			if currencyOf(i) == def.currency then
				table.insert(indices, i)
			end
		end
		if #indices > 0 then
			table.insert(result, { currency = def.currency, label = def.label, indices = indices })
		end
	end
	return result
end

-- Cette méthode permet de placer les libellés et les lignes des groupes dans la colonne (haut de chaque élément, px
-- depuis le haut de la colonne) lorsque la colonne du shop se construit.
function ShopScreenRules.layout(groups: { Group }): ({ GroupLayout }, number)
	local result = {}
	local y = ShopScreenRules.LIST_TOP
	for _, group in groups do
		local rows = {}
		local rowY = y + ShopScreenRules.LABEL_HEIGHT + ShopScreenRules.LABEL_GAP
		for k in group.indices do
			rows[k] = rowY + (k - 1) * (ShopScreenRules.ROW_HEIGHT + ShopScreenRules.ROW_GAP)
		end
		table.insert(result, { labelTop = y, rows = rows })
		y = rows[#rows] + ShopScreenRules.ROW_HEIGHT + ShopScreenRules.GROUP_GAP
	end
	return result, y
end

-- Cette méthode permet de compter les skins d'une caisse déjà possédés lorsque l'en-tête du contenu (« 8 / 10 POSSÉDÉS »)
-- se peint ; renvoie le nombre possédé et le total.
function ShopScreenRules.ownedCount(skins: { string }, owned: { [string]: boolean }): (number, number)
	local n = 0
	for _, skin in skins do
		if owned[skin] then
			n += 1
		end
	end
	return n, #skins
end

-- Cette méthode permet de donner la chance de chaque rareté présente dans une caisse (somme des chances de ses skins, en
-- centièmes de pour cent) de la plus rare à la plus courante lorsque la légende du contenu se peint ; `rarities[i]` et
-- `hundredths[i]` décrivent le skin `i`.
function ShopScreenRules.rarityOdds(rarities: { string }, hundredths: { number }): { Odds }
	local totals: { [string]: number } = {}
	for i, rarity in rarities do
		totals[rarity] = (totals[rarity] or 0) + (hundredths[i] or 0)
	end
	local result = {}
	for _, rarity in ODDS_ORDER do
		if totals[rarity] then
			table.insert(result, { rarity = rarity, hundredths = totals[rarity] })
		end
	end
	return result
end

-- Cette méthode permet de caler le défilement de la grille du contenu sur une rangée entière (#730) lorsqu'il s'arrête :
-- la rangée la plus proche, mais au moins une rangée dans le sens du mouvement depuis la dernière position de repos
-- `rest` (un cran de molette plus court qu'une rangée avance quand même, un cran plus long n'en saute pas deux) ;
-- bornée à [0, maxY].
function ShopScreenRules.snapRow(y: number, rest: number, pitch: number, maxY: number): number
	if pitch <= 0 then
		return math.clamp(y, 0, math.max(maxY, 0))
	end
	local nearest = math.floor(y / pitch + 0.5)
	local restRow = math.floor(rest / pitch + 0.5)
	local target = nearest
	if y > rest + 0.5 then
		target = math.max(nearest, restRow + 1)
	elseif y < rest - 0.5 then
		target = math.min(nearest, restRow - 1)
	end
	return math.clamp(target * pitch, 0, math.max(maxY, 0))
end

-- Cette méthode permet de donner le plus petit et le plus grand remboursement d'un doublon (dollars) parmi les raretés
-- d'une caisse lorsque la ligne sous son nom l'écrit ; 0, 0 sans rareté.
function ShopScreenRules.refundRange(amounts: { number }): (number, number)
	local low, high = math.huge, 0
	for _, amount in amounts do
		low = math.min(low, amount)
		high = math.max(high, amount)
	end
	if #amounts == 0 then
		return 0, 0
	end
	return low, high
end

-- Cette méthode permet de décider l'état d'ACHETER lorsque la caisse, l'inventaire, la restriction ou une demande change :
-- actif sauf pendant une demande, tout le contenu possédé ou joueur restreint ; étiquette « TOUT OBTENU » ou de la
-- région (prioritaire), jamais pendant l'achat (le bouton dit alors « ACHAT… »).
function ShopScreenRules.buyState(input: BuyInput): BuyState
	local tag = if input.region then ShopScreenRules.REGION elseif input.complete then ShopScreenRules.ALL_OWNED else nil
	return {
		enabled = not (input.busy or input.complete or input.region),
		buying = input.buying,
		tag = if input.buying then nil else tag,
	}
end

-- Roulette d'ouverture (décision de l'utilisateur, 20/12 : à la place de la salle 3D) : une bande de cartes défile,
-- ralentit et s'arrête sur le skin tiré par le serveur. 4 s au total : défilement jusqu'à l'arrêt visible
-- (rouletteSettle), ROULETTE_HOLD d'arrêt sur le gagnant, puis l'écran de résultat
-- Plein écran (retour de l'utilisateur, 20/12) : assez de cartes de chaque côté du repère pour couvrir la moitié d'un
-- écran 32:9 au départ comme à l'arrêt (ShopScreenRules.rouletteReach)
ShopScreenRules.ROULETTE_COUNT = 33 -- cartes de la bande
ShopScreenRules.ROULETTE_WINNER = 27 -- place du gagnant : des cartes restent visibles après lui à l'arrêt
ShopScreenRules.ROULETTE_LEAD = 5 -- cartes à gauche du repère au départ
-- 4 s au total (retour de l'utilisateur, 20/12 : « elle s'arrête assez vite sur le dernier ») : la fin du ralentissement
-- s'allonge (courbe d'ordre 5 au lieu de 4 : approche de la dernière carte en ~1,6 s au lieu de ~0,9 s), la course
-- ne s'étire pas uniformément ; 5 s au plus. ROULETTE_ROLL est la longueur de la courbe : ses dernières fractions de
-- pixel ne se voient pas (un décalage d'UDim est entier, vu en Studio : bande immobile 0,5 s avant la fin), l'arrêt
-- visible vient à rouletteSettle (~3,5 s)
ShopScreenRules.ROULETTE_ROLL = 4.08
ShopScreenRules.ROULETTE_HOLD = 0.5
ShopScreenRules.ROULETTE_EASE = 5 -- ordre de la courbe en sortie (4 avant : arrêt trop vite sur le gagnant)
ShopScreenRules.ROULETTE_JITTER = 0.35 -- arrêt décalé du centre de la carte gagnante, en part de sa largeur au plus
ShopScreenRules.ROULETTE_SETTLE_PX = 0.5 -- reste à parcourir sous lequel la bande ne bouge plus à l'écran

-- Cette méthode permet de composer la bande de la roulette lorsque l'ouverture commence : chaque place reçoit un skin de
-- la caisse tiré au hasard selon les poids (`weights[i]` pour `pool[i]`, les chances affichées), sauf la place du
-- gagnant, laissée vide (nil) tant que le serveur n'a pas répondu ; `roll()` rend un nombre dans [0, 1). Décor seul :
-- le skin obtenu est celui du serveur.
function ShopScreenRules.rouletteStrip(pool: { string }, weights: { number }, roll: () -> number): { string? }
	local total = 0
	for i in pool do
		total += math.max(weights[i] or 0, 0)
	end
	local strip: { string? } = {}
	for slot = 1, ShopScreenRules.ROULETTE_COUNT do
		if slot ~= ShopScreenRules.ROULETTE_WINNER and #pool > 0 then
			local target = roll() * total
			local chosen = pool[#pool]
			local cumulative = 0
			for i, skin in pool do
				cumulative += math.max(weights[i] or 0, 0)
				if target < cumulative then
					chosen = skin
					break
				end
			end
			strip[slot] = chosen
		end
	end
	return strip
end

-- Cette méthode permet de donner la distance totale parcourue par la bande (px de maquette) pour que la carte gagnante
-- s'arrête sous le repère, décalée de `jitter` (part de la largeur d'une carte, bornée à ROULETTE_JITTER) lorsque la
-- roulette démarre ; `pitch` : largeur d'une carte plus l'écart.
function ShopScreenRules.rouletteDistance(pitch: number, cardWidth: number, jitter: number): number
	local bound = ShopScreenRules.ROULETTE_JITTER
	local shift = math.clamp(jitter, -bound, bound) * cardWidth
	return (ShopScreenRules.ROULETTE_WINNER - 1 - ShopScreenRules.ROULETTE_LEAD) * pitch + shift
end

-- Cette méthode permet de donner la distance déjà parcourue par la bande au temps `t` (s) de la roulette lorsque elle
-- est peinte à chaque image : départ rapide, ralentissement continu jusqu'à l'arrêt à ROULETTE_ROLL (courbe en sortie
-- d'ordre ROULETTE_EASE), puis immobile.
function ShopScreenRules.rouletteOffset(t: number, distance: number): number
	local x = math.clamp(t / ShopScreenRules.ROULETTE_ROLL, 0, 1)
	return distance * (1 - (1 - x) ^ ShopScreenRules.ROULETTE_EASE)
end

-- Cette méthode permet de donner jusqu'où la bande couvre l'écran de part et d'autre du repère (px de maquette) lorsque
-- ses cotes sont choisies : à gauche au départ, à droite à l'arrêt (décalage du gagnant le plus défavorable compris).
-- Chaque valeur doit dépasser la demi-largeur de l'écran le plus large visé, sinon un vide se voit au bord.
function ShopScreenRules.rouletteReach(pitch: number, cardWidth: number): (number, number)
	local left = ShopScreenRules.ROULETTE_LEAD * pitch + cardWidth / 2
	local right = (ShopScreenRules.ROULETTE_COUNT - ShopScreenRules.ROULETTE_WINNER) * pitch
		+ cardWidth / 2
		- ShopScreenRules.ROULETTE_JITTER * cardWidth
	return left, right
end

-- Cette méthode permet de donner le temps (s) où la bande s'arrête à l'écran (il lui reste moins de ROULETTE_SETTLE_PX
-- à parcourir sur `distance`) lorsque la roulette montre l'anneau du gagnant ; ROULETTE_ROLL au plus.
function ShopScreenRules.rouletteSettle(distance: number): number
	if distance <= ShopScreenRules.ROULETTE_SETTLE_PX then
		return 0
	end
	local left = (ShopScreenRules.ROULETTE_SETTLE_PX / distance) ^ (1 / ShopScreenRules.ROULETTE_EASE)
	return ShopScreenRules.ROULETTE_ROLL * (1 - left)
end

-- Cette méthode permet de savoir si la roulette est finie (arrêt visible de la bande sur `distance`, puis ROULETTE_HOLD
-- sur le gagnant) au temps `t` lorsque l'écran de résultat doit prendre la suite.
function ShopScreenRules.rouletteDone(t: number, distance: number): boolean
	return t >= ShopScreenRules.rouletteSettle(distance) + ShopScreenRules.ROULETTE_HOLD
end

-- Cette méthode permet de savoir si un nom en capitales a une capitale accentuée (UTF-8 À à Þ : ÉPURE, ÉMAIL) lorsque
-- le grand nom du résultat se place (son accent monte au-dessus des capitales).
function ShopScreenRules.hasAccentedCapital(text: string): boolean
	return string.find(text, "\195[\128-\158]") ~= nil
end

export type Result = {
	badge: string,
	signal: boolean, -- pastille jaune (NOUVEAU), sinon blanche
	line: string,
	lineArgs: { [string]: any }?,
	equip: boolean, -- bouton principal ÉQUIPER (skin nouveau), sinon VOIR L'INVENTAIRE
}

-- Cette méthode permet de composer l'écran de résultat d'une ouverture (maquette U-Ouverture) lorsque le skin tiré
-- s'affiche : `added` vrai (nouveau), faux (doublon, `refund` dollars rendus par un achat, 0 pour l'ouverture de test)
-- ou nil (achat rejoué au verdict inconnu, #400 : ni NOUVEAU ni DOUBLON affirmés). `refundText` : montant mis en forme.
function ShopScreenRules.result(added: boolean?, refund: number, refundText: string): Result
	if added == nil then
		return { badge = "ACHAT ÉCRIT", signal = false, line = "Le skin est dans ton inventaire", equip = false }
	elseif added then
		return { badge = "NOUVEAU", signal = true, line = "Ajouté à ton inventaire", equip = true }
	elseif refund > 0 then
		return {
			badge = "DOUBLON",
			signal = false,
			line = "Tu l'avais déjà · +{amount} $ remboursés",
			lineArgs = { amount = refundText },
			equip = false,
		}
	end
	return { badge = "DOUBLON", signal = false, line = "Tu l'avais déjà, il reste dans ton inventaire", equip = false }
end

-- Cette méthode permet de choisir l'écran analytics du shop lorsque le client relève son écran (#527) : fenêtre des
-- packs, ouverture, puis détail d'une caisse dès que le joueur en a choisi une (la page s'ouvre sur la première).
-- Renvoie la clé de `AnalyticsRules.Screen`.
function ShopScreenRules.analyticsKey(packsOpen: boolean, opening: boolean, picked: boolean): string
	if packsOpen then
		return "CREDIT_PACKS"
	elseif opening then
		return "CRATE_OPENING"
	elseif picked then
		return "SHOP_DETAIL"
	end
	return "SHOP"
end

return ShopScreenRules
