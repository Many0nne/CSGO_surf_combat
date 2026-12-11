-- Tutoriel jouable (#702) : zone isolée sur le même serveur, construite au démarrage dans Workspace.Tutorial
-- (TutorialLayout), où un joueur apparaît hors de la manche pour apprendre le bhop, l'air strafe et le surf.
-- Entrée : automatique à la première visite (TutorialRules.needsTutorial : ni tutoriel fait dans TutorialStore, ni
-- statistiques), une fois le client prêt (message READY) ; ou REJOUER depuis APPRENDRE (REPLAY). Pas de sortie avant la
-- fin : après le surf, le tutoriel est noté fait, le personnage retiré, et le client entre dans la manche par la
-- demande d'apparition normale (manche en cours, ou nouvelle avec bots).
-- Isolement : son personnage porte l'attribut TutorialRules.ATTRIBUTE et n'est pas un personnage « en jeu »
-- (Participants.markTutorial : ni classement, ni cible des bots, ni point d'apparition à éviter, ni détruit en fin de
-- manche), ses positions ne sont pas relayées aux autres clients (CharacterSync), et init.server ne lui donne ni armes,
-- ni gains, ni piste du clip de la partie. Le mouvement reste celui du jeu ; le serveur le replace au départ de l'étape
-- quand il sort (chute, bout de piste) par CharacterSync.teleport, comme une correction sans violation.
-- Studio : attribut Player `DebugTutorial` = "bhop" | "strafe" | "surf" (contexte Server) fait entrer le joueur dans le
-- tutoriel à cette étape, ou l'y déplace ; nil l'en sort. Première visite simulée : TutorialStore.DEBUG_ATTRIBUTE.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local AnalyticsRules = require(ReplicatedStorage.Shared.AnalyticsRules)
local CharacterAppearance = require(ReplicatedStorage.Shared.CharacterAppearance)
local CollisionGroups = require(ReplicatedStorage.Shared.CollisionGroups)
local TutorialLayout = require(ReplicatedStorage.Shared.TutorialLayout)
local TutorialRules = require(ReplicatedStorage.Shared.TutorialRules)
local CheatLog = require(ServerScriptService.Server.CheatLog)
local Participants = require(ServerScriptService.Server.Participants)
local TutorialDressing = require(ServerScriptService.Server.TutorialDressing)
local TutorialStore = require(ServerScriptService.Server.TutorialStore)

local TutorialService = {}

-- Attribut de debug du Player (Studio)
local DEBUG_ATTRIBUTE = "DebugTutorial"
-- Attente au plus (s) des statistiques du joueur pour décider de sa première visite
local STATS_WAIT = 20
-- Marge (studs) du contrôle serveur de l'arrivée du surf : la position acceptée a un peu de retard sur le client
local GOAL_MARGIN = 8
-- Délai (s) entre la mort d'un personnage du tutoriel et son rechargement au départ de l'étape
local RELOAD_DELAY = 1

export type Deps = {
	-- Tenue équipée (#521) : posée sur le personnage du tutoriel comme en partie
	outfit: (Player) -> string?,
	-- Replace un joueur vivant à une position décidée par le serveur (CharacterSync.teleport)
	teleport: (Player, Vector3) -> boolean,
	-- Ancienneté lue dans les statistiques (StatsStore.isNewcomer) : nil tant qu'inconnue
	isNewcomer: (Player) -> boolean?,
	-- Sac du joueur selon son personnage (InventoryStore.syncTools : vidé pour un personnage du tutoriel)
	syncTools: (Player) -> (),
	-- Étape du funnel Tutoriel (Analytics.tutorialStep)
	analytics: (Player, AnalyticsRules.Step, boolean?) -> (),
	-- Chargement de la manche en vol (SpawnManager.isSpawning) : pas d'entrée dans le tutoriel par-dessus
	isSpawning: (Player) -> boolean,
}

local deps: Deps? = nil
local remote: RemoteEvent? = nil
-- Joueurs dans le tutoriel et leur étape ; posé avant le chargement de leur personnage (init.server le lit dans
-- CharacterAdded)
local stages: { [Player]: TutorialLayout.Stage } = {}
local loading: { [Player]: boolean } = {}
local replays: { [Player]: boolean } = {}
-- Première visite : client prêt (READY reçu), décision prise (true : à faire entrer), entrée déjà faite
local ready: { [Player]: boolean } = {}
local decisions: { [Player]: boolean } = {}
local entered: { [Player]: boolean } = {}
-- Sortis du tutoriel, en attente de leur apparition dans la manche (étape En partie du funnel)
local awaitingGame: { [Player]: boolean } = {}

-- Habillage (#702, étape 2D) : un seul thème, le quai de Radoub. Chaque rôle du plan prend la matière et la couleur
-- relevées sur les pièces des maps (sol du quai, béton préfabriqué, bandeaux et caillebotis d'acier de Radoub ; rampes
-- de Ski2) ; les façades et bornes sont des pièces de Radoub clonées (TutorialDressing). Repères (arrivée, arête,
-- chevrons, couronnement) en ambre sourd et mat : le jaune néon était « trop fort pour les yeux » (utilisateur).
type Look = { color: Color3, material: Enum.Material }
local rgb = Color3.fromRGB
local M = Enum.Material
local AMBER = rgb(196, 140, 44) -- ambre de l'UI (242, 169, 0) éteint, mat
local LOOKS: { [string]: Look } = {
	floor = { color = rgb(158, 154, 146), material = M.Concrete }, -- Radoub Floors/quay
	collider = { color = rgb(158, 154, 146), material = M.Concrete }, -- invisible
	wall = { color = rgb(196, 192, 184), material = M.Concrete }, -- Radoub Walls/precast
	ramp = { color = rgb(96, 124, 160), material = M.SmoothPlastic }, -- Ski2 Ramps
	grating = { color = rgb(186, 188, 184), material = M.Metal }, -- Radoub Dressing/Quays (garde-corps d'acier)
	trim = { color = rgb(62, 70, 82), material = M.Metal }, -- Radoub Dressing/Facades (bandeaux)
	stripe = { color = AMBER, material = M.SmoothPlastic },
	coping = { color = AMBER, material = M.SmoothPlastic },
	goal = { color = AMBER, material = M.SmoothPlastic },
	edge = { color = AMBER, material = M.SmoothPlastic },
}
-- Étape du funnel atteinte par la réussite de chaque étape du tutoriel
local DONE_STEPS = {
	bhop = AnalyticsRules.Tutorial.BHOP,
	strafe = AnalyticsRules.Tutorial.STRAFE,
	surf = AnalyticsRules.Tutorial.SURF,
}

-- Cette méthode permet de construire la zone du tutoriel dans Workspace lorsque le serveur démarre : pièces ancrées du
-- plan, décor (but, arêtes) sans collision ni requête (docs/maps.md « Décor sans collision »).
local function buildZone(): Model
	local existing = workspace:FindFirstChild(TutorialLayout.FOLDER)
	local model: Model = if existing and existing:IsA("Model") then existing else Instance.new("Model")
	model.Name = TutorialLayout.FOLDER
	model:ClearAllChildren()
	for _, spec in TutorialLayout.parts() do
		local part: BasePart = if spec.shape == "wedge" then Instance.new("WedgePart") else Instance.new("Part")
		part.Name = spec.name
		part.Anchored = true
		part.Size = spec.size
		part.CFrame = spec.cframe
		local look = LOOKS[spec.role]
		part.Color = look.color
		part.Material = look.material
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		if TutorialLayout.DECOR_ROLES[spec.role] then
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = spec.role == "grating" or spec.role == "trim"
		elseif spec.role == "collider" then
			-- Sol solide invisible sous le caillebotis : la rampe, en contrebas, se voit entre les lames
			part.Transparency = 1
			part.CastShadow = false
		end
		part.Parent = model
	end
	TutorialDressing.build(model)
	model.Parent = workspace
	return model
end

-- Cette méthode permet de prévenir le client lorsque le serveur pose son personnage, finit ou rate son tutoriel.
local function notify(player: Player, message: string, stage: string?)
	if remote and player.Parent then
		remote:FireClient(player, message, stage or "")
	end
end

-- Cette méthode permet de savoir si un joueur est dans le tutoriel lorsqu'un système l'écarte de la manche (apparition,
-- armes, gains).
function TutorialService.isActive(player: Player): boolean
	return stages[player] ~= nil
end

-- Cette méthode permet de lire l'étape d'un joueur du tutoriel lorsqu'on le replace ; nil hors tutoriel.
function TutorialService.stageOf(player: Player): TutorialLayout.Stage?
	return stages[player]
end

-- Cette méthode permet de replacer un joueur vivant au départ d'une étape lorsqu'il sort de la piste, recommence ou
-- passe à l'étape suivante ; renvoie false sans personnage vivant.
function TutorialService.moveTo(player: Player, stage: TutorialLayout.Stage): boolean
	local d = deps
	if not d or not stages[player] then
		return false
	end
	stages[player] = stage
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return false
	end
	if not d.teleport(player, TutorialLayout.startCFrame(stage).Position) then
		return false
	end
	notify(player, TutorialRules.STAGE, stage)
	return true
end

-- Cette méthode permet de sortir un joueur du tutoriel lorsqu'il le finit, le refuse ou par le debug : plus marqué en
-- premier (sa demande d'apparition sera acceptée), puis personnage détruit.
function TutorialService.leave(player: Player)
	if not stages[player] then
		return
	end
	stages[player] = nil
	local char = player.Character
	if char and char:GetAttribute(TutorialRules.ATTRIBUTE) then
		char:Destroy()
	end
end

-- Cette méthode permet de perdre le tutoriel d'un joueur lorsque son personnage ne peut plus y jouer (chargement en
-- échec, personnage détruit par autre chose que leave) : sortie, puis retour du client au menu (FAILED).
local function lose(player: Player, reason: string)
	warn("[TutorialService] tutoriel perdu pour " .. player.Name .. " : " .. reason)
	TutorialService.leave(player)
	notify(player, TutorialRules.FAILED)
end

local loadCharacter: (Player) -> boolean

-- Cette méthode permet de brancher le personnage du tutoriel lorsqu'il arrive. Branchements gardés (revue #711) :
-- marquage, tenue, collisions, sac vide, mort (rechargé à l'étape), destruction ; ni arme 3P, ni clip, ni gains.
local function bindCharacter(player: Player, char: Model, stage: TutorialLayout.Stage)
	local d = deps :: Deps
	char:SetAttribute(TutorialRules.ATTRIBUTE, true)
	Participants.markTutorial(char)
	CharacterAppearance.apply(char, d.outfit(player))
	CollisionGroups.assignCharacter(char)
	-- Sans armes : le nouveau sac a pu être rempli avant le marquage ; resynchronisé une fois marqué (sac vidé)
	task.spawn(d.syncTools, player)
	local root = char:WaitForChild("HumanoidRootPart", 5) :: BasePart?
	if root then
		root.CFrame = TutorialLayout.startCFrame(stages[player] or stage)
	end
	-- Mort (Réinitialiser du menu Échap) : rechargé au départ de l'étape en cours, CharacterSync.teleport refusant un mort
	local humanoid = char:WaitForChild("Humanoid", 5) :: Humanoid?
	if humanoid then
		humanoid.Died:Connect(function()
			task.delay(RELOAD_DELAY, function()
				if stages[player] and not loading[player] and player.Character == char and player.Parent then
					if loadCharacter(player) then
						notify(player, TutorialRules.STAGE, stages[player])
					end
				end
			end)
		end)
	end
	-- Détruit par autre chose que leave ou un rechargement (stages encore posé) : le tutoriel est perdu
	char.Destroying:Connect(function()
		if stages[player] and not loading[player] and player.Character == char then
			task.defer(lose, player, "personnage détruit")
		end
	end)
end

-- Cette méthode permet de charger le personnage du tutoriel lorsqu'un joueur y entre ou y meurt ; renvoie false (client
-- renvoyé au menu) si le chargement échoue ou si le joueur a renoncé (DECLINE) pendant le chargement.
loadCharacter = function(player: Player): boolean
	local stage = stages[player] :: TutorialLayout.Stage
	loading[player] = true
	local conn: RBXScriptConnection
	conn = player.CharacterAdded:Connect(function(char)
		conn:Disconnect()
		bindCharacter(player, char, stage)
	end)
	-- Studio : attribut Workspace DebugSpawnFail (comme SpawnManager, #245) = chargement en échec, pour voir le retour au
	-- menu avec son message
	local forcedFail = RunService:IsStudio() and workspace:GetAttribute("DebugSpawnFail") == true
	local ok, err = false, "DebugSpawnFail"
	if not forcedFail then
		ok, err = pcall(player.LoadCharacterAsync, player)
	end
	loading[player] = nil
	if not ok then
		conn:Disconnect()
		lose(player, "LoadCharacterAsync : " .. tostring(err))
		return false
	end
	-- Refusé par le client pendant le chargement (DECLINE) : le personnage chargé ne doit pas rester
	if not stages[player] then
		local char = player.Character
		if char and char:GetAttribute(TutorialRules.ATTRIBUTE) then
			char:Destroy()
		end
		return false
	end
	return true
end

-- Cette méthode permet de faire entrer un joueur dans le tutoriel à une étape (première visite, REJOUER, debug) lorsqu'il
-- est libre (TutorialRules.startRefusal) ; renvoie true si son personnage est chargé.
function TutorialService.start(player: Player, stage: TutorialLayout.Stage, replay: boolean?): boolean
	local d = deps
	-- Un personnage détruit (fin de manche, retour au menu) peut rester référencé par Player.Character
	local current = player.Character
	local refusal = TutorialRules.startRefusal({
		ready = d ~= nil,
		loading = loading[player] == true,
		inTutorial = stages[player] ~= nil,
		hasCharacter = current ~= nil and current.Parent ~= nil,
		spawning = d ~= nil and d.isSpawning(player),
	})
	if refusal or not d then
		return false
	end
	stages[player] = stage
	replays[player] = replay == true
	entered[player] = true
	-- Avant le chargement : le client quitte le menu et attend ce personnage (hors du menu, il répond DECLINE)
	notify(player, TutorialRules.START, stage)
	if not loadCharacter(player) then
		return false
	end
	-- Après le chargement : un échec ne compte pas comme un passage (constaté en Studio, Début compté deux fois)
	if stage == "bhop" then
		d.analytics(player, AnalyticsRules.Tutorial.START, replay)
	end
	return true
end

-- Cette méthode permet de finir le tutoriel lorsque le surf est réussi : noté fait (première visite), personnage
-- retiré, puis le client entre dans la manche (FINISH).
local function finish(player: Player)
	if not replays[player] then
		task.spawn(TutorialStore.markDone, player)
	end
	TutorialService.leave(player)
	awaitingGame[player] = true
	notify(player, TutorialRules.FINISH)
end

-- Cette méthode permet de traiter une étape annoncée réussie par le client lorsqu'elle arrive : seulement l'étape en
-- cours ; le surf est recoupé avec la dernière position acceptée (sur l'arrivée). Étape suivante, ou fin.
local function onDone(player: Player, stage: string)
	local d = deps
	local current = stages[player]
	if not d or not current or current ~= stage then
		return
	end
	if current == "surf" then
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root or not TutorialLayout.inGoal(root.Position, GOAL_MARGIN) then
			-- Refusé : le client, au noir, attend une réponse ; il repart du départ de l'étape (STAGE)
			warn("[TutorialService] surf annoncé réussi hors de l'arrivée pour " .. player.Name .. " : refusé")
			TutorialService.moveTo(player, current)
			return
		end
	end
	d.analytics(player, DONE_STEPS[current])
	local nextStage = TutorialRules.nextStage(current)
	if nextStage then
		TutorialService.moveTo(player, nextStage)
	else
		finish(player)
	end
end

-- Cette méthode permet de juger une position acceptée d'un personnage du tutoriel lorsque CharacterSync la pose : sortie
-- de l'étape (chute, bout de piste) → retour au départ.
function TutorialService.onAccepted(char: Model, pos: Vector3)
	local player = Players:GetPlayerFromCharacter(char)
	local stage = player and stages[player]
	if player and stage and TutorialLayout.isOut(stage, pos) then
		TutorialService.moveTo(player, stage)
	end
end

-- Cette méthode permet d'appeler l'étape En partie du funnel lorsqu'un joueur sorti du tutoriel apparaît dans la manche.
function TutorialService.noteInGame(player: Player)
	if awaitingGame[player] and deps then
		awaitingGame[player] = nil
		deps.analytics(player, AnalyticsRules.Tutorial.IN_GAME)
	end
end

-- Cette méthode permet de faire entrer un joueur à sa première visite lorsque la décision est prise et son client prêt
-- (dans un ordre ou dans l'autre), une seule fois par session.
local function tryFirstVisit(player: Player)
	if ready[player] and decisions[player] and not entered[player] then
		TutorialService.start(player, "bhop")
	end
end

-- Cette méthode permet de décider de la première visite d'un joueur lorsqu'il arrive : enregistrement du tutoriel, puis
-- ancienneté des statistiques (attendue au plus STATS_WAIT) ; profil de debug en Studio.
local function decide(player: Player)
	local d = deps
	if not d then
		return
	end
	local record = TutorialStore.load(player)
	local fresh: boolean? = nil
	local profile = TutorialStore.debugProfile()
	if profile then
		fresh = profile == "new"
	elseif record == "none" then
		local since = os.clock()
		fresh = d.isNewcomer(player)
		while fresh == nil and player.Parent and os.clock() - since < STATS_WAIT do
			task.wait(0.25)
			fresh = d.isNewcomer(player)
		end
	end
	decisions[player] = TutorialRules.needsTutorial(record, fresh)
	print(
		string.format(
			"[TutorialService] %s : tutoriel %s, stats %s → %s",
			player.Name,
			record,
			if fresh == nil then "inconnues" elseif fresh then "vides" else "présentes",
			if decisions[player] then "première visite" else "menu"
		)
	)
	tryFirstVisit(player)
end

-- Cette méthode permet d'appliquer l'attribut de debug d'un joueur lorsqu'il change (Studio) : entrée, déplacement
-- d'étape ou sortie du tutoriel.
local function applyDebug(player: Player)
	local value = player:GetAttribute(DEBUG_ATTRIBUTE)
	if value == nil then
		if stages[player] then
			TutorialService.leave(player)
			notify(player, TutorialRules.LEAVE)
		end
		return
	end
	if not table.find(TutorialLayout.STAGES, value) then
		warn("[TutorialService] DebugTutorial attend bhop, strafe ou surf : " .. tostring(value))
		return
	end
	local stage = value :: TutorialLayout.Stage
	if stages[player] and player.Character then
		TutorialService.moveTo(player, stage)
	elseif not TutorialService.start(player, stage) then
		warn(
			"[TutorialService] DebugTutorial : revenir au menu d'abord (personnage ou chargement de la manche en cours)"
		)
	end
end

-- Cette méthode permet de traiter un message du client lorsqu'il passe la garde commune.
local function onMessage(player: Player, message: string, stage: string)
	local d = deps
	if not d then
		return
	end
	if message == TutorialRules.READY then
		ready[player] = true
		tryFirstVisit(player)
	elseif message == TutorialRules.RESET then
		local current = stages[player]
		if current then
			TutorialService.moveTo(player, current)
		end
	elseif message == TutorialRules.DONE then
		onDone(player, stage)
	elseif message == TutorialRules.REPLAY then
		TutorialService.start(player, "bhop", true)
	elseif message == TutorialRules.DECLINE then
		-- START refusé par le client (pas au menu) : entrée annulée, personnage détruit s'il est déjà là (sinon à la fin
		-- du chargement, loadCharacter)
		TutorialService.leave(player)
	end
end

-- Cette méthode permet de brancher le tutoriel lorsque le serveur démarre : zone construite, remote Tutorial, décision
-- de première visite à chaque arrivée, départs nettoyés, attribut de debug (Studio).
function TutorialService.init(tutorialRemote: RemoteEvent, dependencies: Deps)
	deps = dependencies
	remote = tutorialRemote
	buildZone()
	tutorialRemote.OnServerEvent:Connect(function(player, message, stage)
		if not CheatLog.admit(player, tutorialRemote.Name, message, stage) then
			return
		end
		onMessage(player, message, stage)
	end)
	-- Cette méthode permet de suivre un joueur qui arrive : décision de première visite, attribut de debug (Studio).
	local function watch(player: Player)
		task.spawn(decide, player)
		if RunService:IsStudio() then
			player:GetAttributeChangedSignal(DEBUG_ATTRIBUTE):Connect(function()
				applyDebug(player)
			end)
		end
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		stages[player] = nil
		loading[player] = nil
		replays[player] = nil
		ready[player] = nil
		decisions[player] = nil
		entered[player] = nil
		awaitingGame[player] = nil
	end)
end

return TutorialService
