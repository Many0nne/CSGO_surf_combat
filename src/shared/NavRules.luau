-- Règles pures du plan de navigation des bots (#140, décision 3 de #133), testées (tests/specs/NavRules.spec.luau).
-- Le plan est une grille de cases praticables (sondée par NavBuilder dans la vraie collision de la map) reliées par
-- des arêtes orientées (marche, descente, saut, échelle, rampe de surf #142). Les cases sont regroupées en points de passage notés, qui
-- servent de destinations ; la recherche de chemin se fait case par case, le suivi saute les cases alignées.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BotConfig = require(ReplicatedStorage.Shared.BotConfig)
local BotRules = require(ReplicatedStorage.Shared.BotRules)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)

local NavRules = {}

-- Types d'arête (index des tables NAV_COST_*)
NavRules.WALK = 1
NavRules.DROP = 2
NavRules.JUMP = 3
NavRules.LADDER = 4
NavRules.RAMP = 5 -- rampe de surf (#142) : trajet simulé de la case d'entrée à la case de sortie (RampRules)
NavRules.KIND_NAMES = { "marche", "descente", "saut", "echelle", "rampe" }

export type Graph = {
	positions: { Vector3 }, -- point du sol de chaque case
	out: { { number } }, -- cases d'arrivée des arêtes sortantes
	outKind: { { number } }, -- type de chaque arête sortante
	cellCost: { number }?, -- surcoût d'arrivée sur chaque case (bord d'un passage, #151), en studs
	rampCost: { [number]: number }?, -- coût de chaque arête de rampe (clé edgeKey, #142), d'après la durée du trajet
}

-- Cette méthode permet de donner la clé d'une arête orientée lorsqu'on veut la mettre à l'écart (ids < 1e6).
function NavRules.edgeKey(from: number, to: number): number
	return from * 1e6 + to
end

-- Cette méthode permet de donner la plus grande montée franchie à pied entre deux cases distantes de horizontal
-- studs lorsqu'on classe un pas : une marche, plus la pente la plus raide autorisée.
function NavRules.walkRise(horizontal: number): number
	return MovementConfig.STEPUP_HEIGHT + horizontal * math.tan(math.rad(BotConfig.NAV_WALK_SLOPE))
end

-- Cette méthode permet de classer le passage d'une case à une case voisine lorsque le plan est construit, selon la
-- différence de hauteur dy (arrivée − départ) : marche, descente d'un rebord, saut sur un rebord, ou nil (trop haut,
-- trop profond).
function NavRules.stepKind(dy: number, horizontal: number): number?
	if math.abs(dy) <= NavRules.walkRise(horizontal) then
		return NavRules.WALK
	elseif dy < 0 then
		return if -dy <= BotConfig.NAV_MAX_DROP then NavRules.DROP else nil
	end
	return if dy <= BotConfig.NAV_JUMP_UP_MAX then NavRules.JUMP else nil
end

-- Cette méthode permet de donner le coût d'une arête lorsque la recherche de chemin la parcourt : longueur pondérée
-- par son type, plus un forfait (un saut ou une échelle coûtent plus qu'un pas).
function NavRules.edgeCost(a: Vector3, b: Vector3, kind: number): number
	return (b - a).Magnitude * BotConfig.NAV_COST_FACTOR[kind] + BotConfig.NAV_COST_EXTRA[kind]
end

-- Cette méthode permet de donner le coût d'une arête de rampe lorsque le plan la garde (#142) : sa durée en studs de
-- course (au moins sa longueur), plus RAMP_COST_EXTRA (risque). kind (#595, flancs de Radoub) : "vague" (le bot remonte
-- sur le quai) ne coûte que RAMP_WAVE_COST de sa durée, pour que les bots surfent le long des flancs comme un
-- joueur ; "descente" (jusqu'au fond) coûte RAMP_DIVE_COST de plus, pour qu'ils n'y descendent pas sans raison.
function NavRules.rampCost(duration: number, distance: number, kind: string?): number
	if kind == "vague" then
		return duration * MovementConfig.RUN_SPEED * BotConfig.RAMP_WAVE_COST
	end
	local extra = if kind == "descente" then BotConfig.RAMP_DIVE_COST else 0
	return math.max(duration * MovementConfig.RUN_SPEED, distance) + BotConfig.RAMP_COST_EXTRA + extra
end

-- Cette méthode permet de donner le coût d'une arête du graphe (rampe d'après son trajet, sinon longueur et type)
-- lorsqu'on compare deux tronçons de chemin ; nil si l'arête n'existe pas.
local function linkCost(graph: Graph, a: number, b: number): number?
	local k = table.find(graph.out[a], b)
	if not k then
		return nil
	end
	local kind = graph.outKind[a][k]
	local ramp = if kind == NavRules.RAMP and graph.rampCost then graph.rampCost[NavRules.edgeKey(a, b)] else nil
	return (ramp or NavRules.edgeCost(graph.positions[a], graph.positions[b], kind))
		+ (if graph.cellCost then graph.cellCost[b] else 0)
end

-- Cette méthode permet de lister les cases rejointes à pied depuis une case en quelques pas lorsqu'on cherche une
-- rampe près d'un chemin (#595) : coût depuis la case et case précédente de chacune (petit Dijkstra borné en pas).
local function walkNear(graph: Graph, from: number, maxSteps: number): ({ [number]: number }, { [number]: number })
	local cost: { [number]: number } = { [from] = 0 }
	local prev: { [number]: number } = {}
	local frontier = { from }
	for _ = 1, maxSteps do
		local nextFrontier = {}
		for _, cell in frontier do
			for k, to in graph.out[cell] do
				if graph.outKind[cell][k] == NavRules.WALK then
					local c = cost[cell] + (linkCost(graph, cell, to) or math.huge)
					if cost[to] == nil or c < cost[to] then
						cost[to], prev[to] = c, cell
						table.insert(nextFrontier, to)
					end
				end
			end
		end
		frontier = nextFrontier
	end
	return cost, prev
end

-- Arêtes de rampe de chaque graphe, pour spliceRamps : { entrée, sortie, clé } (clés faibles : un plan rangé ou
-- remplacé s'en va)
local rampListCache: { [Graph]: { { entry: number, exit: number, key: number } } } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de prendre les rampes qui longent un chemin trouvé lorsqu'elles le raccourcissent (#595) :
-- l'A* ne les voit pas toujours, une vague de Radoub coûtant moins que sa longueur à vol d'oiseau (heuristique
-- dépassée, case d'entrée jamais développée). Une rampe dont l'entrée est à moins de NAV_SPLICE_STEPS pas à pied d'une
-- case du chemin, et la sortie aussi près d'une case plus loin, remplace ce tronçon si le détour coûte moins. Une
-- exploration par bout de rampe proche du chemin (arêtes à pied dans les deux sens), pas par case du chemin.
function NavRules.spliceRamps(graph: Graph, path: { number }): { number }
	local rampCost = graph.rampCost
	if not rampCost or next(rampCost) == nil or #path < 3 then
		return path
	end
	local ramps = rampListCache[graph]
	if not ramps then
		local list = {}
		for key in rampCost do
			table.insert(list, { entry = key // 1e6, exit = key % 1e6, key = key })
		end
		rampListCache[graph] = list
		ramps = list
	end
	local positions = graph.positions
	local steps = BotConfig.NAV_SPLICE_STEPS
	local reach = steps * BotConfig.NAV_GRID * 1.5
	-- Coût cumulé le long du chemin et place de chaque case
	local index: { [number]: number } = {}
	local prefix = { 0 }
	for k, cell in path do
		index[cell] = index[cell] or k
		if k > 1 then
			prefix[k] = prefix[k - 1] + (linkCost(graph, path[k - 1], cell) or math.huge)
		end
	end
	-- Cette méthode permet de savoir si un point est à portée du chemin lorsqu'on trie les rampes à essayer.
	local function nearPath(p: Vector3): boolean
		for _, cell in path do
			if (positions[cell] - p).Magnitude <= reach then
				return true
			end
		end
		return false
	end
	-- Cette méthode permet de lister les cases du chemin rejointes à pied depuis un bout de rampe lorsqu'on cherche un
	-- raccourci : { place, coût, cases du bout jusqu'à elle } (le bout compris, la case du chemin exclue).
	local function touches(from: number): { { k: number, cost: number, cells: { number } } }
		local cost, prev = walkNear(graph, from, steps)
		local found = {}
		for cell, c in cost do
			local k = index[cell]
			if k then
				local cells = {}
				local step = prev[cell]
				while step do
					table.insert(cells, step)
					step = prev[step]
				end
				if cell == from then
					cells = {}
				end
				table.insert(found, { k = k, cost = c, cells = cells })
			end
		end
		return found
	end
	local splices = {}
	for _, ramp in ramps do
		local rampPrice = rampCost[ramp.key]
		if rampPrice and nearPath(positions[ramp.entry]) and nearPath(positions[ramp.exit]) then
			local starts, ends = touches(ramp.entry), touches(ramp.exit)
			for _, a in starts do
				for _, b in ends do
					if b.k > a.k then
						local gain = (prefix[b.k] - prefix[a.k]) - (a.cost + rampPrice + b.cost)
						if gain > 0 then
							-- de la case du chemin à l'entrée (chemin de l'entrée retourné), sortie, puis jusqu'à la case
							-- du chemin plus loin
							-- a.cells va de la case du chemin vers l'entrée, b.cells de la case du chemin vers la sortie
							local cells = {}
							for m = 1, #a.cells do
								if a.cells[m] ~= ramp.entry then
									table.insert(cells, a.cells[m])
								end
							end
							if path[a.k] ~= ramp.entry then
								table.insert(cells, ramp.entry)
							end
							if path[b.k] ~= ramp.exit then
								table.insert(cells, ramp.exit)
							end
							for m = #b.cells, 1, -1 do
								if b.cells[m] ~= ramp.exit then
									table.insert(cells, b.cells[m])
								end
							end
							-- dernière case : celle du chemin, ajoutée avec la suite
							table.insert(splices, { from = a.k, to = b.k, gain = gain, cells = cells })
						end
					end
				end
			end
		end
	end
	if #splices == 0 then
		return path
	end
	table.sort(splices, function(x, y)
		return x.gain > y.gain
	end)
	local chosen: { [number]: { from: number, to: number, gain: number, cells: { number } } } = {}
	local used: { [number]: boolean } = {}
	for _, sp in splices do
		local free = true
		for k = sp.from, sp.to do
			if used[k] then
				free = false
				break
			end
		end
		if free then
			for k = sp.from, sp.to do
				used[k] = true
			end
			chosen[sp.from] = sp
		end
	end
	local result = {}
	local k = 1
	while k <= #path do
		table.insert(result, path[k])
		local sp = chosen[k]
		if sp then
			for _, c in sp.cells do
				table.insert(result, c)
			end
			k = sp.to
		else
			k += 1
		end
	end
	return result
end

-- Cette méthode permet de chercher le plus court chemin entre deux cases lorsqu'un bot choisit où aller (A*, tas
-- binaire) ; banned écarte des arêtes (clés edgeKey). Renvoie la liste des cases, départ et arrivée compris, ou nil.
-- Recherche reprenable : `run(budget)` explore au plus budget cases puis renvoie "running" (à reprendre au prochain
-- appel), "found" (le chemin est dans `path`) ou "none" (aucun chemin).
export type Search = { path: { number }?, run: (budget: number) -> string }

-- Cette méthode permet de préparer une recherche de chemin lorsqu'un bot doit l'étaler sur plusieurs ticks (#145) : même
-- A* que findPath, que l'appelant fait avancer par tranches de cases pour ne pas figer une frame serveur.
function NavRules.newSearch(
	graph: Graph,
	start: number,
	goal: number,
	banned: { [number]: boolean }?,
	weight: number?
): Search
	local search: Search = {
		path = nil,
		run = function(_budget: number): string
			return "none"
		end,
	}
	if start == goal then
		search.path = { start }
		search.run = function(_budget: number): string
			return "found"
		end
		return search
	end
	-- weight > 1 : heuristique pondérée, bien moins de cases explorées pour un chemin au plus weight fois plus long
	local w = weight or 1
	local positions, out, outKind, cellCost = graph.positions, graph.out, graph.outKind, graph.cellCost
	local rampCost = graph.rampCost
	local goalPos = positions[goal]
	local gScore: { [number]: number } = { [start] = 0 }
	local cameFrom: { [number]: number } = {}
	local closed: { [number]: boolean } = {}
	local heapNode: { number } = { start }
	local heapF: { number } = { (positions[start] - goalPos).Magnitude * w }

	local function push(node: number, f: number)
		local i = #heapNode + 1
		heapNode[i], heapF[i] = node, f
		while i > 1 do
			local parent = i // 2
			if heapF[parent] <= heapF[i] then
				break
			end
			heapNode[parent], heapNode[i] = heapNode[i], heapNode[parent]
			heapF[parent], heapF[i] = heapF[i], heapF[parent]
			i = parent
		end
	end

	local function pop(): number
		local top = heapNode[1]
		local n = #heapNode
		heapNode[1], heapF[1] = heapNode[n], heapF[n]
		heapNode[n], heapF[n] = nil, nil
		n -= 1
		local i = 1
		while true do
			local l, r = i * 2, i * 2 + 1
			local smallest = i
			if l <= n and heapF[l] < heapF[smallest] then
				smallest = l
			end
			if r <= n and heapF[r] < heapF[smallest] then
				smallest = r
			end
			if smallest == i then
				break
			end
			heapNode[smallest], heapNode[i] = heapNode[i], heapNode[smallest]
			heapF[smallest], heapF[i] = heapF[i], heapF[smallest]
			i = smallest
		end
		return top
	end

	search.run = function(budget: number): string
		if search.path then
			return "found"
		end
		local expanded = 0
		while #heapNode > 0 do
			if expanded >= budget then
				return "running"
			end
			expanded += 1
			local node = pop()
			if node == goal then
				local path = { goal }
				while cameFrom[path[1]] do
					table.insert(path, 1, cameFrom[path[1]])
				end
				search.path = path
				return "found"
			end
			if not closed[node] then
				closed[node] = true
				local base = gScore[node]
				local nodePos = positions[node]
				local targets, kinds = out[node], outKind[node]
				for k, to in targets do
					if not closed[to] and not (banned and banned[NavRules.edgeKey(node, to)]) then
						local kind = kinds[k]
						local ramp = if kind == NavRules.RAMP and rampCost
							then rampCost[NavRules.edgeKey(node, to)]
							else nil
						local g = base
							+ (ramp or NavRules.edgeCost(nodePos, positions[to], kind))
							+ (if cellCost then cellCost[to] else 0)
						local known = gScore[to]
						if known == nil or g < known then
							gScore[to] = g
							cameFrom[to] = node
							push(to, g + (positions[to] - goalPos).Magnitude * w)
						end
					end
				end
			end
		end
		return "none"
	end
	return search
end

-- Cette méthode permet de chercher le plus court chemin entre deux cases d'une traite (tests, outils) : voir newSearch
-- pour la version étalée sur plusieurs ticks.
function NavRules.findPath(
	graph: Graph,
	start: number,
	goal: number,
	banned: { [number]: boolean }?,
	weight: number?
): { number }?
	local search = NavRules.newSearch(graph, start, goal, banned, weight)
	search.run(math.huge)
	return search.path
end

-- Cette méthode permet de garder les cases d'où l'on peut aller partout et revenir lorsque le plan est construit :
-- composante fortement connexe de la case seed (atteignables depuis seed et qui atteignent seed). Écarte les dessus de
-- murs et les fonds de fosse sans sortie.
function NavRules.stronglyConnected(graph: Graph, seed: number): { [number]: boolean }
	local out = graph.out
	local incoming: { { number } } = {}
	for from, targets in out do
		for _, to in targets do
			local list = incoming[to]
			if not list then
				list = {}
				incoming[to] = list
			end
			table.insert(list, from)
		end
	end
	local function reach(adj: { [number]: { number } }): { [number]: boolean }
		local seen = { [seed] = true }
		local stack = { seed }
		while #stack > 0 do
			local node = table.remove(stack) :: number
			local list = adj[node]
			if list then
				for _, nxt in list do
					if not seen[nxt] then
						seen[nxt] = true
						table.insert(stack, nxt)
					end
				end
			end
		end
		return seen
	end

	local forward = reach(out)
	local backward = reach(incoming)
	local both = {}
	for node in forward do
		if backward[node] then
			both[node] = true
		end
	end
	return both
end

-- Cette méthode permet de découper le graphe en composantes fortement connexes lorsqu'on exporte le plan pour y
-- rattacher des circuits hors Studio (#696) : numéro de composante de chaque case (Tarjan, sans récursion) et nombre de
-- composantes. Deux cases de même numéro se rejoignent dans les deux sens.
function NavRules.components(graph: Graph): ({ number }, number)
	local out = graph.out
	local count = #graph.positions
	local index, low = table.create(count, 0), table.create(count, 0)
	local onStack = {}
	local comp = table.create(count, 0)
	local stack = {}
	local counter, comps = 0, 0
	for root = 1, count do
		if index[root] == 0 then
			-- Pile d'appels simulée : { case, prochaine arête à essayer }
			local calls = { { root, 1 } }
			counter += 1
			index[root], low[root] = counter, counter
			table.insert(stack, root)
			onStack[root] = true
			while #calls > 0 do
				local frame = calls[#calls]
				local v, k = frame[1], frame[2]
				local targets = out[v]
				if k <= #targets then
					frame[2] = k + 1
					local w = targets[k]
					if index[w] == 0 then
						counter += 1
						index[w], low[w] = counter, counter
						table.insert(stack, w)
						onStack[w] = true
						table.insert(calls, { w, 1 })
					elseif onStack[w] then
						low[v] = math.min(low[v], index[w])
					end
				else
					table.remove(calls)
					if low[v] == index[v] then
						comps += 1
						repeat
							local w = table.remove(stack) :: number
							onStack[w] = nil
							comp[w] = comps
						until w == v
					end
					local parent = calls[#calls]
					if parent then
						low[parent[1]] = math.min(low[parent[1]], low[v])
					end
				end
			end
		end
	end
	return comp, comps
end

-- Cette méthode permet de garder les cases d'où l'on va partout et revient lorsque le plan est construit (#696) : la plus
-- grande composante fortement connexe atteignable depuis seed (point d'apparition). C'est celle de seed sur une map où
-- l'on revient à l'apparition (Dizzy, Radoub : même résultat que stronglyConnected) ; sur Ski2, la salle d'apparition
-- ne se quitte que par un circuit sans retour, et la composante gardée est la boucle des circuits qu'on y rejoint.
-- Renvoie aussi la taille de la composante de seed (journal : comparaison avec l'ancienne règle).
function NavRules.mainComponent(graph: Graph, seed: number): ({ [number]: boolean }, number)
	local own = NavRules.stronglyConnected(graph, seed)
	local ownSize = 0
	for _ in own do
		ownSize += 1
	end
	-- Atteignables depuis seed
	local out = graph.out
	local reached = { [seed] = true }
	local stack = { seed }
	local reachedCount = 1
	while #stack > 0 do
		local node = table.remove(stack) :: number
		for _, nxt in out[node] do
			if not reached[nxt] then
				reached[nxt] = true
				reachedCount += 1
				table.insert(stack, nxt)
			end
		end
	end
	if reachedCount <= 2 * ownSize then
		return own, ownSize -- aucune autre composante ne peut être plus grande que celle de seed
	end
	local comp, count = NavRules.components(graph)
	local sizes = table.create(count, 0)
	for id in reached do
		sizes[comp[id]] += 1
	end
	local best, bestSize = comp[seed], ownSize
	for c, size in sizes do
		if size > bestSize then
			best, bestSize = c, size
		end
	end
	if best == comp[seed] then
		return own, ownSize
	end
	local keep = {}
	for id in reached do
		if comp[id] == best then
			keep[id] = true
		end
	end
	return keep, ownSize
end

-- Plateforme écartée du plan (#696) : cases non gardées reliées à pied
export type Island = {
	cells: number,
	center: Vector3,
	minY: number,
	maxY: number,
	fromKept: boolean, -- joignable depuis les cases gardées (descente, saut… sans retour)
	toKept: boolean, -- d'où l'on rejoint les cases gardées
}

-- Cette méthode permet de lister les plateformes écartées du plan lorsqu'on choisit les circuits à enregistrer sur une
-- map (#696) : groupes de cases non gardées reliées à pied, d'au moins minCells cases, les plus grands d'abord, avec leur
-- lien aux cases gardées dans chaque sens.
function NavRules.islands(graph: Graph, keep: { [number]: boolean }, minCells: number): { Island }
	local out, outKind, positions = graph.out, graph.outKind, graph.positions
	local incoming: { { number } } = {}
	for from, targets in out do
		for _, to in targets do
			local list = incoming[to]
			if not list then
				list = {}
				incoming[to] = list
			end
			table.insert(list, from)
		end
	end
	-- Cette méthode permet de marquer les cases atteintes depuis les cases gardées en suivant adj (sens des arêtes ou
	-- sens inverse) lorsqu'on qualifie les plateformes.
	local function reachFromKept(adj: { [number]: { number } }): { [number]: boolean }
		local seen, stack = {}, {}
		for id in keep do
			seen[id] = true
			table.insert(stack, id)
		end
		while #stack > 0 do
			local node = table.remove(stack) :: number
			local list = adj[node]
			if list then
				for _, nxt in list do
					if not seen[nxt] then
						seen[nxt] = true
						table.insert(stack, nxt)
					end
				end
			end
		end
		return seen
	end
	local forward, backward = reachFromKept(out), reachFromKept(incoming)
	local islands: { Island } = {}
	local done: { [number]: boolean } = {}
	for start = 1, #positions do
		if not keep[start] and not done[start] then
			done[start] = true
			local stack, members = { start }, {}
			while #stack > 0 do
				local node = table.remove(stack) :: number
				table.insert(members, node)
				for k, nxt in out[node] do
					if outKind[node][k] == NavRules.WALK and not keep[nxt] and not done[nxt] then
						done[nxt] = true
						table.insert(stack, nxt)
					end
				end
			end
			if #members >= minCells then
				local sum, minY, maxY = Vector3.zero, math.huge, -math.huge
				local fromKept, toKept = false, false
				for _, id in members do
					local p = positions[id]
					sum += p
					minY, maxY = math.min(minY, p.Y), math.max(maxY, p.Y)
					fromKept = fromKept or forward[id] == true
					toKept = toKept or backward[id] == true
				end
				table.insert(islands, {
					cells = #members,
					center = sum / #members,
					minY = minY,
					maxY = maxY,
					fromKept = fromKept,
					toKept = toKept,
				})
			end
		end
	end
	table.sort(islands, function(a, b)
		return a.cells > b.cells
	end)
	return islands
end

export type Waypoint = {
	cell: number, -- case représentative (la plus proche du centre de la zone)
	cells: { number },
	position: Vector3,
}

-- Cette méthode permet de regrouper les cases gardées (keep) en points de passage lorsque le plan est construit :
-- une zone par carré de size studs et par étage (cases reliées à pied dans le carré) ; une zone de moins de minCells
-- cases rejoint une voisine reliée à pied. Renvoie les points et le point de chaque case.
function NavRules.cluster(
	graph: Graph,
	keep: { [number]: boolean },
	size: number,
	minCells: number
): ({ Waypoint }, { [number]: number })
	local positions, out, outKind = graph.positions, graph.out, graph.outKind
	local function square(cell: number): string
		local p = positions[cell]
		return math.floor(p.X / size) .. ":" .. math.floor(p.Z / size)
	end

	-- Zones : parcours en largeur des marches à l'intérieur d'un même carré
	local zoneOf: { [number]: number } = {}
	local zones: { { number } } = {}
	local ids = {}
	for cell in keep do
		table.insert(ids, cell)
	end
	table.sort(ids)
	for _, cell in ids do
		if not zoneOf[cell] then
			local key = square(cell)
			local zone = { cell }
			local id = #zones + 1
			zones[id] = zone
			zoneOf[cell] = id
			local head = 1
			while head <= #zone do
				local node = zone[head]
				head += 1
				for k, to in out[node] do
					if outKind[node][k] == NavRules.WALK and keep[to] and not zoneOf[to] and square(to) == key then
						zoneOf[to] = id
						table.insert(zone, to)
					end
				end
			end
		end
	end

	-- Petites zones : fondues dans la plus grande zone voisine reliée à pied
	for id, zone in zones do
		if #zone > 0 and #zone < minCells then
			local best, bestSize = nil, 0
			for _, node in zone do
				for k, to in out[node] do
					local other = zoneOf[to]
					if other and other ~= id and outKind[node][k] == NavRules.WALK and #zones[other] > bestSize then
						best, bestSize = other, #zones[other]
					end
				end
			end
			if best then
				for _, node in zone do
					zoneOf[node] = best
					table.insert(zones[best], node)
				end
				zones[id] = {}
			end
		end
	end

	local waypoints: { Waypoint } = {}
	local cellWaypoint: { [number]: number } = {}
	for _, zone in zones do
		if #zone > 0 then
			local sum = Vector3.zero
			for _, node in zone do
				sum += positions[node]
			end
			local center = sum / #zone
			local rep, repDist = zone[1], math.huge
			for _, node in zone do
				local d = (positions[node] - center).Magnitude
				if d < repDist then
					rep, repDist = node, d
				end
			end
			table.insert(waypoints, { cell = rep, cells = zone, position = positions[rep] })
			for _, node in zone do
				cellWaypoint[node] = #waypoints
			end
		end
	end
	return waypoints, cellWaypoint
end

-- Cette méthode permet de relier les points de passage voisins lorsque le plan est construit : arête de A à B si une case
-- de A mène à une case de B (type le plus simple trouvé), sauf par une rampe de surf (#142 : B peut être très loin).
function NavRules.waypointEdges(graph: Graph, cellWaypoint: { [number]: number }): { { [number]: number } }
	local edges: { { [number]: number } } = {}
	for from, targets in graph.out do
		local a = cellWaypoint[from]
		if a then
			for k, to in targets do
				local b = cellWaypoint[to]
				if b and b ~= a and graph.outKind[from][k] ~= NavRules.RAMP then
					local list = edges[a]
					if not list then
						list = {}
						edges[a] = list
					end
					local kind = graph.outKind[from][k]
					if list[b] == nil or kind < list[b] then
						list[b] = kind
					end
				end
			end
		end
	end
	return edges
end

-- Cette méthode permet de mesurer le couvert autour d'un point lorsqu'on le note : part des 8 directions où un mur
-- est à moins de NAV_COVER_DIST (dists : distance au mur par direction, math.huge sans mur).
function NavRules.coverShare(dists: { number }): number
	local hits = 0
	for _, d in dists do
		if d <= BotConfig.NAV_COVER_DIST then
			hits += 1
		end
	end
	return hits / math.max(#dists, 1)
end

-- Cette méthode permet de savoir si un point est dans un couloir lorsqu'on le classe : deux murs opposés (directions
-- i et i + 4 des 8) à moins de NAV_NARROW_WIDTH l'un de l'autre.
function NavRules.isNarrow(dists: { number }): boolean
	for i = 1, 4 do
		local a, b = dists[i], dists[i + 4]
		if a and b and a + b <= BotConfig.NAV_NARROW_WIDTH then
			return true
		end
	end
	return false
end

-- Cette méthode permet de mesurer de combien un point est plus bas que les points voisins (rayon en studs, à
-- l'horizontale) lorsqu'on cherche les fosses ; 0 sans voisin.
function NavRules.depthBelow(position: Vector3, others: { Vector3 }, radius: number): number
	local sum, count = 0, 0
	for _, other in others do
		local dx, dz = other.X - position.X, other.Z - position.Z
		if dx * dx + dz * dz <= radius * radius and other ~= position then
			sum += other.Y
			count += 1
		end
	end
	if count == 0 then
		return 0
	end
	return math.max(0, sum / count - position.Y)
end

export type PointInfo = {
	slopeShare: number, -- part des cases en pente (escalier)
	depth: number, -- profondeur sous les voisins (depthBelow)
	nearRamp: boolean,
	nearLadder: boolean,
	narrow: boolean,
}

-- Cette méthode permet de donner le type d'un point de passage lorsqu'on le note : entrée de rampe, pied ou haut
-- d'échelle, escalier, fosse, couloir, sinon pièce.
function NavRules.classify(info: PointInfo): string
	if info.nearRamp then
		return "rampe"
	elseif info.nearLadder then
		return "echelle"
	elseif info.slopeShare >= 0.5 then
		return "escalier"
	elseif info.depth >= BotConfig.NAV_PIT_DEPTH then
		return "fosse"
	elseif info.narrow then
		return "couloir"
	end
	return "piece"
end

-- Cette méthode permet de calculer la note fixe d'un point lorsque le plan est construit (décision 3 de #133) : vue
-- (points visibles rapportés au maximum de la map, critère principal), hauteur (0 à 1 dans la map), couvert (0 à 1),
-- bonus du type.
function NavRules.fixedScore(view: number, viewMax: number, height: number, cover: number, kind: string): number
	local viewPart = if viewMax > 0 then view / viewMax else 0
	return BotConfig.NAV_SCORE_VIEW * viewPart
		+ BotConfig.NAV_SCORE_HEIGHT * math.clamp(height, 0, 1)
		+ BotConfig.NAV_SCORE_COVER * math.clamp(cover, 0, 1)
		+ (BotConfig.NAV_SCORE_KIND[kind] or 0)
end

-- Cette méthode permet de savoir si un bot a atteint une case lorsqu'il suit son chemin : proche à l'horizontale et
-- à hauteur voisine (foot = sous les pieds du bot).
function NavRules.reached(foot: Vector3, target: Vector3, kind: number?): boolean
	local dx, dz = target.X - foot.X, target.Z - foot.Z
	-- Haut d'une échelle (#595) : atteint seulement les pieds à sa hauteur ; avec la tolérance des marches, un bot
	-- encore sous le rebord, la case du haut collée au mur, arrêtait de grimper et retombait (puits de Radoub)
	local below = if kind == NavRules.LADDER then BotConfig.NAV_LADDER_TOP_DY else BotConfig.NAV_REACH_DY
	return dx * dx + dz * dz <= BotConfig.NAV_REACH_RADIUS * BotConfig.NAV_REACH_RADIUS
		and target.Y - foot.Y <= below
		and foot.Y - target.Y <= BotConfig.NAV_REACH_DY
end

-- Cette méthode permet de donner la distance horizontale d'un point au segment [a, b] lorsqu'on teste un raccourci.
local function distToSegmentXZ(p: Vector3, a: Vector3, b: Vector3): number
	local abx, abz = b.X - a.X, b.Z - a.Z
	local len2 = abx * abx + abz * abz
	local t = if len2 > 1e-9 then math.clamp(((p.X - a.X) * abx + (p.Z - a.Z) * abz) / len2, 0, 1) else 0
	local dx, dz = a.X + abx * t - p.X, a.Z + abz * t - p.Z
	return math.sqrt(dx * dx + dz * dz)
end

-- Cette méthode permet de choisir la case visée lorsqu'un bot suit son chemin : la plus lointaine, à partir de
-- l'index i, qu'on rejoint en ligne droite depuis foot (arêtes de marche seulement, cases sautées proches de la
-- ligne, sans changer de hauteur plus qu'une marche par case). kinds[j] est le type de l'arête qui arrive en j.
function NavRules.lookAhead(foot: Vector3, points: { Vector3 }, kinds: { number }, i: number): number
	local best = i
	local last = math.min(#points, i + BotConfig.NAV_LOOKAHEAD)
	for k = i + 1, last do
		if kinds[k] ~= NavRules.WALK then
			break
		end
		local ok = true
		for j = i, k - 1 do
			if distToSegmentXZ(points[j], foot, points[k]) > BotConfig.NAV_SHORTCUT_TOL then
				ok = false
				break
			end
		end
		if not ok then
			break
		end
		best = k
	end
	return best
end

-- Bunny hop (#151) --------------------------------------------------------------------------------------------------

-- Cette méthode permet de donner la distance horizontale entre deux points lorsqu'on mesure un trajet.
local function flatDist(a: Vector3, b: Vector3): number
	local dx, dz = b.X - a.X, b.Z - a.Z
	return math.sqrt(dx * dx + dz * dz)
end

-- Cette méthode permet de mesurer la largeur de passage de chaque case lorsque le plan est construit : nombre de pas
-- de marche jusqu'à la case de bord la plus proche (bord : moins de 8 voisines rejointes à pied, donc un mur ou un
-- vide à côté), borné à maxSteps. 0 = case de bord.
function NavRules.clearance(graph: Graph, maxSteps: number): { number }
	local out, outKind = graph.out, graph.outKind
	local count = #graph.positions
	local steps = table.create(count, maxSteps)
	local queue = {}
	for id = 1, count do
		local walks = 0
		for k in out[id] do
			if outKind[id][k] == NavRules.WALK then
				walks += 1
			end
		end
		if walks < 8 then
			steps[id] = 0
			table.insert(queue, id)
		end
	end
	local head = 1
	while head <= #queue do
		local node = queue[head]
		head += 1
		local nextSteps = steps[node] + 1
		if nextSteps < maxSteps then
			for k, to in out[node] do
				if outKind[node][k] == NavRules.WALK and steps[to] > nextSteps then
					steps[to] = nextSteps
					table.insert(queue, to)
				end
			end
		end
	end
	return steps
end

-- Cette méthode permet de trouver le bout de la portion de marche devant un bot qui bhoppe lorsqu'il suit son
-- chemin : dernier index atteint par des arêtes de marche (pentes et marches se survolent ; un saut, une échelle ou
-- une descente de rebord se prennent à vitesse de course). kinds[i] doit être une marche.
function NavRules.walkStretchEnd(points: { Vector3 }, kinds: { number }, i: number): number
	local k = i
	while k < #points and kinds[k + 1] == NavRules.WALK do
		k += 1
	end
	return k
end

-- Cette méthode permet de donner le surcoût d'arrivée sur chaque case lorsque le plan est construit : les cases au
-- bord d'un passage (largeur 0 ou 1, NavRules.clearance) coûtent plus, pour que les chemins passent au milieu (plus
-- naturel, et le bot y bhoppe plus vite).
function NavRules.borderCosts(clearance: { number }): { number }
	local costs = table.create(#clearance, 0)
	for id, steps in clearance do
		if steps <= 0 then
			costs[id] = BotConfig.NAV_BORDER_COST
		elseif steps == 1 then
			costs[id] = BotConfig.NAV_BORDER_COST / 2
		end
	end
	return costs
end

-- Boîte orientée d'une zone à éviter (#595) : centre, axes unitaires de la pièce, demi-tailles le long de ces axes
export type AvoidBox = { center: Vector3, x: Vector3, y: Vector3, z: Vector3, half: Vector3 }

-- Cette méthode permet de savoir si un point est dans une des zones à éviter lorsque le plan marque les cases qu'on ne
-- traverse pas (volumes NavAvoid de la map, #595 : sous la coque de Radoub).
function NavRules.insideAny(boxes: { AvoidBox }, p: Vector3): boolean
	for _, box in boxes do
		local d = p - box.center
		if
			math.abs(d:Dot(box.x)) <= box.half.X
			and math.abs(d:Dot(box.y)) <= box.half.Y
			and math.abs(d:Dot(box.z)) <= box.half.Z
		then
			return true
		end
	end
	return false
end

-- Cette méthode permet d'ajouter le surcoût des cases à éviter lorsque le plan est construit (#595) : un chemin ne
-- les traverse que s'il en part (bot tombé dedans), par le plus court ; costs est modifié et renvoyé.
function NavRules.addAvoidCosts(costs: { number }, avoid: { [number]: boolean }): { number }
	for id in avoid do
		costs[id] = (costs[id] or 0) + BotConfig.NAV_AVOID_COST
	end
	return costs
end

-- Cette méthode permet de retirer les cases à éviter des cases gardées lorsque les points de passage sont regroupés
-- (#595) : aucune destination n'y est tirée, mais un bot tombé dedans y trouve encore sa case de départ.
function NavRules.withoutAvoided(keep: { [number]: boolean }, avoid: { [number]: boolean }): { [number]: boolean }
	local result = {}
	for id in keep do
		if not avoid[id] then
			result[id] = true
		end
	end
	return result
end

-- Cette méthode permet d'avancer dans le chemin d'un bot qui bhoppe lorsqu'il le survole : index de la fin du segment
-- le plus proche à l'horizontale (hauteur ignorée, sauf sous le trajet), entre i et last. En l'air, les cases ne
-- sont jamais « atteintes » (pieds trop hauts) : c'est l'avancée le long du chemin qui compte.
function NavRules.advanceAlong(foot: Vector3, points: { Vector3 }, i: number, last: number): number
	if i < 2 then
		return i
	end
	local best, bestDist = i, math.huge
	for j = i, math.min(last, i + BotConfig.BHOP_ADVANCE_WINDOW) do
		local a, b = points[j - 1], points[j]
		if foot.Y >= math.min(a.Y, b.Y) - BotConfig.NAV_REACH_DY then
			local d = distToSegmentXZ(foot, a, b)
			if d < bestDist then
				best, bestDist = j, d
			end
		end
	end
	return best
end

-- Cette méthode permet de mesurer la longueur horizontale du chemin restant de foot jusqu'à l'index last lorsqu'un
-- bot décide de ressauter.
function NavRules.distanceAlong(foot: Vector3, points: { Vector3 }, i: number, last: number): number
	local total, cur = 0, foot
	for j = i, last do
		total += flatDist(cur, points[j])
		cur = points[j]
	end
	return total
end

-- Cette méthode permet de donner le point du chemin situé dist studs devant foot (à l'horizontale, sans dépasser
-- l'index last) lorsqu'un bot qui bhoppe choisit où viser (poursuite).
function NavRules.pointAlong(foot: Vector3, points: { Vector3 }, i: number, last: number, dist: number): Vector3
	local cur = foot
	for j = i, last do
		local p = points[j]
		local seg = flatDist(cur, p)
		if seg >= dist and seg > 1e-6 then
			return cur:Lerp(p, dist / seg)
		end
		dist -= seg
		cur = p
	end
	return points[last]
end

-- Cette méthode permet de donner le rayon du cercle passant par trois points (à l'horizontale) lorsqu'on mesure un
-- virage ; math.huge s'ils sont alignés.
function NavRules.circumradius(a: Vector3, b: Vector3, c: Vector3): number
	local cross = (b.X - a.X) * (c.Z - a.Z) - (b.Z - a.Z) * (c.X - a.X)
	if math.abs(cross) < 1e-6 then
		return math.huge
	end
	return flatDist(a, b) * flatDist(b, c) * flatDist(c, a) / (2 * math.abs(cross))
end

-- Cette méthode permet de donner la vitesse permise par les virages du chemin dans les horizon studs devant foot
-- lorsqu'un bot qui bhoppe règle sa vitesse : à chaque case, rayon du virage mesuré sur BHOP_CURVE_CELLS cases de
-- part et d'autre, agrandi d'une part de la largeur de passage (widths, studs : il coupe le virage), puis vitesse
-- qui tient ce rayon (BotRules.turnSpeed) ; BHOP_NARROW_SPEED au plus sur une case de bord.
function NavRules.cornerSpeed(
	foot: Vector3,
	points: { Vector3 },
	widths: { number },
	i: number,
	last: number,
	horizon: number,
	dt: number
): number
	local span = BotConfig.BHOP_CURVE_CELLS
	local first = math.max(i - span, 1)
	local best = math.huge
	local travelled, cur = 0, foot
	for j = i, last do
		travelled += flatDist(cur, points[j])
		cur = points[j]
		if travelled > horizon then
			break
		end
		local width = widths[j] or 0
		local radius =
			NavRules.circumradius(points[math.max(j - span, first)], points[j], points[math.min(j + span, last)])
		best = math.min(best, BotRules.turnSpeed(radius + width * BotConfig.BHOP_WIDTH_USE, dt))
		if width <= 0 then
			best = math.min(best, BotConfig.BHOP_NARROW_SPEED)
		end
	end
	return best
end

-- Cette méthode permet de savoir s'il faut sauter lorsque le bot court vers un rebord à monter : le rebord (milieu de
-- l'arête) est à moins de la distance parcourue pendant NAV_JUMP_LEAD_TIME, plus son rayon.
function NavRules.shouldJump(distToLedge: number, speed: number): boolean
	return distToLedge <= speed * BotConfig.NAV_JUMP_LEAD_TIME + MovementConfig.CHAR_RADIUS + 0.5
end

-- Cette méthode permet de suivre les progrès d'un bot vers sa cible lorsqu'un tick passe : renvoie le nouveau
-- meilleur écart et le temps passé sans s'en rapprocher d'au moins 0,5 stud.
function NavRules.progress(best: number, stalled: number, dist: number, dt: number): (number, number)
	if dist < best - 0.5 then
		return dist, 0
	end
	return best, stalled + dt
end

-- Plan tel que l'empreinte le lit (NavBuilder.Plan, champs utiles seulement)
export type PlanLike = {
	mapName: string,
	grid: number,
	originX: number,
	originZ: number,
	graph: Graph,
	keep: { [number]: boolean },
	clearance: { number },
	waypoints: { { cell: number, position: Vector3, kind: string, score: number, visible: { number } } },
	ladders: { { bottom: number?, top: number? } },
	rampPaths: { [number]: { duration: number, points: { Vector3 } } },
}

-- Cette méthode permet de résumer un plan de navigation en une empreinte lorsqu'on vérifie que deux constructions de
-- la même map donnent le même plan (#605 : map copiée hors du Workspace) : nombres de cases, d'arêtes et de points,
-- puis somme de contrôle (FNV-1a 32 bits) de tout son contenu (positions au millième de stud).
function NavRules.fingerprint(plan: PlanLike): string
	local hash = 2166136261
	-- Cette méthode permet d'ajouter un morceau du plan à la somme de contrôle lorsqu'on le parcourt.
	local function mix(text: string)
		for i = 1, #text do
			hash = bit32.bxor(hash, string.byte(text, i))
			hash = (bit32.lshift(hash, 24) + hash * 403) % 4294967296
		end
	end
	-- Cette méthode permet d'écrire une position au millième lorsqu'elle entre dans la somme de contrôle.
	local function vec(v: Vector3): string
		return string.format("%.3f,%.3f,%.3f;", v.X, v.Y, v.Z)
	end
	local g = plan.graph
	mix(string.format("%s|%g|%.3f|%.3f|", plan.mapName, plan.grid, plan.originX, plan.originZ))
	local edges = 0
	for id, p in g.positions do
		mix(vec(p))
		mix(if plan.keep[id] then "k" else "-")
		mix(string.format("%g|", plan.clearance[id] or -1))
		for k, to in g.out[id] do
			mix(string.format("%d:%d,", to, g.outKind[id][k]))
			edges += 1
		end
	end
	for _, wp in plan.waypoints do
		mix(string.format("%d|%s|%.4f|", wp.cell, wp.kind, wp.score))
		mix(vec(wp.position))
		mix(table.concat(wp.visible, ",") .. "|")
	end
	for _, ladder in plan.ladders do
		mix(string.format("%s>%s|", tostring(ladder.bottom), tostring(ladder.top)))
	end
	local rampKeys = {}
	for key in plan.rampPaths do
		table.insert(rampKeys, key)
	end
	table.sort(rampKeys)
	for _, key in rampKeys do
		local path = plan.rampPaths[key]
		mix(string.format("%d|%.4f|%d|", key, path.duration, #path.points))
		for _, point in path.points do
			mix(vec(point))
		end
	end
	return string.format(
		"%s : %d cases, %d arêtes, %d points, %d trajets de rampe, empreinte %08x",
		plan.mapName,
		#g.positions,
		edges,
		#plan.waypoints,
		#rampKeys,
		hash
	)
end

return NavRules
