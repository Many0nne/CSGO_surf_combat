--!nocheck
-- Ski2Brushes.luau
-- Lecture du relevé de Ski2 (tools/map/ski2_brushes.json, cf. docs/maps.md « Ski2 ») commune au générateur
-- (build_ski2.luau) et au contrôle (ski2_check.luau) : brushes gardés, plans, faces de surf, rails (brushes jointifs).
-- Exécuté dans Lune (Vector3 de @lune/roblox).

local fs = require("@lune/fs")
local serde = require("@lune/serde")
local roblox = require("@lune/roblox")

local Vector3 = roblox.Vector3
local Ski2Smooth = require("./Ski2Smooth")

local Ski2Brushes = {}

Ski2Brushes.SMOOTH = true -- ajoute les arrondis de Ski2Smooth aux solides gardés (#663)

Ski2Brushes.SRC = "tools/map/ski2_brushes.json"
Ski2Brushes.TOUCH = 0.6 -- studs : deux brushes plus proches que ça sont jointifs (même rail)
Ski2Brushes.SMALL = 3 -- studs : un brush plus petit dans toutes ses dimensions est une finition (lettres, liserés)
Ski2Brushes.SLIVER = 0.3 -- studs : épaisseur sous laquelle un brush étroit est une finition fine (isSliver)

-- Cette méthode permet de convertir un triplet du relevé en Vector3.
function Ski2Brushes.v3(t)
	return Vector3.new(t[1], t[2], t[3])
end
local v3 = Ski2Brushes.v3

-- Cette méthode permet de lire le relevé.
function Ski2Brushes.load()
	return serde.decode("json", fs.readFile(Ski2Brushes.SRC))
end

-- Cette méthode permet de lire les plans d'un brush (normale sortante, distance ; intérieur n·p ≤ d) lorsqu'on teste un
-- point ou un rayon contre son volume convexe.
function Ski2Brushes.planesOf(b)
	if b.planes then
		return b.planes
	end
	local out = {}
	for _, f in b.faces do
		local n = v3(f.n)
		table.insert(out, { n = n, d = n:Dot(v3(b.verts[f.v[1] + 1])) })
	end
	b.planes = out
	return out
end

-- Cette méthode permet de donner la boîte englobante d'un brush (lo, hi).
function Ski2Brushes.bounds(b)
	if not b.lo then
		local lo, hi = v3(b.verts[1]), v3(b.verts[1])
		for _, v in b.verts do
			lo, hi = lo:Min(v3(v)), hi:Max(v3(v))
		end
		b.lo, b.hi = lo, hi
	end
	return b.lo, b.hi
end

-- Cette méthode permet de dire si un brush est une finition (moins de `size` studs dans toutes ses dimensions).
function Ski2Brushes.isSmall(b, size)
	local lo, hi = Ski2Brushes.bounds(b)
	local s = hi - lo
	return math.max(s.X, s.Y, s.Z) < size
end

-- Cette méthode permet de dire si un brush est une finition fine (barreau ou montant d'une échelle d'origine, trait d'une
-- lettre) : moins de SLIVER studs d'épaisseur et moins de SMALL de large. Une plaque mince (parapet, toit) reste.
function Ski2Brushes.isSliver(b)
	local lo, hi = Ski2Brushes.bounds(b)
	local s = { hi.X - lo.X, hi.Y - lo.Y, hi.Z - lo.Z }
	table.sort(s)
	return s[1] < Ski2Brushes.SLIVER and s[2] < Ski2Brushes.SMALL
end

-- Cette méthode permet de lister les solides de l'arène (solides et brushes d'entité) que `keep(b)` garde (tous sans
-- filtre).
function Ski2Brushes.solids(data, keep)
	local out = {}
	for _, b in data.brushes do
		if b.where == "arena" and (b.role == "solid" or b.role == "entity") and (not keep or keep(b)) then
			table.insert(out, b)
		end
	end
	return out
end

-- Cette méthode permet de donner un brush comme solide de contrôle (SurfaceCheck), décalé de `offset`.
function Ski2Brushes.solidOf(b, offset)
	local planes = {}
	for _, pl in Ski2Brushes.planesOf(b) do
		table.insert(planes, { n = pl.n, d = pl.d + pl.n:Dot(offset) })
	end
	local lo, hi = Ski2Brushes.bounds(b)
	return { brush = b.id, planes = planes, lo = lo + offset, hi = hi + offset }
end

-- Cette méthode permet de lister les faces de surf d'un brush (polygone, normale), décalées de `offset`.
function Ski2Brushes.surfFaces(b, offset)
	local out = {}
	for _, s in b.surf do
		local f = b.faces[s + 1]
		local pts = {}
		for _, i in f.v do
			table.insert(pts, v3(b.verts[i + 1]) + offset)
		end
		table.insert(out, { pts = pts, n = v3(f.n), brush = b.id })
	end
	return out
end

-- Cette méthode permet de dire si un point est dans un brush (marge `eps` vers l'extérieur).
local function insideLoose(b, p, eps)
	for _, pl in Ski2Brushes.planesOf(b) do
		if pl.n:Dot(p) > pl.d + eps then
			return false
		end
	end
	return true
end

-- Cette méthode permet de lister les points témoins d'un brush (sommets, milieux des arêtes, centres des faces)
-- lorsqu'on teste s'il touche un autre brush.
local function witnesses(b)
	if b.witness then
		return b.witness
	end
	local out = {}
	for _, v in b.verts do
		table.insert(out, v3(v))
	end
	for _, f in b.faces do
		local c, m = Vector3.zero, #f.v
		for k, i in f.v do
			local p, q = v3(b.verts[i + 1]), v3(b.verts[f.v[k % m + 1] + 1])
			c += p / m
			table.insert(out, (p + q) / 2)
		end
		table.insert(out, c)
	end
	b.witness = out
	return out
end

-- Cette méthode permet de dire si deux brushes sont jointifs (à moins de TOUCH l'un de l'autre, test par points témoins).
function Ski2Brushes.touch(a, b)
	local alo, ahi = Ski2Brushes.bounds(a)
	local blo, bhi = Ski2Brushes.bounds(b)
	local t = Ski2Brushes.TOUCH
	if
		alo.X > bhi.X + t
		or blo.X > ahi.X + t
		or alo.Y > bhi.Y + t
		or blo.Y > ahi.Y + t
		or alo.Z > bhi.Z + t
		or blo.Z > ahi.Z + t
	then
		return false
	end
	for _, p in witnesses(a) do
		if insideLoose(b, p, t) then
			return true
		end
	end
	for _, p in witnesses(b) do
		if insideLoose(a, p, t) then
			return true
		end
	end
	return false
end

-- Cette méthode permet de dire si deux brushes s'interpénètrent de plus de `depth` studs (un point témoin de l'un
-- est à l'intérieur de l'autre à au moins cette distance de ses faces).
function Ski2Brushes.overlaps(a, b, depth)
	local alo, ahi = Ski2Brushes.bounds(a)
	local blo, bhi = Ski2Brushes.bounds(b)
	if
		alo.X > bhi.X
		or blo.X > ahi.X
		or alo.Y > bhi.Y
		or blo.Y > ahi.Y
		or alo.Z > bhi.Z
		or blo.Z > ahi.Z
	then
		return false
	end
	for _, p in witnesses(a) do
		if insideLoose(b, p, -depth) then
			return true
		end
	end
	for _, p in witnesses(b) do
		if insideLoose(a, p, -depth) then
			return true
		end
	end
	return false
end

-- Cette méthode permet de regrouper des brushes en ensembles jointifs ; renvoie la liste des groupes
-- { name = "G<plus petit identifiant>", members = { [id] = true }, brushes, count, center, lo, hi }, du plus gros au plus
-- petit.
function Ski2Brushes.groups(list)
	local parent = {}
	for _, b in list do
		parent[b.id] = b.id
	end
	-- Cette méthode permet de trouver le représentant du groupe d'un brush (union-find, chemins raccourcis).
	local function find(x)
		while parent[x] ~= x do
			parent[x] = parent[parent[x]]
			x = parent[x]
		end
		return x
	end
	for i = 1, #list do
		for j = i + 1, #list do
			local a, b = list[i], list[j]
			if find(a.id) ~= find(b.id) and Ski2Brushes.touch(a, b) then
				parent[find(a.id)] = find(b.id)
			end
		end
	end
	local byRoot, out = {}, {}
	for _, b in list do
		local r = find(b.id)
		local g = byRoot[r]
		if not g then
			g = { members = {}, brushes = {}, count = 0, minId = math.huge }
			byRoot[r] = g
			table.insert(out, g)
		end
		g.members[b.id] = true
		table.insert(g.brushes, b)
		g.count += 1
		g.minId = math.min(g.minId, b.id)
		local lo, hi = Ski2Brushes.bounds(b)
		g.lo = if g.lo then g.lo:Min(lo) else lo
		g.hi = if g.hi then g.hi:Max(hi) else hi
	end
	for _, g in out do
		g.name = "G" .. g.minId
		g.center = (g.lo + g.hi) / 2
	end
	table.sort(out, function(a, b)
		return if a.count ~= b.count then a.count > b.count else a.minId < b.minId
	end)
	return out
end

-- Cette méthode permet de regrouper les brushes de surf en rails (brushes de surf jointifs, nommés « R<plus petit
-- identifiant> »).
function Ski2Brushes.rails(solids)
	local surf = {}
	for _, b in solids do
		if #b.surf > 0 then
			table.insert(surf, b)
		end
	end
	local out = Ski2Brushes.groups(surf)
	for _, g in out do
		g.name = "R" .. g.minId
	end
	return out
end

-- Brushes retirés (identifiant → raison). Le relevé reste la source : on filtre ici, jamais dans le JSON.
Ski2Brushes.REMOVED = {}
local REMOVED = Ski2Brushes.REMOVED
-- Cette méthode permet de retirer une liste de brushes pour une raison donnée.
local function remove(ids, reason)
	for _, id in ids do
		REMOVED[id] = reason
	end
end
remove({ 263, 264, 265, 266, 267, 268 }, "plateforme flottante du téléporteur secret (mur est, Y 262), rien dessus")
remove({ 567, 568, 569 }, "rampe isolée de l'angle nord-ouest, hors parcours")
remove({ 968, 969 }, "plaquettes de part et d'autre de la fin de la première rampe (Y 85)")
remove({ 269 }, "bloc posé en travers de la crête au départ de la première rampe (dépasse de 7,5 studs)")
remove({ 1757 }, "faux mur gris du passage de la tour du milieu (remplacé par un boost visible)")
-- brushes d'entité sans rôle chez nous (par nom d'entité ; les autres entités restent des solides)
local REMOVED_ENTITIES = {
	["locked uzrasas"] = "inscription « locked » sur la porte de la prison",
	juoda = "croix de la machine à soins (tour du milieu)",
	["lockinta sita"] = "bouton de la prison (sommet de la boucle)",
}
local REMOVED_CLASSES = { func_button = "bouton (prison, soins)" }

-- Cette méthode permet de lister les solides gardés par le générateur (Ski2Brushes.solids sans REMOVED, sans entités
-- retirées ni finitions) ; renvoie aussi la liste des retirés { b, reason }.
function Ski2Brushes.kept(data)
	local removedList = {}
	local solids = Ski2Brushes.solids(data, function(b)
		local e = b.entity or {}
		local reason = REMOVED[b.id]
			or REMOVED_ENTITIES[e.targetname or ""]
			or REMOVED_CLASSES[e.classname or ""]
			or (if Ski2Brushes.isSmall(b, Ski2Brushes.SMALL) then "finition de moins de 3 studs" else nil)
			or (if Ski2Brushes.isSliver(b)
				then "barreau, montant d'échelle ou lettre (moins de 0,3 stud d'épaisseur et de 3 de large)"
				else nil)
		if reason then
			table.insert(removedList, { b = b, reason = reason })
			return false
		end
		return true
	end)
	if Ski2Brushes.SMOOTH then
		-- arrondis des creux entre segments de surf (#663) : brushes ajoutés après le filtre des finitions
		local extra, stats = Ski2Smooth.build(solids)
		Ski2Brushes.smoothStats = stats
		for _, b in extra do
			table.insert(solids, b)
		end
	end
	return solids, removedList
end


return Ski2Brushes
