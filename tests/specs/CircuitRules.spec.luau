-- Circuits enregistrés des bots (#696) : rognage et vérification d'un run, écriture et lecture des données, rattachement
-- au plan (cases, doublons), coût, puis effet sur le graphe (cases gardées, chemin) et format des données des maps.
return function(T, Loader)
	local Rules = Loader.new():require("src/shared/CircuitRules")
	local NavRules = Loader.new():require("src/shared/NavRules")
	local RampRules = Loader.new():require("src/shared/RampRules")
	local Config = Loader.new():require("src/shared/BotConfig")
	local Movement = Loader.new():require("src/shared/MovementConfig")

	local G, A, S = RampRules.GROUND, RampRules.AIR, RampRules.SURF
	local dt = Rules.TICK

	-- Cette méthode permet de fabriquer un run de test lorsqu'un cas en a besoin : immobile au départ (idleStart ticks),
	-- puis en mouvement de from à to à speed studs/s (états : sol, surf, air, sol), puis immobile à l'arrivée.
	local function run(from: Vector3, to: Vector3, speed: number, idleStart: number?, idleEnd: number?)
		local samples = {}
		for _ = 1, idleStart or 0 do
			table.insert(samples, { foot = from, state = G })
		end
		local length = (to - from).Magnitude
		local ticks = math.max(1, math.ceil(length / (speed * dt)))
		for i = 0, ticks do
			local f = i / ticks
			local state = if i == 0 or i == ticks then G elseif f < 0.5 then S else A
			table.insert(samples, { foot = from:Lerp(to, f), state = state })
		end
		for _ = 1, idleEnd or 0 do
			table.insert(samples, { foot = to, state = G })
		end
		return samples
	end

	-- Cette méthode permet de construire un graphe de test lorsqu'un cas a besoin de cases et d'arêtes (paires à pied
	-- dans les deux sens).
	local function graph(positions, walks)
		local out, outKind = {}, {}
		for i = 1, #positions do
			out[i], outKind[i] = {}, {}
		end
		for _, e in walks do
			table.insert(out[e[1]], e[2])
			table.insert(outKind[e[1]], NavRules.WALK)
			table.insert(out[e[2]], e[1])
			table.insert(outKind[e[2]], NavRules.WALK)
		end
		return { positions = positions, out = out, outKind = outKind }
	end

	-- Cette méthode permet de lister les cases d'un graphe proches d'un point lorsqu'un cas rattache un circuit.
	local function cellsNear(positions)
		return function(point: Vector3, radius: number)
			local found = {}
			for id, p in positions do
				if Vector3.new(p.X - point.X, 0, p.Z - point.Z).Magnitude <= radius then
					table.insert(found, { id = id, position = p })
				end
			end
			return found
		end
	end

	-- Cette méthode permet de poser des arêtes de circuit dans un graphe de test lorsqu'un cas a rattaché des circuits
	-- (comme NavBuilder) : arête de rampe et coût.
	local function addCircuits(g, attached)
		g.rampCost = g.rampCost or {}
		for _, a in attached do
			local traj = a.trajectory
			table.insert(g.out[traj.entry], traj.exit)
			table.insert(g.outKind[traj.entry], NavRules.RAMP)
			g.rampCost[NavRules.edgeKey(traj.entry, traj.exit)] = a.cost
		end
	end

	T.describe("CircuitRules", function()
		T.it("retire l'attente au sol du début et de la fin, garde le mouvement", function()
			local samples = run(Vector3.zero, Vector3.new(100, 0, 0), 100, 30, 40)
			local trimmed = Rules.trim(samples, dt)
			T.expectEqual(#trimmed, #samples - 30 - 40, "un point immobile gardé à chaque bout")
			T.expectEqual(trimmed[1].foot, Vector3.zero)
			T.expectEqual(trimmed[#trimmed].foot, Vector3.new(100, 0, 0))
			T.expectEqual(#Rules.trim(run(Vector3.zero, Vector3.new(50, 0, 0), 100), dt), 33, "rien à retirer")
		end)

		T.it("accepte un run du sol au sol et refuse les runs impossibles à rejouer, avec la raison", function()
			local good = run(Vector3.zero, Vector3.new(300, 0, 0), 150)
			T.expectEqual(Rules.check(good, dt), true)

			local _, why = Rules.check({ { foot = Vector3.zero, state = G } }, dt)
			T.expectEqual(string.find(why, "vide") ~= nil, true, why)

			local short = run(Vector3.zero, Vector3.new(10, 0, 0), 100)
			_, why = Rules.check(short, dt)
			T.expectEqual(string.find(why, "court") ~= nil, true, why)

			local airborne = table.clone(good)
			airborne[1] = { foot = airborne[1].foot, state = A }
			_, why = Rules.check(airborne, dt)
			T.expectEqual(string.find(why, "départ en l'air") ~= nil, true, why)

			local landing = table.clone(good)
			landing[#landing] = { foot = landing[#landing].foot, state = S }
			_, why = Rules.check(landing, dt)
			T.expectEqual(string.find(why, "arrivée en l'air") ~= nil, true, why)

			-- Mort puis réapparition au milieu du run : saut de position
			local respawn = table.clone(good)
			respawn[20] = { foot = Vector3.new(0, 200, 0), state = A }
			_, why = Rules.check(respawn, dt)
			T.expectEqual(string.find(why, "saut de position") ~= nil, true, why)

			local long = run(Vector3.zero, Vector3.new(30, 0, 0), 30 / (Config.CIRCUIT_MAX_TIME + 1))
			_, why = Rules.check(long, dt)
			T.expectEqual(string.find(why, "long") ~= nil, true, why)
		end)

		T.it("écrit puis relit un run au centième, par rapport au pivot de la map, qui peut avoir bougé", function()
			local samples = run(Vector3.new(10.123, 230.5, 3612.987), Vector3.new(-80.5, 200, 3700), 150)
			local text = Rules.encode(samples, Vector3.new(0, 0, 3600))
			for line in string.gmatch(text, "[^\n]+") do
				T.expectEqual(#line <= 110, true, "ligne de moins de 110 caractères")
			end
			-- Map décalée de 100 en X depuis l'enregistrement : les points suivent
			local back = Rules.decode(text, Vector3.new(100, 0, 3600))
			T.expectEqual(#back, #samples)
			for i, s in samples do
				local expected = s.foot + Vector3.new(100, 0, 0)
				T.expectEqual((back[i].foot - expected).Magnitude < 0.01, true, "point " .. i)
				T.expectEqual(back[i].state, s.state)
			end
			-- L'entrée prête à recopier se relit comme une table Luau
			local entry = Rules.entryText("spawn-tour", text)
			local chunk = (require :: any)("@lune/luau").load("return {\n" .. entry .. "\n}")
			local list = chunk()
			T.expectEqual(list[1].name, "spawn-tour")
			T.expectEqual(#Rules.decode(list[1].data, Vector3.new(0, 0, 3600)), #samples)
		end)

		T.it("charge les circuits d'une map et écarte les entrées invalides ou en double", function()
			local origin = Vector3.zero
			local good = Rules.encode(run(Vector3.zero, Vector3.new(200, 0, 0), 150), origin)
			local bad = Rules.encode(run(Vector3.zero, Vector3.new(5, 0, 0), 150), origin)
			local circuits, refused = Rules.load({
				{ name = "a", data = good },
				{ name = "b", data = bad },
				{ name = "a", data = good },
				{ name = "c" } :: any,
			}, origin)
			T.expectEqual(#circuits, 1)
			T.expectEqual(circuits[1].name, "a")
			T.expectEqual(#refused, 3)
			T.expectEqual(refused[2].reason, "nom en double")
		end)

		T.it("rattache un bout à la case la plus proche, à portée et à hauteur voisine", function()
			local cells = {
				{ id = 1, position = Vector3.new(4, 0, 0) },
				{ id = 2, position = Vector3.new(2, 0, 1) },
				{ id = 3, position = Vector3.new(0, 10, 0) }, -- au-dessus : trop haut
				{ id = 4, position = Vector3.new(Config.CIRCUIT_END_RADIUS + 1, 0, 0) }, -- trop loin
			}
			T.expectEqual(Rules.pickEnd(Vector3.zero, cells), 2)
			T.expectEqual(
				Rules.pickEnd(Vector3.zero, cells, function(id)
					return id ~= 2
				end),
				1,
				"filtre (case gardée)"
			)
			T.expectEqual(Rules.pickEnd(Vector3.new(0, 10 + Config.CIRCUIT_END_DY + 1, 0), cells), nil)
		end)

		T.it("fait du circuit une arête de rampe : trajet rejoué, durée, coût au moins sa longueur", function()
			local samples = run(Vector3.zero, Vector3.new(300, 0, 0), 150)
			local traj = Rules.toTrajectory({ name = "x", samples = samples }, 1, 2)
			T.expectEqual(traj.circuit, "x")
			T.expectEqual(traj.dt, dt)
			T.expectEqual(math.abs(traj.duration - (#samples - 1) * dt) < 1e-9, true)
			T.expectEqual(math.abs(traj.peakSpeed - 150) < 1, true, tostring(traj.peakSpeed))
			-- Rejoué par RampRules.sample comme une rampe
			local foot = RampRules.sample(traj, traj.duration / 2)
			T.expectEqual(math.abs(foot.X - 150) < 1, true)
			-- Coût : sa durée en studs de course, au moins sa longueur (l'A* ne le sous-estime pas)
			T.expectEqual(Rules.cost(2, 300), 300 + Config.CIRCUIT_COST_EXTRA)
			T.expectEqual(Rules.cost(30, 300), 30 * Movement.RUN_SPEED + Config.CIRCUIT_COST_EXTRA)
		end)

		T.it(
			"rattache les circuits au plan, garde le plus court entre deux mêmes cases, écarte les bouts hors plan",
			function()
				local positions = { Vector3.zero, Vector3.new(4, 0, 0), Vector3.new(400, 50, 0) }
				local near = cellsNear(positions)
				local circuits = {
					{ name = "lent", samples = run(Vector3.new(0.5, 0, 0), Vector3.new(400, 50, 1), 100) },
					{ name = "rapide", samples = run(Vector3.new(0.5, 0, 0), Vector3.new(400, 50, 1), 200) },
					{ name = "dans-le-vide", samples = run(Vector3.new(0.5, 0, 0), Vector3.new(200, 0, 0), 200) },
					{ name = "sur-place", samples = run(Vector3.new(0.5, 0, 0), Vector3.new(0.5, 0, 0.5), 200) },
				}
				local attached, refused = Rules.attach(circuits, positions, near)
				T.expectEqual(#attached, 1)
				T.expectEqual(attached[1].trajectory.circuit, "rapide")
				T.expectEqual(attached[1].trajectory.entry, 1)
				T.expectEqual(attached[1].trajectory.exit, 3)
				local reasons = {}
				for _, r in refused do
					reasons[r.name] = r.reason
				end
				T.expectEqual(reasons["lent"], "même trajet qu'un circuit plus court")
				T.expectEqual(string.find(reasons["dans-le-vide"], "arrivée") ~= nil, true)
				T.expectEqual(reasons["sur-place"], "départ et arrivée sur la même case")
			end
		)

		T.it(
			"rend gardée une plateforme qu'on rejoint et quitte par des circuits, et le chemin les emprunte",
			function()
				-- Salle d'apparition (1-2-3, à pied) et plateforme isolée (4-5, à pied), sans autre lien
				local positions = {
					Vector3.new(0, 0, 0),
					Vector3.new(4, 0, 0),
					Vector3.new(8, 0, 0),
					Vector3.new(300, 80, 0),
					Vector3.new(304, 80, 0),
				}
				local near = cellsNear(positions)
				local g = graph(positions, { { 1, 2 }, { 2, 3 }, { 4, 5 } })
				T.expectEqual(NavRules.stronglyConnected(g, 1)[4], nil, "plateforme écartée sans circuit")

				-- Aller seul : joignable mais sans retour, toujours écartée
				local go = { name = "aller", samples = run(Vector3.new(8, 0, 0), Vector3.new(300, 80, 0), 150) }
				local attached = Rules.attach({ go }, positions, near)
				addCircuits(g, attached)
				T.expectEqual(NavRules.stronglyConnected(g, 1)[4], nil, "aller sans retour")

				-- Retour par un autre circuit : la plateforme entre dans les cases gardées
				local back = { name = "retour", samples = run(Vector3.new(304, 80, 0), Vector3.new(0, 0, 0), 150) }
				addCircuits(g, (Rules.attach({ back }, positions, near)))
				local keep = NavRules.stronglyConnected(g, 1)
				T.expectEqual(keep[4] and keep[5], true, "plateforme gardée")

				-- Chemin de la salle à la plateforme : par l'arête du circuit
				local path = NavRules.findPath(g, 1, 5, nil, Config.NAV_PATH_WEIGHT)
				T.expectEqual(path ~= nil, true)
				T.expectEqual(table.find(path, 3) ~= nil and table.find(path, 4) ~= nil, true, "3 → 4 par le circuit")
			end
		)

		T.it("liste les plateformes écartées, les plus grandes d'abord, avec leur lien aux cases gardées", function()
			-- Gardées : 1-2 ; plateforme A (3-4-5) où l'on descend sans revenir ; plateforme B (6-7) isolée ; case 8 seule
			local positions = {
				Vector3.new(0, 50, 0),
				Vector3.new(4, 50, 0),
				Vector3.new(0, 0, 0),
				Vector3.new(4, 0, 0),
				Vector3.new(8, 0, 0),
				Vector3.new(100, 80, 0),
				Vector3.new(104, 80, 0),
				Vector3.new(200, 0, 0),
			}
			local g = graph(positions, { { 1, 2 }, { 3, 4 }, { 4, 5 }, { 6, 7 } })
			table.insert(g.out[2], 3)
			table.insert(g.outKind[2], NavRules.DROP)
			local keep = NavRules.stronglyConnected(g, 1)
			local islands = NavRules.islands(g, keep, 2)
			T.expectEqual(#islands, 2, "case seule sous le minimum")
			T.expectEqual(islands[1].cells, 3)
			T.expectEqual(islands[1].fromKept, true, "on y descend")
			T.expectEqual(islands[1].toKept, false, "sans retour")
			T.expectEqual(islands[1].center, Vector3.new(4, 0, 0))
			T.expectEqual(islands[2].cells, 2)
			T.expectEqual(islands[2].fromKept or islands[2].toKept, false, "isolée")
			T.expectEqual(islands[2].minY, 80)
		end)

		T.it("découpe le graphe en composantes fortement connexes", function()
			-- 1 ⇄ 2 → 3 ⇄ 4, 5 seule (arrivée d'une descente depuis 4)
			local positions = {}
			for i = 1, 5 do
				positions[i] = Vector3.new(i * 4, 0, 0)
			end
			local g = graph(positions, { { 1, 2 }, { 3, 4 } })
			table.insert(g.out[2], 3)
			table.insert(g.outKind[2], NavRules.DROP)
			table.insert(g.out[4], 5)
			table.insert(g.outKind[4], NavRules.DROP)
			local comp, count = NavRules.components(g)
			T.expectEqual(count, 3)
			T.expectEqual(comp[1], comp[2])
			T.expectEqual(comp[3], comp[4])
			T.expectEqual(comp[1] ~= comp[3] and comp[3] ~= comp[5] and comp[1] ~= comp[5], true)
		end)

		T.it("les données de circuits de chaque map se chargent sans entrée écartée", function()
			for _, mapName in { "Ski2" } do
				local data = Loader.new():require("src/server/bots/circuits/" .. mapName)
				T.expectEqual(type(data.circuits), "table", mapName)
				local _, refused = Rules.load(data.circuits, Vector3.zero)
				for _, r in refused do
					T.expectEqual(r.reason, "", string.format("%s : circuit %s", mapName, r.name))
				end
			end
		end)
	end)
end
