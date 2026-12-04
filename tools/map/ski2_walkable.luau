--!nocheck
-- Cette commande permet de relever les endroits d'une rampe de Ski2 où le joueur peut se tenir debout (#667, retour en
-- jeu « petits rebords sur lesquels je peux marcher ») : rayons verticaux sur une grille, premier contact dont la normale
-- est marchable (Y >= 0,7, MovementConfig.SURF_NORMAL_Y). Sans Studio :
--   lune run tools/map/ski2_walkable.luau [x0 x1 z0 z1] [pas] [map.rbxm]
--   (repère du relevé ; défaut : première rampe, 0,25 stud, assets/rbx/Maps/Ski2.rbxm)
-- Bilan par pièce touchée (dossier/nom, taille, normale, brush et face du relevé si la map est générée avec --debug),
-- aire relevée, étendue, hauteur au-dessus de la pièce suivante et au-dessus du relevé (dessus de l'union des brushes
-- gardés, le long du même rayon) : un contact marchable à plus de ABOVE au-dessus du relevé dépasse de la map d'origine
-- (#672 : bandes des crêtes, dessus plat) ; à hauteur du relevé, c'est un vrai sol ou palier de l'original.
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local RampCheck = require("./RampCheck")
local Ski2Brushes = require("./Ski2Brushes")
local SurfaceCheck = require("./SurfaceCheck")

local a = process.args
local X0, X1 = tonumber(a[1]) or -32, tonumber(a[2]) or 10
local Z0, Z1 = tonumber(a[3]) or -235, tonumber(a[4]) or 120
local STEP = tonumber(a[5]) or 0.25
local WALKABLE = 0.7
local CELL = 4
local ABOVE = 0.005 -- studs : au-delà, un contact marchable dépasse du relevé (arrondis du relevé en deçà)

local map = roblox.deserializeModel(fs.readFile(a[6] or "assets/rbx/Maps/Ski2.rbxm"))[1]
local off = map:GetAttribute("SourceOffset")
local ox, oz = off and off.X or 0, off and off.Z or 3600

-- pièces de collision de la zone, rangées dans une grille en xz par leur boîte englobante
local boxes, grid = {}, {}
for _, p in map:GetDescendants() do
	if p:IsA("BasePart") and p.CanCollide then
		local c = p.CFrame.Position
		local r = p.Size.Magnitude / 2
		local cx, cz = c.X - ox, c.Z - oz
		if cx + r > X0 and cx - r < X1 and cz + r > Z0 and cz - r < Z1 then
			local b = RampCheck.box(p)
			b.part = p
			table.insert(boxes, b)
			for ix = math.floor((cx - r) / CELL), math.floor((cx + r) / CELL) do
				for iz = math.floor((cz - r) / CELL), math.floor((cz + r) / CELL) do
					local k = ix * 100000 + iz
					grid[k] = grid[k] or {}
					table.insert(grid[k], b)
				end
			end
		end
	end
end
print(string.format("%d pièces dans la zone x %g à %g, z %g à %g (pas %g)", #boxes, X0, X1, Z0, Z1, STEP))

-- brushes gardés du relevé (repère du relevé), rangés de même : dessus de l'union le long d'un rayon vertical
local sgrid = {}
for _, b in (Ski2Brushes.kept(Ski2Brushes.load())) do
	local lo, hi = Ski2Brushes.bounds(b)
	if hi.X > X0 and lo.X < X1 and hi.Z > Z0 and lo.Z < Z1 then
		local planes = Ski2Brushes.planesOf(b)
		for ix = math.floor(lo.X / CELL), math.floor(hi.X / CELL) do
			for iz = math.floor(lo.Z / CELL), math.floor(hi.Z / CELL) do
				local k = ix * 100000 + iz
				sgrid[k] = sgrid[k] or {}
				table.insert(sgrid[k], planes)
			end
		end
	end
end
-- Cette méthode permet de donner la distance du haut (TOP) au dessus du relevé en (x, z) du relevé, ou nil.
local function releve(x, z)
	local best = nil
	for _, planes in sgrid[math.floor(x / CELL) * 100000 + math.floor(z / CELL)] or {} do
		local t = SurfaceCheck.convexInterval(planes, x, 600, z, 0, -1, 0, 600)
		if t and (best == nil or t < best) then
			best = t
		end
	end
	return best
end

local hits, byPart, rays = 0, {}, 0
local TOP = 600
for x = X0, X1, STEP do
	for z = Z0, Z1, STEP do
		rays += 1
		local cands = grid[math.floor(x / CELL) * 100000 + math.floor(z / CELL)] or {}
		local best, bn, bb = math.huge, nil, nil
		for _, b in cands do
			local t, _, nx, ny, nz = SurfaceCheck.rayInterval(b, x + ox, TOP, z + oz, 0, -1, 0, TOP)
			if t and t < best then
				best, bn, bb = t, { nx, ny, nz }, b
			end
		end
		if bn and bn[2] >= WALKABLE then
			hits += 1
			local p = bb.part
			local key = p
			local e = byPart[key]
			if not e then
				e = { p = p, n = bn, count = 0, z0 = z, z1 = z, x0 = x, x1 = x, y = TOP - best }
				byPart[key] = e
			end
			e.count += 1
			-- hauteur au-dessus de la pièce suivante sous le contact (rebord posé sur la rampe)
			local below = math.huge
			for _, b in cands do
				if b ~= bb then
					local t = SurfaceCheck.rayInterval(b, x + ox, TOP, z + oz, 0, -1, 0, TOP)
					if t and t >= best - 1e-6 and t < below then
						below = t
					end
				end
			end
			if below < math.huge then
				e.rise = math.max(e.rise or 0, below - best)
			end
			local r = releve(x, z)
			if r then
				e.above = math.max(e.above or -math.huge, r - best)
			end
			e.z0, e.z1 = math.min(e.z0, z), math.max(e.z1, z)
			e.x0, e.x1 = math.min(e.x0, x), math.max(e.x1, x)
		end
	end
end
print(
	string.format("%d rayons, %d tombent d'abord sur une face marchable (%.1f studs²)", rays, hits, hits * STEP * STEP)
)
local list = {}
for _, e in byPart do
	table.insert(list, e)
end
table.sort(list, function(u, v)
	return u.count > v.count
end)
-- Cette méthode permet de résumer par dossier les pièces que `keep(e)` retient (nombre et aire relevée).
local function summary(keep)
	local count, surface = {}, {}
	for _, e in list do
		if keep(e) then
			local k = e.p.Parent.Name
			count[k] = (count[k] or 0) + 1
			surface[k] = (surface[k] or 0) + e.count * STEP * STEP
		end
	end
	local parts = {}
	for k, c in count do
		table.insert(parts, string.format("%s %d (%.2f studs²)", k, c, surface[k]))
	end
	table.sort(parts)
	return if #parts > 0 then table.concat(parts, ", ") else "aucune"
end
print(string.format("pièces marchables au-dessus du relevé (> %g) : %s", ABOVE, summary(function(e)
	return (e.above or 0) > ABOVE
end)))
-- débord : contact marchable sans aucun brush du relevé dessous (côté de pièce au-delà d'un bord)
print(string.format("pièces marchables hors du relevé (débord) : %s", summary(function(e)
	return e.above == nil
end)))
for _, e in list do
	local s = e.p.Size
	local id = e.p:GetAttribute("Brush")
	print(
		string.format(
			"  %s/%s %s taille (%.3f, %.3f, %.2f) n=(%.2f, %.2f, %.2f) : %.2f studs², x %.2f à %.2f, z %.1f à %.1f, y %.1f,"
				.. " dépasse de %.3f, au-dessus du relevé %s%s",
			e.p.Parent.Name,
			e.p.Name,
			e.p.ClassName,
			s.X,
			s.Y,
			s.Z,
			e.n[1],
			e.n[2],
			e.n[3],
			e.count * STEP * STEP,
			e.x0,
			e.x1,
			e.z0,
			e.z1,
			e.y,
			e.rise or 0,
			if e.above then string.format("%.3f", e.above) else "(hors relevé)",
			if id then string.format(", brush %d face %s", id, tostring(e.p:GetAttribute("Face") or "-")) else ""
		)
	)
end
