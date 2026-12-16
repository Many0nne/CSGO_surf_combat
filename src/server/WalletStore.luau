-- Soldes des joueurs dans les deux monnaies (#391, dollars et gemmes depuis #736) : façade sur l'enregistrement de
-- l'inventaire (#396), qui garde le portefeuille dans `PlayerInventory_v1` (clé `wallet`) pour qu'un achat écrive
-- soldes et objets ensemble. Règles pures dans `WalletRules`, stockage et écritures dans `InventoryStore`.
-- Seul le serveur change un solde : `addDollars` (gain) et `spend` (dépense) ; les gemmes n'arrivent que par une
-- transaction (reçu Robux, ReceiptRules). Aucun remote n'en donne le droit au client, qui lit les attributs informatifs
-- `Dollars` et `Gems` du Player (LocalWallet).
-- Un gain en dollars part avec la prochaine écriture de l'inventaire (lot numéroté, quelques secondes plus tard) ; une
-- dépense s'écrit tout de suite (`InventoryStore.transact`) et n'aboutit que si le solde stocké suffit : `spend` attend
-- l'écriture et rend son issue. Un achat qui donne aussi un objet (#393) appelle directement `InventoryStore.transact`.
-- Studio : attributs Player `DebugDollars` et `DebugGems` (nombre, posé en contexte serveur) ajoutés au solde (négatif :
-- retiré), puis remis à nil ; sans accès aux API (chargement en échec), le portefeuille devient un portefeuille de
-- session, jamais sauvegardé.
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WalletRules = require(ReplicatedStorage.Shared.WalletRules)
local InventoryStore = require(ServerScriptService.Server.InventoryStore)
local TransactOutcome = require(ServerScriptService.Server.TransactOutcome)

-- Attribut de debug de Studio par monnaie
local DEBUG_REWARD_ATTRIBUTE = "DebugDailyReward"
local DEBUG_ATTRIBUTES = {
	dollars = "DebugDollars",
	gems = "DebugGems",
	rewardDay = DEBUG_REWARD_ATTRIBUTE,
} :: { [string]: string }

-- Issue d'une dépense : débitée (`ok`), solde stocké insuffisant (`insufficient`), solde pas chargé ou pas
-- sauvegardable (`loading`), écriture en échec (`failed`, rien de débité), montant invalide (`invalid`)
export type SpendStatus = "ok" | "insufficient" | "loading" | "failed" | "invalid"

local WalletStore = {}

-- Cette méthode permet de lire le solde d'une monnaie d'un joueur (stocké, plus les dollars pas encore écrits) lorsqu'un
-- système serveur le consulte ; nil tant que le solde n'est pas chargé (ou si son chargement a échoué).
function WalletStore.balance(player: Player, currency: WalletRules.Currency): number?
	return InventoryStore.balance(player, currency)
end

-- Cette méthode permet de savoir si les soldes d'un joueur peuvent changer lorsqu'un système serveur s'apprête à donner
-- ou faire payer (à vérifier avant un tirage ou un don, comme InventoryStore.canGrant).
function WalletStore.canChange(player: Player): boolean
	return InventoryStore.canChangeWallet(player)
end

-- Cette méthode permet de créditer des dollars (gain en jouant, debug) écrêtés au plafond du solde ; rend le montant
-- crédité (0 pour un montant invalide), nil si le solde ne peut pas changer.
function WalletStore.addDollars(player: Player, amount: number): number?
	return InventoryStore.addDollars(player, amount)
end

-- Cette méthode permet de débiter un joueur dans une monnaie lorsqu'il paie : écriture immédiate qui vérifie le solde
-- stocké ; bloquante, renvoie l'issue (SpendStatus) une fois l'écriture terminée.
function WalletStore.spend(player: Player, amount: number, currency: WalletRules.Currency): SpendStatus
	if not (WalletRules.isAmount(amount) and WalletRules.isCurrency(currency)) then
		return "invalid"
	end
	local status, reason = InventoryStore.transact(player, function(record)
		local wallet, why = WalletRules.debit(record.wallet, amount, currency)
		if not wallet then
			return nil, why
		end
		record.wallet = wallet
		return record, nil
	end)
	return TransactOutcome.translate(status, reason)
end

-- Cette méthode permet de créditer des gemmes par une transaction (debug de Studio ; un reçu Robux passe par
-- ReceiptRules) ; bloquante, renvoie l'issue (SpendStatus).
local function addGems(player: Player, amount: number): SpendStatus
	local status, reason = InventoryStore.transact(player, function(record)
		local wallet = WalletRules.credit(record.wallet, amount, WalletRules.GEMS)
		record.wallet = wallet
		return record, nil
	end)
	return TransactOutcome.translate(status, reason)
end

-- Cette méthode permet, dans Studio, d'appliquer à une monnaie l'attribut de debug posé en contexte serveur (négatif :
-- retiré, jusqu'à 0), puis de le remettre à nil.
local function applyDebugOf(player: Player, currency: WalletRules.Currency)
	local attribute = DEBUG_ATTRIBUTES[currency]
	local value = player:GetAttribute(attribute)
	if value == nil then
		return
	end
	player:SetAttribute(attribute, nil)
	if type(value) ~= "number" or value ~= math.floor(value) then
		warn("[" .. attribute .. "] valeur invalide :", value)
		return
	end
	-- Chargement en échec (Studio sans « Enable Studio Access to API Services ») : portefeuille de session à 0
	InventoryStore.startSessionWallet(player)
	local before = WalletStore.balance(player, currency)
	if before == nil then
		warn("[" .. attribute .. "] solde pas encore chargé pour", player.Name)
		return
	end
	local result: any = "rien à changer"
	if value > 0 then
		result = if currency == WalletRules.GEMS then addGems(player, value) else WalletStore.addDollars(player, value)
	elseif value < 0 and before > 0 then
		result = WalletStore.spend(player, math.min(-value, before), currency)
	end
	print("[" .. attribute .. "]", player.Name, value, result, before, "→", WalletStore.balance(player, currency))
end

-- Cette méthode permet, dans Studio, de remettre `rewardDay` à 0 dans la sauvegarde du joueur lorsque l'attribut
-- `DebugDailyReward` est posé (en contexte serveur), pour revoir le bloc et l'animation de la récompense du jour.
local function resetDailyReward(player: Player)
	if player:GetAttribute(DEBUG_REWARD_ATTRIBUTE) == nil then
		return
	end
	player:SetAttribute(DEBUG_REWARD_ATTRIBUTE, nil)
	InventoryStore.startSessionWallet(player)
	local status, reason = InventoryStore.transact(player, function(record)
		record.wallet.rewardDay = 0
		return record, nil
	end)
	print("[" .. DEBUG_REWARD_ATTRIBUTE .. "]", player.Name, TransactOutcome.translate(status, reason))
end

-- Cette méthode permet, dans Studio, d'appliquer les attributs `DebugDollars`, `DebugGems` et `DebugDailyReward` posés en
-- contexte serveur lorsque l'un d'eux change ; sans accès aux API, le portefeuille devient un portefeuille de session.
function WalletStore.applyDebug(player: Player)
	applyDebugOf(player, WalletRules.DOLLARS)
	applyDebugOf(player, WalletRules.GEMS)
	resetDailyReward(player)
end

-- Attributs de debug écoutés par init.server (Studio)
WalletStore.DEBUG_ATTRIBUTES = DEBUG_ATTRIBUTES

return WalletStore
