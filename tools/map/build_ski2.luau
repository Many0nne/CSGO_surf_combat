--!nocheck
-- Générateur de Ski2 (réplique de surf_ski_2), exécuté dans Lune sans Studio :
--   lune run tools/map/build_ski2.luau      (racine du worktree, plugin Rojo déconnecté de ce serveur)
-- Lit le plan relevé tools/map/ski2_layout.json (tools/map/extract_ski2.py, à ne pas éditer à la main) et écrit
-- assets/rbx/Maps/Ski2.rbxm (Workspace.Maps.Ski2). Maquette grise : aucun habillage (cf. docs/maps.md, « Ski2 »).

local fs = require("@lune/fs")
local serde = require("@lune/serde")
local roblox = require("@lune/roblox")

local MapBuild = require("./MapBuild")
local SpawnSight = require("./SpawnSight")

local CFrame = roblox.CFrame
local Color3 = roblox.Color3
local Enum = roblox.Enum
local Instance = roblox.Instance
local Vector3 = roblox.Vector3

local LAYOUT = "tools/map/ski2_layout.json"
local OUT = "assets/rbx/Maps/Ski2.rbxm"
-- Décalage de la map : ne pas se superposer à Dizzy (2000, 0, 0) ni à Radoub (-2000, 0, 0) en mode Edit
local OFFSET = Vector3.new(0, 0, 2000)
local folder, ghost, spawnPoint = MapBuild.folder, MapBuild.ghost, MapBuild.spawnPoint
local SPAWN_SKIN = MapBuild.SPAWN_SKIN

-- Maquette grise : une teinte par rôle de face, juste assez différentes pour lire le relief (les rampes de surf
-- ressortent). L'habillage viendra dans une autre tâche.
local LOOK = {
	floor = { Color3.fromRGB(150, 148, 144), Enum.Material.Concrete },
	slope = { Color3.fromRGB(142, 140, 136), Enum.Material.Concrete },
	wall = { Color3.fromRGB(178, 176, 172), Enum.Material.Concrete },
	ceiling = { Color3.fromRGB(108, 107, 104), Enum.Material.Concrete },
	surf = { Color3.fromRGB(96, 104, 118), Enum.Material.Metal },
	block = { Color3.fromRGB(128, 126, 122), Enum.Material.Concrete },
}
local FOLDERS = {
	floor = "Floors",
	slope = "Floors",
	wall = "Walls",
	ceiling = "Ceilings",
	surf = "Ramps",
	block = "Decor",
	clip = "Clips",
}

-- Cette méthode permet d'habiller une pièce selon son rôle, ou de la rendre invisible lorsqu'elle est un mur d'air
-- (la boîte du jeu de l'original, `passbullets_playerclip` : elle bloque le joueur mais laisse passer les balles).
local function style(p, role)
	if role == "clip" then
		p.Transparency = 1
		p.CastShadow = false
		p.Name = "Clip"
		return
	end
	local spec = LOOK[role]
	assert(spec, "habillage inconnu : " .. tostring(role))
	p.Transparency = 0
	p.CastShadow = true
	p.Color = spec[1]
	p.Material = spec[2]
	p.Name = role
end

-- Cette méthode permet de poser une pièce ancrée (Part ou WedgePart) à partir d'une entrée du plan relevé.
local function place(entry, parent)
	local group, role, wedge = entry[1], entry[2], entry[3]
	local p = Instance.new(if wedge == 1 then "WedgePart" else "Part")
	p.Anchored = true
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	local pos = Vector3.new(entry[4], entry[5], entry[6]) + OFFSET
	local x = Vector3.new(entry[7], entry[8], entry[9])
	local y = Vector3.new(entry[10], entry[11], entry[12])
	local z = Vector3.new(entry[13], entry[14], entry[15])
	p.CFrame = CFrame.fromMatrix(pos, x, y, z)
	p.Size = Vector3.new(entry[16], entry[17], entry[18])
	style(p, role)
	if role == "block" then
		p:SetAttribute("Group", group)
	end
	p.Parent = folder(parent, FOLDERS[role] or "Decor")
	return p
end

-- Cette méthode permet de poser les volumes de grimpe des échelles de l'original (Ladders), seule remontée gardée
-- telle quelle : LookVector = normale sortante du mur, volume dépassant le haut du mur.
local function ladders(parent, data)
	local f = folder(parent, "Ladders")
	for i, l in data.ladders do
		local pos = Vector3.new(l.pos[1], l.pos[2], l.pos[3]) + OFFSET
		local look = Vector3.new(l.look[1], l.look[2], l.look[3])
		local p = ghost(Instance.new("Part"))
		p.Anchored = true
		p.Transparency = 1
		p.CastShadow = false
		p.Size = Vector3.new(l.size[1], l.size[2], l.size[3])
		p.CFrame = CFrame.lookAt(pos, pos + look)
		p.Name = string.format("Ladder%02d", i)
		p.Parent = f
	end
	return #data.ladders
end

-- Cette méthode permet de poser les points d'apparition au sol : les info_player_* de l'original (Team T ou CT),
-- pieds posés sur le sol comme sur Dizzy.
local function spawns(parent, data)
	local f = folder(parent, "GroundSpawns")
	for i, s in data.spawns do
		-- s[7] : hauteur du sol sous le point (relevée par rayon) ; face basse du point au niveau du sol
		local feet = Vector3.new(s[2], s[7] + SPAWN_SKIN + 0.5, s[4]) + OFFSET
		local cf = CFrame.lookAt(feet, feet + Vector3.new(s[5], 0, s[6]))
		spawnPoint(f, string.format("%s%02d", s[1], i), cf, s[1], nil)
	end
	return #data.spawns
end

MapBuild.checkSun()
local data = serde.decode("json", fs.readFile(LAYOUT))
local map = Instance.new("Model")
map.Name = "Ski2"
map:SetAttribute("KillHeight", data.killY)
map:SetAttribute("GeneratedBy", "build_ski2")
local geometry = folder(map, "Geometry")
for _, entry in data.parts do
	place(entry, geometry)
end
local ladderCount = ladders(map, data)
local spawnCount = spawns(map, data)
-- dossiers attendus par le code même vides (MapGeometry.REQUIRED_FOLDERS, verify_place)
folder(geometry, "Ramps")
folder(geometry, "Clips")

local sightTested, sightVisible = SpawnSight.check(map)
print(string.format("  vues entre zones d'apparition : %d paire(s) testée(s), %d visible(s)", sightTested, #sightVisible))
for _, v in sightVisible do
	print(string.format("  VU : %s <-> %s", v.a, v.b))
end
-- `RampCheck` ne s'applique pas ici (comme au Huit et au Col) : il mesure une rampe en dalle d'un seul plan avec sa
-- peau d'acier (Dizzy, Radoub). Les rampes de ski_2 sont des rails en prisme (deux faces de surf et un dessous) et il
-- les groupe avec le plafond posé au-dessus, d'où des « dépassements » de 8 studs qui ne sont pas des rebords.
-- La continuité des faces est garantie par le relevé (une dalle par face plane, cf. tools/map/extract_ski2.py).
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
		"Ski2 : %d pièces, %d échelles, %d spawns, KillHeight %.1f -> %s",
		#data.parts,
		ladderCount,
		spawnCount,
		data.killY,
		OUT
	)
)
