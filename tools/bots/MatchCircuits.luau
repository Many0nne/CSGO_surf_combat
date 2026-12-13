-- Découpage de parties enregistrées (F8, #582, MatchRecordRules) en circuits des bots (#696), hors Studio, testé
-- (tests/specs/MatchCircuits.spec.luau). Entrées : la piste de caméra du joueur qui enregistre (racine à ~30 Hz, horloge
-- serveur) et le plan réduit de la map exporté de Studio (NavDebugQuery "export" : cases, composantes fortement
-- connexes, arêtes entre composantes). Étapes :
-- 1. pieds = racine − hauteur racine-pieds (mesurée sur les relevés posés sur une case) ; trous de la piste (mort,
--    réapparition, hors partie) : la piste est coupée en tronçons continus, rééchantillonnés au tick des bots (64 Hz) ;
-- 2. contact : pieds sur une case du plan (à l'horizontale et à la hauteur près) ; état sol / air / surf (accélération
--    verticale : chute libre = air, chute freinée = surf) ;
-- 3. séjours : contacts successifs sur une même composante (sauts de bhop compris) ; un circuit va du dernier contact
--    d'un séjour au contact le plus lent du séjour suivant, sur une autre composante ;
-- 4. sélection en chaîne : un circuit est gardé s'il part d'une composante que les bots atteignent (gardée,
--    d'apparition, ou rejointe par les arêtes du plan et les circuits déjà gardés), au plus PER_PAIR par paire.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RampRules = require(ReplicatedStorage.Shared.RampRules)

local MatchCircuits = {}

MatchCircuits.MAX_GAP = 0.15 -- s : trou de la piste au-delà duquel elle est coupée
MatchCircuits.CONTACT_FLAT = 3 -- studs : case cherchée à moins de tant à l'horizontale des pieds
MatchCircuits.CONTACT_BELOW = 0.4 -- studs : pieds au plus tant sous la case (interpolation d'un atterrissage)
MatchCircuits.CONTACT_ABOVE = 0.8 -- studs : et au plus tant au-dessus
MatchCircuits.PER_PAIR = 2 -- circuits gardés au plus par paire de composantes (les plus courts)
-- Bout de circuit : seulement une case d'une plateforme (5 de ses 8 colonnes voisines au moins ont une case à moins de
-- LANDING_DY en hauteur : bord ou coin admis, crête en ligne écartée)
-- d'une composante d'au moins MIN_COMP_CELLS cases. Une case de crête de rail effleurée en surfant n'est pas une
-- plateforme : un bot posé là à faible vitesse glisse et tombe (mesuré à l'étape 3 de #696).
MatchCircuits.MIN_COMP_CELLS = 20
MatchCircuits.LANDING_NEIGHBOURS = 5
MatchCircuits.LANDING_DY = 1.2
MatchCircuits.AIR_ACCEL = -70 -- studs/s² : accélération verticale sous laquelle on est en chute libre (gravité −96)
MatchCircuits.SURF_ACCEL = -12 -- studs/s² : au-dessus, ni chute ni glissade (boost, ascenseur, plané) : air

export type Plan = {
	positions: { Vector3 },
	comp: { number },
	keep: { [number]: boolean },
	keptComp: number,
	comps: number,
	edges: { { number } }, -- arêtes entre composantes { a, b }
	origin: Vector3,
	columns: { [number]: { number } },
	compSize: { [number]: number }, -- cases par composante
}

-- Cette méthode permet de donner la clé de colonne d'un point lorsqu'on range ou cherche les cases du plan exporté.
local function columnKey(x: number, z: number): number
	return math.floor(x / 4) * 100000 + math.floor(z / 4)
end

-- Cette méthode permet de lire le plan réduit exporté de Studio (NavDebugQuery "export") lorsque l'outil démarre.
function MatchCircuits.parsePlan(text: string): Plan
	local plan: Plan = {
		positions = {},
		comp = {},
		keep = {},
		keptComp = 0,
		comps = 0,
		edges = {},
		origin = Vector3.zero,
		columns = {},
		compSize = {},
	}
	for line in string.gmatch(text, "[^\n]+") do
		local kind = string.sub(line, 1, 2)
		if kind == "c " then
			local x, y, z, c, k = string.match(line, "^c (%S+) (%S+) (%S+) (%d+) (%d)")
			local p = Vector3.new(tonumber(x) :: number, tonumber(y) :: number, tonumber(z) :: number)
			local id = #plan.positions + 1
			plan.positions[id] = p
			plan.comp[id] = tonumber(c) :: number
			plan.compSize[plan.comp[id]] = (plan.compSize[plan.comp[id]] or 0) + 1
			if k == "1" then
				plan.keep[id] = true
			end
			local key = columnKey(p.X, p.Z)
			local list = plan.columns[key]
			if not list then
				list = {}
				plan.columns[key] = list
			end
			table.insert(list, id)
		elseif kind == "e " then
			local a, b = string.match(line, "^e (%d+) (%d+)")
			table.insert(plan.edges, { tonumber(a) :: number, tonumber(b) :: number })
		elseif string.sub(line, 1, 5) == "plan " then
			local comps, kept, ox, oy, oz = string.match(line, "comps (%d+) kept (%d+) origin (%S+) (%S+) (%S+)")
			plan.comps = tonumber(comps) or 0
			plan.keptComp = tonumber(kept) or 0
			plan.origin = Vector3.new(tonumber(ox) or 0, tonumber(oy) or 0, tonumber(oz) or 0)
		end
	end
	return plan
end

-- Cette méthode permet de trouver la case du plan sous des pieds lorsqu'on cherche un contact : la plus proche à
-- l'horizontale (CONTACT_FLAT), pieds entre CONTACT_BELOW sous elle et CONTACT_ABOVE au-dessus (ou les marges données).
function MatchCircuits.cellUnder(plan: Plan, foot: Vector3, below: number?, above: number?): number?
	local lo, hi = below or MatchCircuits.CONTACT_BELOW, above or MatchCircuits.CONTACT_ABOVE
	local best, bestDist = nil, math.huge
	local cx, cz = math.floor(foot.X / 4), math.floor(foot.Z / 4)
	for dx = -1, 1 do
		for dz = -1, 1 do
			local list = plan.columns[(cx + dx) * 100000 + cz + dz]
			if list then
				for _, id in list do
					local p = plan.positions[id]
					local dy = foot.Y - p.Y
					local flat = Vector3.new(p.X - foot.X, 0, p.Z - foot.Z).Magnitude
					if dy >= -lo and dy <= hi and flat <= MatchCircuits.CONTACT_FLAT and flat < bestDist then
						best, bestDist = id, flat
					end
				end
			end
		end
	end
	return best
end

-- Cette méthode permet de savoir si une case peut être le bout d'un circuit lorsqu'on cherche les contacts posés : case
-- intérieure (LANDING_NEIGHBOURS colonnes voisines à sa hauteur) d'une composante d'au moins MIN_COMP_CELLS cases.
function MatchCircuits.isLanding(plan: Plan, cell: number): boolean
	if (plan.compSize[plan.comp[cell]] or 0) < MatchCircuits.MIN_COMP_CELLS then
		return false
	end
	local p = plan.positions[cell]
	local cx, cz = math.floor(p.X / 4), math.floor(p.Z / 4)
	local count = 0
	for dx = -1, 1 do
		for dz = -1, 1 do
			local list = if dx ~= 0 or dz ~= 0 then plan.columns[(cx + dx) * 100000 + cz + dz] else nil
			if list then
				for _, id in list do
					if math.abs(plan.positions[id].Y - p.Y) <= MatchCircuits.LANDING_DY then
						count += 1
						break
					end
				end
			end
		end
	end
	return count >= MatchCircuits.LANDING_NEIGHBOURS
end

-- Cette méthode permet de mesurer la hauteur racine-pieds du joueur lorsqu'on lit une partie : médiane des écarts
-- racine − case pour les relevés à 4 à 5,5 studs au-dessus d'une case (joueur posé), nil sans relevé posé.
function MatchCircuits.rootHeight(plan: Plan, roots: { Vector3 }): number?
	local gaps = {}
	for _, root in roots do
		local cell = MatchCircuits.cellUnder(plan, root - Vector3.new(0, 4.75, 0), 0.75, 0.75)
		if cell then
			table.insert(gaps, root.Y - plan.positions[cell].Y)
		end
	end
	if #gaps == 0 then
		return nil
	end
	table.sort(gaps)
	return gaps[(#gaps + 1) // 2]
end

-- Tronçon continu de la piste, rééchantillonné : instant du premier point, pieds tous les dt, état de chaque point
export type Stretch = { t0: number, feet: { Vector3 }, states: { number } }

-- Cette méthode permet de donner l'état (air ou surf) de chaque relevé brut d'après l'accélération verticale lorsqu'on
-- rééchantillonne une piste : chute libre = air, chute freinée (glissade sur une rampe) = surf, le reste = air.
local function rawStates(t: { number }, y: { number }, first: number, last: number): { number }
	local states = {}
	for i = first, last do
		local a, b = math.max(first, i - 2), math.min(last, i + 2)
		local state = RampRules.AIR
		if b - a >= 2 then
			local m = (a + b) // 2
			local d1 = (y[m] - y[a]) / math.max(t[m] - t[a], 1e-3)
			local d2 = (y[b] - y[m]) / math.max(t[b] - t[m], 1e-3)
			local accel = (d2 - d1) / math.max((t[b] - t[a]) / 2, 1e-3)
			if accel > MatchCircuits.AIR_ACCEL and accel < MatchCircuits.SURF_ACCEL then
				state = RampRules.SURF
			end
		end
		states[i] = state
	end
	return states
end

-- Cette méthode permet de couper la piste de caméra en tronçons continus et de les rééchantillonner au pas dt lorsqu'on
-- lit une partie : pieds = racine − rootHeight ; coupure aux trous de plus de MAX_GAP et aux morts (deaths : instants).
-- L'état sol est posé ensuite (contacts), ici air ou surf.
function MatchCircuits.stretches(
	t: { number },
	x: { number },
	y: { number },
	z: { number },
	rootHeight: number,
	dt: number,
	deaths: { number }
): { Stretch }
	local result = {}
	local n = #t
	local first = 1
	-- Cette méthode permet de savoir si une mort tombe entre deux relevés lorsqu'on cherche les coupures.
	local function deathBetween(a: number, b: number): boolean
		for _, d in deaths do
			if d >= a and d <= b then
				return true
			end
		end
		return false
	end
	for i = 1, n do
		local cut = i == n or t[i + 1] - t[i] > MatchCircuits.MAX_GAP or deathBetween(t[i], t[i + 1])
		if cut then
			local last = i
			if t[last] - t[first] >= dt then
				local raw = rawStates(t, y, first, last)
				local feet, states = {}, {}
				local k = first
				local time = t[first]
				while time <= t[last] do
					while k < last and t[k + 1] < time do
						k += 1
					end
					local nextK = math.min(k + 1, last)
					local span = t[nextK] - t[k]
					local f = if span > 0 then math.clamp((time - t[k]) / span, 0, 1) else 0
					table.insert(
						feet,
						Vector3.new(
							x[k] + (x[nextK] - x[k]) * f,
							y[k] + (y[nextK] - y[k]) * f - rootHeight,
							z[k] + (z[nextK] - z[k]) * f
						)
					)
					table.insert(states, if f < 0.5 then raw[k] else raw[nextK])
					time += dt
				end
				table.insert(result, { t0 = t[first], feet = feet, states = states })
			end
			first = i + 1
		end
	end
	return result
end

-- Circuit candidat : tronçon de from à to (indices dans stretch.feet), case et composante aux deux bouts
export type Candidate = {
	stretch: Stretch,
	from: number,
	to: number,
	entry: number,
	exit: number,
	fromComp: number,
	toComp: number,
	t: number, -- instant du départ (s depuis le début de la partie)
}

-- Cette méthode permet de trouver les circuits candidats d'un tronçon lorsqu'on découpe une partie : contacts posés
-- (état sol), séjours par composante, puis un candidat par passage d'un séjour au suivant (du dernier contact du premier
-- au contact le plus lent du second, pour rendre la main au bot à faible vitesse).
function MatchCircuits.candidates(plan: Plan, stretch: Stretch, dt: number): { Candidate }
	local feet, states = stretch.feet, stretch.states
	local contact: { [number]: number } = {}
	for i, foot in feet do
		local cell = MatchCircuits.cellUnder(plan, foot)
		if cell then
			states[i] = RampRules.GROUND
			if MatchCircuits.isLanding(plan, cell) then
				contact[i] = cell
			end
		end
	end
	-- Cette méthode permet de donner la vitesse horizontale au point i lorsqu'on choisit l'arrivée d'un circuit.
	local function speedAt(i: number): number
		local a, b = feet[math.max(1, i - 1)], feet[math.min(#feet, i + 1)]
		local steps = math.min(#feet, i + 1) - math.max(1, i - 1)
		return if steps > 0 then Vector3.new(b.X - a.X, 0, b.Z - a.Z).Magnitude / (steps * dt) else 0
	end
	local stays = {}
	for i = 1, #feet do
		local cell = contact[i]
		if cell then
			local comp = plan.comp[cell]
			local stay = stays[#stays]
			if stay and stay.comp == comp then
				stay.last = i
				if speedAt(i) < stay.slowSpeed then
					stay.slow, stay.slowSpeed = i, speedAt(i)
				end
			else
				table.insert(stays, { comp = comp, first = i, last = i, slow = i, slowSpeed = speedAt(i) })
			end
		end
	end
	local result = {}
	for k = 2, #stays do
		local a, b = stays[k - 1], stays[k]
		table.insert(result, {
			stretch = stretch,
			from = a.last,
			to = b.slow,
			entry = contact[a.last],
			exit = contact[b.slow],
			fromComp = a.comp,
			toComp = b.comp,
			t = stretch.t0 + (a.last - 1) * dt,
		})
	end
	return result
end

-- Cette méthode permet de lister les composantes atteintes depuis des composantes de départ lorsqu'on enchaîne les
-- circuits : arêtes du plan et arêtes en plus (extra), dans le sens donné (reverse : composantes qui rejoignent).
function MatchCircuits.reach(
	plan: Plan,
	starts: { [number]: boolean },
	extra: { { number } },
	reverse: boolean?
): { [number]: boolean }
	local adj: { [number]: { number } } = {}
	-- Cette méthode permet d'ajouter une arête à la liste d'adjacence lorsqu'on la construit.
	local function add(a: number, b: number)
		if reverse then
			a, b = b, a
		end
		local list = adj[a]
		if not list then
			list = {}
			adj[a] = list
		end
		table.insert(list, b)
	end
	for _, e in plan.edges do
		add(e[1], e[2])
	end
	for _, e in extra do
		add(e[1], e[2])
	end
	local seen, stack = {}, {}
	for c in starts do
		seen[c] = true
		table.insert(stack, c)
	end
	while #stack > 0 do
		local c = table.remove(stack) :: number
		local list = adj[c]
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

-- Cette méthode permet de garder les circuits utilisables en les enchaînant lorsqu'on a tous les candidats : départ sur
-- une composante atteinte par les bots (starts, puis arrivées des circuits gardés), au plus PER_PAIR par paire de
-- composantes (les plus courts d'abord). Renvoie les gardés et les écartés (raison).
function MatchCircuits.select(
	plan: Plan,
	candidates: { Candidate },
	starts: { [number]: boolean }
): ({ Candidate }, { { candidate: Candidate, reason: string } })
	local sorted = table.clone(candidates)
	table.sort(sorted, function(a, b)
		return (a.to - a.from) < (b.to - b.from)
	end)
	local kept, extra = {}, {}
	local perPair: { [number]: number } = {}
	local taken: { [Candidate]: boolean } = {}
	local reached = MatchCircuits.reach(plan, starts, extra)
	local changed = true
	while changed do
		changed = false
		for _, c in sorted do
			local pair = c.fromComp * 100000 + c.toComp
			if not taken[c] and reached[c.fromComp] and (perPair[pair] or 0) < MatchCircuits.PER_PAIR then
				taken[c] = true
				perPair[pair] = (perPair[pair] or 0) + 1
				table.insert(kept, c)
				table.insert(extra, { c.fromComp, c.toComp })
				reached = MatchCircuits.reach(plan, starts, extra)
				changed = true
			end
		end
	end
	local refused = {}
	for _, c in sorted do
		if not taken[c] then
			local pair = c.fromComp * 100000 + c.toComp
			local reason = if (perPair[pair] or 0) >= MatchCircuits.PER_PAIR
				then "trajet déjà couvert par des circuits plus courts"
				else "départ sur une plateforme que les bots n'atteignent pas"
			table.insert(refused, { candidate = c, reason = reason })
		end
	end
	table.sort(kept, function(a, b)
		return a.t < b.t
	end)
	return kept, refused
end

-- Cette méthode permet de donner les composantes gardées par le plan lorsqu'on ajoute des arêtes de circuit, comme
-- NavRules.mainComponent : la plus grande (en cases, sizes) des composantes fortement connexes atteintes depuis la
-- composante de l'apparition (plan.keptComp, celle du plan exporté sans circuit), à égalité celle de l'apparition.
function MatchCircuits.keptComps(plan: Plan, extra: { { number } }, sizes: { [number]: number }): { [number]: boolean }
	-- Cette méthode permet de donner la composante fortement connexe (en composantes du plan) qui contient c.
	local function scc(c: number): { [number]: boolean }
		local seed = { [c] = true }
		local forward = MatchCircuits.reach(plan, seed, extra)
		local backward = MatchCircuits.reach(plan, seed, extra, true)
		local both = {}
		for x in forward do
			if backward[x] then
				both[x] = true
			end
		end
		return both
	end
	-- Cette méthode permet de compter les cases d'un groupe de composantes lorsqu'on compare deux candidates.
	local function cells(set: { [number]: boolean }): number
		local n = 0
		for c in set do
			n += sizes[c] or 0
		end
		return n
	end
	local best = scc(plan.keptComp)
	local bestCells = cells(best)
	for c in MatchCircuits.reach(plan, { [plan.keptComp] = true }, extra) do
		if not best[c] then
			local group = scc(c)
			local n = cells(group)
			if n > bestCells then
				best, bestCells = group, n
			end
		end
	end
	return best
end

return MatchCircuits
