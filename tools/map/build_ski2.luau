--!nocheck
-- Générateur de Ski2 (#649, finitions #657), maquette grise, exécuté dans Lune sans Studio :
--   lune run tools/map/build_ski2.luau      (racine du worktree, plugin Rojo déconnecté de ce serveur)
-- Lit le relevé des brushes tools/map/ski2_brushes.json (tools/map/ski2_brushes.py, à ne pas éditer à la main) et
-- écrit assets/rbx/Maps/Ski2.rbxm (Workspace.Maps.Ski2). Cf. docs/maps.md « Ski2 ».
-- Conversion : boîte → Part, prisme droit → WedgePart par triangle de sa section (exact) ; autre solide convexe (troncs,
-- segments biseautés des rails courbes) → peau de l'union (BrushSkin : seules les parties de faces à l'air, facettes
-- minces, bandes minces le long des crêtes). Un prisme qui s'enfonce dans un solide à peau prend aussi une peau.
-- Filtré (REMOVED) : finitions de moins de 3 studs, décor des téléporteurs, de la prison et des salles secrètes,
-- éléments hors parcours. Adapté aux règles du jeu : fond mortel (KillHeight), pushes en Boosts (visuel BoostFx), pads
-- de téléport remplacés par des lanceurs, échelles en Ladders (montants et barreaux sans collision).
-- Repère du relevé : studs, Y = 0 au fond de la boîte, X et Z centrés ; la map est posée décalée de OFFSET (hors de
-- l'emprise des autres maps : Radoub et sa mer jusqu'en Z 2 768, Dizzy jusqu'en Z 1 240), attribut SourceOffset.

local fs = require("@lune/fs")
local roblox = require("@lune/roblox")

local BrushSkin = require("./BrushSkin")
local MapBuild = require("./MapBuild")
local Ridge = require("./Ridge")
local Ski2Brushes = require("./Ski2Brushes")
local SpawnSight = require("./SpawnSight")

local CFrame = roblox.CFrame
local Color3 = roblox.Color3
local ColorSequence = roblox.ColorSequence
local Enum = roblox.Enum
local Instance = roblox.Instance
local NumberRange = roblox.NumberRange
local NumberSequence = roblox.NumberSequence
local NumberSequenceKeypoint = roblox.NumberSequenceKeypoint
local Vector2 = roblox.Vector2
local Vector3 = roblox.Vector3

local OUT = "assets/rbx/Maps/Ski2.rbxm"
local OFFSET = Vector3.new(0, 0, 3600) -- studs : la map est posée là (Y inchangé : KillHeight absolu)
local aim, folder, ghost, spawnPoint = MapBuild.aim, MapBuild.folder, MapBuild.ghost, MapBuild.spawnPoint
local SPAWN_SKIN = MapBuild.SPAWN_SKIN
local v3, planesOf = Ski2Brushes.v3, Ski2Brushes.planesOf

local G = 96 -- studs/s² : MovementConfig.GRAVITY (sv_gravity 800 × 0,12)
local SOURCE_SCALE = 0.12 -- stud par unité Source (échelle du relevé, vitesses des pushes)
-- Mort sous cette hauteur de la racine (4,765 studs au-dessus des pieds) : pieds sous ~11, dans les téléporteurs vers la
-- prison qui couvrent le fond de la boîte (Y 0 à 12,7). Plus bas sol marchable : 18,6.
local KILL_HEIGHT = 16
local PERP = 2e-3 -- tolérance (cosinus) pour dire deux faces perpendiculaires ou opposées
local PRISM_TOL = 0.01 -- studs : écart toléré entre un sommet extrudé et la face opposée d'un prisme exact
local WALKABLE_Y = 0.7 -- composante verticale d'une normale de sol (MovementConfig.SURF_NORMAL_Y)
local BOOST_MIN = 6 -- studs : épaisseur minimale d'un volume de boost (un push de 0,6 serait traversé entre deux ticks)
local OVERLAP = 0.05 -- studs : un prisme enfoncé de plus dans un solide à peau prend une peau
local WALL_THICK = 0.1 -- studs : épaisseur de la peau d'un mur ou d'un dessous (pas d'atterrissage dessus)

-- Maquette grise : les rails d'une teinte (toutes leurs faces), la structure d'une autre ; les boosts par leur visuel.
local LOOK = {
	rail = { Color3.fromRGB(96, 124, 160), Enum.Material.SmoothPlastic },
	structure = { Color3.fromRGB(150, 150, 154), Enum.Material.Concrete },
	ladder = { Color3.fromRGB(62, 64, 70), Enum.Material.Metal }, -- montants et barreaux
	boost = { Color3.fromRGB(255, 211, 110), Enum.Material.Neon }, -- BoostFx (or des boosts de l'ancienne Arène)
}
local FOLDERS = { surf = "Ramps", floor = "Floors", wall = "Walls" }

local data = Ski2Brushes.load()
local SOLIDS, removedList = Ski2Brushes.kept(data)

-- index des solides gardés (boîte englobante) : voisins d'une face, test « point dans l'union »
local CELL = 32
local grid = {}
-- Cette méthode permet de calculer la clé d'une cellule de l'index.
local function cellKey(ix, iy, iz)
	return ((ix + 512) * 1024 + (iy + 512)) * 1024 + (iz + 512)
end
for _, b in SOLIDS do
	local lo, hi = Ski2Brushes.bounds(b)
	for ix = math.floor(lo.X / CELL), math.floor(hi.X / CELL) do
		for iy = math.floor(lo.Y / CELL), math.floor(hi.Y / CELL) do
			for iz = math.floor(lo.Z / CELL), math.floor(hi.Z / CELL) do
				local k = cellKey(ix, iy, iz)
				grid[k] = grid[k] or {}
				table.insert(grid[k], b)
			end
		end
	end
end
-- Cette méthode permet de lister les solides gardés dont la boîte touche la boîte (lo, hi).
local function near(lo, hi)
	local seen, out = {}, {}
	for ix = math.floor(lo.X / CELL), math.floor(hi.X / CELL) do
		for iy = math.floor(lo.Y / CELL), math.floor(hi.Y / CELL) do
			for iz = math.floor(lo.Z / CELL), math.floor(hi.Z / CELL) do
				for _, b in grid[cellKey(ix, iy, iz)] or {} do
					if not seen[b] then
						seen[b] = true
						local blo, bhi = Ski2Brushes.bounds(b)
						if
							blo.X <= hi.X
							and bhi.X >= lo.X
							and blo.Y <= hi.Y
							and bhi.Y >= lo.Y
							and blo.Z <= hi.Z
							and bhi.Z >= lo.Z
						then
							table.insert(out, b)
						end
					end
				end
			end
		end
	end
	return out
end
-- Cette méthode permet de savoir si un point est dans l'union des solides gardés.
local function inUnion(p)
	for _, b in grid[cellKey(math.floor(p.X / CELL), math.floor(p.Y / CELL), math.floor(p.Z / CELL))] or {} do
		if BrushSkin.inside({ planes = planesOf(b) }, p, BrushSkin.INSIDE_EPS) then
			return true
		end
	end
	return false
end

-- Cette méthode permet de lister les sommets d'une face dans leur ordre (Vector3).
local function facePoints(b, f)
	local pts = {}
	for _, i in f.v do
		table.insert(pts, v3(b.verts[i + 1]))
	end
	return pts
end

-- Cette méthode permet de dire si une face d'un brush est une face de surf du relevé.
local function isSurfFace(b, fi)
	for _, s in b.surf do
		if s + 1 == fi then
			return true
		end
	end
	return false
end

-- Cette méthode permet de donner le rôle d'une pièce (surf, sol, mur) selon sa face ou son brush.
local function kindOf(isSurf, n)
	if isSurf then
		return "surf"
	end
	return if n.Y > WALKABLE_Y then "floor" else "wall"
end

-- Cette méthode permet de créer une pièce ancrée habillée de `look`, rangée par rôle (`kind`) dans `parent` ; une pièce
-- de surf garde la forme de son brush (`form` : box, prism, skin) pour la sonde (tools/map/ski2_probe.luau).
local function piece(class, cf, size, kind, look, parent, form)
	local p = Instance.new(class)
	p.Anchored = true
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CFrame = cf
	p.Size = size
	p.Color = look[1]
	p.Material = look[2]
	p.Name = kind
	if form and kind == "surf" then
		p:SetAttribute("Form", form)
	end
	p.Parent = parent
	return p
end

-- Cette méthode permet de trouver la paire de faces opposées d'un prisme droit (toutes les autres perpendiculaires) ;
-- renvoie l'indice de la face « chapeau » et la longueur du prisme, ou nil si le brush n'est pas un prisme droit.
local function prismCap(b)
	local faces = b.faces
	for i = 1, #faces do
		local ni = v3(faces[i].n)
		for j = i + 1, #faces do
			if ni:Dot(v3(faces[j].n)) < -1 + PERP then
				local ok = true
				for k, f in faces do
					if k ~= i and k ~= j and math.abs(ni:Dot(v3(f.n))) > PERP then
						ok = false
						break
					end
				end
				if ok then
					local pi = v3(b.verts[faces[i].v[1] + 1])
					local pj = v3(b.verts[faces[j].v[1] + 1])
					local length = math.abs(ni:Dot(pi - pj))
					-- extrudé le long de la normale du chapeau, chaque sommet doit retomber sur un sommet de la face
					-- opposée : un chapeau presque perpendiculaire (tolérance PERP) décale l'autre bout d'un long prisme
					-- de plusieurs centièmes (marche avec le brush voisin)
					for _, a in faces[i].v do
						local q = v3(b.verts[a + 1]) - ni * length
						local hit = false
						for _, c in faces[j].v do
							if (v3(b.verts[c + 1]) - q).Magnitude <= PRISM_TOL then
								hit = true
								break
							end
						end
						if not hit then
							return nil
						end
					end
					return i, length
				end
			end
		end
	end
	return nil
end

-- Cette méthode permet de savoir si un polygone de 4 sommets est un rectangle ; renvoie ses deux côtés.
local function rectangle(pts)
	if #pts ~= 4 then
		return nil
	end
	local e1, e2 = pts[2] - pts[1], pts[4] - pts[1]
	if math.abs(e1.Unit:Dot(e2.Unit)) > PERP or (pts[3] - (pts[2] + e2)).Magnitude > 0.01 then
		return nil
	end
	return e1, e2
end

-- Choix de la conversion : prisme exact, sauf s'il s'enfonce dans un solide à peau (sa face enfouie resterait juste sous
-- la surface) ; répété jusqu'à ce que plus rien ne change.
local skinned = {}
for _, b in SOLIDS do
	-- un arrondi de Ski2Smooth (#663) est toujours posé en peau : il s'appuie sur les rails, ses faces enfouies ne
	-- doivent pas être posées
	if b.smooth or not prismCap(b) then
		skinned[b] = true
	end
end
local changed = true
while changed do
	changed = false
	for _, b in SOLIDS do
		if not skinned[b] then
			local lo, hi = Ski2Brushes.bounds(b)
			for _, o in near(lo, hi) do
				if skinned[o] and o ~= b and Ski2Brushes.overlaps(b, o, OVERLAP) then
					skinned[b] = true
					changed = true
					break
				end
			end
		end
	end
end

MapBuild.checkSun()
local map = Instance.new("Model")
map.Name = "Ski2"
map:SetAttribute("KillHeight", KILL_HEIGHT)
map:SetAttribute("GeneratedBy", "build_ski2")
map:SetAttribute("SourceOffset", OFFSET)
local geometry = folder(map, "Geometry")
folder(geometry, "Clips") -- lu par le code (MapGeometry.REQUIRED_FOLDERS) ; aucun mur d'air dans l'original
local byKind = {}
-- Cette méthode permet de donner le dossier de Geometry d'un rôle de pièce.
local function parents(kind)
	if not byKind[kind] then
		byKind[kind] = folder(geometry, FOLDERS[kind] or "Decor")
	end
	return byKind[kind]
end

local stats = { box = 0, prism = 0, skin = 0, parts = 0, strips = 0, blocks = 0 }

-- Teinte des rails : un brush de surf, un brush à face oblique (ni horizontale ni verticale) qui touche un brush de
-- surf (segments presque verticaux d'une boucle, au-delà des 84° surfables), ou un tronçon mince et court pris entre
-- deux brushes de surf ; la structure (tours, sols, murs droits) garde l'autre teinte.
local RAIL_PIECE = 12 -- studs : plus petite dimension d'un tronçon de rail sans face de surf
local RAIL_LONG = 80 -- studs : plus grande dimension d'un tronçon (au-delà, un mur de tour ou de puits)
local railBrush = {}
for _, b in SOLIDS do
	if #b.surf > 0 then
		railBrush[b] = true
	end
end
-- voisins jointifs, forme (oblique, plus petite dimension) : calculés une fois, puis la teinte se propage le long des
-- tronçons sans face de surf jusqu'à ce que plus rien ne change
local shape = {}
for _, b in SOLIDS do
	if not railBrush[b] then
		local oblique = false
		for _, f in b.faces do
			local y = math.abs(f.n[2])
			if y > 0.02 and y < 0.98 then
				oblique = true
				break
			end
		end
		local lo, hi = Ski2Brushes.bounds(b)
		local size = hi - lo
		local touching = {}
		for _, o in near(lo - Vector3.one, hi + Vector3.one) do
			if o ~= b and Ski2Brushes.touch(b, o) then
				table.insert(touching, o)
			end
		end
		shape[b] = { oblique = oblique, thin = math.min(size.X, size.Y, size.Z) <= RAIL_PIECE and math.max(size.X, size.Y, size.Z) <= RAIL_LONG, touching = touching }
	end
end
local spreading = true
while spreading do
	spreading = false
	for b, sh in shape do
		if not railBrush[b] then
			local n = 0
			for _, o in sh.touching do
				if railBrush[o] then
					n += 1
				end
			end
			-- oblique contre un rail, ou tronçon mince entre deux pièces de rail (sommet d'une boucle : faces
			-- horizontales et verticales seulement)
			if (sh.oblique and n >= 1) or (sh.thin and n >= 2) then
				railBrush[b] = true
				spreading = true
			end
		end
	end
end

-- Cette méthode permet de poser un brush exact : boîte → Part, prisme → coins de sa section.
local function exact(b)
	local cap, length = prismCap(b)
	local rail = #b.surf > 0
	local look = if railBrush[b] then LOOK.rail else LOOK.structure
	local kind = "wall"
	if rail then
		kind = "surf"
	else
		for _, f in b.faces do
			if f.n[2] > WALKABLE_Y then
				kind = "floor"
			end
		end
	end
	local parent = parents(kind)
	local f = b.faces[cap]
	local n = v3(f.n)
	local pts = facePoints(b, f)
	local e1, e2 = rectangle(pts)
	if e1 then
		local center = Vector3.zero
		for _, p in pts do
			center += p
		end
		center = center / 4 - n * (length / 2)
		local x = e1.Unit
		local z = x:Cross(n)
		piece(
			"Part",
			CFrame.fromMatrix(center, x, n, z),
			Vector3.new(e1.Magnitude, length, e2.Magnitude),
			kind,
			look,
			parent,
			"box"
		)
		stats.box += 1
		stats.parts += 1
	else
		for k = 2, #pts - 1 do
			for _, w in Ridge.triangleWedges(pts[1], pts[k], pts[k + 1], n, length) do
				piece("WedgePart", w.cframe, w.size, kind, look, parent, "prism")
				stats.parts += 1
			end
		end
		stats.prism += 1
	end
end

local ARC_MARGIN = 0.06 -- studs : une face de surf d'origine n'est retirée que là où un arrondi la dépasse d'autant
-- Cette méthode permet de donner les plans d'un arrondi dont la surface (faces `arc`) est abaissée d'ARC_MARGIN
-- lorsqu'on retire d'une face de surf d'origine la partie qu'il recouvre.
local function loweredPlanes(o)
	if not o.lowered then
		local out = {}
		for i, pl in planesOf(o) do
			out[i] = if o.faces[i].arc then { n = pl.n, d = pl.d - ARC_MARGIN } else pl
		end
		o.lowered = out
	end
	return o.lowered
end

-- Cette méthode permet de poser la peau d'un brush : chaque face réduite à sa partie à l'air (hors des autres solides),
-- en facettes d'au plus 0,6 stud vers l'intérieur, bandes minces là où une facette épaisse sortirait de l'union.
local function skin(b)
	local look = if railBrush[b] then LOOK.rail else LOOK.structure
	local me = { id = b.id, planes = planesOf(b), strict = b.smooth }
	local lo, hi = Ski2Brushes.bounds(b)
	-- Raccord d'un arrondi (#663) avec les faces de surf d'origine, réglé à la sonde (Probe.joints) : aucune arête ne doit
	-- dépasser, même de 0,01 stud. La boîte du joueur accroche une arête saillante de biais (contact arête contre arête)
	-- et perd 20 à 50 % de son énergie en un tick (mesuré).
	-- - La surface d'un arrondi (faces `arc`) n'est découpée que par les autres arrondis : elle part 0,05 stud sous la
	--   face d'origine et en émerge par un simple croisement. Découpée au croisement calculé, son bord dépassait de
	--   0,009 stud (les plans du relevé ne sont pas exacts, les faces empilées d'un rail ne sont pas dans le même plan).
	-- - Une face de surf d'origine n'est retirée sous un arrondi que là où l'arc la dépasse d'ARC_MARGIN : elle
	--   continue un peu sous l'arc, son bord est caché dessous. Gardée entière sous l'arc, elle laissait dépasser les
	--   petites marches d'origine entre brushes empilés ; retirée dès le croisement, son bord pouvait dépasser.
	-- - Les autres faces d'origine (murs, dessus) sont retirées sous un arrondi comme sous tout solide.
	local others, surfCover, smooths = {}, {}, {}
	for _, o in near(lo - Vector3.one * 0.1, hi + Vector3.one * 0.1) do
		if o ~= b then
			local other = { id = o.id, planes = planesOf(o), exact = not skinned[o], strict = o.smooth }
			table.insert(others, other)
			if o.smooth then
				table.insert(smooths, other)
				table.insert(surfCover, { id = o.id, planes = loweredPlanes(o), exact = false, strict = true })
			else
				table.insert(surfCover, other)
			end
		end
	end
	for fi, f in b.faces do
		local n = v3(f.n)
		local pts = facePoints(b, f)
		if #pts >= 3 then
			local d = n:Dot(pts[1])
			local depth = 0
			for _, v in b.verts do
				depth = math.max(depth, d - n:Dot(v3(v)))
			end
			local surfFace = isSurfFace(b, fi)
			-- surf et dessus marchable : épaisse (on s'y enfonce à l'atterrissage) ; mur et dessous : mince, sinon sa
			-- facette passerait sous la face de surf voisine (face en travers dans l'épaisseur où l'on s'enfonce)
			local full = surfFace or n.Y > WALKABLE_Y
			local thick = math.min(if full then BrushSkin.THICK else WALL_THICK, depth * 0.45)
			local kind = kindOf(surfFace, n)
			local cover = if b.smooth then (if f.arc then smooths else others) elseif surfFace then surfCover else others
			local pieces, o, u, v = BrushSkin.exposed({ pts = pts, n = n }, me, cover)
			for _, poly in pieces do
				for _, slab in BrushSkin.slabs(poly, o, u, v, n, thick, inUnion) do
					if slab.thick < thick then
						stats.strips += 1
					end
					for _, w in BrushSkin.blocks(slab.pts, n, slab.thick) do
						piece(w.class, w.cframe, w.size, kind, look, parents(kind), "skin")
						stats.parts += 1
						if w.class == "Part" then
							stats.blocks += 1
						end
					end
				end
			end
		end
	end
	stats.skin += 1
end

local t0 = os.clock()
for _, b in SOLIDS do
	if skinned[b] then
		skin(b)
	else
		exact(b)
	end
end
print(string.format("  conversion : %.1f s", os.clock() - t0))

-- Cette méthode permet de trouver le dessus du sol sous un point (premier solide gardé sous `y`), ou nil.
local function floorBelow(x, y, z)
	local best = nil
	for _, b in SOLIDS do
		local lo, hi = -math.huge, math.huge
		local cut = false
		for _, pl in planesOf(b) do
			local nn = pl.n
			local rest = nn.X * x + nn.Z * z
			if math.abs(nn.Y) < 1e-6 then
				if rest > pl.d + 1e-4 then
					cut = true
					break
				end
			else
				local yy = (pl.d - rest) / nn.Y
				if nn.Y > 0 then
					hi = math.min(hi, yy)
				else
					lo = math.max(lo, yy)
				end
			end
		end
		if not cut and lo < hi and hi <= y + 1e-3 and (best == nil or hi > best) then
			best = hi
		end
	end
	return best
end

-- Cette méthode permet de savoir si un point est dans un solide gardé.
local function inSolid(p)
	for _, b in SOLIDS do
		if BrushSkin.inside({ planes = planesOf(b) }, p, -0.01) then
			return true
		end
	end
	return false
end

-- Cette méthode permet de créer un volume invisible sans collision (boost, échelle) dans `parent`.
local function volume(name, cf, size, parent)
	local p = ghost(Instance.new("Part"))
	p.Anchored = true
	p.Transparency = 1
	p.CastShadow = false
	p.Name = name
	p.CFrame = cf
	p.Size = size
	p.Parent = parent
	return p
end

-- Échelles : volume devant le mur (LookVector = normale sortante, cf. docs/maps.md « Ce que le code attend »), et une
-- échelle dessinée (deux montants, barreaux tous les 1,2 stud, sans collision ni requête) au lieu du brush d'origine
-- (invisible dans le jeu d'origine).
local ladders = folder(map, "Ladders")
local ladderDecor = folder(map, "LadderDecor")
local ladderCount = 0
-- Cette méthode permet de poser une pièce de décor d'échelle (sans collision ni requête).
local function rung(cf, size)
	local p = ghost(Instance.new("Part"))
	p.Anchored = true
	p.CFrame = cf
	p.Size = size
	p.Color = LOOK.ladder[1]
	p.Material = LOOK.ladder[2]
	p.Name = "LadderPart"
	p.Parent = ladderDecor
	return p
end
for _, b in data.brushes do
	if b.where == "arena" and b.role == "ladder" then
		local lo, hi = Ski2Brushes.bounds(b)
		local size, center = hi - lo, (lo + hi) / 2
		-- axe mince (horizontal) : le mur est du côté où l'on entre dans un solide, la normale sortante de l'autre
		local axis = if size.X < size.Z then Vector3.new(1, 0, 0) else Vector3.new(0, 0, 1)
		local half = if size.X < size.Z then size.X / 2 else size.Z / 2
		local probe = Vector3.new(center.X, lo.Y + 1, center.Z)
		local out = if inSolid(probe - axis * (half + 0.5)) then axis else -axis
		assert(not inSolid(probe + out * (half + 0.5)), "échelle " .. b.id .. " sans mur d'un seul côté")
		local width = if size.X < size.Z then size.Z else size.X
		local h = size.Y + 5.6 -- dépasse le haut du mur d'une hauteur de corps
		local wall = center - out * half
		local base = Vector3.new(wall.X, lo.Y, wall.Z)
		local frame = aim(base, out)
		volume("Ladder", frame * CFrame.new(0, h / 2, -1.25), Vector3.new(width, h, 2.5), ladders)
		-- décor : montants aux bords, barreaux en travers, à 0,3 stud du mur (comme les échelles de Radoub)
		local railX = width / 2 - 0.4
		for _, side in { -railX, railX } do
			rung(frame * CFrame.new(side, size.Y / 2, -0.3), Vector3.new(0.3, size.Y, 0.3))
		end
		for y = 1, size.Y - 0.5, 1.2 do
			rung(frame * CFrame.new(0, y, -0.3), Vector3.new(2 * railX, 0.2, 0.2))
		end
		ladderCount += 1
	end
end

-- Visuels des boosts (BoostFx, comme les boosts de l'ancienne Arène) : pièces d'or lumineuses sans collision ni requête,
-- cadres, chevrons dans le sens de la poussée, colonne translucide d'un geyser, particules.
local fx = folder(map, "BoostFx")
-- Cette méthode permet de poser une pièce de visuel de boost.
local function fxPart(cf, size, transparency)
	local p = ghost(Instance.new("Part"))
	p.Anchored = true
	p.CFrame = cf
	p.Size = size
	p.Color = LOOK.boost[1]
	p.Material = LOOK.boost[2]
	p.CastShadow = false
	p.Transparency = transparency or 0
	p.Name = "BoostFx"
	p.Parent = fx
	return p
end
-- Cette méthode permet de poser une barre lumineuse de `a` à `b`.
local function bar(a, b, thick)
	local d = b - a
	if d.Magnitude < 1e-3 then
		return
	end
	return fxPart(aim((a + b) / 2, d), Vector3.new(thick, thick, d.Magnitude))
end
-- Cette méthode permet de poser un cadre rectangulaire (centre, axes `right` et `up` unitaires, largeur, hauteur).
local function rect(c, right, up, w, h, thick)
	local r, u = right * (w / 2), up * (h / 2)
	bar(c - r - u, c + r - u, thick)
	bar(c - r + u, c + r + u, thick)
	bar(c - r - u, c - r + u, thick)
	bar(c + r - u, c + r + u, thick)
end
-- Cette méthode permet de poser un chevron (pointe vers `dir`, bras dans le plan de `side`) de taille `s`.
local function chevron(tip, dir, side, s, thick)
	for _, sg in { -1, 1 } do
		bar(tip, tip - dir * s + side * (sg * s * 0.8), thick)
	end
end
-- Cette méthode permet d'accrocher un flux de particules à une pièce invisible (`cf` : LookVector = sens du flux,
-- `size` : zone d'émission).
local function stream(cf, size, speed, rate)
	local p = fxPart(cf, size, 1)
	p.Name = "BoostStream"
	local e = Instance.new("ParticleEmitter")
	e.Color = ColorSequence.new(LOOK.boost[1])
	e.LightEmission = 0.6
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 0.2) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	e.Speed = NumberRange.new(speed * 0.8, speed)
	e.Lifetime = NumberRange.new(0.6, 1)
	e.Rate = rate
	e.SpreadAngle = Vector2.new(3, 3)
	e.EmissionDirection = Enum.NormalId.Front
	e.Parent = p
	return p
end
-- Cette méthode permet de dessiner un boost en porte (volume `cf`/`size`, LookVector = sens de la poussée) : cadre sur
-- la face d'entrée, trois chevrons au milieu, flux de particules.
local function gateFx(cf, size)
	local dir, right, up = cf.LookVector, cf.RightVector, cf.UpVector
	local c = cf.Position
	local thick = math.clamp(math.min(size.X, size.Y) / 30, 0.4, 1.2)
	rect(c - dir * (size.Z / 2), right, up, size.X, size.Y, thick)
	local s = math.clamp(math.min(size.X, size.Y) * 0.18, 1.5, 6)
	for k = -1, 1 do
		chevron(c + dir * (k * s * 1.2 + s / 2), dir, right, s, thick)
	end
	stream(cf * CFrame.new(0, 0, size.Z / 2), Vector3.new(size.X * 0.8, size.Y * 0.8, 0.2), 40, 30)
end
-- Cette méthode permet de dessiner un geyser (pied `base`, hauteur `h`, rayon `r`) : anneau au sol, colonne
-- translucide, flux montant.
local function geyserFx(base, h, r)
	local ring = fxPart(CFrame.new(base + Vector3.new(0, 0.15, 0)) * CFrame.Angles(0, 0, math.pi / 2), Vector3.new(0.3, 2 * r, 2 * r))
	ring.Shape = Enum.PartType.Cylinder
	local col = fxPart(
		CFrame.new(base + Vector3.new(0, h / 2, 0)) * CFrame.Angles(0, 0, math.pi / 2),
		Vector3.new(h, 2 * r * 0.8, 2 * r * 0.8),
		0.85
	)
	col.Shape = Enum.PartType.Cylinder
	stream(aim(base + Vector3.new(0, 0.5, 0), Vector3.new(0, 1, 0)), Vector3.new(2 * r * 0.7, 2 * r * 0.7, 0.2), 60, 25)
end
-- Cette méthode permet de dessiner un lanceur posé (`at` : départ, `v` : vitesse donnée) : flèche de chevrons vers la
-- direction de départ.
local function arrowFx(at, v)
	local dir = v.Unit
	local side = dir:Cross(Vector3.new(0, 1, 0))
	if side.Magnitude < 0.1 then
		side = Vector3.new(1, 0, 0)
	end
	side = side.Unit
	for k = 0, 2 do
		chevron(at + dir * (k * 2.5 + 2), dir, side, 2, 0.5)
	end
end

-- Boosts : pushes de l'original (ascenseur → geyser, horizontaux → lanceurs, passage de la tour → portique qui
-- n'abaisse jamais la vitesse), pads de téléport → lanceurs
local boosts = folder(map, "Boosts")
local pushCount = 0
local LIFT_APEX = 426
local LIFT_EXIT = Vector3.new(0, 15, 60)
local ROOT_ABOVE_FEET = 4.765 -- SpawnCheck.ROOT_TO_FEET : les volumes de boost sont testés sur la racine
-- Passage sous la tour du milieu (push de 96 studs/s vers +Z dans un portail de 54 × 116) : portique de 14 studs
-- d'épaisseur (traversé sans saut entre deux ticks à 420 studs/s) qui amène la vitesse horizontale à TOWER_SPEED si elle
-- est en dessous et la garde au-dessus (MapRules.velocityAfter). TOWER_SPEED = la vitesse du push d'origine : depuis
-- l'arrêt, le joueur se pose sur le rail en losange 120 studs au nord (mesuré) ; à 250, il passe au-dessus de tout et
-- sort de l'arène (mesuré, docs/maps.md « Ski2 »).
local TOWER_PUSH = Vector3.new(-17.3, 146.6, 238.6)
local TOWER_SPEED = 96
local TOWER_DEPTH = 14

-- Cette méthode permet de poser un boost (Kind, Velocity) sur une boîte alignée min/max, épaissie à BOOST_MIN.
local function boost(parent, name, lo, hi, kind, velocity)
	local size = hi - lo
	size = Vector3.new(math.max(size.X, BOOST_MIN), math.max(size.Y, BOOST_MIN), math.max(size.Z, BOOST_MIN))
	local p = volume(name, CFrame.new((lo + hi) / 2), size, parent)
	p:SetAttribute("Kind", kind)
	p:SetAttribute("Velocity", velocity)
	return p
end

-- Cette méthode permet de convertir une direction Source « tangage lacet roulis » (degrés) en direction du repère
-- Roblox du relevé (X = x, Y = z, Z = -y Source).
local function sourceDir(angles)
	local p, y = string.match(angles, "^(%S+)%s+(%S+)")
	p, y = math.rad(tonumber(p)), math.rad(tonumber(y))
	return Vector3.new(math.cos(y) * math.cos(p), -math.sin(p), -math.sin(y) * math.cos(p))
end

-- Cette méthode permet de calculer la vitesse de départ d'un saut balistique de `from` à `to` (pieds), le sommet
-- `rise` studs au-dessus du plus haut des deux.
local function ballistic(from, to, rise)
	local apex = math.max(from.Y, to.Y) + rise
	local up = math.sqrt(2 * (apex - from.Y) / G)
	local down = math.sqrt(2 * (apex - to.Y) / G)
	local t = up + down
	return Vector3.new((to.X - from.X) / t, G * up, (to.Z - from.Z) / t)
end

for _, e in data.entities do
	if e.classname == "trigger_push" and e.inArena then
		local dir = sourceDir(e.pushdir)
		local lo, hi = v3(e.min), v3(e.max)
		local center = (lo + hi) / 2
		if dir.Y > 0.99 then
			local floor = assert(floorBelow(center.X, lo.Y + 1, center.Z), "sol sous l'ascenseur")
			local v = math.sqrt(2 * G * (LIFT_APEX - floor))
			boost(
				boosts,
				"Lift",
				Vector3.new(lo.X, floor, lo.Z),
				Vector3.new(hi.X, floor + 8, hi.Z),
				"Geyser",
				Vector3.new(0, v, 0)
			)
			geyserFx(Vector3.new(center.X, floor, center.Z), LIFT_APEX - floor, math.min(hi.X - lo.X, hi.Z - lo.Z) / 2)
			-- sortie au sommet : la racine y entre quand les pieds passent ~420, en montant encore
			boost(
				boosts,
				"LiftExit",
				Vector3.new(lo.X, LIFT_APEX - 1.2, lo.Z),
				Vector3.new(hi.X, LIFT_APEX + 4.8, hi.Z),
				"Launcher",
				LIFT_EXIT
			)
			arrowFx(Vector3.new(center.X, LIFT_APEX + 2, center.Z), LIFT_EXIT)
		elseif (center - TOWER_PUSH).Magnitude < 1 then
			local size = Vector3.new(hi.X - lo.X, hi.Y - lo.Y, TOWER_DEPTH)
			local mid = Vector3.new(center.X, center.Y, hi.Z - TOWER_DEPTH / 2)
			local cf = aim(mid, dir)
			local p = volume("TowerPortal", cf, size, boosts)
			p:SetAttribute("Kind", "Portal")
			p:SetAttribute("TargetSpeed", TOWER_SPEED)
			gateFx(cf, size)
		else
			local p = boost(boosts, "Push", lo, hi, "Launcher", dir * (tonumber(e.speed) * SOURCE_SCALE))
			gateFx(aim(p.CFrame.Position, dir), Vector3.new(
				math.abs(dir.Z) * p.Size.X + math.abs(dir.X) * p.Size.Z,
				p.Size.Y,
				math.abs(dir.X) * p.Size.X + math.abs(dir.Z) * p.Size.Z
			))
		end
		pushCount += 1
	end
end

-- Pads de téléport de la plateforme ouest (Y 92 au fond de fosses de 12 studs) : pas de téléporteurs chez nous, chaque
-- pad devient un lanceur vers un sol haut, comme sa destination d'origine (salle d'apparition → son toit, tour nord).
-- Arc calculé depuis le bord de la fosse (pieds à LAUNCH_Y) : `rise` studs au-dessus du plus haut des deux points ;
-- dégagement vérifié sur tout l'arc (pieds, milieu, tête) contre les brushes du relevé, et mesuré avec la sonde depuis
-- le centre et deux coins de la fosse (docs/maps.md « Ski2 »).
-- `twoStage` : l'arc direct depuis la fosse touche le pilier du complexe d'apparition ou traverse un push quand on
-- tombe à 10 studs du centre ; le pad est alors un geyser vertical (colonne libre jusqu'au ciel) et un second lanceur,
-- au-dessus du pad (pieds de STAGE2_Y à STAGE2_Y + 10), part vers la cible depuis une zone dégagée.
local LAUNCH_Y = 104.5
local PAD_FLOOR = 92
local STAGE2_Y = 292
local ROOF = { -15, 254.6, -300 } -- toit de la salle d'apparition
local NORTH_TOWER = { -60, 236.5, 215 } -- sommet de la tour nord (échelles du puits nord)
local PADS = {
	ctspawn = { to = ROOF, rise = 70, twoStage = true },
	tspawn = { to = ROOF, rise = 70, twoStage = true },
	jail_button = { to = ROOF, rise = 70, twoStage = true },
	top1 = { to = ROOF, rise = 70 },
	top2 = { to = NORTH_TOWER, rise = 20 },
	weapon_room = { to = ROOF, rise = 70 },
}
local padCount = 0
for _, e in data.entities do
	local pad = PADS[e.target]
	-- les pads sont doublés dans le relevé (fine plaque au bord et volume au fond de la fosse) : le volume du fond
	if e.classname == "trigger_teleport" and e.inArena and pad and e.min[2] < PAD_FLOOR then
		local lo, hi = v3(e.min), v3(e.max)
		local center = (lo + hi) / 2
		local r = math.min(hi.X - lo.X, hi.Z - lo.Z) / 2 - 0.5
		if pad.twoStage then
			-- geyser au fond de la fosse (racine d'un joueur debout sur le pad), sommet des pieds 18 studs au-dessus du
			-- second lanceur ; celui-ci part de STAGE2_Y
			local up = math.sqrt(2 * G * (STAGE2_Y + 18 - PAD_FLOOR))
			local root = PAD_FLOOR + ROOT_ABOVE_FEET
			boost(
				boosts,
				"Pad_" .. e.target,
				Vector3.new(lo.X, root - 3, lo.Z),
				Vector3.new(hi.X, root + 3, hi.Z),
				"Geyser",
				Vector3.new(0, up, 0)
			):SetAttribute("Cooldown", 1)
			local v = ballistic(Vector3.new(center.X, STAGE2_Y, center.Z), v3(pad.to), pad.rise)
			boost(
				boosts,
				"Pad_" .. e.target .. "_Haut",
				Vector3.new(lo.X, STAGE2_Y + ROOT_ABOVE_FEET, lo.Z),
				Vector3.new(hi.X, STAGE2_Y + 10 + ROOT_ABOVE_FEET, hi.Z),
				"Launcher",
				v
			):SetAttribute("Cooldown", 1)
			geyserFx(Vector3.new(center.X, PAD_FLOOR, center.Z), STAGE2_Y - PAD_FLOOR, r)
			arrowFx(Vector3.new(center.X, STAGE2_Y + 2, center.Z), v)
		else
			local v = ballistic(Vector3.new(center.X, LAUNCH_Y, center.Z), v3(pad.to), pad.rise)
			-- de la fosse jusqu'au bord (racine à 4,8 studs au-dessus des pieds) : on part dès qu'on passe au-dessus
			boost(
				boosts,
				"Pad_" .. e.target,
				Vector3.new(lo.X, PAD_FLOOR, lo.Z),
				Vector3.new(hi.X, LAUNCH_Y + 4, hi.Z),
				"Launcher",
				v
			):SetAttribute("Cooldown", 1)
			local ring = fxPart(
				CFrame.new(center.X, PAD_FLOOR + 0.15, center.Z) * CFrame.Angles(0, 0, math.pi / 2),
				Vector3.new(0.3, 2 * r, 2 * r)
			)
			ring.Shape = Enum.PartType.Cylinder
			arrowFx(Vector3.new(center.X, PAD_FLOOR + 3, center.Z), v)
			stream(
				aim(Vector3.new(center.X, PAD_FLOOR + 0.5, center.Z), v),
				Vector3.new(2 * r * 0.7, 2 * r * 0.7, 0.2),
				50,
				20
			)
		end
		padCount += 1
	end
end

-- Apparitions : info_player_* de l'original, pieds posés sur le sol par rayon, regard du lacet d'origine ; zones T et
-- CT (deux cellules de la salle d'apparition séparées par un pilier)
local spawns = folder(map, "GroundSpawns")
local spawnCount = 0
for _, e in data.entities do
	local team = if e.classname == "info_player_terrorist"
		then "T"
		elseif e.classname == "info_player_counterterrorist" then "CT"
		else nil
	if team then
		local p = v3(e.pos)
		local floor = assert(floorBelow(p.X, p.Y + 1, p.Z), "apparition sans sol")
		local feet = Vector3.new(p.X, floor + SPAWN_SKIN + 0.5, p.Z)
		local look = sourceDir(e.angles)
		spawnCount += 1
		spawnPoint(
			spawns,
			string.format("%s%02d", team, spawnCount),
			aim(feet, Vector3.new(look.X, 0, look.Z)),
			team,
			team
		)
	end
end

-- décalage de toute la map hors de l'emprise des autres maps
for _, p in map:GetDescendants() do
	if p:IsA("BasePart") then
		p.CFrame = p.CFrame + OFFSET
	end
end

local sightTested, sightVisible = SpawnSight.check(map)
print(
	string.format("  vues entre zones d'apparition : %d paire(s) testée(s), %d visible(s)", sightTested, #sightVisible)
)
t0 = os.clock()
local small, culled, kept = MapBuild.cullShadows(map)
print(
	string.format(
		"  ombres : %d petites pièces et %d pièces masquées coupées, %d gardées (%.1f s)",
		small,
		culled,
		kept,
		os.clock() - t0
	)
)
table.sort(removedList, function(a, b)
	return a.b.id < b.b.id
end)
local byReason = {}
for _, r in removedList do
	byReason[r.reason] = byReason[r.reason] or {}
	table.insert(byReason[r.reason], r.b)
end
print("  brushes retirés :")
for reason, list in byReason do
	local lo, hi = Ski2Brushes.bounds(list[1])
	local c = (lo + hi) / 2 + OFFSET
	local ids = {}
	for k, b in list do
		if k > 8 then
			table.insert(ids, "…")
			break
		end
		table.insert(ids, tostring(b.id))
	end
	print(
		string.format(
			"    %d : %s (%s ; premier vers (%.0f, %.0f, %.0f))",
			#list,
			reason,
			table.concat(ids, ", "),
			c.X,
			c.Y,
			c.Z
		)
	)
end
fs.writeFile(OUT, roblox.serializeModel({ map }))
print(
	string.format(
		"Ski2 : %d brushes gardés (%d boîtes, %d prismes, %d en peau, %d bandes minces) -> %d pièces dont %d blocs de"
			.. " peau, %d échelles, %d pushes, %d pads, %d spawns, KillHeight %d, décalage (%d, %d, %d) -> %s",
		#SOLIDS,
		stats.box,
		stats.prism,
		stats.skin,
		stats.strips,
		stats.parts,
		stats.blocks,
		ladderCount,
		pushCount,
		padCount,
		spawnCount,
		KILL_HEIGHT,
		OFFSET.X,
		OFFSET.Y,
		OFFSET.Z,
		OUT
	)
)
