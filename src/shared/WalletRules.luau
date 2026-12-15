-- Règles pures des deux monnaies du jeu (#736, après les crédits de #391, #396) : dollars gagnés en jouant, gemmes
-- achetées en Robux. Montants valides, solde de départ, format du portefeuille (clé `wallet` de l'enregistrement de
-- l'inventaire, DataStore `PlayerInventory_v1`), relecture tolérante, lots de gains d'une session, débit et crédit dans
-- une monnaie, attributs lus par le client et affichage. Utilisées par le serveur (InventoryRules, InventoryStore,
-- WalletStore) et le client (LocalWallet), testées (tests/specs/WalletRules.spec.luau).
--
-- Deux soldes indépendants, jamais convertis l'un dans l'autre : `dollars` (gains en jouant, doublons remboursés) et
-- `gems` (reçus Robux, plus tard missions et paliers). Un gain en dollars ne réécrit pas le solde : la session envoie
-- ses gains par lots numérotés (`Batch`) et la fusion (`applyBatches`, appelée dans l'UpdateAsync de l'inventaire) les
-- ajoute. Deux serveurs qui écrivent le même joueur additionnent leurs gains ; un lot renvoyé après une écriture passée
-- mais signalée en échec n'est pas compté deux fois (`writes` : dernier lot appliqué des sessions les plus récentes).
-- Un débit, lui, se décide sur le solde stocké, dans l'écriture même (`debit`) : un solde stocké n'est jamais négatif.
-- Récompense du jour (#616) : dernier jour UTC récupéré (`rewardDay`, 0 si jamais). Reçus Robux traités (`receipts`,
-- PurchaseId de #395, liste bornée) : posés pour ReceiptRules, sans logique ici.
local WalletRules = {}

export type Currency = "dollars" | "gems"
-- Lot de gains en dollars envoyé par une session : numéro croissant dans la session, dollars (positifs ou nuls : gains en
-- jouant, doublons remboursés, debug). Les lots ne sont jamais stockés (seulement les marques `writes`).
export type Batch = { seq: number, dollars: number }
export type WriteMark = { session: string, seq: number }
export type Wallet = {
	dollars: number,
	gems: number,
	rewardDay: number,
	receipts: { string },
	writes: { WriteMark },
}

WalletRules.DOLLARS = "dollars" :: Currency
WalletRules.GEMS = "gems" :: Currency
-- Unité affichée après un montant (« 20 000 $ », « 100 GEMMES »)
WalletRules.UNITS = { dollars = "$", gems = "GEMMES" } :: { [Currency]: string }
-- Jeton des prix du shop (masqué, #744) : jeton en laiton frappé d'un réticule, en couleur (pas teinté).
-- assets/ui/credits/jeton_credit.png (tools/ui/make_credit_icon.py, Decal 103980310535300 ; ci-dessous l'id de l'image
-- contenue dans le Decal). À remplacer par une icône par monnaie quand le shop revient (#730)
WalletRules.ICON = "rbxassetid://133766247138455"
-- Icône des dollars (#752, choisie par l'utilisateur au Creator Store) : liasse de billets verte ceinturée d'orange,
-- liseré sombre, image carrée. Decal 92551349837161 « dinheiro » ; ci-dessous l'id de l'image contenue dans le Decal
WalletRules.DOLLAR_ICON = "rbxassetid://99926930625580"
-- Solde d'un nouveau joueur, dans chaque monnaie
WalletRules.STARTING_BALANCE = 0
-- Crédits d'avant #736 par gemme (taux des packs : 500 crédits → 100 gemmes), pour convertir les crédits achetés
WalletRules.LEGACY_CREDITS_PER_GEM = 5
-- Plafond de chaque solde : au-delà, un gain est écrêté (garde-fou contre un montant aberrant, loin de tout gain prévu :
-- ~50 000 manches au plafond de manche)
WalletRules.MAX_BALANCE = 999_999_999_999
-- Sessions dont le dernier lot appliqué est retenu (les plus récentes) : de quoi reconnaître un lot renvoyé, même si
-- d'autres sessions écrivent la même clé entre-temps (#408). Borne appliquée à l'écriture, pas un champ
WalletRules.MAX_WRITE_MARKS = 32
-- Reçus Robux retenus (les plus récents, #395) et longueur maximale d'un PurchaseId relu
WalletRules.MAX_RECEIPTS = 100
WalletRules.MAX_RECEIPT_LENGTH = 64

-- Cette méthode permet de savoir si une valeur est un solde valide (entier positif ou nul, fini, sous le plafond)
-- lorsqu'un enregistrement est relu ou un attribut décodé.
function WalletRules.isBalance(value: any): boolean
	return type(value) == "number" and value >= 0 and value <= WalletRules.MAX_BALANCE and value == math.floor(value)
end

-- Cette méthode permet de savoir si un montant à ajouter ou retirer est valide (entier strictement positif, fini, sous
-- le plafond) lorsqu'un système serveur demande un gain ou une dépense.
function WalletRules.isAmount(value: any): boolean
	return WalletRules.isBalance(value) and value > 0
end

-- Cette méthode permet de savoir si une valeur désigne une des deux monnaies lorsqu'un prix ou une dépense est vérifié.
function WalletRules.isCurrency(value: any): boolean
	return value == WalletRules.DOLLARS or value == WalletRules.GEMS
end

-- Cette méthode permet de savoir si un numéro (lot, jour) relu est valide (entier positif ou nul, fini).
local function isCount(value: any): boolean
	return type(value) == "number" and value >= 0 and value == math.floor(value) and value < math.huge
end

-- Cette méthode permet de ramener un solde dans [0, MAX_BALANCE] lorsqu'un écart est appliqué.
function WalletRules.clamp(balance: number): number
	return math.clamp(balance, 0, WalletRules.MAX_BALANCE)
end

-- Cette méthode permet de créer le portefeuille d'un joueur qui n'en a pas encore (nouveau joueur, enregistrement
-- d'avant #396 ou portefeuille de crédits d'avant #736).
function WalletRules.empty(): Wallet
	return {
		dollars = WalletRules.STARTING_BALANCE,
		gems = WalletRules.STARTING_BALANCE,
		rewardDay = 0,
		receipts = {},
		writes = {},
	}
end

-- Cette méthode permet de savoir si un portefeuille relu est réécrivable : absent, portefeuille de crédits d'avant #736
-- (ni `dollars` ni `gems`, mais ses deux compteurs `earned` et `purchased` valides : `purchased` converti en gemmes), ou
-- deux soldes valides ; champs facultatifs du bon type. Toute autre forme coupe la sauvegarde (jamais écrasée).
function WalletRules.isWritable(raw: any): boolean
	if raw == nil then
		return true
	end
	if type(raw) ~= "table" then
		return false
	end
	local legacy = raw.dollars == nil
		and raw.gems == nil
		and WalletRules.isBalance(raw.earned)
		and WalletRules.isBalance(raw.purchased)
	if not legacy and not (WalletRules.isBalance(raw.dollars) and WalletRules.isBalance(raw.gems)) then
		return false
	end
	return (raw.rewardDay == nil or isCount(raw.rewardDay))
		and (raw.receipts == nil or type(raw.receipts) == "table")
		and (raw.writes == nil or type(raw.writes) == "table")
end

-- Cette méthode permet de relire les marques de lots appliqués lorsqu'un portefeuille est relu : seules les entrées
-- bien formées, dans l'ordre (la plus récente en dernier).
local function readMarks(raw: any): { WriteMark }
	local marks: { WriteMark } = {}
	if type(raw) == "table" then
		for _, mark in ipairs(raw) do
			if type(mark) == "table" and type(mark.session) == "string" and isCount(mark.seq) then
				table.insert(marks, { session = mark.session, seq = mark.seq })
			end
		end
	end
	return marks
end

-- Cette méthode permet de relire les reçus traités lorsqu'un portefeuille est relu : PurchaseId (chaînes courtes) dans
-- l'ordre, les MAX_RECEIPTS plus récents.
local function readReceipts(raw: any): { string }
	local receipts: { string } = {}
	if type(raw) == "table" then
		for _, id in ipairs(raw) do
			if type(id) == "string" and #id > 0 and #id <= WalletRules.MAX_RECEIPT_LENGTH then
				table.insert(receipts, id)
			end
		end
	end
	while #receipts > WalletRules.MAX_RECEIPTS do
		table.remove(receipts, 1)
	end
	return receipts
end

-- Cette méthode permet de donner les gemmes dues pour les crédits achetés d'un portefeuille d'avant #736 (`purchased`
-- ÷ LEGACY_CREDITS_PER_GEM, arrondi au supérieur) lorsqu'il est relu ; 0 s'il n'est pas de ce format (les crédits gagnés
-- ne sont pas convertis).
function WalletRules.legacyGems(raw: any): number
	if type(raw) ~= "table" or raw.dollars ~= nil or raw.gems ~= nil or not WalletRules.isBalance(raw.purchased) then
		return 0
	end
	return math.min(math.ceil(raw.purchased / WalletRules.LEGACY_CREDITS_PER_GEM), WalletRules.MAX_BALANCE)
end

-- Cette méthode permet de lire un portefeuille (copie assainie) lorsqu'un enregistrement est chargé, fusionné ou vient
-- d'être écrit : absent ou illisible → portefeuille de départ ; crédits d'avant #736 → crédits achetés convertis en
-- gemmes (÷ 5), crédits gagnés perdus, reçus et marques gardés.
function WalletRules.read(raw: any): Wallet
	if raw == nil or not WalletRules.isWritable(raw) then
		return WalletRules.empty()
	end
	return {
		dollars = if raw.dollars ~= nil then raw.dollars else WalletRules.STARTING_BALANCE,
		gems = if raw.gems ~= nil then raw.gems else WalletRules.legacyGems(raw),
		rewardDay = if raw.rewardDay ~= nil then raw.rewardDay else 0,
		receipts = readReceipts(raw.receipts),
		writes = readMarks(raw.writes),
	}
end

-- Cette méthode permet de lire le solde d'une monnaie d'un portefeuille lorsqu'il est publié ou vérifié.
function WalletRules.balance(wallet: Wallet, currency: Currency): number
	return if currency == WalletRules.GEMS then wallet.gems else wallet.dollars
end

-- Cette méthode permet de lire le numéro du dernier lot appliqué d'une session dans un portefeuille ; 0 si aucun.
function WalletRules.appliedSeq(wallet: Wallet, session: string): number
	for _, mark in wallet.writes do
		if mark.session == session then
			return mark.seq
		end
	end
	return 0
end

-- Cette méthode permet d'ajouter aux dollars les lots d'une session plus récents que sa marque, puis d'avancer la marque
-- à `upTo`, lorsque l'UpdateAsync fusionne ; pure, renvoie une copie (solde écrêté au plafond).
function WalletRules.applyBatches(wallet: Wallet, session: string, batches: { Batch }, upTo: number): Wallet
	local result = WalletRules.read(wallet)
	local applied = WalletRules.appliedSeq(result, session)
	local gained = 0
	for _, batch in batches do
		if batch.seq > applied and batch.dollars > 0 then
			gained += batch.dollars
		end
	end
	result.dollars = WalletRules.clamp(result.dollars + gained)
	if upTo > applied then
		for i, mark in result.writes do
			if mark.session == session then
				table.remove(result.writes, i)
				break
			end
		end
		table.insert(result.writes, { session = session, seq = upTo })
		while #result.writes > WalletRules.MAX_WRITE_MARKS do
			table.remove(result.writes, 1)
		end
	end
	return result
end

-- Cette méthode permet de débiter un portefeuille dans une monnaie lorsqu'une transaction paie (achat, debug) ; nil et
-- "insufficient" si ce solde ne suffit pas, "invalid" si le montant ou la monnaie ne sont pas valides. Pure : copie.
function WalletRules.debit(wallet: Wallet, amount: number, currency: Currency): (Wallet?, string?)
	if not (WalletRules.isAmount(amount) and WalletRules.isCurrency(currency)) then
		return nil, "invalid"
	end
	if WalletRules.balance(wallet, currency) < amount then
		return nil, "insufficient"
	end
	local result = WalletRules.read(wallet)
	if currency == WalletRules.GEMS then
		result.gems -= amount
	else
		result.dollars -= amount
	end
	return result
end

-- Cette méthode permet de créditer un portefeuille dans une monnaie lorsqu'une transaction donne (reçu Robux, doublon,
-- récompense), écrêté au plafond du solde ; pure, renvoie la copie et le montant réellement ajouté.
function WalletRules.credit(wallet: Wallet, amount: number, currency: Currency): (Wallet, number)
	local result = WalletRules.read(wallet)
	if not (WalletRules.isAmount(amount) and WalletRules.isCurrency(currency)) then
		return result, 0
	end
	local added = math.min(amount, math.max(WalletRules.MAX_BALANCE - WalletRules.balance(result, currency), 0))
	if currency == WalletRules.GEMS then
		result.gems += added
	else
		result.dollars += added
	end
	return result, added
end

-- Lecture côté client : attributs informatifs du Player (nombres entiers), posés par le serveur (InventoryStore) une
-- fois l'inventaire lu, puis à chaque changement ; jamais relus par le serveur. Absents : pas (encore) chargés.
WalletRules.ATTRIBUTE = "Dollars"
WalletRules.GEMS_ATTRIBUTE = "Gems"

-- Cette méthode permet de donner l'attribut du Player qui porte le solde d'une monnaie lorsqu'il est publié ou lu.
function WalletRules.attributeOf(currency: Currency): string
	return if currency == WalletRules.GEMS then WalletRules.GEMS_ATTRIBUTE else WalletRules.ATTRIBUTE
end

-- Cette méthode permet de relire un attribut de solde du Player lorsque le menu ou le shop l'affichent ; nil (non
-- chargé) si l'attribut est absent ou invalide, jamais 0 par défaut.
function WalletRules.decode(value: any): number?
	return if WalletRules.isBalance(value) then value else nil
end

-- Cette méthode permet d'écrire un montant avec une espace tous les trois chiffres (« 12 500 ») lorsqu'un solde ou un
-- prix est affiché ; nil (non chargé) → « — ».
function WalletRules.format(amount: number?): string
	if amount == nil then
		return "—"
	end
	local digits = string.format("%.0f", amount)
	local out = string.reverse((string.gsub(string.reverse(digits), "(%d%d%d)", "%1 ")))
	return (string.gsub(out, "^ ", ""))
end

-- Cette méthode permet d'écrire un montant suivi de son unité (« 20 000 $ », « 100 GEMMES ») lorsqu'un prix ou un gain
-- est affiché ; nil (non chargé) → « — $ ».
function WalletRules.label(amount: number?, currency: Currency): string
	return WalletRules.format(amount) .. " " .. WalletRules.UNITS[currency]
end

return WalletRules
