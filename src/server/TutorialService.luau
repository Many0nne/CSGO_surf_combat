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
local TutorialStore = require(ServerScriptService.Server.TutorialStore)

local TutorialService = {}

-- Attribut de debug du Player (Studio)
local DEBUG_ATTRIBUTE = "DebugTutorial"
-- Attribut de debug du Workspace (Studio) : cotes du surf réglées à chaud
local SURF_DEBUG_ATTRIBUTE = "DebugTutorialSurf"
-- Attente au plus (s) des statistiques du joueur pour décider de sa première visite
local STATS_WAIT = 20
-- Marge (studs) du contrôle serveur de l'arrivée du surf : la position acceptée a un peu de retard sur le client
local GOAL_MARGIN = 8

export type Deps = {
	-- Tenue équipée (#521) : posée sur le personnage du tutoriel comme en partie
	outfit: (Player) -> string?,
	-- Replace un joueur vivant à une position décidée par le serveur (CharacterSync.teleport)
	teleport: (Player, Vector3) -> boolean,
	-- Fait repartir l'anti-vol de la dernière position acceptée (CharacterSync.restartGuard)
	restartGuard: (Player) -> (),
	-- Suspend l'anti-vol pendant un gel de la variante B (CharacterSync.pauseGuard)
	pauseGuard: (Player) -> (),
	-- Ancienneté lue dans les statistiques (StatsStore.isNewcomer) : nil tant qu'inconnue
	isNewcomer: (Player) -> boolean?,
	-- Sac du joueur selon son personnage (InventoryStore.syncTools : vidé pour un personnage du tutoriel)
	syncTools: (Player) -> (),
	-- Étape du funnel Tutoriel (Analytics.tutorialStep)
	analytics: (Player, AnalyticsRules.Step, boolean?) -> (),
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

-- Habillage (#702, étape 2C) : un thème donne à chaque rôle du plan sa matière et sa couleur. Pas de MaterialVariant
-- (assets/rbx/Materials est vide) : matières de base, palettes reprises des maps. Repères (arrivée, arête, chevrons) en
-- ambre sourd et mat : le jaune néon de la maquette était « trop fort pour les yeux » (retour de l'utilisateur).
-- Studio : attribut Workspace `DebugTutorialTheme` = QUAI | TOITS | LIGNE pour comparer, zone reconstruite.
type Look = { color: Color3, material: Enum.Material }
local rgb = Color3.fromRGB
local M = Enum.Material
local AMBER = rgb(196, 140, 44) -- ambre de l'UI (242, 169, 0) éteint, mat
local THEMES: { [string]: { [string]: Look } } = {
	-- A : quai de Radoub (chantier naval récent : blanc cassé, bleu chantier, jaune sécurité, acier sombre)
	QUAI = {
		floor = { color = rgb(196, 192, 182), material = M.Concrete },
		wall = { color = rgb(38, 86, 146), material = M.SmoothPlastic },
		ramp = { color = rgb(168, 168, 162), material = M.Concrete },
		glass = { color = rgb(150, 175, 200), material = M.Glass },
		prop = { color = rgb(64, 70, 78), material = M.Metal },
		propAccent = { color = rgb(206, 164, 46), material = M.SmoothPlastic },
		stripe = { color = rgb(206, 164, 46), material = M.SmoothPlastic },
		goal = { color = AMBER, material = M.SmoothPlastic },
		edge = { color = AMBER, material = M.SmoothPlastic },
	},
	-- B : toits de Dizzy (ville au crépuscule : ardoise, enduit ocre, caissons de clim)
	TOITS = {
		floor = { color = rgb(86, 82, 90), material = M.Slate },
		wall = { color = rgb(160, 126, 96), material = M.Concrete },
		ramp = { color = rgb(122, 118, 124), material = M.Slate },
		glass = { color = rgb(150, 170, 190), material = M.Glass },
		prop = { color = rgb(118, 122, 128), material = M.Metal },
		propAccent = { color = rgb(52, 54, 58), material = M.SmoothPlastic },
		stripe = { color = rgb(222, 212, 196), material = M.SmoothPlastic },
		goal = { color = AMBER, material = M.SmoothPlastic },
		edge = { color = AMBER, material = M.SmoothPlastic },
	},
	-- C : « Ligne de mire » (la matière de l'interface : sombre, lignes os, ambre)
	LIGNE = {
		floor = { color = rgb(40, 42, 47), material = M.SmoothPlastic },
		wall = { color = rgb(27, 31, 36), material = M.SmoothPlastic },
		ramp = { color = rgb(64, 66, 72), material = M.SmoothPlastic },
		glass = { color = rgb(120, 130, 145), material = M.Glass },
		prop = { color = rgb(50, 53, 60), material = M.SmoothPlastic },
		propAccent = { color = rgb(243, 233, 220), material = M.SmoothPlastic },
		stripe = { color = rgb(243, 233, 220), material = M.SmoothPlastic },
		goal = { color = AMBER, material = M.SmoothPlastic },
		edge = { color = AMBER, material = M.SmoothPlastic },
	},
}
local DEFAULT_THEME = "QUAI"
local THEME_DEBUG_ATTRIBUTE = "DebugTutorialTheme"
local currentTheme = DEFAULT_THEME
-- Étape du funnel atteinte par la réussite de chaque étape du tutoriel
local DONE_STEPS = {
	bhop = AnalyticsRules.Tutorial.BHOP,
	strafe = AnalyticsRules.Tutorial.STRAFE,
	surf = AnalyticsRules.Tutorial.SURF,
}

-- Cette méthode permet de construire la zone du tutoriel dans Workspace lorsque le serveur démarre : pièces ancrées du
-- plan, décor (but, arêtes) sans collision ni requête (docs/maps.md « Décor sans collision »).
-- Reconstruite (Studio, DebugTutorialSurf) dans le même modèle : CharacterSync garde ce modèle dans sa géométrie.
local function buildZone(): Model
	local existing = workspace:FindFirstChild(TutorialLayout.FOLDER)
	local model: Model = if existing and existing:IsA("Model") then existing else Instance.new("Model")
	model.Name = TutorialLayout.FOLDER
	model:ClearAllChildren()
	local theme = THEMES[currentTheme] or THEMES[DEFAULT_THEME]
	for _, spec in TutorialLayout.parts() do
		local part: BasePart = if spec.shape == "wedge" then Instance.new("WedgePart") else Instance.new("Part")
		part.Name = spec.name
		part.Anchored = true
		part.Size = spec.size
		part.CFrame = spec.cframe
		local look = theme[spec.role]
		part.Color = look.color
		part.Material = look.material
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		if TutorialLayout.DECOR_ROLES[spec.role] then
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
		elseif spec.role == "glass" then
			-- Sol solide mais translucide : la rampe, en contrebas, reste visible depuis le départ
			part.Material = Enum.Material.Glass
			part.Transparency = 0.6
			part.CastShadow = false
		end
		part.Parent = model
	end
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

-- Cette méthode permet de faire entrer un joueur dans le tutoriel à une étape lorsqu'il arrive pour la première fois,
-- le rejoue ou par le debug : personnage chargé hors de la manche, marqué, habillé, posé au départ. Refusé s'il a déjà
-- un personnage ou un chargement en vol ; renvoie true si le chargement est lancé. Un échec de chargement renvoie le
-- client au menu (FAILED).
function TutorialService.start(player: Player, stage: TutorialLayout.Stage, replay: boolean?): boolean
	local d = deps
	-- Un personnage détruit (fin de manche, retour au menu) peut rester référencé par Player.Character
	local current = player.Character
	if not d or loading[player] or stages[player] or (current and current.Parent) then
		return false
	end
	stages[player] = stage
	loading[player] = true
	replays[player] = replay == true
	entered[player] = true
	-- Avant le chargement : le client quitte le menu et attend ce personnage (au menu, il l'ignorerait)
	notify(player, TutorialRules.START, stage)
	local conn: RBXScriptConnection
	conn = player.CharacterAdded:Connect(function(char)
		conn:Disconnect()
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
		stages[player] = nil
		warn("[TutorialService] LoadCharacterAsync a échoué pour " .. player.Name .. " :", err)
		notify(player, TutorialRules.FAILED)
		return false
	end
	-- Après le chargement : un échec ne compte pas comme un passage (constaté en Studio, Début compté deux fois)
	if stage == "bhop" then
		d.analytics(player, AnalyticsRules.Tutorial.START, replay)
	end
	return true
end

-- Cette méthode permet de sortir un joueur du tutoriel lorsqu'il le finit (ou par le debug) : plus marqué en premier
-- (sa demande d'apparition sera acceptée), puis personnage détruit.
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
			warn("[TutorialService] surf annoncé réussi hors de l'arrivée pour " .. player.Name .. " : ignoré")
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
		TutorialService.leave(player)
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
		warn("[TutorialService] DebugTutorial : revenir au menu d'abord (personnage déjà en jeu)")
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
	elseif message == TutorialRules.RESUME then
		if stages[player] then
			d.restartGuard(player)
		end
	elseif message == TutorialRules.FREEZE then
		if stages[player] then
			d.pauseGuard(player)
		end
	end
end

-- Cette méthode permet de brancher le tutoriel lorsque le serveur démarre : zone construite, remote Tutorial, décision
-- de première visite à chaque arrivée, départs nettoyés, attribut de debug (Studio).
function TutorialService.init(tutorialRemote: RemoteEvent, dependencies: Deps)
	deps = dependencies
	remote = tutorialRemote
	buildZone()
	-- Studio : cotes du surf réglées à chaud (attribut Workspace DebugTutorialSurf = "clé=valeur,…", cf.
	-- TutorialLayout.setSurf), zone reconstruite ; le client applique les mêmes cotes (TutorialClient)
	if RunService:IsStudio() then
		workspace:GetAttributeChangedSignal(SURF_DEBUG_ATTRIBUTE):Connect(function()
			local text = workspace:GetAttribute(SURF_DEBUG_ATTRIBUTE)
			if type(text) == "string" then
				TutorialLayout.setSurf(TutorialLayout.parseSurf(text))
				buildZone()
				print("[TutorialService] surf réglé : " .. text)
			end
		end)
		workspace:GetAttributeChangedSignal(THEME_DEBUG_ATTRIBUTE):Connect(function()
			local name = workspace:GetAttribute(THEME_DEBUG_ATTRIBUTE)
			currentTheme = if type(name) == "string" and THEMES[name] then name else DEFAULT_THEME
			buildZone()
			print("[TutorialService] thème : " .. currentTheme)
		end)
	end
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
