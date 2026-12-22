-- Missions du jour (#731), décidées par le serveur seul (docs/economie.md « Missions du jour ») : l'avancée vient des kills
-- crédités (RoundManager) et du bilan de fin de manche (DollarGains), jamais d'une déclaration du client. Règles pures
-- dans MissionRules, stockage dans l'enregistrement de l'inventaire (`missions`, InventoryStore).
--
-- Avancée : ajoutée à la session et écrite avec les gains en dollars (lots numérotés : ni perdue au départ, ni comptée deux
-- fois, additionnée entre deux serveurs). Rien sur un serveur d'entraînement ; une manche AFK (#401) ne compte pas.
-- Récompense (remote `ClaimMission`, RemoteFunction, id de la mission) : une transaction décidée sur l'enregistrement
-- stocké, donc donnée une seule fois ; une demande en vol par joueur. Ce qui était fini la veille sans être récupéré est
-- versé tout seul (`settle`) au chargement, au passage de minuit UTC ou avec la récompense suivante.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local EconomyRules = require(ReplicatedStorage.Shared.EconomyRules)
local MissionRules = require(ReplicatedStorage.Shared.MissionRules)
local WeaponConfig = require(ReplicatedStorage.Shared.WeaponConfig)
local CheatLog = require(ServerScriptService.Server.CheatLog)
local InventoryStore = require(ServerScriptService.Server.InventoryStore)
local Participants = require(ServerScriptService.Server.Participants)

-- Âge maximal (s) du dernier coup pour qu'un kill soit direct : au-delà, la victime est tombée après un coup, et la
-- vitesse ou la hauteur du tireur à cet instant ne disent plus rien de son tir
local DIRECT_KILL_DELAY = 0.5
local DAY_CHECK_PERIOD = 20 -- s entre deux contrôles du passage de minuit UTC

type Participant = Participants.Participant
type Hit = { weapon: string?, headshot: boolean, at: number? }
-- Bilan d'un joueur en fin de manche (DollarGains.RoundSummary) : seuls ces champs sont lus
export type Summary = { player: Player, played: boolean, rank: number? }
-- Réponse au client : récompense versée (dollars, XP, caisses, jours passés compris), ou refus : pas finie
-- (`unfinished`), déjà récupérée (`claimed`), pas du jour (`unknown`), inventaire pas chargé (`loading`), écriture en échec
-- (`failed`), demande déjà en vol ou trop de demandes (`busy`, `rate`), missions coupées ou entraînement (`disabled`)
export type Reply = { ok: boolean, reason: string?, dollars: number?, xp: number?, crates: number? }

export type Options = {
	training: boolean,
	-- Tireur en l'air (nil : inconnu) et vitesse horizontale (studs/s) au moment du kill
	isAirborne: (Participant) -> boolean?,
	speedOf: (Participant) -> number,
	onStarted: ((player: Player, mission: MissionRules.Mission) -> ())?,
	onFinished: ((player: Player, mission: MissionRules.Mission, allDone: boolean) -> ())?,
	onPaid: ((player: Player, paid: MissionRules.Paid) -> ())?,
	log: ((string) -> ())?,
}

local MissionService = {}

local options: Options? = nil
local inFlight: { [Player]: boolean } = {}

-- Cette méthode permet de savoir si les missions avancent et paient sur ce serveur (ni coupées, ni entraînement).
local function active(): Options?
	local o = options
	return if o and not o.training and MissionRules.enabled() then o else nil
end

-- Cette méthode permet d'écrire une ligne du journal de Studio lorsqu'une mission avance ou paie.
local function log(message: string)
	if options and options.log then
		options.log(message)
	end
end

-- Cette méthode permet d'appeler un rappel des analytics lorsqu'une mission change d'état, sans que son erreur ne
-- remonte dans le jeu.
local function notify(callback: ((...any) -> ())?, ...: any)
	if callback then
		local ok, err = pcall(callback, ...)
		if not ok then
			warn("[MissionService] rappel en erreur :", err)
		end
	end
end

-- Cette méthode permet de faire avancer les missions du jour d'un joueur lorsqu'un kill ou une manche est compté ; signale
-- celles qui commencent et se terminent.
local function progress(o: Options, player: Player, counts: { [string]: number })
	local day = EconomyRules.day(os.time())
	local delta = MissionRules.forDay(day, counts)
	if not delta then
		return
	end
	local before, after = InventoryStore.addMissions(player, delta)
	if not (before and after) then
		return -- inventaire pas chargé ou pas sauvegardable
	end
	local finished: { MissionRules.Mission } = {}
	local allDone = true
	for _, mission in MissionRules.ofDay(day) do
		if mission.kind == "login" then
			continue
		end
		local from = if before.day == day then before.counts[mission.id] or 0 else 0
		local to = after.counts[mission.id] or 0
		if to > from then
			log(string.format("%s : %s %d / %d", player.Name, mission.id, to, mission.target))
			if from == 0 then
				notify(o.onStarted, player, mission)
			end
			if to >= mission.target then
				table.insert(finished, mission)
			end
		end
		allDone = allDone and to >= mission.target
	end
	for i, mission in finished do
		notify(o.onFinished, player, mission, allDone and i == #finished)
	end
end

-- Cette méthode permet de compter un kill crédité aux missions du tueur (bots abattus compris) lorsque RoundManager le
-- compte ; `streak` : ses kills sans mourir, celui-ci compris (0 : arrivé après sa mort).
function MissionService.onKill(_victim: Participant, killer: Participant, hit: Hit, streak: number)
	local o = active()
	local player = killer.player
	if not o or killer.isBot or not player then
		return
	end
	local weapon = hit.weapon or ""
	local config = WeaponConfig.Weapons[weapon]
	local direct = hit.at ~= nil and os.clock() - hit.at <= DIRECT_KILL_DELAY
	local facts: MissionRules.KillFacts = {
		weapon = weapon,
		melee = config ~= nil and config.IsMelee == true,
		headshot = hit.headshot,
		airborne = direct and o.isAirborne(killer) == true,
		speed = if direct then o.speedOf(killer) else 0,
		streak = streak,
	}
	log(
		string.format(
			"kill de %s : %s, tête %s, en l'air %s, %.0f U/S, série %d",
			player.Name,
			weapon,
			tostring(facts.headshot),
			tostring(facts.airborne),
			facts.speed,
			streak
		)
	)
	progress(o, player, MissionRules.killCounts(facts))
end

-- Cette méthode permet de compter la manche qui vient de finir aux missions de chaque joueur (bilans de
-- DollarGains.onRoundEnd) ; une manche AFK ne compte pas.
function MissionService.onRoundEnd(summaries: { Summary })
	local o = active()
	if not o then
		return
	end
	for _, summary in summaries do
		progress(o, summary.player, MissionRules.roundCounts(summary.played, summary.rank))
	end
end

-- Cette méthode permet d'écrire les récompenses dues (jours passés, puis mission `id` si elle est demandée) ; bloquante,
-- rend l'issue de la transaction et ce qu'elle a versé.
local function pay(o: Options, player: Player, id: string?): (string, any)
	-- Jour lu avant la transaction : l'opération reste pure
	local day = EconomyRules.day(os.time())
	local status, result = InventoryStore.transact(player, function(record)
		return MissionRules.pay(record, id, day)
	end)
	if status == "ok" and type(result) == "table" then
		log(
			string.format(
				"%s : %s payé, +%d $ (dont %d de jours passés), +%d XP, %d caisse(s)",
				player.Name,
				result.id or "jours passés",
				result.dollars + result.owedDollars,
				result.owedDollars,
				result.xp,
				result.crates
			)
		)
		notify(o.onPaid, player, result)
	end
	return status, result
end

-- Cette méthode permet de réserver le tour d'un joueur pendant une écriture de récompense, puis de le rendre toujours ;
-- nil si une demande est déjà en vol.
local function exclusive(player: Player, fn: () -> (string, any)): (string?, any)
	if inFlight[player] then
		return nil, nil
	end
	inFlight[player] = true
	local ok, status, result = pcall(fn)
	inFlight[player] = nil
	if not ok then
		warn("[MissionService] récompense en erreur pour", player.Name, ":", status)
		return "failed", nil
	end
	return status, result
end

-- Cette méthode permet de récupérer la récompense d'une mission finie lorsque le joueur clique sur RÉCUPÉRER : bloquante
-- jusqu'à l'écriture.
function MissionService.claim(player: Player, id: string): Reply
	local o = active()
	if not o then
		return { ok = false, reason = EconomyRules.DISABLED_REASON }
	end
	local status, result = exclusive(player, function()
		return pay(o, player, id)
	end)
	if not status then
		return { ok = false, reason = "busy" }
	elseif status == "ok" then
		if type(result) ~= "table" then
			-- Écrite par un essai signalé en échec : versée, montants inconnus (les attributs publiés font foi)
			return { ok = true }
		end
		return {
			ok = result.reason == nil,
			reason = result.reason,
			dollars = result.dollars + result.owedDollars,
			xp = result.xp,
			crates = result.crates,
		}
	elseif status == "rejected" then
		return { ok = false, reason = if type(result) == "string" then result else "failed" }
	end
	return { ok = false, reason = if status == "loading" then "loading" else "failed" }
end

-- Cette méthode permet de verser les missions finies d'un jour passé et jamais récupérées, s'il y en a, lorsque
-- l'inventaire du joueur est chargé ou que minuit UTC passe ; sans écriture sinon.
function MissionService.settle(player: Player)
	local o = active()
	local missions, rewardDay = InventoryStore.missions(player)
	if not (o and missions) then
		return
	end
	if MissionRules.hasOwed(missions, rewardDay :: number, EconomyRules.day(os.time())) then
		exclusive(player, function()
			return pay(o, player, nil)
		end)
	end
end

-- Attribut de debug de Studio (Player, contexte serveur), remis à nil une fois appliqué
MissionService.DEBUG_ATTRIBUTE = "DebugMission"

-- Cette méthode permet, dans Studio, d'agir sur les missions d'un joueur par l'attribut `DebugMission` : "reset" (tout
-- remettre à zéro, « Se connecter » compris), "claim:<id>" (récupérer), "<id>" ou "<id>:<n>" (avancer une mission du jour).
function MissionService.applyDebug(player: Player)
	local value = player:GetAttribute(MissionService.DEBUG_ATTRIBUTE)
	if value == nil then
		return
	end
	player:SetAttribute(MissionService.DEBUG_ATTRIBUTE, nil)
	local o = active()
	if type(value) ~= "string" or not o then
		warn("[DebugMission] valeur invalide ou missions coupées :", value)
		return
	end
	-- Sans accès aux API (chargement en échec) : missions de session, jamais écrites (comme DebugDollars)
	InventoryStore.startSessionWallet(player)
	local claimed = string.match(value, "^claim:(%w+)$")
	local id, amount = string.match(value, "^(%w+):?(%d*)$")
	local outcome: any = "valeur inconnue"
	if value == "reset" then
		outcome = InventoryStore.transact(player, function(record)
			record.missions = MissionRules.empty()
			record.wallet.rewardDay = 0
			return record, nil
		end)
	elseif claimed then
		local reply = MissionService.claim(player, claimed)
		outcome = reply.reason or "ok"
	elseif id then
		progress(o, player, { [id] = tonumber(amount) or 1 })
		outcome = "avancée"
	end
	print("[DebugMission]", player.Name, value, outcome, player:GetAttribute(MissionRules.ATTRIBUTE))
end

-- Cette méthode permet de brancher le remote de récupération, les mesures d'un kill et les rappels lorsque le serveur
-- démarre, et de surveiller le passage de minuit UTC ; `remote` nil (tests) : ni client, ni surveillance.
function MissionService.init(remote: RemoteFunction?, config: Options)
	options = config
	if not remote then
		return
	end
	remote.OnServerInvoke = function(player: Player, id: any): Reply
		if not CheatLog.admit(player, remote.Name, id) then
			return { ok = false, reason = "rate" }
		end
		return MissionService.claim(player, id)
	end
	task.spawn(function()
		local day = EconomyRules.day(os.time())
		while true do
			task.wait(DAY_CHECK_PERIOD)
			local today = EconomyRules.day(os.time())
			if today ~= day then
				day = today
				for _, player in Players:GetPlayers() do
					task.spawn(MissionService.settle, player)
				end
			end
		end
	end)
end

return MissionService
