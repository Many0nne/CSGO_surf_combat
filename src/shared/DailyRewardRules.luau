-- Règles pures de la récompense du jour (#616) : AMOUNT dollars (#736) à récupérer une fois par jour UTC
-- (EconomyRules.day), en plus des gains en jouant. Coupée avec le shop (EconomyRules.SHOP_ENABLED) : pas de récompense
-- en dollars pour l'instant (#736), montant à revoir quand elle revient. Le dernier jour récupéré vit dans
-- le portefeuille (`rewardDay`, WalletRules) : la récupération est une transaction de l'inventaire (InventoryStore
-- .transact), décidée sur le portefeuille stocké, donc une seule par jour même avec deux serveurs. Le client lit
-- l'attribut informatif `DailyReward` (dernier jour récupéré, posé avec le solde) pour afficher RÉCUPÉRER ou le temps
-- restant. Utilisées par le serveur (DailyRewardService) et le client (DailyRewardBlock), testées
-- (tests/specs/DailyRewardRules.spec.luau).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WalletRules = require(ReplicatedStorage.Shared.WalletRules)
local EconomyRules = require(ReplicatedStorage.Shared.EconomyRules)

local DailyRewardRules = {}

-- Dollars de la récompense : la moitié d'une caisse basique (ShopCatalog.BASIC_PRICE), comme les 250 crédits d'avant
-- pour une caisse à 500 ; à revoir quand elle revient (#736)
DailyRewardRules.AMOUNT = 10_000
-- Attribut informatif du Player (nombre : dernier jour UTC récupéré, 0 si jamais), jamais relu par le serveur
DailyRewardRules.ATTRIBUTE = "DailyReward"

-- Cette méthode permet de savoir si la récompense du jour `today` reste à récupérer lorsque le dernier jour récupéré
-- `lastDay` est connu (portefeuille côté serveur, attribut côté client).
function DailyRewardRules.available(lastDay: number, today: number): boolean
	return today > lastDay
end

-- Cette méthode permet d'appliquer la récupération au portefeuille stocké lorsque la transaction de l'inventaire le
-- relit : dollars ajoutés (écrêtés au plafond du solde), jour marqué ; nil et "claimed" si le jour est déjà
-- récupéré, "invalid" si le jour n'est pas valide. Pure : renvoie une copie et le montant crédité.
function DailyRewardRules.claim(wallet: WalletRules.Wallet, today: number): (WalletRules.Wallet?, any)
	if not EconomyRules.isDay(today) then
		return nil, "invalid"
	end
	if not DailyRewardRules.available(wallet.rewardDay, today) then
		return nil, "claimed"
	end
	local result, credited = WalletRules.credit(wallet, DailyRewardRules.AMOUNT, WalletRules.DOLLARS)
	result.rewardDay = today
	return result, credited
end

-- Cette méthode permet de relire l'attribut du dernier jour récupéré lorsque le menu affiche la récompense ; nil (pas
-- chargé) si absent ou invalide.
function DailyRewardRules.decode(value: any): number?
	return if EconomyRules.isDay(value) then value else nil
end

-- État affiché par le bloc du menu : pas chargé (`hidden`), à récupérer (`ready`), ou déjà récupéré, avec le temps
-- jusqu'au prochain minuit UTC (`wait`)
export type View = { state: "hidden" | "ready" | "wait", secondsLeft: number? }

-- Cette méthode permet de décider ce que montre le bloc de la récompense lorsque l'attribut change ou que le temps
-- passe (`now` : heure du serveur).
function DailyRewardRules.view(attribute: any, now: number): View
	local lastDay = DailyRewardRules.decode(attribute)
	if lastDay == nil then
		return { state = "hidden" }
	end
	local today = EconomyRules.day(now)
	if DailyRewardRules.available(lastDay, today) then
		return { state = "ready" }
	end
	return { state = "wait", secondsLeft = EconomyRules.secondsUntilNextDay(now) }
end

-- Cette méthode permet d'écrire le temps restant avant la prochaine récompense lorsque le bloc l'affiche : gabarit
-- français et ses arguments (« 9 H 12 », « 12 MIN » sous l'heure, minute entamée comptée).
function DailyRewardRules.countdown(seconds: number): (string, { [string]: any })
	local minutes = math.max(math.ceil(seconds / 60), 1)
	if minutes < 60 then
		return "PROCHAINE DANS {m} MIN", { m = minutes }
	end
	return "PROCHAINE DANS {h} H {m}", { h = minutes // 60, m = string.format("%02d", minutes % 60) }
end

return DailyRewardRules
