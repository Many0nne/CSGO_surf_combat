-- Plans de navigation des maps (#140) : un par map, construit une fois (NavBuilder) sur la map jouée dans Workspace.Maps
-- ou sur la copie d'une map rangée dans un WorldModel hors du Workspace (#605, MapRotation), gardé ensuite pour les
-- retours de la map en rotation (#594), puis interrogé par les bots (case la plus
-- proche, chemin, destination, échelle) sur la map jouée. Tant que le plan de la map jouée n'est pas prêt, get() renvoie
-- nil et les bots attendent sur place.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BotConfig = require(ReplicatedStorage.Shared.BotConfig)
local MapRules = require(ReplicatedStorage.Shared.MapRules)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local NavRules = require(ReplicatedStorage.Shared.NavRules)
local NavBuilder = require(script.Parent.NavBuilder)

export type Plan = NavBuilder.Plan

local NavPlan = {}

local plans: { [string]: Plan } = {} -- par nom de map
local building: { [string]: boolean } = {}
local failed: { [string]: boolean } = {}
local activeName: string? = nil

-- Cette méthode permet de construire le plan d'une map lorsqu'il n'existe pas encore : attend la fin de la construction
-- (tâche découpée par NAV_BUILD_BUDGET) et renvoie le plan, nil en cas d'échec. Un appel pendant la construction du même
-- plan attend celle-ci. world : monde de la map (Workspace par défaut, WorldModel pour la copie d'une map rangée).
function NavPlan.build(map: Instance, world: WorldRoot?): Plan?
	local name = map.Name
	while building[name] do
		task.wait(0.2)
	end
	if plans[name] or failed[name] then
		return plans[name]
	end
	building[name] = true
	local ok, result = pcall(NavBuilder.build, map, world)
	building[name] = false
	if not ok then
		failed[name] = true
		warn(string.format("[Nav] construction du plan de %s impossible : %s", name, tostring(result)))
		return nil
	end
	local plan = result :: Plan
	local s = plan.stats
	print(
		string.format(
			"[Nav] %s : %d cases (%d gardées dont %d de l'apparition, %d à éviter), %d points, arêtes marche %d / descente %d / saut %d / échelle %d / rampe %d / circuit %d, %d échelles, %d rampes, %.1f s (cases %.1f, marche %.1f, rebords %.1f, rampes %.1f, vue %.1f)",
			plan.mapName,
			s.cells,
			s.kept,
			s.keptSpawn,
			s.avoided,
			s.waypoints,
			s.walk,
			s.drop,
			s.jump,
			s.ladder,
			s.ramp,
			s.circuit,
			#plan.ladders,
			s.ramps,
			s.seconds,
			s.secondsCells,
			s.secondsWalk,
			s.secondsLedges,
			s.secondsRamps,
			s.secondsView
		)
	)
	plans[name] = plan
	return plan
end

-- Cette méthode permet de savoir si le plan d'une map est prêt (ou a échoué) lorsque la rotation décide de copier la map
-- pour le construire.
function NavPlan.isDone(name: string): boolean
	return plans[name] ~= nil or failed[name] == true
end

-- Cette méthode permet de noter qu'une map n'aura pas de plan lorsque sa préparation échoue avant la construction
-- (copie impossible) : la rotation passe à la suivante, les bots y attendent sur place comme après un échec du plan.
function NavPlan.markFailed(name: string)
	failed[name] = true
end

-- Cette méthode permet de choisir le plan servi aux bots lorsque la map jouée change ; nil tant que son plan n'est pas
-- construit.
function NavPlan.setActive(name: string)
	activeName = name
end

-- Cette méthode permet de lire le plan de la map jouée lorsqu'un bot en a besoin ; nil tant qu'il n'est pas construit.
function NavPlan.get(): Plan?
	return if activeName then plans[activeName] else nil
end

-- Cette méthode permet de trouver la case du plan sous un bot lorsqu'il a besoin d'un point de départ : la plus
-- proche des pieds dans radius studs, en préférant celles sous lui (il y tombe) à celles au-dessus ; keptOnly ne
-- garde que les cases d'où l'on va partout.
function NavPlan.nearestCell(plan: Plan, foot: Vector3, radius: number, keptOnly: boolean?): number?
	local G = plan.grid
	local cx, cz = math.floor((foot.X - plan.originX) / G), math.floor((foot.Z - plan.originZ) / G)
	local span = math.ceil(radius / G)
	local positions = plan.graph.positions
	local best, bestScore = nil, math.huge
	for dx = -span, span do
		for dz = -span, span do
			local list = plan.columns[NavBuilder.columnKey(cx + dx, cz + dz)]
			if list then
				for _, id in list do
					if not keptOnly or plan.keep[id] then
						local p = positions[id]
						local dy = p.Y - foot.Y
						local flat = Vector3.new(p.X - foot.X, 0, p.Z - foot.Z).Magnitude
						-- Au-dessus des pieds : il faudrait y monter, donc pénalisé ; loin dessous : coûte la chute
						local score = flat + (if dy > 0 then dy * 3 else -dy * 0.3)
						if
							flat <= radius
							and dy <= BotConfig.NAV_REACH_DY + MovementConfig.STEPUP_HEIGHT
							and score < bestScore
						then
							best, bestScore = id, score
						end
					end
				end
			end
		end
	end
	return best
end

-- Cette méthode permet de lister les cases du plan à moins de radius studs (à l'horizontale) d'un point lorsque
-- l'enregistreur de circuits rattache un run au plan (#696).
function NavPlan.cellsNear(plan: Plan, point: Vector3, radius: number): { { id: number, position: Vector3 } }
	local G = plan.grid
	local cx, cz = math.floor((point.X - plan.originX) / G), math.floor((point.Z - plan.originZ) / G)
	local span = math.ceil(radius / G)
	local positions = plan.graph.positions
	local found = {}
	for dx = -span, span do
		for dz = -span, span do
			local list = plan.columns[NavBuilder.columnKey(cx + dx, cz + dz)]
			if list then
				for _, id in list do
					local p = positions[id]
					if Vector3.new(p.X - point.X, 0, p.Z - point.Z).Magnitude <= radius then
						table.insert(found, { id = id, position = p })
					end
				end
			end
		end
	end
	return found
end

-- Cette méthode permet de trouver le point de passage le plus proche d'une position lorsqu'un bot doit y aller (dernière
-- position connue hors de la grille, ordre de debug DebugBotsGoto) : celui de la case la plus proche, sinon le plus près.
function NavPlan.waypointNear(plan: Plan, position: Vector3): number?
	local cell = NavPlan.nearestCell(plan, position, BotConfig.NAV_NEAREST_RADIUS * 2)
	local wp = cell and plan.cellWaypoint[cell]
	if wp then
		return wp
	end
	local best, bestDist = nil, math.huge
	for i, point in plan.waypoints do
		local d = (point.position - position).Magnitude
		if d < bestDist then
			best, bestDist = i, d
		end
	end
	return best
end

-- Cette méthode permet de chercher un chemin de case à case lorsqu'un bot change de destination ou se replace ;
-- banned écarte les arêtes ratées par ce bot.
function NavPlan.findPath(
	plan: Plan,
	from: number,
	to: number,
	banned: { [number]: boolean }?,
	weight: number?
): { number }?
	return NavRules.findPath(plan.graph, from, to, banned, weight)
end

-- Cette méthode permet de préparer une recherche de chemin étalée sur plusieurs ticks lorsqu'un bot change de
-- destination ou se replace (#145) ; banned écarte les arêtes ratées par ce bot.
function NavPlan.newSearch(
	plan: Plan,
	from: number,
	to: number,
	banned: { [number]: boolean }?,
	weight: number?
): NavRules.Search
	return NavRules.newSearch(plan.graph, from, to, banned, weight)
end

-- Cette méthode permet de tirer une destination lorsqu'un bot n'en a plus (#140 : au hasard, hors du point où il
-- se trouve ; la note dynamique viendra avec les états, #141). Renvoie l'index du point de passage.
function NavPlan.randomWaypoint(plan: Plan, rng: Random, avoid: number?): number?
	local count = #plan.waypoints
	if count == 0 then
		return nil
	end
	local pick = rng:NextInteger(1, count)
	if pick == avoid and count > 1 then
		pick = pick % count + 1
	end
	return pick
end

-- Cette méthode permet de trouver l'échelle dont le volume contient une position lorsqu'un bot grimpe : renvoie sa
-- normale sortante, ou nil.
function NavPlan.ladderAt(plan: Plan, pos: Vector3): Vector3?
	for _, ladder in plan.ladders do
		if MapRules.contains(ladder.cframe, ladder.size, pos, MovementConfig.CHAR_RADIUS) then
			return ladder.normal
		end
	end
	return nil
end

-- Pieds des échelles reliées au plan, calculés une fois par plan (surf de récupération, #595)
local ladderFeetCache: { [Plan]: { Vector3 } } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de lister les pieds des échelles d'un plan lorsqu'un bot tombé sur une rampe cherche la sortie
-- la plus proche (#595) : position de la case du pied de chaque échelle reliée.
function NavPlan.ladderFeet(plan: Plan): { Vector3 }
	local feet = ladderFeetCache[plan]
	if not feet then
		feet = {}
		for _, ladder in plan.ladders do
			if ladder.bottom then
				table.insert(feet, plan.graph.positions[ladder.bottom])
			end
		end
		ladderFeetCache[plan] = feet
	end
	return feet
end

return NavPlan
