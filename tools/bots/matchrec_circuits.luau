-- Tire les circuits des bots (#696) de parties enregistrées par F8 (#582) : lit le plan réduit de la map exporté de
-- Studio et les journaux Roblox, découpe la piste du joueur en circuits (tools/bots/MatchCircuits), les vérifie
-- (CircuitRules), les enchaîne depuis les plateformes que les bots atteignent et écrit le fichier de données de la map.
-- Usage, depuis la racine du worktree :
--   lune run tools/bots/matchrec_circuits.luau <plan.txt> <sortie.luau> <journal> [<journal> …]
-- <plan.txt> : export du plan (Studio, playtest sur la map : ServerStorage.NavDebugQuery:Invoke("export", <port>,
-- "envoyer") avec tools/bots/plan_receive.luau qui écoute sur ce port) ; <sortie.luau> : ex.
-- src/server/bots/circuits/Ski2.luau (remplacé) ; journaux : un journal Roblox ou une copie de la console par partie.
-- Le bilan (candidats, écartés et raisons, circuits gardés, composantes gardées avant/après, plateformes encore sans
-- aller ou sans retour) est écrit dans la console. Procédure : docs/bots.md, « Circuits enregistrés ».
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3

local Loader = require("../../tests/lib/Loader")

local loader = Loader.new()
local Records = loader:require("src/shared/MatchRecordRules")
local CircuitRules = loader:require("src/shared/CircuitRules")
local BotConfig = loader:require("src/shared/BotConfig")
local MatchCircuits = loader:require("tools/bots/MatchCircuits")

local planPath, outPath = process.args[1], process.args[2]
local logs = table.move(process.args, 3, #process.args, 1, {})
if not planPath or not outPath or #logs == 0 then
	print("usage : lune run tools/bots/matchrec_circuits.luau <plan.txt> <sortie.luau> <journal> [<journal> …]")
	process.exit(1)
end

local plan = MatchCircuits.parsePlan(fs.readFile(planPath))
local dt = CircuitRules.TICK
print(
	string.format(
		"plan : %d cases, %d composantes, gardée %d, origine %s",
		#plan.positions,
		plan.comps,
		plan.keptComp,
		tostring(plan.origin)
	)
)

-- Taille, centre et hauteurs de chaque composante (bilan)
local compSize, compSum, compMinY, compMaxY = {}, {}, {}, {}
for id, p in plan.positions do
	local c = plan.comp[id]
	compSize[c] = (compSize[c] or 0) + 1
	compSum[c] = (compSum[c] or Vector3.zero) + p
	compMinY[c] = math.min(compMinY[c] or math.huge, p.Y)
	compMaxY[c] = math.max(compMaxY[c] or -math.huge, p.Y)
end
-- Cette méthode permet de décrire une composante en une ligne lorsqu'on écrit le bilan.
local function describe(c: number): string
	local center = compSum[c] / compSize[c]
	return string.format(
		"%d cases, centre (%.0f, %.0f, %.0f), Y %.0f à %.0f",
		compSize[c],
		center.X,
		center.Y,
		center.Z,
		compMinY[c],
		compMaxY[c]
	)
end

-- Cette méthode permet de lister les cases du plan proches d'un point lorsqu'on rattache un bout de circuit comme le
-- fera NavBuilder (CircuitRules.pickEnd).
local function cellsNear(point: Vector3, radius: number): { CircuitRules.Candidate }
	local found = {}
	local span = math.ceil(radius / 4)
	local cx, cz = math.floor(point.X / 4), math.floor(point.Z / 4)
	for dx = -span, span do
		for dz = -span, span do
			local list = plan.columns[(cx + dx) * 100000 + cz + dz]
			if list then
				for _, id in list do
					local p = plan.positions[id]
					if Vector3.new(p.X - point.X, 0, p.Z - point.Z).Magnitude <= radius then
						table.insert(found, { id = id, position = p })
					end
				end
			end
		end
	end
	return found
end

local all: { any } = {}
local refusedCheck: { [string]: number } = {}
local starts: { [number]: boolean } = { [plan.keptComp] = true }
local totalCandidates = 0
for _, path in logs do
	local tag = string.match(path, "(%d%d)%-(%d%d)%.log$")
	local day, month = string.match(path, "%-(%d%d)%-(%d%d)%.log$")
	local label = if day then "p" .. month .. day else "p" .. tostring(tag)
	local found = Records.fromLog((string.gsub(fs.readFile(path), "\r", "")))
	for _, chunks in found do
		local seqs = {}
		for seq in chunks do
			table.insert(seqs, seq)
		end
		table.sort(seqs)
		local match = Records.newMatch()
		for _, seq in seqs do
			local chunk = Records.readChunk(serde.decode("json", chunks[seq]))
			if chunk then
				Records.addChunk(match, chunk)
			end
		end
		Records.finish(match)
		local pov = match.pov
		local deaths = {}
		for _, e in match.events do
			if e.k == Records.Event.DEATH and e.id == match.me then
				table.insert(deaths, e.t)
			end
		end
		local roots = {}
		for i = 1, #pov.t do
			roots[i] = Vector3.new(pov.cols[1][i], pov.cols[2][i], pov.cols[3][i])
		end
		local rootHeight = MatchCircuits.rootHeight(plan, roots) or 4.72
		local stretches = MatchCircuits.stretches(pov.t, pov.cols[1], pov.cols[2], pov.cols[3], rootHeight, dt, deaths)
		print(
			string.format(
				"%s (%s, map %s) : %.0f s, %d relevés, %d morts, hauteur racine-pieds %.2f, %d tronçons continus",
				label,
				tostring(match.meta.date),
				tostring(match.meta.map),
				match.duration,
				#pov.t,
				#deaths,
				rootHeight,
				#stretches
			)
		)
		for _, stretch in stretches do
			local list = MatchCircuits.candidates(plan, stretch, dt)
			-- Apparition : la première case touchée juste après le début d'un tronçon (réapparition, début de partie)
			for i = 1, math.min(#stretch.feet, math.floor(0.5 / dt)) do
				local cell = MatchCircuits.cellUnder(plan, stretch.feet[i])
				if cell then
					starts[plan.comp[cell]] = true
					break
				end
			end
			for _, c in list do
				totalCandidates += 1
				local samples = {}
				for i = c.from, c.to do
					table.insert(samples, { foot = stretch.feet[i], state = stretch.states[i] })
				end
				samples = CircuitRules.trim(samples, dt)
				local ok, why = CircuitRules.check(samples, dt)
				-- Bouts rattachés comme le fera NavBuilder (case la plus proche à portée)
				local first, last = samples[1].foot, samples[#samples].foot
				local entry = CircuitRules.pickEnd(first, cellsNear(first, BotConfig.CIRCUIT_END_RADIUS))
				local exit = CircuitRules.pickEnd(last, cellsNear(last, BotConfig.CIRCUIT_END_RADIUS))
				if ok and not (entry and exit) then
					ok, why = false, "bout sans case du plan"
				end
				if ok and plan.comp[entry :: number] == plan.comp[exit :: number] then
					ok, why = false, "départ et arrivée sur la même plateforme"
				end
				if ok then
					c.fromComp, c.toComp = plan.comp[entry :: number], plan.comp[exit :: number]
					c.entry, c.exit = entry :: number, exit :: number
					c.samples = samples
					c.label = label
					c.from, c.to = 1, #samples
					table.insert(all, c)
				else
					local reason = string.gsub(why :: string, "%(.*", "")
					refusedCheck[reason] = (refusedCheck[reason] or 0) + 1
				end
			end
		end
	end
end

local keptBefore = MatchCircuits.keptComps(plan, {}, compSize)
local kept, refused = MatchCircuits.select(plan, all, starts)
local extra = {}
for _, c in kept do
	table.insert(extra, { c.fromComp, c.toComp })
end
local keptAfter = MatchCircuits.keptComps(plan, extra, compSize)

print(string.format("\n%d candidats ; écartés à la vérification :", totalCandidates))
for reason, n in refusedCheck do
	print(string.format("  %d : %s", n, reason))
end
local refusedReasons = {}
for _, r in refused do
	refusedReasons[r.reason] = (refusedReasons[r.reason] or 0) + 1
end
print(string.format("%d valides ; écartés à l'enchaînement :", #all))
for reason, n in refusedReasons do
	print(string.format("  %d : %s", n, reason))
end

-- Fichier de données
local entries = {}
local counter: { [string]: number } = {}
print(string.format("\n%d circuits gardés :", #kept))
for _, c in kept do
	counter[c.label] = (counter[c.label] or 0) + 1
	local name = string.format("%s-%02d", c.label, counter[c.label])
	local samples = c.samples
	local duration = (#samples - 1) * dt
	local peak = CircuitRules.peakSpeed(samples, dt)
	local a, b = plan.positions[c.entry], plan.positions[c.exit]
	local line = string.format(
		"%s : (%.0f, %.0f, %.0f) → (%.0f, %.0f, %.0f), %.1f s, %.0f studs/s au plus [composantes %d → %d]",
		name,
		a.X,
		a.Y,
		a.Z,
		b.X,
		b.Y,
		b.Z,
		duration,
		peak,
		c.fromComp,
		c.toComp
	)
	print("  " .. line)
	-- Même entrée que CircuitRules.entryText, indentée dans `circuits` (StyLua) ; la chaîne longue reste telle quelle
	table.insert(
		entries,
		string.format(
			'\t\t-- %s\n\t\t{\n\t\t\tname = "%s",\n\t\t\tdata = [[\n%s\n]],\n\t\t},',
			(string.gsub(line, " %[.*", "")),
			name,
			CircuitRules.encode(samples, plan.origin)
		)
	)
end
local header = {
	"-- Circuits enregistrés de Ski2 (#696) : runs d'un joueur rejoués par les bots (CircuitRules, docs/bots.md « Circuits",
	"-- enregistrés »). Écrit par tools/bots/matchrec_circuits.luau à partir de parties enregistrées par F8 ; une entrée",
	"-- par circuit : nom, puis points « x,y,z,état » (pieds par rapport au pivot de la map, 64 par seconde ; état 0 sol,",
	"-- 1 air, 2 surf). Les entrées de l'enregistreur F7 (ServerStorage.BotCircuitRecords) s'ajoutent telles quelles.",
	"return {",
	"\tversion = 1,",
	"\tcircuits = {",
}
fs.writeFile(outPath, table.concat(header, "\n") .. "\n" .. table.concat(entries, "\n") .. "\n\t},\n}\n")

-- Composantes gardées, avant et après
local function count(set: { [number]: boolean }): (number, number)
	local comps, cells = 0, 0
	for c in set do
		comps += 1
		cells += compSize[c] or 0
	end
	return comps, cells
end
local cb, nb = count(keptBefore)
local ca, na = count(keptAfter)
print(string.format("\ncases gardées : %d (%d composantes) avant, %d (%d composantes) après", nb, cb, na, ca))
local newly = {}
for c in keptAfter do
	if not keptBefore[c] and (compSize[c] or 0) >= 20 then
		table.insert(newly, c)
	end
end
table.sort(newly, function(x, y)
	return compSize[x] > compSize[y]
end)
print(string.format("plateformes (20 cases et plus) devenues gardées : %d", #newly))
for _, c in newly do
	print("  " .. describe(c))
end

local fromKept = MatchCircuits.reach(plan, keptAfter, extra)
local toKept = MatchCircuits.reach(plan, keptAfter, extra, true)
local remaining = {}
for c, size in compSize do
	if size >= 20 and not keptAfter[c] then
		table.insert(remaining, c)
	end
end
table.sort(remaining, function(x, y)
	return compSize[x] > compSize[y]
end)
print(string.format("plateformes (20 cases et plus) encore écartées : %d", #remaining))
for _, c in remaining do
	print(
		string.format(
			"  %s ; aller : %s ; retour : %s",
			describe(c),
			if fromKept[c] then "oui" else "non",
			if toKept[c] then "oui" else "non"
		)
	)
end
print("\nécrit : " .. outPath)
