-- stylua: ignore start
-- Règles pures des missions du jour (#731, docs/economie.md « Missions du jour ») : réserve, tirage du jour, avancée
-- d'après ce que le serveur mesure (kills, fin de manche), récompenses, remise à zéro à minuit UTC, format enregistré
-- (clé `missions` de PlayerInventory_v1, schéma 6) et attribut lu par le client. Utilisées par le serveur
-- (MissionService, InventoryRules, InventoryStore) et le client, testées (tests/specs/MissionRules.spec.luau).
--
-- Trois missions par jour UTC (EconomyRules.day), les mêmes pour tous : « Se connecter », une facile et une d'adresse.
-- « Se connecter » remplace la récompense du jour (#616) et garde sa marque, `wallet.rewardDay` (dernier jour récupéré) :
-- un joueur qui l'a prise avant la publication ne la touche pas deux fois le même jour.
-- Le client ne déclare rien : il demande seulement une récompense (remote `ClaimMission`), décidée sur l'enregistrement
-- stocké. Une mission finie mais pas récupérée n'est pas perdue à minuit : elle passe dans `owed`, payé tout seul.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EconomyRules = require(ReplicatedStorage.Shared.EconomyRules)
local LevelRules = require(ReplicatedStorage.Shared.LevelRules)
local WalletRules = require(ReplicatedStorage.Shared.WalletRules)

local MissionRules = {}

export type Kind = "login" | "easy" | "skill"
-- `mode` : "add", chaque avancée s'ajoute ; "best", la meilleure valeur atteinte est gardée (série sans mourir)
-- `text` : texte français, traduit par Locale (en/Menu) ; paramètres : `textArgs`
export type Mission = {
	id: string,
	kind: Kind,
	target: number,
	mode: "add" | "best",
	text: string,
	dollars: number,
	xp: number,
}
-- Avancée d'un jour (id de mission → quantité), envoyée par lots numérotés avec les gains en dollars (WalletRules.Batch)
export type Delta = { day: number, counts: { [string]: number } }
export type Owed = { dollars: number, xp: number, crates: number }
-- Enregistré : jour des compteurs, avancée et missions récupérées de ce jour (sauf « Se connecter » : wallet.rewardDay),
-- récompenses finies des jours passés pas encore versées
export type Missions = { day: number, counts: { [string]: number }, claimed: { string }, owed: Owed }
-- Ce que le serveur sait d'un kill crédité : arme de mêlée, tir à la tête, tireur en l'air et sa vitesse horizontale
-- (studs/s, l'« U/S » du compteur), série du tueur sans mourir, celui-ci compris (0 : kill arrivé après sa mort)
export type KillFacts = {
	weapon: string,
	melee: boolean,
	headshot: boolean,
	airborne: boolean,
	speed: number,
	streak: number,
}

-- Récompenses (#731, 22/12/2026)
MissionRules.LOGIN_DOLLARS   = 10_000 -- « Se connecter » : la récompense du jour d'avant
MissionRules.MISSION_DOLLARS = 5_000  -- mission facile ou d'adresse
MissionRules.MISSION_XP      = 100
MissionRules.BONUS_CRATES    = 1      -- les trois récupérées : caisse basique de la saison en vente
-- Vitesse du kill rapide (studs/s horizontaux, ce que le compteur du HUD affiche en « U/S » ; course : 30)
MissionRules.FAST_SPEED      = 150
-- Place à atteindre au classement de fin de manche, bots compris
MissionRules.TOP_PLACE       = 3
MissionRules.HEADSHOT_WEAPON = "AWP"

MissionRules.LOGIN = {
	id = "login", kind = "login", target = 1, mode = "add", text = "Se connecter",
	dollars = MissionRules.LOGIN_DOLLARS, xp = 0,
} :: Mission

local D, XP = MissionRules.MISSION_DOLLARS, MissionRules.MISSION_XP
-- Réserves : une mission de chaque par jour. Un id enregistré ne change jamais de sens.
MissionRules.EASY = {
	{ id = "rounds",     kind = "easy", target = 2,  mode = "add", text = "Jouer {n} rounds",       dollars = D, xp = XP },
	{ id = "kills",      kind = "easy", target = 10, mode = "add", text = "Faire {n} kills",        dollars = D, xp = XP },
	{ id = "knifeKills", kind = "easy", target = 2,  mode = "add", text = "{n} kills au couteau",   dollars = D, xp = XP },
	{ id = "topThree",   kind = "easy", target = 1,  mode = "add", text = "Finir dans le top 3",    dollars = D, xp = XP },
} :: { Mission }
MissionRules.SKILL = {
	{ id = "airKills",     kind = "skill", target = 3, mode = "add",  text = "{n} kills en l'air",       dollars = D, xp = XP },
	{ id = "fastKill",     kind = "skill", target = 1, mode = "add",  text = "{n} kill à plus de {v} U/S", dollars = D, xp = XP },
	{ id = "awpHeadshots", kind = "skill", target = 2, mode = "add",  text = "{n} headshots à l'AWP",    dollars = D, xp = XP },
	{ id = "streak",       kind = "skill", target = 3, mode = "best", text = "{n} kills sans mourir",    dollars = D, xp = XP },
} :: { Mission }

-- Attribut informatif du Player, posé par le serveur, jamais relu par lui : cf. `encode`
MissionRules.ATTRIBUTE = "Missions"
MissionRules.MAX_ID_LENGTH = 32
-- stylua: ignore end

-- Cette méthode permet de savoir si une valeur est un entier positif ou nul fini lorsqu'un champ relu est vérifié.
local function isCount(value: any): boolean
	return type(value) == "number" and value >= 0 and value < math.huge and value == math.floor(value)
end

-- Cette méthode permet de savoir si les missions sont actives : elles paient en dollars, donc coupées avec les gains.
function MissionRules.enabled(): boolean
	return EconomyRules.EARNING_ENABLED
end

-- ── Tirage du jour ─────────────────────────────────────────────────────────

-- Cette méthode permet de mélanger les rangs 1..count d'un cycle de façon reproductible (générateur congruentiel, le
-- même sur tous les serveurs et clients) lorsque l'ordre des missions d'un cycle est calculé.
local function shuffled(count: number, cycle: number, salt: number): { number }
	local seed = (cycle * 7919 + salt * 104729 + 12345) % 2147483647
	local order = table.create(count, 0)
	for i = 1, count do
		order[i] = i
	end
	for i = count, 2, -1 do
		seed = seed * 48271 % 2147483647
		local j = seed // 1024 % i + 1
		order[i], order[j] = order[j], order[i]
	end
	return order
end

-- Cette méthode permet de tirer la mission d'une réserve pour un jour : chaque mission sort une fois par cycle (autant de
-- jours que de missions), jamais la même deux jours de suite.
local function draw(pool: { Mission }, day: number, salt: number): Mission
	local count = #pool
	local cycle = day // count
	local order = shuffled(count, cycle, salt)
	local before = shuffled(count, cycle - 1, salt)
	if order[1] == before[count] then
		order[1], order[2] = order[2], order[1]
	end
	return pool[order[day % count + 1]]
end

-- Cette méthode permet de lister les trois missions d'un jour UTC, dans l'ordre d'affichage, lorsque le serveur les fait
-- avancer ou que le client les montre.
function MissionRules.ofDay(day: number): { Mission }
	return { MissionRules.LOGIN, draw(MissionRules.EASY, day, 1), draw(MissionRules.SKILL, day, 2) }
end

-- Cette méthode permet de retrouver une mission d'un jour par son id ; nil si elle n'est pas de ce jour.
function MissionRules.find(day: number, id: any): Mission?
	for _, mission in MissionRules.ofDay(day) do
		if mission.id == id then
			return mission
		end
	end
	return nil
end

-- Cette méthode permet de donner les paramètres du texte d'une mission (`{n}` objectif, `{v}` vitesse à dépasser)
-- lorsqu'un écran l'affiche.
function MissionRules.textArgs(mission: Mission): { [string]: any }
	return { n = mission.target, v = MissionRules.FAST_SPEED }
end

-- ── Avancée ────────────────────────────────────────────────────────────────

-- Cette méthode permet de donner ce qu'un kill crédité apporte à chaque mission (bots compris) lorsque le serveur le
-- compte ; seules celles du jour seront gardées (`forDay`).
function MissionRules.killCounts(facts: KillFacts): { [string]: number }
	local counts: { [string]: number } = { kills = 1 }
	if facts.melee then
		counts.knifeKills = 1
	end
	if facts.airborne then
		counts.airKills = 1
	end
	if facts.speed > MissionRules.FAST_SPEED then
		counts.fastKill = 1
	end
	if facts.headshot and facts.weapon == MissionRules.HEADSHOT_WEAPON then
		counts.awpHeadshots = 1
	end
	if facts.streak > 0 then
		counts.streak = facts.streak
	end
	return counts
end

-- Cette méthode permet de donner ce qu'une fin de manche apporte à chaque mission : rien si elle n'est pas jouée (AFK,
-- #401) ; `rank` : place au classement, bots compris (nil : pas classé).
function MissionRules.roundCounts(played: boolean, rank: number?): { [string]: number }
	if not played then
		return {}
	end
	return { rounds = 1, topThree = if rank and rank <= MissionRules.TOP_PLACE then 1 else nil }
end

-- Cette méthode permet de ne garder d'une avancée que les missions du jour lorsqu'elle va être enregistrée ; nil si aucune
-- n'avance.
function MissionRules.forDay(day: number, counts: { [string]: number }): Delta?
	local kept: { [string]: number } = {}
	for _, mission in MissionRules.ofDay(day) do
		local n = counts[mission.id]
		if mission.kind ~= "login" and isCount(n) and n > 0 then
			kept[mission.id] = n
		end
	end
	return if next(kept) ~= nil then { day = day, counts = kept } else nil
end

-- Cette méthode permet de réunir deux quantités d'une mission selon son mode (somme ou meilleure valeur).
local function combine(mission: Mission, a: number, b: number): number
	return if mission.mode == "best" then math.max(a, b) else a + b
end

-- Cette méthode permet de réunir deux avancées du même jour lorsque plusieurs kills attendent la même écriture ; pure.
function MissionRules.mergeDeltas(a: Delta?, b: Delta): Delta
	if not a then
		return b
	end
	local counts = table.clone(a.counts)
	for _, mission in MissionRules.ofDay(b.day) do
		local n = b.counts[mission.id]
		if n then
			counts[mission.id] = combine(mission, counts[mission.id] or 0, n)
		end
	end
	return { day = b.day, counts = counts }
end

-- ── Enregistrement ─────────────────────────────────────────────────────────

-- Cette méthode permet de créer les missions d'un joueur qui n'en a pas encore (nouveau joueur, schéma 5 et avant).
function MissionRules.empty(): Missions
	return { day = 0, counts = {}, claimed = {}, owed = { dollars = 0, xp = 0, crates = 0 } }
end

-- Cette méthode permet de savoir si des missions relues sont réécrivables lorsqu'un enregistrement est chargé ou
-- fusionné : absentes, ou champs du bon type. Toute autre forme coupe la sauvegarde (jamais écrasée).
function MissionRules.isWritable(raw: any): boolean
	if raw == nil then
		return true
	end
	if type(raw) ~= "table" or not isCount(raw.day) then
		return false
	end
	for _, field in { "counts", "claimed", "owed" } do
		if raw[field] ~= nil and type(raw[field]) ~= "table" then
			return false
		end
	end
	for id, n in raw.counts or {} do
		if type(id) ~= "string" or not isCount(n) then
			return false
		end
	end
	for _, field in { "dollars", "xp", "crates" } do
		local n = raw.owed and raw.owed[field]
		if n ~= nil and not isCount(n) then
			return false
		end
	end
	return true
end

-- Cette méthode permet de lire des missions (copie assainie) lorsqu'un enregistrement est chargé, fusionné ou vient d'être
-- écrit : absentes ou illisibles → missions de départ.
function MissionRules.read(raw: any): Missions
	if raw == nil or not MissionRules.isWritable(raw) then
		return MissionRules.empty()
	end
	local claimed: { string } = {}
	for _, id in ipairs(raw.claimed or {}) do
		if type(id) == "string" and #id <= MissionRules.MAX_ID_LENGTH and not table.find(claimed, id) then
			table.insert(claimed, id)
		end
	end
	local owed = raw.owed or {}
	return {
		day = raw.day,
		counts = table.clone(raw.counts or {}),
		claimed = claimed,
		owed = { dollars = owed.dollars or 0, xp = owed.xp or 0, crates = owed.crates or 0 },
	}
end

-- Cette méthode permet de lire l'avancée d'une mission, bornée à son objectif ; « Se connecter » est toujours faite.
local function countOf(missions: Missions, mission: Mission): number
	if mission.kind == "login" then
		return mission.target
	end
	return math.min(missions.counts[mission.id] or 0, mission.target)
end

-- Cette méthode permet de savoir si la récompense d'une mission du jour `missions.day` est déjà récupérée.
local function isClaimed(missions: Missions, rewardDay: number, mission: Mission): boolean
	if mission.kind == "login" then
		return rewardDay >= missions.day
	end
	return table.find(missions.claimed, mission.id) ~= nil
end

-- Cette méthode permet de savoir si toutes les missions du jour des compteurs remplissent une condition.
local function all(missions: Missions, test: (Mission) -> boolean): boolean
	for _, mission in MissionRules.ofDay(missions.day) do
		if not test(mission) then
			return false
		end
	end
	return true
end

-- Cette méthode permet de savoir si une mission a avancé le jour des compteurs lorsque ce jour se ferme.
local function hasPlayed(missions: Missions): boolean
	for _, n in missions.counts do
		if n > 0 then
			return true
		end
	end
	return false
end

-- Cette méthode permet de passer au jour `day` lorsqu'il est plus récent que celui des compteurs : remise à zéro, et ce
-- qui était fini sans être récupéré (« Se connecter » et la caisse des trois compris) ajouté à `owed`. Pure : rend les
-- missions et `rewardDay` à jour ; un jour passé (serveur en retard) ne change rien.
function MissionRules.advance(raw: any, rewardDay: number, day: number): (Missions, number)
	local missions = MissionRules.read(raw)
	if day <= missions.day then
		return missions, rewardDay
	end
	local owed = table.clone(missions.owed)
	-- Rien à verser pour un jour sans avancée : un versement d'office ouvre le jour suivant sans que le joueur ait joué, et
	-- « Se connecter », toujours faite, serait sinon versée à chaque visite sans un clic
	if hasPlayed(missions) then
		local allDone, allClaimed = true, true
		for _, mission in MissionRules.ofDay(missions.day) do
			local done = countOf(missions, mission) >= mission.target
			local claimed = isClaimed(missions, rewardDay, mission)
			allDone = allDone and done
			allClaimed = allClaimed and claimed
			if done and not claimed then
				owed.dollars += mission.dollars
				owed.xp += mission.xp
			end
		end
		if allDone and not allClaimed and EconomyRules.SHOP_ENABLED then
			owed.crates += MissionRules.BONUS_CRATES
		end
		rewardDay = math.max(rewardDay, missions.day)
	end
	return { day = day, counts = {}, claimed = {}, owed = owed }, rewardDay
end

-- Cette méthode permet d'ajouter une avancée aux missions lorsqu'un lot est fusionné ou affiché : jour suivant ouvert au
-- besoin, avancée d'un jour passé ignorée. Pure : rend les missions et `rewardDay` à jour.
function MissionRules.apply(raw: any, rewardDay: number, delta: Delta): (Missions, number)
	local missions, nextRewardDay = MissionRules.advance(raw, rewardDay, delta.day)
	if delta.day < missions.day then
		return missions, nextRewardDay
	end
	for _, mission in MissionRules.ofDay(delta.day) do
		local n = delta.counts[mission.id]
		if n then
			missions.counts[mission.id] = math.min(combine(mission, countOf(missions, mission), n), mission.target)
		end
	end
	return missions, nextRewardDay
end

-- Cette méthode permet de savoir si des récompenses de jours passés restent à verser au jour `day` lorsque le serveur
-- décide de lancer une écriture.
function MissionRules.hasOwed(raw: any, rewardDay: number, day: number): boolean
	local owed = MissionRules.advance(raw, rewardDay, day).owed
	return owed.dollars > 0 or owed.xp > 0 or owed.crates > 0
end

-- ── Récompenses ────────────────────────────────────────────────────────────

-- Ce qu'une transaction a versé : récompense demandée (`id`, nil si refusée : `reason`), dollars crédités de la mission
-- et des jours passés (`owedDollars`), XP et caisses en tout, passage de niveau
export type Paid = {
	id: string?,
	reason: string?,
	dollars: number,
	owedDollars: number,
	xp: number,
	crates: number,
	level: LevelRules.Applied?,
}
-- Part de l'enregistrement de l'inventaire changée par une récompense (InventoryRules.Record)
type Account = { wallet: WalletRules.Wallet, progress: LevelRules.Progress, missions: Missions }

-- Cette méthode permet de savoir pourquoi une récompense du jour ne peut pas être récupérée ; nil si elle peut l'être.
local function refusal(missions: Missions, rewardDay: number, mission: Mission?): string?
	if not mission then
		return "unknown"
	elseif isClaimed(missions, rewardDay, mission) then
		return "claimed"
	elseif countOf(missions, mission) < mission.target then
		return "unfinished"
	end
	return nil
end

-- Cette méthode permet de verser les récompenses des jours passés, puis celle de la mission `id` (nil : aucune demandée),
-- à un enregistrement stocké lorsque la transaction s'applique ; la troisième récupérée donne la caisse. Modifie `account`
-- (copie donnée par InventoryStore.transact) ; nil et le motif si rien n'est à verser (rien d'écrit).
function MissionRules.pay<T>(account: T & Account, id: string?, day: number): ((T & Account)?, any)
	if not EconomyRules.isDay(day) then
		return nil, "invalid"
	end
	local missions, rewardDay = MissionRules.advance(account.missions, account.wallet.rewardDay, day)
	-- Compteurs d'un jour plus récent (serveur en retard d'une horloge) : rien à récupérer pour ce jour-ci
	local mission = if id and missions.day == day then MissionRules.find(day, id) else nil
	local reason = if id then refusal(missions, rewardDay, mission) else nil
	local owed = missions.owed
	local dollars, xp = 0, 0
	if mission and not reason then
		dollars, xp = mission.dollars, mission.xp
		if mission.kind == "login" then
			rewardDay = day
		else
			table.insert(missions.claimed, mission.id)
		end
		local complete = all(missions, function(each)
			return isClaimed(missions, rewardDay, each)
		end)
		if complete and EconomyRules.SHOP_ENABLED then
			owed.crates += MissionRules.BONUS_CRATES
		end
	end
	if dollars + xp + owed.dollars + owed.xp + owed.crates <= 0 then
		return nil, reason or "nothing"
	end
	local wallet, owedDollars = WalletRules.credit(account.wallet, owed.dollars, WalletRules.DOLLARS)
	local credited
	wallet, credited = WalletRules.credit(wallet, dollars, WalletRules.DOLLARS)
	wallet.rewardDay = rewardDay
	local totalXp = xp + owed.xp
	local progress, level = LevelRules.addXp(account.progress, totalXp)
	-- Au plafond de caisses en attente, le reste est versé plus tard (comme une caisse de palier)
	local crates = math.min(owed.crates, LevelRules.MAX_CRATES - progress.crates.basic)
	progress.crates.basic += crates
	missions.owed = { dollars = 0, xp = 0, crates = owed.crates - crates }
	account.wallet, account.progress, account.missions = wallet, progress, missions
	return account,
		{
			id = if reason then nil else id,
			reason = reason,
			dollars = credited,
			owedDollars = owedDollars,
			xp = totalXp,
			crates = crates,
			level = level,
		} :: Paid
end

-- ── Lecture par le client ──────────────────────────────────────────────────

-- État d'une mission affichée : en cours, à récupérer, récupérée
export type Entry = { mission: Mission, count: number, state: "open" | "ready" | "claimed" }
-- `complete` : les trois récupérées, caisse donnée ; `secondsLeft` : temps jusqu'aux missions suivantes (minuit UTC)
export type View = { entries: { Entry }, complete: boolean, secondsLeft: number }

-- Cette méthode permet d'écrire les missions dans l'attribut du Player lorsqu'elles changent : jour des compteurs, dernier
-- jour de « Se connecter » récupéré, puis « id=avancée » par mission, suivi de « * » si elle est récupérée.
function MissionRules.encode(missions: Missions, rewardDay: number): string
	local parts = { tostring(missions.day), tostring(rewardDay) }
	for _, mission in MissionRules.ofDay(missions.day) do
		if mission.kind ~= "login" then
			local mark = if isClaimed(missions, rewardDay, mission) then "*" else ""
			table.insert(parts, mission.id .. "=" .. countOf(missions, mission) .. mark)
		end
	end
	return table.concat(parts, "|")
end

-- Cette méthode permet de donner les missions à afficher d'après l'attribut du Player et l'heure du serveur ; nil (pas
-- chargées, missions coupées) si l'attribut est absent ou illisible. Attribut d'un jour passé : missions neuves.
function MissionRules.view(attribute: any, now: number): View?
	if type(attribute) ~= "string" then
		return nil
	end
	local parts = string.split(attribute, "|")
	local day, rewardDay = tonumber(parts[1]), tonumber(parts[2] or "")
	if not (isCount(day) and isCount(rewardDay)) then
		return nil
	end
	local missions = MissionRules.empty()
	missions.day = day :: number
	for i = 3, #parts do
		local id, count, mark = string.match(parts[i], "^(%w+)=(%d+)(%*?)$")
		if id then
			missions.counts[id] = tonumber(count) :: number
			if mark == "*" then
				table.insert(missions.claimed, id)
			end
		end
	end
	missions = MissionRules.advance(missions, rewardDay :: number, EconomyRules.day(now))
	local entries: { Entry } = {}
	local complete = true
	for _, mission in MissionRules.ofDay(missions.day) do
		local count = countOf(missions, mission)
		local claimed = isClaimed(missions, rewardDay :: number, mission)
		complete = complete and claimed
		table.insert(entries, {
			mission = mission,
			count = count,
			state = if claimed then "claimed" elseif count >= mission.target then "ready" else "open",
		})
	end
	return { entries = entries, complete = complete, secondsLeft = EconomyRules.secondsUntilNextDay(now) }
end

-- Cette méthode permet d'écrire le temps restant avant les missions suivantes : gabarit français et ses arguments
-- (« 9 H 12 », « 12 MIN » sous l'heure, minute entamée comptée).
function MissionRules.countdown(seconds: number): (string, { [string]: any })
	local minutes = math.max(math.ceil(seconds / 60), 1)
	if minutes < 60 then
		return "NOUVELLES DANS {m} MIN", { m = minutes }
	end
	return "NOUVELLES DANS {h} H {m}", { h = minutes // 60, m = string.format("%02d", minutes % 60) }
end

return MissionRules
