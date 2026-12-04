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
-- Épaisseur : THICK vers l'intérieur. Le long d'une arête vive de l'union (crête), une facette épaisse dépasse en biseau
-- au-dessus de la face voisine ; le bord est alors une bande mince (STRIP_THICK), de la largeur qu'il faut pour que le
-- dessous de la facette reste dans l'union (testé par points).
-- Arithmétique pure sur des Vector3 (Lune ou moteur). Testé : tests/specs/BrushSkin.spec.luau.
-- Brush : { id, planes = { { n = Vector3, d } } (intérieur n·p ≤ d), faces = { { pts = { Vector3 }, n = Vector3 } },
-- exact = vrai s'il est posé en pièces exactes (sa face, toujours posée, l'emporte sur une face de peau confondue) }.

local Ridge = require("./Ridge")

local roblox = if Vector3 then nil else require("@lune/roblox")
local V3 = if roblox then roblox.Vector3 else Vector3
local CF = if roblox then roblox.CFrame else CFrame

local BrushSkin = {}

BrushSkin.THICK = 0.6 -- studs : épaisseur d'une facette (Ridge.THICK, plus que l'enfoncement du joueur)
BrushSkin.STRIP_THICK = 0.03 -- studs : bande mince le long d'une arête vive (biseau ≤ STRIP_THICK au-dessus de la voisine)
BrushSkin.STRIP_WIDTHS = { 0.05, 0.1, 0.2, 0.3, 0.45, 0.6, 0.8, 1.0, 1.3, 1.7, 2.2, 3 } -- largeurs essayées
BrushSkin.PARALLEL = 0.9995 -- cosinus : deux plans plus parallèles que ça sont confondus s'ils sont proches
BrushSkin.STRICT_PARALLEL = 0.99999 -- idem pour un solide `strict` (0,26°) : ses faces rasantes ne sont pas confondues
BrushSkin.COPLANAR = 0.05 -- studs : écart entre deux plans parallèles confondus
BrushSkin.MIN_AREA = 1e-3 -- studs² : un morceau plus petit est écarté
BrushSkin.BLOCK_MIN = 0.5 -- studs : longueur minimale de la partie rectangulaire d'une facette posée en bloc
BrushSkin.BLOCK_EDGE = 1e-3 -- studs : écart de deux sommets d'un même bord
BrushSkin.INSIDE_EPS = 0.01 -- studs : marge du test « point dans l'union »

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
function BrushSkin.halfPlanes(other, o, u, v, n, d, ownerId, strict)
	local hps = {}
	-- `strict` (ou other.strict) : solide ajouté dont une face rase exprès la face voisine (arrondi de Ski2Smooth, #663) ;
	-- seuls des plans vraiment identiques y sont confondus, sinon la facette rasante serait écartée (trou)
	local parallel = if strict or other.strict then BrushSkin.STRICT_PARALLEL else BrushSkin.PARALLEL
	for _, pl in other.planes do
		-- normales du relevé arrondies à 5 décimales : on divise par leurs longueurs (sans quoi deux plans identiques
		-- ne passent pas le seuil strict)
		local cosn = pl.n:Dot(n) / (pl.n.Magnitude * n.Magnitude)
		-- plans confondus : normales à moins de PARALLEL et distances à l'origine à moins de COPLANAR. Mesurer plutôt
		-- l'écart d'un sommet de la face au plan de l'autre brush a été essayé (#657) : 147 trous et 24 fentes au lieu de
		-- 27 et 10 sur Ski2 (normales du relevé arrondies) ; deux plans inclinés de plus de 0,05 stud sur la face mais
		-- appariés par hasard n'existent pas dans ce relevé (vérifié), à revoir pour un autre
		local gap = if cosn > 0 then math.abs(pl.d - d) else math.abs(pl.d + d)
		if cosn > parallel and gap <= BrushSkin.COPLANAR then
			-- même plan, même sens : la face d'un brush posé exactement (Part, prisme) reste, sinon celle du plus petit
			-- identifiant (deux faces confondues scintilleraient)
			if not (other.exact or other.id < ownerId) then
				return nil
			end
		elseif cosn < -parallel and gap <= BrushSkin.COPLANAR then -- luacheck: ignore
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
			local hps = BrushSkin.halfPlanes(other, o, u, v, face.n, d, owner.id, owner.strict)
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

-- Cette méthode permet de découper un morceau de face en facettes : le cœur à THICK (ou moins pour un brush mince), et
-- une bande mince le long de chaque bord où une facette épaisse sortirait de l'union (`inUnion(p)`). Renvoie une liste
-- de { pts = { Vector3 }, thick }.
function BrushSkin.slabs(poly, o, u, v, n, thick, inUnion)
	-- Cette méthode permet de repasser un point (x, y) du plan de la face en coordonnées monde.
	local function world(q)
		return o + u * q[1] + v * q[2]
	end
	local m = #poly
	local core = poly
	local strips = {}
	for i = 1, m do
		local p, q = poly[i], poly[i % m + 1]
		local ex, ey = q[1] - p[1], q[2] - p[2]
		local len = math.sqrt(ex * ex + ey * ey)
		if len > 1e-6 then
			-- normale intérieure (polygone dans le sens direct)
			local wx, wy = -ey / len, ex / len
			local width = 0
			for _, w in { 0.005, table.unpack(BrushSkin.STRIP_WIDTHS) } do
				local ok = true
				for _, t in { 0.02, 0.25, 0.5, 0.75, 0.98 } do
					local s = { p[1] + ex * t + wx * w, p[2] + ey * t + wy * w }
					if not inUnion(world(s) - n * thick) then
						ok = false
						break
					end
				end
				if ok then
					width = w
					break
				end
				width = -1
			end
			if width ~= 0.005 then
				if width < 0 then
					width = BrushSkin.STRIP_WIDTHS[#BrushSkin.STRIP_WIDTHS]
				end
				-- bande : distance au bord ≤ width ; cœur : au-delà
				local c = wx * p[1] + wy * p[2]
				local strip = clip(poly, wx, wy, c + width)
				if #strip >= 3 and math.abs(area(strip)) >= BrushSkin.MIN_AREA then
					table.insert(strips, strip)
				end
				core = clip(core, -wx, -wy, -(c + width))
			end
		end
	end
	local out = {}
	-- les bandes se recouvrent aux coins : sans gêne (même plan, même sens)
	for _, s in strips do
		local pts = {}
		for _, q in s do
			table.insert(pts, world(q))
		end
		table.insert(out, { pts = pts, thick = math.min(thick, BrushSkin.STRIP_THICK) })
	end
	if #core >= 3 and math.abs(area(core)) >= BrushSkin.MIN_AREA then
		local pts = {}
		for _, q in core do
			table.insert(pts, world(q))
		end
		table.insert(out, { pts = pts, thick = thick })
	end
	return out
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

-- Cette méthode permet de poser un polygone convexe (sommets Vector3, normale n) avec le moins de coutures possible : un
-- bloc (Part) pour sa partie rectangulaire, entre ses deux bords parallèles à son plus long côté, et des coins pour ses
-- bouts ; tout en coins (BrushSkin.wedges) s'il n'a pas deux bords parallèles assez longs. Renvoie des { class, cframe,
-- size }. Pourquoi : deux coins d'une même facette ne sont jamais exactement à fleur (0,0002 à 0,0005 stud, précision
-- des flottants) et le mouvement accroche parfois cette couture de biais (#663, mesuré : 20 à 50 % d'énergie perdue).
function BrushSkin.blocks(pts, n, thick)
	local m = #pts
	local longest, at = 0, 1
	for i = 1, m do
		local l = (pts[i % m + 1] - pts[i]).Magnitude
		if l > longest then
			longest, at = l, i
		end
	end
	local out = {}
	-- Cette méthode permet d'ajouter les coins d'un polygone.
	local function addWedges(p3)
		for _, w in BrushSkin.wedges(p3, n, thick) do
			table.insert(out, { class = "WedgePart", cframe = w.cframe, size = w.size })
		end
	end
	local o = pts[at]
	local e = pts[at % m + 1] - o
	local x = e - n * e:Dot(n)
	if x.Magnitude < 1e-6 then
		addWedges(pts)
		return out
	end
	x = x.Unit
	local y = n:Cross(x).Unit
	local poly = {}
	local y0, y1 = math.huge, -math.huge
	for i, p in pts do
		local r = p - o
		poly[i] = { r:Dot(x), r:Dot(y) }
		y0, y1 = math.min(y0, poly[i][2]), math.max(y1, poly[i][2])
	end
	-- Cette méthode permet de donner l'étendue en x du polygone sur un de ses deux bords extrêmes en y.
	local function span(yy)
		local a, b = math.huge, -math.huge
		for _, q in poly do
			if math.abs(q[2] - yy) <= BrushSkin.BLOCK_EDGE then
				a, b = math.min(a, q[1]), math.max(b, q[1])
			end
		end
		return a, b
	end
	local a0, b0 = span(y0)
	local a1, b1 = span(y1)
	local xl, xr = math.max(a0, a1), math.min(b0, b1)
	if xr - xl < BrushSkin.BLOCK_MIN or y1 - y0 < BrushSkin.BLOCK_EDGE * 4 then
		addWedges(pts)
		return out
	end
	local centre = o + x * ((xl + xr) / 2) + y * ((y0 + y1) / 2) - n * (thick / 2)
	table.insert(out, { class = "Part", cframe = CF.fromMatrix(centre, x, n, x:Cross(n)), size = V3.new(xr - xl, thick, y1 - y0) })
	for _, cut in { { 1, 0, xl }, { -1, 0, -xr } } do
		local rest = clip(poly, cut[1], cut[2], cut[3])
		if #rest >= 3 and math.abs(area(rest)) >= BrushSkin.MIN_AREA then
			local p3 = {}
			for _, q in rest do
				table.insert(p3, o + x * q[1] + y * q[2])
			end
			addWedges(p3)
		end
	end
	return out
end

return BrushSkin
