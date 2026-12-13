-- Enregistreur des circuits des bots (#696), côté serveur, actif uniquement dans Studio : reçoit le run noté par le
-- client (src/client/debug/CircuitRecorder, remote CircuitRecord), le rogne et le vérifie (CircuitRules), le rattache au
-- plan des bots de la map jouée (départ sur une case gardée, ou sur l'arrivée d'un circuit déjà accepté ; arrivée sur
-- une case du plan), puis range l'entrée prête à recopier dans ServerStorage.BotCircuitRecords.<Map> (une StringValue
-- par circuit, plus `_tous` qui les cumule) et répond au client (accepté, ou refusé avec la raison). Rien n'est écrit
-- dans src/ : on recopie les entrées dans src/server/bots/circuits/<Map>.luau (docs/bots.md, « Circuits enregistrés »).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local BotConfig = require(ReplicatedStorage.Shared.BotConfig)
local CircuitRules = require(ReplicatedStorage.Shared.CircuitRules)
local MapSelection = require(ReplicatedStorage.Shared.MapSelection)
local RampRules = require(ReplicatedStorage.Shared.RampRules)
local NavBuilder = require(script.Parent.NavBuilder)
local NavPlan = require(script.Parent.NavPlan)

local REMOTE_NAME = "CircuitRecord"
local FOLDER_NAME = "BotCircuitRecords"
local ALL_NAME = "_tous"

local CircuitRecorder = {}

-- Par map : arrivées des circuits acceptés dans la session (départs permis en plus des cases gardées), noms pris
local startable: { [string]: { [number]: boolean } } = {}
local taken: { [string]: { [string]: boolean } } = {}

-- Cette méthode permet de ranger le texte d'un circuit accepté dans ServerStorage lorsqu'il est accepté (lu par le MCP
-- pendant le playtest), et de le cumuler dans `_tous`.
local function store(mapName: string, name: string, text: string)
	local root = ServerStorage:FindFirstChild(FOLDER_NAME)
	if not root then
		root = Instance.new("Folder")
		root.Name = FOLDER_NAME
		root.Parent = ServerStorage
	end
	local folder = root:FindFirstChild(mapName)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = mapName
		folder.Parent = root
	end
	local value = Instance.new("StringValue")
	value.Name = name
	value.Value = text
	value.Parent = folder
	local all = folder:FindFirstChild(ALL_NAME) :: StringValue?
	if not all then
		local created = Instance.new("StringValue")
		created.Name = ALL_NAME
		created.Parent = folder
		all = created
	end
	local target = all :: StringValue
	target.Value = if target.Value == "" then text else target.Value .. "\n" .. text
end

-- Cette méthode permet de donner un nom libre pour un circuit lorsqu'un run est accepté : le nom demandé, sinon suivi
-- de -2, -3… (déjà pris dans la session ou dans les données de la map).
local function freeName(mapName: string, wanted: string): string
	local names = taken[mapName]
	if not names then
		names = {}
		for _, entry in NavBuilder.circuitEntries(mapName) do
			names[entry.name] = true
		end
		taken[mapName] = names
	end
	local name, n = wanted, 1
	while names[name] do
		n += 1
		name = wanted .. "-" .. n
	end
	names[name] = true
	return name
end

-- Cette méthode permet de savoir si un run peut partir d'une case lorsqu'il est vérifié : case gardée du plan, arrivée
-- d'un circuit des données de la map, ou arrivée d'un circuit accepté dans la session.
local function canStartAt(plan: NavPlan.Plan, id: number): boolean
	if plan.keep[id] then
		return true
	end
	local extra = startable[plan.mapName]
	if extra and extra[id] then
		return true
	end
	for _, traj in plan.rampPaths do
		if traj.circuit and traj.exit == id then
			return true
		end
	end
	return false
end

-- Cette méthode permet de vérifier un run reçu du client et de le ranger s'il est accepté ; renvoie (accepté, message
-- pour le bandeau).
local function judge(wanted: string, coords: { number }, statesText: string): (boolean, string)
	local map = MapSelection.current()
	local plan = NavPlan.get()
	if not map or not plan or plan.mapName ~= map.Name then
		return false, "REFUSÉ : plan des bots de cette map pas encore prêt, réessayer dans quelques secondes"
	end
	local samples: { CircuitRules.Sample } = {}
	for i = 1, #statesText do
		local x, y, z = coords[3 * i - 2], coords[3 * i - 1], coords[3 * i]
		local state = tonumber(string.sub(statesText, i, i))
		if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" or not state then
			return false, "REFUSÉ : run illisible"
		end
		samples[i] = { foot = Vector3.new(x, y, z), state = state }
	end
	local dt = CircuitRules.TICK
	samples = CircuitRules.trim(samples, dt)
	local ok, why = CircuitRules.check(samples, dt)
	if not ok then
		return false, "REFUSÉ : " .. (why :: string)
	end
	local from, to = samples[1].foot, samples[#samples].foot
	local radius = BotConfig.CIRCUIT_END_RADIUS
	local fromCells = NavPlan.cellsNear(plan, from, radius)
	local entry = CircuitRules.pickEnd(from, fromCells, function(id)
		return canStartAt(plan, id)
	end)
	if not entry then
		if CircuitRules.pickEnd(from, fromCells) then
			return false,
				"REFUSÉ : départ sur une plateforme que les bots ne rejoignent pas encore (enregistrer d'abord un circuit qui y mène)"
		end
		return false, "REFUSÉ : pas de sol du plan sous le départ (partir du milieu d'une plateforme)"
	end
	local exit = CircuitRules.pickEnd(to, NavPlan.cellsNear(plan, to, radius))
	if not exit then
		return false, "REFUSÉ : pas de sol du plan sous l'arrivée (s'arrêter au milieu d'une plateforme)"
	end
	if exit == entry then
		return false, "REFUSÉ : arrivée au point de départ"
	end
	local name = freeName(plan.mapName, wanted)
	local extra = startable[plan.mapName] or {}
	extra[exit] = true
	startable[plan.mapName] = extra
	local text = CircuitRules.entryText(name, CircuitRules.encode(samples, NavBuilder.mapOrigin(map)))
	store(plan.mapName, name, text)
	local duration = (#samples - 1) * dt
	local peak = CircuitRules.peakSpeed(samples, dt)
	local surfTicks = 0
	for _, s in samples do
		if s.state == RampRules.SURF then
			surfTicks += 1
		end
	end
	local arrival = if plan.keep[exit] then "arrivée déjà joignable" else "nouvelle plateforme"
	print(
		string.format(
			"[CircuitRecorder] ACCEPTÉ %s (%s) : %s → %s, %.1f s (surf %.1f s), %.0f studs/s au plus, %s ; rangé dans ServerStorage.%s.%s.%s",
			name,
			plan.mapName,
			tostring(plan.graph.positions[entry]),
			tostring(plan.graph.positions[exit]),
			duration,
			surfTicks * dt,
			peak,
			arrival,
			FOLDER_NAME,
			plan.mapName,
			name
		)
	)
	return true, string.format("ACCEPTÉ %s : %.1f s, %.0f studs/s au plus, %s", name, duration, peak, arrival)
end

-- Cette méthode permet de brancher l'enregistreur lorsque le serveur démarre ; ne fait rien hors Studio.
function CircuitRecorder.init()
	if not RunService:IsStudio() then
		return
	end
	local remote = Instance.new("RemoteEvent")
	remote.Name = REMOTE_NAME
	remote.OnServerEvent:Connect(function(player: Player, name: any, coords: any, statesText: any)
		if type(name) ~= "string" or type(coords) ~= "table" or type(statesText) ~= "string" then
			return
		end
		local ok, accepted, message = pcall(judge, string.sub(name, 1, 40), coords, statesText)
		if not ok then
			accepted, message = false, "REFUSÉ : erreur " .. tostring(accepted)
		end
		if not accepted then
			print("[CircuitRecorder] " .. message)
		end
		if player.Parent == Players then
			remote:FireClient(player, accepted, message)
		end
	end)
	remote.Parent = ReplicatedStorage
end

return CircuitRecorder
