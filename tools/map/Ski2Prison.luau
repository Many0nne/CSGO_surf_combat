--!nocheck
-- Prison de Ski2 (#743), posée par build_ski2.luau à la place des murs pleins de la boîte au-dessus de la salle
-- d'apparition (brushes retirés dans Ski2Brushes) : sol plein d'origine gardé, quatre murs et un plafond en barreaux.
-- Coordonnées du relevé (sans le décalage de la map, ajouté par build_ski2). Cf. docs/maps.md « Ski2 ».
--
-- Collision : les barreaux sont du décor (ni collision ni requête). Chaque mur et le plafond ont un panneau invisible
-- (`Blocker`, Transparency 1) qui arrête les corps (rayons du mouvement) et porte le groupe `prison_bars` : les rayons de
-- tir et de vue l'écartent (MapGeometry.PASSBULLETS_GROUPS). Le cadre (traverses, poteaux d'angle) arrête tout.
-- Ouverture : un mur `Opens` escamote ses barreaux dans sa traverse basse (attributs OpenSize et OpenOffset de chaque
-- barreau : taille et déplacement relatif, indépendants du décalage de la map) et coupe son panneau.
--
-- Arborescence (dans Geometry) :
--   Prison/Cell             volume intérieur (invisible, sans collision) : qui est dedans
--   Prison/Arrivals/ArrNN   points d'arrivée au sol (comme GroundSpawns), relevés sur les destinations d'origine
--   Prison/Frame            traverses basses et hautes, poteaux d'angle
--   Prison/Ceiling          barreaux et panneau du plafond (fixe)
--   Prison/Walls/<Côté>     Model North, South, East, West : barreaux et panneau, attribut Opens

local roblox = if Vector3 then nil else require("@lune/roblox")
local V3 = if roblox then roblox.Vector3 else Vector3
local CF = if roblox then roblox.CFrame else CFrame
local C3 = if roblox then roblox.Color3 else Color3
local E = if roblox then roblox.Enum else Enum
local New = if roblox then roblox.Instance.new else Instance.new

local Ski2Prison = {}

-- Noms et attributs lus par le code (étape 2)
Ski2Prison.FOLDER = "Prison"
Ski2Prison.CELL = "Cell"
Ski2Prison.ARRIVALS = "Arrivals"
Ski2Prison.WALLS = "Walls"
Ski2Prison.BLOCKER = "Blocker"
Ski2Prison.OPENS = "Opens" -- attribut d'un mur : vrai s'il s'ouvre
Ski2Prison.OPEN_SIZE = "OpenSize" -- attribut d'un barreau : taille ouvert
Ski2Prison.OPEN_OFFSET = "OpenOffset" -- attribut d'un barreau : déplacement du centre, ouvert
Ski2Prison.GROUP = "prison_bars" -- groupe des panneaux (MapGeometry.PASSBULLETS_GROUPS)

-- Boîte d'origine (relevé, studs) : faces intérieures des murs retirés, sol des brushes 4 et 1695
Ski2Prison.FLOOR = 297.2
Ski2Prison.TOP = 322.4 -- dessus des traverses hautes et du plafond (murs d'origine jusqu'à 322, rebords 322,9)
-- axes des murs (milieu des murs d'origine 275, 277, 276 et de la porte 1721)
Ski2Prison.WEST = -55.85
Ski2Prison.EAST = 25.35
Ski2Prison.SOUTH = -272.9
Ski2Prison.NORTH = -233.7
-- Murs qui s'ouvrent : le sud donne sur le toit de la salle d'apparition (42,6 studs plus bas) ; l'est donne sur le
-- vide (fond de la map), il ne s'ouvre jamais (cf. docs/maps.md « Prison »)
Ski2Prison.EXITS = { South = true }

local DEPTH = 0.7 -- épaisseur des traverses et des panneaux
local SILL = 0.6 -- hauteur de la traverse basse (marche franchie : STEPUP_HEIGHT 1,2)
local HEADER = 1.0 -- hauteur de la traverse haute
local POST = 1.0 -- côté des poteaux d'angle
local BAR = 0.32 -- diamètre d'un barreau
local PITCH = 1.6 -- écart visé entre deux barreaux (le corps fait 2 studs de large)
local SINK = 0.3 -- un barreau entre de tant dans chaque traverse
local STUB = 0.2 -- longueur d'un barreau escamoté (caché dans la traverse basse)
local STRAPS = { -259.8, -246.8 } -- z des plats du plafond (en travers des barreaux)

local STEEL = { C3.fromRGB(58, 60, 66), E.Material.Metal } -- barreaux
local FRAME = { C3.fromRGB(78, 80, 86), E.Material.DiamondPlate } -- traverses et poteaux

-- Destinations d'origine des téléporteurs du fond (jailed1 à jailed20), x et z du relevé
Ski2Prison.ARRIVAL_XZ = {
	{ -46.47, -262.39 },
	{ -43.67, -251.548 },
	{ -46.495, -242.731 },
	{ -36.977, -242.44 },
	{ -25.384, -242.438 },
	{ -13.686, -242.438 },
	{ -1.538, -242.438 },
	{ -9.152, -247.999 },
	{ -15.369, -257.119 },
	{ -3.755, -257.142 },
	{ 6.003, -256.841 },
	{ 0.349, -255.089 },
	{ 0.111, -264.264 },
	{ 7.208, -266.146 },
	{ -3.71, -265.891 },
	{ -15.292, -265.346 },
	{ -15.3, -250.655 },
	{ -4.269, -250.886 },
	{ 6.746, -251.118 },
	{ 0.78, -246.485 },
}

-- Cette méthode permet de créer une pièce ancrée habillée de `look` dans `parent`.
local function piece(name, cf, size, look, parent)
	local p = New("Part")
	p.Anchored = true
	p.CanTouch = false
	p.TopSurface = E.SurfaceType.Smooth
	p.BottomSurface = E.SurfaceType.Smooth
	p.Name = name
	p.CFrame = cf
	p.Size = size
	if look then
		p.Color = look[1]
		p.Material = look[2]
	end
	p.Parent = parent
	return p
end

-- Cette méthode permet de rendre une pièce sans collision ni requête (décor, volume).
local function ghost(p)
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	return p
end

-- Cette méthode permet de poser un barreau rond de `a` à `b` (Cylinder : axe X le long du barreau).
local function bar(a, b, parent)
	local d = b - a
	local axis = d.Unit
	local up = if math.abs(axis.Y) > 0.9 then V3.new(1, 0, 0) else V3.new(0, 1, 0)
	local z = axis:Cross(up).Unit
	local p = ghost(
		piece("Bar", CF.fromMatrix((a + b) / 2, axis, z:Cross(axis), z), V3.new(d.Magnitude, BAR, BAR), STEEL, parent)
	)
	p.Shape = E.PartType.Cylinder
	return p
end

-- Cette méthode permet de poser un panneau invisible qui arrête les corps et laisse passer balles et regard.
local function blocker(cf, size, parent)
	local p = piece(Ski2Prison.BLOCKER, cf, size, nil, parent)
	p.Transparency = 1
	p.CastShadow = false
	p.CanCollide = true
	p.CanQuery = true
	p:SetAttribute("Group", Ski2Prison.GROUP)
	return p
end

-- Cette méthode permet de construire la prison dans `geometry` (dossier Geometry de la map) ; renvoie le dossier et le
-- nombre de pièces posées.
function Ski2Prison.build(geometry, folderOf)
	local count = 0
	local prison = folderOf(geometry, Ski2Prison.FOLDER)
	local frame = folderOf(prison, "Frame")
	local walls = folderOf(prison, Ski2Prison.WALLS)
	local ceiling = folderOf(prison, "Ceiling")
	local arrivals = folderOf(prison, Ski2Prison.ARRIVALS)
	local floor, top = Ski2Prison.FLOOR, Ski2Prison.TOP
	local w, e, s, n = Ski2Prison.WEST, Ski2Prison.EAST, Ski2Prison.SOUTH, Ski2Prison.NORTH
	local barLo, barHi = floor + SILL - SINK, top - HEADER + SINK

	-- poteaux d'angle
	for _, c in { { w, s }, { e, s }, { w, n }, { e, n } } do
		piece("Post", CF.new(c[1], (floor + top) / 2, c[2]), V3.new(POST, top - floor, POST), FRAME, frame)
		count += 1
	end

	-- murs : de poteau à poteau, traverses, barreaux régulièrement espacés, panneau
	local sides = {
		North = { V3.new(w, 0, n), V3.new(e, 0, n) },
		South = { V3.new(w, 0, s), V3.new(e, 0, s) },
		West = { V3.new(w, 0, s), V3.new(w, 0, n) },
		East = { V3.new(e, 0, s), V3.new(e, 0, n) },
	}
	for _, side in { "North", "South", "West", "East" } do
		local a, b = sides[side][1], sides[side][2]
		local along = (b - a).Unit
		local len = (b - a).Magnitude - POST
		local mid = (a + b) / 2
		local axisCf = CF.fromMatrix(mid, along, V3.new(0, 1, 0), along:Cross(V3.new(0, 1, 0)))
		piece("Sill", axisCf + V3.new(0, floor + SILL / 2, 0), V3.new(len, SILL, DEPTH), FRAME, frame)
		piece("Header", axisCf + V3.new(0, top - HEADER / 2, 0), V3.new(len, HEADER, DEPTH), FRAME, frame)
		count += 2
		local wall = New("Model")
		wall.Name = side
		wall:SetAttribute(Ski2Prison.OPENS, Ski2Prison.EXITS[side] == true)
		wall.Parent = walls
		local nBars = math.max(1, math.floor(len / PITCH + 0.5) - 1)
		local step = len / (nBars + 1)
		local barLen = barHi - barLo
		for k = 1, nBars do
			local p = mid + along * (-len / 2 + k * step)
			local b0 = bar(V3.new(p.X, barLo, p.Z), V3.new(p.X, barHi, p.Z), wall)
			b0:SetAttribute(Ski2Prison.OPEN_SIZE, V3.new(STUB, BAR, BAR))
			b0:SetAttribute(Ski2Prison.OPEN_OFFSET, V3.new(0, -(barLen - STUB) / 2, 0))
			count += 1
		end
		blocker(axisCf + V3.new(0, (floor + top) / 2, 0), V3.new(len, top - floor, DEPTH), wall)
		count += 1
	end

	-- plafond : barreaux nord-sud entre les traverses hautes, deux plats en travers, panneau
	local spanX = (e - w) - POST
	local nRoof = math.floor(spanX / PITCH + 0.5) - 1
	local stepX = spanX / (nRoof + 1)
	local roofY = top - BAR / 2
	for k = 1, nRoof do
		local x = w + POST / 2 + k * stepX
		bar(V3.new(x, roofY, s), V3.new(x, roofY, n), ceiling)
		count += 1
	end
	for _, z in STRAPS do
		ghost(piece("Strap", CF.new((w + e) / 2, top - 0.15, z), V3.new(spanX, 0.3, 0.6), FRAME, ceiling))
		count += 1
	end
	blocker(CF.new((w + e) / 2, top - HEADER / 2, (s + n) / 2), V3.new(e - w, HEADER, n - s), ceiling)
	count += 1

	-- volume intérieur (entre les murs, du sol au plafond)
	local cell = ghost(
		piece(
			Ski2Prison.CELL,
			CF.new((w + e) / 2, (floor + top) / 2, (s + n) / 2),
			V3.new(e - w - DEPTH, top - floor, n - s - DEPTH),
			nil,
			prison
		)
	)
	cell.Transparency = 1
	cell.CastShadow = false
	count += 1

	-- points d'arrivée au sol (convention de MapBuild.spawnPoint : boîte de 2 × 1 × 2 posée 0,029 au-dessus du sol),
	-- regard vers le mur qui s'ouvre
	local look = V3.new(0, 0, -1)
	for side, open in Ski2Prison.EXITS do
		if open then
			look = ({
				North = V3.new(0, 0, 1),
				South = V3.new(0, 0, -1),
				West = V3.new(-1, 0, 0),
				East = V3.new(1, 0, 0),
			})[side]
			break
		end
	end
	for i, xz in Ski2Prison.ARRIVAL_XZ do
		local pos = V3.new(xz[1], floor + 0.029 + 0.5, xz[2])
		-- repère horizontal construit à la main : CFrame.lookAt est faux sous Lune pour ±Z (docs/maps.md « Pièges »)
		local right = look:Cross(V3.new(0, 1, 0))
		local cf = CF.fromMatrix(pos, right, V3.new(0, 1, 0), -look)
		local p = ghost(piece(string.format("Arr%02d", i), cf, V3.new(2, 1, 2), nil, arrivals))
		p.Transparency = 1
		p.CastShadow = false
		count += 1
	end
	return prison, count
end

return Ski2Prison
