--!nocheck
-- Générateur de Ski2 (#649), maquette grise, exécuté dans Lune sans Studio :
--   lune run tools/map/build_ski2.luau      (racine du worktree, plugin Rojo déconnecté de ce serveur)
-- Lit le relevé des brushes tools/map/ski2_brushes.json (tools/map/ski2_brushes.py, à ne pas éditer à la main) et
-- écrit assets/rbx/Maps/Ski2.rbxm (Workspace.Maps.Ski2). Conversion brush par brush, sans pièce imbriquée (cf.
-- docs/maps.md « Ski2 ») : boîte → Part, prisme droit → WedgePart par triangle de sa section (exact), autre solide
-- convexe → coque de WedgePart minces, une facette par triangle de chaque face (Ridge.triangleWedges). Adapté aux règles
-- du jeu : fond mortel (KillHeight), pushes en Boosts, pads de téléport remplacés par des lanceurs, échelles en Ladders.
-- Repère du relevé : studs, Y = 0 au fond de la boîte, X et Z centrés ; la map est posée telle quelle (aucune autre map
-- à l'origine : Dizzy est en X 2000, Radoub en X -2000).

local fs = require("@lune/fs")
local serde = require("@lune/serde")
local roblox = require("@lune/roblox")

local MapBuild = require("./MapBuild")
local Ridge = require("./Ridge")
local SpawnSight = require("./SpawnSight")

local CFrame = roblox.CFrame
local Color3 = roblox.Color3
local Enum = roblox.Enum
local Instance = roblox.Instance
local Vector3 = roblox.Vector3

local SRC = "tools/map/ski2_brushes.json"
local OUT = "assets/rbx/Maps/Ski2.rbxm"
local folder, ghost, spawnPoint = MapBuild.folder, MapBuild.ghost, MapBuild.spawnPoint
local SPAWN_SKIN = MapBuild.SPAWN_SKIN

local G = 96 -- studs/s² : MovementConfig.GRAVITY (sv_gravity 800 × 0,12)
local SOURCE_SCALE = 0.12 -- stud par unité Source (échelle du relevé, vitesses des pushes)
-- Mort sous cette hauteur de la racine (4,765 studs au-dessus des pieds) : pieds sous ~11, dans les téléporteurs vers la
-- prison qui couvrent le fond de la boîte (Y 0 à 12,7). Plus bas sol marchable : 18,6.
local KILL_HEIGHT = 16
local PERP = 2e-3 -- tolérance (cosinus) pour dire deux faces perpendiculaires ou opposées
local SHELL_THICK = 0.6 -- studs : épaisseur d'une facette de coque (Ridge.THICK), réduite pour un solide mince
local WALKABLE_Y = 0.7 -- composante verticale d'une normale de sol (MovementConfig.SURF_NORMAL_Y)
local BOOST_MIN = 6 -- studs : épaisseur minimale d'un volume de boost (un push de 0,6 serait traversé entre deux ticks)

-- Maquette grise : une teinte par type de face (surf, sol, mur) ; l'habillage viendra plus tard.
local LOOK = {
	surf = { Color3.fromRGB(96, 124, 160), Enum.Material.SmoothPlastic },
	floor = { Color3.fromRGB(150, 144, 134), Enum.Material.Concrete },
	wall = { Color3.fromRGB(196, 194, 188), Enum.Material.SmoothPlastic },
	fake = { Color3.fromRGB(196, 194, 188), Enum.Material.SmoothPlastic }, -- faux murs traversables
	ladder = { Color3.fromRGB(214, 170, 60), Enum.Material.SmoothPlastic }, -- repère visible des échelles
	pad = { Color3.fromRGB(90, 200, 120), Enum.Material.Neon }, -- repère des lanceurs (anciens pads de téléport)
}
local FOLDERS = { surf = "Ramps", floor = "Floors", wall = "Walls" }

-- Brushes d'entité traversables : func_brush posé sur le push du puits nord (le push serait inutile s'il était solide).
local FAKE_IDS = { [1757] = true }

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
-- Ascenseur de la haute tour (push vertical de 120 studs/s sur 383 studs) : un geyser au pied, réglé pour monter les
-- pieds à LIFT_APEX, sous le plafond du puits (433,4, tête comprise). Le push d'origine gardait le joueur en haut ; un
-- geyser ne laisse qu'une demi-seconde au sommet, trop peu pour sortir en l'air : un lanceur de sortie (LIFT_EXIT) au
-- sommet du puits le pousse par l'ouverture +Z sur le palier (Y 418,1).
local ROOT_ABOVE_FEET = 4.765 -- SpawnCheck.ROOT_TO_FEET : les volumes de boost sont testés sur la racine
local LIFT_APEX = 426
local LIFT_EXIT = Vector3.new(0, 15, 60)

local function v3(t)
	return Vector3.new(t[1], t[2], t[3])
end

-- Cette méthode permet de lire les plans d'un brush (normale sortante, distance) lorsqu'on teste un point ou un rayon
-- contre son volume convexe.
local function planesOf(b)
	if b.planes then
		return b.planes
	end
	local out = {}
	for _, f in b.faces do
		local n = v3(f.n)
		local p = v3(b.verts[f.v[1] + 1])
		table.insert(out, { n = n, d = n:Dot(p) })
	end
	b.planes = out
	return out
end

-- Cette méthode permet de donner l'intervalle de Y d'un brush sur la verticale (x, z), ou nil s'il ne la coupe pas.
local function verticalSpan(b, x, z)
	local lo, hi = -math.huge, math.huge
	for _, pl in planesOf(b) do
		local n = pl.n
		local rest = n.X * x + n.Z * z
		if math.abs(n.Y) < 1e-6 then
			if rest > pl.d + 1e-4 then
				return nil
			end
		else
			local y = (pl.d - rest) / n.Y
			if n.Y > 0 then
				hi = math.min(hi, y)
			else
				lo = math.max(lo, y)
			end
		end
	end
	return if lo < hi then { lo, hi } else nil
end

-- Cette méthode permet de savoir si un point est dans un brush (volume convexe, marge `eps`).
local function inside(b, p, eps)
	for _, pl in planesOf(b) do
		if pl.n:Dot(p) > pl.d - eps then
			return false
		end
	end
	return true
end

-- Cette méthode permet de lister les sommets d'une face dans leur ordre (Vector3).
local function facePoints(b, f)
	local pts = {}
	for _, i in f.v do
		table.insert(pts, v3(b.verts[i + 1]))
	end
	return pts
end

-- Cette méthode permet de donner le type d'une face (surf, sol, mur) lorsqu'on choisit sa teinte.
local function faceKind(b, fi)
	for _, s in b.surf do
		if s + 1 == fi then
			return "surf"
		end
	end
	return if b.faces[fi].n[2] > WALKABLE_Y then "floor" else "wall"
end

-- Cette méthode permet de donner le type d'un brush posé d'une pièce (boîte, prisme) : surf s'il porte une face de
-- surf, sol s'il porte un dessus marchable, mur sinon.
local function brushKind(b)
	if #b.surf > 0 then
		return "surf"
	end
	for _, f in b.faces do
		if f.n[2] > WALKABLE_Y then
			return "floor"
		end
	end
	return "wall"
end

-- Cette méthode permet de créer une pièce ancrée habillée selon `kind` et de la ranger dans `parent` ; une pièce de surf
-- garde la forme de son brush (`form` : box, prism, shell) pour la sonde (tools/map/ski2_probe.luau).
local function piece(class, cf, size, kind, parent, form)
	local p = Instance.new(class)
	p.Anchored = true
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CFrame = cf
	p.Size = size
	local look = LOOK[kind]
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
					return i, math.abs(ni:Dot(pi - pj))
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

-- Cette méthode permet de poser les coins d'un triangle (Ridge.triangleWedges) dans `parent`.
local function wedges(a, b, c, n, thick, kind, parent, form)
	local count = 0
	for _, w in Ridge.triangleWedges(a, b, c, n, thick) do
		piece("WedgePart", w.cframe, w.size, kind, parent, form)
		count += 1
	end
	return count
end

local stats = { box = 0, prism = 0, shell = 0, parts = 0 }

-- Cette méthode permet de convertir un brush en pièces Roblox : boîte → Part, prisme droit → coins exacts de sa section,
-- autre solide → coque de facettes minces (teinte par face). `forced` impose un type (faux murs, repères).
local function convert(b, parents, forced)
	local cap, length = prismCap(b)
	if cap then
		local kind = forced or brushKind(b)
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
				parent,
				"box"
			)
			stats.box += 1
			stats.parts += 1
		else
			for k = 2, #pts - 1 do
				stats.parts += wedges(pts[1], pts[k], pts[k + 1], n, length, kind, parent, "prism")
			end
			stats.prism += 1
		end
		return
	end
	-- coque : chaque face en facettes, épaisses de SHELL_THICK vers l'intérieur (au plus 45 % du solide dessous)
	for fi, f in b.faces do
		local n = v3(f.n)
		local pts = facePoints(b, f)
		if #pts >= 3 then
			local d = n:Dot(pts[1])
			local depth = 0
			for _, v in b.verts do
				depth = math.max(depth, d - n:Dot(v3(v)))
			end
			local thick = math.min(SHELL_THICK, depth * 0.45)
			local kind = forced or faceKind(b, fi)
			for k = 2, #pts - 1 do
				stats.parts += wedges(pts[1], pts[k], pts[k + 1], n, thick, kind, parents(kind), "shell")
			end
		end
	end
	stats.shell += 1
end

local data = serde.decode("json", fs.readFile(SRC))
local SOLIDS = {}
for _, b in data.brushes do
	if b.where == "arena" and (b.role == "solid" or b.role == "entity") and not FAKE_IDS[b.id] then
		table.insert(SOLIDS, b)
	end
end

-- Cette méthode permet de trouver le dessus du sol sous un point (premier solide sous `y`), ou nil.
local function floorBelow(x, y, z)
	local best = nil
	for _, b in SOLIDS do
		local s = verticalSpan(b, x, z)
		if s and s[2] <= y + 1e-3 and (best == nil or s[2] > best) then
			best = s[2]
		end
	end
	return best
end

-- Cette méthode permet de savoir si un point est dans un solide de l'arène.
local function inSolid(p)
	for _, b in SOLIDS do
		if inside(b, p, 0.01) then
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

-- Cette méthode permet de poser un boost (Kind, Velocity) sur une boîte alignée min/max, épaissie à BOOST_MIN.
local function boost(parent, name, lo, hi, kind, velocity)
	local size = hi - lo
	size = Vector3.new(math.max(size.X, BOOST_MIN), math.max(size.Y, BOOST_MIN), math.max(size.Z, BOOST_MIN))
	local p = volume(name, CFrame.new((lo + hi) / 2), size, parent)
	p:SetAttribute("Kind", kind)
	p:SetAttribute("Velocity", velocity)
	return p
end

MapBuild.checkSun()
local map = Instance.new("Model")
map.Name = "Ski2"
map:SetAttribute("KillHeight", KILL_HEIGHT)
map:SetAttribute("GeneratedBy", "build_ski2")
local geometry = folder(map, "Geometry")
folder(geometry, "Clips") -- lu par le code (MapGeometry.REQUIRED_FOLDERS) ; aucun mur d'air dans l'original
local byKind = {}
local function parents(kind)
	if not byKind[kind] then
		byKind[kind] = folder(geometry, FOLDERS[kind] or "Decor")
	end
	return byKind[kind]
end

-- Solides de l'arène (les rampes tournantes du relevé ne sont que des pivots invisibles de 1,4 stud : écartées)
for _, b in SOLIDS do
	convert(b, parents)
end
-- Faux murs (func_illusionary, func_brush du puits nord) : visibles, traversables
local fakes = folder(map, "Fake")
local fakeCount = 0
for _, b in data.brushes do
	if b.where == "arena" and (b.role == "illusionary" or FAKE_IDS[b.id]) then
		local before = #fakes:GetChildren()
		convert(b, function()
			return fakes
		end, "fake")
		fakeCount += #fakes:GetChildren() - before
	end
end
for _, p in fakes:GetChildren() do
	ghost(p)
end

-- Échelles : volume devant le mur (LookVector = normale sortante, cf. docs/maps.md « Ce que le code attend »), plus
-- un repère visible sans collision à la place du brush d'origine (invisible dans le jeu d'origine).
local ladders = folder(map, "Ladders")
local ladderMarks = folder(map, "LadderMarks")
local ladderCount = 0
for _, b in data.brushes do
	if b.where == "arena" and b.role == "ladder" then
		convert(b, function()
			return ladderMarks
		end, "ladder")
		local lo, hi = v3(b.verts[1]), v3(b.verts[1])
		for _, v in b.verts do
			lo, hi = lo:Min(v3(v)), hi:Max(v3(v))
		end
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
		local cf = CFrame.lookAt(base, base + out) * CFrame.new(0, h / 2, -1.25)
		volume("Ladder", cf, Vector3.new(width, h, 2.5), ladders)
		ladderCount += 1
	end
end
for _, p in ladderMarks:GetChildren() do
	ghost(p)
end

-- Boosts : pushes de l'original (ascenseur → geyser, horizontaux → lanceurs), pads de téléport → lanceurs
local boosts = folder(map, "Boosts")
local pushCount = 0
for _, e in data.entities do
	if e.classname == "trigger_push" and e.inArena then
		local dir = sourceDir(e.pushdir)
		local lo, hi = v3(e.min), v3(e.max)
		if dir.Y > 0.99 then
			local center = (lo + hi) / 2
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
			-- sortie au sommet : la racine y entre quand les pieds passent ~420, en montant encore
			boost(
				boosts,
				"LiftExit",
				Vector3.new(lo.X, LIFT_APEX - 1.2, lo.Z),
				Vector3.new(hi.X, LIFT_APEX + 4.8, hi.Z),
				"Launcher",
				LIFT_EXIT
			)
		else
			boost(boosts, "Push", lo, hi, "Launcher", dir * (tonumber(e.speed) * SOURCE_SCALE))
		end
		pushCount += 1
	end
end
local pads = folder(map, "Pads")
local padCount = 0
for _, e in data.entities do
	local pad = PADS[e.target]
	-- les pads sont doublés dans le relevé (fine plaque au bord et volume au fond de la fosse) : le volume du fond
	if e.classname == "trigger_teleport" and e.inArena and pad and e.min[2] < PAD_FLOOR then
		local lo, hi = v3(e.min), v3(e.max)
		local center = (lo + hi) / 2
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
		end
		-- repère : dalle lumineuse sans collision sur le fond de la fosse
		local mark = ghost(Instance.new("Part"))
		mark.Anchored = true
		mark.Size = Vector3.new(hi.X - lo.X - 1, 0.2, hi.Z - lo.Z - 1)
		mark.CFrame = CFrame.new(center.X, PAD_FLOOR + 0.15, center.Z)
		mark.Color = LOOK.pad[1]
		mark.Material = LOOK.pad[2]
		mark.CastShadow = false
		mark.Name = "Pad"
		mark.Parent = pads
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
			CFrame.lookAt(feet, feet + Vector3.new(look.X, 0, look.Z)),
			team,
			team
		)
	end
end

local sightTested, sightVisible = SpawnSight.check(map)
print(
	string.format("  vues entre zones d'apparition : %d paire(s) testée(s), %d visible(s)", sightTested, #sightVisible)
)
local t0 = os.clock()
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
fs.writeFile(OUT, roblox.serializeModel({ map }))
print(
	string.format(
		"Ski2 : %d brushes (%d boîtes, %d prismes, %d coques) -> %d pièces, %d faux murs, %d échelles, %d pushes,"
			.. " %d pads, %d spawns, KillHeight %d -> %s",
		#SOLIDS,
		stats.box,
		stats.prism,
		stats.shell,
		stats.parts,
		fakeCount,
		ladderCount,
		pushCount,
		padCount,
		spawnCount,
		KILL_HEIGHT,
		OUT
	)
)
