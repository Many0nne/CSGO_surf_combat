-- Prison de la map jouée (#743, Ski2) : un personnage qui tombe (hauteur de mort, règle du vide : KillZone) y est
-- téléporté au lieu de mourir, sans mort ni point perdu. Boucle du serveur (PrisonRules.TICK) : occupants comptés par la
-- position serveur de leur racine (attribut Jailed sur le personnage, lu par le client et les gardes de tir), décompte,
-- ouverture des cinq faces (panneaux coupés, barreaux animés par chaque client d'après l'état publié), fermeture. Un
-- prisonnier ne tire ni ne frappe (blocksAttack, refus sans journal CheatLog). Une map sans prison garde la mort par
-- chute. Bots : sortie vers le toit de la salle d'apparition à l'ouverture (BotExit), replacés au sol s'ils sont encore
-- dedans à la fermeture.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local MapSelection = require(ReplicatedStorage.Shared.MapSelection)
local PrisonRules = require(ReplicatedStorage.Shared.PrisonRules)

local Participants = require(ServerScriptService.Server.Participants)
local SpawnPointRules = require(ServerScriptService.Server.SpawnPointRules)

local PrisonService = {}

export type Deps = {
	-- Téléport d'un joueur décidé par le serveur, sans violation (CharacterSync.teleport) : position de la racine
	teleportPlayer: (Player, Vector3) -> boolean,
	-- Téléport d'un bot (BotManager.teleport) : repère de la racine
	teleportBot: (Model, CFrame) -> boolean,
	-- Direction de marche imposée à un bot (nil : rendue à son chemin), pour sortir de la prison ouverte
	setBotExit: (Model, Vector3?) -> (),
	-- Bot replacé au sol comme à une apparition, s'il n'est pas sorti à temps
	releaseBot: (Model) -> (),
}

type Prison = {
	folder: Instance,
	cell: BasePart,
	arrivals: { BasePart },
	blockers: { BasePart },
	botExit: Vector3,
	machine: PrisonRules.Machine,
	countedAt: number?, -- heure serveur du décompte lancé (mesures en Studio)
	openedAt: number?,
}

local deps: Deps? = nil
local prison: Prison? = nil
-- Bots à qui une sortie est imposée (rendus à leur chemin une fois dehors)
local exiting: { [Model]: boolean } = {}
-- Dernier tir refusé journalisé par personnage (Studio : une ligne par seconde au plus)
local lastRefusalLog: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet d'écrire une ligne de mesure dans la console lorsque la prison change d'état, en Studio
-- seulement (décompte, ouverture, tir refusé : relevés de l'étape 2 de #743).
local function log(text: string)
	if RunService:IsStudio() then
		print("[Prison] " .. text)
	end
end

-- Cette méthode permet de couper ou rétablir les panneaux des faces qui s'ouvrent lorsque la prison s'ouvre ou se
-- referme (répliqué : le mouvement des clients les traverse ou s'y arrête).
local function setBlockers(p: Prison, open: boolean)
	for _, blocker in p.blockers do
		blocker.CanCollide = not open
		blocker.CanQuery = not open
	end
end

-- Cette méthode permet de publier l'état de la prison aux clients (attributs du dossier Prison) lorsqu'il change.
local function publish(p: Prison)
	local m = p.machine
	p.folder:SetAttribute(PrisonRules.STATE_ATTRIBUTE, m.state)
	p.folder:SetAttribute(PrisonRules.OPEN_AT_ATTRIBUTE, m.openAt)
	p.folder:SetAttribute(PrisonRules.CLOSE_AT_ATTRIBUTE, m.closeAt)
end

-- Cette méthode permet de lire la prison d'une map lorsqu'elle devient la map jouée ; nil si la map n'en a pas (ou si
-- elle est incomplète, signalé).
local function load(map: Instance): Prison?
	local folder = PrisonRules.find(map)
	if not folder then
		return nil
	end
	local cell = folder:FindFirstChild(PrisonRules.CELL)
	local arrivalFolder = folder:FindFirstChild(PrisonRules.ARRIVALS)
	local walls = folder:FindFirstChild(PrisonRules.WALLS)
	if not (cell and cell:IsA("BasePart")) or not arrivalFolder or not walls then
		warn("[Prison] prison de " .. map.Name .. " incomplète (Cell, Arrivals, Walls) : mort par chute gardée")
		return nil
	end
	local arrivals: { BasePart } = {}
	for _, a in arrivalFolder:GetChildren() do
		if a:IsA("BasePart") then
			table.insert(arrivals, a)
		end
	end
	local blockers: { BasePart } = {}
	for _, face in walls:GetChildren() do
		if face:GetAttribute(PrisonRules.OPENS) == true then
			local blocker = face:FindFirstChild(PrisonRules.BLOCKER)
			if blocker and blocker:IsA("BasePart") then
				table.insert(blockers, blocker)
			end
		end
	end
	if #arrivals == 0 then
		warn("[Prison] prison de " .. map.Name .. " sans point d'arrivée : mort par chute gardée")
		return nil
	end
	local exit = folder:GetAttribute(PrisonRules.BOT_EXIT)
	return {
		folder = folder,
		cell = cell,
		arrivals = arrivals,
		blockers = blockers,
		botExit = if typeof(exit) == "Vector3" and exit.Magnitude > 0 then exit.Unit else Vector3.new(0, 0, -1),
		machine = PrisonRules.new(),
	}
end

-- Cette méthode permet de rendre une prison quittée (changement de map) fermée et vide lorsqu'une autre map est jouée.
local function reset(p: Prison)
	p.machine = PrisonRules.new()
	setBlockers(p, false)
	publish(p)
	for char in exiting do
		if deps then
			deps.setBotExit(char, nil)
		end
	end
	table.clear(exiting)
end

-- Cette méthode permet de lire la racine d'un personnage vivant lorsqu'on le compte ou le téléporte ; nil s'il est mort.
local function aliveRoot(char: Model?): BasePart?
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if hum and hum.Health > 0 and root and root:IsA("BasePart") then
		return root
	end
	return nil
end

-- Cette méthode permet de savoir si la map jouée a une prison lorsqu'une chute est jugée.
function PrisonService.hasPrison(): boolean
	return prison ~= nil
end

-- Cette méthode permet d'envoyer en prison un personnage qui vient de tomber (KillZone) au lieu de le tuer ; renvoie
-- false sans prison (la chute tue alors) ou si le téléport échoue.
function PrisonService.jail(char: Model): boolean
	local p, d = prison, deps
	local root = aliveRoot(char)
	if not p or not d or not root then
		return false
	end
	local points: { Vector3 } = {}
	for _, a in p.arrivals do
		table.insert(points, a.Position)
	end
	local occupied: { Vector3 } = {}
	for _, participant in Participants.all() do
		local other = Participants.characterOf(participant)
		local otherRoot = other ~= char and aliveRoot(other)
		if otherRoot and other and other:GetAttribute(PrisonRules.JAILED_ATTRIBUTE) then
			table.insert(occupied, otherRoot.Position)
		end
	end
	local arrival = p.arrivals[PrisonRules.pickArrival(points, occupied) or 1]
	local rootPos = arrival.Position + Vector3.new(0, SpawnPointRules.ROOT_ABOVE_POINT, 0)
	local player = Players:GetPlayerFromCharacter(char)
	local ok = if player
		then d.teleportPlayer(player, rootPos)
		else d.teleportBot(char, CFrame.new(rootPos) * arrival.CFrame.Rotation)
	if not ok then
		return false
	end
	char:SetAttribute(PrisonRules.JAILED_ATTRIBUTE, true)
	log(string.format("%s en prison (chute), prison %s", char.Name, p.machine.state))
	return true
end

-- Cette méthode permet de savoir si un personnage est en prison lorsqu'il tire ou frappe (joueur ou bot) : vrai =
-- attaque refusée par l'appelant, sans journal anti-triche (ligne de mesure en Studio, une par seconde au plus).
function PrisonService.blocksAttack(char: Instance?): boolean
	if not char or char:GetAttribute(PrisonRules.JAILED_ATTRIBUTE) ~= true then
		return false
	end
	if RunService:IsStudio() and char:IsA("Model") then
		local now = os.clock()
		if now - (lastRefusalLog[char] or -math.huge) >= 1 then
			lastRefusalLog[char] = now
			log(char.Name .. " : tir refusé (en prison)")
		end
	end
	return true
end

-- Cette méthode permet de compter les prisonniers et d'avancer la prison lorsque la boucle passe : attribut Jailed
-- tenu à jour, événements du décompte appliqués (panneaux, état publié, sortie des bots).
local function tick()
	local p, d = prison, deps
	if not p or not d then
		return
	end
	local now = workspace:GetServerTimeNow()
	local cf, size = p.cell.CFrame, p.cell.Size
	local occupants = 0
	local botsInside: { Model } = {}
	for _, participant in Participants.all() do
		local char = Participants.characterOf(participant)
		local root = aliveRoot(char)
		local inside = root ~= nil and PrisonRules.inCell(cf, size, root.Position)
		if char and (char:GetAttribute(PrisonRules.JAILED_ATTRIBUTE) == true) ~= inside then
			char:SetAttribute(PrisonRules.JAILED_ATTRIBUTE, if inside then true else nil)
			if not inside and root then
				log(string.format("%s sorti de la prison (prison %s)", char.Name, p.machine.state))
			end
		end
		if inside and char then
			occupants += 1
			if participant.isBot then
				table.insert(botsInside, char)
			end
		elseif char and exiting[char] then
			-- Sorti (ou mort) : rendu à son chemin
			exiting[char] = nil
			d.setBotExit(char, nil)
		end
	end
	-- Bot sorti du jeu (retiré, corps détruit) : oublié
	for char in exiting do
		if not char.Parent then
			exiting[char] = nil
		end
	end
	local event = PrisonRules.step(p.machine, now, occupants)
	if not event then
		return
	end
	local Event = PrisonRules.Event
	if event == Event.COUNT then
		p.countedAt = now
		log(string.format("décompte lancé (%d dedans)", occupants))
	elseif event == Event.CANCEL then
		log("décompte annulé : prison vide")
	elseif event == Event.OPEN then
		setBlockers(p, true)
		p.openedAt = now
		log(string.format("ouverte après %.2f s de décompte (%d dedans)", now - (p.countedAt or now), occupants))
		for _, char in botsInside do
			exiting[char] = true
			d.setBotExit(char, p.botExit)
		end
	elseif event == Event.CLOSE or event == Event.RECOUNT then
		setBlockers(p, false)
		log(
			string.format(
				"refermée après %.2f s ouverte (%d dedans)%s",
				now - (p.openedAt or now),
				occupants,
				if event == Event.RECOUNT then ", nouveau décompte" else ""
			)
		)
		if event == Event.RECOUNT then
			p.countedAt = now
		end
		-- Bot resté dedans : replacé au sol (il ne reste jamais bloqué)
		for _, char in botsInside do
			exiting[char] = nil
			d.setBotExit(char, nil)
			d.releaseBot(char)
			log(char.Name .. " (bot) replacé au sol : pas sorti à temps")
		end
	end
	publish(p)
end

-- Outil de mesure (Studio, #743) : attribut Workspace DebugPrison = "drop:<nom>" lâche ce participant (joueur ou bot)
-- au-dessus du vide à l'est de la cage (il tombe sous la hauteur de mort : vrai chemin de la chute), "above:<nom>" le
-- pose sur le toit de la cage (dehors, au-dessus des prisonniers, pour tirer à travers le plafond). Remis à nil.
local DEBUG_ATTRIBUTE = "DebugPrison"
local DROP_EAST = 25 -- studs : à l'est du bord de la cellule (le vide, sous Ski2)

-- Cette méthode permet d'appliquer une commande DebugPrison lorsqu'elle est posée (Studio seulement).
local function applyDebug()
	local value = workspace:GetAttribute(DEBUG_ATTRIBUTE)
	local p, d = prison, deps
	if type(value) ~= "string" or not p or not d then
		return
	end
	workspace:SetAttribute(DEBUG_ATTRIBUTE, nil)
	local cmd, name = string.match(value, "^(%a+):(.+)$")
	local target: Model? = nil
	for _, participant in Participants.all() do
		local char = Participants.characterOf(participant)
		if char and (participant.name == name or char.Name == name) then
			target = char
		end
	end
	if not target or not aliveRoot(target) then
		log("DebugPrison : participant vivant introuvable : " .. tostring(name))
		return
	end
	local cell = p.cell
	local pos
	if cmd == "drop" then
		pos = cell.Position + Vector3.new(cell.Size.X / 2 + DROP_EAST, 0, 0)
	elseif cmd == "above" then
		pos = cell.Position + Vector3.new(0, cell.Size.Y / 2 + SpawnPointRules.ROOT_ABOVE_POINT + 0.6, 0)
	else
		log("DebugPrison : commande inconnue " .. value .. " (drop:<nom>, above:<nom>)")
		return
	end
	local player = Players:GetPlayerFromCharacter(target)
	local ok = if player then d.teleportPlayer(player, pos) else d.teleportBot(target, CFrame.new(pos))
	log(string.format("DebugPrison %s : %s en %s (%s)", cmd, target.Name, tostring(pos), if ok then "ok" else "échec"))
end

-- Cette méthode permet de démarrer la prison lorsque le serveur démarre : prison relevée à chaque changement de map, et
-- boucle des occupants et du décompte.
function PrisonService.init(dependencies: Deps)
	deps = dependencies
	MapSelection.observe(30, function(map)
		if prison then
			reset(prison)
		end
		prison = load(map)
		if prison then
			reset(prison)
			log(
				string.format(
					"prison de %s : %d points d'arrivée, %d faces",
					map.Name,
					#prison.arrivals,
					#prison.blockers
				)
			)
		end
	end)
	if RunService:IsStudio() then
		workspace:GetAttributeChangedSignal(DEBUG_ATTRIBUTE):Connect(applyDebug)
	end
	local since = 0
	RunService.Heartbeat:Connect(function(dt: number)
		since += dt
		if since < PrisonRules.TICK then
			return
		end
		since = 0
		tick()
	end)
end

return PrisonService
