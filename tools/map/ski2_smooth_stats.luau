--!nocheck
-- ski2_smooth_stats.luau
-- Cette commande permet de lister les plis des rails de Ski2 (creux arrondis par Ski2Smooth, crêtes laissées) lorsqu'on
-- règle l'adoucissement : `lune run tools/map/ski2_smooth_stats.luau [--plis] [--bouts] [--pli x y z] [--lua fichier]`
-- (--plis : un pli par ligne ; --bouts : bouts de creux sans plan de bout ; --pli : détail du creux le plus proche d'un
-- point du relevé ; --lua : table des creux pour la sonde Probe.joints de ski2_probe.luau).
local process = require("@lune/process")
local Ski2Brushes = require("./Ski2Brushes")
local Ski2Smooth = require("./Ski2Smooth")

local detail = table.find(process.args, "--plis") ~= nil
Ski2Brushes.SMOOTH = false
local data = Ski2Brushes.load()
local solids = Ski2Brushes.kept(data)
local t0 = os.clock()
local list, stats = Ski2Smooth.build(solids)
print(
	string.format(
		"%d solides, %d morceaux de surf à l'air, %d creux (%d arrondis, %d solides ajoutés), %d crêtes, %.1f s",
		#solids,
		stats.pieces,
		stats.valleys,
		stats.filled,
		#list,
		stats.ridges,
		os.clock() - t0
	)
)
for reason, n in stats.skipped do
	print(string.format("  creux laissés : %d (%s)", n, reason))
end
-- Cette méthode permet de compter des plis par tranche d'angle de 5°.
local function histogram(folds, kind)
	local hist, parts = {}, {}
	for _, f in folds do
		if f.kind == kind then
			local k = math.floor(f.theta / 5) * 5
			hist[k] = (hist[k] or 0) + 1
		end
	end
	for k = 0, 35, 5 do
		if hist[k] then
			table.insert(parts, string.format("%d-%d° : %d", k, k + 5, hist[k]))
		end
	end
	return table.concat(parts, ", ")
end
print("  creux par angle : " .. histogram(stats.joints, "valley"))
print("  crêtes par angle : " .. histogram(stats.folds, "ridge"))
local open, worst = 0, 0
for _, f in stats.joints do
	if f.detail then
		worst = math.max(worst, f.dev)
		open += f.detail.open
	end
end
print(
	string.format(
		"  écart maximal d'un arc à la surface d'origine : %.2f stud ; bouts de creux sans plan de bout : %d",
		worst,
		open
	)
)
-- Cette méthode permet d'écrire un pli sur une ligne (angle, longueur, milieu dans le repère du relevé, brushes).
local function line(f, label)
	local s = (f.lo + f.hi) / 2
	local ids = {}
	for _, info in f.infos do
		table.insert(ids, info.b.id)
	end
	table.sort(ids)
	local d = f.detail
	return string.format(
		"  %s %.1f° long %.1f en (%.0f, %.0f, %.0f) brushes %s%s",
		label,
		f.theta,
		f.hi - f.lo,
		f.base[1] + f.u[1] * s,
		f.base[2] + f.u[2] * s,
		f.base[3] + f.u[3] * s,
		table.concat(ids, ","),
		if d
			then string.format(
				" : %d pli(s), arc %.1f + %.1f, écart %.2f, fond %.1f, %d solides, plans de bout %d/%d",
				f.members,
				d.da,
				d.db,
				f.dev,
				d.depth,
				f.solids,
				d.capLo,
				d.capHi
			)
			elseif f.skipped then " : laissé (" .. f.skipped .. ")"
			else ""
	)
end
if table.find(process.args, "--bouts") then
	-- bouts de creux sans plan de bout : plans des solides voisins (diagnostic)
	for _, f in stats.joints do
		if f.detail then
			local c = f.detail.caps
			for _, side in
				{ { "bas", f.ends.lo, math.min(c[1], c[2]), -1 }, { "haut", f.ends.hi, math.min(c[3], c[4]), 1 } }
			do
				if side[3] == 0 then
					print(
						string.format(
							"    plans par côté (bas a, bas b, haut a, haut b) : %d %d %d %d",
							c[1],
							c[2],
							c[3],
							c[4]
						)
					)
					print(
						line(f, "creux")
							.. " : bout "
							.. side[1]
							.. string.format(" (%.1f, %.1f, %.1f)", side[2][1], side[2][2], side[2][3])
					)
					for _, c in Ski2Smooth.nearPlanes(f, side[2], stats.infos) do
						print(
							string.format(
								"      brush %d%s : plan à %.2f, sur le pli %.2f, hors face %.2f, n (%.2f, %.2f, %.2f)",
								c.id,
								if c.member then " (rail)" else "",
								c.dist,
								c.along * side[4],
								c.outside,
								c.n[1],
								c.n[2],
								c.n[3]
							)
						)
					end
				end
			end
		end
	end
end
local luaAt = table.find(process.args, "--lua")
if luaAt then
	-- creux arrondis de 20 studs ou plus, en table Luau à coller devant la sonde de surf (Probe.joints, ski2_probe.luau)
	local rows = {}
	-- Cette méthode permet d'écrire un triplet en Vector3.new(...).
	local function vec(a)
		return string.format("Vector3.new(%.3f, %.3f, %.3f)", a[1], a[2], a[3])
	end
	for _, f in stats.joints do
		if f.detail and f.mhi - f.mlo >= 20 then
			local s = (f.mlo + f.mhi) / 2
			local mid = { f.base[1] + f.u[1] * s, f.base[2] + f.u[2] * s, f.base[3] + f.u[3] * s }
			table.insert(
				rows,
				string.format(
					"	{ t = %.1f, at = %s, na = %s, nb = %s, wa = %s, wb = %s, da = %.1f, db = %.1f },",
					f.theta,
					vec(mid),
					vec(f.na),
					vec(f.nb),
					vec(f.wa),
					vec(f.wb),
					f.detail.da,
					f.detail.db
				)
			)
		end
	end
	require("@lune/fs").writeFile(process.args[luaAt + 1], "local JOINTS = {\n" .. table.concat(rows, "\n") .. "\n}\n")
	print(string.format("  %d creux écrits dans %s", #rows, process.args[luaAt + 1]))
end
local at = table.find(process.args, "--pli")
if at then
	-- creux le plus proche d'un point du relevé : brushes de chaque côté et plans de bout (diagnostic)
	local x, y, z = tonumber(process.args[at + 1]), tonumber(process.args[at + 2]), tonumber(process.args[at + 3])
	local best, bestD = nil, math.huge
	for _, f in stats.joints do
		local s = (f.lo + f.hi) / 2
		local d = (f.base[1] + f.u[1] * s - x) ^ 2 + (f.base[2] + f.u[2] * s - y) ^ 2 + (f.base[3] + f.u[3] * s - z) ^ 2
		if d < bestD and f.detail then
			best, bestD = f, d
		end
	end
	print(line(best, "creux"))
	print(
		string.format(
			"    na (%.2f, %.2f, %.2f), nb (%.2f, %.2f, %.2f), u (%.2f, %.2f, %.2f)",
			best.na[1],
			best.na[2],
			best.na[3],
			best.nb[1],
			best.nb[2],
			best.nb[3],
			best.u[1],
			best.u[2],
			best.u[3]
		)
	)
	for _, name in { "sideA", "sideB" } do
		local ids = {}
		for info in best[name] do
			table.insert(ids, info.b.id)
		end
		table.sort(ids)
		print("    " .. name .. " : " .. table.concat(ids, ","))
	end
	for _, e in { "lo", "hi" } do
		local p = best.ends[e]
		print(string.format("    bout %s (%.1f, %.1f, %.1f)", e, p[1], p[2], p[3]))
		for _, name in { "a", "b" } do
			for _, pl in best.capsBySide[e][name] do
				print(
					string.format(
						"      côté %s : brush %d, n (%.2f, %.2f, %.2f)",
						name,
						pl.id,
						pl.n[1],
						pl.n[2],
						pl.n[3]
					)
				)
			end
		end
	end
end
if detail then
	for _, f in stats.joints do
		print(line(f, "creux"))
	end
	for _, f in stats.folds do
		if f.kind == "ridge" then
			print(line(f, "crête"))
		end
	end
end
