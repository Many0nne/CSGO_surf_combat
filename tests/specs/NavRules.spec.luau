-- Règles du plan de navigation des bots (#140) : classement des pas, recherche de chemin, composante gardée,
-- regroupement en points, notes, suivi de chemin.
return function(T, Loader)
	local Rules = Loader.new():require("src/shared/NavRules")
	local Config = Loader.new():require("src/shared/BotConfig")
	local Movement = Loader.new():require("src/shared/MovementConfig")

	-- Cette méthode permet de comparer deux nombres à 1e-6 près lorsqu'un test mesure une distance.
	local function near(a: number, b: number, msg: string?)
		T.expectEqual(math.abs(a - b) < 1e-6, true, (msg or "") .. " : " .. tostring(a) .. " ≠ " .. tostring(b))
	end

	-- Cette méthode permet de construire un graphe de test lorsqu'un cas a besoin de cases et d'arêtes.
	local function graph(positions, edges)
		local out, outKind = {}, {}
		for i = 1, #positions do
			out[i], outKind[i] = {}, {}
		end
		for _, e in edges do
			table.insert(out[e[1]], e[2])
			table.insert(outKind[e[1]], e[3] or Rules.WALK)
			if e[4] then -- arête dans les deux sens
				table.insert(out[e[2]], e[1])
				table.insert(outKind[e[2]], e[3] or Rules.WALK)
			end
		end
		return { positions = positions, out = out, outKind = outKind }
	end

	-- Cette méthode permet de construire une rangée de cases au sol espacées de 4 studs lorsqu'un cas en a besoin.
	local function row(n, y, z)
		local list = {}
		for i = 1, n do
			list[i] = Vector3.new((i - 1) * 4, y or 0, z or 0)
		end
		return list
	end

	T.describe("NavRules", function()
		T.it("classe les pas : marche, descente, saut, impossible", function()
			T.expectEqual(Rules.stepKind(0, 4), Rules.WALK)
			T.expectEqual(Rules.stepKind(Movement.STEPUP_HEIGHT, 0), Rules.WALK, "une marche sur place")
			T.expectEqual(Rules.stepKind(3.5, 4), Rules.WALK, "pente d'escalier (mur d'air à 20-25°)")
			T.expectEqual(Rules.stepKind(-20, 4), Rules.DROP)
			T.expectEqual(Rules.stepKind(-(Config.NAV_MAX_DROP + 1), 4), nil, "trop profond")
			T.expectEqual(Rules.stepKind(Config.NAV_JUMP_UP_MAX, 1), Rules.JUMP)
			T.expectEqual(Rules.stepKind(Config.NAV_JUMP_UP_MAX + 2, 1), nil, "trop haut pour un saut")
		end)

		T.it("coûte plus cher un saut ou une échelle qu'un pas de même longueur", function()
			local a, b = Vector3.zero, Vector3.new(4, 0, 0)
			T.expectEqual(Rules.edgeCost(a, b, Rules.JUMP) > Rules.edgeCost(a, b, Rules.WALK), true)
			T.expectEqual(Rules.edgeCost(a, b, Rules.LADDER) > Rules.edgeCost(a, b, Rules.JUMP), true)
		end)

		T.it("trouve le plus court chemin et contourne un obstacle", function()
			-- Carré 1-2-3 en haut, 1-4-5-3 en bas : le haut est plus court
			local positions = {
				Vector3.new(0, 0, 0),
				Vector3.new(4, 0, 0),
				Vector3.new(8, 0, 0),
				Vector3.new(0, 0, 4),
				Vector3.new(8, 0, 4),
			}
			local g = graph(positions, {
				{ 1, 2, nil, true },
				{ 2, 3, nil, true },
				{ 1, 4, nil, true },
				{ 4, 5, nil, true },
				{ 5, 3, nil, true },
			})
			local path = Rules.findPath(g, 1, 3) :: { number }
			T.expectEqual(table.concat(path, ","), "1,2,3")
			local banned = { [Rules.edgeKey(2, 3)] = true }
			local detour = Rules.findPath(g, 1, 3, banned) :: { number }
			T.expectEqual(table.concat(detour, ","), "1,4,5,3", "arête écartée : détour")
			T.expectEqual(table.concat(Rules.findPath(g, 2, 2) :: { number }, ","), "2", "départ = arrivée")
		end)

		T.it("heuristique pondérée : chemin valide et au plus weight fois plus long que l'optimal", function()
			-- Grille 10×10 de cases à 4 studs, arêtes de marche entre voisines (4 directions)
			local positions, edges = {}, {}
			for z = 0, 9 do
				for x = 0, 9 do
					positions[z * 10 + x + 1] = Vector3.new(x * 4, 0, z * 4)
					if x < 9 then
						table.insert(edges, { z * 10 + x + 1, z * 10 + x + 2, nil, true })
					end
					if z < 9 then
						table.insert(edges, { z * 10 + x + 1, (z + 1) * 10 + x + 1, nil, true })
					end
				end
			end
			local g = graph(positions, edges)
			local function length(path: { number }): number
				local total = 0
				for i = 2, #path do
					total += (positions[path[i]] - positions[path[i - 1]]).Magnitude
				end
				return total
			end
			local optimal = Rules.findPath(g, 1, 100) :: { number }
			local fast = Rules.findPath(g, 1, 100, nil, 2) :: { number }
			T.expectEqual(fast[1], 1)
			T.expectEqual(fast[#fast], 100)
			T.expect(length(fast) <= length(optimal) * 2)
		end)

		T.it("recherche étalée : même chemin que d'une traite, rendu par tranches de cases", function()
			local positions = row(6)
			local edges = {}
			for i = 1, 5 do
				table.insert(edges, { i, i + 1, nil, true })
			end
			local g = graph(positions, edges)
			local search = Rules.newSearch(g, 1, 6)
			local runs = 0
			local status = search.run(2)
			while status == "running" do
				runs += 1
				status = search.run(2)
			end
			T.expectEqual(status, "found")
			T.expect(runs >= 1, "la recherche a été interrompue au moins une fois")
			T.expectEqual(
				table.concat(search.path :: { number }, ","),
				table.concat(Rules.findPath(g, 1, 6) :: { number }, ",")
			)
			T.expectEqual(
				Rules.newSearch(g, 6, 1, { [Rules.edgeKey(6, 5)] = true }).run(100),
				"none",
				"arête écartée : aucun chemin"
			)
		end)

		T.it("respecte le sens des arêtes (descente sans retour)", function()
			local g = graph({ Vector3.new(0, 10, 0), Vector3.new(4, 0, 0) }, { { 1, 2, Rules.DROP } })
			T.expectEqual(Rules.findPath(g, 1, 2) ~= nil, true)
			T.expectEqual(Rules.findPath(g, 2, 1), nil, "pas de chemin pour remonter")
		end)

		T.it("ne garde que les cases d'où l'on va partout et revient", function()
			-- 1-2-3 reliés ; 4 : fosse sans sortie (descente depuis 3) ; 5 : dessus de mur jamais atteint
			local positions = row(5)
			local g = graph(
				positions,
				{ { 1, 2, nil, true }, { 2, 3, nil, true }, { 3, 4, Rules.DROP }, { 5, 1, Rules.DROP } }
			)
			local keep = Rules.stronglyConnected(g, 1)
			T.expectEqual(keep[1] and keep[2] and keep[3], true)
			T.expectEqual(keep[4], nil, "fosse sans sortie écartée")
			T.expectEqual(keep[5], nil, "case qu'on ne peut pas rejoindre écartée")
		end)

		T.it("regroupe les cases par carré et par étage, et fond les petites zones", function()
			local size = Config.NAV_WAYPOINT_SIZE
			-- 12 cases sur une rangée (44 studs) : deux carrés de 24 studs
			local positions = row(12, 0, 2)
			local edges = {}
			for i = 1, 11 do
				table.insert(edges, { i, i + 1, nil, true })
			end
			-- Une case isolée en hauteur (étage), reliée par une échelle : zone à part, même trop petite
			table.insert(positions, Vector3.new(2, 30, 2))
			table.insert(edges, { 1, 13, Rules.LADDER })
			table.insert(edges, { 13, 1, Rules.DROP })
			local g = graph(positions, edges)
			local keep = {}
			for i = 1, #positions do
				keep[i] = true
			end
			local waypoints, cellWaypoint = Rules.cluster(g, keep, size, Config.NAV_WAYPOINT_MIN)
			T.expectEqual(#waypoints, 3, "deux carrés au sol + l'étage")
			T.expectEqual(cellWaypoint[1] == cellWaypoint[6], true, "même carré")
			T.expectEqual(cellWaypoint[1] ~= cellWaypoint[7], true, "carré suivant")
			T.expectEqual(cellWaypoint[13] ~= cellWaypoint[1], true, "l'étage n'est pas fondu au sol (pas de marche)")
			local edgesWp = Rules.waypointEdges(g, cellWaypoint)
			T.expectEqual(edgesWp[cellWaypoint[1]][cellWaypoint[13]], Rules.LADDER)
			T.expectEqual(edgesWp[cellWaypoint[1]][cellWaypoint[7]], Rules.WALK)
		end)

		T.it("fond une petite zone dans sa voisine reliée à pied", function()
			local size = Config.NAV_WAYPOINT_SIZE
			-- 6 cases dans le premier carré, 1 seule qui déborde dans le suivant
			local positions = {}
			for i = 1, 6 do
				positions[i] = Vector3.new(size - 1 - (6 - i) * 2, 0, 2)
			end
			positions[7] = Vector3.new(size + 1, 0, 2)
			local edges = {}
			for i = 1, 6 do
				table.insert(edges, { i, i + 1, nil, true })
			end
			local g = graph(positions, edges)
			local keep = {}
			for i = 1, 7 do
				keep[i] = true
			end
			local waypoints, cellWaypoint = Rules.cluster(g, keep, size, Config.NAV_WAYPOINT_MIN)
			T.expectEqual(#waypoints, 1)
			T.expectEqual(cellWaypoint[7], cellWaypoint[1])
		end)

		T.it("mesure couvert, couloir et profondeur", function()
			local far = math.huge
			T.expectEqual(Rules.coverShare({ 1, far, far, far, 2, far, far, far }), 0.25)
			T.expectEqual(Rules.isNarrow({ 5, far, far, far, 6, far, far, far }), true, "murs face à face à 11 studs")
			T.expectEqual(Rules.isNarrow({ 5, 6, far, far, far, far, far, far }), false, "deux murs voisins : un angle")
			local pos = Vector3.new(0, -20, 0)
			local others = { pos, Vector3.new(10, 0, 0), Vector3.new(0, 0, 10), Vector3.new(500, -80, 0) }
			T.expectEqual(Rules.depthBelow(pos, others, 40), 20, "20 studs sous ses voisins, le lointain ignoré")
			T.expectEqual(Rules.depthBelow(Vector3.new(0, 10, 0), { Vector3.zero }, 40), 0, "plus haut : 0")
		end)

		T.it("classe les points par ordre de priorité", function()
			local base = { slopeShare = 0, depth = 0, nearRamp = false, nearLadder = false, narrow = false }
			local function with(changes)
				local info = table.clone(base)
				for k, v in changes do
					info[k] = v
				end
				return Rules.classify(info)
			end
			T.expectEqual(with({}), "piece")
			T.expectEqual(with({ narrow = true }), "couloir")
			T.expectEqual(with({ depth = Config.NAV_PIT_DEPTH, narrow = true }), "fosse")
			T.expectEqual(with({ slopeShare = 0.6, depth = 99 }), "escalier")
			T.expectEqual(with({ nearLadder = true, slopeShare = 1 }), "echelle")
			T.expectEqual(with({ nearRamp = true, nearLadder = true }), "rampe")
		end)

		T.it("note d'abord la vue, puis la hauteur et le couvert", function()
			local wide = Rules.fixedScore(10, 10, 0, 0, "piece")
			local high = Rules.fixedScore(0, 10, 1, 1, "piece")
			T.expectEqual(wide > high, true, "la vue prime")
			T.expectEqual(Rules.fixedScore(5, 10, 1, 0, "piece") > Rules.fixedScore(5, 10, 0, 0, "piece"), true)
			T.expectEqual(Rules.fixedScore(0, 0, 0, 0, "piece"), 0, "map sans vue : pas de division par 0")
		end)

		T.it("sait quand une case est atteinte", function()
			local target = Vector3.new(10, 0, 0)
			T.expectEqual(Rules.reached(Vector3.new(9, 0.5, 0), target), true)
			T.expectEqual(Rules.reached(Vector3.new(7, 0, 0), target), false, "trop loin")
			T.expectEqual(Rules.reached(Vector3.new(10, 10, 0), target), false, "au-dessus : pas encore descendu")
			-- haut d'une échelle (#595) : encore sous le rebord, la case n'est pas atteinte
			T.expectEqual(Rules.reached(Vector3.new(9, -0.7, 0), target), true, "marche : sous la case, toléré")
			T.expectEqual(
				Rules.reached(Vector3.new(9, -0.7, 0), target, Rules.LADDER),
				false,
				"échelle : sous le rebord"
			)
			T.expectEqual(
				Rules.reached(Vector3.new(9, -0.3, 0), target, Rules.LADDER),
				true,
				"échelle : sur le rebord"
			)
			T.expectEqual(Rules.reached(Vector3.new(9, 2, 0), target, Rules.LADDER), true, "échelle : retombe dessus")
		end)

		T.it("raccourcit en ligne droite, jamais au-delà d'un saut ou d'un virage", function()
			local W, J = Rules.WALK, Rules.JUMP
			local straight = row(6)
			local kinds = { W, W, W, W, W, W }
			T.expectEqual(Rules.lookAhead(Vector3.new(-1, 0, 0), straight, kinds, 2), 6, "ligne droite : jusqu'au bout")
			local withJump = { W, W, W, J, W, W }
			T.expectEqual(Rules.lookAhead(Vector3.new(-1, 0, 0), straight, withJump, 2), 3, "s'arrête avant le saut")
			-- Angle droit en 4 : le raccourci ne coupe pas le coin
			local corner = {
				Vector3.new(0, 0, 0),
				Vector3.new(4, 0, 0),
				Vector3.new(8, 0, 0),
				Vector3.new(8, 0, 4),
				Vector3.new(8, 0, 8),
			}
			T.expectEqual(
				Rules.lookAhead(Vector3.new(0, 0, 0), corner, { W, W, W, W, W }, 2),
				3,
				"virage : pas de coin coupé"
			)
		end)

		T.it("mesure la largeur de passage de chaque case (#151)", function()
			-- Grille 7 × 7 reliée à pied dans les 8 directions : bord = 0, centre = 3
			local positions, edges, id = {}, {}, {}
			for x = 0, 6 do
				for z = 0, 6 do
					table.insert(positions, Vector3.new(x * 4, 0, z * 4))
					id[x * 10 + z] = #positions
				end
			end
			for x = 0, 6 do
				for z = 0, 6 do
					for dx = -1, 1 do
						for dz = -1, 1 do
							local other = id[(x + dx) * 10 + (z + dz)]
							if
								(dx ~= 0 or dz ~= 0)
								and other
								and x + dx >= 0
								and x + dx <= 6
								and z + dz >= 0
								and z + dz <= 6
							then
								table.insert(edges, { id[x * 10 + z], other })
							end
						end
					end
				end
			end
			local steps = Rules.clearance(graph(positions, edges), 8)
			T.expectEqual(steps[id[0]], 0, "coin : bord")
			T.expectEqual(steps[id[3]], 0, "côté : bord")
			T.expectEqual(steps[id[11]], 1, "un pas du bord")
			T.expectEqual(steps[id[33]], 3, "centre")
			T.expectEqual(Rules.clearance(graph(positions, edges), 2)[id[33]], 2, "borné")
			local costs = Rules.borderCosts(steps)
			T.expectEqual(costs[id[0]], Config.NAV_BORDER_COST, "bord : surcoût plein")
			T.expectEqual(costs[id[11]], Config.NAV_BORDER_COST / 2, "un pas du bord : moitié")
			T.expectEqual(costs[id[33]], 0, "centre : aucun")
		end)

		T.it("prend une rampe qui longe le chemin si elle le raccourcit (#595)", function()
			-- rangée de 10 cases (4 studs) ; rampe de la case 2 à la case 9, coût 5 contre 28 à pied
			local positions = row(10)
			local edges = {}
			for i = 1, 9 do
				table.insert(edges, { i, i + 1, nil, true })
			end
			table.insert(edges, { 2, 9, Rules.RAMP })
			local g = graph(positions, edges)
			g.rampCost = { [Rules.edgeKey(2, 9)] = 5 }
			local path = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }
			T.expectEqual(table.concat(Rules.spliceRamps(g, path), ","), "1,2,9,10", "rampe prise")
			g.rampCost[Rules.edgeKey(2, 9)] = 40
			T.expectEqual(#Rules.spliceRamps(g, path), 10, "plus chère que la marche : ignorée")

			-- entrée et sortie à côté du chemin (une case de côté, reliées à pied)
			local side = row(10)
			table.insert(side, Vector3.new(4, 0, 4)) -- 11 : à côté de la case 2
			table.insert(side, Vector3.new(28, 0, 4)) -- 12 : à côté de la case 8
			local sideEdges = {}
			for i = 1, 9 do
				table.insert(sideEdges, { i, i + 1, nil, true })
			end
			table.insert(sideEdges, { 2, 11, nil, true })
			table.insert(sideEdges, { 12, 8, nil, true })
			table.insert(sideEdges, { 11, 12, Rules.RAMP })
			local g2 = graph(side, sideEdges)
			g2.rampCost = { [Rules.edgeKey(11, 12)] = 3 }
			T.expectEqual(table.concat(Rules.spliceRamps(g2, path), ","), "1,2,11,12,8,9,10", "détour par la rampe")
			T.expectEqual(#Rules.spliceRamps(graph(positions, edges), path), 10, "sans rampe : chemin inchangé")
		end)

		T.it("zones à éviter : boîte orientée, surcoût, pas de point de passage (#595)", function()
			-- boîte tournée de 90° autour de Y : 10 de long sur l'axe x de la pièce (Z du monde), 2 de large
			local box = {
				center = Vector3.new(0, 0, 0),
				x = Vector3.new(0, 0, 1),
				y = Vector3.new(0, 1, 0),
				z = Vector3.new(-1, 0, 0),
				half = Vector3.new(5, 2, 1),
			}
			T.expectEqual(Rules.insideAny({ box }, Vector3.new(0, 0, 4.9)), true, "dans la longueur")
			T.expectEqual(Rules.insideAny({ box }, Vector3.new(4.9, 0, 0)), false, "hors de la largeur")
			T.expectEqual(Rules.insideAny({ box }, Vector3.new(0, 2.5, 0)), false, "au-dessus")
			T.expectEqual(Rules.insideAny({}, Vector3.zero), false, "aucune boîte")

			local costs = Rules.addAvoidCosts({ 0, Config.NAV_BORDER_COST, 0 }, { [2] = true, [3] = true })
			T.expectEqual(costs[1], 0, "hors zone : inchangée")
			T.expectEqual(costs[2], Config.NAV_BORDER_COST + Config.NAV_AVOID_COST, "s'ajoute au bord")
			T.expectEqual(costs[3], Config.NAV_AVOID_COST, "zone")

			local kept = Rules.withoutAvoided({ [1] = true, [2] = true, [4] = true }, { [2] = true, [3] = true })
			T.expectEqual(kept[1], true)
			T.expectEqual(kept[2], nil, "écartée des points")
			T.expectEqual(kept[4], true)
			T.expectEqual(kept[3], nil, "jamais ajoutée")

			-- une rangée de 6 cases dont 3 à éviter au milieu, et un détour de 7 cases : le chemin contourne,
			-- mais depuis une case à éviter il en sort quand même
			local positions = row(6)
			local edges = {}
			for i = 1, 5 do
				table.insert(edges, { i, i + 1, nil, true })
			end
			local detour = { 1 }
			for k = 1, 7 do
				table.insert(positions, Vector3.new(k * 2.5, 0, 6))
				table.insert(detour, #positions)
			end
			table.insert(detour, 6)
			for k = 1, #detour - 1 do
				table.insert(edges, { detour[k], detour[k + 1], nil, true })
			end
			local g = graph(positions, edges)
			g.cellCost = Rules.addAvoidCosts(table.create(#positions, 0), { [3] = true, [4] = true, [5] = true })
			local path = Rules.findPath(g, 1, 6) :: { number }
			T.expect(path ~= nil and table.find(path, 4) == nil, "contourne la zone")
			local out = Rules.findPath(g, 4, 1) :: { number }
			T.expect(out ~= nil and out[#out] == 1, "sort de la zone")
		end)

		T.it("suit le chemin d'un bot qui bhoppe, hauteur ignorée (#151)", function()
			local W, J = Rules.WALK, Rules.JUMP
			local line, kinds = {}, {}
			for i = 1, 20 do
				line[i], kinds[i] = Vector3.new((i - 1) * 4, 0, 0), W
			end
			T.expectEqual(Rules.walkStretchEnd(line, kinds, 2), 20, "marche jusqu'au bout")
			kinds[10] = J
			T.expectEqual(Rules.walkStretchEnd(line, kinds, 2), 9, "s'arrête avant un saut")
			kinds[10] = W
			line[8] = Vector3.new(28, 3, 0)
			T.expectEqual(Rules.walkStretchEnd(line, kinds, 2), 20, "une pente se survole")
			line[8] = Vector3.new(28, 0, 0)

			-- 6 studs au-dessus de x = 21 : sur le segment 6 → 7 (x 20 à 24)
			T.expectEqual(Rules.advanceAlong(Vector3.new(21, 6, 0.5), line, 2, 20), 7, "survolé : avance quand même")
			T.expectEqual(Rules.advanceAlong(Vector3.new(21, -8, 0), line, 2, 20), 2, "sous le trajet : n'avance pas")
			T.expectEqual(
				Rules.advanceAlong(Vector3.new(70, 6, 0), line, 2, 20),
				2 + Config.BHOP_ADVANCE_WINDOW,
				"fenêtre bornée"
			)

			near(Rules.distanceAlong(Vector3.new(2, 5, 0), line, 2, 20), 74, "longueur horizontale restante")
			local aim = Rules.pointAlong(Vector3.new(2, 0, 0), line, 2, 20, 10)
			near(aim.X, 12, "point visé 10 studs devant")
			near(Rules.pointAlong(Vector3.new(2, 0, 0), line, 2, 20, 1000).X, 76, "borné au bout")
		end)

		T.it("ralentit avant un virage serré, pas en ligne droite (#151)", function()
			local dt = 1 / 64
			T.expectEqual(
				Rules.circumradius(Vector3.new(0, 0, 0), Vector3.new(4, 0, 0), Vector3.new(8, 0, 0)),
				math.huge
			)
			near(Rules.circumradius(Vector3.new(10, 0, 0), Vector3.new(0, 0, 10), Vector3.new(-10, 0, 0)), 10, "cercle")
			-- Ligne droite puis angle droit à x = 40
			local corner, widths = {}, {}
			for i = 1, 11 do
				corner[i], widths[i] = Vector3.new((i - 1) * 4, 0, 0), 8
			end
			for i = 1, 10 do
				corner[11 + i], widths[11 + i] = Vector3.new(40, 0, i * 4), 8
			end
			local foot = Vector3.new(0, 0, 0)
			T.expectEqual(
				Rules.cornerSpeed(foot, corner, widths, 2, 21, 20, dt),
				math.huge,
				"angle trop loin : ignoré"
			)
			local slow = Rules.cornerSpeed(foot, corner, widths, 2, 21, 60, dt)
			T.expectEqual(slow < 100, true, "angle droit dans l'horizon : ralentit (" .. slow .. ")")
			local wide = {}
			for i = 1, 21 do
				wide[i] = 32
			end
			T.expectEqual(
				Rules.cornerSpeed(foot, corner, wide, 2, 21, 60, dt) > slow,
				true,
				"passage large : plus vite"
			)
			local edge = table.clone(widths)
			edge[4] = 0
			T.expectEqual(
				Rules.cornerSpeed(foot, corner, edge, 2, 21, 20, dt),
				Config.BHOP_NARROW_SPEED,
				"le long d'un bord"
			)
		end)

		T.it("saute plus tôt quand il court plus vite", function()
			local run = Movement.RUN_SPEED
			T.expectEqual(Rules.shouldJump(5, run), true)
			T.expectEqual(Rules.shouldJump(5, 0), false, "à l'arrêt : seulement au pied du rebord")
			T.expectEqual(Rules.shouldJump(1, 0), true)
			T.expectEqual(Rules.shouldJump(20, run), false)
		end)

		T.it("compte le temps sans se rapprocher de la cible", function()
			local best, stalled = Rules.progress(math.huge, 0, 10, 0.1)
			T.expectEqual(best, 10)
			T.expectEqual(stalled, 0)
			best, stalled = Rules.progress(best, stalled, 9.8, 0.1)
			T.expectEqual(stalled > 0, true, "0,2 stud : pas un progrès")
			best, stalled = Rules.progress(best, stalled, 9, 0.1)
			T.expectEqual(stalled, 0, "1 stud : progrès, compteur remis à 0")
		end)
	end)

	T.describe("NavRules.fingerprint", function()
		-- Cette méthode permet de construire un petit plan lorsqu'un test compare deux empreintes.
		local function plan()
			local g = graph({ Vector3.new(0, 0, 0), Vector3.new(4, 0, 0), Vector3.new(8, 1, 0) }, {
				{ 1, 2, Rules.WALK, true },
				{ 2, 3, Rules.JUMP },
			})
			return {
				mapName = "Radoub",
				grid = 4,
				originX = -2,
				originZ = -2,
				graph = g,
				keep = { [1] = true, [2] = true },
				clearance = { 1, 2, 1 },
				waypoints = {
					{ cell = 1, position = Vector3.new(0, 0, 0), kind = "open", score = 0.5, visible = { 2 } },
					{ cell = 3, position = Vector3.new(8, 1, 0), kind = "high", score = 0.75, visible = { 1 } },
				},
				ladders = { { bottom = 1, top = 3 } },
				rampPaths = { [Rules.edgeKey(2, 3)] = { duration = 1.5, points = { Vector3.zero, Vector3.one } } },
			}
		end

		T.it("donne la même empreinte à deux constructions identiques, et la résume", function()
			local text = Rules.fingerprint(plan())
			T.expectEqual(text, Rules.fingerprint(plan()))
			T.expect(string.find(text, "3 cases, 3 arêtes, 2 points, 1 trajets de rampe", 1, true) ~= nil, text)
		end)

		T.it("change si une case, une arête, un point ou une rampe diffère", function()
			local reference = Rules.fingerprint(plan())
			local moved = plan()
			moved.graph.positions[3] = Vector3.new(8, 1.01, 0)
			local kind = plan()
			kind.graph.outKind[2][2] = Rules.DROP
			local score = plan()
			score.waypoints[1].score = 0.6
			local ramp = plan()
			ramp.rampPaths[Rules.edgeKey(2, 3)].duration = 1.6
			for name, variant in { moved = moved, kind = kind, score = score, ramp = ramp } do
				T.expect(Rules.fingerprint(variant) ~= reference, name)
			end
		end)
	end)
end
