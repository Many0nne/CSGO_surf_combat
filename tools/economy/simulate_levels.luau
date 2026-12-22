-- Simulation du niveau de compte (#728, docs/economie.md « Niveau de compte ») : manches et heures pour atteindre un
-- niveau, caisses de palier gagnées par semaine, comparées aux dollars gagnés (caisses basiques payables) et au budget
-- de gemmes gratuites. Même méthode que simulate_dollars.luau (#736) : manches types tirées (kills en loi de Poisson),
-- dollars calculés avec les vraies règles (EconomyRules). Le barème d'XP et les courbes sont les candidats de l'étape 1
-- (pas encore de LevelRules dans src/) : les remplacer par LevelRules quand il existe.
-- Missions du jour (#731, missions.luau) : XP, dollars et caisses de chaque jour joué ajoutés.
-- Lancer depuis la racine du dépôt : lune run tools/economy/simulate_levels.luau [courbe] [profil] [sans-missions]
-- (`courbe` : A, B, C ou `-` ; `profil` : 1 à 5 ou `-`). Un profil par processus se lance en parallèle.
local process = require("@lune/process")
local Loader = require("../../tests/lib/Loader")
local MissionSim = require("./missions")

local loaded = Loader.new({})
local Economy = loaded:require("src/shared/EconomyRules")
local Shop = loaded:require("src/shared/ShopCatalog")

local PLAYERS = 400 -- joueurs simulés par profil
local WEEKS = 52
local ROUNDS_PER_HOUR = 11 -- comme simulate_dollars : manche de ~325 s
local SEED = 728
local TIER_EVERY = 5 -- une caisse tous les 5 niveaux (décision de l'utilisateur)
-- Variante proposée : la caisse de palier est premium (gemmes) aux multiples de 25, basique (dollars) aux autres
local PREMIUM_EVERY = 25

local ONLY_CURVE = if process.args[1] ~= "-" then process.args[1] else nil
local ONLY_PROFILE = tonumber(process.args[2])
local WITH_MISSIONS = process.args[3] ~= "sans-missions"
local FIRST_DAY = 20809

-- Barème d'XP candidat (étape 1)
local XP = {
	roundPlayed = 100, -- manche jouée (règle #401)
	playerKill = 20, -- 1er kill de joueur de la manche
	playerDecay = 0.9, -- même décroissance que les dollars
	botKill = 10, -- 1er kill de bot : moitié d'un kill de joueur
	botDecay = 0.85,
	placePerHuman = 25, -- par humain (manche jouée) fini derrière soi ; 0 sans 2 vrais joueurs
	placeMaxHumans = 7, -- serveur de 8
}

-- Courbes candidates : XP pour passer du niveau n au niveau n + 1 (on commence au niveau 1)
local BASE = 400
local CURVES: { { name: string, cost: (n: number) -> number } } = {
	{
		name = "A géométrique +10 %/niveau",
		cost = function(n)
			return math.floor(BASE * 1.1 ^ (n - 1) / 10 + 0.5) * 10
		end,
	},
	{
		name = "B linéaire +40 XP/niveau",
		cost = function(n)
			return BASE + 40 * (n - 1)
		end,
	},
	{
		name = "C linéaire plafonnée à 2 000",
		cost = function(n)
			return math.min(BASE + 40 * (n - 1), 2000)
		end,
	},
}

-- Manche type : kills moyens (Poisson), autres humains en jeu, humains battus, chance de victoire (cf. simulate_dollars)
type Scenario = {
	played: boolean,
	botKills: number,
	playerKills: number,
	humans: number,
	beaten: () -> number,
	winP: number,
	topThree: number, -- chance de finir dans les trois premiers, bots compris (hypothèse, missions #731)
}

local S: { [string]: Scenario } = {
	-- Script qui contourne #401 (déplace le personnage loin de son apparition) : manche jouée, rien d'autre
	script = {
		played = true,
		botKills = 0,
		playerKills = 0,
		humans = 0,
		beaten = function()
			return 0
		end,
		winP = 0,
		topThree = 0,
	},
	afk = {
		played = false,
		botKills = 0,
		playerKills = 0,
		humans = 3,
		beaten = function()
			return 0
		end,
		winP = 0,
		topThree = 0,
	},
	botsAvg = {
		played = true,
		botKills = 12,
		playerKills = 0,
		humans = 0,
		beaten = function()
			return 0
		end,
		winP = 0.2,
		topThree = 0.5,
	},
	botsExpert = {
		played = true,
		botKills = 30,
		playerKills = 0,
		humans = 0,
		beaten = function()
			return 0
		end,
		winP = 0.8,
		topThree = 1,
	},
	weak = {
		played = true,
		botKills = 3,
		playerKills = 2,
		humans = 1,
		beaten = function()
			return math.random(0, 1)
		end,
		winP = 0,
		topThree = 0.1,
	},
	avg = {
		played = true,
		botKills = 5,
		playerKills = 6,
		humans = 3,
		beaten = function()
			return math.random(0, 3)
		end,
		winP = 0.15,
		topThree = 0.4,
	},
	great = {
		played = true,
		botKills = 8,
		playerKills = 15,
		humans = 3,
		beaten = function()
			return if math.random() < 0.7 then 3 else 2
		end,
		winP = 0.6,
		topThree = 0.95,
	},
}

-- Profil : manches par semaine et mélange de manches types (poids)
-- `days` : jours joués par semaine (missions du jour)
type Profile = { name: string, roundsPerWeek: number, days: number, mix: { { scenario: Scenario, weight: number } } }
local PROFILES: { Profile } = {
	{
		name = "Occasionnel (1 h/semaine)",
		roundsPerWeek = ROUNDS_PER_HOUR,
		days = 1,
		mix = {
			{ scenario = S.weak, weight = 0.4 },
			{ scenario = S.avg, weight = 0.4 },
			{ scenario = S.botsAvg, weight = 0.2 },
		},
	},
	{
		name = "Quotidien (1 h/jour)",
		roundsPerWeek = ROUNDS_PER_HOUR * 7,
		days = 7,
		mix = {
			{ scenario = S.weak, weight = 0.2 },
			{ scenario = S.avg, weight = 0.6 },
			{ scenario = S.great, weight = 0.2 },
		},
	},
	{
		name = "Régulier (3 h/jour)",
		roundsPerWeek = ROUNDS_PER_HOUR * 21,
		days = 7,
		mix = {
			{ scenario = S.weak, weight = 0.2 },
			{ scenario = S.avg, weight = 0.6 },
			{ scenario = S.great, weight = 0.2 },
		},
	},
	{
		name = "Farmeur de bots (3 h/jour)",
		roundsPerWeek = ROUNDS_PER_HOUR * 21,
		days = 7,
		mix = { { scenario = S.botsExpert, weight = 1 } },
	},
	{
		name = "Script anti-#401 (24 h/24)",
		roundsPerWeek = ROUNDS_PER_HOUR * 24 * 7,
		days = 7,
		mix = { { scenario = S.script, weight = 1 } },
	},
}

-- Cette méthode permet de tirer un nombre de Poisson de moyenne `mean` lorsqu'un nombre de kills est simulé.
local function poisson(mean: number): number
	if mean <= 0 then
		return 0
	end
	local limit, k, p = math.exp(-mean), 0, 1
	repeat
		k += 1
		p *= math.random()
	until p <= limit
	return k - 1
end

-- Cette méthode permet de calculer la somme décroissante de `count` gains (base × decay^(rang − 1)) lorsqu'une manche
-- crédite ses kills.
local function decaying(base: number, decay: number, count: number): number
	local sum = 0
	for rank = 1, count do
		sum += math.floor(base * decay ^ (rank - 1) + 0.5)
	end
	return sum
end

-- Cette méthode permet de tirer une manche d'un scénario lorsqu'un profil joue : rend l'XP et les dollars gagnés.
local function playRound(s: Scenario): (number, number)
	if not s.played then
		return 0, 0
	end
	local bots, players = poisson(s.botKills), poisson(s.playerKills)
	local beaten = s.beaten()
	-- Place : seulement les humains battus dont la manche est jouée, donc 0 sans un autre vrai joueur
	local xp = XP.roundPlayed
		+ decaying(XP.playerKill, XP.playerDecay, players)
		+ decaying(XP.botKill, XP.botDecay, bots)
		+ XP.placePerHuman * math.clamp(if s.humans >= 1 then beaten else 0, 0, XP.placeMaxHumans)
	local dollars = 0
	for rank = 1, bots do
		dollars += Economy.capRound(Economy.killGain(true, rank), dollars)
	end
	for rank = 1, players do
		dollars += Economy.capRound(Economy.killGain(false, rank), dollars)
	end
	local won = math.random() < s.winP
	local activity = { reach = Economy.PLAYED_MIN_REACH, hits = 1 }
	dollars += Economy.capRound(
		Economy.roundGain(bots + players, 300, activity, won, { humans = s.humans, beaten = beaten }),
		dollars
	)
	return xp, dollars
end

-- Cette méthode permet de choisir une manche type selon les poids du profil lorsqu'une manche est tirée.
local function pick(p: Profile): Scenario
	local r = math.random()
	for _, entry in p.mix do
		r -= entry.weight
		if r <= 0 then
			return entry.scenario
		end
	end
	return p.mix[#p.mix].scenario
end

local MILESTONES = { 2, 5, 10, 20, 50, 100 }
local REPORT_WEEKS = { 1, 4, 12, 52 }

-- XP moyenne par manche des scénarios (repère du barème)
math.randomseed(SEED)
print("XP moyenne par manche (barème candidat, 20 000 tirages) :")
for _, entry in
	{
		{ "AFK", S.afk },
		{ "Seul contre des bots, moyen", S.botsAvg },
		{ "Seul contre des bots, expert", S.botsExpert },
		{ "Partie faible", S.weak },
		{ "Partie moyenne", S.avg },
		{ "Très bonne partie", S.great },
	}
do
	local sumXp, sumD = 0, 0
	for _ = 1, 20000 do
		local xp, dollars = playRound(entry[2])
		sumXp += xp
		sumD += dollars
	end
	print(string.format("  %-30s %6.0f XP   %7.0f $", entry[1], sumXp / 20000, sumD / 20000))
end

for _, curve in CURVES do
	if ONLY_CURVE and string.sub(curve.name, 1, 1) ~= ONLY_CURVE then
		continue
	end
	print("")
	print(string.format("=== Courbe %s (niveau 1 → 2 : %d XP) ===", curve.name, curve.cost(1)))
	local cumulative = 0
	local line = {}
	for n = 1, 99 do
		cumulative += curve.cost(n)
		for _, m in MILESTONES do
			if n + 1 == m then
				table.insert(line, string.format("niv. %d : %d XP", m, cumulative))
			end
		end
	end
	print("  XP totale : " .. table.concat(line, " ; "))
	for index, profile in PROFILES do
		if ONLY_PROFILE and index ~= ONLY_PROFILE then
			continue
		end
		math.randomseed(SEED)
		-- Cette méthode permet de tirer une manche vue par les missions selon le mélange du profil.
		local function missionRound(): MissionSim.Round
			local s = pick(profile)
			return { played = s.played, kills = s.botKills + s.playerKills, topThree = s.topThree }
		end
		local missionCrates = 0
		-- reach[m] : somme des manches pour atteindre m (nil si jamais en 52 semaines), reached[m] : joueurs l'ayant atteint
		local reachSum, reachedCount = {}, {}
		local cratesByWeek = table.create(WEEKS, 0)
		local premiumTotal = 0
		local dollarsByWeek = table.create(WEEKS, 0)
		local levelAtWeek = table.create(WEEKS, 0)
		for _ = 1, PLAYERS do
			local level, xp, rounds = 1, 0, 0
			for week = 1, WEEKS do
				local perDay = profile.roundsPerWeek // profile.days
				for played = 1, profile.roundsPerWeek do
					rounds += 1
					local gained, dollars = playRound(pick(profile))
					-- Missions du jour récupérées après la deuxième manche (tirées sur toutes les manches du jour)
					if WITH_MISSIONS and played % perDay == math.min(2, perDay) % perDay then
						local day = FIRST_DAY + (week - 1) * 7 + played // perDay
						local mission = MissionSim.day(day, perDay, missionRound)
						gained += mission.xp
						dollars += mission.dollars
						missionCrates += mission.crates
					end
					xp += gained
					dollarsByWeek[week] += dollars
					while xp >= curve.cost(level) do
						xp -= curve.cost(level)
						level += 1
						if level % TIER_EVERY == 0 then
							cratesByWeek[week] += 1
						end
						if level % PREMIUM_EVERY == 0 then
							premiumTotal += 1
						end
						for _, m in MILESTONES do
							if level == m then
								reachSum[m] = (reachSum[m] or 0) + rounds
								reachedCount[m] = (reachedCount[m] or 0) + 1
							end
						end
					end
				end
				levelAtWeek[week] += level
			end
		end
		local reach = {}
		for _, m in MILESTONES do
			local count = reachedCount[m] or 0
			if count == PLAYERS then
				local r = reachSum[m] / PLAYERS
				table.insert(reach, string.format("niv. %d : %.0f m. (%.1f h)", m, r, r / ROUNDS_PER_HOUR))
			elseif count > 0 then
				table.insert(reach, string.format("niv. %d : %d %% en 1 an", m, count * 100 // PLAYERS))
			else
				table.insert(reach, string.format("niv. %d : jamais en 1 an", m))
			end
		end
		print(string.format("  %s", profile.name))
		print("    " .. table.concat(reach, " ; "))
		-- Cumuls depuis la 1re semaine : une semaine seule est bruitée (les joueurs passent les paliers ensemble)
		local weeks = {}
		for _, w in REPORT_WEEKS do
			local crates, dollars = 0, 0
			for week = 1, w do
				crates += cratesByWeek[week]
				dollars += dollarsByWeek[week]
			end
			table.insert(
				weeks,
				string.format(
					"%d sem. : niv. %.0f, %.1f caisses de palier, %.0f basiques payables en dollars",
					w,
					levelAtWeek[w] / PLAYERS,
					crates / PLAYERS,
					dollars / PLAYERS / Shop.BASIC_PRICE
				)
			)
		end
		print("    " .. table.concat(weeks, "\n    "))
		local total = 0
		for w = 1, WEEKS do
			total += cratesByWeek[w]
		end
		print(
			string.format(
				"    1 an : %.1f caisses de palier, dont %.1f aux multiples de %d (variante premium) ; %.0f caisses de missions",
				total / PLAYERS,
				premiumTotal / PLAYERS,
				PREMIUM_EVERY,
				missionCrates / PLAYERS
			)
		)
	end
end
