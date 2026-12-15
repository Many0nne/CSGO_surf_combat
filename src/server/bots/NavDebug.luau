-- Affichage de debug du plan de navigation (#140), Studio uniquement : attribut Workspace DebugNav.
-- - true : points de passage (couleur et étiquette = note, type), arêtes entre points (gris marche, bleu descente,
--   orange saut, vert échelle, violet rampe de surf : trajet simulé, #142), chemin restant de chaque bot (jaune), état et destination au-dessus de chaque bot,
--   trait rouge vers sa cible en combat (#141) ;
-- - "cases" : en plus, chaque case du plan (vert : gardée, rouge : écartée, hors de la composante principale).
-- Tout est posé dans Workspace.NavDebug, créé par le serveur (visible par tous les clients du playtest). Bilan des
-- bots dans la console toutes les 30 s ([Nav] bilan), arêtes ratées en warn au fil de l'eau.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local BotConfig = require(ReplicatedStorage.Shared.BotConfig)
local NavRules = require(ReplicatedStorage.Shared.NavRules)
local BotBrain = require(script.Parent.BotBrain)
local BotNavigator = require(script.Parent.BotNavigator)
local NavBuilder = require(script.Parent.NavBuilder)
local NavPlan = require(script.Parent.NavPlan)

local NavDebug = {}

local KIND_COLORS = {
	[NavRules.WALK] = Color3.fromRGB(200, 200, 200),
	[NavRules.DROP] = Color3.fromRGB(70, 140, 255),
	[NavRules.JUMP] = Color3.fromRGB(255, 150, 40),
	[NavRules.LADDER] = Color3.fromRGB(60, 220, 90),
	[NavRules.RAMP] = Color3.fromRGB(190, 80, 255),
}
local CIRCUIT_COLOR = Color3.fromRGB(40, 220, 255) -- circuit enregistré (#696), cyan
local PATH_COLOR = Color3.fromRGB(255, 230, 40)
local TARGET_COLOR = Color3.fromRGB(255, 40, 40)
local STATE_COLORS = {
	chercher = Color3.fromRGB(230, 230, 230),
	enqueter = Color3.fromRGB(255, 200, 60),
	combattre = Color3.fromRGB(255, 70, 70),
	replacer = Color3.fromRGB(90, 170, 255),
}

-- Bot vu par l'affichage : suivi de chemin, comportement (nil avant le plan), racine
export type Entry = { navigator: any, brain: any, root: BasePart }
local LIFT = Vector3.new(0, 0.6, 0)

local root: Folder? = nil
local pathsFolder: Folder? = nil

-- Cette méthode permet de créer une pièce de debug sans collision ni requête lorsqu'on dessine le plan.
local function debugPart(parent: Instance, size: Vector3, cf: CFrame, color: Color3, shape: Enum.PartType?): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Shape = shape or Enum.PartType.Block
	part.Size = size
	part.CFrame = cf
	part.Color = color
	part.Parent = parent
	return part
end

-- Cette méthode permet de tracer un segment entre deux points lorsqu'on dessine une arête ou un chemin.
local function segment(parent: Instance, a: Vector3, b: Vector3, color: Color3, width: number)
	local length = (b - a).Magnitude
	if length < 1e-3 then
		return
	end
	debugPart(parent, Vector3.new(width, width, length), CFrame.lookAt((a + b) / 2, b), color)
end

-- Cette méthode permet de dessiner le plan (points, arêtes, cases si demandé) lorsque l'attribut est activé.
local function drawPlan(plan: NavPlan.Plan, withCells: boolean)
	local folder = Instance.new("Folder")
	folder.Name = "NavDebug"
	folder.Archivable = false

	local maxScore = 1e-6
	for _, wp in plan.waypoints do
		maxScore = math.max(maxScore, wp.score)
	end
	local points = Instance.new("Folder")
	points.Name = "Points"
	points.Parent = folder
	for i, wp in plan.waypoints do
		local t = math.clamp(wp.score / maxScore, 0, 1)
		local color = Color3.fromRGB(255, 60, 60):Lerp(Color3.fromRGB(60, 255, 60), t)
		local ball = debugPart(points, Vector3.one * 1.6, CFrame.new(wp.position + LIFT), color, Enum.PartType.Ball)
		ball.Name = "P" .. i
		ball:SetAttribute("Kind", wp.kind)
		ball:SetAttribute("Score", wp.score)
		ball:SetAttribute("View", wp.view)
		ball:SetAttribute("Cover", wp.cover)
		local gui = Instance.new("BillboardGui")
		gui.Size = UDim2.fromOffset(110, 22)
		gui.StudsOffset = Vector3.new(0, 1.6, 0)
		gui.MaxDistance = 140
		gui.AlwaysOnTop = true
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.TextColor3 = color
		label.TextStrokeTransparency = 0.3
		label.TextScaled = true
		label.Text = string.format("%d %s %.2f", i, wp.kind, wp.score)
		label.Parent = gui
		gui.Parent = ball
	end

	local edges = Instance.new("Folder")
	edges.Name = "Edges"
	edges.Parent = folder
	for a, targets in plan.waypointEdges do
		for b, kind in targets do
			local pa, pb = plan.waypoints[a].position + LIFT, plan.waypoints[b].position + LIFT
			-- Arête dans les deux sens : un seul trait ; à sens unique : trait plus fin, côté départ
			local back = plan.waypointEdges[b] and plan.waypointEdges[b][a]
			if not back or a < b then
				segment(edges, pa, if back then pb else pa:Lerp(pb, 0.85), KIND_COLORS[kind], if back then 0.3 else 0.2)
			end
		end
	end
	-- Rampes (#142) et circuits (#696, cyan) : trajet de chaque arête, un trait tous les 4 ticks, boule à l'entrée
	for _, traj in plan.rampPaths do
		local trail = traj.points
		local color = if traj.circuit then CIRCUIT_COLOR else KIND_COLORS[NavRules.RAMP]
		for i = 5, #trail, 4 do
			segment(edges, trail[i - 4] + LIFT, trail[i] + LIFT, color, 0.35)
		end
		debugPart(edges, Vector3.one * 2, CFrame.new(trail[1] + LIFT), color, Enum.PartType.Ball)
	end

	if withCells then
		local cells = Instance.new("Folder")
		cells.Name = "Cells"
		cells.Parent = folder
		for id, pos in plan.graph.positions do
			-- orange : zone à éviter (NavAvoid, #595), gardée mais sans point de passage
			local color = if plan.avoid[id]
				then Color3.fromRGB(255, 150, 30)
				elseif plan.keep[id] then Color3.fromRGB(60, 200, 90)
				else Color3.fromRGB(230, 50, 50)
			debugPart(cells, Vector3.new(0.6, 0.15, 0.6), CFrame.new(pos + Vector3.new(0, 0.1, 0)), color)
		end
	end

	local paths = Instance.new("Folder")
	paths.Name = "Paths"
	paths.Parent = folder
	pathsFolder = paths
	folder.Parent = workspace
	root = folder
end

-- Cette méthode permet de retirer l'affichage lorsque l'attribut est désactivé.
local function clear()
	if root then
		root:Destroy()
	end
	root, pathsFolder = nil, nil
end

-- Cette méthode permet d'écrire l'état d'un bot au-dessus de lui lorsque l'affichage est redessiné (état, destination,
-- cible), avec un trait vers sa cible en combat.
local function drawBrain(parent: Instance, entry: Entry)
	local brain = entry.brain
	if not brain then
		return
	end
	local color = STATE_COLORS[brain.state] or Color3.new(1, 1, 1)
	local anchor = debugPart(parent, Vector3.one * 0.2, entry.root.CFrame, color, Enum.PartType.Ball)
	anchor.Transparency = 1
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(180, 22)
	gui.StudsOffset = Vector3.new(0, 4.5, 0)
	gui.AlwaysOnTop = true
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.3
	label.TextScaled = true
	label.Text = brain:describe()
	label.Parent = gui
	gui.Parent = anchor
	if brain.state == "combattre" and brain.targetPos then
		segment(parent, entry.root.Position, brain.targetPos, TARGET_COLOR, 0.15)
	end
end

-- Export du plan (#696) : texte par plan, rendu par pages
local EXPORT_PAGE = 60000
local exportCache: { [any]: string } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet d'écrire le plan réduit d'une map lorsqu'on l'exporte pour rattacher des circuits hors Studio
-- (#696) : en-tête (map, origine des circuits, composante gardée), cases, arêtes entre composantes.
local function exportPlan(plan: NavPlan.Plan): string
	local graph = plan.graph
	local comp, comps = NavRules.components(graph)
	local keptComp = 0
	for id in plan.keep do
		keptComp = comp[id]
		break
	end
	local maps = workspace:FindFirstChild("Maps")
	local map = maps and maps:FindFirstChild(plan.mapName)
	local origin = if map then NavBuilder.mapOrigin(map) else Vector3.zero
	local lines = {
		string.format(
			"plan %s cells %d comps %d kept %d origin %.3f %.3f %.3f",
			plan.mapName,
			#graph.positions,
			comps,
			keptComp,
			origin.X,
			origin.Y,
			origin.Z
		),
	}
	for id, p in graph.positions do
		table.insert(
			lines,
			string.format("c %.2f %.2f %.2f %d %d", p.X, p.Y, p.Z, comp[id], if plan.keep[id] then 1 else 0)
		)
	end
	local seen: { [number]: boolean } = {}
	for a, targets in graph.out do
		for _, b in targets do
			local ca, cb = comp[a], comp[b]
			local key = ca * 1e6 + cb
			if ca ~= cb and not seen[key] then
				seen[key] = true
				table.insert(lines, string.format("e %d %d", ca, cb))
			end
		end
	end
	return table.concat(lines, "\n") .. "\nend\n"
end

-- Cette méthode permet de démarrer l'affichage de debug lorsque le serveur démarre en Studio ; navigators liste
-- les bots en jeu (chemins et états redessinés 4 fois par seconde).
function NavDebug.init(navigators: () -> { Entry })
	if not RunService:IsStudio() then
		return
	end
	-- Studio : questions au plan des bots joué depuis le MCP (un require depuis le MCP charge une autre instance des
	-- modules, au plan vide, et son _G n'est pas celui du jeu) : ServerStorage.NavDebugQuery:Invoke("rampes") liste
	-- les arêtes de rampe et leur coût, :Invoke("chemin", depuis, vers) le chemin d'un point à l'autre (types d'arêtes),
	-- :Invoke("plateformes") les plateformes écartées du plan (circuits à enregistrer, #696)
	local query = Instance.new("BindableFunction")
	query.Name = "NavDebugQuery"
	query.OnInvoke = function(command: string, from: any, to: any): any
		local plan = NavPlan.get()
		if not plan then
			return "plan pas prêt"
		end
		local graph = plan.graph
		local lines = {}
		if command == "rampes" then
			for key, cost in graph.rampCost or {} do
				local traj = plan.rampPaths[key]
				local a, b = traj and traj.entry, traj and traj.exit
				table.insert(
					lines,
					string.format(
						"%s → %s : coût %.0f, %.1f s",
						tostring(a and graph.positions[a]),
						tostring(b and graph.positions[b]),
						cost,
						traj and traj.duration or -1
					)
				)
			end
		elseif command == "export" then
			-- Plan réduit pour rattacher des circuits hors Studio (#696, tools/bots/matchrec_circuits.luau) : une ligne par
			-- case (sol, composante fortement connexe, gardée), puis les arêtes entre composantes. Texte calculé une fois,
			-- rendu par pages de EXPORT_PAGE caractères : :Invoke("export", n) pour la page n (1 d'abord), "" après la fin.
			local text = exportCache[plan]
			if not text then
				text = exportPlan(plan)
				exportCache[plan] = text
			end
			-- :Invoke("export", port) avec un port : tout le texte part en POST vers http://localhost:<port>/ (outil local
			-- tools/bots/plan_receive.luau ; le MCP n'a pas le droit au HTTP, ce script si)
			local port = tonumber(from)
			if to == "envoyer" and port then
				local http = game:GetService("HttpService")
				local url = string.format("http://localhost:%d/", port)
				for page = 1, math.ceil(#text / EXPORT_PAGE) do
					http:PostAsync(
						url .. "part",
						string.sub(text, (page - 1) * EXPORT_PAGE + 1, page * EXPORT_PAGE),
						Enum.HttpContentType.TextPlain
					)
				end
				http:PostAsync(url .. "end", "", Enum.HttpContentType.TextPlain)
				return string.format("%d caractères envoyés", #text)
			end
			local page = port or 1
			return string.sub(text, (page - 1) * EXPORT_PAGE + 1, page * EXPORT_PAGE)
		elseif command == "plateformes" then
			-- Groupes de cases non gardées d'au moins 20 cases (~320 studs²), coordonnées du monde
			for i, island in NavRules.islands(graph, plan.keep, 20) do
				table.insert(
					lines,
					string.format(
						"%d : %d cases, centre (%.0f, %.0f, %.0f), Y %.0f à %.0f, joignable depuis les cases gardées : %s, en revient : %s",
						i,
						island.cells,
						island.center.X,
						island.center.Y,
						island.center.Z,
						island.minY,
						island.maxY,
						if island.fromKept then "oui" else "non",
						if island.toKept then "oui" else "non"
					)
				)
			end
		elseif command == "chemin" and from and to then
			local start = NavPlan.nearestCell(plan, from, BotConfig.NAV_NEAREST_RADIUS)
			local goal = NavPlan.nearestCell(plan, to, BotConfig.NAV_NEAREST_RADIUS)
			if not start or not goal then
				return "case introuvable"
			end
			local found = NavRules.findPath(graph, start, goal, nil, BotConfig.NAV_PATH_WEIGHT)
			local path = if found then NavRules.spliceRamps(graph, found) else nil
			for i = 2, #(path or {}) do
				local prev, cell = (path :: { number })[i - 1], (path :: { number })[i]
				local k = table.find(graph.out[prev], cell)
				local kind = if k then graph.outKind[prev][k] else 0
				if kind ~= NavRules.WALK then
					table.insert(lines, string.format("%d : type %d → %s", i, kind, tostring(graph.positions[cell])))
				end
			end
			table.insert(lines, string.format("%d cases", #(path or {})))
		end
		return table.concat(lines, "\n")
	end
	query.Parent = game:GetService("ServerStorage")
	local wanted: any = nil
	local function refresh()
		wanted = workspace:GetAttribute(BotConfig.DEBUG_NAV_ATTRIBUTE)
		clear()
	end
	workspace:GetAttributeChangedSignal(BotConfig.DEBUG_NAV_ATTRIBUTE):Connect(refresh)
	refresh()

	task.spawn(function()
		local nextReport = os.clock() + 30
		while true do
			task.wait(0.25)
			if os.clock() >= nextReport and #navigators() > 0 then
				nextReport = os.clock() + 30
				print(
					string.format(
						"[Nav] bilan : %d destinations atteintes, %d arêtes ratées ; franchies : %d descentes, %d sauts, %d échelles, %d rampes ; bhop : %d séries, %d sauts, %.0f studs/s au plus",
						BotNavigator.stats.reached,
						BotNavigator.stats.banned,
						BotNavigator.stats.passed[NavRules.DROP],
						BotNavigator.stats.passed[NavRules.JUMP],
						BotNavigator.stats.passed[NavRules.LADDER],
						BotNavigator.stats.passed[NavRules.RAMP],
						BotNavigator.stats.bhopRuns,
						BotNavigator.stats.bhopJumps,
						BotNavigator.stats.bhopTopSpeed
					)
				)
				local taken = {}
				for name, count in BotNavigator.stats.circuits do
					table.insert(taken, string.format("%s %d", name, count))
				end
				if #taken > 0 then
					table.sort(taken)
					print("[Nav] circuits empruntés : " .. table.concat(taken, ", "))
				end
				if BotNavigator.stats.rideDeaths > 0 then
					print(
						string.format(
							"[Nav] morts pendant un trajet rejoué ou juste après : %d, dont %d chutes",
							BotNavigator.stats.rideDeaths,
							BotNavigator.stats.rideFalls
						)
					)
				end
				local b = BotBrain.stats
				print(
					string.format(
						"[Bots] bilan : %d combats, %d tirs (%d touches, %d kills), %d coups de couteau, %d visées retenues par le délai de grâce, %d tirs entendus, %d enquêtes, %d replis, %d angles tenus, %d destinations biaisées vers un humain",
						b.combats,
						b.shots,
						b.hits,
						b.kills,
						b.stabs,
						b.graceHolds,
						b.heard,
						b.investigations,
						b.replacements,
						b.holds,
						b.biased
					)
				)
			end
			local plan = NavPlan.get()
			if wanted and wanted ~= false and plan then
				if not root then
					drawPlan(plan, wanted == "cases")
				end
				local paths = pathsFolder :: Folder
				paths:ClearAllChildren()
				for _, entry in navigators() do
					drawBrain(paths, entry)
					local path = entry.navigator:remainingPath()
					if path then
						for i = 2, #path do
							segment(paths, path[i - 1] + LIFT * 2, path[i] + LIFT * 2, PATH_COLOR, 0.4)
						end
					end
				end
			end
		end
	end)
end

return NavDebug
