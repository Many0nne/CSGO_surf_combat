-- Circuits tirés des parties enregistrées (#696, tools/bots/MatchCircuits) : lecture du plan exporté, contact avec
-- les cases, tronçons continus, découpage en circuits, enchaînement, composante gardée ; et la règle du plan
-- NavRules.mainComponent (plus grande composante atteinte depuis l'apparition).
return function(T, Loader)
	local loader = Loader.new()
	local M = loader:require("tools/bots/MatchCircuits")
	local NavRules = loader:require("src/shared/NavRules")
	local RampRules = loader:require("src/shared/RampRules")

	-- Plan de test : composante 1 (apparition, Y 0, x 0 à 8), 2 (plateforme Y 50, x 100 à 108), 3 (Y 20, x 200 à 208),
	-- arête du plan 2 → 3 (descente)
	local PLAN = table.concat({
		"plan Test cells 9 comps 3 kept 1 origin 0 0 0",
		"c 2 0 2 1 1",
		"c 6 0 2 1 1",
		"c 10 0 2 1 1",
		"c 102 50 2 2 0",
		"c 106 50 2 2 0",
		"c 110 50 2 2 0",
		"c 202 20 2 3 0",
		"c 206 20 2 3 0",
		"c 210 20 2 3 0",
		"e 2 3",
		"end",
	}, "\n")

	T.describe("MatchCircuits", function()
		T.it("lit le plan exporté et trouve la case sous des pieds posés", function()
			local plan = M.parsePlan(PLAN)
			T.expectEqual(#plan.positions, 9)
			T.expectEqual(plan.keptComp, 1)
			T.expectEqual(plan.comps, 3)
			T.expectEqual(#plan.edges, 1)
			T.expectEqual(plan.keep[1], true)
			T.expectEqual(M.cellUnder(plan, Vector3.new(6.5, 0.3, 2)), 2)
			T.expectEqual(M.cellUnder(plan, Vector3.new(6.5, 3, 2)), nil, "en l'air")
			T.expectEqual(M.cellUnder(plan, Vector3.new(6.5, -2, 2)), nil, "sous le sol")
			-- Hauteur racine-pieds : médiane des relevés posés
			local roots =
				{ Vector3.new(2, 4.76, 2), Vector3.new(6, 4.74, 2), Vector3.new(10, 4.8, 2), Vector3.new(50, 30, 2) }
			T.expectEqual(math.abs(M.rootHeight(plan, roots) - 4.76) < 1e-6, true)
		end)

		T.it("coupe la piste aux trous et aux morts, rééchantillonne au pas demandé", function()
			local t, x, y, z = {}, {}, {}, {}
			-- 0 à 1 s à 30 Hz, trou de 2 s, puis 3 à 4 s ; une mort à 3,5 s
			for i = 0, 30 do
				table.insert(t, i / 30)
			end
			for i = 0, 30 do
				table.insert(t, 3 + i / 30)
			end
			for i, time in t do
				x[i], y[i], z[i] = time * 10, 5, 0
			end
			local parts = M.stretches(t, x, y, z, 5, 1 / 64, { 3.5 })
			T.expectEqual(#parts, 3, "trou puis mort")
			T.expectEqual(#parts[1].feet, 65, "1 s à 64 Hz")
			T.expectEqual(parts[1].feet[1], Vector3.new(0, 0, 0))
			T.expectEqual(math.abs(parts[1].feet[33].X - 5) < 1e-6, true, "interpolé")
		end)

		T.it("découpe en circuits d'un séjour à l'autre, du dernier contact au contact le plus lent", function()
			local plan = M.parsePlan(PLAN)
			local dt = 1 / 64
			local feet, states = {}, {}
			-- Bhop sur l'apparition (sol, air, sol), vol jusqu'à la plateforme 2, freinage dessus
			local function add(p)
				table.insert(feet, p)
				table.insert(states, RampRules.AIR)
			end
			add(Vector3.new(2, 0, 2))
			add(Vector3.new(4, 2, 2))
			add(Vector3.new(6, 0, 2)) -- dernier contact sur 1 (indice 3)
			for i = 1, 20 do
				add(Vector3.new(6 + i * 4.8, 30, 2))
			end
			add(Vector3.new(102, 50, 2)) -- arrivée rapide
			add(Vector3.new(104, 50, 2))
			add(Vector3.new(104.5, 50, 2)) -- plus lent
			add(Vector3.new(105, 50, 2))
			-- Plan de test en rangées de 3 cases : bouts acceptés sans le contrôle de case intérieure (testé à part)
			local minCells, neighbours = M.MIN_COMP_CELLS, M.LANDING_NEIGHBOURS
			M.MIN_COMP_CELLS, M.LANDING_NEIGHBOURS = 1, 0
			local list = M.candidates(plan, { t0 = 10, feet = feet, states = states }, dt)
			M.MIN_COMP_CELLS, M.LANDING_NEIGHBOURS = minCells, neighbours
			T.expectEqual(#list, 1)
			local c = list[1]
			T.expectEqual(c.fromComp, 1)
			T.expectEqual(c.toComp, 2)
			T.expectEqual(c.from, 3)
			T.expectEqual(c.to >= #feet - 2, true, "contact le plus lent de la plateforme")
			T.expectEqual(states[3], RampRules.GROUND, "contact = sol")
			T.expectEqual(math.abs(c.t - (10 + 2 * dt)) < 1e-9, true)
		end)

		T.it("n'accepte comme bout de circuit qu'une case intérieure d'une vraie plateforme", function()
			-- Plateforme de 5 × 5 cases (Y 10, composante 1) et une crête de 3 cases (Y 50, composante 2)
			local lines = { "plan Test cells 28 comps 2 kept 1 origin 0 0 0" }
			for ix = 0, 4 do
				for iz = 0, 4 do
					table.insert(lines, string.format("c %d 10 %d 1 1", ix * 4 + 2, iz * 4 + 2))
				end
			end
			for ix = 0, 2 do
				table.insert(lines, string.format("c %d 50 102 2 0", ix * 4 + 2))
			end
			local plan = M.parsePlan(table.concat(lines, "\n"))
			T.expectEqual(plan.compSize[1], 25)
			T.expectEqual(M.isLanding(plan, 13), true, "milieu de la plateforme")
			T.expectEqual(M.isLanding(plan, 1), false, "coin : voisines manquantes")
			T.expectEqual(M.isLanding(plan, 27), false, "crête de 3 cases")
		end)

		T.it(
			"enchaîne les circuits depuis les plateformes atteintes et en garde au plus PER_PAIR par paire",
			function()
				local plan = M.parsePlan(PLAN)
				local stretch = { t0 = 0, feet = {}, states = {} }
				-- Cette méthode permet de fabriquer un candidat de longueur donnée entre deux composantes.
				local function cand(a, b, length, t)
					return {
						stretch = stretch,
						from = 1,
						to = length,
						fromComp = a,
						toComp = b,
						t = t,
						entry = 1,
						exit = 1,
					}
				end
				local list = {
					cand(3, 1, 50, 4), -- de 3 : atteinte seulement par 1 → 2 puis 2 → 3
					cand(1, 2, 90, 1),
					cand(1, 2, 80, 2),
					cand(1, 2, 70, 3), -- trois fois 1 → 2 : les deux plus courts gardés
					cand(9, 1, 10, 5), -- composante jamais atteinte
				}
				local kept, refused = M.select(plan, list, { [1] = true })
				T.expectEqual(#kept, 3)
				T.expectEqual(kept[1].t, 2, "triés par instant")
				T.expectEqual(kept[3].fromComp, 3)
				T.expectEqual(#refused, 2)
				local reasons = {}
				for _, r in refused do
					reasons[r.candidate.t] = r.reason
				end
				T.expectEqual(reasons[1], "trajet déjà couvert par des circuits plus courts")
				T.expectEqual(reasons[5], "départ sur une plateforme que les bots n'atteignent pas")
				-- Composante gardée : boucle 1 → 2 → 3 → 1 (arête du plan 2 → 3)
				local extra = { { 1, 2 }, { 3, 1 } }
				local keptComps = M.keptComps(plan, extra, { [1] = 3, [2] = 3, [3] = 3 })
				T.expectEqual(keptComps[1] and keptComps[2] and keptComps[3], true)
				-- Sans retour vers l'apparition : la plus grande boucle atteinte (2 ⇄ 3)
				keptComps = M.keptComps(plan, { { 1, 2 }, { 3, 2 } }, { [1] = 3, [2] = 3, [3] = 3 })
				T.expectEqual(keptComps[1], nil, "apparition quittée sans retour")
				T.expectEqual(keptComps[2] and keptComps[3], true)
			end
		)
	end)

	T.describe("NavRules.mainComponent", function()
		-- Cette méthode permet de construire un graphe de test (arêtes { a, b }, à sens unique) lorsqu'un cas en a besoin.
		local function graph(n, edges)
			local positions, out, outKind = {}, {}, {}
			for i = 1, n do
				positions[i], out[i], outKind[i] = Vector3.new(i * 4, 0, 0), {}, {}
			end
			for _, e in edges do
				table.insert(out[e[1]], e[2])
				table.insert(outKind[e[1]], NavRules.WALK)
			end
			return { positions = positions, out = out, outKind = outKind }
		end

		T.it("garde la composante de l'apparition quand on y revient", function()
			-- 1 ⇄ 2 ⇄ 3, et 3 → 4 ⇄ 5 (fosse plus petite)
			local g = graph(5, { { 1, 2 }, { 2, 1 }, { 2, 3 }, { 3, 2 }, { 3, 4 }, { 4, 5 }, { 5, 4 } })
			local keep = NavRules.mainComponent(g, 1)
			T.expectEqual(keep[1] and keep[2] and keep[3], true)
			T.expectEqual(keep[4], nil)
		end)

		T.it("garde la plus grande boucle atteinte quand l'apparition se quitte sans retour", function()
			-- Salle 1 ⇄ 2, sortie sans retour 2 → 3, boucle 3 ⇄ 4 ⇄ 5 ⇄ 6
			local g =
				graph(6, { { 1, 2 }, { 2, 1 }, { 2, 3 }, { 3, 4 }, { 4, 3 }, { 4, 5 }, { 5, 4 }, { 5, 6 }, { 6, 5 } })
			local keep = NavRules.mainComponent(g, 1)
			T.expectEqual(keep[1], nil, "salle d'apparition")
			T.expectEqual(keep[3] and keep[4] and keep[5] and keep[6], true)
		end)
	end)
end
