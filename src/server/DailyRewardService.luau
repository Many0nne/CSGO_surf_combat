-- Récompense du jour (#616) : le client demande la récupération (remote `ClaimDailyReward`, RemoteFunction, un clic sur
-- RÉCUPÉRER) ; le serveur l'écrit en une transaction de l'inventaire (InventoryStore.transact), décidée sur le
-- portefeuille stocké (DailyRewardRules.claim) : une seule par jour UTC, même avec deux serveurs ou un clic répété.
-- Le solde et l'attribut `DailyReward` sont republiés par l'écriture (InventoryStore.publishWallet). Règles :
-- docs/economie.md, « Récompense du jour ».
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DailyRewardRules = require(ReplicatedStorage.Shared.DailyRewardRules)
local EconomyRules = require(ReplicatedStorage.Shared.EconomyRules)
local InventoryStore = require(ServerScriptService.Server.InventoryStore)
local CheatLog = require(ServerScriptService.Server.CheatLog)

-- Réponse au client : récupérée (`amount` crédité), ou refusée avec son motif : déjà récupérée aujourd'hui
-- (`claimed`), solde pas chargé (`loading`), écriture en échec (`failed`), récupération déjà en vol ou trop de
-- demandes (`busy`, `rate`), shop coupé (`disabled`, #744)
export type Reply = { ok: boolean, reason: string?, amount: number? }

local DailyRewardService = {}

local inFlight: { [Player]: boolean } = {}

-- Cette méthode permet de récupérer la récompense du jour d'un joueur lorsqu'il clique sur RÉCUPÉRER : bloquante,
-- renvoie la réponse une fois l'écriture terminée ; `onClaimed` est appelé avec le montant crédité.
function DailyRewardService.claim(player: Player, onClaimed: ((Player, number) -> ())?): Reply
	-- Shop et monnaie coupés (#744) : rien d'écrit, aucune analytics
	if not EconomyRules.shopEnabled() then
		return { ok = false, reason = EconomyRules.DISABLED_REASON }
	end
	if inFlight[player] then
		return { ok = false, reason = "busy" }
	end
	inFlight[player] = true
	local today = EconomyRules.day(os.time())
	local okCall, status, result = pcall(InventoryStore.transact, player, function(record)
		local wallet, outcome = DailyRewardRules.claim(record.wallet, today)
		if not wallet then
			return nil, outcome
		end
		record.wallet = wallet
		return record, outcome
	end)
	inFlight[player] = nil
	if not okCall then
		warn("[DailyReward] récupération en erreur pour", player.Name, ":", status)
		return { ok = false, reason = "failed" }
	end
	if status == "ok" then
		local amount = if type(result) == "number" then result else 0
		print("[DailyReward]", player.Name, "+" .. amount, "jour", today)
		if onClaimed and amount > 0 then
			onClaimed(player, amount)
		end
		return { ok = true, amount = amount }
	elseif status == "rejected" then
		return { ok = false, reason = if result == "claimed" then "claimed" else "failed" }
	elseif status == "loading" then
		return { ok = false, reason = "loading" }
	end
	return { ok = false, reason = "failed" }
end

-- Cette méthode permet de brancher le remote de récupération lorsque le serveur démarre ; `onClaimed` (analytics)
-- reçoit chaque récupération réussie.
function DailyRewardService.init(remote: RemoteFunction, onClaimed: ((Player, number) -> ())?)
	remote.OnServerInvoke = function(player: Player): Reply
		if not CheatLog.admit(player, remote.Name) then
			return { ok = false, reason = "rate" }
		end
		return DailyRewardService.claim(player, onClaimed)
	end
end

return DailyRewardService
