-- Position des personnages côté serveur (#75). Le mouvement est fait par le client sur une racine ancrée : rien n'est
-- répliqué par la physique. Le client envoie sa position et son cap (remote non fiable CharacterSync, NET_SYNC_RATE) ;
-- le serveur vérifie qu'elle est possible depuis le dernier point accepté, la pose sur la racine (Validator, hauteur de
-- mort, scripts serveur lisent ainsi la vraie position), puis la relaie horodatée aux autres clients, qui l'interpolent.
-- Une position impossible (seau de distance, #172) est refusée, journalisée (CheatLog) et corrigée : le client est
-- renvoyé à sa dernière position acceptée, et ses paquets envoyés avant d'avoir appliqué la correction sont ignorés.
-- Une position acceptée par le seau est ensuite jugée par les règles du noclip et du vol (#177, MovementGuardRules) :
-- rayons et surfaces de la map ici, décision dans la règle pure ; un joueur en l'air qui se tait au-dessus du vide est
-- déclaré tombé (boucle du vide).
-- Les bots (#139) n'ont pas de client : leur position, calculée par le serveur (BotMotion), passe par relayBot et suit
-- le même relais. Le relais désigne le personnage (Model), pas le Player, pour servir aux deux.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local CharacterSyncRules = require(ReplicatedStorage.Shared.CharacterSyncRules)
local CheatLog = require(ServerScriptService.Server.CheatLog)
local LadderRules = require(ReplicatedStorage.Shared.LadderRules)
local MapRules = require(ReplicatedStorage.Shared.MapRules)
local MapSelection = require(ReplicatedStorage.Shared.MapSelection)
local MovementGuardRules = require(ReplicatedStorage.Shared.MovementGuardRules)
local MovementPresets = require(ReplicatedStorage.Shared.MovementPresets)
local Participants = require(ServerScriptService.Server.Participants)
local PerfMarkers = require(ReplicatedStorage.Shared.PerfMarkers)
local PositionHistory = require(ReplicatedStorage.Shared.PositionHistory)
local TutorialLayout = require(ReplicatedStorage.Shared.TutorialLayout)
local TutorialRules = require(ReplicatedStorage.Shared.TutorialRules)

local CharacterSync = {}

local relayRemote: UnreliableRemoteEvent? = nil
local correctionRemote: RemoteEvent? = nil
local acceptedCallback: ((Model, Vector3) -> ())? = nil
-- Déplacement d'un joueur entre deux positions acceptées sans signalement (activité des gains en jouant, #401)
local moveListener: ((Player, Model, Vector3, Vector3) -> ())? = nil
-- Position acceptée de tout personnage (joueurs et bots), horodatée : pistes du clip de la partie (#499)
local positionListener: ((Model, Vector3, number, number) -> ())? = nil

-- Une correction restée sans réponse (s) est renvoyée : filet si le client ne l'a pas appliquée (personnage pas prêt).
local CORRECTION_RESEND = 1
-- Période (s) de la boucle du vide (joueurs silencieux tombés dans le vide).
local VOID_PERIOD = 0.25
-- Attribut Workspace de mesure en Studio : remplace MovementGuardRules.FLIGHT_LOST_MAX (#382, voir init)
local DEBUG_FLIGHT_LOST_MAX = "DebugFlightLostMax"

-- Mort par chute fournie par KillZone : hauteur de mort de la map jouée, et mise à mort.
export type FallHooks = { height: () -> number?, kill: (Model) -> () }

type Track = {
	char: Model,
	lastPos: Vector3, -- dernière position acceptée, posée sur la racine
	budget: CharacterSyncRules.MoveBudget,
	-- Numéro de la dernière correction pour ce personnage (0 : aucune) : un paquet d'un numéro inférieur est parti
	-- d'une position déjà refusée. Gardé après l'accusé (paquets non fiables, donc parfois en désordre).
	requiredAck: number,
	acked: boolean, -- un paquet portant requiredAck est arrivé
	correctedAt: number,
	refusedAt: number, -- heure du dernier refus (une correction renvoyée ne la change pas)
	guard: MovementGuardRules.Guard, -- noclip, vol et vide (#177)
	voidReportedAt: number, -- dernier signalement du vide (journal seul : un par VOID_SILENCE)
	yaw: number?, -- dernier cap accepté et son heure de réception (os.clock), lus par les stats de visée (#178)
	yawAt: number?,
	createdAt: number, -- création du suivi (nouveau personnage)
	spawnPos: Vector3, -- racine à la création : point d'apparition
	accepted: boolean, -- un paquet a déjà été accepté pour ce personnage
}

local tracks: { [Player]: Track } = {}
-- Numéro de la dernière correction envoyée à chaque joueur : croissant sur toute la session (même à travers les
-- réapparitions), pour qu'un accusé de réception ancien ne valide jamais une correction plus récente.
local correctionSeqs: { [Player]: number } = {}
-- Joueurs du tutoriel figés en l'air (#702, variante B) : noclip et vol suspendus jusqu'à la reprise (restartGuard)
local pausedGuards: { [Player]: boolean } = {}

-- Historique des positions acceptées par personnage (Model : joueurs et bots, vide à chaque réapparition), pour le
-- rembobinage (#173). Supprimé à la destruction du personnage (mort, départ, bot retiré), clés faibles en filet.
local histories: { [Model]: PositionHistory.History } = setmetatable({}, { __mode = "k" }) :: any

-- Géométrie de la map vue par les règles D2 (#177) : nil tant que la map jouée n'est pas trouvée (règles suspendues).
local geometry: MovementGuardRules.Geometry? = nil
-- Règle du vide : une pièce de la map (sol, ou volume d'échelle ou de boost qui rattrape) dans une boîte ? nil tant que
-- la map jouée n'est pas trouvée.
local floorIn: ((CFrame, Vector3) -> boolean)? = nil

-- Cette méthode permet de préparer la géométrie des règles D2 lorsque la map jouée est trouvée : rayons et requêtes
-- limités à la map et à ses pièces qui collisionnent (parois sans collision, volumes d'échelle et de boost exclus),
-- échelles (support) et boosts qui imposent une vitesse (geysers, lanceurs) relevés une fois, la map étant fixe.
-- Renvoie aussi la recherche de sol de la règle du vide, qui compte en plus les volumes d'échelle et de boost.
-- La zone du tutoriel (#702, Workspace.Tutorial, construite avant) compte comme la map : ses joueurs y sont portés.
local function buildGeometry(map: Instance): (MovementGuardRules.Geometry, (CFrame, Vector3) -> boolean)
	local solids: { Instance } = { map }
	local tutorialZone = workspace:FindFirstChild(TutorialLayout.FOLDER)
	if tutorialZone then
		table.insert(solids, tutorialZone)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = solids
	params.RespectCanCollide = true
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Include
	overlap.FilterDescendantsInstances = solids
	overlap.RespectCanCollide = true

	local ladders: { BasePart } = {}
	local ladderFolder = map:FindFirstChild(LadderRules.LADDERS_FOLDER)
	for _, part in if ladderFolder then ladderFolder:GetChildren() else {} do
		if part:IsA("BasePart") then
			table.insert(ladders, part)
		end
	end
	local boosts: { { part: BasePart, vy: number } } = {}
	local boostFolder = map:FindFirstChild(MapRules.BOOSTS_FOLDER)
	for _, part in if boostFolder then boostFolder:GetChildren() else {} do
		local velocity = part:GetAttribute(MapRules.VELOCITY_ATTRIBUTE)
		local kind = part:GetAttribute(MapRules.KIND_ATTRIBUTE)
		if part:IsA("BasePart") and (kind == "Geyser" or kind == "Launcher") and typeof(velocity) == "Vector3" then
			-- Vitesse réellement imposée au client (bornée comme dans BoostSystem)
			local imposed = MapRules.imposedVelocity(velocity)
			table.insert(boosts, { part = part, vy = imposed.Y })
		end
	end
	local volumeRoots: { Instance } = {}
	if ladderFolder then
		table.insert(volumeRoots, ladderFolder)
	end
	if boostFolder then
		table.insert(volumeRoots, boostFolder)
	end
	local volumes = OverlapParams.new()
	volumes.FilterType = Enum.RaycastFilterType.Include
	volumes.FilterDescendantsInstances = volumeRoots

	-- Cette méthode permet de savoir si un joueur silencieux a pu se poser dans une boîte lorsque la règle du vide la
	-- fouille : pièce de la map qui collisionne, ou volume d'échelle ou de boost qui l'aurait rattrapé.
	local function hasFloorIn(cf: CFrame, size: Vector3): boolean
		return #workspace:GetPartBoundsInBox(cf, size, overlap) > 0
			or (#volumeRoots > 0 and #workspace:GetPartBoundsInBox(cf, size, volumes) > 0)
	end

	return {
		-- Cette méthode permet de savoir si un rayon de a vers b touche une paroi de la map lorsque le noclip juge un
		-- segment ou un détour.
		isBlocked = function(a: Vector3, b: Vector3): boolean
			return workspace:Raycast(a, b - a, params) ~= nil
		end,
		-- Cette méthode permet de savoir si un segment est porté lorsque le vol le juge : vitesse imposée par un boost
		-- touché, échelle traversée, ou pièce proche d'un de ses points (pièces candidates : sphère qui couvre le segment).
		support = function(from: Vector3, to: Vector3): (boolean, number)
			local boostVy = 0
			for _, boost in boosts do
				if MovementGuardRules.touchesVolume(from, to, boost.part.CFrame, boost.part.Size) then
					boostVy = math.max(boostVy, boost.vy)
				end
			end
			for _, ladder in ladders do
				if MovementGuardRules.touchesVolume(from, to, ladder.CFrame, ladder.Size) then
					return true, boostVy
				end
			end
			local radius = MovementGuardRules.SUPPORT_REACH + (to - from).Magnitude / 2
			local parts = workspace:GetPartBoundsInRadius((from + to) / 2, radius, overlap)
			return MovementGuardRules.supportedAlong(parts, from, to), boostVy
		end,
	},
		hasFloorIn
end

-- Cette méthode permet d'ajouter une position acceptée et sa pose (cap, accroupi, #213) à l'historique du personnage
-- lorsqu'elle est posée ; l'historique est créé au premier relevé, sauf si le personnage est déjà retiré du monde
-- (Destroying ne se déclencherait plus). Coût relevé sous le repère « srv historique ».
local function recordPosition(char: Model, pos: Vector3, yaw: number, crouching: boolean, stamp: number)
	local startedAt = os.clock()
	local history = histories[char]
	if not history and not char:IsDescendantOf(game) then
		return
	end
	if not history then
		history = PositionHistory.new()
		histories[char] = history
		char.Destroying:Once(function()
			histories[char] = nil
		end)
	end
	PositionHistory.record(history, stamp, pos, yaw, crouching)
	local listener = positionListener
	if listener then
		listener(char, pos, yaw, stamp)
	end
	PerfMarkers.record("srv historique", os.clock() - startedAt)
end

-- Cette méthode permet de créer le seau de distance d'un joueur lorsque sa piste (re)part : limites élargies s'il peut
-- changer de préréglage de mouvement (#643, attribut posé à son arrivée par init.server), globales sinon.
local function budgetFor(player: Player, now: number): CharacterSyncRules.MoveBudget
	local canSwitch = player:GetAttribute(MovementPresets.SWITCH_ATTRIBUTE) == true
	return CharacterSyncRules.newBudget(now, MovementPresets.playerLimits(canSwitch))
end

-- Cette méthode permet de (re)partir de la position serveur de la racine lorsqu'un paquet arrive pour un personnage
-- neuf (spawn, réapparition) : c'est le point posé par SpawnManager, seule référence sûre.
local function trackFor(player: Player, char: Model, root: BasePart, now: number): Track
	local track = tracks[player]
	if not track or track.char ~= char then
		track = {
			char = char,
			lastPos = root.Position,
			budget = budgetFor(player, now),
			requiredAck = 0,
			acked = true,
			correctedAt = -math.huge,
			refusedAt = -math.huge,
			voidReportedAt = -math.huge,
			guard = MovementGuardRules.newGuard(now, root.Position),
			createdAt = now,
			spawnPos = root.Position,
			accepted = false,
		}
		tracks[player] = track
	end
	return track
end

-- Cette méthode permet d'envoyer (ou de renvoyer) au client la correction en attente lorsqu'un paquet est refusé ou
-- que la correction reste sans réponse : personnage, dernière position acceptée et numéro de la correction.
local function fireCorrection(player: Player, track: Track, now: number)
	track.correctedAt = now
	if correctionRemote then
		correctionRemote:FireClient(player, track.char, track.lastPos, track.requiredAck)
	end
end

-- Cette méthode permet de journaliser un déplacement impossible lorsqu'une règle le refuse (catégorie Movement,
-- gravité moyenne : un vrai lag peut en produire un) ; check = règle en cause (#297 : « speed » pour le seau de
-- distance, « noclip », « flight »).
local function reportMove(player: Player, check: string, detail: string)
	CheatLog.report(
		Participants.fromPlayer(player),
		CheatLog.Category.MOVEMENT,
		CheatLog.Severity.MEDIUM,
		detail,
		check
	)
end

-- Cette méthode permet de renvoyer le client à track.lastPos par une nouvelle correction numérotée lorsque le serveur
-- refuse un paquet ou le replace ; ses paquets sont ignorés jusqu'à ce qu'il l'ait appliquée.
local function requireCorrection(player: Player, track: Track, now: number)
	local seq = (correctionSeqs[player] or 0) + 1
	correctionSeqs[player] = seq
	track.requiredAck = seq
	track.acked = false
	fireCorrection(player, track, now)
end

-- Cette méthode permet de refuser un paquet lorsqu'une règle de déplacement le juge impossible (seau de distance ;
-- réutilisable par les règles suivantes, noclip et vol #177) : violation journalisée, puis le client est renvoyé à sa
-- dernière position acceptée et ses paquets sont ignorés jusqu'à ce qu'il l'ait appliquée.
local function refuse(player: Player, track: Track, check: string, detail: string, now: number)
	reportMove(player, check, detail)
	track.refusedAt = now
	-- Le client repart de lastPos vitesse nulle : l'enveloppe du vol aussi (et un client qui n'accuse jamais réception
	-- au-dessus du vide finit déclaré tombé)
	MovementGuardRules.restart(track.guard.flight, now, track.lastPos.Y)
	requireCorrection(player, track, now)
end

-- Cette méthode permet de replacer un joueur vivant à une position décidée par le serveur lorsqu'un outil autorisé le
-- demande (rejeu d'un parcours de mesure, #379) : racine posée, piste repartie de là (seau plein, noclip et vol remis à
-- zéro), puis correction envoyée sans violation ; les paquets partis de l'ancienne position sont ignorés.
function CharacterSync.teleport(player: Player, pos: Vector3): boolean
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not char or not root or not hum or hum.Health <= 0 then
		return false
	end
	local now = os.clock()
	local track = trackFor(player, char, root, now)
	pausedGuards[player] = nil
	root.CFrame = CFrame.new(pos) * root.CFrame.Rotation
	track.lastPos = pos
	track.spawnPos = pos
	track.budget = budgetFor(player, now)
	track.guard = MovementGuardRules.newGuard(now, pos)
	requireCorrection(player, track, now)
	return true
end

-- Cette méthode permet de faire repartir l'enveloppe du vol de la dernière position acceptée lorsqu'un joueur du
-- tutoriel (#702) reprend après un indice figé (variante B) : resté immobile en l'air le temps de la consigne, il serait
-- sinon jugé « au-dessus de la trajectoire balistique ».
function CharacterSync.restartGuard(player: Player)
	pausedGuards[player] = nil
	local track = tracks[player]
	if track and track.char == player.Character then
		MovementGuardRules.restart(track.guard.flight, os.clock(), track.lastPos.Y)
	end
end

-- Cette méthode permet de suspendre le noclip et le vol d'un joueur du tutoriel (#702) lorsqu'il est figé en l'air le
-- temps d'une consigne (variante B) : immobile en l'air, il serait jugé « en vol » ; restartGuard reprend.
function CharacterSync.pauseGuard(player: Player)
	pausedGuards[player] = true
end

-- Cette méthode permet de juger un paquet accepté par le seau avec les règles du noclip et du vol lorsque la map est
-- prête ; renvoie true si le paquet est refusé (mode bloquant), false s'il est accepté, puis true s'il a été
-- signalé (violation au journal seul, position appliquée quand même).
local function judgeGuard(player: Player, track: Track, pos: Vector3, now: number): (boolean, boolean)
	local geo = geometry
	if not geo or pausedGuards[player] then
		return false, false
	end
	local startedAt = os.clock()
	local verdict = MovementGuardRules.judge(track.guard, track.lastPos, pos, now, geo)
	PerfMarkers.record("srv anti-vol", os.clock() - startedAt)
	if not verdict then
		return false, false
	end
	if verdict.enforce then
		refuse(player, track, verdict.rule, verdict.detail, now)
		return true, true
	end
	reportMove(player, verdict.rule, verdict.detail)
	return false, true
end

-- Cette méthode permet de traiter la position annoncée par un client lorsqu'elle arrive : forme vérifiée, paquet
-- antérieur à la dernière correction ignoré, seau de distance jugé, puis racine déplacée, hauteur de mort testée et
-- position relayée aux autres joueurs. ack = numéro de la dernière correction appliquée par le client ; crouching =
-- accroupi (#213), gardé dans l'historique (non relayé : le rig 3P ne s'accroupit pas).
local function onClientPosition(
	remote: UnreliableRemoteEvent,
	onAccepted: (Model, Vector3) -> (),
	player: Player,
	pos: any,
	yaw: any,
	ack: any,
	crouching: any
)
	if not CharacterSyncRules.isWellFormed(pos, yaw) or type(ack) ~= "number" or type(crouching) ~= "boolean" then
		return
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not char or not root or not hum or hum.Health <= 0 then
		return
	end
	local now = os.clock()
	local track = trackFor(player, char, root, now)
	-- Le client vit, même si ce paquet est ignoré ci-dessous (règle du vide) ; sauf s'il ignore sa correction depuis
	-- VOID_SILENCE : au-dessus du vide, il finit déclaré tombé
	local stale = CharacterSyncRules.awaitsAck(track.requiredAck, ack)
	if not stale or track.acked or now - track.refusedAt < MovementGuardRules.VOID_SILENCE then
		track.guard.heardAt = now
	end
	-- Envoyé avant d'avoir appliqué la correction : ni jugé ni journalisé (le temps continue de remplir le seau)
	if stale then
		if not track.acked and now - track.correctedAt >= CORRECTION_RESEND then
			fireCorrection(player, track, now)
		end
		return
	end
	track.acked = true
	-- Parti de l'ancien personnage (sortie du tutoriel, réapparition) : le client n'a pas encore pris le nouveau ; ignoré
	-- sans être jugé, sinon un « déplacement » de l'îlot du tutoriel à la map serait journalisé (#702)
	if CharacterSyncRules.isFromPreviousCharacter(track.accepted, now - track.createdAt, track.spawnPos, pos) then
		return
	end
	-- Paquet jugé (seau, puis noclip et vol) : dénominateur des taux de la catégorie Movement (#297)
	CheatLog.judged(Participants.fromPlayer(player), CheatLog.Judged.POSITION)
	-- Pas de délai minimal entre deux paquets : des paquets groupés passent, chacun consomme le seau (débit borné par
	-- la garde commune, RemoteGuard)
	local silence = now - track.budget.lastAt
	local flagged = false
	if not CharacterSyncRules.tryMove(track.budget, track.lastPos, pos, now) then
		local distance = (pos - track.lastPos).Magnitude
		local detail = string.format("déplacement de %.1f studs en %.2f s refusé", distance, silence)
		if CharacterSyncRules.ENFORCE_MOVEMENT then
			refuse(player, track, "speed", detail, now)
			return
		end
		-- Journal seul : violation comptée, déplacement appliqué quand même, seau vidé
		reportMove(player, "speed", detail)
		track.budget.stored = 0
		flagged = true
	end
	-- Noclip et vol (#177) : refus et correction en mode bloquant, journal seul sinon
	local refused, guardFlagged = judgeGuard(player, track, pos, now)
	if refused then
		return
	end
	local from = track.lastPos
	track.accepted = true
	track.lastPos = pos
	track.yaw = yaw
	track.yawAt = now
	root.CFrame = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)

	-- Tutoriel (#702) : seul, pas relayé aux autres clients ni compté comme activité de la manche ; sorties de piste
	-- jugées par onAccepted (TutorialService)
	if char:GetAttribute(TutorialRules.ATTRIBUTE) then
		onAccepted(char, pos)
		return
	end
	local stamp = workspace:GetServerTimeNow()
	recordPosition(char, pos, yaw, crouching, stamp)
	for _, other in Players:GetPlayers() do
		if other ~= player then
			remote:FireClient(other, char, pos, yaw, stamp)
		end
	end
	onAccepted(char, pos)
	-- Activité (#401) : seulement un déplacement que l'anti-triche n'a pas signalé ; après la hauteur de mort, qu'une
	-- erreur de l'économie ne doit jamais sauter
	local listener = moveListener
	if listener and not (flagged or guardFlagged) then
		listener(player, char, from, pos)
	end
end

-- Cette méthode permet de déclarer tombé un joueur silencieux lorsque la boucle du vide le trouve en l'air au-dessus
-- du vide depuis trop longtemps (MovementGuardRules.fellIntoVoid) : journal (gravité faible, une coupure réseau en
-- produit aussi), puis mort, ou en journal seul un signalement au plus par VOID_SILENCE.
local function checkVoid(fall: FallHooks)
	local hasFloorIn = floorIn
	local killHeight = fall.height()
	if not hasFloorIn or not killHeight then
		return
	end
	local now = os.clock()
	for player, track in tracks do
		local hum = track.char:FindFirstChildOfClass("Humanoid")
		if not hum or hum.Health <= 0 or now - track.voidReportedAt < MovementGuardRules.VOID_SILENCE then
			continue
		end
		-- Tutoriel (#702) : au-dessus de toute hauteur de mort, une chute y ramène au départ (TutorialService)
		if track.char:GetAttribute(TutorialRules.ATTRIBUTE) then
			continue
		end
		-- Cette méthode permet de chercher un sol dans la zone où le joueur a pu atterrir lorsque la règle du vide a
		-- écarté tout le reste (requête la plus coûteuse, appelée en dernier).
		local function hasFloor(): boolean
			local cf, size = MovementGuardRules.voidProbe(track.guard, track.lastPos, now, killHeight)
			return hasFloorIn(cf, size)
		end
		local fell = MovementGuardRules.fellIntoVoid(track.guard, now, killHeight, hasFloor)
		if fell then
			track.voidReportedAt = now
			CheatLog.report(
				Participants.fromPlayer(player),
				CheatLog.Category.MOVEMENT,
				CheatLog.Severity.LOW,
				string.format(
					"vide : en l'air sans position depuis %.1f s, déclaré tombé",
					now - track.guard.heardAt
				),
				"void"
			)
			if MovementGuardRules.ENFORCE_VOID then
				fall.kill(track.char)
			end
		end
	end
end

-- Cette méthode permet de brancher la réception des positions lorsque le serveur démarre ; onAccepted reçoit chaque
-- position acceptée (hauteur de mort), correction renvoie un client refusé à sa dernière position acceptée, fall donne
-- la hauteur de mort et la mise à mort pour un joueur silencieux tombé dans le vide.
function CharacterSync.init(
	remote: UnreliableRemoteEvent,
	correction: RemoteEvent,
	onAccepted: (Model, Vector3) -> (),
	fall: FallHooks
)
	relayRemote = remote
	correctionRemote = correction
	acceptedCallback = onAccepted
	-- Géométrie relevée de nouveau à chaque changement de map (#594)
	MapSelection.observe(30, function(map)
		geometry, floorIn = buildGeometry(map)
	end)
	task.delay(30, function()
		if not geometry then
			warn("[CharacterSync] map jouée introuvable : noclip, vol et vide non surveillés")
		end
	end)
	local sinceVoidCheck = 0
	-- Cette méthode permet de passer en revue les joueurs silencieux toutes les VOID_PERIOD secondes lorsque le serveur
	-- avance d'une frame (coût relevé sous le repère « srv vide »).
	RunService.Heartbeat:Connect(function(dt: number)
		sinceVoidCheck += dt
		if sinceVoidCheck < VOID_PERIOD then
			return
		end
		sinceVoidCheck = 0
		local startedAt = os.clock()
		checkVoid(fall)
		PerfMarkers.record("srv vide", os.clock() - startedAt)
	end)
	remote.OnServerEvent:Connect(function(player, pos, yaw, ack, crouching)
		-- Garde commune (#170) : débit et types (Vector3, angle et numéro de correction finis, accroupi booléen)
		if not CheatLog.admit(player, remote.Name, pos, yaw, ack, crouching) then
			return
		end
		onClientPosition(remote, onAccepted, player, pos, yaw, ack, crouching)
	end)
	Players.PlayerRemoving:Connect(function(player)
		tracks[player] = nil
		correctionSeqs[player] = nil
		pausedGuards[player] = nil
	end)
	-- Mesure en Studio seulement (#382) : l'attribut Workspace DebugFlightLostMax remplace FLIGHT_LOST_MAX (0 =
	-- ancienne règle, temps d'arrivée seul), nil le remet ; un require depuis le MCP chargerait une autre instance
	if RunService:IsStudio() then
		local default = MovementGuardRules.FLIGHT_LOST_MAX
		-- Cette méthode permet d'appliquer l'attribut de mesure lorsqu'il change, ou au démarrage s'il est déjà posé.
		local function applyDebugLostMax()
			local value = workspace:GetAttribute(DEBUG_FLIGHT_LOST_MAX)
			MovementGuardRules.FLIGHT_LOST_MAX = if type(value) == "number" then math.max(0, value) else default
			print(string.format("[CharacterSync] FLIGHT_LOST_MAX = %.2f s", MovementGuardRules.FLIGHT_LOST_MAX))
		end
		workspace:GetAttributeChangedSignal(DEBUG_FLIGHT_LOST_MAX):Connect(applyDebugLostMax)
		if workspace:GetAttribute(DEBUG_FLIGHT_LOST_MAX) ~= nil then
			applyDebugLostMax()
		end
	end
end

-- Cette méthode permet d'écouter les déplacements des joueurs lorsque l'activité des gains en jouant (#401) les compte :
-- personnage, position acceptée précédente et nouvelle, seulement pour un paquet accepté sans signalement (seau,
-- noclip, vol) ; jamais pour un bot, ni pour le saut d'une téléportation du serveur (le paquet suivant en repart).
function CharacterSync.setMoveListener(listener: (Player, Model, Vector3, Vector3) -> ())
	moveListener = listener
end

-- Cette méthode permet d'écouter chaque position acceptée (joueurs et bots : personnage, position, cap en rad, horloge
-- serveur) lorsque le clip de la partie (#499) tient ses pistes ; coût compté avec l'historique (« srv historique »).
function CharacterSync.setPositionListener(listener: (Model, Vector3, number, number) -> ())
	positionListener = listener
end

-- Positions de bots publiées depuis le dernier envoi groupé (#607) : personnages, positions, caps, et heure serveur de la
-- première (toutes sont prises dans la même frame).
local botChars: { Model } = {}
local botPositions: { Vector3 } = {}
local botYaws: { number } = {}
local botStamp = 0

-- Cette méthode permet de publier la position d'un bot lorsque la cadence réseau est atteinte : racine serveur posée,
-- historique et pas tout de suite, envoi aux clients mis en attente du paquet groupé (flushBots, #607).
function CharacterSync.relayBot(char: Model, root: BasePart, cf: CFrame)
	root.CFrame = cf
	if not relayRemote then
		return
	end
	local pos = cf.Position
	local yaw = CharacterSyncRules.yawOf(cf.LookVector)
	local stamp = workspace:GetServerTimeNow()
	-- Les bots ne s'accroupissent pas (BotMotion)
	recordPosition(char, pos, yaw, false, stamp)
	if #botChars == 0 then
		botStamp = stamp
	end
	table.insert(botChars, char)
	table.insert(botPositions, pos)
	table.insert(botYaws, yaw)
	if acceptedCallback then
		acceptedCallback(char, pos)
	end
end

-- Cette méthode permet d'envoyer à tous les clients les positions de bots en attente lorsque la frame des bots se
-- termine (BotManager) : un paquet pour tous (BOT_BATCH_MAX au plus par paquet) au lieu d'un par bot (#607).
function CharacterSync.flushBots()
	local remote = relayRemote
	local count = #botChars
	if not remote or count == 0 then
		return
	end
	for first = 1, count, CharacterSyncRules.BOT_BATCH_MAX do
		local last = math.min(first + CharacterSyncRules.BOT_BATCH_MAX - 1, count)
		remote:FireAllClients(
			table.move(botChars, first, last, 1, {}),
			table.move(botPositions, first, last, 1, {}),
			table.move(botYaws, first, last, 1, {}),
			botStamp
		)
	end
	table.clear(botChars)
	table.clear(botPositions)
	table.clear(botYaws)
end

-- Cette méthode permet de lire le dernier cap accepté d'un joueur et son heure de réception (os.clock) lorsqu'un tir
-- arrive (flick, statistiques de visée #178) ; nil pour un personnage sans paquet accepté (autre que le sien actuel).
function CharacterSync.lastYaw(player: Player): (number?, number?)
	local track = tracks[player]
	if not track or track.char ~= player.Character then
		return nil, nil
	end
	return track.yaw, track.yawAt
end

-- Cette méthode permet de connaître la position et la pose (cap en rad, accroupi, #213) d'un personnage à l'instant t
-- (horloge serveur, ex. shotTime) lorsque le serveur valide un tir ou un coup (#174, #176) : t est borné à
-- [maintenant - MAX_REWIND, maintenant], interpolé entre deux relevés. nil si le personnage n'a pas encore d'historique.
function CharacterSync.positionAt(char: Model, t: number): (Vector3?, number?, boolean?)
	local history = histories[char]
	if not history then
		return nil, nil, nil
	end
	return PositionHistory.sampleAt(history, t, workspace:GetServerTimeNow())
end

return CharacterSync
