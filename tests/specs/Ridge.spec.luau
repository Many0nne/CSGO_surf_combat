return function(T, Loader)
	local loader = Loader.new()
	local Ridge = loader:require("tools/map/Ridge")
	local RidgeCheck = loader:require("tools/map/RidgeCheck")
	local RampCheck = loader:require("tools/map/RampCheck")
	local ShadowCulling = loader:require("tools/map/ShadowCulling")

	-- Cette méthode permet de convertir les coins d'un triangle en boîtes (format RampCheck.box) lorsqu'un test tire
	-- des rayons dessus sans Instances.
	local function boxesOf(wedges)
		local out = {}
		for _, w in wedges do
			local cf, s = w.cframe, w.size
			local x, y, z = cf.XVector, cf.YVector, cf.ZVector
			table.insert(out, {
				px = cf.Position.X,
				py = cf.Position.Y,
				pz = cf.Position.Z,
				xx = x.X,
				xy = x.Y,
				xz = x.Z,
				yx = y.X,
				yy = y.Y,
				yz = y.Z,
				zx = z.X,
				zy = z.Y,
				zz = z.Z,
				sx = s.X,
				sy = s.Y,
				sz = s.Z,
				wedge = true,
			})
		end
		return out
	end

	-- Cette méthode permet de tirer un rayon de `h` studs au-dessus d'un point le long de -n dans des boîtes : renvoie
	-- la hauteur du premier contact au-dessus du point, nil si rien.
	local function probe(boxes, pt, n, h)
		local o = pt + n * h
		local best = nil
		for _, b in boxes do
			local t = ShadowCulling.rayEntry(b, o.X, o.Y, o.Z, -n.X, -n.Y, -n.Z, h + 5)
			if t and (not best or t < best) then
				best = t
			end
		end
		return if best then h - best else nil
	end

	-- triangle penché quelconque et sa normale sortante
	local A, B, C = Vector3.new(3, 10, -2), Vector3.new(11, 7, 1), Vector3.new(4, -6, 9)
	local N = Ridge.normal(A, B, C, Vector3.new(0, 1, 0))

	T.describe("Ridge.triangleWedges", function()
		T.it("pose deux coins dont la face du côté de n est exactement le triangle", function()
			local wedges = Ridge.triangleWedges(A, B, C, N, 0.6)
			T.expectEqual(#wedges, 2)
			local boxes = boxesOf(wedges)
			for _, w in { { 0.2, 0.3 }, { 0.6, 0.2 }, { 0.1, 0.8 }, { 0.45, 0.45 }, { 0.02, 0.02 } } do
				local pt = A + (B - A) * w[1] + (C - A) * w[2]
				T.expectNear(probe(boxes, pt, N, 5), 0, 1e-3, "contact sur le plan du triangle")
			end
		end)

		T.it("ne pose rien hors du triangle et garde l'épaisseur vers -n", function()
			local boxes = boxesOf(Ridge.triangleWedges(A, B, C, N, 0.6))
			local outside = A + (B - A) * 0.7 + (C - A) * 0.6
			T.expect(probe(boxes, outside, N, 5) == nil, "rien au-delà du côté BC")
			-- rayon remonté depuis le dessous : il entre à 0,6 sous la face
			local pt = A + (B - A) * 0.3 + (C - A) * 0.3
			local o = pt - N * 5
			local tmin = math.huge
			for _, b in boxes do
				local t = ShadowCulling.rayEntry(b, o.X, o.Y, o.Z, N.X, N.Y, N.Z, 10)
				if t then
					tmin = math.min(tmin, t)
				end
			end
			T.expectNear(tmin, 4.4, 1e-3)
		end)

		T.it(
			"garde un coin droit sur un triangle long et étroit loin de l'origine (Vector3 en float32, #672)",
			function()
				-- bande de 272 × 0,07 au bas d'un rail de Ski2 : sans redresser la hauteur, l'autre bout dérivait de 0,035
				local a = Vector3.new(18.06, 32.28, 369.5819)
				local b = Vector3.new(18.06, 32.28, 369.5088)
				local c = Vector3.new(290.50388, 32.28, 369.48422)
				local up = Vector3.new(0, 1, 0)
				local wedges = Ridge.triangleWedges(a, b, c, -up, 0.01)
				for _, w in wedges do
					T.expectNear(w.cframe.YVector:Dot(w.cframe.ZVector), 0, 1e-6, "axes Y et Z perpendiculaires")
				end
				local boxes = boxesOf(wedges)
				-- le long de la bande, le triangle couvre z entre les côtés cb et ca : dedans touché, à 0,005 au-delà rien
				for _, x in { 30, 60, 150, 250, 285 } do
					local f = (290.50388 - x) / (290.50388 - 18.06)
					local zLo = 369.48422 + (369.5088 - 369.48422) * f
					local zHi = 369.48422 + (369.5819 - 369.48422) * f
					local mid = Vector3.new(x, 32.28, (zLo + zHi) / 2)
					T.expect(probe(boxes, mid + up * 0.005, up, 1) ~= nil, "touché au milieu de la bande en x = " .. x)
					T.expect(
						probe(boxes, Vector3.new(x, 32.28, zLo - 0.005), up, 1) == nil,
						"rien au-delà de cb en x = " .. x
					)
					T.expect(
						probe(boxes, Vector3.new(x, 32.28, zHi + 0.005), up, 1) == nil,
						"rien au-delà de ca en x = " .. x
					)
				end
			end
		)
	end)

	T.describe("Ridge.arcTable / paramAt", function()
		T.it("retrouve le paramètre d'une longueur d'arc sur un cercle", function()
			local tbl = Ridge.arcTable(function(t)
				return Vector3.new(-10 * math.sin(t), 0, 10 * math.cos(t))
			end, 0, 2 * math.pi, 2000)
			T.expectNear(tbl.length, 20 * math.pi, 1e-3)
			T.expectNear(Ridge.paramAt(tbl, 10 * math.pi), math.pi, 1e-3)
			T.expectNear(Ridge.paramAt(tbl, 20 * math.pi + 5), 0.5, 1e-3, "longueur ramenée dans la boucle")
		end)
	end)

	T.describe("RidgeCheck", function()
		-- deux facettes pliées de 6° le long de leur côté commun (jointure en travers) et une crête libre
		local P0, P1 = Vector3.new(0, 0, 0), Vector3.new(0, 0, 20)
		local Q0 = Vector3.new(10, -15, 0)
		local Q1 = Vector3.new(10 + 20 * math.sin(math.rad(6)), -15, 20 * math.cos(math.rad(6)))
		local out = Vector3.new(1, 1, 0)
		local n1 = Ridge.normal(P0, P1, Q0, out)
		local n2 = Ridge.normal(P1, Q1, Q0, out)
		local tris = {
			{ a = P0, b = P1, c = Q0, n = n1, free = { true, false, true } },
			{ a = P1, b = Q1, c = Q0, n = n2, free = { true, true, false } },
		}

		-- Cette méthode permet de construire les boîtes des deux facettes, plus des pièces ajoutées.
		local function solids(extra)
			local list = {}
			for _, tri in tris do
				for _, w in Ridge.triangleWedges(tri.a, tri.b, tri.c, tri.n, 0.6) do
					table.insert(list, w)
				end
			end
			local boxes = boxesOf(list)
			for _, e in extra or {} do
				table.insert(boxes, e)
			end
			return boxes
		end

		T.it("ne voit ni marche ni trou sur un maillage sans défaut", function()
			local r = RidgeCheck.measure(tris, solids())
			T.expect(r.samples > 100, "assez de rayons")
			T.expectEqual(r.holes, 0)
			T.expectNear(r.above, 0, 1e-3)
			T.expectNear(r.below, 0, 1e-3)
		end)

		T.it("signale une pièce qui dépasse de la surface", function()
			local cf = CFrame.fromMatrix((P0 + P1 + Q0) / 3 + n1 * 0.1, n1:Cross(Vector3.new(0, 0, 1)).Unit, n1)
			local bump = RampCheck.box({ CFrame = cf, Size = Vector3.new(2, 0.6, 2), ClassName = "Part" })
			local r = RidgeCheck.measure(tris, solids({ bump }))
			T.expectNear(r.above, 0.4, 0.02)
		end)

		T.it("signale un trou quand une facette manque", function()
			local r = RidgeCheck.measure(tris, boxesOf(Ridge.triangleWedges(P0, P1, Q0, n1, 0.6)))
			T.expect(r.holes > 0, "trou sur la facette absente")
		end)

		T.it("recule chaque côté de sa marge", function()
			local p = { Vector3.new(0, 0, 0), Vector3.new(10, 0, 0), Vector3.new(0, 0, 10) }
			local v = RidgeCheck.shrink(p, Vector3.new(0, 1, 0), { 1, 0, 0 })
			-- côté 1 (x de 0 à 10, z = 0) reculé de 1 vers +z ; les deux autres en place
			T.expectNear(v[1].Z, 1, 1e-6)
			T.expectNear(v[2].Z, 1, 1e-6)
			T.expectNear(v[1].X, 0, 1e-6)
			T.expect(RidgeCheck.shrink(p, Vector3.new(0, 1, 0), { 6, 6, 6 }) == nil, "triangle disparu")
			-- même triangle tourné dans l'autre sens par rapport à n : mesuré aussi (régression)
			T.expect(RidgeCheck.shrink(p, Vector3.new(0, -1, 0), { 1, 0, 0 }) ~= nil, "sens indifférent")
		end)

		T.it("mesure toutes les facettes, quel que soit leur sens", function()
			local r = RidgeCheck.measure(tris, solids())
			T.expectEqual(r.skipped, 0)
		end)
	end)
end
