return function(T, Loader)
	local loader = Loader.new()
	local Ski2Smooth = loader:require("tools/map/Ski2Smooth")

	-- Cette méthode permet de construire un brush du relevé à partir de plans { n, d } ; `top` : normale de sa face de surf.
	local function solid(id, planes, centre, top)
		local b = Ski2Smooth.brush(id, planes, centre)
		assert(b, "solide vide")
		b.smooth = nil
		b.surf = {}
		for i, f in b.faces do
			if f.n[1] * top[1] + f.n[2] * top[2] + f.n[3] * top[3] > 0.9999 then
				table.insert(b.surf, i - 1)
			end
		end
		assert(#b.surf == 1, "face de surf introuvable")
		return b
	end

	-- Cette méthode permet de construire deux segments de rail aboutés en x = 0 (longs de 30, larges de 20 en z, épais de
	-- 5) dont les dessus font un pli de `deg` degrés : un creux si `deg` > 0, une crête sinon ; renvoie les deux brushes
	-- et les normales des dessus.
	local function joint(deg)
		local a = math.rad(deg / 2)
		local na, nb = { math.sin(a), math.cos(a), 0 }, { -math.sin(a), math.cos(a), 0 }
		local function segment(id, n, x0, x1)
			return solid(id, {
				{ n = n, d = 0 },
				{ n = { 0, -1, 0 }, d = 8 },
				{ n = { -1, 0, 0 }, d = -x0 },
				{ n = { 1, 0, 0 }, d = x1 },
				{ n = { 0, 0, -1 }, d = 0 },
				{ n = { 0, 0, 1 }, d = 20 },
			}, { (x0 + x1) / 2, -2, 10 }, n)
		end
		return { segment(1, na, -30, 0), segment(2, nb, 0, 30) }, na, nb
	end

	local function dot(a, b)
		return a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
	end

	T.describe("Ski2Smooth.polyhedron", function()
		T.it("construit un cube à partir de ses six plans", function()
			local verts, faces = Ski2Smooth.polyhedron({
				{ n = { 1, 0, 0 }, d = 1 },
				{ n = { -1, 0, 0 }, d = 1 },
				{ n = { 0, 1, 0 }, d = 1 },
				{ n = { 0, -1, 0 }, d = 1 },
				{ n = { 0, 0, 1 }, d = 1 },
				{ n = { 0, 0, -1 }, d = 1 },
			}, { 0, 0, 0 })
			T.expectEqual(#verts, 8)
			T.expectEqual(#faces, 6)
			for _, f in faces do
				T.expectEqual(#f.v, 4)
			end
		end)

		T.it("renvoie nil pour un solide vide ou non borné", function()
			T.expectEqual(
				Ski2Smooth.polyhedron({ { n = { 1, 0, 0 }, d = 0 }, { n = { -1, 0, 0 }, d = -1 } }, { 0, 0, 0 }),
				nil
			)
			T.expectEqual(
				Ski2Smooth.polyhedron({ { n = { 1, 0, 0 }, d = 1 }, { n = { 0, 1, 0 }, d = 1 } }, { 0, 0, 0 }),
				nil
			)
		end)
	end)

	T.describe("Ski2Smooth.build", function()
		T.it("arrondit un creux de 12° par des facettes d'au plus 2,5° d'écart", function()
			local brushes, na, nb = joint(12)
			local list, stats = Ski2Smooth.build(brushes)
			T.expectEqual(stats.valleys, 1)
			T.expectEqual(stats.filled, 1)
			T.expectEqual(stats.ridges, 0)
			T.expect(#list >= 6)
			-- normales des facettes de l'arc : entre celles des deux faces, rangées de l'une vers l'autre
			local arc = {}
			for _, b in list do
				for _, f in b.faces do
					if
						f.n[2] > 0.99
						and math.abs(f.n[3]) < 1e-6
						and dot(f.n, na) < 0.999999
						and dot(f.n, nb) < 0.999999
					then
						table.insert(arc, f.n[1])
					end
				end
			end
			table.sort(arc)
			T.expect(#arc >= 6)
			local prev = nb[1]
			for _, x in arc do
				T.expect(math.deg(math.asin(x) - math.asin(prev)) <= 2.5)
				prev = x
			end
			T.expect(math.deg(math.asin(na[1]) - math.asin(prev)) <= 2.5)
		end)

		T.it("reste sous l'écart maximal, dans la largeur du rail, et ne laisse pas de lame", function()
			local brushes, na, nb = joint(12)
			local list, stats = Ski2Smooth.build(brushes)
			local fold = stats.joints[1]
			T.expect(fold.dev <= Ski2Smooth.MAX_DEV + 1e-6)
			for _, b in list do
				local deep = math.huge
				for _, v in b.verts do
					-- au-dessus des deux faces de moins que l'écart de l'arc
					T.expect(math.min(dot(na, v), dot(nb, v)) <= fold.dev + 1e-3)
					-- coupé par les flancs du rail (z de 0 à 20)
					T.expect(v[3] >= -1e-3 and v[3] <= 20 + 1e-3)
					deep = math.min(deep, math.max(dot(na, v), dot(nb, v)))
				end
				-- chaque solide descend sous le pli (facettes épaisses, pas de vide dessous)
				T.expect(deep <= -1)
			end
		end)

		T.it("laisse une crête et un pli de moins de MIN_KINK degrés", function()
			local ridge = joint(-12)
			local list, stats = Ski2Smooth.build(ridge)
			T.expectEqual(#list, 0)
			T.expectEqual(stats.valleys, 0)
			T.expectEqual(stats.ridges, 1)
			local flat = joint(2)
			local list2, stats2 = Ski2Smooth.build(flat)
			T.expectEqual(#list2, 0)
			T.expectEqual(stats2.valleys, 0)
		end)

		T.it("donne le même arc à deux brushes empilés sur la même jointure", function()
			-- corps (z de 0 à 16) et lèvre (z de 16 à 20) de chaque côté : quatre brushes, une seule jointure
			local a = math.rad(6)
			local na, nb = { math.sin(a), math.cos(a), 0 }, { -math.sin(a), math.cos(a), 0 }
			local function segment(id, n, x0, x1, z0, z1)
				return solid(id, {
					{ n = n, d = 0 },
					{ n = { 0, -1, 0 }, d = 8 },
					{ n = { -1, 0, 0 }, d = -x0 },
					{ n = { 1, 0, 0 }, d = x1 },
					{ n = { 0, 0, -1 }, d = -z0 },
					{ n = { 0, 0, 1 }, d = z1 },
				}, { (x0 + x1) / 2, -2, (z0 + z1) / 2 }, n)
			end
			local _, stats = Ski2Smooth.build({
				segment(1, na, -30, 0, 0, 16),
				segment(2, nb, 0, 30, 0, 16),
				segment(3, na, -30, 0, 16, 20),
				segment(4, nb, 0, 30, 16, 20),
			})
			T.expectEqual(stats.valleys, 1)
			T.expectNear(stats.joints[1].hi - stats.joints[1].lo, 20, 1e-3)
		end)
	end)
end
