--!nocheck
-- Générateur du Huit (#636), version grise jouable (sans habillage), exécuté dans Lune sans Studio :
--   lune run tools/map/build_huit.luau      (racine du worktree, plugin Rojo déconnecté de ce serveur)
-- Écrit assets/rbx/Maps/Huit.rbxm (Workspace.Maps.Huit). Map de surf combat : une seule rampe-arête fermée en forme de
-- huit, au-dessus du vide, qui monte aux deux bouts (y 330) et plonge en se croisant au centre (y 205 puis y 115).
-- Plan choisi par l'utilisateur sur la maquette docs/maps/plans-surf.html (onglet A, fonction buildA) ; règles,
-- mesures et pièges : docs/maps.md « Le Huit ».
-- Repère : celui de la maquette (X ouest → est, Z, y vers le haut), map posée à l'origine (Dizzy est en X 2000,
-- Radoub en X -2400..-1100 : aucun recouvrement en mode Edit).
-- Variables d'environnement (mesures de #637 seulement) : HUIT_FACET (longueur des facettes, studs, 8 par défaut),
-- HUIT_NAME (nom de la map et du fichier, Huit par défaut).

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local MapBuild = require("./MapBuild")
local Ridge = require("./Ridge")
local RidgeCheck = require("./RidgeCheck")
local SpawnSight = require("./SpawnSight")

local CFrame = roblox.CFrame
local Color3 = roblox.Color3
local Enum = roblox.Enum
local Instance = roblox.Instance
local Vector3 = roblox.Vector3
local folder, ghost = MapBuild.folder, MapBuild.ghost

local NAME = process.env.HUIT_NAME or "Huit"
local OUT = "assets/rbx/Maps/" .. NAME .. ".rbxm"
-- studs : longueur d'une facette le long de la crête. 8 comme la maquette ; la perte de vitesse aux jointures en dépend
-- (mesures de docs/maps.md « Le Huit », #637).
local FACET = tonumber(process.env.HUIT_FACET) or 8

-- Courbe centrale (crête), maquette buildA : t de 0 à 2π, bout est à t = 0, croisement haut à π/2 (y 205), bout ouest
-- à π, croisement bas à 3π/2 (y 115). Le sens +t est le sens « des descentes » : les trous y sont dans les descentes.
local CX, CZ = 650, 760 -- x = CX cos t, z = CZ sin t cos t
local Y0, Y2, Y1 = 245, 85, 45 -- y = Y0 + Y2 cos 2t + Y1 sin t
local G = 110 -- gravité du jeu (MovementConfig.GRAVITY), pour les calculs sans perte
local RIDGE_H = 40 -- studs : hauteur de l'arête, de la crête au pied
local RIDGE_ANGLE = 57 -- degrés : pente des deux faces (surf entre 46 et 84°)
local RIDGE_W = RIDGE_H / math.tan(math.rad(RIDGE_ANGLE)) -- demi-largeur au pied (≈ 26)
-- Trous : centrés sur ceux de la maquette (u 0,2025 et 0,7025, u = t / 2π), longs de GAP_LEN le long de la crête.
-- Écart à la maquette : ses trous couvrent u [0,19 ; 0,215] et [0,69 ; 0,715], soit ~139 studs de crête (CatmullRom
-- paramétrée par point de passage, pas par longueur) alors que son texte et le brief disent ~85 studs : 85 retenu.
local GAP_U = { 0.2025, 0.7025 }
local GAP_LEN = 85
-- Portiques de boost aux croisements (u 0,25 et 0,75) : vitesse cible (#642), épaisseur le long de la crête (14 studs au
-- moins : un tick à 420 studs/s fait 6,6 studs, cf. docs/maps.md « Ce que le code attend de la map »).
local BOOST_U = { 0.25, 0.75 }
local TARGET_SPEED = 300 -- studs/s horizontaux visés par le portique (valeur du compteur), sans effet au-dessus
local PORTAL_DEPTH = 16
local PORTAL_SIDE = 10 -- studs au-delà du pied de l'arête, de chaque côté
local PORTAL_ABOVE, PORTAL_BELOW = 10, 5 -- studs au-dessus de la crête, sous le pied
local KILL_HEIGHT = 0 -- sous l'arène (y 20) : on meurt en tombant dans le vide
local SPAWN_FEET = 4.765 -- studs de la racine aux pieds (SpawnCheck.ROOT_TO_FEET)
local CABIN = { w = 18, d = 12, h = 11, wall = 1.2, doorW = 6, doorH = 8, roof = 1 }

local LOOK = {
	surf = { Color3.fromRGB(150, 152, 158), Enum.Material.SmoothPlastic },
	under = { Color3.fromRGB(96, 98, 104), Enum.Material.SmoothPlastic },
	cap = { Color3.fromRGB(120, 122, 128), Enum.Material.SmoothPlastic },
	floor = { Color3.fromRGB(128, 126, 122), Enum.Material.Concrete },
	cover = { Color3.fromRGB(92, 92, 96), Enum.Material.Concrete },
	cabin = { Color3.fromRGB(176, 174, 168), Enum.Material.SmoothPlastic },
	roof = { Color3.fromRGB(86, 90, 102), Enum.Material.SmoothPlastic },
	boost = { Color3.fromRGB(110, 210, 255), Enum.Material.SmoothPlastic }, -- repère des portiques (sans collision)
	pad = { Color3.fromRGB(235, 205, 90), Enum.Material.SmoothPlastic }, -- disque des lanceurs (sans collision)
}

local map = Instance.new("Model")
map.Name = NAME
map:SetAttribute("KillHeight", KILL_HEIGHT)
map:SetAttribute("GeneratedBy", "build_huit")
map:SetAttribute("Facet", FACET)
local geometry = folder(map, "Geometry")
local F = {
	floors = folder(geometry, "Floors"),
	walls = folder(geometry, "Walls"),
	ramps = folder(geometry, "Ramps"),
	clips = folder(geometry, "Clips"),
	decor = folder(geometry, "Decor"),
	ladders = folder(map, "Ladders"),
	spawns = folder(map, "GroundSpawns"),
	boosts = folder(map, "Boosts"),
}

-- Cette méthode permet de poser une pièce ancrée habillée ; solid faux en fait un repère sans collision ni requête.
local function piece(parent, class, cf, size, look, solid)
	local p = Instance.new(class)
	p.Anchored = true
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = cf
	local spec = LOOK[look]
	assert(spec, "habillage inconnu : " .. tostring(look))
	p.Color = spec[1]
	p.Material = spec[2]
	p.Name = look
	if solid == false then
		ghost(p)
	end
	p.Parent = parent
	return p
end

-- Cette méthode permet de poser un bloc aligné sur les axes à partir de ses bornes.
local function block(parent, x0, x1, y0, y1, z0, z1, look, solid)
	return piece(
		parent,
		"Part",
		CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2),
		Vector3.new(math.abs(x1 - x0), y1 - y0, math.abs(z1 - z0)),
		look,
		solid
	)
end

-- Cette méthode permet de donner un repère dont le LookVector est `look` (jamais CFrame.lookAt sous Lune, cf.
-- docs/maps.md « Repères »).
local function aim(pos, look)
	local z = -look.Unit
	local up = if math.abs(z.Y) > 0.99 then Vector3.new(1, 0, 0) else Vector3.new(0, 1, 0)
	local x = up:Cross(z).Unit
	return CFrame.fromMatrix(pos, x, z:Cross(x), z)
end

-- Courbe ----------------------------------------------------------------------------------------------------------

-- Cette méthode permet de donner le point de la crête au paramètre t.
local function crestAt(t)
	return Vector3.new(CX * math.cos(t), Y0 + Y2 * math.cos(2 * t) + Y1 * math.sin(t), CZ * math.sin(t) * math.cos(t))
end

-- Cette méthode permet de donner la dérivée de la crête au paramètre t (tangente non normée).
local function crestDeriv(t)
	return Vector3.new(-CX * math.sin(t), -2 * Y2 * math.sin(2 * t) + Y1 * math.cos(t), CZ * math.cos(2 * t))
end

local arc = Ridge.arcTable(crestDeriv, 0, 2 * math.pi)
local LOOP = arc.length

-- Cette méthode permet de convertir un paramètre t en longueur d'arc depuis le bout est.
local function arcOf(t)
	local k = math.clamp(t / (2 * math.pi), 0, 1) * arc.steps
	local i = math.floor(k)
	local f = k - i
	local a = arc.s[i + 1]
	local b = arc.s[math.min(i + 2, arc.steps + 1)]
	return a + (b - a) * f
end

-- Arête --------------------------------------------------------------------------------------------------------------

local surfTriangles = {} -- facettes de surf mesurées par RidgeCheck
local jointAngles = {} -- pli entre deux facettes successives d'une même face, degrés
local counts = { facets = 0, segments = 0 }

-- Cette méthode permet de poser un triangle de l'arête en coins (Ridge.triangleWedges), face du côté de n.
local function triangle(a, b, c, n, look)
	for _, w in Ridge.triangleWedges(a, b, c, n, Ridge.THICK) do
		piece(F.ramps, "WedgePart", w.cframe, w.size, look)
		counts.facets += 1
	end
end

-- Cette méthode permet de poser un tronçon d'arête entre deux longueurs d'arc (s0 < s1, la boucle peut être franchie) :
-- facettes de surf des deux faces, dessous, et faces de bout aux deux extrémités (bord d'un trou).
local function ridgeSection(s0, s1)
	local n = math.max(1, math.ceil((s1 - s0) / FACET))
	local rows = {}
	for k = 0, n do
		local t = Ridge.paramAt(arc, s0 + (s1 - s0) * k / n)
		local c, l, r, side = Ridge.section(crestAt(t), crestDeriv(t), RIDGE_W, RIDGE_H)
		rows[k] = { c = c, l = l, r = r, side = side, t = t }
	end
	local up = Vector3.new(0, 1, 0)
	local prevN = {}
	local edgeN = { [0] = {}, [n] = {} } -- normales des facettes qui touchent chaque face de bout
	for k = 0, n - 1 do
		local A, B = rows[k], rows[k + 1]
		counts.segments += 1
		for _, face in { { "l", 1 }, { "r", -1 } } do
			local key, sgn = face[1], face[2]
			local out = A.side * sgn + up
			local sa, sb = A[key], B[key]
			-- deux triangles par quadrilatère : (crête k, crête k+1, pied k) et (crête k+1, pied k+1, pied k)
			local n1 = Ridge.normal(A.c, B.c, sa, out)
			local n2 = Ridge.normal(B.c, sb, sa, out)
			triangle(A.c, B.c, sa, n1, "surf")
			triangle(B.c, sb, sa, n2, "surf")
			-- bords libres : crête, pied, et la jointure en travers au bout du tronçon (face de bout)
			table.insert(surfTriangles, { a = A.c, b = B.c, c = sa, n = n1, free = { true, false, k == 0 } })
			table.insert(
				surfTriangles,
				{ a = B.c, b = sb, c = sa, n = n2, free = { k == n - 1, true, false }, crest = { A.c, B.c } }
			)
			if prevN[key] then
				table.insert(jointAngles, Ridge.angle(prevN[key], n1))
			end
			prevN[key] = n2
			if k == 0 then
				table.insert(edgeN[0], n1)
			end
			if k == n - 1 then
				table.insert(edgeN[n], n2)
			end
		end
		-- dessous : plaque plate cachée dans l'arête (relevée de 0,2 et rentrée de 2 studs : ne perce aucune face)
		-- dépasse de 0,5 de chaque côté pour fermer les jointures, sauf au bout du tronçon (face de bout, trou)
		local ma, mb = (A.l + A.r) / 2, (B.l + B.r) / 2
		local along = mb - ma
		local z = along.Unit
		local x = up:Cross(z).Unit
		local y = z:Cross(x)
		local ext0 = if k == 0 then 0 else 0.5
		local ext1 = if k == n - 1 then 0 else 0.5
		local cf = CFrame.fromMatrix((ma + mb) / 2 + y * 0.7 + z * ((ext1 - ext0) / 2), x, y, z)
		piece(F.ramps, "Part", cf, Vector3.new(2 * (RIDGE_W - 2), 1, along.Magnitude + ext0 + ext1), "under")
	end
	-- faces de bout : la matière va du côté où elle ne dépasse pas de la facette voisine (pli de moins de 90° : vers
	-- le trou)
	for _, e in { { 0, -1 }, { n, 1 } } do
		local row, dir = rows[e[1]], e[2]
		local ncap = Ridge.normal(row.c, row.l, row.r, crestDeriv(row.t).Unit * dir)
		-- pli intérieur d'au moins 90° avec les deux facettes voisines (normales à moins de 90°) : matière vers
		-- l'intérieur de l'arête ; sinon elle dépasserait de la facette, elle va dans le trou
		local inward = true
		for _, nf in edgeN[e[1]] do
			if ncap:Dot(nf) < 0 then
				inward = false
			end
		end
		triangle(row.c, row.l, row.r, if inward then ncap else -ncap, "cap")
	end
	return rows
end

-- Tronçons entre les trous (la boucle est fermée : le dernier tronçon franchit le bout est)
local gaps = {}
for i, u in GAP_U do
	local sc = arcOf(u * 2 * math.pi)
	gaps[i] = { s0 = sc - GAP_LEN / 2, s1 = sc + GAP_LEN / 2, u = u }
end
table.sort(gaps, function(a, b)
	return a.s0 < b.s0
end)
for i, g in gaps do
	local nextGap = gaps[i % #gaps + 1]
	local s1 = nextGap.s0 + (if i == #gaps then LOOP else 0)
	ridgeSection(g.s1, s1)
end

-- Portiques de boost ------------------------------------------------------------------------------------------------

local portals = {}
for i, u in BOOST_U do
	local t = u * 2 * math.pi
	local c = crestAt(t)
	local tangent = crestDeriv(t)
	local z = Vector3.new(tangent.X, 0, tangent.Z).Unit
	local up = Vector3.new(0, 1, 0)
	local x = up:Cross(z).Unit
	local half = RIDGE_W + PORTAL_SIDE
	local y0, y1 = c.Y - RIDGE_H - PORTAL_BELOW, c.Y + PORTAL_ABOVE
	local frame = CFrame.fromMatrix(Vector3.new(c.X, (y0 + y1) / 2, c.Z), x, up, z)
	local v = Instance.new("Part")
	v.Name = "Portal" .. i
	v.Anchored = true
	ghost(v)
	v.Transparency = 1
	v.CastShadow = false
	v.Size = Vector3.new(2 * half, y1 - y0, PORTAL_DEPTH)
	v.CFrame = frame
	v:SetAttribute("Kind", "Portal")
	v:SetAttribute("TargetSpeed", TARGET_SPEED)
	v.Parent = F.boosts
	-- repère visible : deux montants et une traverse, sans collision
	local hgt = y1 - y0
	for _, sx in { -1, 1 } do
		piece(F.decor, "Part", frame * CFrame.new(sx * (half - 1), 0, 0), Vector3.new(1.5, hgt, 1.5), "boost", false)
	end
	piece(
		F.decor,
		"Part",
		frame * CFrame.new(0, hgt / 2 - 0.75, 0),
		Vector3.new(2 * half - 0.5, 1.5, 1.5),
		"boost",
		false
	)
	table.insert(portals, { u = u, t = t, y = c.Y })
end

-- Plateformes, cabines, lanceurs ------------------------------------------------------------------------------------

local SPAWN_POINTS = { { -5, -1.8 }, { 5, -1.8 }, { 0, -3 } } -- dans la cabine (x le long, z vers la porte)
local spawnCount = 0

-- Cette méthode permet de poser une cabine fermée (repère : centre du sol, porte au +Z local après `rot`) avec ses
-- trois points d'apparition tournés vers la porte ; renvoie le repère de la cabine.
local function cabin(zone, x, y, z, rot)
	local frame = CFrame.new(x, y, z) * CFrame.Angles(0, rot, 0)
	local w, d, h, t = CABIN.w, CABIN.d, CABIN.h, CABIN.wall
	-- Cette méthode permet de poser un pan de la cabine par ses bornes locales.
	local function pan(x0, x1, y0, y1, z0, z1, look)
		piece(
			F.walls,
			"Part",
			frame * CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2),
			Vector3.new(x1 - x0, y1 - y0, z1 - z0),
			look
		)
	end
	pan(-w / 2, w / 2, 0, h, -d / 2, -d / 2 + t, "cabin") -- fond
	pan(-w / 2, -w / 2 + t, 0, h, -d / 2 + t, d / 2 - t, "cabin") -- côtés
	pan(w / 2 - t, w / 2, 0, h, -d / 2 + t, d / 2 - t, "cabin")
	local dw = CABIN.doorW / 2
	pan(-w / 2, -dw, 0, h, d / 2 - t, d / 2, "cabin") -- façade de part et d'autre de la porte
	pan(dw, w / 2, 0, h, d / 2 - t, d / 2, "cabin")
	pan(-dw, dw, CABIN.doorH, h, d / 2 - t, d / 2, "cabin") -- linteau
	pan(-w / 2 - 0.5, w / 2 + 0.5, h, h + CABIN.roof, -d / 2 - 0.5, d / 2 + 0.5, "roof")
	for _, pt in SPAWN_POINTS do
		spawnCount += 1
		local pos = (frame * CFrame.new(pt[1], 0, pt[2])).Position + Vector3.new(0, MapBuild.SPAWN_SKIN + 0.5, 0)
		local look = frame:VectorToWorldSpace(Vector3.new(0, 0, 1))
		MapBuild.spawnPoint(F.spawns, string.format("FFA%02d", spawnCount), aim(pos, look), "FFA", zone)
	end
	return frame
end

-- Cette méthode permet de poser une plateforme (dessus à `top`, épaisse de 6 studs) centrée en (x, z).
local function platform(x, z, sx, sz, top)
	block(F.floors, x - sx / 2, x + sx / 2, top - 6, top, z - sz / 2, z + sz / 2, "floor")
end

-- Cette méthode permet de donner le point d'atterrissage visé par un lanceur : sur la face de l'arête tournée vers le
-- lanceur, `down` studs sous la crête le long de la pente, au paramètre t.
local function landingPoint(t, from, down)
	local c, _, _, side = Ridge.section(crestAt(t), crestDeriv(t), RIDGE_W, RIDGE_H)
	local sgn = if (from - c):Dot(side) >= 0 then 1 else -1
	local a = math.rad(RIDGE_ANGLE)
	return c + side * (sgn * down * math.cos(a)) - Vector3.new(0, down * math.sin(a), 0)
end

local launchers = {}
-- Cette méthode permet de poser un lanceur (disque sans collision, volume Launcher) qui envoie le joueur sur l'arête au
-- paramètre `t` : trajectoire balistique qui culmine juste avant d'arriver (DROP studs au-dessus du point visé), pour
-- une réception douce ; la vitesse horizontale reste à aligner sur la crête en l'air (air strafe).
local DROP = 3
local function launcher(name, x, top, z, t)
	piece(
		F.decor,
		"Part",
		CFrame.new(x, top + 0.15, z) * CFrame.Angles(0, 0, math.pi / 2),
		Vector3.new(0.3, 12, 12),
		"pad",
		false
	).Shape =
		Enum.PartType.Cylinder
	local root = Vector3.new(x, top + SPAWN_FEET, z)
	local target = landingPoint(t, root, 6) + Vector3.new(0, SPAWN_FEET, 0)
	local dy = target.Y - root.Y
	local vy = math.sqrt(2 * G * (dy + DROP))
	local time = vy / G + math.sqrt(2 * DROP / G)
	local flat = Vector3.new(target.X - x, 0, target.Z - z)
	local vh = flat.Magnitude / time
	local velocity = flat.Unit * vh + Vector3.new(0, vy, 0)
	local v = Instance.new("Part")
	v.Name = name
	v.Anchored = true
	ghost(v)
	v.Transparency = 1
	v.CastShadow = false
	v.Size = Vector3.new(10, 8, 10)
	v.CFrame = CFrame.new(x, top + 4, z)
	v:SetAttribute("Kind", "Launcher")
	v:SetAttribute("Velocity", velocity)
	v.Parent = F.boosts
	local tangent = crestDeriv(t)
	local th = Vector3.new(tangent.X, 0, tangent.Z).Unit
	table.insert(launchers, {
		name = name,
		velocity = velocity,
		time = time,
		angle = math.deg(math.acos(math.clamp(math.abs(flat.Unit:Dot(th)), 0, 1))),
		along = vh * math.abs(flat.Unit:Dot(th)),
		target = target,
		t = t,
	})
end

-- Arène centrale (y 20, 170 × 120) sous les croisements, couverts bas, deux cabines, deux lanceurs
local ARENA_Y = 20
platform(0, 0, 170, 120, ARENA_Y)
-- couverts écartés des portes des cabines (14 studs devant chacune, porte de 6 de large)
for _, c in { { -40, 30, 16, 10 }, { 30, -35, 18, 8 }, { -10, -10, 10, 12 }, { 55, 8, 8, 14 }, { -48, -30, 10, 8 } } do
	block(F.walls, c[1], c[1] + c[3], ARENA_Y, ARENA_Y + 8, c[2], c[2] + c[4], "cover")
end
cabin("ArèneOuest", -62, ARENA_Y, -40, 0)
cabin("ArèneEst", 62, ARENA_Y, 42, math.pi)
-- lanceurs : sur l'arête côté croisement, dans le sens +t (W : passage haut vers le bout ouest, E : passage bas vers le
-- bout est)
launcher("LauncherArenaW", -70, ARENA_Y, 40, 2.1)
launcher("LauncherArenaE", 70, ARENA_Y, -40, 5.24)

-- Îles des boucles (y 170) : cabine, et un lanceur qui renvoie sur l'arête (écart à la maquette : sans lui, une île
-- est un cul-de-sac, l'arête la plus proche est 15 à 155 studs plus haut et ~300 studs plus loin)
local ISLAND_Y = 170
for _, s in { -1, 1 } do
	platform(390 * s, 0, 80, 60, ISLAND_Y)
	cabin(if s < 0 then "ÎleOuest" else "ÎleEst", 390 * s, ISLAND_Y, 0, s * -math.pi / 2)
	launcher(
		if s < 0 then "LauncherIslandW" else "LauncherIslandE",
		375 * s,
		ISLAND_Y,
		18,
		if s < 0 then 3.5 else 0.358
	)
end

-- Perchoirs des bouts (y 360) : on se laisse tomber sur l'arête. Porte sur le côté (+Z à l'ouest, -Z à l'est) et non
-- vers l'arête comme sur la maquette : les deux portes face à face se voyaient d'un bout à l'autre, au-dessus de tout.
-- Écart à la maquette : perchoirs rapprochés de 25 studs (centre en x ±710, bord à ±680, pied de l'arête à ±676). Au
-- centre ±735 (bord ±705), un joueur qui marche hors du bord (30 studs/s) tombait 3,5 studs au-dessus du pied de la
-- face, à -119 studs/s : il glissait hors de l'arête. Ici il touche l'arête 4 studs sous la crête (mesuré, huit_probe).
local PERCH_Y = 360
local PERCH_X = 710
for _, s in { -1, 1 } do
	platform(PERCH_X * s, 0, 60, 70, PERCH_Y)
	cabin(if s < 0 then "PerchoirOuest" else "PerchoirEst", (PERCH_X + 7) * s, PERCH_Y, 0, if s < 0 then 0 else math.pi)
end

-- Contrôles et écriture ---------------------------------------------------------------------------------------------

MapBuild.checkSun()
print(
	string.format(
		"%s : boucle de %.0f studs, facettes de %.1f studs, %d tronçons, %d coins de surf",
		NAME,
		LOOP,
		FACET,
		counts.segments,
		counts.facets
	)
)
local sumA, maxA = 0, 0
for _, a in jointAngles do
	sumA += a
	maxA = math.max(maxA, a)
end
print(
	string.format(
		"  pli aux jointures en travers : moyenne %.2f°, max %.2f° (%d jointures)",
		sumA / #jointAngles,
		maxA,
		#jointAngles
	)
)

-- Vitesse sans perte le long de la crête, sens +t, départ au bout est à 150 U/S (repère de la maquette)
-- Cette méthode permet de calculer la vitesse sans perte (énergie ½v² + g·h, boosts, plafond horizontal 420) le long de
-- la crête entre deux paramètres, en relevant les points demandés.
local function lossless(v0, t0, t1, marks)
	local steps = 4000
	local v = v0
	local E = v * v / 2 + G * crestAt(t0).Y
	local nextBoost = 1
	local boosts = {}
	for _, p in portals do
		if p.t > t0 and p.t <= t1 then
			table.insert(boosts, p.t)
		end
	end
	table.sort(boosts)
	local out = {}
	local mi = 1
	for k = 0, steps do
		local t = t0 + (t1 - t0) * k / steps
		local y = crestAt(t).Y
		while nextBoost <= #boosts and boosts[nextBoost] <= t do
			local before = math.sqrt(math.max(0, 2 * (E - G * y)))
			local d = crestDeriv(t).Unit
			local horiz = before * math.sqrt(d.X * d.X + d.Z * d.Z)
			local after = math.sqrt((math.max(horiz, math.min(420, TARGET_SPEED))) ^ 2 + (before * d.Y) ^ 2)
			E = after * after / 2 + G * y
			table.insert(out, string.format("    boost (t %.3f, y %.0f) : %.0f → %.0f", t, y, before, after))
			nextBoost += 1
		end
		v = math.sqrt(math.max(0, 2 * (E - G * y)))
		while mi <= #marks and marks[mi][1] <= t do
			local d = crestDeriv(t).Unit
			table.insert(
				out,
				string.format(
					"    %-26s t %.3f  y %3.0f  %3.0f studs/s (horizontal %3.0f)",
					marks[mi][2],
					t,
					y,
					v,
					v * math.sqrt(d.X * d.X + d.Z * d.Z)
				)
			)
			mi += 1
		end
	end
	return out
end
local marks = {}
for _, g in gaps do
	table.insert(marks, { Ridge.paramAt(arc, g.s0), "bord du trou (départ)" })
	table.insert(marks, { Ridge.paramAt(arc, g.s1), "bord du trou (arrivée)" })
end
for _, p in portals do
	table.insert(marks, { p.t - 0.02, "avant croisement" })
	table.insert(marks, { p.t + 0.02, "après croisement" })
end
table.insert(marks, { math.pi, "bout ouest" })
table.insert(marks, { 2 * math.pi, "bout est (tour complet)" })
table.sort(marks, function(a, b)
	return a[1] < b[1]
end)
print("  vitesse sans perte, sens +t, départ du bout est à 150 studs/s :")
for _, line in lossless(150, 0, 2 * math.pi, marks) do
	print(line)
end
for _, l in launchers do
	print(
		string.format(
			"  %s : vitesse (%.0f, %.0f, %.0f) = %.0f studs/s, vol %.2f s, arrivée à %.0f° de la crête (%.0f le long), t %.2f",
			l.name,
			l.velocity.X,
			l.velocity.Y,
			l.velocity.Z,
			l.velocity.Magnitude,
			l.time,
			l.angle,
			l.along,
			l.t
		)
	)
end

local sightTested, sightVisible = SpawnSight.check(map)
print(
	string.format("  vues entre zones d'apparition : %d paire(s) testée(s), %d visible(s)", sightTested, #sightVisible)
)
if #sightVisible > 0 or sightTested == 0 then
	for _, v in sightVisible do
		print(string.format("  VU : %s <-> %s", v.a, v.b))
	end
	error("zones d'apparition qui se voient, ou aucune paire testée : map non écrite")
end
local ridgeLines, ridgeWorst = RidgeCheck.check(map, surfTriangles)
print(table.concat(ridgeLines, "\n"))
if ridgeWorst > RidgeCheck.TOL then
	error(
		string.format(
			"rebord, creux ou trou de %.3f stud sur l'arête (tolérance %.2f), map non écrite",
			ridgeWorst,
			RidgeCheck.TOL
		)
	)
end
local small, culled, kept = MapBuild.cullShadows(map)
print(string.format("  ombres : %d petites pièces et %d pièces masquées coupées, %d gardées", small, culled, kept))
fs.writeFile(OUT, roblox.serializeModel({ map }))
local count = 0
for _, d in map:GetDescendants() do
	if d:IsA("BasePart") then
		count += 1
	end
end
print(string.format("%s : %d pièces, %d spawns, KillHeight %d -> %s", NAME, count, spawnCount, KILL_HEIGHT, OUT))
