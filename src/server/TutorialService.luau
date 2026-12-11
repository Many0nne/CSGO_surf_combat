-- Tutoriel jouable (#702) : zone isolée sur le même serveur, construite au démarrage dans Workspace.Tutorial
-- (TutorialLayout), où un joueur apparaît hors de la manche pour apprendre le bhop, l'air strafe et le surf.
-- Isolement : son personnage porte l'attribut TutorialRules.ATTRIBUTE ; il n'est pas un personnage « en jeu »
-- (Participants.characterOf rend nil : ni classement, ni cible des bots, ni point d'apparition à éviter, ni détruit en
-- fin de manche), ses positions ne sont pas relayées aux autres clients (CharacterSync), et init.server ne lui donne ni
-- armes, ni gains, ni piste du clip de la partie. Le mouvement reste celui du jeu ; le serveur le replace au départ de
-- l'étape quand il sort (chute, bout de piste) par CharacterSync.teleport, comme une correction sans violation.
-- Studio : attribut Player `DebugTutorial` = "bhop" | "strafe" | "surf" (contexte Server) fait entrer le joueur dans le
-- tutoriel à cette étape, ou l'y déplace ; nil l'en sort.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local CharacterAppearance = require(ReplicatedStorage.Shared.CharacterAppearance)
local CollisionGroups = require(ReplicatedStorage.Shared.CollisionGroups)
local TutorialLayout = require(ReplicatedStorage.Shared.TutorialLayout)
local TutorialRules = require(ReplicatedStorage.Shared.TutorialRules)
local CheatLog = require(ServerScriptService.Server.CheatLog)
local Participants = require(ServerScriptService.Server.Participants)

local TutorialService = {}

-- Attribut de debug du Player (Studio)
local DEBUG_ATTRIBUTE = "DebugTutorial"

export type Deps = {
	-- Tenue équipée (#521) : posée sur le personnage du tutoriel comme en partie
	outfit: (Player) -> string?,
	-- Replace un joueur vivant à une position décidée par le serveur (CharacterSync.teleport)
	teleport: (Player, Vector3) -> boolean,
}

local deps: Deps? = nil
local remote: RemoteEvent? = nil
-- Joueurs dans le tutoriel et leur étape ; posé avant le chargement de leur personnage (init.server le lit dans
-- CharacterAdded)
local stages: { [Player]: TutorialLayout.Stage } = {}
local loading: { [Player]: boolean } = {}

-- Couleurs de la maquette (#702, étape 1) : gris du béton des maps, arêtes et but ambrés (UITheme.Colors.Accent)
local COLORS = {
	floor = Color3.fromRGB(110, 108, 104),
	wall = Color3.fromRGB(88, 86, 84),
	ramp = Color3.fromRGB(128, 124, 118),
	goal = Color3.fromRGB(255, 176, 46),
	edge = Color3.fromRGB(255, 176, 46),
}

-- Cette méthode permet de construire la zone du tutoriel dans Workspace lorsque le serveur démarre : pièces ancrées du
-- plan, décor (but, arêtes) sans collision ni requête (docs/maps.md « Décor sans collision »).
local function buildZone(): Model
	local existing = workspace:FindFirstChild(TutorialLayout.FOLDER)
	if existing then
		existing:Destroy()
	end
	local model = Instance.new("Model")
	model.Name = TutorialLayout.FOLDER
	for _, spec in TutorialLayout.parts() do
		local part: BasePart = if spec.shape == "wedge" then Instance.new("WedgePart") else Instance.new("Part")
		part.Name = spec.name
		part.Anchored = true
		part.Size = spec.size
		part.CFrame = spec.cframe
		part.Color = COLORS[spec.role]
		part.Material = Enum.Material.Concrete
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		local decor = spec.role == "goal" or spec.role == "edge"
		if decor then
			part.Material = Enum.Material.Neon
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			part.Transparency = if spec.role == "goal" then 0.55 else 0
		end
		part.Parent = model
	end
	model.Parent = workspace
	return model
end

-- Cette méthode permet de prévenir le client d'un placement lorsque le serveur pose son personnage au départ d'une étape.
local function notify(player: Player, message: string, stage: TutorialLayout.Stage)
	if remote and player.Parent then
		remote:FireClient(player, message, stage)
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
	if not d.teleport(player, TutorialLayout.startCFrame(stage).Position) then
		return false
	end
	notify(player, TutorialRules.STAGE, stage)
	return true
end

-- Cette méthode permet de faire entrer un joueur dans le tutoriel à une étape lorsqu'il arrive pour la première fois
-- (ou par le debug) : personnage chargé hors de la manche, marqué, habillé, posé au départ. Refusé s'il a déjà un
-- personnage ou un chargement en vol ; renvoie true si le chargement est lancé.
function TutorialService.start(player: Player, stage: TutorialLayout.Stage): boolean
	local d = deps
	-- Un personnage détruit (fin de manche, retour au menu) peut rester référencé par Player.Character
	local current = player.Character
	if not d or loading[player] or (current and current.Parent) then
		return false
	end
	stages[player] = stage
	loading[player] = true
	-- Avant le chargement : le client quitte le menu et attend ce personnage (au menu, il l'ignorerait)
	notify(player, TutorialRules.START, stage)
	local conn: RBXScriptConnection
	conn = player.CharacterAdded:Connect(function(char)
		conn:Disconnect()
		char:SetAttribute(TutorialRules.ATTRIBUTE, true)
		Participants.markTutorial(char)
		CharacterAppearance.apply(char, d.outfit(player))
		CollisionGroups.assignCharacter(char)
		local root = char:WaitForChild("HumanoidRootPart", 5) :: BasePart?
		if root then
			root.CFrame = TutorialLayout.startCFrame(stages[player] or stage)
		end
	end)
	local ok, err = pcall(player.LoadCharacterAsync, player)
	loading[player] = nil
	if not ok then
		conn:Disconnect()
		stages[player] = nil
		warn("[TutorialService] LoadCharacterAsync a échoué pour " .. player.Name .. " :", err)
		return false
	end
	return true
end

-- Cette méthode permet de sortir un joueur du tutoriel lorsqu'il le finit (ou par le debug) : personnage détruit, plus
-- marqué ; la suite (manche) passe par la demande d'apparition normale.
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

-- Cette méthode permet de juger une position acceptée d'un personnage du tutoriel lorsque CharacterSync la pose : sortie
-- de l'étape (chute, bout de piste) → retour au départ.
function TutorialService.onAccepted(char: Model, pos: Vector3)
	local player = Players:GetPlayerFromCharacter(char)
	local stage = player and stages[player]
	if player and stage and TutorialLayout.isOut(stage, pos) then
		TutorialService.moveTo(player, stage)
	end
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

-- Cette méthode permet de brancher le tutoriel lorsque le serveur démarre : zone construite, remote Tutorial (RESET),
-- départs nettoyés, attribut de debug (Studio).
function TutorialService.init(tutorialRemote: RemoteEvent, dependencies: Deps)
	deps = dependencies
	remote = tutorialRemote
	buildZone()
	tutorialRemote.OnServerEvent:Connect(function(player, message)
		if not CheatLog.admit(player, tutorialRemote.Name, message) then
			return
		end
		local stage = stages[player]
		if message == TutorialRules.RESET and stage then
			TutorialService.moveTo(player, stage)
		end
	end)
	-- Cette méthode permet de suivre l'attribut de debug d'un joueur lorsqu'il arrive (Studio seulement).
	local function watch(player: Player)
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
	end)
end

return TutorialService
