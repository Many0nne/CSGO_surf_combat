--!nocheck
-- Contrôle des rampes de Ski2 sans Studio (#657, docs/maps.md « Ski2 ») :
--   lune run tools/map/ski2_check.luau [assets/rbx/Maps/Ski2.rbxm]      (racine du worktree)
-- Compare les pièces de la map générée aux faces de surf du relevé (tools/map/SurfaceCheck.luau) : faces pleines (trous,
-- rebords), pièces enfouies à moins de 0,6 stud sous la surface, marches et fentes aux jointures entre brushes. Le
-- relevé est lu comme le générateur le lit (Ski2Brushes.luau : mêmes brushes gardés, même décalage). Bilan global puis
-- par rail (brushes jointifs) ; code de sortie 1 s'il reste un défaut. La map de #657 en garde (dont une partie vient du
-- relevé, cf. --releve) : comparer le bilan aux valeurs de docs/maps.md « Ski2 » plutôt qu'au code de sortie.

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local RampCheck = require("./RampCheck")
local Ski2Brushes = require("./Ski2Brushes")
local SurfaceCheck = require("./SurfaceCheck")

-- arguments : [chemin du .rbxm] [--tous : tous les solides du relevé, comme le générateur de #649] [--rails R1,R2 : ces
-- rails seulement (noms du bilan par rail)] [--releve : mesurer le relevé lui-même (rayons dans les brushes gardés, sans
-- la map) : ce que la conversion ne peut pas faire mieux que la source]
local path, all, only, source = "assets/rbx/Maps/Ski2.rbxm", false, nil, false
local args = table.clone(process.args)
local i = 1
while i <= #args do
	if args[i] == "--tous" then
		all = true
	elseif args[i] == "--releve" then
		source = true
	elseif args[i] == "--sans-arrondis" then
		-- compare la map au relevé d'origine : l'écart est la hauteur des arrondis de Ski2Smooth (#663)
		Ski2Brushes.SMOOTH = false
	elseif args[i] == "--rails" then
		assert(args[i + 1], "usage : lune run tools/map/ski2_check.luau [map.rbxm] [--tous] [--releve] [--rails R1,R2]")
		only = {}
		for name in string.gmatch(args[i + 1], "[^,]+") do
			only[name] = true
		end
		i += 1
	else
		path = args[i]
	end
	i += 1
end
local map = roblox.deserializeModel(fs.readFile(path))[1]
local offset = map:GetAttribute("SourceOffset") or roblox.Vector3.zero

local data = Ski2Brushes.load()
local solids = if all then Ski2Brushes.solids(data) else Ski2Brushes.kept(data)
local measured = nil
if only then
	measured = {}
	for _, rail in Ski2Brushes.rails(solids) do
		if only[rail.name] then
			for id in rail.members do
				measured[id] = true
			end
		end
	end
end
local faces, refs = {}, {}
for _, b in solids do
	table.insert(refs, Ski2Brushes.solidOf(b, offset))
	if not measured or measured[b.id] then
		for _, f in Ski2Brushes.surfFaces(b, offset) do
			table.insert(faces, f)
		end
	end
end

local boxes = {}
if source then
	for _, ref in refs do
		local c, sz = (ref.lo + ref.hi) / 2, ref.hi - ref.lo
		table.insert(boxes, {
			px = c.X,
			py = c.Y,
			pz = c.Z,
			xx = 1,
			xy = 0,
			xz = 0,
			yx = 0,
			yy = 1,
			yz = 0,
			zx = 0,
			zy = 0,
			zz = 1,
			sx = sz.X,
			sy = sz.Y,
			sz = sz.Z,
			planes = ref.planes,
			surf = true,
			label = "brush " .. ref.brush,
		})
	end
end
for _, p in if source then {} else map:GetDescendants() do
	if p:IsA("BasePart") and (p.CanCollide or p.CanQuery) then
		local b = RampCheck.box(p)
		b.surf = p.Name == "surf"
		b.label = string.format("%s/%s (%.1f, %.1f, %.1f)", p.Parent.Name, p.Name, p.CFrame.Position.X, p.CFrame.Position.Y, p.CFrame.Position.Z)
		table.insert(boxes, b)
	end
end

local t0 = os.clock()
local r = SurfaceCheck.measure(faces, refs, boxes)
print(
	string.format(
		"Ski2 : %d faces de surf, %d rayons (%d points recouverts par un autre solide), %.1f s",
		#faces,
		r.samples,
		r.covered,
		os.clock() - t0
	)
)
print(string.format("  trous : %d rayon(s) (%.2f %%)", r.holes, r.holes / math.max(1, r.samples) * 100))
for i, p in r.holeAt do
	local f = r.holeFace[i]
	print(string.format("    trou en (%.1f, %.1f, %.1f), face du brush %s de normale (%.2f, %.2f, %.2f)", p.X, p.Y, p.Z, tostring(f.brush), f.n.X, f.n.Y, f.n.Z))
end
print(string.format("  rebords (contact au-dessus de la face ou pièce non surf en surface) : %d rayon(s)", r.raised))
-- Cette méthode permet d'afficher les pièces responsables d'un défaut, de la pire à la moins grave (12 au plus).
local function worstParts(set)
	local list = {}
	for bi, o in set do
		table.insert(list, { bi = bi, o = o })
	end
	table.sort(list, function(a, b)
		return math.abs(a.o.height) > math.abs(b.o.height)
	end)
	for k, e in list do
		if k > 12 then
			print(string.format("    … et %d autre(s) pièce(s)", #list - 12))
			break
		end
		print(
			string.format(
				"    %+.3f sur %d rayon(s) en (%.1f, %.1f, %.1f) : %s",
				e.o.height,
				e.o.count,
				e.o.at.X,
				e.o.at.Y,
				e.o.at.Z,
				boxes[e.bi].label
			)
		)
	end
	return #list
end
local nRaised = worstParts(r.rebords)
print(string.format("  pièces non surf à moins de %.1f stud sous la surface : %d rayon(s)", SurfaceCheck.SINK, r.buried))
local nBuried = worstParts(r.enfouies)
local J = r.joints
print(
	string.format(
		"  jointures entre brushes : %d mesures, %d marche(s) de plus de %.2f (pire %.2f), %d fente(s)",
		J.samples,
		J.steps,
		SurfaceCheck.STEP_TOL,
		J.worst,
		J.gaps
	)
)
for k, a in J.at do
	if k > 20 then
		break
	end
	print(
		string.format(
			"    %s en (%.1f, %.1f, %.1f)",
			if a[2] == math.huge then "fente" else string.format("marche %.3f", a[2]),
			a[1].X,
			a[1].Y,
			a[1].Z
		)
	)
end
-- bilan par rail
local rails = Ski2Brushes.rails(solids)
print("  par rail (brushes jointifs portant du surf) : trous / rebords / enfouis (rayons), marches / fentes (jointures)")
for _, rail in rails do
	local h, ra, bu, st, ga, n = 0, 0, 0, 0, 0, 0
	for fi, f in faces do
		if rail.members[f.brush] then
			local s = r.perFace[fi]
			h += s.holes
			ra += s.raised
			bu += s.buried
			st += s.steps
			ga += s.gaps
			n += 1
		end
	end
	if n > 0 then
		print(
			string.format(
				"    %-10s %3d brushes, centre (%.0f, %.0f, %.0f) : %d / %d / %d, %d / %d",
				rail.name,
				rail.count,
				rail.center.X + offset.X,
				rail.center.Y + offset.Y,
				rail.center.Z + offset.Z,
				h,
				ra,
				bu,
				st,
				ga
			)
		)
	end
end
local bad = r.holes + r.raised + r.buried + J.steps + J.gaps
print(if bad == 0 then "OK" else string.format("DÉFAUTS : %d", bad))
process.exit(if bad == 0 then 0 else 1)
