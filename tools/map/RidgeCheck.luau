--!nocheck
-- RidgeCheck.luau
-- Mesure la surface de glisse d'une arête de surf courbe (#636, Ridge.luau) : l'équivalent de RampCheck pour une rampe
-- faite de facettes. RampCheck suppose une rampe droite (une grande dalle et son plan) ; ici la surface attendue est le
-- maillage de triangles du générateur. Sur chaque triangle de surf, des rayons sont tirés tous les STEP studs le long de
-- sa normale, de HEIGHT studs au-dessus vers la facette, dans toutes les pièces bloquantes (CanCollide ou CanQuery,
-- puis visibles) : la hauteur du premier contact au-dessus du plan du triangle doit être nulle à TOL près. Plus haut :
-- rebord (une pièce dépasse) ; plus bas : creux (la facette manque, une pièce plus bas arrête le rayon) ; rien : trou.
-- Les rayons sont tirés jusqu'à JOINT stud des jointures entre facettes (c'est là qu'une marche apparaîtrait) et
-- jusqu'à EDGE stud des bords libres (crête, pied, bout d'un tronçon).
-- Triangle : { a, b, c (Vector3), n (normale sortante unitaire), free = { bool, bool, bool } } ; le côté i va du sommet
-- i au sommet i % 3 + 1 (a→b, b→c, c→a), free[i] vrai pour un bord libre ; crest = { p, q } (facultatif) : droite de
-- la crête quand elle ne touche le triangle que par un sommet (points à moins de EDGE écartés, même raison).
-- Arithmétique sur des boîtes (RampCheck.box, ShadowCulling.rayEntry), dans Lune sans Studio. Testé :
-- tests/specs/Ridge.spec.luau.

local RampCheck = require("./RampCheck")
local ShadowCulling = require("./ShadowCulling")

local RidgeCheck = {}

RidgeCheck.HEIGHT = 8 -- studs au-dessus de la facette d'où partent les rayons (un corps de joueur et de la marge)
RidgeCheck.STEP = 1 -- studs entre deux rayons sur une facette
RidgeCheck.JOINT = 0.05 -- studs : rayons tirés jusque-là d'une jointure entre deux facettes
-- studs : marge aux bords libres. À la crête (angle de 66°), la tranche de la facette d'en face (perpendiculaire à
-- elle, épaisse de THICK) dépasse en biseau : jusqu'à 0,41 × THICK au-dessus de la face, jusqu'à 1,1 × THICK de la
-- crête le long de la pente (0,24 et 0,66 stud pour 0,6). Ce n'est pas une marche en travers du surf : elle longe la
-- crête (cf. docs/maps.md « Le Huit »).
RidgeCheck.EDGE = 0.7
RidgeCheck.TOL = 0.02 -- studs : au-delà, rebord ou creux
RidgeCheck.CELL = 32 -- studs, côté d'une cellule de l'index des boîtes
RidgeCheck.SEAM = 0.002 -- studs : décalage d'un rayon relancé après être passé entre deux coins
local SEAM_OFFSETS = {
	{ 0, 0 },
	{ RidgeCheck.SEAM, 0 },
	{ -RidgeCheck.SEAM, 0 },
	{ 0, RidgeCheck.SEAM },
	{ 0, -RidgeCheck.SEAM },
}

-- Cette méthode permet de calculer la clé d'une cellule de l'index (indices décalés, toujours positifs).
local function key(ix, iy, iz)
	return ((ix + 512) * 1024 + (iy + 512)) * 1024 + (iz + 512)
end

-- Cette méthode permet de ranger des boîtes dans une grille 3D (sphère englobante) lorsqu'on va chercher celles qui
-- touchent une facette.
function RidgeCheck.index(boxes)
	local grid, cell = {}, RidgeCheck.CELL
	for i, b in boxes do
		local r = math.sqrt(b.sx * b.sx + b.sy * b.sy + b.sz * b.sz) / 2
		for ix = math.floor((b.px - r) / cell), math.floor((b.px + r) / cell) do
			for iy = math.floor((b.py - r) / cell), math.floor((b.py + r) / cell) do
				for iz = math.floor((b.pz - r) / cell), math.floor((b.pz + r) / cell) do
					local k = key(ix, iy, iz)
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
	return { boxes = boxes, grid = grid }
end

-- Cette méthode permet de lister les boîtes de l'index proches d'une sphère (centre, rayon) lorsqu'on mesure une
-- facette.
local function near(idx, cx, cy, cz, r)
	local cell, seen, out = RidgeCheck.CELL, {}, {}
	for ix = math.floor((cx - r) / cell), math.floor((cx + r) / cell) do
		for iy = math.floor((cy - r) / cell), math.floor((cy + r) / cell) do
			for iz = math.floor((cz - r) / cell), math.floor((cz + r) / cell) do
				local list = idx.grid[key(ix, iy, iz)]
				if list then
					for _, i in list do
						if not seen[i] then
							seen[i] = true
							table.insert(out, i)
						end
					end
				end
			end
		end
	end
	return out
end

-- Cette méthode permet de rétrécir un triangle (sommets p[1..3], normale n) en reculant chaque côté i de d[i] vers
-- l'intérieur lorsqu'on borne la zone mesurée ; nil si le triangle disparaît.
function RidgeCheck.shrink(p, n, d)
	local m, t = {}, {}
	for i = 1, 3 do
		local a, b = p[i], p[i % 3 + 1]
		t[i] = (b - a).Unit
		local inward = n:Cross(t[i])
		if inward:Dot(p[(i + 1) % 3 + 1] - a) < 0 then
			inward = -inward
		end
		m[i] = inward
	end
	local v = {}
	for i = 1, 3 do
		local j = (i + 1) % 3 + 1 -- côté précédent (de p[j] à p[i])
		local denom = t[i]:Dot(m[j])
		if math.abs(denom) < 1e-9 then
			return nil
		end
		local y = (d[j] - d[i] * m[i]:Dot(m[j])) / denom
		v[i] = p[i] + m[i] * d[i] + t[i] * y
	end
	-- recul plus grand que le triangle : les côtés se retournent (le triangle rétréci passe de l'autre côté de son
	-- centre, même sens de rotation) ; aire non nulle
	for i = 1, 3 do
		if (v[i % 3 + 1] - v[i]):Dot(p[i % 3 + 1] - p[i]) <= 0 then
			return nil
		end
	end
	if (v[2] - v[1]):Cross(v[3] - v[1]).Magnitude <= 1e-9 then
		return nil
	end
	return v
end

-- Cette méthode permet de mesurer les facettes `triangles` dans les boîtes `boxes` (RampCheck.box) ; renvoie le bilan
-- { samples, above, below, area, holes, firstHole, offenders = { [indice de boîte] = { count, height, at } } }.
function RidgeCheck.measure(triangles, boxes)
	local idx = RidgeCheck.index(boxes)
	local H, step = RidgeCheck.HEIGHT, RidgeCheck.STEP
	local report =
		{ samples = 0, above = 0, below = 0, area = 0, holes = 0, firstHole = nil, offenders = {}, skipped = 0 }
	for _, tri in triangles do
		local p = { tri.a, tri.b, tri.c }
		local d = {}
		for i = 1, 3 do
			d[i] = if tri.free and tri.free[i] then RidgeCheck.EDGE else RidgeCheck.JOINT
		end
		local v = RidgeCheck.shrink(p, tri.n, d)
		if v then
			local cx = (p[1].X + p[2].X + p[3].X) / 3
			local cy = (p[1].Y + p[2].Y + p[3].Y) / 3
			local cz = (p[1].Z + p[2].Z + p[3].Z) / 3
			local r = 0
			for i = 1, 3 do
				r = math.max(r, math.sqrt((p[i].X - cx) ^ 2 + (p[i].Y - cy) ^ 2 + (p[i].Z - cz) ^ 2))
			end
			-- boîtes qui entrent dans le volume mesuré : prisme du triangle (repère u, v dans son plan, n), de 3 studs
			-- sous la facette à HEIGHT au-dessus
			local nn = tri.n
			local fu = (p[2] - p[1]).Unit
			local fv = nn:Cross(fu)
			local frame = { u = { fu.X, fu.Y, fu.Z }, v = { fv.X, fv.Y, fv.Z }, n = { nn.X, nn.Y, nn.Z } }
			local o0 = p[1]:Dot(nn)
			local tu0, tu1, tv0, tv1 = math.huge, -math.huge, math.huge, -math.huge
			for i = 1, 3 do
				local pu, pv = p[i]:Dot(fu), p[i]:Dot(fv)
				tu0, tu1 = math.min(tu0, pu), math.max(tu1, pu)
				tv0, tv1 = math.min(tv0, pv), math.max(tv1, pv)
			end
			local cands = {}
			for _, bi in near(idx, cx, cy, cz, r + H + 3) do
				local bb = RampCheck.bounds(boxes[bi], frame)
				if
					bb[2] >= tu0 - 0.1
					and bb[1] <= tu1 + 0.1
					and bb[4] >= tv0 - 0.1
					and bb[3] <= tv1 + 0.1
					and bb[6] >= o0 - 3
					and bb[5] <= o0 + H
				then
					table.insert(cands, bi)
				end
			end
			-- points : grille sur les deux côtés issus du sommet 1 (un pas par côté), plus les trois bords
			local e1, e2 = v[2] - v[1], v[3] - v[1]
			local ki = math.max(1, math.ceil(e1.Magnitude / step))
			local kj = math.max(1, math.ceil(e2.Magnitude / step))
			local pts = {}
			for i = 0, ki do
				for j = 0, kj do
					if i / ki + j / kj <= 1 + 1e-9 then
						table.insert(pts, v[1] + e1 * (i / ki) + e2 * (j / kj))
					end
				end
			end
			for i = 1, 3 do
				local a, b = v[i], v[i % 3 + 1]
				local m = math.max(1, math.ceil((b - a).Magnitude / step))
				for s = 1, m - 1 do
					table.insert(pts, a + (b - a) * (s / m))
				end
			end
			local n = tri.n
			local cell = (p[2] - p[1]):Cross(p[3] - p[1]).Magnitude / 2 / #pts
			-- crête qui ne touche le triangle que par un sommet : points à moins de EDGE de sa droite écartés
			local crestA, crestDir = nil, nil
			if tri.crest then
				crestA, crestDir = tri.crest[1], (tri.crest[2] - tri.crest[1]).Unit
			end
			for _, pt in pts do
				local rel = if crestA then pt - crestA else nil
				if not rel or (rel - crestDir * rel:Dot(crestDir)).Magnitude >= RidgeCheck.EDGE then
					local best, who = H + 3, nil
					-- un rayon tombé pile sur la couture de deux coins peut passer entre eux (float32) : rien touché, ou
					-- une pièce plus bas ; il est relancé à SEAM à côté et le plus haut contact compte (une vraie
					-- fente reste un trou ou un creux, un rebord n'est jamais masqué)
					for _, off in SEAM_OFFSETS do
						if who and H - best >= -RidgeCheck.TOL then
							break
						end
						local o = pt + n * H + fu * off[1] + fv * off[2]
						for _, bi in cands do
							local hit = ShadowCulling.rayEntry(boxes[bi], o.X, o.Y, o.Z, -n.X, -n.Y, -n.Z, best)
							if hit and hit < best then
								best, who = hit, bi
							end
						end
					end
					report.samples += 1
					if not who then
						report.holes += 1
						report.firstHole = report.firstHole or pt
					else
						local h = H - best
						if math.abs(h) > RidgeCheck.TOL then
							report.area += cell
							if h > 0 then
								report.above = math.max(report.above, h)
							else
								report.below = math.max(report.below, -h)
							end
							local off = report.offenders[who] or { count = 0, height = 0, at = pt }
							off.count += 1
							if math.abs(h) > math.abs(off.height) then
								off.height, off.at = h, pt
							end
							report.offenders[who] = off
						end
					end
				end
			end
		else
			report.skipped += 1
		end
	end
	return report
end

-- Ce qu'on mesure : la collision (ce que touchent les rayons du mouvement) et le rendu (ce qui se voit).
local PASSES = {
	{
		name = "collision",
		keep = function(p)
			return p.CanCollide or p.CanQuery
		end,
	},
	{
		name = "rendu",
		keep = function(p)
			return p.Transparency < 1
		end,
	},
}

-- Cette méthode permet de mesurer les facettes d'une map (Instances) en collision puis en rendu : renvoie le bilan en
-- lignes de texte et le plus grand écart (math.huge s'il y a un trou).
function RidgeCheck.check(map, triangles)
	local lines, worst = {}, 0
	for _, pass in PASSES do
		local parts, boxes = {}, {}
		for _, p in map:GetDescendants() do
			if p:IsA("BasePart") and pass.keep(p) then
				table.insert(parts, p)
				table.insert(boxes, RampCheck.box(p))
			end
		end
		local r = RidgeCheck.measure(triangles, boxes)
		table.insert(
			lines,
			string.format(
				"  arête, %s : %d rayons sur %d facettes (%d trop petites), dépassement max %.3f, creux max %.3f sur %.1f "
					.. "studs², %d trou(s)",
				pass.name,
				r.samples,
				#triangles - r.skipped,
				r.skipped,
				r.above,
				r.below,
				r.area,
				r.holes
			)
		)
		if r.firstHole then
			local h = r.firstHole
			table.insert(lines, string.format("    premier trou en (%.2f, %.2f, %.2f)", h.X, h.Y, h.Z))
		end
		local list = {}
		for i, o in r.offenders do
			table.insert(list, { i = i, o = o })
		end
		table.sort(list, function(a, b)
			return math.abs(a.o.height) > math.abs(b.o.height)
		end)
		for k, e in list do
			if k > 12 then
				table.insert(lines, string.format("    … et %d autre(s) pièce(s)", #list - 12))
				break
			end
			local c = parts[e.i].CFrame.Position
			table.insert(
				lines,
				string.format(
					"    %+.3f sur %d rayon(s) en (%.1f, %.1f, %.1f) : %s/%s (%.1f, %.1f, %.1f)",
					e.o.height,
					e.o.count,
					e.o.at.X,
					e.o.at.Y,
					e.o.at.Z,
					parts[e.i].Parent and parts[e.i].Parent.Name or "?",
					parts[e.i].Name,
					c.X,
					c.Y,
					c.Z
				)
			)
		end
		-- une facette non mesurée compte comme un trou : rien ne dit qu'elle est continue
		worst = math.max(worst, r.above, r.below, if r.holes > 0 or r.skipped > 0 then math.huge else 0)
	end
	return lines, worst
end

return RidgeCheck
