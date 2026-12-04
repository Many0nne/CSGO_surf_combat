--!nocheck
-- Ski2Smooth.luau
-- Adoucissement des rails courbes de Ski2 (#663, cf. docs/maps.md « Ski2 ») : les courbes de l'original sont des
-- segments plats de 20 à 40 studs dont les pentes s'enchaînent par pas de 5 à 30°, ce qui cogne le surfeur.
-- Méthode : on cherche les plis sur la surface de l'union (parties à l'air des faces de surf, BrushSkin.exposed), pas
-- sur les brushes : un pli est une arête commune à deux morceaux à l'air de plans différents. Dans un creux (les deux
-- faces se voient), on ajoute des solides convexes qui remplissent le coin sous un arc tangent aux deux faces (Bézier
-- quadratique dont le point de contrôle est le pli), de la moitié de chaque segment au plus : deux arcs voisins se
-- rejoignent au milieu du segment, la courbe devient continue. Chaque solide est l'enveloppe convexe d'une corde de
-- l'arc, du pli et d'un point enfoncé sous le pli (facettes épaisses, jamais une lame), coupée aux deux bouts du pli par
-- les plans des brushes qui y passent (crête, bord du rail) : rien ne dépasse du rail.
-- Sortie au format du relevé (verts, faces { n, v (0-based) }, surf), marquée `smooth` : le générateur la pose en peau
-- de l'union. Arithmétique en doubles (triplets), Vector3 seulement pour BrushSkin. Testé : tests/specs/Ski2Smooth.spec.luau.

local roblox = if Vector3 then nil else require("@lune/roblox")
local V3 = if roblox then roblox.Vector3 else Vector3
local BrushSkin = require("./BrushSkin")

local Ski2Smooth = {}

Ski2Smooth.STEP = 2 -- degrés : écart visé entre deux facettes voisines de l'arc
Ski2Smooth.MIN_KINK = 4 -- degrés : un pli plus plat est laissé tel quel
Ski2Smooth.MAX_KINK = 40 -- degrés : au-delà, c'est un coin (mur, boucle), pas une courbe
Ski2Smooth.MAX_DEV = 1.0 -- studs : écart maximal entre l'arc et le pli d'origine
Ski2Smooth.EDGE_TOL = 0.06 -- studs : une arête à moins de ça du plan voisin est sur le pli
Ski2Smooth.MIN_LEN = 0.5 -- studs : longueur minimale d'un pli
Ski2Smooth.MIN_D = 0.75 -- studs : en dessous, l'arc est trop court pour valoir un solide
Ski2Smooth.REACH_MAX = 45 -- studs : portée maximale mesurée sur une face depuis le pli
Ski2Smooth.DEPTHS = { 1.6, 1.0, 0.6, 0.3 } -- studs : enfoncement du point bas sous le pli (le premier qui reste dans le rail)
Ski2Smooth.CAP_MIN = 0.35 -- sinus : un plan moins incliné que ça sur le pli ne le termine pas
Ski2Smooth.SINK_MIN = 0.7 -- sinus : un autre solide ne termine le pli que par une face presque perpendiculaire (mur, sol)
Ski2Smooth.FEATHER_SINK = 0.05 -- studs : enfoncement des deux bouts de l'arc sous les faces du pli
Ski2Smooth.END_GAP = 1 -- studs : écart toléré entre le bout d'une face et le bout du pli (segments décalés)
Ski2Smooth.CAP_TOL = 0.15 -- studs : distance d'un bout de pli au plan qui le termine
Ski2Smooth.CAP_SINK = 0.3 -- studs : enfoncement d'un arrondi dans le solide où son pli se termine
Ski2Smooth.CAP_REACH = 80 -- studs : longueur tirée au-delà d'un bout coupé par un plan
Ski2Smooth.JOINT_DIST = 1.5 -- studs : écart maximal entre les plis d'une même jointure (brushes empilés)
Ski2Smooth.SURF_MIN = 0.08 -- composante verticale de la normale d'une face de surf (comme le relevé)
Ski2Smooth.SURF_MAX = 0.7
Ski2Smooth.ID0 = 100000 -- identifiant du premier solide ajouté (au-dessus de ceux du relevé)

-- triplets { x, y, z } en doubles
local function sub(a, b)
	return { a[1] - b[1], a[2] - b[2], a[3] - b[3] }
end
local function axpy(a, s, b) -- a + s·b
	return { a[1] + s * b[1], a[2] + s * b[2], a[3] + s * b[3] }
end
local function dot(a, b)
	return a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
end
local function cross(a, b)
	return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
end
local function len(a)
	return math.sqrt(dot(a, a))
end
local function unit(a)
	local l = len(a)
	return { a[1] / l, a[2] / l, a[3] / l }
end

-- Cette méthode permet de couper un polygone 3D convexe par le demi-espace n·p ≤ d ; renvoie le morceau gardé.
local function clip3(poly, n, d)
	local out = {}
	local m = #poly
	for i = 1, m do
		local p, q = poly[i], poly[i % m + 1]
		local fp, fq = dot(n, p) - d, dot(n, q) - d
		if fp <= 1e-9 then
			table.insert(out, p)
		end
		if (fp < -1e-9 and fq > 1e-9) or (fp > 1e-9 and fq < -1e-9) then
			table.insert(out, axpy(p, fp / (fp - fq), sub(q, p)))
		end
	end
	return out
end

-- Cette méthode permet de construire le solide convexe borné par des plans { n, d } (intérieur n·p ≤ d) autour de
-- `centre` ; renvoie ses sommets et ses faces { n, v (indices 0-based, sens direct vu de dehors) }, ou nil s'il est vide
-- ou non borné. Une face garde la marque `arc` de son plan.
function Ski2Smooth.polyhedron(planes, centre)
	local R = 4000
	local verts, faces = {}, {}
	-- Cette méthode permet de retrouver ou d'ajouter un sommet (soudure à 1e-3).
	local function vertex(p)
		for i, q in verts do
			if math.abs(q[1] - p[1]) < 1e-3 and math.abs(q[2] - p[2]) < 1e-3 and math.abs(q[3] - p[3]) < 1e-3 then
				return i - 1
			end
		end
		table.insert(verts, p)
		return #verts - 1
	end
	for i, pl in planes do
		local n = pl.n
		local dup = false
		for j = 1, i - 1 do
			if dot(planes[j].n, n) > 1 - 1e-9 and math.abs(planes[j].d - pl.d) < 1e-6 then
				dup = true
				break
			end
		end
		if not dup then
			local bu = unit(cross(n, if math.abs(n[1]) < 0.9 then { 1, 0, 0 } else { 0, 1, 0 }))
			local bv = cross(n, bu)
			local c = axpy(centre, pl.d - dot(n, centre), n)
			local poly = {
				axpy(axpy(c, -R, bu), -R, bv),
				axpy(axpy(c, R, bu), -R, bv),
				axpy(axpy(c, R, bu), R, bv),
				axpy(axpy(c, -R, bu), R, bv),
			}
			for j, q in planes do
				if j ~= i then
					poly = clip3(poly, q.n, q.d)
					if #poly < 3 then
						break
					end
				end
			end
			if #poly >= 3 then
				local v = {}
				for _, p in poly do
					if
						math.abs(p[1] - centre[1]) > R / 2
						or math.abs(p[2] - centre[2]) > R / 2
						or math.abs(p[3] - centre[3]) > R / 2
					then
						return nil
					end
					local k = vertex(p)
					if v[#v] ~= k and v[1] ~= k then
						table.insert(v, k)
					end
				end
				if #v >= 3 then
					-- aire (somme des produits vectoriels) : une lame est écartée
					local a = { 0, 0, 0 }
					local p0 = verts[v[1] + 1]
					for k = 2, #v - 1 do
						a = axpy(a, 1, cross(sub(verts[v[k] + 1], p0), sub(verts[v[k + 1] + 1], p0)))
					end
					if len(a) / 2 > 1e-4 then
						table.insert(faces, { n = { n[1], n[2], n[3] }, v = v, arc = pl.arc })
					end
				end
			end
		end
	end
	if #faces < 4 then
		return nil
	end
	return verts, faces
end

-- Cette méthode permet de donner un solide au format du relevé (brush) à partir de ses plans ; nil s'il est vide.
function Ski2Smooth.brush(id, planes, centre)
	local verts, faces = Ski2Smooth.polyhedron(planes, centre)
	if not verts then
		return nil
	end
	local surf, steep = {}, nil
	for i, f in faces do
		if f.n[2] >= Ski2Smooth.SURF_MIN and f.n[2] <= Ski2Smooth.SURF_MAX then
			table.insert(surf, i - 1)
			local slope = math.deg(math.acos(math.min(1, f.n[2])))
			steep = if steep then math.max(steep, slope) else slope
		end
	end
	return {
		id = id,
		role = "solid",
		where = "arena",
		verts = verts,
		faces = faces,
		surf = surf,
		surfSlope = steep,
		smooth = true,
	}
end

-- Cette méthode permet de préparer un brush (boîte englobante, plans en triplets et en Vector3) lorsqu'on le teste
-- beaucoup.
local function prepare(b)
	local lo, hi = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
	for _, v in b.verts do
		for k = 1, 3 do
			lo[k], hi[k] = math.min(lo[k], v[k]), math.max(hi[k], v[k])
		end
	end
	local pt, pv = {}, {}
	for _, f in b.faces do
		local n = unit(f.n)
		local d = dot(n, b.verts[f.v[1] + 1])
		table.insert(pt, { n = n, d = d, id = b.id })
		table.insert(pv, { n = V3.new(n[1], n[2], n[3]), d = d })
	end
	return { b = b, lo = lo, hi = hi, pt = pt, pv = pv }
end

-- Cette méthode permet de dire si deux boîtes englobantes se touchent à `m` près.
local function boxesTouch(a, b, m)
	for k = 1, 3 do
		if a.lo[k] > b.hi[k] + m or b.lo[k] > a.hi[k] + m then
			return false
		end
	end
	return true
end

-- Cette méthode permet de dire si un point est dans l'un des brushes préparés (marge `eps` vers l'intérieur).
local function inUnion(infos, p, eps)
	for _, info in infos do
		if
			p[1] >= info.lo[1]
			and p[1] <= info.hi[1]
			and p[2] >= info.lo[2]
			and p[2] <= info.hi[2]
			and p[3] >= info.lo[3]
			and p[3] <= info.hi[3]
		then
			local inside = true
			for _, pl in info.pt do
				if dot(pl.n, p) > pl.d - eps then
					inside = false
					break
				end
			end
			if inside then
				return true
			end
		end
	end
	return false
end

-- Cette méthode permet de lister les morceaux à l'air des faces de surf (surface de l'union) : { info (brush), n, d,
-- pts (sens direct autour de n), lo, hi, c }.
function Ski2Smooth.pieces(infos)
	local out = {}
	for _, info in infos do
		local b = info.b
		if b.surf and #b.surf > 0 then
			local me = { id = b.id, planes = info.pv }
			local others = {}
			for _, o in infos do
				if o ~= info and boxesTouch(info, o, 0.1) then
					table.insert(others, { id = o.b.id, planes = o.pv })
				end
			end
			for _, s in b.surf do
				local f = b.faces[s + 1]
				local pts = {}
				for _, i in f.v do
					local t = b.verts[i + 1]
					table.insert(pts, V3.new(t[1], t[2], t[3]))
				end
				if #pts >= 3 then
					local n = unit(f.n)
					local polys, o, u, v = BrushSkin.exposed({ pts = pts, n = V3.new(n[1], n[2], n[3]) }, me, others)
					for _, poly in polys do
						if math.abs(BrushSkin.area(poly)) >= 0.02 then
							local P = {}
							local lo, hi = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
							local c = { 0, 0, 0 }
							for _, q in poly do
								local w = o + u * q[1] + v * q[2]
								local t = { w.X, w.Y, w.Z }
								table.insert(P, t)
								for k = 1, 3 do
									lo[k], hi[k] = math.min(lo[k], t[k]), math.max(hi[k], t[k])
								end
								c = axpy(c, 1 / #poly, t)
							end
							-- sens direct autour de n (pour les tests « point dans le morceau »)
							local a = { 0, 0, 0 }
							for k = 2, #P - 1 do
								a = axpy(a, 1, cross(sub(P[k], P[1]), sub(P[k + 1], P[1])))
							end
							if dot(a, n) < 0 then
								local rev = {}
								for k = #P, 1, -1 do
									table.insert(rev, P[k])
								end
								P = rev
							end
							table.insert(
								out,
								{ info = info, n = n, d = dot(n, b.verts[f.v[1] + 1]), pts = P, lo = lo, hi = hi, c = c }
							)
						end
					end
				end
			end
		end
	end
	return out
end

-- Cette méthode permet de donner l'intervalle (le long de u) des arêtes d'un morceau posées sur le plan (n, d), avec
-- les sommets de ses deux bouts, ou nil.
local function edgeInterval(piece, n, d, u)
	local lo, hi = math.huge, -math.huge
	local plo, phi = nil, nil
	local pts = piece.pts
	for i = 1, #pts do
		local p, q = pts[i], pts[i % #pts + 1]
		if
			math.abs(dot(n, p) - d) <= Ski2Smooth.EDGE_TOL
			and math.abs(dot(n, q) - d) <= Ski2Smooth.EDGE_TOL
			and len(sub(q, p)) > 0.05
		then
			for _, x in { p, q } do
				local s = dot(x, u)
				if s < lo then
					lo, plo = s, x
				end
				if s > hi then
					hi, phi = s, x
				end
			end
		end
	end
	if hi > lo then
		return lo, hi, plo, phi
	end
	return nil
end

-- Cette méthode permet de trouver les plis entre morceaux à l'air (arête commune, angle entre MIN_KINK et MAX_KINK) ;
-- renvoie des enregistrements { p, q (morceaux), base, u, lo, hi, kind ("valley" ou "ridge"), theta, wp, wq }.
function Ski2Smooth.folds(pieces)
	local out = {}
	local cosMin, cosMax = math.cos(math.rad(Ski2Smooth.MAX_KINK)), math.cos(math.rad(Ski2Smooth.MIN_KINK))
	for i = 1, #pieces do
		local p = pieces[i]
		for j = i + 1, #pieces do
			local q = pieces[j]
			if p.info ~= q.info and boxesTouch(p, q, 0.1) then
				local k = dot(p.n, q.n)
				if k < cosMax and k > cosMin then
					local u = unit(cross(p.n, q.n))
					local p0, p1, pa, pb = edgeInterval(p, q.n, q.d, u)
					local q0, q1, qa, qb = edgeInterval(q, p.n, p.d, u)
					if p0 and q0 then
						local lo, hi = math.max(p0, q0), math.min(p1, q1)
						-- bouts réels : sommets des faces (la droite calculée est imprécise quand le pli est faible)
						local elo, ehi = if p0 > q0 then pa else qa, if p1 < q1 then pb else qb
						if hi - lo >= Ski2Smooth.MIN_LEN then
							local a, b = (p.d - q.d * k) / (1 - k * k), (q.d - p.d * k) / (1 - k * k)
							local base = axpy({ a * p.n[1], a * p.n[2], a * p.n[3] }, b, q.n)
							local wp = unit(cross(p.n, u))
							if dot(wp, sub(p.c, base)) < 0 then
								wp = { -wp[1], -wp[2], -wp[3] }
							end
							local wq = unit(cross(q.n, u))
							if dot(wq, sub(q.c, base)) < 0 then
								wq = { -wq[1], -wq[2], -wq[3] }
							end
							local sp, sq = dot(wq, p.n), dot(wp, q.n)
							local kind = if sp > 0.01 and sq > 0.01
								then "valley"
								elseif sp < -0.01 and sq < -0.01 then "ridge"
								else nil
							if kind then
								table.insert(out, {
									p = p,
									q = q,
									base = base,
									u = u,
									lo = lo,
									hi = hi,
									kind = kind,
									theta = math.deg(math.acos(math.clamp(k, -1, 1))),
									wp = wp,
									wq = wq,
									elo = elo,
									ehi = ehi,
									-- bouts de l'arête de chaque face sur le pli (paramètre, sommet)
									pe = { lo = { p0, pa }, hi = { p1, pb } },
									qe = { lo = { q0, qa }, hi = { q1, qb } },
								})
							end
						end
					end
				end
			end
		end
	end
	return out
end

-- Cette méthode permet de regrouper les plis d'une même droite entre les mêmes plans qui se suivent (brushes empilés,
-- faces en plusieurs morceaux) ; renvoie des plis { kind, theta, base, u, lo, hi, na, nb, da, db, wa, wb, infos }.
function Ski2Smooth.clusters(folds)
	local parent = {}
	for i = 1, #folds do
		parent[i] = i
	end
	local function find(i)
		while parent[i] ~= i do
			parent[i] = parent[parent[i]]
			i = parent[i]
		end
		return i
	end
	-- Cette méthode permet de ramener un pli dans le sens d'un autre : renvoie ses plans (a, b) et son intervalle, ou nil
	-- s'il n'est pas sur la même droite entre les mêmes plans.
	local function aligned(f, g)
		if f.kind ~= g.kind then
			return nil
		end
		local s = dot(f.u, g.u)
		if math.abs(s) < 0.9999 then
			return nil
		end
		local dlt = sub(g.base, f.base)
		if len(axpy(dlt, -dot(dlt, f.u), f.u)) > 0.15 then
			return nil
		end
		local same = dot(f.p.n, g.p.n) > 0.99996 and dot(f.q.n, g.q.n) > 0.99996
		local swap = dot(f.p.n, g.q.n) > 0.99996 and dot(f.q.n, g.p.n) > 0.99996
		if not (same or swap) then
			return nil
		end
		local lo, hi = g.lo, g.hi
		if s < 0 then
			lo, hi = -g.hi, -g.lo
		end
		return swap, lo, hi
	end
	for i = 1, #folds do
		for j = i + 1, #folds do
			if find(i) ~= find(j) then
				local swap, lo, hi = aligned(folds[i], folds[j])
				if swap ~= nil and lo <= folds[i].hi + 0.5 and hi >= folds[i].lo - 0.5 then
					parent[find(j)] = find(i)
				end
			end
		end
	end
	local groups = {}
	for i, f in folds do
		local r = find(i)
		groups[r] = groups[r] or {}
		table.insert(groups[r], f)
	end
	local out = {}
	for _, g in groups do
		local f = g[1]
		local c = {
			kind = f.kind,
			theta = f.theta,
			base = f.base,
			u = f.u,
			lo = f.lo,
			hi = f.hi,
			na = f.p.n,
			nb = f.q.n,
			da = f.p.d,
			db = f.q.d,
			wa = f.wp,
			wb = f.wq,
			infos = {},
			ends = { lo = f.elo, hi = f.ehi },
			sideA = {},
			sideB = {},
			endsA = { lo = { math.huge }, hi = { -math.huge } },
			endsB = { lo = { math.huge }, hi = { -math.huge } },
		}
		local seen = {}
		for _, h in g do
			local swap, lo, hi = aligned(f, h)
			if lo then
				-- côté du pli que porte chaque brush (a : la face du premier pli du groupe)
				c.sideA[(if swap then h.q else h.p).info] = true
				c.sideB[(if swap then h.p else h.q).info] = true
				local flipped = dot(f.u, h.u) < 0
				-- bouts de chaque côté, ramenés dans le sens du premier pli
				for _, pair in { { c.endsA, if swap then h.qe else h.pe }, { c.endsB, if swap then h.pe else h.qe } } do
					local own, e = pair[1], pair[2]
					local a = if flipped then { -e.hi[1], e.hi[2] } else e.lo
					local b = if flipped then { -e.lo[1], e.lo[2] } else e.hi
					if a[1] < own.lo[1] then
						own.lo = a
					end
					if b[1] > own.hi[1] then
						own.hi = b
					end
				end
				if lo < c.lo then
					c.lo, c.ends.lo = lo, if flipped then h.ehi else h.elo
				end
				if hi > c.hi then
					c.hi, c.ends.hi = hi, if flipped then h.elo else h.ehi
				end
			end
			for _, piece in { h.p, h.q } do
				if not seen[piece.info] then
					seen[piece.info] = true
					table.insert(c.infos, piece.info)
				end
			end
		end
		table.insert(out, c)
	end
	table.sort(out, function(x, y)
		if x.base[1] ~= y.base[1] then
			return x.base[1] < y.base[1]
		end
		return x.lo < y.lo
	end)
	return out
end

-- Cette méthode permet de dire si un point du plan d'un morceau est dans ce morceau (marge `tol` dehors).
local function inPiece(piece, x, tol)
	local pts = piece.pts
	for i = 1, #pts do
		local a, b = pts[i], pts[i % #pts + 1]
		local inward = cross(piece.n, sub(b, a))
		local l = len(inward)
		if l > 1e-9 and dot(inward, sub(x, a)) / l < -tol then
			return false
		end
	end
	return true
end

-- Cette méthode permet de mesurer jusqu'où la surface à l'air continue dans le plan (n, d) depuis un pli, dans la
-- direction w (pas de 0,5 stud, au plus REACH_MAX) : la plus courte portée de trois positions le long du pli.
local function reach(pieces, fold, n, d, w)
	local cands = {}
	local mid = axpy(fold.base, (fold.lo + fold.hi) / 2, fold.u)
	local far = Ski2Smooth.REACH_MAX + (fold.hi - fold.lo) / 2 + 1
	for _, p in pieces do
		if
			dot(p.n, n) > 0.99996
			and math.abs(dot(n, p.c) - d) < 0.1
			and len(sub(p.c, mid)) < far + len(sub(p.hi, p.lo))
		then
			table.insert(cands, p)
		end
	end
	local best = math.huge
	local span = fold.hi - fold.lo
	for _, f in { 0.15, 0.5, 0.85 } do
		local start = axpy(fold.base, fold.lo + span * f, fold.u)
		local r, got = 0.25, 0
		while r <= Ski2Smooth.REACH_MAX do
			local x = axpy(start, r, w)
			local ok = false
			for _, p in cands do
				if inPiece(p, x, 0.03) then
					ok = true
					break
				end
			end
			if not ok then
				break
			end
			got = r
			r += 0.5
		end
		best = math.min(best, got)
	end
	return best
end

-- Cette méthode permet de calculer l'enveloppe convexe de points 2D { x, y } (chaîne monotone, sens direct).
local function hull2(points)
	local pts = table.clone(points)
	table.sort(pts, function(a, b)
		if a[1] ~= b[1] then
			return a[1] < b[1]
		end
		return a[2] < b[2]
	end)
	local function turn(o, a, b)
		return (a[1] - o[1]) * (b[2] - o[2]) - (a[2] - o[2]) * (b[1] - o[1])
	end
	local lower, upper = {}, {}
	for _, p in pts do
		while #lower >= 2 and turn(lower[#lower - 1], lower[#lower], p) <= 1e-12 do
			table.remove(lower)
		end
		table.insert(lower, p)
	end
	for i = #pts, 1, -1 do
		local p = pts[i]
		while #upper >= 2 and turn(upper[#upper - 1], upper[#upper], p) <= 1e-12 do
			table.remove(upper)
		end
		table.insert(upper, p)
	end
	table.remove(lower)
	table.remove(upper)
	for _, p in upper do
		table.insert(lower, p)
	end
	return lower
end

-- Cette méthode permet de regrouper les creux d'une même jointure du rail (brushes empilés dont les plans diffèrent un
-- peu : corps, lèvre de crête, semelle) : droites presque confondues, même angle, mêmes faces, intervalles qui se
-- suivent. Renvoie un creux par jointure, porté par son plus long pli (`mlo`, `mhi` : son intervalle propre), étendu à
-- tous (`lo`, `hi`), avec les bouts réels (`ends`) et les brushes concernés (`infos`, `member`).
function Ski2Smooth.joints(clusters)
	local list = {}
	for _, c in clusters do
		if c.kind == "valley" then
			table.insert(list, c)
		end
	end
	local parent = {}
	for i = 1, #list do
		parent[i] = i
	end
	local function find(i)
		while parent[i] ~= i do
			parent[i] = parent[parent[i]]
			i = parent[i]
		end
		return i
	end
	-- Cette méthode permet de dire si deux creux sont de la même jointure.
	local function near(f, g)
		if math.abs(dot(f.u, g.u)) < 0.996 or math.abs(f.theta - g.theta) > 2 then
			return false
		end
		local same = dot(f.na, g.na) > 0.999 and dot(f.nb, g.nb) > 0.999
		local swap = dot(f.na, g.nb) > 0.999 and dot(f.nb, g.na) > 0.999
		if not (same or swap) then
			return false
		end
		local a, b = dot(axpy(g.base, g.lo, g.u), f.u), dot(axpy(g.base, g.hi, g.u), f.u)
		if math.min(a, b) > f.hi + 1 or math.max(a, b) < f.lo - 1 then
			return false
		end
		local dlt = sub(axpy(g.base, (g.lo + g.hi) / 2, g.u), f.base)
		return len(axpy(dlt, -dot(dlt, f.u), f.u)) < Ski2Smooth.JOINT_DIST
	end
	for i = 1, #list do
		for j = i + 1, #list do
			if find(i) ~= find(j) and (near(list[i], list[j]) or near(list[j], list[i])) then
				parent[find(j)] = find(i)
			end
		end
	end
	local groups = {}
	for i, f in list do
		local r = find(i)
		groups[r] = groups[r] or {}
		table.insert(groups[r], f)
	end
	local out = {}
	for _, g in groups do
		local main = g[1]
		for _, f in g do
			if f.hi - f.lo > main.hi - main.lo then
				main = f
			end
		end
		local j = {
			kind = "valley",
			theta = main.theta,
			base = main.base,
			u = main.u,
			na = main.na,
			nb = main.nb,
			da = main.da,
			db = main.db,
			wa = main.wa,
			wb = main.wb,
			mlo = main.lo,
			mhi = main.hi,
			lo = main.lo,
			hi = main.hi,
			infos = {},
			member = {},
			members = #g,
			sideA = {},
			sideB = {},
			endsA = { lo = { math.huge }, hi = { -math.huge } },
			endsB = { lo = { math.huge }, hi = { -math.huge } },
			ends = { lo = main.ends.lo, hi = main.ends.hi },
		}
		for _, f in g do
			for _, x in { f.ends.lo, f.ends.hi } do
				local t = dot(x, main.u)
				if t < j.lo then
					j.lo, j.ends.lo = t, x
				end
				if t > j.hi then
					j.hi, j.ends.hi = t, x
				end
			end
			for _, info in f.infos do
				if not j.member[info] then
					j.member[info] = true
					table.insert(j.infos, info)
				end
			end
			local same = dot(main.na, f.na) > 0.999
			for _, pair in
				{ { j.endsA, if same then f.endsA else f.endsB }, { j.endsB, if same then f.endsB else f.endsA } }
			do
				for _, e in { pair[2].lo, pair[2].hi } do
					if e[2] then
						local s = dot(e[2], main.u)
						if s < pair[1].lo[1] then
							pair[1].lo = { s, e[2] }
						end
						if s > pair[1].hi[1] then
							pair[1].hi = { s, e[2] }
						end
					end
				end
			end
			for info in f.sideA do
				(if same then j.sideA else j.sideB)[info] = true
			end
			for info in f.sideB do
				(if same then j.sideB else j.sideA)[info] = true
			end
		end
		table.insert(out, j)
	end
	table.sort(out, function(x, y)
		if x.base[1] ~= y.base[1] then
			return x.base[1] < y.base[1]
		end
		return x.lo < y.lo
	end)
	return out
end

-- Cette méthode permet de lister les plans qui terminent un creux à un bout (`which` : "lo" ou "hi", sens `sign` le
-- long du pli), par côté du pli (a, b) : plan d'un brush du rail qui passe par le bout de la face de ce côté (crête,
-- bord : l'arrondi reste dessous, de ce côté seulement, car les deux segments n'ont ni la même crête ni le même bord), ou
-- face presque perpendiculaire d'un autre solide où le pli s'enfonce (l'arrondi y entre de CAP_SINK, des deux côtés).
-- Seuls comptent les plans assez inclinés sur le pli, là où le bout est sur la face.
local function caps(fold, which, sign, infos)
	local out = { a = {}, b = {} }
	local shared = fold.ends[which]
	-- bout de chaque côté : celui de sa face s'il est près du bout du pli (les segments ne finissent pas exactement au
	-- même endroit), sinon le bout du pli (la face continue au-delà : c'est l'autre côté qui termine le pli)
	local own = {}
	for name, ends in { a = fold.endsA, b = fold.endsB } do
		local e = ends[which]
		own[name] = if e[2] and math.abs(e[1] - fold[which]) <= Ski2Smooth.END_GAP then e[2] else shared
	end
	-- Cette méthode permet de dire si le plan `pl` du brush `info` passe par `e`, là où `e` est sur sa face.
	local function through(info, pl, e)
		if math.abs(dot(pl.n, e) - pl.d) > Ski2Smooth.CAP_TOL then
			return false
		end
		for _, o in info.pt do
			if o ~= pl and dot(o.n, e) > o.d + Ski2Smooth.CAP_TOL then
				return false
			end
		end
		return true
	end
	for _, info in infos do
		local inBox = false
		for _, e in { shared, own.a, own.b } do
			local near = true
			for k = 1, 3 do
				if e[k] < info.lo[k] - 0.2 or e[k] > info.hi[k] + 0.2 then
					near = false
					break
				end
			end
			inBox = inBox or near
		end
		if inBox then
			-- côté(s) du rail que porte ce brush : brush du pli, ou brush qui porte une des deux faces près du bout
			local on = { a = fold.sideA[info] == true, b = fold.sideB[info] == true }
			if not (on.a or on.b) then
				for _, pl in info.pt do
					on.a = on.a or (dot(pl.n, fold.na) > 0.9995 and math.abs(dot(pl.n, own.a) - pl.d) < 0.2)
					on.b = on.b or (dot(pl.n, fold.nb) > 0.9995 and math.abs(dot(pl.n, own.b) - pl.d) < 0.2)
				end
			end
			for _, pl in info.pt do
				local along = dot(pl.n, fold.u) * sign
				if
					math.abs(along) >= Ski2Smooth.CAP_MIN
					and dot(pl.n, fold.na) < 0.9995
					and dot(pl.n, fold.nb) < 0.9995
				then
					if on.a or on.b then
						for _, name in { "a", "b" } do
							if on[name] and along > 0 and through(info, pl, own[name]) then
								table.insert(out[name], pl)
							end
						end
					elseif along <= -Ski2Smooth.SINK_MIN and through(info, pl, shared) then
						local sunk =
							{ n = { -pl.n[1], -pl.n[2], -pl.n[3] }, d = -(pl.d - Ski2Smooth.CAP_SINK), id = -pl.id }
						table.insert(out.a, sunk)
						table.insert(out.b, sunk)
					end
				end
			end
		end
	end
	return out
end

-- Cette méthode permet de mesurer l'écart d'un arc (longueurs da, db) à la surface d'origine : la plus grande hauteur de
-- l'arc au-dessus des deux faces du pli.
local function deviation(fold, da, db)
	local ka, kb = db * dot(fold.wb, fold.na), da * dot(fold.wa, fold.nb)
	local worst = 0
	for k = 1, 39 do
		local t = k / 40
		worst = math.max(worst, math.min(ka * t * t, kb * (1 - t) * (1 - t)))
	end
	return worst
end

-- Cette méthode permet d'arrondir un creux (jointure) : renvoie ses solides convexes (un ou deux par corde de l'arc : un
-- par côté du pli, chacun coupé par les plans de bout de son côté), numérotés depuis `id`, l'écart de l'arc à la
-- surface d'origine et le détail ; nil et la raison si le creux est laissé.
function Ski2Smooth.fillet(fold, pieces, infos, id)
	local own = { base = fold.base, u = fold.u, lo = fold.mlo, hi = fold.mhi }
	local ra = reach(pieces, own, fold.na, fold.da, fold.wa)
	local rb = reach(pieces, own, fold.nb, fold.db, fold.wb)
	local da, db = ra / 2, rb / 2
	-- arcs pas trop dissymétriques, écart à la surface d'origine borné
	da, db = math.min(da, 2 * db), math.min(db, 2 * da)
	local dev = deviation(fold, da, db)
	if dev > Ski2Smooth.MAX_DEV then
		local k = Ski2Smooth.MAX_DEV / dev
		da, db, dev = da * k, db * k, Ski2Smooth.MAX_DEV
	end
	if math.min(da, db) < Ski2Smooth.MIN_D then
		return nil, "face trop courte"
	end
	local bis = unit(axpy(fold.na, 1, fold.nb))
	local span = fold.mhi - fold.mlo
	local depth = 0.15
	for _, dd in Ski2Smooth.DEPTHS do
		local ok = true
		for _, f in { 0.15, 0.5, 0.85 } do
			-- de part et d'autre du pli : sur un pli à onglet, le point bas est juste sur le plan commun aux deux brushes
			local low = axpy(axpy(fold.base, fold.mlo + span * f, fold.u), -dd, bis)
			if
				not (inUnion(infos, axpy(low, 0.1, fold.wa), 0.01) and inUnion(infos, axpy(low, 0.1, fold.wb), 0.01))
			then
				ok = false
				break
			end
		end
		if ok then
			depth = dd
			break
		end
	end
	-- repère de la section (perpendiculaire au pli) : b1 = wa, b2 = u × wa
	local b1 = fold.wa
	local b2 = cross(fold.u, b1)
	local function flat(p)
		return { dot(p, b1), dot(p, b2) }
	end
	local steps = math.max(2, math.ceil(fold.theta / Ski2Smooth.STEP))
	local arc = {}
	for k = 0, steps do
		local t = k / steps
		local ca, cb = da * (1 - t) ^ 2, db * t ^ 2
		arc[k] = axpy({ ca * fold.wa[1], ca * fold.wa[2], ca * fold.wa[3] }, cb, fold.wb)
	end
	-- les deux bouts de l'arc partent un peu sous les faces : l'arc en émerge par un simple croisement. Posé à fleur, il
	-- laissait un ressaut de 0,016 stud (les faces empilées d'un rail ne sont pas exactement dans le même plan), assez
	-- pour éjecter le surfeur (peau des Blockcast du mouvement : 0,015 stud)
	arc[0] = axpy(arc[0], -Ski2Smooth.FEATHER_SINK, fold.na)
	arc[steps] = axpy(arc[steps], -Ski2Smooth.FEATHER_SINK, fold.nb)
	local g = { -depth * bis[1], -depth * bis[2], -depth * bis[3] }
	local capLo, capHi = caps(fold, "lo", -1, infos), caps(fold, "hi", 1, infos)
	-- un côté sans plan de bout (plan voisin à plus de CAP_TOL) reprend ceux de l'autre côté plutôt qu'un bout droit
	for _, c in { capLo, capHi } do
		if #c.a == 0 then
			c.a = c.b
		elseif #c.b == 0 then
			c.b = c.a
		end
	end
	local origin = { fold.base[1], fold.base[2], fold.base[3] } -- point du pli de paramètre 0 (base ⟂ u)
	-- plan qui sépare les deux côtés du pli (contient le pli et la bissectrice des deux faces), normale vers le côté a
	local m = unit(cross(fold.u, bis))
	if dot(m, fold.wa) < 0 then
		m = { -m[1], -m[2], -m[3] }
	end
	local halves = {
		a = { n = { -m[1], -m[2], -m[3] }, d = -dot(m, origin) },
		b = { n = m, d = dot(m, origin) },
	}
	local out = {}
	local sides = {} -- plans de la section de chaque solide (sans les bouts) : sert à refermer une crête commune
	for k = 1, steps do
		local c0, c1 = flat(arc[k - 1]), flat(arc[k])
		local section = hull2({ flat(g), { 0, 0 }, c0, c1 })
		local side = {}
		for i = 1, #section do
			local p, q = section[i], section[i % #section + 1]
			local ex, ey = q[1] - p[1], q[2] - p[2]
			local l = math.sqrt(ex * ex + ey * ey)
			if l > 1e-9 then
				-- normale sortante d'un polygone en sens direct : (ey, -ex)
				local n = unit(axpy({ ey / l * b1[1], ey / l * b1[2], ey / l * b1[3] }, -ex / l, b2))
				local at = axpy(axpy(origin, p[1], b1), p[2], b2)
				-- `arc` : la face portée par la corde de l'arc (la surface de l'arrondi)
				table.insert(side, { n = n, d = dot(n, at), arc = (p == c0 and q == c1) or (p == c1 and q == c0) })
			end
		end
		sides[k] = side
		local mid = axpy(arc[k - 1], 1, arc[k])
		local centre = axpy(axpy(origin, (fold.lo + fold.hi) / 2, fold.u), 0.5, mid)
		for _, name in { "a", "b" } do
			-- avec un plan de bout, le solide est tiré loin et c'est le plan qui le coupe ; sans, il s'arrête droit au bout
			local s0 = fold.lo - (if #capLo[name] > 0 then Ski2Smooth.CAP_REACH else 0)
			local s1 = fold.hi + (if #capHi[name] > 0 then Ski2Smooth.CAP_REACH else 0)
			local planes = {
				{ n = fold.u, d = s1 },
				{ n = { -fold.u[1], -fold.u[2], -fold.u[3] }, d = -s0 },
				halves[name],
			}
			for _, pl in side do
				table.insert(planes, pl)
			end
			for _, pl in capLo[name] do
				table.insert(planes, pl)
			end
			for _, pl in capHi[name] do
				table.insert(planes, pl)
			end
			local b = Ski2Smooth.brush(id + #out, planes, centre)
			if b then
				table.insert(out, b)
			end
		end
	end
	if #out == 0 then
		return nil, "solide vide"
	end
	local allLo, allHi = {}, {}
	for _, name in { "a", "b" } do
		for _, pl in capLo[name] do
			table.insert(allLo, pl)
		end
		for _, pl in capHi[name] do
			table.insert(allHi, pl)
		end
	end
	fold.sides, fold.arc, fold.capPlanes = sides, arc, { lo = allLo, hi = allHi }
	fold.capsBySide = { lo = capLo, hi = capHi }
	local open = 0
	for _, list in { capLo.a, capLo.b, capHi.a, capHi.b } do
		if #list == 0 then
			open += 1
		end
	end
	return out,
		dev,
		{
			da = da,
			db = db,
			depth = depth,
			capLo = #allLo,
			capHi = #allHi,
			open = open,
			caps = { #capLo.a, #capLo.b, #capHi.a, #capHi.b },
		}
end

-- Cette méthode permet de refermer la crête commune à deux creux arrondis (les deux pentes d'un même rail, bouts `ef` et
-- `eg`) : chaque arrondi est coupé au plan d'origine de l'autre pente, ce qui laisse une encoche entre eux sous la crête
-- relevée. On ajoute, pour chaque paire de cordes en regard le long de la crête, l'intersection des deux solides
-- prolongés (convexe) ; renvoie ces solides, numérotés depuis `id`.
function Ski2Smooth.crest(f, ef, g, eg, id)
	local out = {}
	local t = cross(f.na, g.na)
	if len(t) < 0.05 then
		t = cross(f.na, g.nb)
	end
	if len(t) < 0.05 then
		return out
	end
	t = unit(t)
	local pf, pg = f.ends[ef], g.ends[eg]
	-- Cette méthode permet de donner l'étendue d'une corde le long de la crête.
	local function range(fold, e, k)
		local a, b = dot(axpy(e, 1, fold.arc[k - 1]), t), dot(axpy(e, 1, fold.arc[k]), t)
		return math.min(a, b), math.max(a, b)
	end
	local centre = { (pf[1] + pg[1]) / 2, (pf[2] + pg[2]) / 2, (pf[3] + pg[3]) / 2 }
	for k = 1, #f.sides do
		local a0, a1 = range(f, pf, k)
		for j = 1, #g.sides do
			local b0, b1 = range(g, pg, j)
			if math.min(a1, b1) - math.max(a0, b0) > -1e9 then
				local planes = {}
				for _, pl in f.sides[k] do
					table.insert(planes, pl)
				end
				for _, pl in g.sides[j] do
					table.insert(planes, pl)
				end
				local b = Ski2Smooth.brush(id + #out, planes, centre)
				if b then
					table.insert(out, b)
				end
			end
		end
	end
	return out
end

-- Cette méthode permet de dire si l'un des plans `planes` est une des deux faces du creux `fold`.
local function cappedBy(planes, fold)
	for _, pl in planes do
		if dot(pl.n, fold.na) > 0.9995 or dot(pl.n, fold.nb) > 0.9995 then
			return true
		end
	end
	return false
end

-- Cette méthode permet de donner les solides d'adoucissement des brushes gardés ; renvoie aussi le bilan { pieces,
-- valleys, ridges, filled, solids, skipped = { [raison] = n }, folds (plis), joints (creux par jointure, avec `detail`
-- pour ceux qui sont arrondis) }.
function Ski2Smooth.build(brushes)
	local infos = {}
	for _, b in brushes do
		table.insert(infos, prepare(b))
	end
	local pieces = Ski2Smooth.pieces(infos)
	local folds = Ski2Smooth.clusters(Ski2Smooth.folds(pieces))
	local joints = Ski2Smooth.joints(folds)
	local out = {}
	local stats = {
		valleys = #joints,
		ridges = 0,
		filled = 0,
		solids = 0,
		skipped = {},
		folds = folds,
		joints = joints,
		pieces = #pieces,
	}
	for _, fold in folds do
		if fold.kind == "ridge" then
			stats.ridges += 1
		end
	end
	for _, fold in joints do
		local list, dev, detail = Ski2Smooth.fillet(fold, pieces, infos, Ski2Smooth.ID0 + #out)
		if list then
			stats.filled += 1
			fold.dev, fold.detail, fold.solids = dev, detail, #list
			for _, b in list do
				table.insert(out, b)
			end
		else
			fold.skipped = dev
			stats.skipped[dev] = (stats.skipped[dev] or 0) + 1
		end
	end
	-- crêtes communes : deux creux arrondis dont un bout se touche et qui se coupent l'un l'autre
	stats.crests = 0
	for i = 1, #joints do
		local f = joints[i]
		for j = i + 1, #joints do
			local g = joints[j]
			if f.sides and g.sides then
				for _, ef in { "lo", "hi" } do
					for _, eg in { "lo", "hi" } do
						if
							len(sub(f.ends[ef], g.ends[eg])) < Ski2Smooth.JOINT_DIST
							and cappedBy(f.capPlanes[ef], g)
							and cappedBy(g.capPlanes[eg], f)
						then
							local list = Ski2Smooth.crest(f, ef, g, eg, Ski2Smooth.ID0 + #out)
							if #list > 0 then
								stats.crests += 1
							end
							for _, b in list do
								table.insert(out, b)
							end
						end
					end
				end
			end
		end
	end
	stats.solids = #out
	stats.infos = infos
	return out, stats
end

-- Cette méthode permet de lister, pour le diagnostic, les plans des solides proches d'un bout de creux `e` : distance au
-- point, inclinaison sur le pli, brush, appartenance au rail, et si `e` est sur la face.
function Ski2Smooth.nearPlanes(fold, e, infos)
	local out = {}
	for _, info in infos do
		local inBox = true
		for k = 1, 3 do
			if e[k] < info.lo[k] - 1 or e[k] > info.hi[k] + 1 then
				inBox = false
				break
			end
		end
		if inBox then
			for _, pl in info.pt do
				local dist = dot(pl.n, e) - pl.d
				if math.abs(dist) <= 1 and dot(pl.n, fold.na) < 0.9995 and dot(pl.n, fold.nb) < 0.9995 then
					local worst = -math.huge
					for _, o in info.pt do
						if o ~= pl then
							worst = math.max(worst, dot(o.n, e) - o.d)
						end
					end
					table.insert(out, {
						id = info.b.id,
						member = fold.member[info] == true,
						dist = dist,
						along = dot(pl.n, fold.u),
						outside = worst,
						n = pl.n,
					})
				end
			end
		end
	end
	return out
end

return Ski2Smooth
