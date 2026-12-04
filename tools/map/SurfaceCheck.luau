--!nocheck
-- SurfaceCheck.luau
-- Contrôle des faces de surf d'une map générée brush par brush (#657, Ski2, cf. docs/maps.md « Ski2 ») : compare les
-- pièces posées (boîtes et coins, format RampCheck.box) aux faces de surf du relevé, sans Studio.
--   1. Faces pleines : sur chaque face de surf, une grille de points (STEP) ; de chaque point, un rayon part de H studs
--      au-dessus, le long de la normale. Le premier contact doit être à moins de TOL de la face : plus haut c'est un
--      rebord, plus bas ou rien c'est un trou. Un point recouvert par un autre solide du relevé (brushes qui se
--      chevauchent : la surface est ailleurs) ou sous un autre solide à moins de H n'est pas mesuré.
--   2. Rien en travers dans l'épaisseur où l'on s'enfonce : le même rayon continue jusqu'à SINK sous la face. Une pièce
--      qui n'est pas du surf (mur, sol), entrée dans l'épaisseur d'une pièce de surf et qui s'arrête à moins de
--      ACROSS_REACH dans le sens du surf (horizontal, dans le plan de la face), y a une face en travers que le joueur, enfoncé de ~0,3 stud à
--      l'atterrissage, accroche (règle RampEdges, docs/maps.md « Rampes de surf : surface continue »). Au dos de la
--      peau (0,6 stud), la pièce suivante peut commencer.
--   3. Jointures : là où une face de surf touche celle d'un autre brush (bord à moins de JOIN_GAP d'elle), des rayons
--      sont tirés de part et d'autre du bord, tous le long de la normale moyenne : la hauteur doit être continue. Le
--      saut entre les deux côtés (droites prolongées jusqu'au bord) est une marche ; un côté sans contact est une fente.
-- Arithmétique pure (Vector3 de Lune ou du moteur pour les faces, nombres pour les rayons). Testé :
-- tests/specs/BrushSkin.spec.luau (describe « SurfaceCheck.measure »).
-- Face : { pts = { Vector3 } (polygone convexe), n = Vector3 (normale sortante unitaire), brush = identifiant }.
-- Solide : { brush = identifiant, planes = { { n = Vector3, d = number } } } (intérieur : n·p ≤ d).
-- Boîte : RampCheck.box plus `surf` (pièce de surf) et `label` (texte du bilan).


local roblox = if Vector3 then nil else require("@lune/roblox")
local V3 = if roblox then roblox.Vector3 else Vector3

local SurfaceCheck = {}

SurfaceCheck.STEP = 0.5 -- studs entre deux rayons sur une face
SurfaceCheck.MARGIN = 0.1 -- studs : les points restent à cette distance des bords de la face
SurfaceCheck.H = 1.5 -- studs au-dessus de la face d'où partent les rayons
SurfaceCheck.TOL = 0.05 -- studs : écart toléré entre le premier contact et la face
SurfaceCheck.SINK = 0.6 -- studs : profondeur sous la surface où aucune pièce autre que du surf ne doit commencer
-- studs : les entrées plus profondes que SINK − SKIN_BACK sont le dos de la peau de surf elle-même (0,6 stud, ou moins
-- sous un brush mince) : la pièce suivante commence là, comme derrière la peau de RampEdges
SurfaceCheck.SKIN_BACK = 0.05
SurfaceCheck.REACH = 0.35 -- studs : enfoncement du joueur à l'atterrissage (~0,33) ; une pièce enfouie plus bas ne se touche pas
SurfaceCheck.COVER = 0.002 -- studs : un point décollé de ça et dans un autre solide est recouvert (surface ailleurs)
SurfaceCheck.JOIN_GAP = 0.6 -- studs : écart maximal entre le plan prolongé d'une face et la face voisine d'une jointure
-- studs : un point à JOIN_PROBE au-delà du bord, à au moins JOIN_IN à l'intérieur d'une autre face de surf (même sens),
-- fait du bord une jointure (une fente plus large que JOIN_PROBE − JOIN_IN n'est pas vue comme une jointure)
SurfaceCheck.JOIN_PROBE = 0.7
SurfaceCheck.JOIN_IN = 0.05
SurfaceCheck.JOIN_COS = math.cos(math.rad(35)) -- pli maximal d'une jointure
SurfaceCheck.JOIN_STEP = 1 -- studs entre deux mesures le long d'une jointure
SurfaceCheck.JOIN_OFFSETS = { 0.05, 0.1 } -- studs de part et d'autre du bord (deux points : droite prolongée)
SurfaceCheck.STEP_TOL = 0.02 -- studs : au-delà, le saut à une jointure est une marche
SurfaceCheck.ACROSS_REACH = 1 -- studs : une pièce enfouie qui s'arrête à moins de ça dans le sens du surf y a une face en travers
SurfaceCheck.SEAM = 0.002 -- studs : décalage d'un rayon relancé après être passé entre deux coins

local EPS = 1e-9

-- Cette méthode permet de calculer l'intervalle [entrée, sortie] d'un rayon (o + t·d, 0 ≤ t ≤ maxT) dans une boîte ou un
-- coin, et la normale (monde) de la face d'entrée ; nil s'il la manque.
function SurfaceCheck.rayInterval(b, ox, oy, oz, dx, dy, dz, maxT)
	if b.planes then
		return SurfaceCheck.convexInterval(b.planes, ox, oy, oz, dx, dy, dz, maxT)
	end
	local rx, ry, rz = ox - b.px, oy - b.py, oz - b.pz
	local lo1, lo2, lo3 = rx * b.xx + ry * b.xy + rz * b.xz, rx * b.yx + ry * b.yy + rz * b.yz, rx * b.zx + ry * b.zy + rz * b.zz
	local ld1, ld2, ld3 = dx * b.xx + dy * b.xy + dz * b.xz, dx * b.yx + dy * b.yy + dz * b.yz, dx * b.zx + dy * b.zy + dz * b.zz
	local tmin, tmax = 0, maxT
	-- normale locale d'entrée (n1, n2, n3)
	local n1, n2, n3 = 0, 0, 0
	local o = { lo1, lo2, lo3 }
	local d = { ld1, ld2, ld3 }
	local h = { b.sx / 2, b.sy / 2, b.sz / 2 }
	for a = 1, 3 do
		local oa, da, ha = o[a], d[a], h[a]
		if math.abs(da) < EPS then
			if oa < -ha or oa > ha then
				return nil
			end
		else
			local t1, t2 = (-ha - oa) / da, (ha - oa) / da
			local s = -1
			if t1 > t2 then
				t1, t2 = t2, t1
				s = 1
			end
			if t1 > tmin then
				tmin = t1
				n1, n2, n3 = 0, 0, 0
				if a == 1 then
					n1 = s
				elseif a == 2 then
					n2 = s
				else
					n3 = s
				end
			end
			if t2 < tmax then
				tmax = t2
			end
			if tmin > tmax then
				return nil
			end
		end
	end
	if b.wedge then
		-- demi-espace f(q) = q.y·sz − q.z·sy ≤ 0 (pente du coin)
		local fo = lo2 * b.sz - lo3 * b.sy
		local fd = ld2 * b.sz - ld3 * b.sy
		if math.abs(fd) < EPS then
			if fo > 0 then
				return nil
			end
		elseif fd > 0 then
			tmax = math.min(tmax, -fo / fd)
		else
			local t = -fo / fd
			if t > tmin then
				tmin = t
				local l = math.sqrt(b.sz * b.sz + b.sy * b.sy)
				n1, n2, n3 = 0, b.sz / l, -b.sy / l
			end
		end
		if tmin > tmax then
			return nil
		end
	end
	return tmin,
		tmax,
		n1 * b.xx + n2 * b.yx + n3 * b.zx,
		n1 * b.xy + n2 * b.yy + n3 * b.zy,
		n1 * b.xz + n2 * b.yz + n3 * b.zz
end

-- Cette méthode permet de calculer l'intervalle [entrée, sortie] d'un rayon dans un solide convexe (plans { n, d },
-- intérieur n·p ≤ d) et la normale de la face d'entrée ; nil s'il le manque. Sert à mesurer le relevé lui-même.
function SurfaceCheck.convexInterval(planes, ox, oy, oz, dx, dy, dz, maxT)
	local tmin, tmax = 0, maxT
	local en = nil
	for _, pl in planes do
		local n = pl.n
		local num = pl.d - (n.X * ox + n.Y * oy + n.Z * oz)
		local den = n.X * dx + n.Y * dy + n.Z * dz
		if math.abs(den) < EPS then
			if num < 0 then
				return nil
			end
		elseif den < 0 then
			local t = num / den
			if t > tmin then
				tmin, en = t, n
			end
		else
			tmax = math.min(tmax, num / den)
		end
		if tmin > tmax then
			return nil
		end
	end
	if not en then
		return tmin, tmax, 0, 0, 0
	end
	return tmin, tmax, en.X, en.Y, en.Z
end

-- Cette méthode permet de dire si un point est dans un solide du relevé (marge `eps` vers l'intérieur).
function SurfaceCheck.inside(solid, p, eps)
	for _, pl in solid.planes do
		if pl.n:Dot(p) > pl.d - eps then
			return false
		end
	end
	return true
end

-- Cette méthode permet de ranger les solides du relevé dans une grille (boîte englobante) lorsqu'on teste beaucoup de
-- points contre eux.
local function solidIndex(solids)
	local cell, grid = 16, {}
	for i, s in solids do
		local lo, hi = s.lo, s.hi
		for ix = math.floor(lo.X / cell), math.floor(hi.X / cell) do
			for iy = math.floor(lo.Y / cell), math.floor(hi.Y / cell) do
				for iz = math.floor(lo.Z / cell), math.floor(hi.Z / cell) do
					local k = ((ix + 512) * 1024 + (iy + 512)) * 1024 + (iz + 512)
					grid[k] = grid[k] or {}
					table.insert(grid[k], i)
				end
			end
		end
	end
	return function(p, except, eps, except2)
		local k = ((math.floor(p.X / cell) + 512) * 1024 + (math.floor(p.Y / cell) + 512)) * 1024
			+ (math.floor(p.Z / cell) + 512)
		for _, i in grid[k] or {} do
			local s = solids[i]
			if s.brush ~= except and s.brush ~= except2 and SurfaceCheck.inside(s, p, eps) then
				return s
			end
		end
		return nil
	end
end

-- Cette méthode permet de donner le repère d'une face (origine au premier sommet, u et v orthonormés dans son plan) et
-- son polygone en coordonnées (u, v) relatives à l'origine : des coordonnées absolues (map décalée de plusieurs
-- milliers de studs) multiplieraient l'arrondi des normales du relevé (5 décimales) jusqu'à des dixièmes de stud.
local function frameOf(face)
	if face._frame then
		return table.unpack(face._frame)
	end
	local n = face.n.Unit
	local o = face.pts[1]
	local e = face.pts[2] - o
	local u = (e - n * e:Dot(n)).Unit
	local v = n:Cross(u)
	local poly = {}
	for _, p in face.pts do
		local r = p - o
		table.insert(poly, { r:Dot(u), r:Dot(v) })
	end
	face._frame = { u, v, poly, o, n }
	return u, v, poly, o, n
end

-- Cette méthode permet de donner la distance signée d'un point (u, v) au bord d'un polygone convexe (positive dedans).
local function insideDist(poly, x, y)
	local m = #poly
	-- sens de rotation du polygone
	local area = 0
	for i = 1, m do
		local a, b = poly[i], poly[i % m + 1]
		area += a[1] * b[2] - b[1] * a[2]
	end
	local sgn = if area >= 0 then 1 else -1
	local best = math.huge
	for i = 1, m do
		local a, b = poly[i], poly[i % m + 1]
		local ex, ey = b[1] - a[1], b[2] - a[2]
		local l = math.sqrt(ex * ex + ey * ey)
		if l > 1e-9 then
			local dd = sgn * (ex * (y - a[2]) - ey * (x - a[1])) / l
			best = math.min(best, dd)
		end
	end
	return best
end

-- Cette méthode permet de ranger les boîtes dans une grille fine (cellules de FINE studs, boîte englobante alignée)
-- lorsqu'on tire beaucoup de rayons courts ; renvoie la fonction qui liste les boîtes touchant une boîte (lo, hi).
SurfaceCheck.FINE = 6
local function fineIndex(boxes)
	local cell, grid, aabb = SurfaceCheck.FINE, {}, {}
	for i, b in boxes do
		local hx = math.abs(b.xx) * b.sx / 2 + math.abs(b.yx) * b.sy / 2 + math.abs(b.zx) * b.sz / 2
		local hy = math.abs(b.xy) * b.sx / 2 + math.abs(b.yy) * b.sy / 2 + math.abs(b.zy) * b.sz / 2
		local hz = math.abs(b.xz) * b.sx / 2 + math.abs(b.yz) * b.sy / 2 + math.abs(b.zz) * b.sz / 2
		local a = { b.px - hx, b.py - hy, b.pz - hz, b.px + hx, b.py + hy, b.pz + hz }
		aabb[i] = a
		for ix = math.floor(a[1] / cell), math.floor(a[4] / cell) do
			for iy = math.floor(a[2] / cell), math.floor(a[5] / cell) do
				for iz = math.floor(a[3] / cell), math.floor(a[6] / cell) do
					local k = ((ix + 2048) * 4096 + (iy + 2048)) * 4096 + (iz + 2048)
					local list = grid[k]
					if not list then
						list = {}
						grid[k] = list
					end
					table.insert(list, i)
				end
			end
		end
	end
	local stamp, mark = 0, {}
	return function(x0, y0, z0, x1, y1, z1)
		stamp += 1
		local out = {}
		for ix = math.floor(x0 / cell), math.floor(x1 / cell) do
			for iy = math.floor(y0 / cell), math.floor(y1 / cell) do
				for iz = math.floor(z0 / cell), math.floor(z1 / cell) do
					for _, i in grid[((ix + 2048) * 4096 + (iy + 2048)) * 4096 + (iz + 2048)] or {} do
						if mark[i] ~= stamp then
							mark[i] = stamp
							local a = aabb[i]
							if a[1] <= x1 and a[4] >= x0 and a[2] <= y1 and a[5] >= y0 and a[3] <= z1 and a[6] >= z0 then
								table.insert(out, i)
							end
						end
					end
				end
			end
		end
		return out
	end
end

-- Cette méthode permet de lister les boîtes qui peuvent toucher le segment de `o` à `o - n·len` (marge `m`).
local function segmentCands(query, o, n, len, m)
	local ex, ey, ez = o.X - n.X * len, o.Y - n.Y * len, o.Z - n.Z * len
	return query(
		math.min(o.X, ex) - m,
		math.min(o.Y, ey) - m,
		math.min(o.Z, ez) - m,
		math.max(o.X, ex) + m,
		math.max(o.Y, ey) + m,
		math.max(o.Z, ez) + m
	)
end

-- Cette méthode permet de tirer un rayon le long de -n depuis `o` dans les boîtes `cands` ; renvoie la liste des
-- intervalles { tin, tout, box, nx, ny, nz } triée par entrée.
local function cast(boxes, cands, o, n, len)
	local out = {}
	for _, bi in cands do
		local tin, tout, nx, ny, nz = SurfaceCheck.rayInterval(boxes[bi], o.X, o.Y, o.Z, -n.X, -n.Y, -n.Z, len)
		if tin then
			table.insert(out, { tin, tout, bi, nx, ny, nz })
		end
	end
	table.sort(out, function(a, b)
		return a[1] < b[1]
	end)
	return out
end

-- Cette méthode permet de noter un défaut sur une pièce (pire écart et un point) dans un bilan.
local function blame(map, bi, h, at)
	local o = map[bi] or { count = 0, height = 0, at = at }
	o.count += 1
	if math.abs(h) > math.abs(o.height) then
		o.height, o.at = h, at
	end
	map[bi] = o
end

-- Cette méthode permet de mesurer les faces de surf `faces` contre les pièces `boxes`, le relevé étant `solids` ;
-- renvoie le bilan { samples, covered, holes, raised, buried, buriedShallow (à moins de REACH), holeAt, rebords = {[boîte] = ...}, enfouies = {...},
-- joints = { samples, steps, gaps, worst, at }, perFace = { [indice de face] = { holes, raised, buried } } }.
function SurfaceCheck.measure(faces, solids, boxes)
	local query = fineIndex(boxes)
	local inSolid = solidIndex(solids)
	local H, TOL, SINK, STEP = SurfaceCheck.H, SurfaceCheck.TOL, SurfaceCheck.SINK, SurfaceCheck.STEP
	local report = {
		samples = 0,
		covered = 0,
		holes = 0,
		raised = 0,
		buried = 0,
		buriedShallow = 0,
		holeAt = {},
		rebords = {},
		enfouies = {},
		enfouiesShallow = {},
		perFace = {},
		joints = { samples = 0, steps = 0, gaps = 0, worst = 0, at = {} },
	}
	for fi, face in faces do
		local u, v, poly, origin, n = frameOf(face)
		local travel = V3.new(0, 1, 0):Cross(n)
		travel = if travel.Magnitude > 1e-3 then travel.Unit else u
		local u0, u1, v0, v1 = math.huge, -math.huge, math.huge, -math.huge
		local cx, cy, cz, r = 0, 0, 0, 0
		for i, q in poly do
			u0, u1 = math.min(u0, q[1]), math.max(u1, q[1])
			v0, v1 = math.min(v0, q[2]), math.max(v1, q[2])
			cx += face.pts[i].X / #poly
			cy += face.pts[i].Y / #poly
			cz += face.pts[i].Z / #poly
		end
		for _, p in face.pts do
			r = math.max(r, math.sqrt((p.X - cx) ^ 2 + (p.Y - cy) ^ 2 + (p.Z - cz) ^ 2))
		end
		local stats = { holes = 0, raised = 0, buried = 0, steps = 0, gaps = 0 }
		report.perFace[fi] = stats
		local nu = math.max(1, math.ceil((u1 - u0) / STEP))
		local nv = math.max(1, math.ceil((v1 - v0) / STEP))
		for i = 0, nu do
			for j = 0, nv do
				local a, b = u0 + (u1 - u0) * i / nu, v0 + (v1 - v0) * j / nv
				if insideDist(poly, a, b) >= SurfaceCheck.MARGIN then
					local p = origin + u * a + v * b
					if inSolid(p + n * SurfaceCheck.COVER, face.brush, 0) or inSolid(p + n * H, nil, 0.01) then
						report.covered += 1
					else
						report.samples += 1
						local hits = nil
						local cands = segmentCands(query, p + n * H, n, H + SINK + 0.5, 0.01)
						for _, off in { { 0, 0 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
							local o = p + n * H + u * (off[1] * SurfaceCheck.SEAM) + v * (off[2] * SurfaceCheck.SEAM)
							hits = cast(boxes, cands, o, n, H + SINK + 0.5)
							if hits[1] and math.abs(H - hits[1][1]) <= TOL then
								break
							end
						end
						local first = hits[1]
						if not first or H - first[1] < -TOL then
							report.holes += 1
							stats.holes += 1
							if #report.holeAt < 8 then
								table.insert(report.holeAt, p)
							end
						elseif H - first[1] > TOL then
							report.raised += 1
							stats.raised += 1
							blame(report.rebords, first[3], H - first[1], p)
						end
						for _, hit in hits do
							local depth = hit[1] - H
							-- face en travers du sens du surf (horizontal, dans le plan de la face) à moins de ACROSS_REACH
							-- du point d'entrée : c'est elle qu'on accroche en glissant ; une pièce qui longe le rail (dos
							-- de la crête) n'en a pas près de là
							local across = false
							local q = p + n * (H - hit[1] - 0.01)
							for _, sg in { 1, -1 } do
								local d = travel * sg
								local tin, tout = SurfaceCheck.rayInterval(
									boxes[hit[3]],
									q.X,
									q.Y,
									q.Z,
									d.X,
									d.Y,
									d.Z,
									SurfaceCheck.ACROSS_REACH
								)
								if tin and tout < SurfaceCheck.ACROSS_REACH then
									across = true
								end
							end
							-- dans l'épaisseur d'une pièce de surf (pas au dos de la peau, où la pièce suivante commence)
							local inSkin = false
							for _, s in hits do
								if boxes[s[3]].surf and s[1] < hit[1] - 1e-3 and s[2] > hit[1] + SurfaceCheck.SKIN_BACK then
									inSkin = true
									break
								end
							end
							if depth > TOL and depth < SINK and across and inSkin and not boxes[hit[3]].surf then
								report.buried += 1
								stats.buried += 1
								if depth < SurfaceCheck.REACH then
									report.buriedShallow += 1
									blame(report.enfouiesShallow, hit[3], -depth, p)
								end
								blame(report.enfouies, hit[3], -depth, p)
								break
							end
						end
					end
				end
			end
		end
	end
	SurfaceCheck.joints(faces, boxes, query, report, inSolid)
	-- défauts de jointure du pire au moins grave
	table.sort(report.joints.at, function(a, b)
		return a[2] > b[2]
	end)
	return report
end

-- Cette méthode permet de mesurer la hauteur de la surface posée (premier contact, le long de -n depuis H au-dessus du
-- plan de référence passant par `p`) ; nil si rien sous le point.
local function heightAt(boxes, query, p, n)
	local H = SurfaceCheck.H
	local o = p + n * H
	local cands = segmentCands(query, o, n, H + 1, 0.01)
	local best = nil
	for _, bi in cands do
		local tin = SurfaceCheck.rayInterval(boxes[bi], o.X, o.Y, o.Z, -n.X, -n.Y, -n.Z, H + 1)
		if tin and (not best or tin < best) then
			best = tin
		end
	end
	return if best then H - best else nil
end

-- Cette méthode permet de mesurer la continuité de la surface posée aux jointures entre faces de surf de brushes
-- différents (saut entre les deux côtés du bord, droites prolongées jusqu'au bord) et de l'ajouter au bilan.
function SurfaceCheck.joints(faces, boxes, query, report, inSolid)
	local J = report.joints
	-- faces rangées par cellule (centre) pour trouver la voisine d'un bord
	local cell, grid = 24, {}
	for fi, f in faces do
		local lo, hi = V3.new(math.huge, math.huge, math.huge), V3.new(-math.huge, -math.huge, -math.huge)
		for _, p in f.pts do
			lo, hi = lo:Min(p), hi:Max(p)
		end
		f._lo, f._hi = lo, hi
		for ix = math.floor(lo.X / cell), math.floor(hi.X / cell) do
			for iy = math.floor(lo.Y / cell), math.floor(hi.Y / cell) do
				for iz = math.floor(lo.Z / cell), math.floor(hi.Z / cell) do
					local k = ((ix + 512) * 1024 + (iy + 512)) * 1024 + (iz + 512)
					grid[k] = grid[k] or {}
					table.insert(grid[k], fi)
				end
			end
		end
	end
	-- Cette méthode permet de trouver la face de surf d'un autre brush qui prolonge `fa` au point `q` (au-delà de son bord).
	local function neighbour(fa, q)
		local k = ((math.floor(q.X / cell) + 512) * 1024 + (math.floor(q.Y / cell) + 512)) * 1024
			+ (math.floor(q.Z / cell) + 512)
		for _, fi in grid[k] or {} do
			local f = faces[fi]
			if f.brush ~= fa.brush and f.n:Dot(fa.n) >= SurfaceCheck.JOIN_COS then
				local dist = (q - f.pts[1]):Dot(f.n)
				if math.abs(dist) <= SurfaceCheck.JOIN_GAP then
					local u, v, poly, o = frameOf(f)
					local proj = q - f.n * dist - o
					if insideDist(poly, proj:Dot(u), proj:Dot(v)) >= SurfaceCheck.JOIN_IN then
						return f
					end
				end
			end
		end
		return nil
	end
	local offs = SurfaceCheck.JOIN_OFFSETS
	for fi, fa in faces do
		local stats = report.perFace[fi]
		local m = #fa.pts
		local c = V3.zero
		for _, p in fa.pts do
			c += p / m
		end
		for e = 1, m do
			local a, b = fa.pts[e], fa.pts[e % m + 1]
			local len = (b - a).Magnitude
			if len > 0.5 then
				local t = (b - a) / len
				local w = fa.n:Cross(t)
				if w:Dot(c - a) < 0 then
					w = -w
				end
				local k = math.max(1, math.floor((len - 0.4) / SurfaceCheck.JOIN_STEP))
				for s = 0, k do
					local e0 = a + t * (0.2 + (len - 0.4) * s / k)
					local fb = neighbour(fa, e0 - w * SurfaceCheck.JOIN_PROBE)
					-- jointure enfouie dans un troisième solide : la surface est la sienne, pas celle des deux faces
					local nm0 = (fa.n + (fb and fb.n or fa.n)).Unit
					if fb and (inSolid(e0 + nm0 * SurfaceCheck.COVER, fa.brush, -0.01, fb.brush) or inSolid(e0 + fa.n * SurfaceCheck.COVER, fa.brush, -0.01, fb.brush)) then
						fb = nil
					end
					if fb then
						local nm = (fa.n + fb.n).Unit
						-- hauteurs le long de nm, de part et d'autre du bord, puis droites prolongées jusqu'au bord
						local left, right = {}, {}
						for _, d in offs do
							table.insert(left, { d, heightAt(boxes, query, e0 + w * d, nm) })
							table.insert(right, { -d, heightAt(boxes, query, e0 - w * d, nm) })
						end
						J.samples += 1
						-- Cette méthode permet de prolonger jusqu'au bord la droite des deux premières hauteurs mesurées.
						local function extrap(pts)
							local p1, p2 = pts[1], pts[2]
							if not p1[2] or not p2[2] then
								return nil
							end
							return p1[2] - (p2[2] - p1[2]) / (p2[1] - p1[1]) * p1[1]
						end
						local hl, hr = extrap(left), extrap(right)
						if not hl or not hr then
							J.gaps += 1
							stats.gaps += 1
							table.insert(J.at, { e0, math.huge })
						else
							local jump = math.abs(hl - hr)
							if jump > SurfaceCheck.STEP_TOL then
								J.steps += 1
								stats.steps += 1
								J.worst = math.max(J.worst, jump)
								table.insert(J.at, { e0, jump })
							end
						end
					end
				end
			end
		end
	end
end

return SurfaceCheck
