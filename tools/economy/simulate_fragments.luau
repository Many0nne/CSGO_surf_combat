-- Simulation des fragments de caisse (#729, docs/economie.md « Fragments de caisse ») : caisses basiques gagnées par jour et
-- par semaine selon le barème (fragments par place, plafond du jour) et le minimum de vrais joueurs, à côté des caisses du
-- niveau de compte (#728), des missions du jour (#731) et de celles payables avec les dollars gagnés (#736). Calculée avec
-- les vraies règles (FragmentRules, LevelRules, EconomyRules, MissionRules) ; mêmes manches types que simulate_levels.luau.
-- Kills et nombre de vrais joueurs par manche : hypothèses, non mesurées.
-- Lancer depuis la racine du dépôt : lune run tools/economy/simulate_fragments.luau [barème] (`barème` : A, B ou C ; un
-- barème par processus se lance en parallèle, ~20 s chacun)
local process = require("@lune/process")
local Loader = require("../../tests/lib/Loader")
local MissionSim = require("./missions")

local loaded = Loader.new({})
local Economy = loaded:require("src/shared/EconomyRules")
local Fragments = loaded:require("src/shared/FragmentRules")
local Level = loaded:require("src/shared/LevelRules")
local Shop = loaded:require("src/shared/ShopCatalog")

local PLAYERS = 40 -- joueurs simulés par profil
local WEEKS = 12
local ROUNDS_PER_HOUR = 11 -- comme simulate_dollars : manche de ~325 s
local SEED = 729
local FIRST_DAY = 20809

type Barem = { name: string, byPlace: { number }, others: number, cap: number }
local BAREMS: { Barem } = {
	{ name = "A 3/2/1/1, 20 par jour", byPlace = { 3, 2, 1 }, others = 1, cap = 20 },
	{ name = "B 4/3/2/1, 40 par jour", byPlace = { 4, 3, 2 }, others = 1, cap = 40 },
	{ name = "C 6/4/3/2, 60 par jour", byPlace = { 6, 4, 3 }, others = 2, cap = 60 },
}

-- Manche type : kills moyens (Poisson), vrais joueurs (soi compris), place parmi eux, chance de victoire et de finir dans
-- les trois premiers, bots compris (missions)
type Scenario = {
	botKills: number,
	playerKills: number,
	players: number,
	place: () -> number,
	winP: number,
	topThree: number,
}
local S: { [string]: Scenario } = {
	botsExpert = {
		botKills = 30,
		playerKills = 0,
		players = 1,
		place = function()
			return 1
		end,
		winP = 0.8,
		topThree = 1,
	},
	botsAvg = {
		botKills = 12,
		playerKills = 0,
		players = 1,
		place = function()
			return 1
		end,
		winP = 0.2,
		topThree = 0.5,
	},
	weak = {
		botKills = 3,
		playerKills = 2,
		players = 2,
		place = function()
			return math.random(1, 2)
		end,
		winP = 0,
		topThree = 0.1,
	},
	avg = {
		botKills = 5,
		playerKills = 6,
		players = 4,
		place = function()
			return math.random(1, 4)
		end,
		winP = 0.15,
		topThree = 0.4,
	},
	great = {
		botKills = 8,
		playerKills = 15,
		players = 4,
		place = function()
			return if math.random() < 0.7 then 1 else 2
		end,
		winP = 0.6,
		topThree = 0.95,
	},
	-- Serveur plein de vrais joueurs, place au hasard
	full = {
		botKills = 0,
		playerKills = 11,
		players = 8,
		place = function()
			return math.random(1, 8)
		end,
		winP = 0.125,
		topThree = 0.375,
	},
	-- Deux comptes qui jouent ensemble pour les fragments : premier à chaque manche, quelques kills
	duo = {
		botKills = 5,
		playerKills = 5,
		players = 2,
		place = function()
			return 1
		end,
		winP = 1,
		topThree = 1,
	},
}

type Profile = { name: string, perDay: number, days: number, mix: { { scenario: Scenario, weight: number } } }
local MIXED = {
	{ scenario = S.weak, weight = 0.2 },
	{ scenario = S.avg, weight = 0.6 },
	{ scenario = S.great, weight = 0.2 },
}
local PROFILES: { Profile } = {
	{
		name = "Occasionnel (1 h/semaine)",
		perDay = ROUNDS_PER_HOUR,
		days = 1,
		mix = {
			{ scenario = S.weak, weight = 0.4 },
			{ scenario = S.avg, weight = 0.4 },
			{ scenario = S.botsAvg, weight = 0.2 },
		},
	},
	{ name = "Moyen (1 h/jour)", perDay = ROUNDS_PER_HOUR, days = 7, mix = MIXED },
	{ name = "Intensif (3 h/jour)", perDay = ROUNDS_PER_HOUR * 3, days = 7, mix = MIXED },
	{
		name = "Serveurs pleins (1 h/jour)",
		perDay = ROUNDS_PER_HOUR,
		days = 7,
		mix = { { scenario = S.full, weight = 1 } },
	},
	{
		name = "Serveurs a 2 joueurs (1 h/j)",
		perDay = ROUNDS_PER_HOUR,
		days = 7,
		mix = { { scenario = S.weak, weight = 1 } },
	},
	{
		name = "Farmeur de bots seul (3 h/j)",
		perDay = ROUNDS_PER_HOUR * 3,
		days = 7,
		mix = { { scenario = S.botsExpert, weight = 1 } },
	},
	{ name = "Duo de comptes (3 h/jour)", perDay = ROUNDS_PER_HOUR * 3, days = 7, mix = { { scenario = S.duo, weight = 1 } } },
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

-- Cette méthode permet de choisir une manche type selon les poids du profil lorsqu'une manche est tirée.
local function pick(profile: Profile): Scenario
	local r = math.random()
	for _, entry in profile.mix do
		r -= entry.weight
		if r <= 0 then
			return entry.scenario
		end
	end
	return profile.mix[#profile.mix].scenario
end

-- Cette méthode permet de tirer une manche lorsqu'un profil joue : rend son bilan (comme DollarGains) et ses dollars.
local function playRound(s: Scenario): (any, number)
	local place = s.place()
	local summary = {
		played = true,
		playerKills = poisson(s.playerKills),
		botKills = poisson(s.botKills),
		beaten = s.players - place,
		place = place,
		players = s.players,
	}
	local dollars = 0
	for rank = 1, summary.botKills do
		dollars += Economy.capRound(Economy.killGain(true, rank), dollars)
	end
	for rank = 1, summary.playerKills do
		dollars += Economy.capRound(Economy.killGain(false, rank), dollars)
	end
	local activity = { reach = Economy.PLAYED_MIN_REACH, hits = 1 }
	local standing = { humans = s.players - 1, beaten = summary.beaten }
	local kills = summary.playerKills + summary.botKills
	dollars += Economy.capRound(Economy.roundGain(kills, 300, activity, math.random() < s.winP, standing), dollars)
	return summary, dollars
end

-- Cette méthode permet de simuler un profil sous le barème en cours de FragmentRules lorsqu'une ligne du tableau est
-- calculée : caisses par semaine de chaque source, fragments par manche, part des jours au plafond et manche où il tombe.
local function simulate(profile: Profile)
	math.randomseed(SEED)
	-- Cette méthode permet de tirer une manche vue par les missions selon le mélange du profil.
	local function missionRound(): MissionSim.Round
		local s = pick(profile)
		return { played = true, kills = s.botKills + s.playerKills, topThree = s.topThree }
	end
	local fromFragments, basicLevels, premiumLevels, missions, dollars = 0, 0, 0, 0, 0
	local gained, rounds, cappedDays, capRound = 0, 0, 0, 0
	for _ = 1, PLAYERS do
		local progress = Level.empty()
		for week = 1, WEEKS do
			for d = 1, profile.days do
				local day = FIRST_DAY + (week - 1) * 7 + d
				local capped = false
				for played = 1, profile.perDay do
					rounds += 1
					local summary, money = playRound(pick(profile))
					dollars += money
					local gain = { amount = Fragments.roundGain(summary), day = day }
					local applied
					progress, applied = Level.applyRound(progress, day .. ":" .. played, Level.roundXp(summary), gain)
					gained += applied.fragments.gained
					fromFragments += applied.fragments.crates
					for _, kind in applied.crates do
						if kind == "premium" then
							premiumLevels += 1
						else
							basicLevels += 1
						end
					end
					if not capped and progress.fragments.today >= Fragments.DAILY_CAP then
						capped = true
						cappedDays += 1
						capRound += played
					end
					-- Caisses ouvertes au fur et à mesure (le plafond de caisses en attente ne joue pas)
					progress.crates.basic, progress.crates.premium = 0, 0
				end
				local mission = MissionSim.day(day, profile.perDay, missionRound)
				missions += mission.crates
				dollars += mission.dollars
				local levels
				progress, levels = Level.addXp(progress, mission.xp)
				for _, kind in if levels then levels.crates else {} do
					if kind == "premium" then
						premiumLevels += 1
					else
						basicLevels += 1
					end
				end
			end
		end
	end
	local weeks = PLAYERS * WEEKS
	return {
		perRound = gained / rounds,
		perDay = fromFragments / weeks / profile.days,
		perWeek = fromFragments / weeks,
		basicLevels = basicLevels / weeks,
		premiumLevels = premiumLevels / weeks,
		missions = missions / weeks,
		payable = dollars / weeks / Shop.BASIC_PRICE,
		cappedDays = cappedDays / (weeks * profile.days),
		capRound = if cappedDays > 0 then capRound / cappedDays else nil,
	}
end

print(
	string.format(
		"%d joueurs par profil, %d semaines, %d manches/h ; caisses par jour joue et par semaine, moyenne des %d semaines",
		PLAYERS,
		WEEKS,
		ROUNDS_PER_HOUR,
		WEEKS
	)
)
for _, minimum in { 2, 3 } do
	Fragments.MIN_PLAYERS = minimum
	for _, barem in BAREMS do
		if process.args[1] and string.sub(barem.name, 1, 1) ~= process.args[1] then
			continue
		end
		Fragments.BY_PLACE, Fragments.OTHERS, Fragments.DAILY_CAP = barem.byPlace, barem.others, barem.cap
		print("")
		print(string.format("=== %s, minimum %d vrais joueurs ===", barem.name, minimum))
		print(
			string.format(
				"%-30s %6s %7s %8s %8s %8s %8s %8s %9s %8s %9s",
				"profil",
				"frag/m",
				"c./jour",
				"c./sem.",
				"niv.bas",
				"niv.prem",
				"missions",
				"gratuit",
				"payables",
				"ajout",
				"plafond"
			)
		)
		for _, profile in PROFILES do
			local r = simulate(profile)
			local free = r.perWeek + r.basicLevels + r.premiumLevels + r.missions
			print(
				string.format(
					"%-30s %6.2f %7.2f %8.1f %8.2f %8.2f %8.2f %8.1f %9.1f %7.0f%% %9s",
					profile.name,
					r.perRound,
					r.perDay,
					r.perWeek,
					r.basicLevels,
					r.premiumLevels,
					r.missions,
					free,
					r.payable,
					r.perWeek * 100 / r.payable,
					if r.capRound then string.format("%.0f%% m.%.0f", r.cappedDays * 100, r.capRound) else "jamais"
				)
			)
		end
	end
end
