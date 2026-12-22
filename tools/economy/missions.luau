-- Missions du jour (#731) dans les simulations de l'économie (simulate_dollars.luau, simulate_levels.luau) : une journée de
-- jeu fait avancer les deux missions tirées ce jour-là (vrai tirage et vrais gains, MissionRules) ; tout ce qui est fini
-- est récupéré. Les parts de kills ci-dessous sont des hypothèses, non mesurées : les remplacer par les analytics
-- (`MissionTerminee`) quand elles arrivent.
local Loader = require("../../tests/lib/Loader")

local Missions = Loader.new({}):require("src/shared/MissionRules")

local MissionSim = {}

-- Part des kills qui compte pour chaque mission ; `streak` : chance qu'une manche contienne trois kills sans mourir, par
-- kill de la manche (bornée à 0,9)
local SHARES = { kills = 1, knifeKills = 0.1, airKills = 0.3, fastKill = 0.05, awpHeadshots = 0.15 }
local STREAK_PER_KILL = 0.06

-- Manche type vue par les missions : kills moyens, chance de finir dans les trois premiers (bots compris)
export type Round = { played: boolean, kills: number, topThree: number }
export type Gain = { dollars: number, xp: number, crates: number }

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

-- Cette méthode permet de tirer ce qu'une manche apporte à une mission lorsqu'une journée est simulée.
local function advance(id: string, round: Round): number
	if not round.played then
		return 0
	elseif id == "rounds" then
		return 1
	elseif id == "topThree" then
		return if math.random() < round.topThree then 1 else 0
	elseif id == "streak" then
		return if math.random() < math.min(round.kills * STREAK_PER_KILL, 0.9) then 3 else 0
	end
	return poisson(round.kills * SHARES[id])
end

-- Cette méthode permet de donner ce qu'une journée rapporte en missions : `pick` rend chaque manche jouée, `count` manches
-- ce jour-là ; `all` : borne haute, toutes finies.
function MissionSim.day(day: number, count: number, pick: () -> Round, all: boolean?): Gain
	local gain = { dollars = 0, xp = 0, crates = 0 }
	local complete = true
	for _, mission in Missions.ofDay(day) do
		local done = mission.kind == "login" or all == true
		local total = 0
		for _ = 1, count do
			if done then
				break
			end
			total += advance(mission.id, pick())
			done = total >= mission.target
		end
		complete = complete and done
		if done then
			gain.dollars += mission.dollars
			gain.xp += mission.xp
		end
	end
	if complete then
		gain.crates = Missions.BONUS_CRATES
	end
	return gain
end

return MissionSim
