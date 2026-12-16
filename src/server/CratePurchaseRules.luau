-- Règles pures de l'achat d'une caisse (#393), appliquées par CrateService : opération de la transaction de
-- l'inventaire (`InventoryStore.transact`, contrat dans docs/architecture.md « Crédits ») et réponse au client.
-- Testées (tests/specs/CratePurchaseRules.spec.luau ; écriture : tests/specs/WalletStore.spec.luau).
--
-- Le skin est tiré et le remboursement calculé **avant** la transaction : l'opération est pure (Roblox peut l'appeler
-- plusieurs fois), elle ne fait que lire l'enregistrement stocké. Elle débite le prix dans la monnaie de la caisse
-- (#736 : dollars pour une basique, gemmes pour une premium, `WalletRules.debit`), puis ajoute le skin s'il n'est pas
-- dans les items stockés, sinon rembourse le doublon en dollars (part du prix d'une caisse basique, ShopCatalog.refund).
-- Solde stocké insuffisant : refus, rien d'écrit. Un joueur restreint (objets aléatoires payants, #395) n'arrive pas
-- jusqu'ici pour une caisse premium : CrateService le refuse avant (`region`).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local WalletRules = require(ReplicatedStorage.Shared.WalletRules)
local TransactOutcome = require(ServerScriptService.Server.TransactOutcome)

local CratePurchaseRules = {}

-- Achat décidé avant la transaction : prix et monnaie lus dans ShopCatalog, skin tiré, dollars rendus s'il est déjà
-- possédé
export type Purchase = { price: number, currency: WalletRules.Currency, skinId: string, refund: number }
-- Résultat de l'opération : le skin était-il déjà dans les items stockés (doublon remboursé)
export type Applied = { duplicate: boolean }
-- Réponse au client : { ok = true, skinId, rarity, added, refund }, { ok = true, skinId, rarity, replayed = true }
-- (rejeu au verdict inconnu) ou { ok = false, reason }
export type Reply = {
	ok: boolean,
	reason: string?,
	replayed: boolean?,
	skinId: string?,
	rarity: string?,
	added: boolean?,
	refund: number?,
}

-- Cette méthode permet de lire les dollars rendus pour un doublon lorsque l'opération ou la réponse en a besoin :
-- positifs ou nuls (écrêtés au plafond du solde par WalletRules.credit).
local function refundOf(purchase: Purchase): number
	return math.max(purchase.refund, 0)
end

-- Cette méthode permet de construire l'opération pure de `InventoryStore.transact` lorsqu'un achat est réglé : débit dans
-- la monnaie de la caisse, puis skin ajouté ou doublon remboursé en dollars ; refus selon le solde stocké. Résultat :
-- `Applied`.
function CratePurchaseRules.operation(purchase: Purchase): (record: any) -> (any, any)
	return function(record)
		local wallet, why = WalletRules.debit(WalletRules.read(record.wallet), purchase.price, purchase.currency)
		if not wallet then
			return nil, why
		end
		local duplicate = table.find(record.items, purchase.skinId) ~= nil
		if duplicate then
			wallet = WalletRules.credit(wallet, refundOf(purchase), WalletRules.DOLLARS)
		else
			table.insert(record.items, purchase.skinId)
		end
		record.wallet = wallet
		return record, { duplicate = duplicate } :: Applied
	end
end

-- Rejeu (`ok` sans résultat : achat écrit par un essai signalé en échec) : l'enregistrement relu ne dit pas qui a ajouté
-- le skin. Possédé avant l'achat (`ownedBefore`) : doublon certain (les items ne font que grandir). Sinon le verdict est
-- inconnu (un autre serveur a pu donner le même skin pendant l'écriture) : `replayed`, sans `added` ni `refund` (#400),
-- le client écrit un en-tête neutre.
-- Cette méthode permet de traduire l'issue de la transaction en réponse au client lorsque l'écriture est terminée.
function CratePurchaseRules.reply(
	status: string,
	result: any,
	purchase: Purchase,
	rarityId: string,
	ownedBefore: boolean
): Reply
	if status == "ok" then
		if type(result) ~= "table" and not ownedBefore then
			return { ok = true, skinId = purchase.skinId, rarity = rarityId, replayed = true }
		end
		local duplicate = if type(result) == "table" then result.duplicate == true else ownedBefore
		return {
			ok = true,
			skinId = purchase.skinId,
			rarity = rarityId,
			added = not duplicate,
			refund = if duplicate then refundOf(purchase) else 0,
		}
	end
	-- Refus, chargement ou échec : traduits par TransactOutcome (même table que WalletStore.spend)
	return { ok = false, reason = TransactOutcome.translate(status, result) }
end

return CratePurchaseRules
