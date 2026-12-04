return function(T, Loader)
	local loader = Loader.new()
	local BrushSkin = loader:require("tools/map/BrushSkin")
	local SurfaceCheck = loader:require("tools/map/SurfaceCheck")

	-- Cette méthode permet de construire un brush boîte alignée (min, max) au format de BrushSkin (plans et faces).
	local function boxBrush(id, lo, hi)
		local planes, faces = {}, {}
		local axes = { Vector3.new(1, 0, 0), Vector3.new(0, 1, 0), Vector3.new(0, 0, 1) }
		for _, a in axes do
			for _, sgn in { -1, 1 } do
				local n = a * sgn
				local d = if sgn > 0 then n:Dot(hi) else n:Dot(lo)
				table.insert(planes, { n = n, d = d })
				-- face : les 4 coins de la boîte sur ce plan, dans l'ordre
				local u = if math.abs(a.X) > 0 then Vector3.new(0, 1, 0) else Vector3.new(1, 0, 0)
				local v = n:Cross(u)
				local c = (lo + hi) / 2 + n * (math.abs(a:Dot(hi - lo)) / 2)
				local hu = math.abs(u:Dot(hi - lo)) / 2
				local hv = math.abs(v:Dot(hi - lo)) / 2
				table.insert(faces, {
					n = n,
					pts = { c - u * hu - v * hv, c + u * hu - v * hv, c + u * hu + v * hv, c - u * hu + v * hv },
				})
			end
		end
		return { id = id, planes = planes, faces = faces }
	end

	-- Cette méthode permet d'additionner les aires de morceaux de polygones.
	local function totalArea(pieces)
		local a = 0
		for _, p in pieces do
			a += math.abs(BrushSkin.area(p))
		end
		return a
	end

	T.describe("BrushSkin.subtract", function()
		T.it("retire un carré intérieur et garde le reste en morceaux convexes", function()
			local outer = { { 0, 0 }, { 10, 0 }, { 10, 10 }, { 0, 10 } }
			local hps = { { 1, 0, 6 }, { -1, 0, -4 }, { 0, 1, 6 }, { 0, -1, -4 } } -- 4 ≤ x ≤ 6, 4 ≤ y ≤ 6
			local pieces = BrushSkin.subtract(outer, hps)
			T.expectNear(totalArea(pieces), 96, 1e-6)
			for _, p in pieces do
				T.expect(BrushSkin.area(p) > 0)
			end
		end)

		T.it("rend le polygone entier quand la partie retirée est vide", function()
			local outer = { { 0, 0 }, { 10, 0 }, { 10, 10 }, { 0, 10 } }
			local pieces = BrushSkin.subtract(outer, { { 1, 0, -1 } }) -- x ≤ -1 : hors du polygone
			T.expectEqual(#pieces, 1)
			T.expectNear(totalArea(pieces), 100, 1e-6)
		end)
	end)

	T.describe("BrushSkin.exposed", function()
		T.it("retire d'une face la partie dans un autre brush", function()
			local a = boxBrush(1, Vector3.new(0, 0, 0), Vector3.new(10, 2, 10))
			local b = boxBrush(2, Vector3.new(5, 1, -1), Vector3.new(12, 4, 11)) -- recouvre la moitié du dessus de a
			local top = a.faces[4] -- +Y
			T.expectEqual(top.n.Y, 1)
			local pieces = BrushSkin.exposed(top, a, { b })
			T.expectNear(totalArea(pieces), 50, 1e-6)
		end)

		T.it("retire les deux faces d'un contact (faces confondues de sens opposé)", function()
			local a = boxBrush(1, Vector3.new(0, 0, 0), Vector3.new(4, 4, 4))
			local b = boxBrush(2, Vector3.new(4, 0, 0), Vector3.new(8, 4, 4))
			local pieces = BrushSkin.exposed(a.faces[2], a, { b }) -- +X de a, contre -X de b
			T.expectEqual(#pieces, 0)
			pieces = BrushSkin.exposed(b.faces[1], b, { a })
			T.expectEqual(#pieces, 0)
		end)

		T.it("garde une seule de deux faces confondues de même sens (plus petit identifiant)", function()
			local a = boxBrush(1, Vector3.new(0, 0, 0), Vector3.new(6, 2, 4))
			local b = boxBrush(2, Vector3.new(3, 0, 0), Vector3.new(9, 2, 4)) -- même dessus, chevauchement 3 × 4
			T.expectNear(totalArea(BrushSkin.exposed(a.faces[4], a, { b })), 24, 1e-6)
			T.expectNear(totalArea(BrushSkin.exposed(b.faces[4], b, { a })), 12, 1e-6)
		end)
	end)

	T.describe("BrushSkin.slabs", function()
		-- prisme en toit (crête vive de 60°) : x de 0 à 20 le long de la crête, section dans (y, z)
		local h = 4
		local w = h * math.tan(math.rad(30))
		local nL = Vector3.new(0, math.sin(math.rad(30)), -math.cos(math.rad(30)))
		local nR = Vector3.new(0, nL.Y, -nL.Z)
		local planes = {
			{ n = nL, d = nL:Dot(Vector3.new(0, h, 0)) },
			{ n = nR, d = nR:Dot(Vector3.new(0, h, 0)) },
			{ n = Vector3.new(0, -1, 0), d = 0 },
			{ n = Vector3.new(-1, 0, 0), d = 0 },
			{ n = Vector3.new(1, 0, 0), d = 20 },
		}
		local roof = { id = 1, planes = planes }
		local function inUnion(p)
			return BrushSkin.inside(roof, p, BrushSkin.INSIDE_EPS)
		end
		-- Cette méthode permet de dire qu'aucun autre solide ne prolonge le toit.
		local function noOthers()
			return false
		end
		local face = {
			n = nL,
			pts = { Vector3.new(0, 0, -w), Vector3.new(20, 0, -w), Vector3.new(20, h, 0), Vector3.new(0, h, 0) },
		}

		T.it("pose une bande mince le long de la crête et aucune facette ne sort du toit", function()
			local pieces, o, u, v = BrushSkin.exposed(face, roof, {})
			T.expectEqual(#pieces, 1)
			local slabs = BrushSkin.slabs(pieces[1], o, u, v, face.n, BrushSkin.THICK, inUnion, planes, noOthers)
			local thin, thick = 0, 0
			for _, s in slabs do
				if s.thick < BrushSkin.THICK then
					thin += 1
				else
					thick += 1
				end
				-- coins du dessous de chaque facette (hors bandes minces) dans le toit
				if s.thick >= BrushSkin.THICK then
					for _, p in s.pts do
						T.expect(inUnion(p - face.n * s.thick))
					end
				end
			end
			T.expect(thin >= 1)
			T.expectEqual(thick, 1)
		end)

		T.it("couvre toute la face : coins de facettes et rayons depuis l'extérieur", function()
			local pieces, o, u, v = BrushSkin.exposed(face, roof, {})
			local area = 0
			local boxes = {}
			for _, s in BrushSkin.slabs(pieces[1], o, u, v, face.n, BrushSkin.THICK, inUnion, planes, noOthers) do
				for _, w2 in BrushSkin.slabWedges(s, face.n) do
					local cf, sz = w2.cframe, w2.size
					table.insert(boxes, {
						px = cf.Position.X,
						py = cf.Position.Y,
						pz = cf.Position.Z,
						xx = cf.XVector.X,
						xy = cf.XVector.Y,
						xz = cf.XVector.Z,
						yx = cf.YVector.X,
						yy = cf.YVector.Y,
						yz = cf.YVector.Z,
						zx = cf.ZVector.X,
						zy = cf.ZVector.Y,
						zz = cf.ZVector.Z,
						sx = sz.X,
						sy = sz.Y,
						sz = sz.Z,
						wedge = true,
						surf = true,
					})
				end
				local poly2 = {}
				for _, p in s.pts do
					local r = p - o
					table.insert(poly2, { r:Dot(u), r:Dot(v) })
				end
				area += math.abs(BrushSkin.area(poly2))
			end
			T.expect(area >= 20 * (h / math.cos(math.rad(30))) - 1e-3)
			local r = SurfaceCheck.measure({ { pts = face.pts, n = face.n, brush = 1 } }, {}, boxes)
			T.expect(r.samples > 100)
			T.expectEqual(r.holes, 0)
			T.expectEqual(r.raised, 0)
		end)
	end)

	-- Cette méthode permet de construire un prisme droit de section `section` (sommets { x, y } dans le sens direct),
	-- de z = 0 à z = len, au format de BrushSkin (plans et faces).
	local function prismBrush(id, section, len)
		local planes, faces = {}, {}
		local m = #section
		for i = 1, m do
			local p, q = section[i], section[i % m + 1]
			local dx, dy = q[1] - p[1], q[2] - p[2]
			local l = math.sqrt(dx * dx + dy * dy)
			local n = Vector3.new(dy / l, -dx / l, 0)
			local a, b = Vector3.new(p[1], p[2], 0), Vector3.new(q[1], q[2], 0)
			table.insert(planes, { n = n, d = n:Dot(a) })
			table.insert(faces, { n = n, pts = { a, b, b + Vector3.new(0, 0, len), a + Vector3.new(0, 0, len) } })
		end
		for _, z in { 0, len } do
			local n = Vector3.new(0, 0, if z == 0 then -1 else 1)
			table.insert(planes, { n = n, d = n.Z * z })
			local pts = {}
			for i = 1, m do
				local s = if z == 0 then section[m + 1 - i] else section[i]
				table.insert(pts, Vector3.new(s[1], s[2], z))
			end
			table.insert(faces, { n = n, pts = pts })
		end
		return { id = id, planes = planes, faces = faces }
	end

	-- Cette méthode permet de donner les sommets des coins d'une facette (WedgePart : dessous entier, dos en +Z).
	local function wedgeCorners(w)
		local out = {}
		local h = w.size / 2
		for _, sx in { -1, 1 } do
			for _, c in { { -1, -1 }, { -1, 1 }, { 1, 1 } } do
				table.insert(out, w.cframe * Vector3.new(sx * h.X, c[1] * h.Y, c[2] * h.Z))
			end
		end
		return out
	end

	-- Cette méthode permet de poser toutes les faces d'un brush en peau (surf épais, autres faces minces, comme
	-- build_ski2) : renvoie les facettes de chaque face { face, slabs }.
	local function skinOf(brush, others, inOthers)
		local out = {}
		-- Cette méthode permet de dire si un point est dans le brush ou l'un des voisins (marge `eps`).
		local function inUnion(p, eps)
			if BrushSkin.inside(brush, p, eps) then
				return true
			end
			for _, o in others do
				if BrushSkin.inside(o, p, eps) then
					return true
				end
			end
			return false
		end
		for fi, face in brush.faces do
			local thick = if fi == brush.surf then BrushSkin.THICK else 0.1
			local pieces, o, u, v = BrushSkin.exposed(face, brush, others)
			local slabs = {}
			for _, poly in pieces do
				for _, s in BrushSkin.slabs(poly, o, u, v, face.n, thick, inUnion, brush.planes, inOthers) do
					table.insert(slabs, s)
				end
			end
			table.insert(out, { face = face, slabs = slabs })
		end
		return out
	end

	-- Cette méthode permet d'additionner l'aire couverte par des facettes (polygones Vector3 d'une même face).
	local function slabArea(slabs)
		local a = 0
		for _, s in slabs do
			for k = 2, #s.pts - 1 do
				a += (s.pts[k] - s.pts[1]):Cross(s.pts[k + 1] - s.pts[1]).Magnitude / 2
			end
		end
		return a
	end

	-- Cette méthode permet de calculer l'aire d'une face (polygone convexe Vector3).
	local function faceArea(face)
		return slabArea({ { pts = face.pts } })
	end

	T.describe("BrushSkin.slabs, arêtes vives (#672)", function()
		-- lèvre de la première rampe de Ski2 (brush 774) : mur vertical (x = 0) et face de surf à 52°, crête de 38°
		local lip = prismBrush(774, { { -2.99, 0 }, { 0, 0 }, { 0, 3.84 } }, 60)
		lip.surf = 3 -- face de C à S

		T.it("aucun coin (cœur, bande, cran) ne sort du brush le long de la crête et du pied", function()
			local outside = 0
			for _, f in
				skinOf(lip, {}, function()
					return false
				end)
			do
				for _, s in f.slabs do
					for _, w in BrushSkin.slabWedges(s, f.face.n) do
						for _, p in wedgeCorners(w) do
							if not BrushSkin.inside(lip, p, 0.003) then
								outside += 1
							end
						end
					end
				end
			end
			T.expectEqual(outside, 0, "sommets de coins hors du brush")
		end)

		T.it("couvre chaque face jusqu'aux arêtes : les crans sont comblés", function()
			local notches = 0
			for _, f in
				skinOf(lip, {}, function()
					return false
				end)
			do
				T.expectNear(slabArea(f.slabs), faceArea(f.face), 1e-3, "aire posée = aire de la face")
				for _, s in f.slabs do
					if s.notch then
						notches += 1
					end
				end
			end
			T.expect(notches >= 2, "un cran de chaque côté de la crête")
		end)

		T.it("ne met pas en retrait une jointure où un voisin prolonge la face", function()
			-- même rail coupé à y = 2 : corps en dessous, lèvre au-dessus, la face de surf continue de l'un à l'autre
			local body = prismBrush(772, { { -3, 0 }, { 0, 0 }, { 0, 2 }, { -1.5, 2 } }, 60)
			local top = prismBrush(774, { { -1.5, 2 }, { 0, 2 }, { 0, 4 } }, 60)
			top.surf = 3
			-- Cette méthode permet de dire si un point est dans le corps (seul voisin de la lèvre).
			local function inBody(p, eps)
				return BrushSkin.inside(body, p, eps)
			end
			-- Cette méthode permet de dire si des facettes ont un cran au pied de la lèvre (y = 2 ; la crête est à y = 4).
			local function footNotch(slabs)
				for _, s in slabs do
					if s.notch and s.pts[1].Y < 3 then
						return true
					end
				end
				return false
			end
			local surf = skinOf(top, { body }, inBody)[3]
			T.expectNear(slabArea(surf.slabs), faceArea(surf.face), 1e-3)
			T.expect(not footNotch(surf.slabs), "pas de cran au pied de la lèvre (le corps la prolonge)")
			-- sans le corps, le pied de la lèvre est une arête vive : cran
			T.expect(
				footNotch(skinOf(top, {}, function()
					return false
				end)[3].slabs),
				"cran au pied d'une lèvre seule"
			)
		end)
	end)

	T.describe("SurfaceCheck.measure", function()
		local face = {
			n = Vector3.new(0, 1, 0),
			pts = { Vector3.new(0, 0, 0), Vector3.new(10, 0, 0), Vector3.new(10, 0, 10), Vector3.new(0, 0, 10) },
			brush = 1,
		}
		-- Cette méthode permet de donner une boîte alignée (format RampCheck.box) de centre c et de taille s.
		local function aligned(c, s, surf)
			return {
				px = c.X,
				py = c.Y,
				pz = c.Z,
				xx = 1,
				xy = 0,
				xz = 0,
				yx = 0,
				yy = 1,
				yz = 0,
				zx = 0,
				zy = 0,
				zz = 1,
				sx = s.X,
				sy = s.Y,
				sz = s.Z,
				wedge = false,
				surf = surf,
			}
		end

		T.it("ne voit ni trou ni rebord sur une dalle exacte", function()
			local r = SurfaceCheck.measure(
				{ face },
				{},
				{ aligned(Vector3.new(5, -0.3, 5), Vector3.new(10, 0.6, 10), true) }
			)
			T.expect(r.samples > 300)
			T.expectEqual(r.holes, 0)
			T.expectEqual(r.raised, 0)
			T.expectEqual(r.buried, 0)
		end)

		T.it("voit un trou là où la dalle manque, un rebord là où une pièce dépasse", function()
			local r = SurfaceCheck.measure({ face }, {}, {
				aligned(Vector3.new(2.5, -0.3, 5), Vector3.new(5, 0.6, 10), true),
				aligned(Vector3.new(7.5, 0.1, 5), Vector3.new(5, 0.6, 10), true),
			})
			T.expect(r.holes == 0)
			T.expect(r.raised > 50)
			r = SurfaceCheck.measure(
				{ face },
				{},
				{ aligned(Vector3.new(2.5, -0.3, 5), Vector3.new(5, 0.6, 10), true) }
			)
			T.expect(r.holes > 50)
		end)

		T.it("voit une pièce en travers du sens du surf dans l'épaisseur de la peau", function()
			local slope = {
				n = Vector3.new(0, 0.6, -0.8),
				pts = { Vector3.new(0, 0, 0), Vector3.new(10, 0, 0), Vector3.new(10, 8, 6), Vector3.new(0, 8, 6) },
				brush = 1,
			}
			-- peau : coin épais d'une dalle penchée, mur vertical en travers (normale ±X, le sens du surf) juste dessous
			local cf = CFrame.fromMatrix(Vector3.new(5, 4, 3) - slope.n * 0.3, Vector3.new(1, 0, 0), slope.n)
			local skin = {
				px = cf.Position.X,
				py = cf.Position.Y,
				pz = cf.Position.Z,
				xx = cf.XVector.X,
				xy = cf.XVector.Y,
				xz = cf.XVector.Z,
				yx = cf.YVector.X,
				yy = cf.YVector.Y,
				yz = cf.YVector.Z,
				zx = cf.ZVector.X,
				zy = cf.ZVector.Y,
				zz = cf.ZVector.Z,
				sx = 10,
				sy = 0.6,
				sz = 10,
				wedge = false,
				surf = true,
			}
			-- sommet du mur à 0,3 stud sous la surface (verticale), 0,18 le long de la normale
			local wall = aligned(Vector3.new(5.5, 3.5, 3), Vector3.new(1, 0.4, 1), false)
			local r = SurfaceCheck.measure({ slope }, {}, { skin, wall })
			T.expect(r.buried > 0)
		end)
	end)
end
