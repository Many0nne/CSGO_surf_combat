--!nocheck
-- Générateur du Col (#646), version grise jouable (sans habillage), exécuté dans Lune sans Studio :
--   lune run tools/map/build_col.luau      (racine du worktree, plugin Rojo déconnecté de ce serveur)
-- Écrit assets/rbx/Maps/Col.rbxm (Workspace.Maps.Col). Map de surf combat bâtie sur les principes des maps classiques
-- de CS (docs/maps.md « Maps de surf de référence » et « Le Col ») : arène compacte (~650 × 500), deux U verticaux face à
-- face qu'on surfe en va-et-vient (le U de surf_ski_2), cascades de rampes droites qui passent au-dessus de la cour
-- (greatriver), sommets d'apparition en hauteur, une remontée (lanceur) sur chaque sol, chute dans le vide = mort.
-- Repère du plan : X est, Z sud, Y haut, centre de la map à l'origine ; la map est posée en OFFSET (Huit à l'origine,
-- Dizzy en X 2000, Radoub en X -2400..-1100 : aucun recouvrement en mode Edit). Symétrie par demi-tour autour de Y.

local fs = require("@lune/fs")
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

local NAME = "Col"
local OUT = "assets/rbx/Maps/" .. NAME .. ".rbxm"
local OFFSET = Vector3.new(0, 0, 1400)
-- Échelle des rampes (cotes ci-dessous écrites à 1) : agrandit les U, l'arête, les cascades et la place des sommets et
-- des balcons, pentes inchangées. La cour (taille, hauteur, couverts, cabines, disques de ses lanceurs), la taille des
-- plateformes et les cabines restent en vraie grandeur : à reprendre avant de changer SCALE.
local SCALE = 1
local G = 110 -- gravité du jeu (MovementConfig.GRAVITY)
local FACET = 8 -- studs : longueur d'une facette des U le long de la crête (comme le Huit, #637)

-- Arête (section commune à toutes les rampes) : triangle, deux faces de surf à 57°, 40 de haut
local RIDGE_H = 40 * SCALE
local RIDGE_ANGLE = 57
local RIDGE_W = RIDGE_H / math.tan(math.rad(RIDGE_ANGLE)) -- demi-largeur au pied (≈ 26)

-- U verticaux (le U de surf_ski_2) : deux rampes droites en plan, le long de X (z = ±U_Z, x de -U_HALF à U_HALF), dont la
-- crête descend du bord (U_RIM) au fond (U_BOTTOM) puis remonte : y = U_BOTTOM + (U_RIM - U_BOTTOM)·(x / U_HALF)²
-- (pente de la crête 57° aux bouts). On s'y laisse tomber et on fait des va-et-vient ; le portique du fond (U_SPEED)
-- rattrape les pertes sans jamais faire sortir du U : avec U_SPEED au fond on remonte à U_BOTTOM + U_SPEED² / 2g, sous
-- U_RIM. Pistes rejetées (mesurées, docs/maps.md « Règles de construction ») : boucle à demi-tours de rayon 160 (à 57°,
-- un virage ne tient qu'à v² = g·R·tan 57°, 161 studs/s ; à 300 le surfeur remonte la face et décolle), virages
-- relevés à 78° (plis du raccord : accrocs, décollages), trous au milieu d'une rampe ou au sommet d'une courbe.
local U_Z, U_HALF = 160 * SCALE, 300 * SCALE
local U_BOTTOM, U_RIM = 70 * SCALE, 300 * SCALE
-- Cascades (ouest ; l'est par demi-tour) : { x0, x1, z, crête }
local CASCADE = { { -235, -130, 30, 205 }, { -110, 0, 30, 165 } }
-- Portiques au fond des U (vitesse cible, #642) : épaisseur 16 le long de la crête (un tick à 420 studs/s = 6,6 studs)
local U_SPEED = 200
local PORTAL_DEPTH, PORTAL_SIDE, PORTAL_ABOVE, PORTAL_BELOW = 16, 10, 10, 5
-- Murs d'air des bouts des U (un mur au bout, un de chaque côté au-delà du bout) : écart au bout de la crête, épaisseur,
-- hauteur au-dessus du bord, écart latéral au pied (studs). Écart de 5 : hors des rayons de RidgeCheck, tirés jusqu'à
-- 8 studs au-dessus des faces du bout, penchées de 0,45 vers lui (3,6 studs au-delà du bout).
local END_CLIP_GAP, END_CLIP_THICK, END_CLIP_ABOVE, END_CLIP_SIDE = 5, 2, 160, 6
-- Plateformes (dessus) : cour, sommets (ouest ; est par demi-tour), balcons (nord ; sud par demi-tour)
local COURT = { sx = 220, sz = 140, top = 50 }
-- sommet ouest : au-dessus du sud de la 1re marche de la cascade (bord nord) et de la face intérieure du U sud (bord
-- sud) : on se laisse tomber sur l'une ou l'autre
local DECK = { x = -215, z = 100, sx = 40, sz = 50, top = 255 }
local BALCONY = { x = -60, z = -226, sx = 90, sz = 40, top = 110 }
local KILL_HEIGHT = 0 -- sous la cour (y 50), plus bas sol de la map : on meurt en tombant dans le vide
local SPAWN_FEET = 4.765 -- studs de la racine aux pieds (SpawnCheck.ROOT_TO_FEET)
local CABIN = { w = 18, d = 12, h = 11, wall = 1.2, doorW = 6, doorH = 8, roof = 1 }

local LOOK = {
	surf = { Color3.fromRGB(150, 152, 158), Enum.Material.SmoothPlastic },
	under = { Color3.fromRGB(96, 98, 104), Enum.Material.SmoothPlastic },
	cap = { Color3.fromRGB(120, 122, 128), Enum.Material.SmoothPlastic },
	floor = { Color3.fromRGB(128, 126, 122), Enum.Material.Concrete },
	pillar = { Color3.fromRGB(104, 104, 108), Enum.Material.Concrete },
	cover = { Color3.fromRGB(92, 92, 96), Enum.Material.Concrete },
	cabin = { Color3.fromRGB(176, 174, 168), Enum.Material.SmoothPlastic },
	roof = { Color3.fromRGB(86, 90, 102), Enum.Material.SmoothPlastic },
	boost = { Color3.fromRGB(110, 210, 255), Enum.Material.SmoothPlastic }, -- repère des portiques (sans collision)
	pad = { Color3.fromRGB(235, 205, 90), Enum.Material.SmoothPlastic }, -- disque des lanceurs (sans collision)
}

local map = Instance.new("Model")
map.Name = NAME
map:SetAttribute("KillHeight", KILL_HEIGHT)
map:SetAttribute("GeneratedBy", "build_col")
-- cotes lues par la sonde tools/map/col_probe.luau (repère du plan, avant OFFSET)
map:SetAttribute("OffsetZ", OFFSET.Z)
map:SetAttribute("UZ", U_Z)
map:SetAttribute("UHalf", U_HALF)
map:SetAttribute("UBottom", U_BOTTOM)
map:SetAttribute("URim", U_RIM)
map:SetAttribute("RidgeAngle", RIDGE_ANGLE)
map:SetAttribute("DeckX", DECK.x * SCALE)
map:SetAttribute("DeckZ", DECK.z * SCALE)
map:SetAttribute("DeckTop", DECK.top * SCALE)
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
local UP = Vector3.new(0, 1, 0)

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
	local up = if math.abs(z.Y) > 0.99 then Vector3.new(1, 0, 0) else UP
	local x = up:Cross(z).Unit
	return CFrame.fromMatrix(pos, x, z:Cross(x), z)
end

-- Rampes -----------------------------------------------------------------------------------------------------------

local surfTriangles = {} -- faces de surf mesurées par RidgeCheck
local counts = { straight = 0, facets = 0, segments = 0 }
local ramps = {} -- bilan : nom, longueur, crête

-- Cette méthode permet de noter les deux triangles d'une face de surf (quadrilatère crête A-B, pieds sa-sb) pour
-- RidgeCheck ; freeA / freeB : bord en travers libre (trou) ou jointure (rayons jusqu'à JOINT).
local function noteFace(Ac, Bc, sa, sb, n1, n2, freeA, freeB)
	table.insert(surfTriangles, { a = Ac, b = Bc, c = sa, n = n1, free = { true, false, freeA } })
	table.insert(surfTriangles, { a = Bc, b = sb, c = sa, n = n2, free = { freeB, true, false }, crest = { Ac, Bc } })
end

-- Cette méthode permet de poser une rampe droite d'un seul tenant : deux WedgePart pleins (un par face, côté haut au
-- +Z local contre l'axe de l'arête), crête horizontale de `a` à `b` (Vector3, même y). freeA / freeB : bout libre
-- (trou) ou jointure avec une bosse.
local function straightRamp(name, a, b, freeA, freeB)
	local along = b - a
	local len = along.Magnitude
	local d = along.Unit
	local c, l, r, side = Ridge.section(a, d, RIDGE_W, RIDGE_H)
	local _, lb, rb = Ridge.section(b, d, RIDGE_W, RIDGE_H)
	local mid = (a + b) / 2
	for _, face in { { side, l, lb }, { -side, r, rb } } do
		local out = face[1]
		local z = -out -- vers l'axe de l'arête (côté haut du coin)
		local x = UP:Cross(z)
		local pos = mid + out * (RIDGE_W / 2) - Vector3.new(0, RIDGE_H / 2, 0)
		piece(F.ramps, "WedgePart", CFrame.fromMatrix(pos, x, UP, z), Vector3.new(len, RIDGE_H, RIDGE_W), "surf")
		local n = Ridge.normal(c, b, face[2], out + UP)
		noteFace(a, b, face[2], face[3], n, n, freeA, freeB)
		counts.straight += 1
	end
	table.insert(ramps, { name = name, length = len, y0 = a.Y, y1 = b.Y, kind = "droite, une pièce par face" })
end

-- Cette méthode permet de poser un triangle d'arête en coins minces (Ridge.triangleWedges), face du côté de n.
local function triangle(a, b, c, n, look)
	for _, w in Ridge.triangleWedges(a, b, c, n, Ridge.THICK) do
		piece(F.ramps, "WedgePart", w.cframe, w.size, look)
		counts.facets += 1
	end
end

-- Cette méthode permet de poser une rampe courbe en facettes (comme le Huit) le long d'une courbe `crestAt(t)` /
-- `deriv(t)`, de t0 à t1 : deux faces, dessous caché, faces de bout aux bouts libres (capA / capB).
local function curvedRamp(name, crestAt, deriv, t0, t1, capA, capB)
	local arc = Ridge.arcTable(deriv, t0, t1)
	local n = math.max(1, math.ceil(arc.length / FACET))
	local rows = {}
	for k = 0, n do
		local t = Ridge.paramAt(arc, arc.length * k / n)
		if k == n then
			t = t1 -- paramAt ramène la longueur totale à 0 (courbe fermée)
		end
		local c, l, r, side = Ridge.section(crestAt(t), deriv(t), RIDGE_W, RIDGE_H)
		rows[k] = { c = c, l = l, r = r, side = side, t = t }
	end
	local edgeN = { [0] = {}, [n] = {} }
	for k = 0, n - 1 do
		local A, B = rows[k], rows[k + 1]
		counts.segments += 1
		for _, face in { { "l", 1 }, { "r", -1 } } do
			local key, sgn = face[1], face[2]
			local out = A.side * sgn + UP
			local sa, sb = A[key], B[key]
			local n1 = Ridge.normal(A.c, B.c, sa, out)
			local n2 = Ridge.normal(B.c, sb, sa, out)
			triangle(A.c, B.c, sa, n1, "surf")
			triangle(B.c, sb, sa, n2, "surf")
			noteFace(A.c, B.c, sa, sb, n1, n2, k == 0 and capA, k == n - 1 and capB)
			if k == 0 then
				table.insert(edgeN[0], n1)
			end
			if k == n - 1 then
				table.insert(edgeN[n], n2)
			end
		end
		-- dessous : plaque plate sous le plan des pieds (rentrée de 2 studs), qui dépasse de 0,5 aux jointures internes
		-- pour les fermer
		local ma, mb = (A.l + A.r) / 2, (B.l + B.r) / 2
		local along = mb - ma
		local z = along.Unit
		local x = UP:Cross(z).Unit
		local y = z:Cross(x)
		local ext0 = if k == 0 then 0 else 0.5
		local ext1 = if k == n - 1 then 0 else 0.5
		-- largeur : la plus étroite des deux sections (pieds dissymétriques dans un virage relevé), moins 2 de chaque côté
		local width = math.min((A.l - A.r).Magnitude, (B.l - B.r).Magnitude) - 4
		local cf = CFrame.fromMatrix((ma + mb) / 2 - y * 0.6 + z * ((ext1 - ext0) / 2), x, y, z)
		piece(F.ramps, "Part", cf, Vector3.new(width, 1, along.Magnitude + ext0 + ext1), "under")
	end
	-- faces de bout aux trous : la matière va du côté où elle ne dépasse pas des facettes voisines
	for _, e in { { 0, -1, capA }, { n, 1, capB } } do
		if e[3] then
			local row, dir = rows[e[1]], e[2]
			local ncap = Ridge.normal(row.c, row.l, row.r, deriv(row.t).Unit * dir)
			local inward = true
			for _, nf in edgeN[e[1]] do
				if ncap:Dot(nf) < 0 then
					inward = false
				end
			end
			triangle(row.c, row.l, row.r, if inward then ncap else -ncap, "cap")
		end
	end
	local y0, y1 = math.huge, -math.huge
	for k = 0, n do
		y0 = math.min(y0, rows[k].c.Y)
		y1 = math.max(y1, rows[k].c.Y)
	end
	table.insert(ramps, { name = name, length = arc.length, y0 = y0, y1 = y1, kind = n .. " facettes" })
end

-- Cette méthode permet de donner le point de crête du U de la ligne z = zs·U_Z au paramètre t (-1 → 1, fond à 0).
local function uAt(zs, t)
	return Vector3.new(t * U_HALF, U_BOTTOM + (U_RIM - U_BOTTOM) * t * t, zs * U_Z)
end

-- Cette méthode permet de donner la dérivée de la crête d'un U au paramètre t (tangente non normée).
local function uDeriv(_zs, t)
	return Vector3.new(U_HALF, 2 * (U_RIM - U_BOTTOM) * t, 0)
end

-- Cette méthode permet de donner la hauteur de crête d'un U à l'abscisse x (repère du plan).
local function uCrestY(x)
	local t = x / U_HALF
	return U_BOTTOM + (U_RIM - U_BOTTOM) * t * t
end

for _, zs in { -1, 1 } do
	curvedRamp(if zs < 0 then "U nord" else "U sud", function(t)
		return uAt(zs, t)
	end, function(t)
		return uDeriv(zs, t)
	end, -1, 1, true, true)
end
-- cascades : ouest, puis est par demi-tour (sens opposés : couloir de duel au-dessus de la cour)
for _, s in { 1, -1 } do
	for i, c in CASCADE do
		local a = Vector3.new(c[1] * s, c[4], c[3] * s) * SCALE
		local b = Vector3.new(c[2] * s, c[4], c[3] * s) * SCALE
		straightRamp(string.format("Cascade %s %d", if s > 0 then "ouest" else "est", i), a, b, true, true)
	end
end

-- Portiques au fond des U, murs d'air au-delà des bouts ------------------------------------------------------------

-- Repère du portique : LookVector le long de la crête (+X), comme le Huit. MapRules.velocityAfter pousse dans ce sens
-- un joueur presque à l'arrêt à l'horizontale (glissé droit au fond) : un repère aligné sur les axes du monde
-- (LookVector -Z, en travers du U) l'envoyait dans le vide.
for i, zs in { -1, 1 } do
	local z = zs * U_Z
	local half = RIDGE_W + PORTAL_SIDE
	local y0, y1 = U_BOTTOM - RIDGE_H - PORTAL_BELOW, U_BOTTOM + PORTAL_ABOVE
	local frame = CFrame.fromMatrix(Vector3.new(0, (y0 + y1) / 2, z), Vector3.new(0, 0, 1), UP, Vector3.new(-1, 0, 0))
	local v = Instance.new("Part")
	v.Name = "Portal" .. i
	v.Anchored = true
	ghost(v)
	v.Transparency = 1
	v.CastShadow = false
	v.Size = Vector3.new(2 * half, y1 - y0, PORTAL_DEPTH)
	v.CFrame = frame
	v:SetAttribute("Kind", "Portal")
	v:SetAttribute("TargetSpeed", U_SPEED)
	v.Parent = F.boosts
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
	-- Murs d'air au-delà des deux bouts : le portique ne fait que relever la vitesse ; un joueur arrivé au fond à plus de
	-- √(2g·(U_RIM - U_BOTTOM)) ≈ 215 studs/s (air strafe, élan) passerait le bord et tomberait. Il bute ici (vitesse
	-- le long du U annulée) et retombe dans le U. Dans Clips : ils n'arrêtent pas les balles (MapGeometry).
	for _, sx in { -1, 1 } do
		local x0 = sx * (U_HALF + END_CLIP_GAP)
		local x1 = x0 + sx * END_CLIP_THICK
		local zw = RIDGE_W + END_CLIP_SIDE
		local y0c, y1c = U_RIM - RIDGE_H, U_RIM + END_CLIP_ABOVE
		-- mur du bout, puis un mur de chaque côté, du bout de la crête au mur du bout
		for _, w in
			{
				{ x0, x1, z - zw - END_CLIP_THICK, z + zw + END_CLIP_THICK },
				{ sx * U_HALF, x1, z - zw - END_CLIP_THICK, z - zw },
				{ sx * U_HALF, x1, z + zw, z + zw + END_CLIP_THICK },
			}
		do
			local wall = block(F.clips, w[1], w[2], y0c, y1c, w[3], w[4], "cap")
			wall.Name = "EndClip"
			wall.Transparency = 1
			wall.CastShadow = false
		end
	end
end

-- Plateformes, cabines, lanceurs ------------------------------------------------------------------------------------

local SPAWN_POINTS = { { -5, -1.8 }, { 5, -1.8 }, { 0, -3 } } -- dans la cabine (x le long, z vers la porte)
local spawnCount = 0

-- Cette méthode permet de poser une cabine fermée (repère : centre du sol, porte au +Z local après `rot`) avec ses
-- trois points d'apparition tournés vers la porte.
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
end

-- Cette méthode permet de poser une plateforme (dessus à `top`, épaisse de `th`) centrée en (x, z), et son pilier
-- jusqu'au vide quand `pillar` est donné (côté du pilier carré).
local function platform(x, z, sx, sz, top, th, pillar)
	block(F.floors, x - sx / 2, x + sx / 2, top - th, top, z - sz / 2, z + sz / 2, "floor")
	if pillar then
		block(
			F.walls,
			x - pillar / 2,
			x + pillar / 2,
			KILL_HEIGHT - 20,
			top - th,
			z - pillar / 2,
			z + pillar / 2,
			"pillar"
		)
	end
end

-- Cette méthode permet de donner un point de la face d'une rampe droite horizontale (crête à `crestY`, axe z = `zLine`
-- parallèle à X) : `down` studs sous la crête le long de la pente, du côté `sign` (+1 : vers +Z).
local function facePoint(x, crestY, zLine, down, sign)
	local a = math.rad(RIDGE_ANGLE)
	return Vector3.new(x, crestY - down * math.sin(a), zLine + sign * down * math.cos(a))
end

local launchers = {}
local DROP = 3 -- studs : le lanceur culmine juste au-dessus du point visé (réception douce)
-- Cette méthode permet de poser un lanceur (disque sans collision, volume Launcher) qui envoie le joueur sur `target`
-- (point d'une face, repère du plan) par une trajectoire balistique qui culmine DROP studs au-dessus.
local function launcher(name, x, top, z, target)
	local pad = piece(
		F.decor,
		"Part",
		CFrame.new(x, top + 0.15, z) * CFrame.Angles(0, 0, math.pi / 2),
		Vector3.new(0.3, 12, 12),
		"pad",
		false
	)
	pad.Shape = Enum.PartType.Cylinder
	local root = Vector3.new(x, top + SPAWN_FEET, z)
	local tgt = target + Vector3.new(0, SPAWN_FEET, 0)
	local dy = tgt.Y - root.Y
	local vy = math.sqrt(2 * G * (dy + DROP))
	local time = vy / G + math.sqrt(2 * DROP / G)
	local flat = Vector3.new(tgt.X - x, 0, tgt.Z - z)
	local velocity = flat.Unit * (flat.Magnitude / time) + Vector3.new(0, vy, 0)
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
	table.insert(launchers, { name = name, velocity = velocity, time = time })
end

-- Cour (sol de combat) : couverts le long des bords nord et sud (demi-tour), bande centrale libre (bhop), deux cabines
platform(0, 0, COURT.sx, COURT.sz, COURT.top, 10, 30)
for _, c in { { -62, -68, 18, 8 }, { -10, -70, 14, 10 }, { 40, -66, 10, 14 } } do
	for _, b in { c, { -c[1] - c[3], -c[2] - c[4], c[3], c[4] } } do
		block(F.walls, b[1], b[1] + b[3], COURT.top, COURT.top + 8, b[2], b[2] + b[4], "cover")
	end
end
cabin("CourOuest", -96, COURT.top, -50, 0)
cabin("CourEst", 96, COURT.top, 50, math.pi)

-- Sommets (apparition en hauteur) : on se laisse tomber sur la 1re marche de la cascade ou sur la face intérieure de la
-- droite.
for _, s in { 1, -1 } do
	local x, z = DECK.x * s * SCALE, DECK.z * s * SCALE
	platform(x, z, DECK.sx, DECK.sz, DECK.top * SCALE, 6, 16)
	-- cabine au bord sud (ouest ; nord à l'est), porte vers la cascade : on en sort vers le bord de la cascade ou, en la
	-- contournant (11 studs de chaque côté), vers le bord de la droite
	cabin(if s > 0 then "SommetOuest" else "SommetEst", x, DECK.top * SCALE, z + s * 12, if s > 0 then math.pi else 0)
end

-- Balcons (derrière les U, nord à l'ouest, sud à l'est) : cabine et lanceur vers la face extérieure du U
for _, s in { 1, -1 } do
	local x, z = BALCONY.x * s * SCALE, BALCONY.z * s * SCALE
	local top = BALCONY.top * SCALE
	platform(x, z, BALCONY.sx, BALCONY.sz, top, 6, 12)
	cabin(if s > 0 then "BalconNord" else "BalconSud", x - s * 28, top, z - s * 6, s * math.pi / 2)
	launcher(
		if s > 0 then "LauncherBalconN" else "LauncherBalconS",
		x,
		top,
		z + s * 14,
		facePoint(-200 * s * SCALE, uCrestY(-200 * s * SCALE), -U_Z * s, 8, -s)
	)
end

-- Lanceurs de la cour : vers la face intérieure des deux U (à mi-hauteur), et vers la face nord / sud de la 1re marche
-- des cascades (on remonte presque au sommet)
for _, s in { 1, -1 } do
	launcher(
		if s > 0 then "LauncherCourN" else "LauncherCourS",
		-80 * s,
		COURT.top,
		-48 * s,
		facePoint(-150 * s * SCALE, uCrestY(-150 * s * SCALE), -U_Z * s, 8, s)
	)
	local c = CASCADE[1]
	launcher(
		if s > 0 then "LauncherCourCascadeO" else "LauncherCourCascadeE",
		-100 * s,
		COURT.top,
		-20 * s,
		facePoint(-200 * s * SCALE, c[4] * SCALE, c[3] * s * SCALE, 8, -s)
	)
end

-- Pose et contrôles -------------------------------------------------------------------------------------------------

for _, d in map:GetDescendants() do
	if d:IsA("BasePart") then
		d.CFrame = d.CFrame + OFFSET
	end
end
for _, t in surfTriangles do
	t.a += OFFSET
	t.b += OFFSET
	t.c += OFFSET
	if t.crest then
		t.crest = { t.crest[1] + OFFSET, t.crest[2] + OFFSET }
	end
end

MapBuild.checkSun()
print(
	string.format(
		"%s : %d faces droites d'une pièce, %d tronçons de U en %d coins",
		NAME,
		counts.straight,
		counts.segments,
		counts.facets
	)
)
for _, r in ramps do
	print(string.format("  %-28s %5.0f studs, crête y %3.0f → %3.0f (%s)", r.name, r.length, r.y0, r.y1, r.kind))
end
-- U sans perte : vitesse au fond en partant du bord, hauteur atteinte avec le portique
print(
	string.format(
		"  U : fond %.0f studs/s en partant du bord (sans perte) ; avec le portique (%d) on remonte à y %.0f (bord %d)",
		math.sqrt(2 * G * (U_RIM - U_BOTTOM)),
		U_SPEED,
		U_BOTTOM + U_SPEED ^ 2 / (2 * G),
		U_RIM
	)
)
for _, l in launchers do
	print(
		string.format(
			"  %s : vitesse (%.0f, %.0f, %.0f) = %.0f studs/s, vol %.2f s",
			l.name,
			l.velocity.X,
			l.velocity.Y,
			l.velocity.Z,
			l.velocity.Magnitude,
			l.time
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
			"rebord, creux ou trou de %.3f stud sur une rampe (tolérance %.2f), map non écrite",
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
