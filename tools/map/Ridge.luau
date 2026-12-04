--!nocheck
-- Ridge.luau
-- Arête de surf courbe (#636, map « Le Huit », cf. docs/maps.md « Le Huit ») : une rampe à deux faces (section en
-- triangle, surfable des deux côtés) extrudée le long d'une courbe 3D, posée en facettes planes.
-- Une rampe droite tient en une dalle (RampEdges) ; une rampe courbe non. La surface est donc un maillage de triangles
-- qui partagent leurs sommets (aucune marche entre deux facettes : les sommets sont communs), chaque triangle posé en
-- deux WedgePart minces (épaisseur THICK, vers l'intérieur de l'arête). Une dalle mince épaissie vers l'intérieur ne
-- dépasse jamais de la surface de sa voisine aux jointures en travers (pli de quelques degrés), seulement à la crête
-- (angle de 66°) : biseau jusqu'à 0,41 × THICK au-dessus de l'autre face, sur 1,1 × THICK le long de la pente (cf.
-- RidgeCheck.EDGE).
-- Arithmétique pure sur des Vector3 / CFrame (Lune ou moteur) ; testé : tests/specs/Ridge.spec.luau.

local roblox = if Vector3 then nil else require("@lune/roblox")
local V3 = if roblox then roblox.Vector3 else Vector3
local CF = if roblox then roblox.CFrame else CFrame

local Ridge = {}

Ridge.THICK = 0.6 -- studs : épaisseur d'une facette, plus que l'enfoncement du joueur à l'atterrissage (0,33)
Ridge.MIN_LEG = 0.002 -- studs : un coin plus mince n'est pas posé (triangle dégénéré)
Ridge.TABLE_STEPS = 20000 -- pas de la table des longueurs d'arc d'une courbe

-- Cette méthode permet de découper un triangle (a, b, c) en coins lorsqu'on pose une facette : renvoie une liste de
-- { cframe, size } de WedgePart dont la face du côté de `n` (normale sortante, unitaire) est le triangle, la matière
-- s'étendant sur `thick` vers -n. Le triangle est coupé par la hauteur issue du sommet opposé au plus long côté (deux
-- triangles rectangles, l'angle droit au pied de la hauteur).
function Ridge.triangleWedges(a, b, c, n, thick)
	thick = thick or Ridge.THICK
	local pts = { a, b, c }
	local best, bi = -1, 1
	for i = 1, 3 do
		local d = (pts[i % 3 + 1] - pts[i]).Magnitude
		if d > best then
			best, bi = d, i
		end
	end
	local p, q, r = pts[bi], pts[bi % 3 + 1], pts[(bi + 1) % 3 + 1]
	local u = (q - p).Unit
	local foot = p + u * (r - p):Dot(u)
	local out = {}
	-- hauteur redressée perpendiculaire au grand côté (#672) : calculée en float32 (Vector3), r − foot s'écarte de la
	-- perpendiculaire de quelques 1e-4 rad sur un triangle long et étroit, et le coin, aux axes non orthogonaux, dérive de
	-- plusieurs centièmes à son autre bout (272 studs de long sur Ski2)
	local rf = r - foot
	rf = rf - u * rf:Dot(u)
	local h = rf.Magnitude
	if h < Ridge.MIN_LEG then
		return out
	end
	local y = rf / h
	for _, x in { p, q } do
		local fx = x - foot
		local len = fx.Magnitude
		if len >= Ridge.MIN_LEG then
			-- coin : angle droit au bord (-Y, +Z) local, côté +Y vers r, côté -Z vers x
			local z = -fx / len
			local xa = y:Cross(z)
			local center = foot + rf / 2 + fx / 2 - n * (thick / 2)
			table.insert(out, { cframe = CF.fromMatrix(center, xa, y, z), size = V3.new(thick, h, len) })
		end
	end
	return out
end

-- Cette méthode permet de construire la table des longueurs d'arc d'une courbe paramétrée lorsqu'on veut la découper
-- en morceaux de longueur égale : `deriv(t)` donne la dérivée (Vector3) ; renvoie { t0, t1, steps, s = {...}, length }.
function Ridge.arcTable(deriv, t0, t1, steps)
	steps = steps or Ridge.TABLE_STEPS
	local s = { 0 }
	local dt = (t1 - t0) / steps
	local prev = deriv(t0).Magnitude
	for k = 1, steps do
		local cur = deriv(t0 + dt * k).Magnitude
		s[k + 1] = s[k] + (prev + cur) / 2 * dt
		prev = cur
	end
	return { t0 = t0, t1 = t1, steps = steps, s = s, length = s[steps + 1] }
end

-- Cette méthode permet de retrouver le paramètre d'une courbe à une longueur d'arc donnée (table de Ridge.arcTable,
-- interpolation linéaire ; la longueur est ramenée dans [0, length[ pour une courbe fermée).
function Ridge.paramAt(tbl, arc)
	local len = tbl.length
	arc = arc % len
	local s = tbl.s
	local lo, hi = 1, tbl.steps + 1
	while hi - lo > 1 do
		local mid = (lo + hi) // 2
		if s[mid] <= arc then
			lo = mid
		else
			hi = mid
		end
	end
	local k = if s[hi] > s[lo] then (arc - s[lo]) / (s[hi] - s[lo]) else 0
	return tbl.t0 + (tbl.t1 - tbl.t0) * (lo - 1 + k) / tbl.steps
end

-- Cette méthode permet de calculer la section de l'arête en un point de la courbe lorsqu'on pose les facettes :
-- crête `crest`, pieds gauche et droit à `halfWidth` de part et d'autre (perpendiculaire horizontale à la tangente)
-- et `height` plus bas ; renvoie crête, pied gauche, pied droit, direction horizontale vers la gauche.
function Ridge.section(crest, tangent, halfWidth, height)
	local side = V3.new(-tangent.Z, 0, tangent.X).Unit
	local down = V3.new(0, -height, 0)
	return crest, crest + side * halfWidth + down, crest - side * halfWidth + down, side
end

-- Cette méthode permet de donner la normale unitaire d'un triangle tournée du côté de `toward` lorsqu'on oriente une
-- facette vers l'extérieur de l'arête.
function Ridge.normal(a, b, c, toward)
	local n = (b - a):Cross(c - a).Unit
	if n:Dot(toward) < 0 then
		n = -n
	end
	return n
end

-- Cette méthode permet de mesurer l'angle (degrés) entre deux normales lorsqu'on évalue le pli d'une jointure.
function Ridge.angle(n1, n2)
	return math.deg(math.acos(math.clamp(n1:Dot(n2), -1, 1)))
end

return Ridge
