--!nocheck
-- ski2_at.luau
-- Cette commande permet de lister les pièces de Ski2 et les solides du relevé (arrondis compris) autour d'un point
-- lorsqu'on cherche d'où vient un défaut signalé par ski2_check :
-- `lune run tools/map/ski2_at.luau <x> <y> <z> [rayon]` (coordonnées de la map, comme celles du contrôle).
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local Ski2Brushes = require("./Ski2Brushes")

local args = process.args
local at = roblox.Vector3.new(tonumber(args[1]), tonumber(args[2]), tonumber(args[3]))
local radius = tonumber(args[4]) or 1

local map = roblox.deserializeModel(fs.readFile("assets/rbx/Maps/Ski2.rbxm"))[1]
local offset = map:GetAttribute("SourceOffset") or roblox.Vector3.zero
print(string.format("pièces à moins de %.1f stud de (%.1f, %.1f, %.1f) :", radius, at.X, at.Y, at.Z))
for _, p in map:GetDescendants() do
	if p:IsA("BasePart") and (p.Name == "surf" or p.Name == "wall" or p.Name == "floor") then
		local cf, size = p.CFrame, p.Size
		local l = cf:PointToObjectSpace(at)
		local dx = math.max(math.abs(l.X) - size.X / 2, 0)
		local dy = math.max(math.abs(l.Y) - size.Y / 2, 0)
		local dz = math.max(math.abs(l.Z) - size.Z / 2, 0)
		local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
		if dist <= radius then
			-- normale de la face inclinée d'un coin (WedgePart : monte vers -Z), ou dessus d'un bloc
			local n = if p.ClassName == "WedgePart"
				then cf:VectorToWorldSpace(roblox.Vector3.new(0, size.Z, -size.Y).Unit)
				else cf.UpVector
			print(
				string.format(
					"  %s %s à %.2f : centre (%.1f, %.1f, %.1f), taille (%.2f, %.2f, %.2f), normale (%.2f, %.2f, %.2f)",
					p.ClassName,
					p.Name,
					dist,
					cf.Position.X,
					cf.Position.Y,
					cf.Position.Z,
					size.X,
					size.Y,
					size.Z,
					n.X,
					n.Y,
					n.Z
				)
			)
		end
	end
end
local data = Ski2Brushes.load()
local q = at - offset
print("solides qui contiennent le point (marge 0,05) ou dont une face passe à moins du rayon :")
for _, b in Ski2Brushes.kept(data) do
	local worst, face = -math.huge, nil
	for _, pl in Ski2Brushes.planesOf(b) do
		local d = pl.n:Dot(q) - pl.d
		if d > worst then
			worst, face = d, pl.n
		end
	end
	if worst <= radius then
		print(
			string.format(
				"  brush %d%s : %s de %.2f, face la plus proche n (%.2f, %.2f, %.2f)",
				b.id,
				if b.smooth then " (arrondi)" else "",
				if worst <= 0.05 then "dedans" else "dehors",
				worst,
				face.X,
				face.Y,
				face.Z
			)
		)
	end
end
