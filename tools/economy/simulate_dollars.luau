-- Simulation du barème des dollars (#736, docs/economie.md « Deux monnaies ») : gains par manche, par heure et caisses
-- basiques par semaine sur des manches types, calculés avec les vraies règles (EconomyRules, ShopCatalog.BASIC_PRICE).
-- Les kills par manche sont des hypothèses (non mesurées) : les changer ici si des mesures arrivent (analytics).
-- Missions du jour (#731, missions.luau) : ce qu'elles ajoutent par jour, selon le nombre de manches jouées.
-- Lancer depuis la racine du dépôt : lune run tools/economy/simulate_dollars.luau
local Loader = require("../../tests/lib/Loader")
local MissionSim = require("./missions")

local loaded = Loader.new({})
local Economy = loaded:require("src/shared/EconomyRules")
local Shop = loaded:require("src/shared/ShopCatalog")

local SAMPLES = 20000
-- 300 s de manche + bandeau 6 s + vote ≤ 10 s + révélation 1,5 s + clip ~10 s ≈ 325 s
local ROUNDS_PER_HOUR = 11
local HOURS_PER_WEEK = 7 -- joueur régulier : 1 h par jour
local CRATE = Shop.BASIC_PRICE

-- Manche type : kills moyens (loi de Poisson), autres humains en jeu, humains battus (tirage), chance de victoire
type Scenario = {
	name: string,
	played: boolean,
	botKills: number,
	playerKills: number,
	humans: number,
	beaten: () -> number,
	winP: number,
	topThree: number, -- chance de finir dans les trois premiers, bots compris (hypothèse, missions #731)
}

local SCENARIOS: { Scenario } = {
	{
		name = "AFK",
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
	{
		name = "Seul contre des bots, moyen",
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
	{
		name = "Seul contre des bots, expert",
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
	{
		name = "Partie faible",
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
	{
		name = "Partie moyenne",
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
	{
		name = "Très bonne partie",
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

-- Cette méthode permet de calculer une manche comme DollarGains (kills au fil de l'eau sous le plafond, puis fin de
-- manche) lorsqu'un tirage est simulé ; rend le gain et s'il a touché le plafond.
local function simulateRound(s: Scenario): (number, boolean)
	if not s.played then
		return 0, false
	end
	local bots, players = poisson(s.botKills), poisson(s.playerKills)
	local earned = 0
	for rank = 1, bots do
		earned += Economy.capRound(Economy.killGain(true, rank), earned)
	end
	for rank = 1, players do
		earned += Economy.capRound(Economy.killGain(false, rank), earned)
	end
	local won = math.random() < s.winP
	local activity = { reach = Economy.PLAYED_MIN_REACH, hits = 1 }
	local standing = { humans = s.humans, beaten = s.beaten() }
	local gain = Economy.roundGain(bots + players, 300, activity, won, standing)
	earned += Economy.capRound(gain, earned)
	return earned, earned >= Economy.ROUND_CAP
end

print(
	string.format(
		"Caisse basique %d $ ; %d manches/h ; joueur régulier %d h/semaine ; %d tirages par scénario",
		CRATE,
		ROUNDS_PER_HOUR,
		HOURS_PER_WEEK,
		SAMPLES
	)
)
print(string.format("%-30s %9s %8s %9s %10s %9s", "scénario", "$/manche", "man./c.", "$/h", "c./sem.", "plafond"))
for _, s in SCENARIOS do
	local sum, capped = 0, 0
	for _ = 1, SAMPLES do
		local gain, atCap = simulateRound(s)
		sum += gain
		capped += if atCap then 1 else 0
	end
	local mean = sum / SAMPLES
	local perHour = mean * ROUNDS_PER_HOUR
	print(
		string.format(
			"%-30s %9.0f %8s %9.0f %10.1f %8.0f%%",
			s.name,
			mean,
			if mean > 0 then string.format("%.2f", CRATE / mean) else "-",
			perHour,
			perHour * HOURS_PER_WEEK / CRATE,
			capped * 100 / SAMPLES
		)
	)
end

-- Missions du jour (#731) : moyenne sur DAYS jours, à 0 (connexion seule), 3 et 11 manches par jour, et borne haute
local DAYS = 4000
local FIRST_DAY = 20809
print("")
print("Missions du jour, par jour joué (caisse comptée à son prix)")
print(string.format("%-30s %9s %8s %8s %8s %10s", "scénario", "manches/j", "$", "XP", "caisse", "part de $"))
for _, s in SCENARIOS do
	-- Dollars d'une manche, pour rapporter les missions à ce que le jeu donne le même jour
	local perRound = 0
	for _ = 1, SAMPLES do
		perRound += simulateRound(s) / SAMPLES
	end
	local round = { played = s.played, kills = s.botKills + s.playerKills, topThree = s.topThree }
	for _, count in { 3, ROUNDS_PER_HOUR } do
		local dollars, xp, crates = 0, 0, 0
		for day = FIRST_DAY, FIRST_DAY + DAYS - 1 do
			local gain = MissionSim.day(day, count, function()
				return round
			end)
			dollars += gain.dollars / DAYS
			xp += gain.xp / DAYS
			crates += gain.crates / DAYS
		end
		local played = perRound * count
		print(
			string.format(
				"%-30s %9d %8.0f %8.0f %8.2f %10s",
				s.name,
				count,
				dollars,
				xp,
				crates,
				if played > 0 then string.format("+%.0f %%", (dollars + crates * CRATE) * 100 / played) else "-"
			)
		)
	end
end
local top = MissionSim.day(FIRST_DAY, 0, function()
	return { played = false, kills = 0, topThree = 0 }
end, true)
print(string.format("%-30s %9s %8d %8d %8.2f", "Borne haute (tout fini)", "-", top.dollars, top.xp, top.crates))
