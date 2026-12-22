-- Niveau de compte (#728), décidé par le serveur seul (docs/economie.md « Niveau de compte ») : XP créditée en fin de
-- manche d'après le bilan mesuré par DollarGains (manche jouée #401, kills, humains battus, primes de mise à prix #825),
-- jamais d'après le client ; fragments de caisse selon la place parmi les vrais joueurs (#729, FragmentRules), dans la
-- même écriture ;
-- caisses de palier gagnées en passant les niveaux, ouvertes au menu (remote `OpenTierCrate`) avec la roulette du shop.
-- Règles pures dans LevelRules, stockage dans l'enregistrement de l'inventaire (`progress`, InventoryStore).
--
-- Fin de manche : chaque manche reçoit une clé unique (id de ce serveur + numéro de manche) ; l'XP s'écrit par
-- `InventoryStore.transact`, dont l'opération (LevelRules.applyRound) refuse une clé déjà comptée : une fin de manche
-- rejouée ou une écriture retentée ne crédite jamais deux fois, et une caisse de palier n'est donnée qu'une fois par
-- niveau (`rewarded`). Écriture en échec : retentée (RETRIES fois, RETRY_DELAY s d'écart) tant que le joueur est là.
-- Attribut informatif `RoundXp` (XP de la manche, posé après l'écriture, effacé à chaque apparition) lu par l'écran de
-- fin de manche ; XP totale, niveau et caisses à ouvrir publiés par InventoryStore.
--
-- Caisse de palier (remote `OpenTierCrate`, RemoteFunction, id de la caisse affichée au shop) : gratuite, de la gamme
-- de la caisse (basique ou premium) si le joueur en a une à ouvrir ; tirage serveur, puis une transaction qui retire la
-- caisse en attente et donne le skin (ou rembourse le doublon en dollars, comme un achat). Gagnée en jouant, sans
-- paiement : pas un objet aléatoire payant (doc Roblox « Paid random items »), ouverte aussi par un joueur restreint
-- (PaidRandomPolicy non consulté). Réponses : celles de `BuyCrate` (CratePurchaseRules.reply), plus "none" (aucune
-- caisse de cette gamme à ouvrir).
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local EconomyRules = require(ReplicatedStorage.Shared.EconomyRules)
local FragmentRules = require(ReplicatedStorage.Shared.FragmentRules)
local InventoryRules = require(ReplicatedStorage.Shared.InventoryRules)
local LevelRules = require(ReplicatedStorage.Shared.LevelRules)
local ShopCatalog = require(ReplicatedStorage.Shared.ShopCatalog)
local WalletRules = require(ReplicatedStorage.Shared.WalletRules)
local CratePurchaseRules = require(ServerScriptService.Server.CratePurchaseRules)
local InventoryStore = require(ServerScriptService.Server.InventoryStore)
local PurchaseRemote = require(ServerScriptService.Server.PurchaseRemote)
local WalletStore = require(ServerScriptService.Server.WalletStore)

local RETRIES = 3 -- écritures de l'XP d'une manche au plus (une panne passagère du DataStore ne la fait pas perdre)
local RETRY_DELAY = 5 -- s entre deux essais

-- Bilan d'un joueur en fin de manche (DollarGains.RoundSummary) : LevelRules.Summary et son joueur
export type Summary = {
	player: Player,
	played: boolean,
	playerKills: number,
	botKills: number,
	beaten: number,
	bountyXp: number,
	place: number?,
	players: number?,
}
export type Result = CratePurchaseRules.Reply
-- Rappels branchés par init.server (analytics, journal de Studio)
export type Options = {
	onLevelUp: ((player: Player, applied: LevelRules.Applied) -> ())?,
	onTierCrate: ((player: Player, crateId: string, result: Result) -> ())?,
	log: ((string) -> ())?,
}

local LevelService = {}

local options: Options = {}
-- Id de ce serveur dans les clés de manche (unique entre serveurs), et numéro de la dernière manche terminée
local serverKey = ""
local roundCount = 0
-- Nombre de manches terminées quand chaque joueur est apparu pour la dernière fois dans une manche active : l'XP d'une
-- manche écrite après une réapparition dans la suivante n'est plus montrée (elle reviendrait sur l'écran de fin d'après)
local spawnedAt: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any
local random = Random.new()

-- Cette méthode permet de refuser une ouverture de caisse de palier avec son motif lorsqu'elle ne peut pas aboutir.
local function refuse(reason: string): Result
	return { ok = false, reason = reason }
end

-- Cette méthode permet d'écrire une ligne du journal de Studio lorsqu'un gain ou une ouverture s'écrit.
local function log(message: string)
	if options.log then
		options.log(message)
	end
end

-- Cette méthode permet de créditer l'XP d'une manche (`key` unique, `round` : son numéro sur ce serveur, nil pour le
-- debug) à un joueur lorsqu'elle se termine : transaction idempotente, retentée en cas d'échec d'écriture, puis
-- `RoundXp` publié (sauf si le joueur est déjà réapparu dans la manche suivante) et passage de niveau signalé.
-- `fragments` (#729) : fragments de caisse de la même manche, datés avant l'écriture (un nouvel essai après minuit ne
-- change pas leur jour) ; `reason` : pourquoi elle n'en rapporte pas. Bilan publié avec `RoundXp` (`RoundFragments`).
-- Bloquante ; rend l'issue de la dernière écriture et son résultat (LevelRules.Applied si elle a crédité).
function LevelService.creditRound(
	player: Player,
	key: string,
	gain: number,
	round: number?,
	fragments: FragmentRules.Gain?,
	reason: string?
): (string, any)
	if gain <= 0 then
		return "rejected", "invalid"
	end
	local status, result = "failed", nil
	-- Fragments du dernier essai calculé : une écriture passée mais signalée en échec ne rend pas son résultat
	local added: FragmentRules.Applied? = nil
	for attempt = 1, RETRIES do
		if not player.Parent then
			break
		end
		status, result = InventoryStore.transact(player, function(record)
			local progress, applied = LevelRules.applyRound(record.progress, key, gain, fragments)
			if not progress then
				return nil, applied
			end
			added = applied.fragments
			record.progress = progress
			return record, applied
		end)
		if status ~= "failed" then
			break
		end
		if attempt < RETRIES then
			task.wait(RETRY_DELAY)
		end
	end
	-- `duplicate` : manche déjà comptée (fin de manche rejouée, ou essai précédent écrit mais signalé en échec) : l'XP est
	-- stockée, rien n'est recrédité
	local credited = status == "ok" or (status == "rejected" and result == "duplicate")
	local stale = round ~= nil and (spawnedAt[player] or -1) >= round
	if credited and player.Parent and not stale then
		player:SetAttribute(LevelRules.ROUND_ATTRIBUTE, gain)
		player:SetAttribute(FragmentRules.ROUND_ATTRIBUTE, FragmentRules.encodeRound(added, reason))
	end
	if status == "ok" then
		-- Rejeu (`ok` sans résultat : écrite par un essai signalé en échec) : XP comptée, passage de niveau inconnu
		if type(result) == "table" and result.levelAfter > result.levelBefore and options.onLevelUp then
			local ok, err = pcall(options.onLevelUp, player, result)
			if not ok then
				warn("[LevelService] onLevelUp en erreur pour", player.Name, ":", err)
			end
		end
	end
	log(
		string.format(
			"%s : +%d XP (%s), niveau %s",
			player.Name,
			gain,
			if status == "rejected" then tostring(result) else status,
			if type(result) == "table"
				then string.format("%d → %d, caisses %d", result.levelBefore, result.levelAfter, #result.crates)
				else "?"
		)
	)
	local applied = if type(result) == "table" then result.fragments else nil
	if applied then
		log(string.format("%s : +%d fragment(s), %d caisse(s)", player.Name, applied.gained, applied.crates))
	end
	return status, result
end

-- Cette méthode permet de créditer l'XP et les fragments (#729) de la manche qui vient de finir à chaque joueur (bilans de
-- DollarGains.onRoundEnd) lorsque RoundManager la termine : une clé par manche, un thread par joueur (écritures en
-- parallèle). AFK (manche non jouée) : rien.
function LevelService.onRoundEnd(summaries: { Summary })
	roundCount += 1
	local key = serverKey .. ":" .. roundCount
	local day = EconomyRules.day(os.time())
	for _, summary in summaries do
		-- XP d'une manche d'avant effacée tout de suite : le nouveau gain, même égal, est toujours signalé au client
		summary.player:SetAttribute(LevelRules.ROUND_ATTRIBUTE, nil)
		summary.player:SetAttribute(FragmentRules.ROUND_ATTRIBUTE, nil)
		local gain = LevelRules.roundXp(summary)
		if gain > 0 then
			local amount = FragmentRules.roundGain(summary)
			local fragments = if amount > 0 then { amount = amount, day = day } else nil
			task.spawn(
				LevelService.creditRound,
				summary.player,
				key,
				gain,
				roundCount,
				fragments,
				FragmentRules.refusal(summary)
			)
		else
			log(string.format("%s : manche non jouée, pas d'XP", summary.player.Name))
		end
	end
end

-- Attribut de debug de Studio (Player, contexte serveur) : XP créditée par la vraie transaction, puis remis à nil
LevelService.DEBUG_ATTRIBUTE = "DebugXp"
-- Idem pour les fragments (#729) : nombre à créditer (plafond du jour compris) avec 1 XP
LevelService.DEBUG_FRAGMENTS_ATTRIBUTE = "DebugFragments"

-- Cette méthode permet, dans Studio, de créditer l'XP posée dans `DebugXp` (nombre entier positif, contexte serveur)
-- par la même transaction qu'une fin de manche (clé de debug unique, `RoundXp` publié), puis de remettre l'attribut à
-- nil ; sert à atteindre un palier sans jouer les manches.
function LevelService.applyDebug(player: Player)
	local value = player:GetAttribute(LevelService.DEBUG_ATTRIBUTE)
	if value == nil then
		return
	end
	player:SetAttribute(LevelService.DEBUG_ATTRIBUTE, nil)
	if type(value) ~= "number" or value <= 0 or value ~= math.floor(value) then
		warn("[" .. LevelService.DEBUG_ATTRIBUTE .. "] valeur invalide :", value)
		return
	end
	-- Sans accès aux API (chargement en échec) : progression de session, jamais écrite (comme DebugDollars)
	InventoryStore.startSessionWallet(player)
	local status, result = LevelService.creditRound(player, "debug:" .. HttpService:GenerateGUID(false), value)
	print("[" .. LevelService.DEBUG_ATTRIBUTE .. "]", player.Name, value, status, tostring(result))
end

-- Cette méthode permet, dans Studio, de créditer les fragments posés dans `DebugFragments` par la même transaction qu'une
-- fin de manche ; sert à voir l'écran de fin et à gagner une caisse sans second joueur.
function LevelService.applyDebugFragments(player: Player)
	local value = player:GetAttribute(LevelService.DEBUG_FRAGMENTS_ATTRIBUTE)
	if value == nil then
		return
	end
	player:SetAttribute(LevelService.DEBUG_FRAGMENTS_ATTRIBUTE, nil)
	if type(value) ~= "number" or value <= 0 or value ~= math.floor(value) then
		warn("[" .. LevelService.DEBUG_FRAGMENTS_ATTRIBUTE .. "] valeur invalide :", value)
		return
	end
	InventoryStore.startSessionWallet(player)
	local gain = { amount = value, day = EconomyRules.day(os.time()) }
	local status = LevelService.creditRound(player, "debug:" .. HttpService:GenerateGUID(false), 1, nil, gain)
	local round = player:GetAttribute(FragmentRules.ROUND_ATTRIBUTE)
	print("[" .. LevelService.DEBUG_FRAGMENTS_ATTRIBUTE .. "]", player.Name, value, status, round)
end

-- Cette méthode permet d'effacer l'XP de la manche précédente lorsque le personnage d'un joueur apparaît (la jauge de fin
-- de manche ne la remontre pas à la manche suivante).
function LevelService.onSpawn(player: Player)
	spawnedAt[player] = roundCount
	player:SetAttribute(LevelRules.ROUND_ATTRIBUTE, nil)
	player:SetAttribute(FragmentRules.ROUND_ATTRIBUTE, nil)
end

-- Cette méthode permet d'ouvrir une caisse de palier lorsque son tour est pris (cf. `openTierCrate`) : refus avant
-- tirage, tirage, transaction qui retire la caisse en attente et donne le skin ou rembourse le doublon.
local function open(player: Player, crateId: string): Result
	local crate = ShopCatalog.crate(crateId)
	if not crate or not LevelRules.isKind(crate.range) then
		return refuse("unknown")
	end
	local kind = crate.range :: LevelRules.CrateKind
	if not WalletStore.canChange(player) then
		return refuse("loading")
	end
	local progress = InventoryStore.progress(player)
	if not progress or progress.crates[kind] <= 0 then
		return refuse("none")
	end
	local owned = InventoryStore.owned(player)
	local row, skinId = ShopCatalog.draw(crate, InventoryRules.ITEMS, random:NextNumber(0, 100))
	if not (row and skinId) then
		return refuse("empty")
	end
	local order: CratePurchaseRules.Purchase = {
		price = 0,
		currency = WalletRules.DOLLARS,
		skinId = skinId,
		refund = ShopCatalog.refund(row.rarity.id),
	}
	local status, result = InventoryStore.transact(player, function(record)
		local nextProgress, why = LevelRules.takeCrate(record.progress, kind)
		if not nextProgress then
			return nil, why
		end
		record.progress = nextProgress
		local duplicate = table.find(record.items, skinId) ~= nil
		if duplicate then
			record.wallet = WalletRules.credit(record.wallet, math.max(order.refund, 0), WalletRules.DOLLARS)
		else
			table.insert(record.items, skinId)
		end
		return record, { duplicate = duplicate } :: CratePurchaseRules.Applied
	end)
	-- Caisse déjà ouverte sur un autre serveur entre-temps : rien d'écrit
	if status == "rejected" and result == "none" then
		return refuse("none")
	end
	local reply = CratePurchaseRules.reply(status, result, order, row.rarity.id, owned[skinId] == true)
	log(
		string.format(
			"%s : caisse de palier %s ouverte → %s",
			player.Name,
			kind,
			tostring(reply.reason or reply.skinId)
		)
	)
	return reply
end

-- Cette méthode permet d'ouvrir une caisse de palier lorsque le client clique OUVRIR au shop : une seule ouverture en vol
-- par joueur, puis `open` ; bloquante jusqu'à l'écriture.
LevelService.openTierCrate = PurchaseRemote.guard("LevelService", refuse, open)

-- Cette méthode permet de brancher le remote des caisses de palier et les rappels lorsque le serveur démarre ;
-- `remote` nil (tests) : rien n'est branché côté client.
function LevelService.init(remote: RemoteFunction?, config: Options?)
	options = config or {}
	serverKey = HttpService:GenerateGUID(false)
	roundCount = 0
	if remote then
		PurchaseRemote.connect(
			remote,
			refuse,
			function(player: Player, crateId: string): Result
				return LevelService.openTierCrate(player, crateId)
			end,
			if options.onTierCrate
				then function(player: Player, crateId: string, result: Result)
					(options.onTierCrate :: any)(player, crateId, result)
				end
				else nil
		)
	end
end

return LevelService
