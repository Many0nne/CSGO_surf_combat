-- Construction du plan de navigation d'une map (#140), au démarrage du serveur, dans la vraie collision (murs d'air
-- compris) :
-- 1. grille de colonnes tous les NAV_GRID studs : chaque surface marchable rencontrée de haut en bas devient une case
--    si un corps y tient debout (GetPartsInPart) ;
-- 2. arêtes vers les 8 colonnes voisines : marche (boîte du corps balayée de case à case), descente d'un rebord et
--    saut sur un rebord (même trajet en L, parcouru dans un sens ou dans l'autre), plus une arête par échelle et une
--    par rampe de surf et par sens (#142 : trajet simulé par RampSim, de la case d'entrée à la case de sortie), plus
--    une par circuit enregistré de la map (#696 : run d'un joueur rejoué, données dans bots/circuits/<Map>) ;
-- 3. cases gardées : celles d'où l'on va partout et revient (NavRules.mainComponent depuis un point d'apparition) ;
-- 4. points de passage (NavRules.cluster) et leur note fixe (vue entre points, hauteur, couvert, type).
-- Le calcul est étalé sur plusieurs frames (NAV_BUILD_BUDGET par frame, repère « nav plan » du MicroProfiler et de la
-- sonde serveur). Une map rangée se construit sur une copie dans un WorldModel hors du Workspace (#605, MapRotation) :
-- toutes les requêtes passent par le monde de la map (`world`). Règles pures : NavRules.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BotConfig = require(ReplicatedStorage.Shared.BotConfig)
local CircuitRules = require(ReplicatedStorage.Shared.CircuitRules)
local LadderRules = require(ReplicatedStorage.Shared.LadderRules)
local MapGeometry = require(ReplicatedStorage.Shared.MapGeometry)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local NavRules = require(ReplicatedStorage.Shared.NavRules)
local RampRules = require(ReplicatedStorage.Shared.RampRules)
local SlicedWork = require(ReplicatedStorage.Shared.SlicedWork)
local RampSim = require(script.Parent.RampSim)

local NavBuilder = {}

export type Ladder = {
	cframe: CFrame,
	size: Vector3,
	normal: Vector3, -- normale sortante horizontale (du mur vers le grimpeur)
	bottom: number?, -- case du pied
	top: number?, -- case du haut
}

export type PlanWaypoint = {
	cell: number,
	cells: { number },
	position: Vector3,
	kind: string,
	score: number,
	view: number,
	visible: { number }, -- points visibles depuis celui-ci, à hauteur des yeux (regard quand il tient un angle, #141)
	cover: number,
}

export type Plan = {
	mapName: string,
	grid: number,
	originX: number,
	originZ: number,
	graph: NavRules.Graph,
	columns: { [number]: { number } }, -- clé de colonne → cases, de haut en bas
	cellColumn: { number },
	slope: { [number]: boolean }, -- case en pente (normale < 0,97)
	keep: { [number]: boolean },
	clearance: { number }, -- largeur de passage de chaque case (pas jusqu'au bord, NavRules.clearance ; bhop #151)
	waypoints: { PlanWaypoint },
	cellWaypoint: { [number]: number },
	waypointEdges: { { [number]: number } },
	ladders: { Ladder },
	ramps: { RampRules.Frame }, -- rampes de surf de la map (#142), vide sans rampe
	rampPaths: { [number]: RampRules.Trajectory }, -- trajet de chaque arête de rampe (clé NavRules.edgeKey)
	avoid: { [number]: boolean }, -- cases dans un volume NavAvoid (#595) : sans point de passage, chères à traverser
	stats: { [string]: number },
}

local DIRS = {
	{ 1, 0 },
	{ 1, 1 },
	{ 0, 1 },
	{ -1, 1 },
	{ -1, 0 },
	{ -1, -1 },
	{ 0, -1 },
	{ 1, -1 },
}

-- Cette méthode permet de donner la clé d'une colonne de la grille lorsqu'on range ou cherche ses cases.
function NavBuilder.columnKey(ix: number, iz: number): number
	return ix * 100000 + iz
end

-- Cette méthode permet de trouver les rampes de surf d'une map lorsque le plan est construit (#142) : grandes faces de
-- surf des dossiers RAMPS_FOLDER (RampRules.frameOf), une seule par rampe (la plus grande des pièces superposées).
-- step : appelé à chaque instance parcourue (découpage sur plusieurs frames, #605).
function NavBuilder.findRamps(map: Instance, step: (() -> ())?): { RampRules.Frame }
	local frames: { RampRules.Frame } = {}
	local folders: { Instance } = {}
	SlicedWork.eachDescendant(map, function(inst)
		if inst.Name == BotConfig.RAMPS_FOLDER and not inst:IsA("BasePart") then
			table.insert(folders, inst)
		end
	end, step)
	for _, folder in folders do
		for _, part in folder:GetDescendants() do
			if part:IsA("Part") and part.Shape == Enum.PartType.Block and part.CanCollide then
				local frame = RampRules.frameOf(part.CFrame, part.Size)
				if frame then
					local merged = false
					for i, other in frames do
						if RampRules.sameRamp(other, frame) or RampRules.sameRamp(frame, other) then
							if frame.halfU * frame.halfV > other.halfU * other.halfV then
								frames[i] = frame
							end
							merged = true
							break
						end
					end
					if not merged then
						table.insert(frames, frame)
					end
				end
			end
			if step then
				step()
			end
		end
	end
	return frames
end

-- Cette méthode permet de donner l'origine des circuits enregistrés d'une map lorsqu'on les enregistre ou les charge
-- (#696) : pivot de la map, pour qu'un circuit la suive si elle est déplacée.
function NavBuilder.mapOrigin(map: Instance): Vector3
	return if map:IsA("PVInstance") then (map :: PVInstance):GetPivot().Position else Vector3.zero
end

-- Cette méthode permet de lire les circuits enregistrés d'une map lorsque son plan est construit (#696) : entrées du
-- module bots/circuits/<nom de la map>, liste vide sans module ou s'il est illisible (avertissement).
function NavBuilder.circuitEntries(mapName: string): { CircuitRules.Entry }
	local folder = script.Parent:FindFirstChild("circuits")
	local module = folder and folder:FindFirstChild(mapName)
	if not (module and module:IsA("ModuleScript")) then
		return {}
	end
	local ok, data = pcall(require, module)
	if not ok or type(data) ~= "table" or type(data.circuits) ~= "table" then
		warn(string.format("[Nav] circuits de %s illisibles : %s", mapName, tostring(if ok then "format" else data)))
		return {}
	end
	return data.circuits
end

-- Cette méthode permet de construire le plan d'une map lorsque le serveur démarre (thread qui peut céder la main) ;
-- world : monde de la map (Workspace par défaut, WorldModel de la copie d'une map rangée, #605).
function NavBuilder.build(map: Instance, world: WorldRoot?): Plan
	local slicer = SlicedWork.slicer("nav plan", BotConfig.NAV_BUILD_BUDGET)
	local ok, result = pcall(NavBuilder._build, map, world or workspace, slicer.step)
	slicer.finish()
	if not ok then
		error(result, 0)
	end
	return result
end

-- Cette méthode permet de construire le plan (corps de build) lorsque le repère « nav plan » est ouvert : slice rend la
-- main au moteur une fois la tranche de la frame écoulée.
function NavBuilder._build(map: Instance, queryWorld: WorldRoot, slice: () -> ()): Plan
	local started = os.clock()

	local G = BotConfig.NAV_GRID
	local R = BotConfig.NAV_BODY_RADIUS
	local B, T = BotConfig.NAV_BODY_BOTTOM, BotConfig.NAV_BODY_TOP
	local bodyLift = Vector3.new(0, (B + T) / 2, 0)
	local bodySize = Vector3.new(2 * R, T - B, 2 * R)

	-- Requêtes : seulement la map, seulement ce qui bloque un personnage
	local castParams = RaycastParams.new()
	castParams.FilterType = Enum.RaycastFilterType.Include
	castParams.FilterDescendantsInstances = { map }
	castParams.RespectCanCollide = true
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Include
	overlap.FilterDescendantsInstances = { map }
	overlap.RespectCanCollide = true
	overlap.MaxParts = 1
	-- Vue et couvert : les murs d'air et les grillages n'arrêtent ni le regard ni les balles (#292), rayon relancé
	-- derrière eux (MapGeometry.castThrough : une liste d'inclusion sans eux rendait la phase vue ~15x plus lente)
	local viewParams = RaycastParams.new()
	viewParams.FilterType = Enum.RaycastFilterType.Include
	viewParams.FilterDescendantsInstances = { map }
	viewParams.RespectCanCollide = true
	local seeThrough = MapGeometry.seeThrough(map)
	-- Cette méthode permet de lancer un rayon de vue ou de couvert lorsque les notes des points sont calculées.
	local function viewCast(from: Vector3, delta: Vector3): RaycastResult?
		return queryWorld:Raycast(from, delta, viewParams)
	end

	local probe = Instance.new("Part")
	probe.Name = "NavProbe"
	probe.Anchored = true
	probe.CanCollide = false
	probe.CanQuery = false
	probe.CanTouch = false
	probe.Transparency = 1
	probe.Size = bodySize
	probe.Parent = queryWorld

	-- Emprise : pièces qui bloquent, au-dessus de la hauteur de mort
	local killY = map:GetAttribute("KillHeight")
	local minX, minY, minZ = math.huge, math.huge, math.huge
	local maxX, maxY, maxZ = -math.huge, -math.huge, -math.huge
	SlicedWork.eachDescendant(map, function(inst)
		if inst:IsA("BasePart") and inst.CanCollide then
			local p, r = inst.Position, inst.Size.Magnitude / 2
			minX, minY, minZ = math.min(minX, p.X - r), math.min(minY, p.Y - r), math.min(minZ, p.Z - r)
			maxX, maxY, maxZ = math.max(maxX, p.X + r), math.max(maxY, p.Y + r), math.max(maxZ, p.Z + r)
		end
	end, slice)
	local bottomY = if type(killY) == "number" then math.max(minY, killY) else minY
	local topY = maxY + 5
	local nx, nz = math.ceil((maxX - minX) / G), math.ceil((maxZ - minZ) / G)

	-- 1. Cases
	local positions: { Vector3 } = {}
	local cellColumn: { number } = {}
	local columns: { [number]: { number } } = {}
	local slope: { [number]: boolean } = {}
	for ix = 0, nx do
		for iz = 0, nz do
			local x, z = minX + (ix + 0.5) * G, minZ + (iz + 0.5) * G
			local y = topY
			for _ = 1, 24 do
				local hit = queryWorld:Raycast(Vector3.new(x, y, z), Vector3.new(0, bottomY - y, 0), castParams)
				if not hit then
					break
				end
				if hit.Normal.Y >= MovementConfig.SURF_NORMAL_Y then
					probe.CFrame = CFrame.new(hit.Position + bodyLift)
					if #queryWorld:GetPartsInPart(probe, overlap) == 0 then
						table.insert(positions, hit.Position)
						local id = #positions
						local key = NavBuilder.columnKey(ix, iz)
						cellColumn[id] = key
						local list = columns[key]
						if not list then
							list = {}
							columns[key] = list
						end
						table.insert(list, id)
						if hit.Normal.Y < 0.97 then
							slope[id] = true
						end
					end
				end
				y = hit.Position.Y - 0.05
			end
			slice()
		end
	end
	probe:Destroy()

	-- Zones à éviter (#595) : cases dans un volume du dossier NavAvoid de la map (sous la coque de Radoub). Gardées pour
	-- qu'un bot tombé dedans ait une case de départ, mais sans point de passage et chères à traverser. Un volume dont
	-- l'attribut NoWaypoint est vrai retire seulement les points de passage, sans surcoût (fentes des échelles de Radoub :
	-- un passage, pas une destination).
	local avoidBoxes: { NavRules.AvoidBox } = {}
	local quietBoxes: { NavRules.AvoidBox } = {}
	local avoidFolder = map:FindFirstChild(MapGeometry.NAV_AVOID)
	if avoidFolder then
		for _, part in avoidFolder:GetDescendants() do
			if part:IsA("BasePart") then
				local cf = part.CFrame
				local box =
					{ center = cf.Position, x = cf.XVector, y = cf.YVector, z = cf.ZVector, half = part.Size / 2 }
				table.insert(if part:GetAttribute(MapGeometry.NO_WAYPOINT) == true then quietBoxes else avoidBoxes, box)
			end
		end
	end
	local avoid: { [number]: boolean } = {} -- sans point de passage, surcoût
	local noWaypoint: { [number]: boolean } = {} -- sans point de passage (avoid compris)
	local avoided = 0
	if #avoidBoxes + #quietBoxes > 0 then
		for id, p in positions do
			if NavRules.insideAny(avoidBoxes, p) then
				avoid[id] = true
				noWaypoint[id] = true
				avoided += 1
			elseif NavRules.insideAny(quietBoxes, p) then
				noWaypoint[id] = true
			end
		end
	end

	-- 2. Arêtes
	local out: { { number } } = {}
	local outKind: { { number } } = {}
	for id = 1, #positions do
		out[id] = {}
		outKind[id] = {}
	end
	local edgeSet: { [number]: boolean } = {}
	local counts = { 0, 0, 0, 0, 0 }
	-- Cette méthode permet d'ajouter une arête orientée lorsqu'elle est validée (une seule par paire et par sens).
	local function addEdge(a: number, b: number, kind: number)
		local key = NavRules.edgeKey(a, b)
		if edgeSet[key] then
			return
		end
		edgeSet[key] = true
		table.insert(out[a], b)
		table.insert(outKind[a], kind)
		counts[kind] += 1
	end
	-- Cette méthode permet de savoir si la boîte du corps passe d'un centre à un autre sans rien toucher.
	local function sweepClear(from: Vector3, to: Vector3): boolean
		local delta = to - from
		if delta.Magnitude < 1e-3 then
			return true
		end
		return queryWorld:Blockcast(CFrame.new(from), bodySize, delta, castParams) == nil
	end

	local phaseStart = os.clock()
	local phases = { cells = phaseStart - started }

	-- Marche : symétrique, testée sur 4 directions et posée dans les deux sens
	for a = 1, #positions do
		local pa = positions[a]
		local key = cellColumn[a]
		local ix, iz = key // 100000, key % 100000
		for d = 1, 4 do
			local dir = DIRS[d]
			local list = columns[NavBuilder.columnKey(ix + dir[1], iz + dir[2])]
			if list then
				local horizontal = if dir[1] ~= 0 and dir[2] ~= 0 then G * math.sqrt(2) else G
				local walkB, walkAbs = nil, math.huge
				for _, b in list do
					local dy = positions[b].Y - pa.Y
					if NavRules.stepKind(dy, horizontal) == NavRules.WALK and math.abs(dy) < walkAbs then
						walkB, walkAbs = b, math.abs(dy)
					end
				end
				if walkB and sweepClear(pa + bodyLift, positions[walkB] + bodyLift) then
					addEdge(a, walkB, NavRules.WALK)
					addEdge(walkB, a, NavRules.WALK)
				end
			end
		end
		slice()
	end
	phases.walk = os.clock() - phaseStart
	phaseStart = os.clock()

	-- Rebords : depuis a, vers la plus haute case plus basse qu'une marche d'une colonne voisine qu'il ne rejoint pas
	-- à pied (un rebord trop raide pour la marche est aussi essayé ici). Descente de a, et saut de b vers a s'il
	-- est assez bas : même trajet en L, parcouru dans un sens ou dans l'autre.
	for a = 1, #positions do
		local pa = positions[a]
		local key = cellColumn[a]
		local ix, iz = key // 100000, key % 100000
		local walked: { [number]: boolean } = {}
		for k, to in out[a] do
			if outKind[a][k] == NavRules.WALK then
				walked[cellColumn[to]] = true
			end
		end
		for _, dir in DIRS do
			local columnKey = NavBuilder.columnKey(ix + dir[1], iz + dir[2])
			local list = columns[columnKey]
			if list and not walked[columnKey] then
				local dropB, dropY = nil, -math.huge
				for _, b in list do
					local y = positions[b].Y
					local depth = pa.Y - y
					if depth > MovementConfig.STEPUP_HEIGHT and depth <= BotConfig.NAV_MAX_DROP and y > dropY then
						dropB, dropY = b, y
					end
				end
				if dropB then
					local pb = positions[dropB]
					local over = Vector3.new(pb.X, pa.Y, pb.Z) + bodyLift
					if sweepClear(pa + bodyLift, over) and sweepClear(over, pb + bodyLift) then
						addEdge(a, dropB, NavRules.DROP)
						if pa.Y - pb.Y <= BotConfig.NAV_JUMP_UP_MAX then
							addEdge(dropB, a, NavRules.JUMP)
						end
					end
				end
			end
		end
		slice()
	end
	phases.ledges = os.clock() - phaseStart

	local graph: NavRules.Graph = { positions = positions, out = out, outKind = outKind }

	-- Case intérieure : ses 8 voisines rejointes à pied (atterrissage au sortir d'une rampe, #142)
	local interior: { [number]: boolean } = {}
	for id = 1, #positions do
		local walks = 0
		for _, kind in outKind[id] do
			if kind == NavRules.WALK then
				walks += 1
			end
		end
		interior[id] = walks >= 8
	end

	-- Cette méthode permet de lister les cases à moins de radius studs (à l'horizontale) d'un point lorsque la
	-- simulation cherche une case d'entrée, d'arrivée ou d'atterrissage.
	local function cellsNear(point: Vector3, radius: number): { RampSim.Candidate }
		local cx, cz = math.floor((point.X - minX) / G), math.floor((point.Z - minZ) / G)
		local span = math.ceil(radius / G)
		local found = {}
		for dx = -span, span do
			for dz = -span, span do
				local list = columns[NavBuilder.columnKey(cx + dx, cz + dz)]
				if list then
					for _, id in list do
						local p = positions[id]
						if Vector3.new(p.X - point.X, 0, p.Z - point.Z).Magnitude <= radius then
							table.insert(found, { id = id, position = p, interior = interior[id] })
						end
					end
				end
			end
		end
		return found
	end

	-- Cette méthode permet de trouver la case la plus proche d'un point lorsqu'on accroche une échelle ou un point
	-- d'apparition au plan ; accept filtre les cases (nil : toutes).
	local function nearest(point: Vector3, radius: number, accept: ((number) -> boolean)?): number?
		local best, bestDist = nil, radius
		for _, c in cellsNear(point, radius) do
			local dist = (c.position - point).Magnitude
			if dist < bestDist and (not accept or accept(c.id)) then
				best, bestDist = c.id, dist
			end
		end
		return best
	end

	-- Échelles : du pied (devant le mur) au haut (derrière l'acrotère)
	local ladders: { Ladder } = {}
	local ladderFolder = map:FindFirstChild(LadderRules.LADDERS_FOLDER)
	if ladderFolder then
		for _, part in ladderFolder:GetChildren() do
			if part:IsA("BasePart") then
				local look = part.CFrame.LookVector
				local normal = Vector3.new(look.X, 0, look.Z).Unit
				local center = part.Position
				local lowY, highY = center.Y - part.Size.Y / 2, center.Y + part.Size.Y / 2
				local foot = Vector3.new(center.X, lowY, center.Z) + normal * (R + 1)
				local wallTop = highY - MovementConfig.CHAR_HEIGHT_STAND
				local bottomCell = nearest(foot, 8, function(id)
					return math.abs(positions[id].Y - lowY) <= 4
				end)
				local topCell = nearest(Vector3.new(center.X, wallTop, center.Z) - normal * 3, 10, function(id)
					local p = positions[id]
					return p.Y > lowY + MovementConfig.CHAR_HEIGHT_STAND and (p - center):Dot(normal) < 0
				end)
				if bottomCell and topCell then
					addEdge(bottomCell, topCell, NavRules.LADDER)
				else
					warn(
						string.format(
							"[Nav] échelle %s non reliée au plan (pied %s, haut %s)",
							part:GetFullName(),
							tostring(bottomCell),
							tostring(topCell)
						)
					)
				end
				table.insert(
					ladders,
					{ cframe = part.CFrame, size = part.Size, normal = normal, bottom = bottomCell, top = topCell }
				)
			end
		end
	end

	-- Rampes de surf (#142) : par rampe et par sens, trajet simulé depuis quelques cases d'entrée au-delà du bout de
	-- départ ; le plus court réussi devient une arête (coût d'après sa durée). Avant les cases gardées : une corniche
	-- qu'on ne rejoint que par une rampe (et d'où l'on revient par l'autre sens) en fait partie.
	phaseStart = os.clock()
	local ramps: { RampRules.Frame } = if BotConfig.RAMP_ENABLED then NavBuilder.findRamps(map, slice) else {}
	local rampPaths: { [number]: RampRules.Trajectory } = {}
	local rampCost: { [number]: number } = {}
	-- Cette méthode permet de garder un trajet de rampe simulé comme arête du plan lorsqu'il est retenu (coût d'après sa
	-- durée, ligne [Nav] dans la console) ; label précise le genre de trajet (entrée de côté, vague).
	local function keepRamp(
		index: number,
		direction: number,
		traj: RampRules.Trajectory,
		label: string,
		tried: number,
		kind: string?
	)
		if traj.entry == traj.exit then
			return
		end
		local key = NavRules.edgeKey(traj.entry, traj.exit)
		if edgeSet[key] then
			return
		end
		addEdge(traj.entry, traj.exit, NavRules.RAMP)
		rampPaths[key] = traj
		rampCost[key] = NavRules.rampCost(traj.duration, (positions[traj.exit] - positions[traj.entry]).Magnitude, kind)
		print(
			string.format(
				"[Nav] rampe %d, sens %d%s : %s → %s, %.1f s, %.0f studs/s au plus (%d essais)",
				index,
				direction,
				label,
				tostring(positions[traj.entry]),
				tostring(positions[traj.exit]),
				traj.duration,
				traj.peakSpeed,
				tried
			)
		)
	end
	if #ramps > 0 then
		local rig = RampSim.newRig()
		for index, frame in ramps do
			for _, direction in { 1, -1 } do
				local endCenter = RampRules.surfacePoint(frame, -direction * frame.halfU, 0)
				local candidates = {}
				for _, c in cellsNear(endCenter, frame.halfV + BotConfig.RAMP_ENTRY_DIST) do
					local beyond = RampRules.beyondStart(frame, direction, c.position)
					local target = RampRules.entryTarget(frame, direction, c.position.Y)
					if target and beyond >= 0 and beyond <= BotConfig.RAMP_ENTRY_DIST then
						local approach = RampRules.approachPoint(frame, direction, target)
						local flat = Vector3.new(approach.X - c.position.X, 0, approach.Z - c.position.Z)
						table.insert(candidates, { id = c.id, position = c.position, score = flat.Magnitude })
					end
				end
				local best: RampRules.Trajectory? = nil
				local failures = {}
				local tried = 0
				for _, entry in RampRules.pickEntries(candidates, BotConfig.RAMP_TRIES, BotConfig.RAMP_TRY_SPACING) do
					tried += 1
					local traj, why = RampSim.simulate(rig, {
						frame = frame,
						direction = direction,
						ramp = index,
						entry = entry,
						entryPos = positions[entry],
						killY = if type(killY) == "number" then killY else nil,
						castParams = castParams,
						world = queryWorld,
						cellsNear = cellsNear,
						yield = slice,
					})
					if traj and (not best or traj.duration < best.duration) then
						best = traj
					elseif not traj then
						table.insert(failures, why)
					end
					slice()
				end
				-- Entrées de côté (#595) : rampe aux bouts fermés ou trop longue pour être traversée depuis un bout
				-- (flancs de Radoub) ; saut depuis la crête, surf en strafant le long de la rampe, arrivée au fond ou
				-- au bout. Seulement si l'entrée par le bout n'a rien donné : Dizzy garde ses trajets.
				local side = false
				local bestWave: RampRules.Trajectory? = nil
				if not best and BotConfig.RAMP_SIDE_TRIES > 0 then
					local sideCandidates = {}
					local sideAims: { [number]: { edge: Vector3, aim: Vector3 } } = {}
					local seen: { [number]: boolean } = {}
					local outward = Vector3.new(frame.v.X, 0, frame.v.Z).Unit
					for u = -frame.halfU, frame.halfU, BotConfig.NAV_GRID * 2 do
						local crestProbe = RampRules.surfacePoint(frame, u, frame.halfV)
							+ outward * (BotConfig.RAMP_SIDE_DIST / 2)
						for _, c in cellsNear(crestProbe, BotConfig.RAMP_SIDE_DIST) do
							if not seen[c.id] then
								seen[c.id] = true
								local edge, aim = RampRules.sideEntry(frame, direction, c.position)
								if edge and aim then
									local cu = RampRules.toLocal(frame, c.position)
									table.insert(
										sideCandidates,
										{ id = c.id, position = c.position, score = direction * cu }
									)
									sideAims[c.id] = { edge = edge, aim = aim }
								end
							end
						end
					end
					local picked =
						RampRules.pickEntries(sideCandidates, BotConfig.RAMP_SIDE_TRIES, BotConfig.RAMP_SIDE_SPACING)
					for _, entry in picked do
						tried += 1
						local c = sideAims[entry]
						local traj, why = RampSim.simulate(rig, {
							frame = frame,
							direction = direction,
							ramp = index,
							entry = entry,
							entryPos = positions[entry],
							killY = if type(killY) == "number" then killY else nil,
							castParams = castParams,
							world = queryWorld,
							cellsNear = cellsNear,
							yield = slice,
							approach = c.edge,
							target = c.aim,
							strafe = true,
							minTravel = BotConfig.RAMP_SIDE_TRAVEL,
							settleTime = BotConfig.RAMP_SIDE_SETTLE,
						})
						if traj and (not best or traj.duration < best.duration) then
							best, side = traj, true
						elseif not traj then
							table.insert(failures, "côté : " .. why)
						end
						slice()
					end
					-- Vagues (#595) : depuis les mêmes entrées, plongée puis remontée jusqu'au quai (surf « sinusoïdal ») ;
					-- retenue seulement si le bot retombe à la hauteur de son départ
					for n, entry in picked do
						if n > BotConfig.RAMP_WAVE_TRIES then
							break
						end
						local c = sideAims[entry]
						for _, depth in BotConfig.RAMP_WAVE_DEPTHS do
							tried += 1
							local traj, why = RampSim.simulate(rig, {
								frame = frame,
								direction = direction,
								ramp = index,
								entry = entry,
								entryPos = positions[entry],
								killY = if type(killY) == "number" then killY else nil,
								castParams = castParams,
								world = queryWorld,
								cellsNear = cellsNear,
								yield = slice,
								approach = c.edge,
								target = c.aim,
								strafe = true,
								minTravel = BotConfig.RAMP_SIDE_TRAVEL,
								settleTime = BotConfig.RAMP_SIDE_SETTLE,
								wave = depth,
							})
							local high = traj ~= nil
								and positions[traj.exit].Y >= positions[entry].Y - BotConfig.NAV_REACH_DY
							if traj and high and (not bestWave or traj.duration < bestWave.duration) then
								bestWave = traj
							elseif not traj then
								table.insert(failures, string.format("vague %d : %s", depth, why))
							elseif not high then
								table.insert(failures, string.format("vague %d : retombé au fond", depth))
							end
							slice()
						end
					end
				end
				if not best and not bestWave then
					print(
						string.format(
							"[Nav] rampe %d, sens %d : aucun trajet (%d cases d'entrée : %s)",
							index,
							direction,
							#failures,
							table.concat(failures, " ; ")
						)
					)
				end
				if best then
					keepRamp(
						index,
						direction,
						best,
						if side then " (entrée de côté, descente)" else "",
						tried,
						if side then "descente" else nil
					)
				end
				if bestWave then
					keepRamp(index, direction, bestWave, " (vague)", tried, "vague")
				elseif side then
					local waveFailures = {}
					for _, why in failures do
						if string.sub(why, 1, 5) == "vague" then
							table.insert(waveFailures, why)
						end
					end
					print(
						string.format(
							"[Nav] rampe %d, sens %d : aucune vague (%s)",
							index,
							direction,
							table.concat(waveFailures, " ; ")
						)
					)
				end
			end
		end
		rig.model:Destroy()
	end
	-- Circuits enregistrés (#696) : runs d'un joueur, rattachés à la case sous leur départ et sous leur arrivée, rejoués
	-- comme une rampe. Avant les cases gardées : une plateforme qu'on ne rejoint que par un circuit (et d'où l'on revient
	-- par un autre) en fait partie.
	local circuitEdges = 0
	if BotConfig.CIRCUIT_ENABLED then
		local entries = NavBuilder.circuitEntries(map.Name)
		if #entries > 0 then
			local circuits, refused = CircuitRules.load(entries, NavBuilder.mapOrigin(map))
			local attached, unattached = CircuitRules.attach(
				circuits,
				positions,
				function(point: Vector3, radius: number)
					return cellsNear(point, radius)
				end
			)
			for _, r in unattached do
				table.insert(refused, r)
			end
			for _, a in attached do
				local traj = a.trajectory
				local key = NavRules.edgeKey(traj.entry, traj.exit)
				if edgeSet[key] then
					table.insert(
						refused,
						{ name = traj.circuit :: string, reason = "arête déjà présente entre ces cases" }
					)
				else
					addEdge(traj.entry, traj.exit, NavRules.RAMP)
					rampPaths[key] = traj
					rampCost[key] = a.cost
					circuitEdges += 1
					print(
						string.format(
							"[Nav] circuit %s : %s → %s, %.1f s, %.0f studs/s au plus",
							traj.circuit :: string,
							tostring(positions[traj.entry]),
							tostring(positions[traj.exit]),
							traj.duration,
							traj.peakSpeed
						)
					)
				end
			end
			for _, r in refused do
				warn(string.format("[Nav] circuit %s écarté : %s", r.name, r.reason))
			end
		end
	end
	graph.rampCost = rampCost
	phases.ramps = os.clock() - phaseStart

	-- 3. Cases gardées : la plus grande composante fortement connexe atteignable depuis le point d'apparition au sol le plus
	-- central (sinon la case la plus reliée), celle de l'apparition sauf sur une map qu'on quitte sans retour (Ski2, #696)
	local seed: number? = nil
	local spawns = map:FindFirstChild(MapGeometry.GROUND_SPAWNS)
	if spawns then
		for _, spawn in spawns:GetChildren() do
			if spawn:IsA("BasePart") then
				seed = nearest(spawn.Position, 12)
				if seed then
					break
				end
			end
		end
	end
	if not seed then
		local bestDegree = -1
		for id = 1, #positions do
			if #out[id] > bestDegree then
				seed, bestDegree = id, #out[id]
			end
		end
	end
	local keep: { [number]: boolean }, keptSpawn = {}, 0
	if seed then
		keep, keptSpawn = NavRules.mainComponent(graph, seed)
	end
	slice()
	local clearance = NavRules.clearance(graph, BotConfig.BHOP_CLEARANCE_MAX)
	graph.cellCost = NavRules.addAvoidCosts(NavRules.borderCosts(clearance), avoid)
	slice()

	-- 4. Points de passage et notes (aucun dans une zone à éviter : jamais une destination, #595)
	local clusters, cellWaypoint = NavRules.cluster(
		graph,
		NavRules.withoutAvoided(keep, noWaypoint),
		BotConfig.NAV_WAYPOINT_SIZE,
		BotConfig.NAV_WAYPOINT_MIN
	)
	local waypointEdges = NavRules.waypointEdges(graph, cellWaypoint)
	local wpPositions: { Vector3 } = {}
	local wpMinY, wpMaxY = math.huge, -math.huge
	for i, wp in clusters do
		wpPositions[i] = wp.position
		wpMinY, wpMaxY = math.min(wpMinY, wp.position.Y), math.max(wpMaxY, wp.position.Y)
	end

	phaseStart = os.clock()
	local views = table.create(#clusters, 0)
	local visible: { { number } } = {}
	for i = 1, #clusters do
		visible[i] = {}
	end
	local eye = Vector3.new(0, BotConfig.NAV_EYE_HEIGHT, 0)
	local range2 = BotConfig.NAV_VIEW_RANGE * BotConfig.NAV_VIEW_RANGE
	for i = 1, #clusters do
		local from = wpPositions[i] + eye
		for j = i + 1, #clusters do
			local delta = wpPositions[j] + eye - from
			if delta:Dot(delta) <= range2 and not MapGeometry.castThrough(viewCast, from, delta, seeThrough) then
				views[i] += 1
				views[j] += 1
				table.insert(visible[i], j)
				table.insert(visible[j], i)
			end
		end
		slice()
	end
	phases.view = os.clock() - phaseStart
	local viewMax = 0
	for _, v in views do
		viewMax = math.max(viewMax, v)
	end

	local ladderCells: { [number]: boolean } = {}
	for _, ladder in ladders do
		if ladder.bottom then
			ladderCells[ladder.bottom] = true
		end
		if ladder.top then
			ladderCells[ladder.top] = true
		end
	end
	-- Entrées et sorties des rampes de surf (#142) : le point qui en a une à moins de NAV_RAMP_DIST est une entrée de rampe
	local rampEnds: { Vector3 } = {}
	for _, traj in rampPaths do
		table.insert(rampEnds, positions[traj.entry])
		table.insert(rampEnds, positions[traj.exit])
	end
	local scanDist = math.max(BotConfig.NAV_COVER_DIST, BotConfig.NAV_NARROW_WIDTH)

	local waypoints: { PlanWaypoint } = {}
	for i, wp in clusters do
		local waist = wp.position + Vector3.new(0, 2.5, 0)
		local dists = {}
		for k = 0, 7 do
			local angle = k * math.pi / 4
			local dir = Vector3.new(math.cos(angle), 0, math.sin(angle)) * scanDist
			local hit = MapGeometry.castThrough(viewCast, waist, dir, seeThrough)
			dists[k + 1] = if hit then (hit.Position - waist).Magnitude else math.huge
		end
		local slopeCount, nearLadder = 0, false
		for _, cell in wp.cells do
			if slope[cell] then
				slopeCount += 1
			end
			if ladderCells[cell] then
				nearLadder = true
			end
		end
		local nearRamp = false
		for _, p in rampEnds do
			if (p - wp.position).Magnitude <= BotConfig.NAV_RAMP_DIST then
				nearRamp = true
				break
			end
		end
		local kind = NavRules.classify({
			slopeShare = slopeCount / #wp.cells,
			depth = NavRules.depthBelow(wp.position, wpPositions, 40),
			nearRamp = nearRamp,
			nearLadder = nearLadder,
			narrow = NavRules.isNarrow(dists),
		})
		local cover = NavRules.coverShare(dists)
		local height = if wpMaxY > wpMinY then (wp.position.Y - wpMinY) / (wpMaxY - wpMinY) else 0
		waypoints[i] = {
			cell = wp.cell,
			cells = wp.cells,
			position = wp.position,
			kind = kind,
			score = NavRules.fixedScore(views[i], viewMax, height, cover, kind),
			view = views[i],
			visible = visible[i],
			cover = cover,
		}
		slice()
	end

	local kept = 0
	for _ in keep do
		kept += 1
	end
	return {
		mapName = map.Name,
		grid = G,
		originX = minX,
		originZ = minZ,
		graph = graph,
		columns = columns,
		cellColumn = cellColumn,
		slope = slope,
		keep = keep,
		clearance = clearance,
		waypoints = waypoints,
		cellWaypoint = cellWaypoint,
		waypointEdges = waypointEdges,
		ladders = ladders,
		ramps = ramps,
		rampPaths = rampPaths,
		avoid = avoid,
		stats = {
			cells = #positions,
			kept = kept,
			keptSpawn = keptSpawn, -- cases de la composante de l'apparition (#696 : égal à kept sauf sur Ski2)
			avoided = avoided,
			walk = counts[NavRules.WALK],
			drop = counts[NavRules.DROP],
			jump = counts[NavRules.JUMP],
			ladder = counts[NavRules.LADDER],
			ramp = counts[NavRules.RAMP] - circuitEdges,
			circuit = circuitEdges,
			ramps = #ramps,
			waypoints = #waypoints,
			seconds = os.clock() - started,
			secondsCells = phases.cells,
			secondsWalk = phases.walk,
			secondsLedges = phases.ledges,
			secondsView = phases.view,
			secondsRamps = phases.ramps,
		},
	}
end

return NavBuilder
