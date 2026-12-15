-- Règles pures des circuits enregistrés (#696), testées (tests/specs/CircuitRules.spec.luau). Un circuit est un run
-- d'un joueur (surf, boosts, pads, ascenseur), enregistré une fois dans Studio (CircuitRecorder) : pieds et état
-- (sol, air, surf) à chaque tick du mouvement (64 Hz), d'une plateforme à une autre. Rangé par map dans
-- src/server/bots/circuits/<Map>.luau, il devient au démarrage une arête du plan (NavBuilder), de la case sous son
-- départ à la case sous son arrivée, que les bots rejouent comme un trajet de rampe (RampRules.Trajectory, BotMotion).
-- Coordonnées rangées par rapport au pivot de la map : un circuit suit la map si elle est déplacée.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BotConfig = require(ReplicatedStorage.Shared.BotConfig)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local RampRules = require(ReplicatedStorage.Shared.RampRules)
local StepTiming = require(ReplicatedStorage.Shared.StepTiming)

local CircuitRules = {}

CircuitRules.TICK = StepTiming.TICK
CircuitRules.VERSION = 1

-- Échantillon d'un run : pieds (repère du monde ou de la map) et état (RampRules.GROUND, AIR, SURF)
export type Sample = { foot: Vector3, state: number }

-- Circuit rangé dans les données d'une map : nom, points « x,y,z,état » séparés par des blancs, par rapport au pivot
export type Entry = { name: string, data: string }

-- Circuit lu : pieds dans le repère du monde
export type Circuit = { name: string, samples: { Sample } }

-- Case candidate pour un bout de circuit
export type Candidate = { id: number, position: Vector3 }

-- Cette méthode permet de retirer l'attente au sol du début et de la fin d'un run lorsqu'il vient d'être enregistré :
-- un départ immobile retarderait le bot, une fin immobile aussi. Garde le dernier point immobile du début et le
-- premier de la fin (là où le joueur se tenait).
function CircuitRules.trim(samples: { Sample }, dt: number): { Sample }
	local count = #samples
	-- Cette méthode permet de savoir si le joueur attend sur place entre deux échantillons lorsqu'on rogne le run.
	local function idle(a: Sample, b: Sample): boolean
		return a.state == RampRules.GROUND
			and b.state == RampRules.GROUND
			and (b.foot - a.foot).Magnitude / dt < BotConfig.CIRCUIT_IDLE_SPEED
	end
	local first = 1
	while first < count and idle(samples[first], samples[first + 1]) do
		first += 1
	end
	local last = count
	while last > first and idle(samples[last - 1], samples[last]) do
		last -= 1
	end
	return table.move(samples, first, last, 1, {})
end

-- Cette méthode permet de vérifier qu'un run rogné peut devenir un circuit lorsqu'il est enregistré ou chargé :
-- départ et arrivée au sol, durée bornée, aucun saut de position (mort, réapparition, correction du serveur).
-- Renvoie true, ou false et la raison.
function CircuitRules.check(samples: { Sample }, dt: number): (boolean, string?)
	local count = #samples
	if count < 2 then
		return false, "run vide (le joueur n'a pas bougé)"
	end
	local duration = (count - 1) * dt
	if duration < BotConfig.CIRCUIT_MIN_TIME then
		return false, string.format("run trop court (%.2f s)", duration)
	end
	if duration > BotConfig.CIRCUIT_MAX_TIME then
		return false, string.format("run trop long (%.0f s, %d au plus)", duration, BotConfig.CIRCUIT_MAX_TIME)
	end
	if samples[1].state ~= RampRules.GROUND then
		return false, "départ en l'air (lancer le run debout sur la plateforme)"
	end
	if samples[count].state ~= RampRules.GROUND then
		return false, "arrivée en l'air (arrêter le run posé sur la plateforme)"
	end
	for i = 2, count do
		local step = (samples[i].foot - samples[i - 1].foot).Magnitude
		if step > BotConfig.CIRCUIT_MAX_STEP then
			return false,
				string.format("saut de position de %.0f studs à %.2f s (mort ou téléportation)", step, (i - 1) * dt)
		end
	end
	return true, nil
end

-- Cette méthode permet de choisir la case d'un bout de circuit lorsqu'on le rattache au plan : la plus proche des pieds
-- parmi les candidates à moins de CIRCUIT_END_RADIUS à l'horizontale et CIRCUIT_END_DY en hauteur ; accept filtre
-- (nil : toutes). Renvoie nil sans case assez proche.
function CircuitRules.pickEnd(foot: Vector3, candidates: { Candidate }, accept: ((number) -> boolean)?): number?
	local best, bestDist = nil, math.huge
	for _, c in candidates do
		local p = c.position
		local flat = Vector3.new(p.X - foot.X, 0, p.Z - foot.Z).Magnitude
		local dist = (p - foot).Magnitude
		if
			flat <= BotConfig.CIRCUIT_END_RADIUS
			and math.abs(p.Y - foot.Y) <= BotConfig.CIRCUIT_END_DY
			and dist < bestDist
			and (not accept or accept(c.id))
		then
			best, bestDist = c.id, dist
		end
	end
	return best
end

-- Cette méthode permet de donner la vitesse la plus haute d'un run lorsqu'on le décrit (console, coût).
function CircuitRules.peakSpeed(samples: { Sample }, dt: number): number
	local peak = 0
	for i = 2, #samples do
		peak = math.max(peak, (samples[i].foot - samples[i - 1].foot).Magnitude / dt)
	end
	return peak
end

-- Cette méthode permet de faire d'un circuit rattaché le trajet rejoué par les bots lorsque le plan le garde : même
-- forme qu'un trajet de rampe (RampRules.Trajectory, ramp = 0), nom du circuit en plus.
function CircuitRules.toTrajectory(circuit: Circuit, entry: number, exit: number): RampRules.Trajectory
	local points, states = {}, {}
	for i, s in circuit.samples do
		points[i] = s.foot
		states[i] = s.state
	end
	local dt = CircuitRules.TICK
	return {
		dt = dt,
		points = points,
		states = states,
		duration = (#points - 1) * dt,
		entry = entry,
		exit = exit,
		ramp = 0,
		direction = 0,
		peakSpeed = CircuitRules.peakSpeed(circuit.samples, dt),
		circuit = circuit.name,
	}
end

-- Cette méthode permet de donner le coût d'une arête de circuit lorsque le plan la garde : sa durée en studs de course,
-- au moins sa longueur à vol d'oiseau (l'A* ne la sous-estime pas), plus CIRCUIT_COST_EXTRA.
function CircuitRules.cost(duration: number, distance: number): number
	return math.max(duration * MovementConfig.RUN_SPEED, distance) + BotConfig.CIRCUIT_COST_EXTRA
end

-- Cette méthode permet d'écrire un run sous la forme rangée dans les données d'une map lorsqu'il vient d'être accepté :
-- points par rapport au pivot de la map (origin), au centième de stud, lignes de moins de 110 caractères.
function CircuitRules.encode(samples: { Sample }, origin: Vector3): string
	local lines, line = {}, {}
	local width = 0
	for _, s in samples do
		local p = s.foot - origin
		local word = string.format("%.2f,%.2f,%.2f,%d", p.X, p.Y, p.Z, s.state)
		if width + #word + 1 > 110 then
			table.insert(lines, table.concat(line, " "))
			line, width = {}, 0
		end
		table.insert(line, word)
		width += #word + 1
	end
	if #line > 0 then
		table.insert(lines, table.concat(line, " "))
	end
	return table.concat(lines, "\n")
end

-- Cette méthode permet de lire les points rangés d'un circuit lorsque le plan est construit : pieds dans le repère du
-- monde (origin : pivot actuel de la map).
function CircuitRules.decode(data: string, origin: Vector3): { Sample }
	local samples = {}
	for x, y, z, state in string.gmatch(data, "(%-?[%d%.]+),(%-?[%d%.]+),(%-?[%d%.]+),(%d)") do
		table.insert(samples, {
			foot = origin + Vector3.new(tonumber(x) :: number, tonumber(y) :: number, tonumber(z) :: number),
			state = tonumber(state) :: number,
		})
	end
	return samples
end

-- Cette méthode permet d'écrire l'entrée prête à recopier dans src/server/bots/circuits/<Map>.luau lorsqu'un run est
-- accepté (chaîne longue Luau : ni StyLua ni Selene n'y touchent).
function CircuitRules.entryText(name: string, data: string): string
	return string.format('\t{\n\t\tname = "%s",\n\t\tdata = [[\n%s\n]],\n\t},', name, data)
end

-- Cette méthode permet de lire les circuits rangés d'une map lorsque son plan est construit : chaque entrée décodée
-- (origin : pivot actuel de la map) et vérifiée ; renvoie les circuits valides et, pour les autres, nom et raison.
function CircuitRules.load(entries: { Entry }, origin: Vector3): ({ Circuit }, { { name: string, reason: string } })
	local circuits, refused = {}, {}
	local seen: { [string]: boolean } = {}
	for i, entry in entries do
		local name = if type(entry.name) == "string" and entry.name ~= "" then entry.name else "#" .. i
		local samples = if type(entry.data) == "string" then CircuitRules.decode(entry.data, origin) else {}
		local ok, why = CircuitRules.check(samples, CircuitRules.TICK)
		if seen[name] then
			table.insert(refused, { name = name, reason = "nom en double" })
		elseif not ok then
			table.insert(refused, { name = name, reason = why :: string })
		else
			seen[name] = true
			table.insert(circuits, { name = name, samples = samples })
		end
	end
	return circuits, refused
end

-- Arête de circuit prête à poser dans le plan
export type Attached = { trajectory: RampRules.Trajectory, cost: number }

-- Cette méthode permet de rattacher des circuits au plan lorsqu'il est construit : case sous le départ et case sous
-- l'arrivée (cellsNear : cases à moins d'un rayon horizontal d'un point, positions : sol de chaque case). Pour une même
-- paire de cases, le circuit le plus court l'emporte. Renvoie les arêtes et, pour les circuits écartés, nom et raison.
function CircuitRules.attach(
	circuits: { Circuit },
	positions: { Vector3 },
	cellsNear: (Vector3, number) -> { Candidate }
): ({ Attached }, { { name: string, reason: string } })
	local byKey: { [number]: Attached } = {}
	local order: { number } = {}
	local refused = {}
	for _, circuit in circuits do
		local samples = circuit.samples
		local from, to = samples[1].foot, samples[#samples].foot
		local entry = CircuitRules.pickEnd(from, cellsNear(from, BotConfig.CIRCUIT_END_RADIUS))
		local exit = CircuitRules.pickEnd(to, cellsNear(to, BotConfig.CIRCUIT_END_RADIUS))
		if not entry then
			table.insert(refused, { name = circuit.name, reason = "aucune case sous le départ " .. tostring(from) })
		elseif not exit then
			table.insert(refused, { name = circuit.name, reason = "aucune case sous l'arrivée " .. tostring(to) })
		elseif entry == exit then
			table.insert(refused, { name = circuit.name, reason = "départ et arrivée sur la même case" })
		else
			local traj = CircuitRules.toTrajectory(circuit, entry, exit)
			local key = entry * 1e6 + exit -- NavRules.edgeKey
			local cost = CircuitRules.cost(traj.duration, (positions[exit] - positions[entry]).Magnitude)
			local previous = byKey[key]
			if not previous then
				table.insert(order, key)
				byKey[key] = { trajectory = traj, cost = cost }
			elseif traj.duration < previous.trajectory.duration then
				table.insert(
					refused,
					{ name = previous.trajectory.circuit :: string, reason = "même trajet qu'un circuit plus court" }
				)
				byKey[key] = { trajectory = traj, cost = cost }
			else
				table.insert(refused, { name = circuit.name, reason = "même trajet qu'un circuit plus court" })
			end
		end
	end
	local attached = {}
	for _, key in order do
		table.insert(attached, byKey[key])
	end
	return attached, refused
end

return CircuitRules
