--!nocheck
-- ski2_face.luau
-- Cette commande permet de dire, pour un point d'une face de surf d'un brush de Ski2, quels solides voisins retirent ce
-- point de la partie à l'air de la face (BrushSkin.exposed) lorsqu'on cherche l'origine d'un trou signalé par ski2_check :
-- `lune run tools/map/ski2_face.luau <brush> <x> <y> <z>` (coordonnées de la map, comme celles du contrôle).
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local BrushSkin = require("./BrushSkin")
local Ski2Brushes = require("./Ski2Brushes")

local Vector3 = roblox.Vector3
local v3 = Ski2Brushes.v3
local args = process.args
local id = tonumber(args[1])
local map = roblox.deserializeModel(fs.readFile("assets/rbx/Maps/Ski2.rbxm"))[1]
local offset = map:GetAttribute("SourceOffset") or Vector3.zero
local at = Vector3.new(tonumber(args[2]), tonumber(args[3]), tonumber(args[4])) - offset

local solids = Ski2Brushes.kept(Ski2Brushes.load())
local mine = nil
for _, b in solids do
	if b.id == id then
		mine = b
	end
end
assert(mine, "brush absent des solides gardés : " .. tostring(id))
-- face la plus proche du point
local best, bestD = nil, math.huge
for _, f in mine.faces do
	local n = v3(f.n)
	local d = math.abs(n:Dot(at) - n:Dot(v3(mine.verts[f.v[1] + 1])))
	if d < bestD then
		best, bestD = f, d
	end
end
local n = v3(best.n)
local pts = {}
for _, i in best.v do
	table.insert(pts, v3(mine.verts[i + 1]))
end
print(string.format("brush %d, face de normale (%.2f, %.2f, %.2f) à %.3f du point", id, n.X, n.Y, n.Z, bestD))

-- Cette méthode permet de dire si le point est dans l'un des morceaux (repère o, u, v de la face).
local function has(pieces, o, u, v)
	local x, y = (at - o):Dot(u), (at - o):Dot(v)
	for _, poly in pieces do
		local inside = true
		for i = 1, #poly do
			local p, q = poly[i], poly[i % #poly + 1]
			if (q[1] - p[1]) * (y - p[2]) - (q[2] - p[2]) * (x - p[1]) < -1e-6 then
				inside = false
				break
			end
		end
		if inside then
			return true
		end
	end
	return false
end

local me = { id = mine.id, planes = Ski2Brushes.planesOf(mine), strict = mine.smooth }
local lo, hi = Ski2Brushes.bounds(mine)
local others = {}
for _, o in solids do
	if o ~= mine then
		local olo, ohi = Ski2Brushes.bounds(o)
		if
			olo.X <= hi.X + 0.1
			and ohi.X >= lo.X - 0.1
			and olo.Y <= hi.Y + 0.1
			and ohi.Y >= lo.Y - 0.1
			and olo.Z <= hi.Z + 0.1
			and ohi.Z >= lo.Z - 0.1
		then
			table.insert(others, { id = o.id, planes = Ski2Brushes.planesOf(o), strict = o.smooth, exact = false })
		end
	end
end
local pieces, o, u, v = BrushSkin.exposed({ pts = pts, n = n }, me, {})
print("  point dans la face entière :", has(pieces, o, u, v))
local all = BrushSkin.exposed({ pts = pts, n = n }, me, others)
print("  point dans la partie à l'air (tous les voisins, aucun posé exact) :", has(all, o, u, v))
for _, other in others do
	local left = BrushSkin.exposed({ pts = pts, n = n }, me, { other })
	if not has(left, o, u, v) then
		local worst = -math.huge
		for _, pl in other.planes do
			worst = math.max(worst, pl.n:Dot(at + n * 0.002) - pl.d)
		end
		print(
			string.format(
				"  retiré par le brush %d%s (point 0,002 au-dessus de la face : %s de %.3f)",
				other.id,
				if other.strict then " (arrondi)" else "",
				if worst <= 0 then "dedans" else "dehors",
				worst
			)
		)
	end
end
