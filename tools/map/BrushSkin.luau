--!nocheck
-- BrushSkin.luau
-- Peau d'un ensemble de brushes convexes (#657, Ski2, cf. docs/maps.md « Ski2 ») : la surface extérieure de leur union,
-- posée en facettes minces (Ridge.triangleWedges), pour les solides qu'aucune pièce Roblox ne rend exactement (troncs,
-- segments biseautés des rails courbes).
-- Pourquoi l'union : les rails du relevé sont faits de brushes qui se chevauchent ou se touchent. Posé brush par brush,
-- chaque solide garde sa coque entière : les faces de bout entre deux segments, et les facettes d'un brush recouvert par
-- son voisin, restent juste sous la surface (faces en travers que le joueur, enfoncé de ~0,3 stud, accroche) ou en
-- dépassent. Ici une face n'est posée que là où elle est à l'air : on lui retire, brush par brush, la partie qui est
-- dans un autre solide (découpe exacte en polygones convexes). Deux faces confondues de même sens : seule celle du plus
-- petit identifiant est gardée ; deux faces confondues de sens opposé (contact) : aucune.
-- Épaisseur : THICK vers l'intérieur. Le long d'une arête vive de l'union (crête), une facette épaisse dépasserait en
-- biseau au-dessus de la face voisine ; le bord est alors une bande mince (STRIP_THICK). Une pièce Roblox a des côtés
-- perpendiculaires à sa face : même mince, une bande collée à une arête aiguë dépasse de la face voisine (#672 : dessus
-- plat de 0,03 stud, marchable, 0,02 à 0,04 au-dessus du surf, le long des crêtes de Ski2). Elle part donc en retrait de
-- l'arête, de la distance exacte où son dessous rentre dans le brush (BrushSkin.slabs) : l'arête garde un cran de
-- quelques millièmes, rien ne dépasse.
-- Arithmétique pure sur des Vector3 (Lune ou moteur). Testé : tests/specs/BrushSkin.spec.luau.
-- Brush : { id, planes = { { n = Vector3, d } } (intérieur n·p ≤ d), faces = { { pts = { Vector3 }, n = Vector3 } },
-- exact = vrai s'il est posé en pièces exactes (sa face, toujours posée, l'emporte sur une face de peau confondue) }.

local Ridge = require("./Ridge")

local roblox = if CFrame then nil else require("@lune/roblox")
local CF = if roblox then roblox.CFrame else CFrame
local V3 = if roblox then roblox.Vector3 else Vector3

local BrushSkin = {}

BrushSkin.THICK = 0.6 -- studs : épaisseur d'une facette (Ridge.THICK, plus que l'enfoncement du joueur)
BrushSkin.STRIP_WIDTHS = { 0.05, 0.1, 0.2, 0.3, 0.45, 0.6, 0.8, 1.0, 1.3, 1.7, 2.2, 3 } -- largeurs de bande essayées
-- studs : bande mince le long d'une arête vive, en retrait de STRIP_THICK × cotan(angle de l'arête) (0,014 à 36°)
BrushSkin.STRIP_THICK = 0.01
BrushSkin.PARALLEL = 0.9995 -- cosinus : deux plans plus parallèles que ça sont confondus s'ils sont proches
BrushSkin.COPLANAR = 0.05 -- studs : écart entre deux plans parallèles confondus
BrushSkin.MIN_AREA = 1e-3 -- studs² : un morceau plus petit est écarté
BrushSkin.INSIDE_EPS = 0.01 -- studs : marge du test « point dans l'union »
BrushSkin.EDGE_EPS = 0.002 -- studs : dépassement toléré d'une facette hors de son brush (arrondis du relevé)
BrushSkin.EDGE_STEP = 0.1 -- studs : pas des points témoins d'une jointure (voisin qui prolonge la face)

-- Cette méthode permet de calculer l'aire signée d'un polygone plan { {x, y} }.
function BrushSkin.area(poly)
	local a = 0
	for i = 1, #poly do
		local p, q = poly[i], poly[i % #poly + 1]
		a += p[1] * q[2] - q[1] * p[2]
	end
	return a / 2
end
local area = BrushSkin.area

-- Cette méthode permet de couper un polygone convexe par le demi-plan a·x + b·y ≤ c ; renvoie le morceau gardé.
function BrushSkin.clip(poly, a, b, c)
	local out = {}
	local m = #poly
	for i = 1, m do
		local p, q = poly[i], poly[i % m + 1]
		local fp, fq = a * p[1] + b * p[2] - c, a * q[1] + b * q[2] - c
		if fp <= 0 then
			table.insert(out, p)
		end
		if (fp < 0 and fq > 0) or (fp > 0 and fq < 0) then
			local t = fp / (fp - fq)
			table.insert(out, { p[1] + (q[1] - p[1]) * t, p[2] + (q[2] - p[2]) * t })
		end
	end
	return out
end
local clip = BrushSkin.clip

-- Cette méthode permet de retirer d'un polygone convexe la partie qui vérifie tous les demi-plans `hps` (convexe) ;
-- renvoie les morceaux convexes restants (le polygone entier si la partie retirée est vide).
function BrushSkin.subtract(poly, hps)
	local inside = poly
	for _, h in hps do
		inside = clip(inside, h[1], h[2], h[3])
		if #inside < 3 or math.abs(area(inside)) < BrushSkin.MIN_AREA then
			return { poly }
		end
	end
	local pieces, rest = {}, poly
	for _, h in hps do
		local out = clip(rest, -h[1], -h[2], -h[3])
		if #out >= 3 and math.abs(area(out)) >= BrushSkin.MIN_AREA then
			table.insert(pieces, out)
		end
		rest = clip(rest, h[1], h[2], h[3])
		if #rest < 3 or math.abs(area(rest)) < BrushSkin.MIN_AREA then
			break
		end
	end
	return pieces
end

-- Cette méthode permet de donner le repère d'une face : origine (premier sommet), axes u et v orthonormés dans son plan
-- (u redressé perpendiculaire à la normale, arrondie dans le relevé), distance du plan.
function BrushSkin.frame(face)
	local o = face.pts[1]
	local e = face.pts[2] - o
	local u = (e - face.n * e:Dot(face.n)).Unit
	local v = face.n:Cross(u).Unit
	return o, u, v, face.n:Dot(o)
end

-- Cette méthode permet de traduire un brush en demi-plans dans le plan d'une face (repère o, u, v, normale n, distance
-- d) lorsqu'on cherche la partie de la face qui est dans ce brush ; nil si le brush ne recouvre pas la face, et les
-- demi-plans { a, b, c } (a·x + b·y ≤ c) sinon. `ownerId` / `otherId` : identifiants des brushes de la face et du
-- recouvrant (règle des faces confondues de même sens).
function BrushSkin.halfPlanes(other, o, u, v, n, d, ownerId)
	local hps = {}
	for _, pl in other.planes do
		local cosn = pl.n:Dot(n)
		-- plans confondus : normales à moins de PARALLEL et distances à l'origine à moins de COPLANAR. Mesurer plutôt
		-- l'écart d'un sommet de la face au plan de l'autre brush a été essayé (#657) : 147 trous et 24 fentes au lieu de
		-- 27 et 10 sur Ski2 (normales du relevé arrondies) ; deux plans inclinés de plus de 0,05 stud sur la face mais
		-- appariés par hasard n'existent pas dans ce relevé (vérifié), à revoir pour un autre
		local gap = if cosn > 0 then math.abs(pl.d - d) else math.abs(pl.d + d)
		if cosn > BrushSkin.PARALLEL and gap <= BrushSkin.COPLANAR then
			-- même plan, même sens : la face d'un brush posé exactement (Part, prisme) reste, sinon celle du plus petit
			-- identifiant (deux faces confondues scintilleraient)
			if not (other.exact or other.id < ownerId) then
				return nil
			end
		elseif cosn < -BrushSkin.PARALLEL and gap <= BrushSkin.COPLANAR then -- luacheck: ignore
			-- même plan, sens opposé : contact, toute la face est recouverte de ce côté
		else
			local a, b = pl.n:Dot(u), pl.n:Dot(v)
			local c = pl.d - pl.n:Dot(o)
			if math.abs(a) < 1e-9 and math.abs(b) < 1e-9 then
				if c < 0 then
					return nil
				end
			else
				table.insert(hps, { a, b, c })
			end
		end
	end
	return hps
end

-- Cette méthode permet de calculer la partie à l'air d'une face d'un brush : la face moins tout ce qui est dans les
-- brushes `others` (ceux qui peuvent la toucher) ; renvoie des polygones convexes { {x, y} } dans le repère de la face.
function BrushSkin.exposed(face, owner, others)
	local o, u, v, d = BrushSkin.frame(face)
	local poly = {}
	for _, p in face.pts do
		local r = p - o
		table.insert(poly, { r:Dot(u), r:Dot(v) })
	end
	if area(poly) < 0 then
		local rev = {}
		for i = #poly, 1, -1 do
			table.insert(rev, poly[i])
		end
		poly = rev
	end
	local pieces = { poly }
	for _, other in others do
		if other.id ~= owner.id then
			local hps = BrushSkin.halfPlanes(other, o, u, v, face.n, d, owner.id)
			if hps then
				local nextPieces = {}
				for _, piece in pieces do
					for _, q in BrushSkin.subtract(piece, hps) do
						table.insert(nextPieces, q)
					end
				end
				pieces = nextPieces
				if #pieces == 0 then
					break
				end
			end
		end
	end
	return pieces, o, u, v
end

-- Cette méthode permet de dire si un point est dans un brush (marge `eps` vers l'extérieur).
function BrushSkin.inside(b, p, eps)
	for _, pl in b.planes do
		if pl.n:Dot(p) > pl.d + eps then
			return false
		end
	end
	return true
end

-- Cette méthode permet de calculer les demi-plans { a, b, c, edge, k } (a·x + b·y ≤ c, repère de la face ; a·x + b·y =
-- edge sur l'arête ; c = edge − e·k) hors desquels une facette d'épaisseur `e` sortirait de son brush par une arête vive.
-- Le dessous de la facette sous le point x de la face est x − e·n ; il sort du plan k du brush (`planes`, intérieur
-- n_k·p ≤ d_k) quand n_k·x > d_k − e·|n_k·n|, pour un plan à angle aigu avec la face (n_k·n < 0). Un plan n'est retenu
-- que si la partie qu'il coupe n'est pas dans un voisin (`inOthers(p, eps)` : jointure, le voisin prolonge la face),
-- testé par points nettement hors du plan (les plans du relevé, arrondis, s'écartent de quelques millièmes), à plusieurs
-- profondeurs de 0 à e : le côté de la facette, pas seulement son dessous, doit être dans le voisin.
function BrushSkin.edgeCuts(poly, o, u, v, n, e, planes, inOthers)
	-- plans à angle aigu avec la face : { a, b, c0, k } (a·x + b·y ≤ c0 − e·k)
	local acute = {}
	for _, pl in planes do
		local c = pl.n:Dot(n)
		if c < -1e-4 then
			table.insert(acute, { pl.n:Dot(u), pl.n:Dot(v), pl.d - pl.n:Dot(o), -c })
		end
	end
	local out = {}
	for i, h in acute do
		local lim = h[3] - e * h[4]
		local exit = e * h[4] -- sortie hors du plan au bord de la face
		-- partie coupée par ce plan seul : au-delà de sa limite, en deçà de celle des autres plans aigus
		local beyondAll = clip(poly, -h[1], -h[2], -lim)
		local region = beyondAll
		for j, g in acute do
			if j ~= i and #region >= 3 then
				region = clip(region, g[1], g[2], g[3] - e * g[4])
			end
		end
		-- face étroite entre deux arêtes vives : la partie propre à ce plan est vide, tester toute la partie coupée
		if #region < 3 or math.abs(area(region)) < BrushSkin.MIN_AREA * 0.01 then
			region = beyondAll
		end
		if exit > BrushSkin.EDGE_EPS and #region >= 3 and math.abs(area(region)) >= BrushSkin.MIN_AREA * 0.01 then
			local covered = true
			local m = #region
			for r = 1, m do
				local p, q = region[r], region[r % m + 1]
				local len = math.sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2)
				local steps = math.max(1, math.ceil(len / BrushSkin.EDGE_STEP))
				for k = 0, steps - 1 do
					local t = k / steps
					local x, y = p[1] + (q[1] - p[1]) * t, p[2] + (q[2] - p[2]) * t
					for _, f in { 1, 2 / 3, 1 / 3, math.min(1, BrushSkin.STRIP_THICK / e) } do
						-- sortie hors du plan à la profondeur f·e, et ce qu'elle vaut au bord de la face
						local depth = f * e
						local beyond = h[1] * x + h[2] * y - h[3] + depth * h[4]
						if
							depth * h[4] > BrushSkin.EDGE_EPS
							and beyond >= 0.5 * depth * h[4]
							and not inOthers(o + u * x + v * y - n * depth, BrushSkin.EDGE_EPS)
						then
							covered = false
							break
						end
					end
					if not covered then
						break
					end
				end
				if not covered then
					break
				end
			end
			if not covered then
				table.insert(out, { h[1], h[2], lim, edge = h[3], k = h[4] })
			end
		end
	end
	return out
end

-- Cette méthode permet de découper un morceau de face en facettes lorsqu'on la pose en peau : le cœur à `thick`, et une
-- bande mince (STRIP_THICK) là où le cœur sortirait de l'union, en retrait des arêtes vives (rien ne dépasse, #672).
-- Cœur : largeur de bande essayée bord par bord, points témoins dans l'union (`inUnion(p, eps)`, comme #657 : un cœur
-- qui chevauche la facette de la face voisine compte comme enfoui sous elle), et découpe exacte de l'épaisseur
-- (BrushSkin.edgeCuts, avec `planes` et `inOthers`) : sans elle, un cœur dépassait encore de 0,035 sur la crête de la
-- première rampe. Bande : la face moins le cœur, découpée à l'épaisseur de la bande. Cran laissé entre l'arête et la
-- bande : un prisme le long de l'arête (BrushSkin.notch), qui remplit le brush jusqu'à l'arête sans en sortir.
-- Renvoie une liste de { pts = { Vector3 }, thick, notch? } (BrushSkin.slabWedges) et le nombre d'arêtes en retrait.
function BrushSkin.slabs(poly, o, u, v, n, thick, inUnion, planes, inOthers)
	-- Cette méthode permet de repasser un point (x, y) du plan de la face en coordonnées monde.
	local function world(q)
		return o + u * q[1] + v * q[2]
	end
	local coreCuts = {}
	local m = #poly
	for i = 1, m do
		local p, q = poly[i], poly[i % m + 1]
		local ex, ey = q[1] - p[1], q[2] - p[2]
		local len = math.sqrt(ex * ex + ey * ey)
		if len > 1e-6 then
			-- normale intérieure (polygone dans le sens direct)
			local wx, wy = -ey / len, ex / len
			local width = -1
			for _, w in { 0.005, table.unpack(BrushSkin.STRIP_WIDTHS) } do
				local ok = true
				for _, t in { 0.02, 0.25, 0.5, 0.75, 0.98 } do
					if not inUnion(world({ p[1] + ex * t + wx * w, p[2] + ey * t + wy * w }) - n * thick, BrushSkin.INSIDE_EPS) then
						ok = false
						break
					end
				end
				if ok then
					width = w
					break
				end
			end
			if width ~= 0.005 then
				if width < 0 then
					width = BrushSkin.STRIP_WIDTHS[#BrushSkin.STRIP_WIDTHS]
				end
				table.insert(coreCuts, { -wx, -wy, -(wx * p[1] + wy * p[2] + width) })
			end
		end
	end
	local strip = math.min(thick, BrushSkin.STRIP_THICK)
	local stripCuts = BrushSkin.edgeCuts(poly, o, u, v, n, strip, planes, inOthers)
	local thickCuts = BrushSkin.edgeCuts(poly, o, u, v, n, thick, planes, inOthers)
	for _, h in thickCuts do
		table.insert(coreCuts, h)
	end
	-- une arête découverte pour la bande l'est aussi pour le cœur (les deux passes testent des points différents)
	for _, sc in stripCuts do
		local found = false
		for _, h in thickCuts do
			if h.edge == sc.edge and h[1] == sc[1] and h[2] == sc[2] then
				found = true
			end
		end
		if not found then
			table.insert(coreCuts, { sc[1], sc[2], sc.edge - thick * sc.k, edge = sc.edge, k = sc.k })
		end
	end
	local core = poly
	for _, h in coreCuts do
		core = clip(core, h[1], h[2], h[3])
	end
	local out = {}
	-- Cette méthode permet d'ajouter une facette d'un polygone du plan de la face, si elle n'est pas dégénérée.
	local function add(pl, th)
		if #pl >= 3 and math.abs(area(pl)) >= BrushSkin.MIN_AREA then
			local pts = {}
			for _, q in pl do
				table.insert(pts, world(q))
			end
			table.insert(out, { pts = pts, thick = th })
		end
	end
	add(core, thick)
	local insets = 0
	if #coreCuts > 0 then
		local band = poly
		insets = #stripCuts
		for _, h in stripCuts do
			band = clip(band, h[1], h[2], h[3])
		end
		if #band >= 3 then
			for _, piece in BrushSkin.subtract(band, coreCuts) do
				add(piece, strip)
			end
		end
		for i in stripCuts do
			local notch = BrushSkin.notch(poly, stripCuts, i, world, u, v, n, strip)
			if notch then
				table.insert(out, notch)
			end
		end
	end
	return out, insets
end

-- Cette méthode permet de donner l'étendue, le long de la droite a·x + b·y = c (direction (−b, a) unitaire), de sa
-- traversée d'un polygone convexe : smin, smax, ou nil.
local function span(poly, a, b, c)
	local len = math.sqrt(a * a + b * b)
	local dx, dy = -b / len, a / len
	local smin, smax = math.huge, -math.huge
	local m = #poly
	for i = 1, m do
		local p, q = poly[i], poly[i % m + 1]
		local fp, fq = a * p[1] + b * p[2] - c, a * q[1] + b * q[2] - c
		if fp == 0 then
			local s = p[1] * dx + p[2] * dy
			smin, smax = math.min(smin, s), math.max(smax, s)
		end
		if (fp < 0 and fq > 0) or (fp > 0 and fq < 0) then
			local t = fp / (fp - fq)
			local s = (p[1] + (q[1] - p[1]) * t) * dx + (p[2] + (q[2] - p[2]) * t) * dy
			smin, smax = math.min(smin, s), math.max(smax, s)
		end
	end
	if smin > smax then
		return nil
	end
	return smin, smax
end

-- Cette méthode permet de combler le cran laissé le long de l'arête vive `cuts[i]` lorsque BrushSkin.slabs pose la bande
-- en retrait : prisme le long de l'arête, section en triangle rectangle (point de l'arête, point du bord de la bande sur
-- la face, même point à l'épaisseur `strip`, qui est dans le plan voisin) ; ses bouts, perpendiculaires à l'arête,
-- restent dans le polygone et hors du retrait des autres arêtes. Un seul WedgePart, aux axes pris de la face (direction
-- de l'arête, normale) : calculés depuis un triangle de quelques millièmes (Ridge.triangleWedges, float32), ils
-- dériveraient de plusieurs dixièmes au bout d'une arête de 190 studs. Renvoie { pts, thick, notch = { cframe, size } }.
function BrushSkin.notch(poly, cuts, i, world, u, v, n, strip)
	local h = cuts[i]
	local a, b, lim, edge = h[1], h[2], h[3], h.edge
	local len = math.sqrt(a * a + b * b)
	local allowed = poly
	for j, g in cuts do
		if j ~= i then
			allowed = clip(allowed, g[1], g[2], g[3])
		end
	end
	if #allowed < 3 then
		return nil
	end
	-- côté arête, l'étendue est lue un peu en deçà : sommets de la face et plan voisin, arrondis dans le relevé, ne
	-- tombent pas sur la même droite (à 0,001 près), et la droite exacte ne traverse le polygone que sur une partie
	local e0, e1 = span(allowed, a, b, lim + 0.8 * (edge - lim))
	local p0, p1 = span(allowed, a, b, lim)
	if not e0 or not p0 then
		return nil
	end
	local s0, s1 = math.max(e0, p0), math.min(e1, p1)
	if s1 - s0 < 0.01 then
		return nil
	end
	local dx, dy = -b / len, a / len
	-- Cette méthode permet de donner le point de la droite a·x + b·y = c à l'abscisse s, en coordonnées monde.
	local function at(c, s)
		return world({ a * c / (len * len) + dx * s, b * c / (len * len) + dy * s })
	end
	local g = (edge - lim) / len -- largeur du cran sur la face
	if g < Ridge.MIN_LEG or strip < Ridge.MIN_LEG then
		return nil
	end
	-- coin : angle droit au bord de la bande (−Y, +Z local), +Y vers l'intérieur (−n), −Z vers l'arête
	local out = u * (a / len) + v * (b / len) -- vers l'arête, dans la face
	local y, z = -n, -out
	local mid = at(lim, (s0 + s1) / 2) - n * (strip / 2) + out * (g / 2)
	return {
		pts = { at(edge, s0), at(edge, s1), at(lim, s1), at(lim, s0) },
		thick = strip,
		notch = { cframe = CF.fromMatrix(mid, y:Cross(z), y, z), size = V3.new(s1 - s0, strip, g) },
	}
end

-- Cette méthode permet de donner les coins d'une facette de BrushSkin.slabs (normale de face `n`) : prisme droit sous
-- son polygone, ou prisme le long de l'arête pour un cran.
function BrushSkin.slabWedges(slab, n)
	if slab.notch then
		return { slab.notch }
	end
	return BrushSkin.wedges(slab.pts, n, slab.thick)
end

-- Cette méthode permet de poser un polygone convexe (sommets Vector3, normale n) en coins minces d'épaisseur `thick`
-- (éventail depuis le premier sommet, triangles dégénérés écartés) ; renvoie les { cframe, size } des WedgePart.
function BrushSkin.wedges(pts, n, thick)
	local out = {}
	for k = 2, #pts - 1 do
		local a, b, c = pts[1], pts[k], pts[k + 1]
		if (b - a):Cross(c - a).Magnitude > 2e-4 then
			for _, w in Ridge.triangleWedges(a, b, c, n, thick) do
				table.insert(out, w)
			end
		end
	end
	return out
end

return BrushSkin
