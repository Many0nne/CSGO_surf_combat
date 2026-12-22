local AnalyticsService = game:GetService("AnalyticsService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local MapGeometry = require(Shared:WaitForChild("MapGeometry"))
local MapSelection = require(Shared:WaitForChild("MapSelection"))
local WeaponThirdPerson = require(Shared:WaitForChild("WeaponThirdPerson"))
local InventoryRules = require(Shared:WaitForChild("InventoryRules"))
local ShotEffectRules = require(Shared:WaitForChild("ShotEffectRules"))
local WeaponConfig = require(Shared:WaitForChild("WeaponConfig"))
local MemoryTracker = require(Shared:WaitForChild("MemoryTracker"))
local PerfRules = require(Shared:WaitForChild("PerfRules"))
local ParticipantRules = require(Shared:WaitForChild("ParticipantRules"))
local CollisionGroups = require(Shared:WaitForChild("CollisionGroups"))
local AnalyticsRules = require(Shared:WaitForChild("AnalyticsRules"))
local WalletRules = require(Shared:WaitForChild("WalletRules"))
local LevelRules = require(Shared:WaitForChild("LevelRules"))
local BountyRules = require(Shared:WaitForChild("BountyRules"))
local MovementPresets = require(Shared:WaitForChild("MovementPresets"))

local SpawnManager = require(script.SpawnManager)
local SpawnProtection = require(script.SpawnProtection)
local RoundManager = require(script.RoundManager)
local StatsStore = require(script.StatsStore)
local WalletStore = require(script.WalletStore)
local DollarGains = require(script.DollarGains)
local SettingsStore = require(script.SettingsStore)
local InventoryStore = require(script.InventoryStore)
local CrateService = require(script.CrateService)
local OutfitService = require(script.OutfitService)
local PaidRandomPolicy = require(script.PaidRandomPolicy)
local ReceiptService = require(script.ReceiptService)
local LevelService = require(script.LevelService)
local MissionService = require(script.MissionService)
local Roles = require(script.Roles)
local Validator = require(script.Validator)
local Participants = require(script.Participants)
local FeedbackService = require(script.FeedbackService)
local ChatService = require(script.ChatService)
local DebugPlaytest = require(script.DebugPlaytest)
local KillZone = require(script.KillZone)
local PrisonService = require(script.PrisonService)
local MapRotation = require(script.MapRotation)
local MapVote = require(script.MapVote)
local CharacterSync = require(script.CharacterSync)
local Weapon3PStash = require(script.Weapon3PStash)
local FootstepService = require(script.FootstepService)
local BotManager = require(script.bots.BotManager)
local ServerPerf = require(script.ServerPerf)
local CheatLog = require(script.CheatLog)
local ShotRelayRules = require(script.ShotRelayRules)
local AimStats = require(script.AimStats)
local TrainingService = require(script.TrainingService)
local TutorialService = require(script.TutorialService)
local TutorialRules = require(Shared:WaitForChild("TutorialRules"))
local PartyService = require(script.PartyService)
local HighlightService = require(script.HighlightService)
local MatchRecorder = require(script.MatchRecorder)
local MatchReplayService = require(script.MatchReplayService)
local Analytics = require(script.analytics.Analytics)

-- Serveur d'entraînement (#345, serveur réservé de la même place) : ni bots, ni armes, ni stats, manche sans fin
local training = TrainingService.isTraining()

-- Spawn contrôlé : on gère LoadCharacter nous-mêmes
Players.CharacterAutoLoads = false

-- Les personnages se traversent (#312) : groupe enregistré avant qu'un personnage n'y soit rangé
CollisionGroups.register()

-- ── Création des RemoteEvents ──────────────────────────────────────────────

local function makeRemote(name: string): RemoteEvent
	local r = Instance.new("RemoteEvent")
	r.Name = name
	r.Parent = ReplicatedStorage
	return r
end

local N = NetworkProtocol.Names
local meleeRmt = makeRemote(N.MELEE_DAMAGE)
local hitscanRmt = makeRemote(N.HITSCAN_DAMAGE)
local hitConfirmRmt = makeRemote(N.HIT_CONFIRM)
-- Tirs entendus par les autres clients (#156) : client → serveur (tir), serveur → autres clients (relais)
local shotFiredRmt = makeRemote(N.SHOT_FIRED)
local spawnRmt = makeRemote(N.REQUEST_SPAWN)
local roundStateRmt = makeRemote(N.ROUND_STATE)
local scoreUpdateRmt = makeRemote(N.SCORE_UPDATE)
local roundResultRmt = makeRemote(N.ROUND_RESULT)
-- Vote de la map suivante sur le bandeau de fin (#721) : vote du client, compteurs et gagnante pour tous
local mapVoteRmt = makeRemote(N.MAP_VOTE)
local playerDiedRmt = makeRemote(N.PLAYER_DIED)
-- Mise à prix (#825) : annonces du marquage et de la chute, pour tous
local bountyRmt = makeRemote(N.BOUNTY)
local leaveRoundRmt = makeRemote(N.LEAVE_ROUND)
local sendFeedbackRmt = makeRemote(N.SEND_FEEDBACK)
local feedbackAckRmt = makeRemote(N.FEEDBACK_ACK)
local weaponActionRmt = makeRemote(N.WEAPON_ACTION)
local saveSettingsRmt = makeRemote(N.SAVE_SETTINGS)
-- Équipement choisi à l'accueil (#280) : client → serveur, validé par InventoryStore
local equipItemRmt = makeRemote(N.EQUIP_ITEM)
local getSettingsRmt = Instance.new("RemoteFunction")
getSettingsRmt.Name = N.GET_SETTINGS
getSettingsRmt.Parent = ReplicatedStorage
-- Non fiable : un paquet de position perdu est remplacé par le suivant (cf. CharacterSync)
local characterSyncRmt = Instance.new("UnreliableRemoteEvent")
characterSyncRmt.Name = N.CHARACTER_SYNC
characterSyncRmt.Parent = ReplicatedStorage
-- Fiable : renvoie un client dont la position est refusée à sa dernière position acceptée (#172)
local movementCorrectionRmt = makeRemote(N.MOVEMENT_CORRECTION)
-- Non fiable : bruits de pas relayés aux autres clients (#146), un pas perdu ne se rejoue pas
local footstepRmt = Instance.new("UnreliableRemoteEvent")
footstepRmt.Name = N.FOOTSTEP
footstepRmt.Parent = ReplicatedStorage
-- Rejoindre ou quitter l'entraînement (#345) : demande du client, réponse du serveur
local trainingRmt = makeRemote(N.TRAINING)
-- Tutoriel jouable (#702) : recommencer l'étape (client → serveur), placement au départ d'une étape (serveur → client)
local tutorialRmt = makeRemote(N.TUTORIAL)
-- Lobby entre amis (#523) : demandes du lobby, LANCER de l'hôte relayé aux membres, réponses de REJOINDRE
local partyRmt = makeRemote(N.PARTY)
-- Chat (#541) : commande admin, client → serveur, et son retour, serveur → admin
local chatCommandRmt = makeRemote(N.CHAT_COMMAND)
local chatNoticeRmt = makeRemote(N.CHAT_NOTICE)
-- Ouverture d'une caisse du shop (#332) : RemoteFunction, le client attend le skin tiré par le serveur
local openCrateRmt = Instance.new("RemoteFunction")
openCrateRmt.Name = N.OPEN_CRATE
openCrateRmt.Parent = ReplicatedStorage
-- Achat d'une caisse (#393) : RemoteFunction, le client attend l'écriture (débit et skin) avant de jouer l'ouverture
local buyCrateRmt = Instance.new("RemoteFunction")
buyCrateRmt.Name = N.BUY_CRATE
buyCrateRmt.Parent = ReplicatedStorage
-- Achat d'une tenue au portant du shop (#543) : RemoteFunction, le client attend l'écriture (débit et tenue)
local buyOutfitRmt = Instance.new("RemoteFunction")
buyOutfitRmt.Name = N.BUY_OUTFIT
buyOutfitRmt.Parent = ReplicatedStorage
-- Caisse de palier du niveau de compte (#728) : RemoteFunction, le client attend l'écriture avant de jouer l'ouverture
local openTierCrateRmt = Instance.new("RemoteFunction")
openTierCrateRmt.Name = N.OPEN_TIER_CRATE
openTierCrateRmt.Parent = ReplicatedStorage
-- Pack de crédits en Robux (#395) : RemoteFunction, le serveur ouvre le prompt Roblox (refusé à un joueur restreint)
local buyCreditPackRmt = Instance.new("RemoteFunction")
buyCreditPackRmt.Name = N.BUY_CREDIT_PACK
buyCreditPackRmt.Parent = ReplicatedStorage
-- Missions du jour (#731) : RemoteFunction, le client attend l'écriture avant de faire voler les billets
local claimMissionRmt = Instance.new("RemoteFunction")
claimMissionRmt.Name = N.CLAIM_MISSION
claimMissionRmt.Parent = ReplicatedStorage
-- Clip de la partie (#499) : tampon caméra demandé au tireur d'un kill record, renvoyé une fois (HighlightService)
local highlightPovRmt = makeRemote(N.HIGHLIGHT_POV)
-- Enregistreur de partie (#582) : lancer, arrêter, morceaux envoyés au joueur qui enregistre (MatchRecorder)
local matchRecordRmt = makeRemote(N.MATCH_RECORD)
-- Analytics (#527) : écran courant du client (menu, shop, en partie), pour les funnels et l'endroit d'un départ
local analyticsScreenRmt = makeRemote(N.ANALYTICS_SCREEN)

-- ── Initialisation des sous-systèmes ──────────────────────────────────────

-- Journal anti-triche (#170) : avant les remotes, qui passent tous par CheatLog.admit
CheatLog.init()
-- Analytics (#527) : avant les sous-systèmes qui l'appellent. Studio : rien n'est envoyé (playtests et DebugPlaytest
-- hors des tableaux de bord), chaque envoi est écrit en console, préfixé [Analytics]
Analytics.init({
	service = if RunService:IsStudio() then nil else AnalyticsService,
	flow = { source = Enum.AnalyticsEconomyFlowType.Source, sink = Enum.AnalyticsEconomyFlowType.Sink },
	log = if RunService:IsStudio()
		then function(message: string)
			print("[Analytics] " .. message)
		end
		else nil,
	clock = os.clock,
	guid = function()
		return HttpService:GenerateGUID(false)
	end,
	training = training,
})
analyticsScreenRmt.OnServerEvent:Connect(function(player, screen)
	if not CheatLog.admit(player, N.ANALYTICS_SCREEN, screen) then
		return
	end
	Analytics.screen(player, screen)
end)
StatsStore.init()
SettingsStore.init(getSettingsRmt, saveSettingsRmt)
-- Inventaire (#267) : StarterPack vidé, Tools donnés selon l'équipement (#280), armes non possédées refusées par le
-- Validator. Monnaies (#391, #396, #736) : dollars et gemmes dans le même enregistrement, API WalletStore ; achat des
-- caisses (#393) par CrateService ; gains en dollars en jouant (#394) par DollarGains, branché plus bas (kills dans
-- onDeathCounted, manche jouée, victoire et place dans onRoundEnd)
InventoryStore.init(equipItemRmt, SpawnManager.isSpawning, Analytics.equipped)
Validator.setOwnership(InventoryStore.ownsTool)
-- Objets aléatoires payants (#395) : restriction de PolicyService demandée à l'arrivée de chaque joueur, mise en cache
PaidRandomPolicy.init()

-- Cette méthode permet de lire les deux soldes d'un joueur après un achat lorsque les analytics comptent ses mouvements.
local function balancesOf(player: Player): Analytics.Balances
	return {
		dollars = WalletStore.balance(player, WalletRules.DOLLARS),
		gems = WalletStore.balance(player, WalletRules.GEMS),
	}
end

-- Analytics (#527) : chaque achat traité, avec les soldes après l'achat
CrateService.init(openCrateRmt, buyCrateRmt, function(player, crateId, result, price, currency)
	Analytics.crateBought(player, crateId, result, price, currency, balancesOf(player))
end)
-- Tenues au portant du shop (#543) : achat direct en gemmes (#736) ; analytics de chaque achat traité, soldes après
OutfitService.init(buyOutfitRmt, function(player, outfitId, result)
	Analytics.outfitBought(player, outfitId, result, balancesOf(player))
end)
-- Niveau de compte (#728) : XP de fin de manche (bilans de DollarGains, branché dans onRoundEnd), caisses de palier
-- ouvertes au shop ; analytics des niveaux atteints et des doublons remboursés ; lignes [LevelService] dans Studio
LevelService.init(openTierCrateRmt, {
	onLevelUp = function(player, applied)
		Analytics.levelUp(player, applied.levelBefore, applied.levelAfter, LevelRules.crateAt)
	end,
	onTierCrate = function(player, _crateId, result)
		Analytics.tierCrateOpened(player, result, WalletStore.balance(player, WalletRules.DOLLARS))
	end,
	log = if RunService:IsStudio()
		then function(message: string)
			print("[LevelService] " .. message)
		end
		else nil,
})
-- Missions du jour (#731) : avancée d'après les kills crédités et le bilan de fin de manche (branchés dans
-- RoundManager.init), récompenses par le remote ; lignes [MissionService] dans Studio
MissionService.init(claimMissionRmt, {
	training = training,
	-- Cette méthode permet de savoir si le tueur est en l'air (surf compris) à sa dernière position acceptée.
	isAirborne = function(participant)
		local char = Participants.characterOf(participant)
		return if char then FootstepService.isAirborne(char) else nil
	end,
	speedOf = HighlightService.horizontalSpeed,
	onStarted = function(player, mission)
		Analytics.missionStarted(player, mission.id, mission.kind)
	end,
	onFinished = function(player, mission, allDone)
		Analytics.missionFinished(player, mission.id, mission.kind, allDone)
	end,
	-- Cette méthode permet de compter les dollars et les niveaux d'une récompense écrite.
	onPaid = function(player, paid)
		local balance = WalletStore.balance(player, WalletRules.DOLLARS)
		Analytics.missionPaid(player, paid.id, paid.dollars, paid.owedDollars, balance)
		local level = paid.level
		if level and level.levelAfter > level.levelBefore then
			Analytics.levelUp(player, level.levelBefore, level.levelAfter, LevelRules.crateAt)
		end
	end,
	log = if RunService:IsStudio()
		then function(message: string)
			print("[MissionService] " .. message)
		end
		else nil,
})
-- Packs de gemmes en Robux (#395, #736) : seul callback ProcessReceipt du jeu, prompt d'achat ouvert par le serveur
ReceiptService.init(buyCreditPackRmt, {
	onPrompted = Analytics.packPrompted,
	-- Cette méthode permet de compter les gemmes d'un reçu écrit (analytics, #527) avec le solde qui en résulte.
	onCredited = function(player, packId, gems)
		Analytics.packCredited(player, packId, gems, WalletStore.balance(player, WalletRules.GEMS))
	end,
})
FeedbackService.init(sendFeedbackRmt, feedbackAckRmt)
-- Chat (#541) : débit et longueur des messages, sourdine et expulsion par un admin, journal vers un webhook
ChatService.init(chatNoticeRmt, chatCommandRmt)
-- Mode publié aux clients (attribut de ReplicatedStorage) et téléportations vers ou depuis l'entraînement
TrainingService.init(trainingRmt)
-- Groupes du lobby (#523) : publiés dans les attributs des joueurs, arrivée d'un invité reliée au groupe de son ami
PartyService.init(partyRmt, function(player: Player): boolean
	-- En partie pour de bon : personnage dans le jeu (vivant ou corps pas encore retiré) ou apparition en vol ; un
	-- personnage détruit (fin de manche) peut rester référencé par Player.Character
	local char = player.Character
	return (char ~= nil and char.Parent ~= nil) or SpawnManager.isSpawning(player)
end)

RoundManager.init({
	roundState = roundStateRmt,
	scoreUpdate = scoreUpdateRmt,
	roundResult = roundResultRmt,
	playerDied = playerDiedRmt,
	-- Stats persistantes (#296) : une manche jouée pour chaque joueur en jeu à la fin, gagnée pour le vainqueur (par id) ;
	-- dollars (#394, #736) : manche jouée, victoire et place, gains de la manche publiés pour le bandeau de fin
	onRoundEnd = function(participants, winner, scores)
		-- À part : une erreur des gains ne prive pas les joueurs de leurs stats de manche (sans attente, il s'exécute
		-- tout de suite, avant la destruction des personnages). Niveau de compte (#728) : XP d'après le bilan de chaque
		-- joueur mesuré par DollarGains, même au plafond de dollars ; missions du jour (#731) d'après le même bilan
		task.spawn(function()
			local summaries = DollarGains.onRoundEnd(participants, winner, scores)
			task.spawn(MissionService.onRoundEnd, summaries)
			LevelService.onRoundEnd(summaries)
		end)
		for _, participant in participants do
			if participant.player then
				StatsStore.recordRoundEnd(participant.player, winner ~= nil and winner.id == participant.id)
				Analytics.roundEnd(participant.player)
			end
		end
	end,
	-- Clip de la partie (#499) : chaque kill crédité est noté ; clip retenu diffusé avec le résultat, oublié à idle.
	-- Missions du jour (#731) en premier et à part : aucune erreur de l'un ne prive l'autre
	onKill = function(victim, killer, hit, streak)
		task.spawn(MissionService.onKill, victim, killer, hit, streak)
		HighlightService.onKill(victim, killer, hit)
	end,
	highlight = { take = HighlightService.take, reset = HighlightService.reset },
	-- Rotation des maps (#594) : map suivante mise en place après le bandeau et le clip (joué dans la map de la manche),
	-- avant le retour à idle qui autorise les apparitions
	beforeIdle = MapRotation.onRoundEnded,
	-- Vote de la map suivante (#721) : ouvert avec le bandeau, la gagnante remplace la map de la rotation
	mapVote = { open = MapVote.open, run = MapVote.run },
	-- Mise à prix (#825) : marqué publié aux clients (attribut, lu aussi par un joueur arrivé après) et annoncé ; prime
	-- de celui qui l'abat ajoutée au bilan de sa manche, payée en XP avec elle
	bounty = {
		changed = function(marked, streak)
			ReplicatedStorage:SetAttribute(BountyRules.ATTRIBUTE, if marked then marked.id else nil)
			if marked then
				bountyRmt:FireAllClients(BountyRules.markedMessage(marked, streak))
			end
		end,
		broken = function(victim, streak, killer)
			bountyRmt:FireAllClients(BountyRules.brokenMessage(victim, streak, killer))
			DollarGains.onBounty(killer, victim)
		end,
	},
})
MapVote.init({ remote = mapVoteRmt, forced = MapRotation.forced, onWinner = MapRotation.setNext })

-- Gains en dollars en jouant (#394, #736) : rien en entraînement ni hors manche active ; lignes [DollarGains] dans Studio
DollarGains.init({
	training = training,
	roundActive = RoundManager.isActive,
	-- Cette méthode permet de créditer un gain en jouant et de le compter dans l'économie des analytics (#527).
	credit = function(player: Player, amount: number): number?
		if amount <= 0 then
			-- Rien à créditer (plafond de manche, manche non jouée) : nil seulement si le solde ne peut pas changer
			return if WalletStore.canChange(player) then 0 else nil
		end
		local credited = WalletStore.addDollars(player, amount)
		if credited and credited > 0 then
			Analytics.playGain(player, credited, WalletStore.balance(player, WalletRules.DOLLARS))
		end
		return credited
	end,
	clock = os.clock,
	log = if RunService:IsStudio()
		then function(message: string)
			print("[DollarGains] " .. message)
		end
		else nil,
})

-- ── Gestion du cycle de vie des personnages ────────────────────────────────

-- ── Arme 3e personne (#5) ─────────────────────────────────────────────────

-- Outil dont le modèle 3P est actuellement attaché, par personnage.
local equippedTools: { [Model]: Tool } = setmetatable({}, { __mode = "k" }) :: any
local lastWeaponAction: { [Player]: number } = {}
local WEAPON_ACTION_MIN_INTERVAL = 0.05
-- Délai (s) entre la mort et la destruction du personnage, le temps que les clients le clonent en ragdoll (#102)
local CORPSE_HANDOFF_DELAY = 0.3

-- Cette méthode permet de lire l'arme, le viewmodel et le skin du modèle 3P d'un outil lorsqu'il est mis en main ou
-- préparé d'avance (skin équipé du joueur, #268 ; bots : d'origine).
local function gunSpecOf(char: Model, tool: Tool): (string, string, string?)
	local weaponName = tool:GetAttribute("WeaponName") or tool.Name
	local viewmodelName = tool:GetAttribute("ViewmodelName")
	local player = Players:GetPlayerFromCharacter(char)
	local skinId = if player then InventoryRules.skinOfTool(InventoryStore.equipped(player), tool.Name) else nil
	return weaponName,
		if type(viewmodelName) == "string" and viewmodelName ~= "" then viewmodelName else weaponName,
		skinId
end

-- Cette méthode permet d'attacher le modèle 3P lorsqu'un outil arrive dans le personnage (réserve du personnage,
-- Weapon3PStash, #607) ; les pièces propres de l'outil sont masquées pour ne pas doubler l'arme.
local function onToolEquipped(char: Model, tool: Tool)
	local gun = Weapon3PStash.equip(char, gunSpecOf(char, tool))
	if not gun then
		equippedTools[char] = nil
		return
	end
	equippedTools[char] = tool
	for _, inst in tool:GetDescendants() do
		if inst:IsA("BasePart") then
			inst.Transparency = 1
		end
	end
end

-- Cette méthode permet de suivre l'équipement d'armes d'un personnage (joueur ou bot) lorsqu'il spawn : début de la
-- durée d'equip vérifiée par le Validator (#175), modèle 3P attaché à l'équipement, retiré quand l'outil correspondant
-- quitte le personnage.
local function trackWeapon3P(participant: Participants.Participant, char: Model)
	-- Cette méthode permet de savoir si un equip de ce personnage compte pour le Validator lorsqu'il change : joueur
	-- seulement (bots exclus des contrôles), et personnage encore le sien (pas l'ancien corps du ragdoll).
	local function tracksEquip(): boolean
		return not participant.isBot and Participants.characterOf(participant) == char
	end
	-- Cette méthode permet de suivre un outil arrivé en main (equip) lorsqu'il est vu par le serveur ; un outil non
	-- possédé par un joueur (#267) est journalisé et retiré, sans equip ni modèle 3P.
	local function onToolAdded(tool: Tool)
		if not participant.isBot and not InventoryStore.ownsTool(participant, tool.Name) then
			CheatLog.report(
				participant,
				CheatLog.Category.INVENTORY,
				CheatLog.Severity.LOW,
				"outil non possédé en main : " .. tool.Name
			)
			-- Différé : détruire un enfant pendant son ChildAdded échoue (parent en cours de changement)
			task.defer(tool.Destroy, tool)
			return
		end
		if tracksEquip() then
			Validator.noteEquip(participant, tool, os.clock())
		end
		onToolEquipped(char, tool)
		if Participants.characterOf(participant) == char then
			-- Changement d'arme rejoué dans le clip de la partie (#499), skin compris
			local player = participant.player
			local skinId = if player then InventoryRules.skinOfTool(InventoryStore.equipped(player), tool.Name) else nil
			HighlightService.noteEquip(participant, tool.Name, skinId)
		end
	end
	for _, child in char:GetChildren() do
		if child:IsA("Tool") then
			onToolAdded(child)
		end
	end
	char.ChildAdded:Connect(function(child)
		if child:IsA("Tool") then
			onToolAdded(child)
		end
	end)
	char.ChildRemoved:Connect(function(child)
		if not child:IsA("Tool") then
			return
		end
		if tracksEquip() then
			Validator.noteUnequip(participant, child)
		end
		if Participants.characterOf(participant) == char and not char:FindFirstChildOfClass("Tool") then
			-- Mains vides pour le clip de la partie, sauf si l'arme suivante est déjà sortie
			HighlightService.noteEquip(participant, nil, nil)
		end
		if equippedTools[char] == child then
			equippedTools[char] = nil
			-- Rangé dans la réserve du personnage (#607) : le ressortir ne sera qu'un changement de parent
			Weapon3PStash.unequip(char)
		end
	end)
end

-- Cette méthode permet de savoir si un outil est une arme de mêlée (fiche WeaponConfig) lorsqu'une action de pose 3P
-- arrive du client.
local function isMeleeTool(tool: Tool): boolean
	local cfg = WeaponConfig.Weapons[tool:GetAttribute("WeaponName") or tool.Name]
	return cfg ~= nil and cfg.IsMelee == true
end

weaponActionRmt.OnServerEvent:Connect(function(player, action)
	if not CheatLog.admit(player, N.WEAPON_ACTION, action) then
		return
	end
	if action ~= "Shoot" then
		return
	end
	local char = player.Character
	if not char then
		return
	end
	local tool = equippedTools[char]
	if not tool then
		return
	end
	-- Tir d'une arme à distance : pose 3P jouée par le relais d'un ShotFired accepté (relayShot, #215), pas sur la
	-- parole du client. Seul le coup de couteau (manqué compris, sans remote de tir) passe encore par ici
	if action == "Shoot" and not isMeleeTool(tool) then
		return
	end
	-- En prison (#743) : pas de coup de couteau
	if PrisonService.blocksAttack(char) then
		return
	end
	local now = os.clock()
	if now - (lastWeaponAction[player] or 0) < WEAPON_ACTION_MIN_INTERVAL then
		return
	end
	lastWeaponAction[player] = now
	-- Coup de couteau (manqué compris) : la protection d'apparition tombe au premier coup (#288) ; geste du clip de la
	-- partie (#499), sans visée (direction de la racine)
	if action == "Shoot" then
		SpawnProtection.drop(char)
		Analytics.shot(player)
		local root = char:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			HighlightService.noteShot(Participants.fromPlayer(player), root.CFrame.LookVector, nil, false)
		end
	end
	-- Pose 3P seulement : l'ouïe des bots (#141) part des tirs acceptés par le serveur (relayShot, ShotFired, #156)
	WeaponThirdPerson.setAction(char, action)
end)

-- ── Tirs entendus par les autres clients (#156) ───────────────────────────

-- Cadence du dernier tir relayé, par tireur et par arme (ShotRelayRules)
local shotRelay = ShotRelayRules.new()

-- Cette méthode permet de relayer un tir à distance (joueur ou bot, touché ou manqué) aux autres clients lorsqu'il
-- part et que le serveur l'accepte (Validator, ShotRelayRules) : compté dans le chargeur (#215, shotTime du joueur
-- pour rattacher sa touche, #216), pose 3P de tir jouée chez tous ; celui d'un joueur est aussi entendu par les bots.
local function relayShot(
	participant: Participants.Participant,
	origin: Vector3,
	direction: Vector3,
	shotTime: number?
): boolean
	local char = Participants.characterOf(participant)
	local humanoid = char and char:FindFirstChildWhichIsA("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not char or not humanoid or humanoid.Health <= 0 or not (root and root:IsA("BasePart")) then
		return false
	end
	-- En prison (#743) : pas de tir, refusé sans journal (ni chargeur, ni son, ni pose)
	if PrisonService.blocksAttack(char) then
		return false
	end
	local tool = char:FindFirstChildOfClass("Tool")
	local weaponName = tool and (tool:GetAttribute("WeaponName") or tool.Name)
	if type(weaponName) ~= "string" then
		return false
	end
	local now = os.clock()
	if not Validator.isReadyToFire(participant, now, shotTime) then
		return false
	end
	if not ShotRelayRules.admit(shotRelay, participant, weaponName, origin, direction, root.Position, now) then
		return false
	end
	if shotTime then
		Validator.noteShotFired(participant, shotTime, now)
	end
	-- Premier tir accepté : la protection d'apparition du tireur tombe (#288)
	SpawnProtection.drop(char)
	-- Recul de l'arme 3P vu par les autres : seulement pour un tir accepté, à sa cadence (#215)
	WeaponThirdPerson.setAction(char, "Shoot")
	for _, recipient in ShotRelayRules.recipients(Players:GetPlayers(), participant.player) do
		shotFiredRmt:FireClient(recipient, char, weaponName, origin, direction)
	end
	if not participant.isBot then
		BotManager.hearShot(participant, root.Position)
	end
	-- Clip de la partie (#499) : tirs acceptés, visée du POV et sons du rejeu
	HighlightService.noteShot(participant, direction, shotTime)
	return true
end

-- ── Statistiques de visée (#178) : journal pour revue humaine, jamais de sanction ni de tir refusé ──────

local aimStats = AimStats.new()
-- Période (s) du résumé des statistiques de visée (console, et CheatLog pour les joueurs signalés).
local AIM_REPORT_INTERVAL = 120

-- Cette méthode permet d'écrire le résumé de visée d'un joueur lorsqu'il est produit (périodique ou fin de session) :
-- console pour tous, CheatLog (catégorie Aim, gravité faible) pour un joueur signalé (au départ : signalé un jour).
local function logAim(participant: Participants.Participant, entry: AimStats.Entry, final: boolean)
	print(
		string.format(
			"[AimStats] %s%s (%d) : %s",
			if final then "fin de session, " else "",
			entry.stats.name,
			entry.id,
			entry.line
		)
	)
	if entry.report then
		CheatLog.report(participant, CheatLog.Category.AIM, CheatLog.Severity.LOW, entry.line, CheatLog.Category.AIM)
	end
end

task.spawn(function()
	while true do
		task.wait(AIM_REPORT_INTERVAL)
		-- Une erreur ne doit pas arrêter les résumés suivants
		local ok, err = pcall(function()
			for _, entry in AimStats.periodic(aimStats) do
				-- Joueur retrouvé par Players, pas par le registre (qu'un départ en cours peut déjà avoir vidé) ; parti :
				-- son relevé final est fait par la clôture
				local player = Players:GetPlayerByUserId(entry.id)
				if player then
					logAim({ id = entry.id, name = player.Name, isBot = false, player = player }, entry, false)
				end
			end
		end)
		if not ok then
			warn("[AimStats] résumé périodique en échec :", err)
		end
	end
end)

-- Résumé final avant la clôture du bilan CheatLog (le signalement y entre) ; statistiques oubliées au départ. À
-- l'arrêt du serveur, tous les joueurs restants sont jugés ensemble, contre la même population, puis plus rien n'est
-- compté (pas de relevé partiel recréé par un tir pendant l'attente de l'arrêt).
CheatLog.onClosing(function(players, shuttingDown)
	local byId: { [number]: Player } = {}
	local ids = {}
	for _, player in players do
		byId[player.UserId] = player
		table.insert(ids, player.UserId)
	end
	for _, entry in AimStats.close(aimStats, ids) do
		local player = byId[entry.id]
		-- Participant reconstruit : celui du registre peut déjà être retiré (ordre des PlayerRemoving non garanti)
		logAim({ id = entry.id, name = player.Name, isBot = false, player = player }, entry, true)
	end
	if shuttingDown then
		AimStats.freeze(aimStats)
	end
end)

shotFiredRmt.OnServerEvent:Connect(function(player, origin, direction, shotTime)
	if not CheatLog.admit(player, N.SHOT_FIRED, origin, direction, shotTime) then
		return
	end
	local participant = Participants.fromPlayer(player)
	-- Compté après la décision du relais, qu'il ne change pas : un tir accepté (forme, cadence, chargeur) entre aux
	-- statistiques
	if relayShot(participant, origin, direction, shotTime) then
		Analytics.shot(player)
		-- Cap figé à l'arrivée du tir, avant sa touche (flick), retrouvée par shotTime (#216)
		local yaw, yawAt = CharacterSync.lastYaw(player)
		AimStats.noteShot(aimStats, participant, os.clock(), yaw, yawAt, shotTime)
	end
end)

-- Cette méthode permet d'oublier l'état de combat d'un participant (Validator, relais des tirs) lorsqu'il réapparaît
-- ou s'en va (joueur parti, bot retiré, #218) ; AimStats ignore les bots, CheatLog.onClosing clôt les joueurs.
local function forgetCombatState(participant: Participants.Participant)
	Validator.forget(participant)
	ShotRelayRules.forget(shotRelay, participant)
end

-- Boîte (X, Z) de chaque map : grille des zones de l'événement Mort (#527). Calculée une fois par map (statique, rangée
-- sans être détruite entre deux rounds, #594) dès qu'elle est jouée ou annoncée (#605), pas dans la frame d'une mort
local mapBounds: { [Instance]: AnalyticsRules.Bounds } = {}

-- Cette méthode permet de calculer la boîte (X, Z) d'une map lorsqu'elle est jouée ou annoncée pour le round suivant
-- (une fois par map, repère « srv boîte map » du MicroProfiler) ; nil pour une map qui n'est pas un modèle.
local function boundsOf(map: Instance): AnalyticsRules.Bounds?
	local known = mapBounds[map]
	if known or not map:IsA("Model") then
		return known
	end
	debug.profilebegin("srv boîte map")
	local center, size = map:GetBoundingBox()
	debug.profileend()
	local bounds = {
		minX = center.X - size.X / 2,
		maxX = center.X + size.X / 2,
		minZ = center.Z - size.Z / 2,
		maxZ = center.Z + size.Z / 2,
	}
	mapBounds[map] = bounds
	return bounds
end

-- Cette méthode permet de nommer la zone de la map où se trouve le personnage d'un participant lorsqu'une mort est
-- comptée (grille AnalyticsRules.zone, boîte englobante de la map jouée, « ? » sans personnage ni map).
local function deathZone(participant: Participants.Participant): string
	local char = Participants.characterOf(participant)
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return "?"
	end
	local map = MapSelection.current()
	return AnalyticsRules.zone(root.Position.X, root.Position.Z, if map then boundsOf(map) else nil)
end

-- Cette méthode permet d'appliquer les suites d'une mort (bot tueur replacé, stats persistantes) lorsqu'un personnage
-- meurt, ou qu'un joueur part par MENU PRINCIPAL juste après un coup reçu (#217).
local function onDeathCounted(participant: Participants.Participant, killer: Participants.Participant?)
	if killer then
		-- Un bot qui vient de tuer se replace (#141)
		BotManager.notifyKill(killer)
	end
	-- Analytics (#527) : première mort, premier kill, série sans kill, zone de la map (rien en entraînement)
	if participant.player or (killer and killer.player) then
		Analytics.death(
			participant.player,
			if killer then killer.player else nil,
			AnalyticsRules.deathCause(killer ~= nil, killer ~= nil and killer.isBot),
			deathZone(participant)
		)
	end
	-- Entraînement (#345) : une chute ne compte pas dans les stats
	if training then
		return
	end
	-- Crédits du kill (#394), tout de suite ; un bot tué rapporte aussi (BOT_KILL), un bot tueur rien
	DollarGains.onKill(killer, participant)
	-- Une mort infligée par un bot ne compte que dans le round (décision 6 de #133)
	local player = participant.player
	if player and ParticipantRules.countsInStats(participant.isBot, killer and killer.isBot) then
		StatsStore.recordDeath(player)
	end
	-- Le tueur joueur est crédité d'un kill sous la même règle (un bot tué ou tueur ne compte pas)
	if killer and killer.player and ParticipantRules.killCountsInStats(participant.isBot, killer.isBot) then
		StatsStore.recordKill(killer.player)
	end
end

-- Cette méthode permet de brancher le personnage d'un participant (joueur ou bot, #139) lorsqu'il apparaît : pièces
-- rangées dans le groupe des personnages (#312), arme 3P suivie, mort comptée dans le round (et dans les stats pour un
-- joueur), corps laissé aux clients le temps du ragdoll.
local function onParticipantCharacter(participant: Participants.Participant, char: Model, respawn: () -> ())
	CollisionGroups.assignCharacter(char)
	forgetCombatState(participant)
	trackWeapon3P(participant, char)
	-- Piste du clip de la partie (#499) : positions relayées par CharacterSync rattachées au participant
	HighlightService.track(participant, char)
	local humanoid = char:WaitForChild("Humanoid") :: Humanoid
	humanoid.Died:Connect(function()
		-- Avant le kill (série remise à zéro) et avant la destruction du corps (apparence gardée)
		HighlightService.onDeath(participant, char)
		local player = participant.player
		if player then
			-- En premier : une demande d'apparition est refusée pendant RESPAWN_DELAY (#171), même si la suite échoue
			SpawnManager.noteDeath(player)
			-- Fin du temps en vie de la manche (#394), avant le corps
			DollarGains.onDespawn(player, char)
		end
		local killer = RoundManager.onCharacterDied(participant, respawn)
		onDeathCounted(participant, killer)
		-- Pas tout de suite : les clients clonent le personnage pour en faire un ragdoll à la réception de PlayerDied (#102)
		task.delay(CORPSE_HANDOFF_DELAY, function()
			if Participants.characterOf(participant) == char then
				char:Destroy()
			end
		end)
	end)
end

local function onCharacterAdded(player: Player, char: Model)
	-- Tutoriel (#702) : hors de la manche, sans armes (sac vide), ni gains, ni piste du clip ; TutorialService le
	-- marque, l'habille et le place
	if TutorialService.isActive(player) then
		return
	end
	-- Sac rempli des seuls Tools possédés (#267), à chaque apparition : le StarterPack est vide
	task.spawn(InventoryStore.syncTools, player)
	-- Temps en vie dans la manche (#394, manche jouée sans kill) : de l'apparition à la mort (onParticipantCharacter) ou
	-- à la disparition du personnage (retour au menu, fin de manche)
	DollarGains.onSpawn(player, char)
	-- XP de la manche précédente effacée à l'apparition dans une manche active (#728) ; pendant la bannière de fin, la
	-- jauge la garde
	if RoundManager.isActive() then
		LevelService.onSpawn(player)
	end
	-- Analytics (#527) : apparition comptée si le personnage est gardé (une arrivée pendant la bannière de fin est
	-- détruite tout de suite par SpawnManager)
	task.defer(function()
		if char.Parent and player.Character == char then
			Analytics.spawned(player)
			-- Sorti du tutoriel (#702) : étape En partie de son funnel
			TutorialService.noteInGame(player)
		end
	end)
	char.Destroying:Connect(function()
		DollarGains.onDespawn(player, char)
	end)
	onParticipantCharacter(Participants.fromPlayer(player), char, function()
		-- Jamais par-dessus un personnage vivant ni un spawn en vol (#171)
		SpawnManager.respawn(player)
	end)
end

-- ── SpawnManager ──────────────────────────────────────────────────────────

-- Position des joueurs envoyée par leur client, validée et relayée ; mort par chute hors de la map (attribut
-- KillHeight de la map jouée) testée sur chaque position acceptée, et sur un joueur silencieux tombé dans le vide
KillZone.init()
-- Prison (#743, map qui en a une : Ski2) : la chute y envoie au lieu de tuer (hauteur de mort et règle du vide passent
-- toutes deux par KillZone.kill) ; téléports décidés par le serveur, jamais journalisés par l'anti-triche
PrisonService.init({
	teleportPlayer = CharacterSync.teleport,
	teleportBot = BotManager.teleport,
	setBotExit = BotManager.setExitWish,
	releaseBot = BotManager.releaseToGround,
})
KillZone.setRedirect(PrisonService.jail)
-- Tutoriel (#702) : zone construite avant CharacterSync, qui la compte dans la géométrie de l'anti-vol
TutorialService.init(tutorialRmt, {
	outfit = function(player)
		return InventoryRules.outfitOf(InventoryStore.equipped(player))
	end,
	teleport = CharacterSync.teleport,
	syncTools = InventoryStore.syncTools,
	isNewcomer = StatsStore.isNewcomer,
	analytics = Analytics.tutorialStep,
	isSpawning = SpawnManager.isSpawning,
})
-- Bruits de pas (#146) : détectés sur chaque position acceptée (joueurs et bots), relayés aux autres clients et
-- entendus par les bots
FootstepService.init(footstepRmt, function(char, feetPos, kind)
	local participant = Participants.fromCharacter(char)
	if participant then
		BotManager.hearFootstep(participant, feetPos)
		-- Pas rejoués par l'enregistreur de partie (#586)
		MatchRecorder.onFootstep(participant, kind)
	end
end)
CharacterSync.init(characterSyncRmt, movementCorrectionRmt, function(char: Model, pos: Vector3)
	-- Tutoriel (#702) : pas de mort par chute ni de pas entendus, retour au départ de l'étape s'il en sort
	if char:GetAttribute(TutorialRules.ATTRIBUTE) then
		TutorialService.onAccepted(char, pos)
		return
	end
	KillZone.check(char, pos)
	FootstepService.observe(char, pos)
end, { height = KillZone.height, kill = KillZone.kill })
-- Activité réelle de la manche (#401) : portée d'un joueur sur ses positions acceptées sans signalement
CharacterSync.setMoveListener(DollarGains.onMove)
-- Pistes du clip de la partie (#499) : toutes les positions acceptées, joueurs et bots
CharacterSync.setPositionListener(HighlightService.recordPosition)

-- Rejeu d'un parcours de mesure (#379, debug/PerfReplay) : replace le joueur sur un point de contrôle de la piste.
-- Seulement dans Studio ou pour le créateur du jeu publié (mêmes droits que l'overlay F3) ; les autres sont ignorés.
local perfRouteTeleportRmt = makeRemote(N.PERF_ROUTE_TELEPORT)
perfRouteTeleportRmt.OnServerEvent:Connect(function(player, pos)
	if not CheatLog.admit(player, perfRouteTeleportRmt.Name, pos) then
		return
	end
	local ownedByUser = game.CreatorType == Enum.CreatorType.User
	if not PerfRules.canUse(RunService:IsStudio(), player.UserId, game.CreatorId, ownedByUser) then
		return
	end
	CharacterSync.teleport(player, pos)
end)

-- Une map par round, tour à tour (#594) : seule la map jouée reste dans Workspace.Maps, les autres sont rangées avant
-- les premières apparitions ; DebugMap (Studio) en force une
MapRotation.init({
	isIdle = function()
		return RoundManager.getState() == "idle"
	end,
})
-- Boîte de la map jouée et de la suivante, calculée à l'avance pour les zones de mort (#605)
MapSelection.observe(30, function(map)
	boundsOf(map)
end)
MapSelection.observeNext(30, function(map)
	boundsOf(map)
end)

-- Règles de la demande (déjà vivant, spawn en vol, bannière de fin, délai depuis la mort) : SpawnRules (#171)
SpawnManager.init(spawnRmt, {
	roundState = RoundManager.getState,
	inTutorial = TutorialService.isActive,
	-- Tenue équipée (#521) : posée sur le personnage à son apparition, vue par tous
	outfit = function(player)
		return InventoryRules.outfitOf(InventoryStore.equipped(player))
	end,
	beforeSpawn = function(player)
		-- Démarrer le round si idle (1er joueur à cliquer Play)
		if RoundManager.getState() == "idle" then
			-- attribut Workspace RoundDuration : rounds courts pour suivre la mémoire sur plusieurs rounds (#95) ;
			-- entraînement (#345) : manche sans fin, qui garde la réapparition après une chute
			RoundManager.startRound(
				if training
					then nil
					else PerfRules.roundDuration(
						GameConfig.ROUND_DURATION,
						workspace:GetAttribute("RoundDuration")
					)
			)
		end
		-- Au classement dès l'apparition, retour du menu en partie compris (#157)
		RoundManager.addParticipant(Participants.fromPlayer(player))
		-- En partie pour son groupe (#523) : un membre du lobby n'attend plus cet hôte
		PartyService.noteInGame(player)
	end,
})

-- Retour au menu principal depuis le menu en partie (#157) : retiré du round (score, coups en attente) avant la
-- destruction de son personnage, qui ne compte donc pas comme une mort ; plus de réapparition jusqu'à JOUER.
-- Touché depuis moins de GameConfig.LEAVE_DEATH_WINDOW (#217) : le départ compte d'abord comme une mort, avec les
-- suites d'une mort normale (kill du dernier attaquant, kill feed, stats), sans ragdoll ni caméra de mort pour lui.
leaveRoundRmt.OnServerEvent:Connect(function(player)
	if not CheatLog.admit(player, N.LEAVE_ROUND) then
		return
	end
	local participant = Participants.fromPlayer(player)
	local died, killer = RoundManager.withdraw(participant)
	if died then
		onDeathCounted(participant, killer)
	end
	forgetCombatState(participant)
	SpawnManager.withdraw(player)
	-- Revenu au menu pendant le bandeau de fin : plus attendu pour le vote de map (#721)
	MapVote.forget(player)
	Analytics.leftRound(player)
	-- Revenu au menu pour son groupe (#523)
	PartyService.noteMenu(player)
end)

-- ── Combat : validation et attribution des dégâts ─────────────────────────

-- Cette méthode permet de lire le nom de l'arme en main du tireur lorsqu'une touche est attribuée (kill feed, #102).
local function weaponOf(attacker: Participants.Participant): string?
	local char = Participants.characterOf(attacker)
	local tool = char and equippedTools[char]
	if not tool then
		return nil
	end
	local name = tool:GetAttribute("WeaponName")
	return if type(name) == "string" and name ~= "" then name else tool.Name
end

-- Cette méthode permet d'attribuer une touche à son tireur (arme, tir à la tête) lorsqu'elle vise un participant.
local function recordHit(attacker: Participants.Participant, targetCharacter: Instance, isHeadshot: boolean)
	local target = Participants.fromCharacter(targetCharacter)
	if target then
		-- Protection d'apparition (TakeDamage l'ignore) : pas un coup reçu pour un départ par MENU PRINCIPAL (#217)
		local shielded = targetCharacter:FindFirstChildWhichIsA("ForceField") ~= nil
		RoundManager.recordDamage(attacker, target, weaponOf(attacker), isHeadshot, shielded)
	end
end

-- Cette méthode permet d'appliquer des dégâts déjà validés (tireur joueur ou bot) et de confirmer la touche à un
-- tireur joueur, seulement si les PV de la cible ont réellement baissé (le hitmarker ne s'affiche pas sinon).
local function applyHit(
	attacker: Participants.Participant,
	targetCharacter: Instance,
	damage: number,
	isHeadshot: boolean
): ("hit" | "kill")?
	local humanoid = targetCharacter:FindFirstChildWhichIsA("Humanoid") :: Humanoid?
	-- Corps encore en place (CORPSE_HANDOFF_DELAY) : une touche ne doit pas créditer la prochaine mort de la victime
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	recordHit(attacker, targetCharacter, isHeadshot)
	local healthBefore = humanoid.Health
	humanoid:TakeDamage(damage)
	local outcome = Validator.hitOutcome(healthBefore, humanoid.Health)
	local player = attacker.player
	if outcome and player then
		-- Kill : victime et position de la mort pour l'effet de kill du seul tireur (#727, KillEffect) ; même point que
		-- celui que vise le client (tête pour un tir à la tête, sinon torse), repli si la victime ne lui est pas parvenue
		if outcome == "kill" then
			local part = (isHeadshot and targetCharacter:FindFirstChild("Head"))
				or targetCharacter:FindFirstChild("UpperTorso")
				or targetCharacter:FindFirstChild("Torso")
				or targetCharacter:FindFirstChild("HumanoidRootPart")
			local deathAt = if part and part:IsA("BasePart") then part.Position else nil
			hitConfirmRmt:FireClient(player, true, isHeadshot, targetCharacter, deathAt)
		else
			hitConfirmRmt:FireClient(player, false, isHeadshot)
		end
		MatchRecorder.onHitConfirm(player, outcome == "kill", isHeadshot)
	end
	return outcome
end

-- Cette méthode permet de traiter le verdict du Validator lorsqu'une touche arrive : damage vaut nil si elle est refusée.
-- Renvoie le résultat des dégâts (nil si refusée ou sans effet : cible déjà morte, ForceField).
local function onHitVerdict(
	player: Player,
	remote: RemoteEvent,
	targetCharacter: Instance,
	damage: number?,
	isHeadshot: boolean
): ("hit" | "kill")?
	DebugPlaytest.onHitReceived(player, remote.Name, targetCharacter, damage)
	if damage then
		-- Touche acceptée, même sans ShotFired ni WeaponAction avant elle : la protection d'apparition tombe (#288).
		-- Personnage actuel : le rembobinage (PositionHistory.MAX_REWIND, 0,4 s) est bien plus court que RESPAWN_DELAY
		SpawnProtection.drop(player.Character)
		local outcome = applyHit(Participants.fromPlayer(player), targetCharacter, damage, isHeadshot)
		-- Activité réelle de la manche (#401) : seulement une touche qui a fait des dégâts (pas un corps, pas un
		-- ForceField)
		if outcome then
			DollarGains.onHit(player)
			Analytics.damage(player)
		end
		return outcome
	end
	return nil
end

meleeRmt.OnServerEvent:Connect(function(player, targetCharacter, attackKind, hitTime)
	if not CheatLog.admit(player, N.MELEE_DAMAGE, targetCharacter, attackKind, hitTime) then
		return
	end
	-- En prison (#743) : coup refusé sans journal (le client ne l'envoie pas)
	if PrisonService.blocksAttack(player.Character) then
		return
	end
	local damage =
		Validator.authorizeMelee(Participants.fromPlayer(player), targetCharacter, attackKind, os.clock(), hitTime)
	onHitVerdict(player, meleeRmt, targetCharacter, damage, false)
end)

-- Lignes de vue des tirs et des coups de mêlée (#174, #176) : raycast limité à la géométrie de la map jouée
-- (Workspace.Maps, en inclusion : personnages et objets mobiles ignorés). Le tir traverse les murs d'air et les grillages
-- (#292, même règle que le tir du client et des bots : rayon relancé derrière eux, MapGeometry.castThrough) ; la mêlée
-- garde toute la map, comme le coup du client (MeleeHitDetection).
-- Paramètres réutilisés tant que le dossier des maps est le même (reconstruits s'il est remplacé).
local sightParams: RaycastParams? = nil
local sightParamsMaps: Instance? = nil
local seeThroughMap: Instance? = nil
local seeThrough: ((Instance) -> boolean)? = nil
local warnedNoMaps = false

-- Cette méthode permet de lancer un rayon de ligne de vue sur la map lorsqu'un tir ou un coup est vérifié ; nil sans
-- Workspace.Maps (signalé une fois, la ligne de vue ne disparaît pas en silence).
local function sightCast(from: Vector3, delta: Vector3): RaycastResult?
	local maps = workspace:FindFirstChild("Maps")
	if not maps then
		if not warnedNoMaps then
			warnedNoMaps = true
			warn("[Validator] Workspace.Maps introuvable : ligne de vue des tirs non vérifiée")
		end
		return nil
	end
	if not sightParams or sightParamsMaps ~= maps then
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { maps }
		sightParams, sightParamsMaps = params, maps
	end
	return workspace:Raycast(from, delta, sightParams)
end

-- Cette méthode permet de tester la ligne de vue d'un tir lorsque le Validator la vérifie (#174) : murs d'air et
-- grillages de la map jouée traversés (#292).
local function isShotObstructed(from: Vector3, delta: Vector3): boolean
	local map = MapSelection.current()
	if not map then
		return sightCast(from, delta) ~= nil
	end
	if not seeThrough or seeThroughMap ~= map then
		seeThrough, seeThroughMap = MapGeometry.seeThrough(map), map
	end
	return MapGeometry.castThrough(sightCast, from, delta, seeThrough :: (Instance) -> boolean) ~= nil
end

-- Cette méthode permet de tester la ligne de vue d'un coup de mêlée lorsque le Validator la vérifie (#176) : toute la
-- map, murs d'air compris.
local function isMeleeObstructed(from: Vector3, delta: Vector3): boolean
	return sightCast(from, delta) ~= nil
end

-- Validation des tirs de joueurs (#174) : cible rembobinée sur l'historique de CharacterSync, échecs au journal
Validator.setShotWorld({
	-- Cette méthode permet de lire l'horloge serveur lorsqu'un tir est rembobiné (même horloge que l'historique).
	serverNow = function()
		return workspace:GetServerTimeNow()
	end,
	positionAt = CharacterSync.positionAt,
	isObstructed = isShotObstructed,
	isMeleeObstructed = isMeleeObstructed,
	-- Cette méthode permet de lire l'aller-retour réseau d'un joueur (s) lorsqu'on borne l'instant annoncé d'un tir ou
	-- d'un coup (#214) : mesuré par le moteur (Player:GetNetworkPing, même lecture que le ping du journal, #297), nil
	-- pour un bot ou en cas d'erreur.
	pingOf = function(attacker)
		local player = attacker.player
		return if player then CheatLog.pingOf(player) else nil
	end,
	-- Cette méthode permet de journaliser un contrôle de tir en échec lorsqu'il est constaté (catégorie Hitscan, compté
	-- par contrôle au journal et pour le décompte des violations fortes, #297).
	-- Catégorie Melee pour l'equip d'une arme de mêlée (#175), l'orientation et la ligne de vue d'un coup (#176).
	report = function(attacker, check, severity, detail, category)
		CheatLog.report(attacker, category or CheatLog.Category.HITSCAN, severity, detail, check)
	end,
	-- Touches et coups soumis aux contrôles : dénominateurs des taux du journal (#297)
	judged = CheatLog.judged,
})

-- Clip de la partie (#499) : pistes, tirs et notation des kills ; rien sur un serveur d'entraînement (manche sans fin)
HighlightService.init({
	enabled = not training,
	povRemote = highlightPovRmt,
	isActive = RoundManager.isActive,
	-- Cette méthode permet de lire l'outil en main d'un participant lorsqu'un kill est noté (viewmodel du clip).
	toolOf = function(participant)
		local char = Participants.characterOf(participant)
		return char and equippedTools[char]
	end,
	-- Cette méthode permet de lire le skin équipé sur l'outil d'un joueur lorsqu'un kill est noté (bots : d'origine).
	skinOf = function(participant, toolName)
		local player = participant.player
		return if player then InventoryRules.skinOfTool(InventoryStore.equipped(player), toolName) else nil
	end,
	-- Cette méthode permet de savoir si une racine est en l'air (aucun sol de la map sous les pieds) lorsqu'un kill est
	-- noté (surf, bhop).
	isAirborne = function(pos: Vector3): boolean
		return sightCast(pos, Vector3.new(0, -HighlightService.AIR_PROBE, 0)) == nil
	end,
})

-- Enregistreur de partie (#582) : toute la partie notée pour être rejouée dans Studio (Studio ou créateur du jeu
-- publié) ; tirs, armes, kills et morts relayés par le clip de la partie, même hors manche active
MatchRecorder.init({
	remote = matchRecordRmt,
	-- Cette méthode permet de lire le skin équipé sur l'outil d'un joueur lorsque l'enregistrement démarre (bots : d'origine).
	skinOf = function(participant, toolName)
		local player = participant.player
		return if player then InventoryRules.skinOfTool(InventoryStore.equipped(player), toolName) else nil
	end,
	-- Cette méthode permet de lire l'effet de tir équipé d'un joueur lorsqu'il est relevé (#586 ; bots : rayon ordinaire).
	styleOf = function(participant)
		local player = participant.player
		return if player then ShotEffectRules.styleOf(InventoryRules.effectOf(InventoryStore.equipped(player))) else nil
	end,
	-- Cette méthode permet de lire l'état, le temps restant et le classement de la manche lorsqu'ils sont relevés (#586).
	round = function()
		return RoundManager.getState(), RoundManager.getTimeLeft(), RoundManager.getScores()
	end,
})
HighlightService.setObserver(MatchRecorder)
-- Rejeu d'un enregistrement dans Studio (#582) : ServerStorage.MatchRecordings retiré hors de Studio
MatchReplayService.init()

hitscanRmt.OnServerEvent:Connect(function(player, targetCharacter, hitPart, origin, direction, hitPos, shotTime)
	if not CheatLog.admit(player, N.HITSCAN_DAMAGE, targetCharacter, hitPart, origin, direction, hitPos, shotTime) then
		return
	end
	-- En prison (#743) : touche refusée sans journal (le client ne tire pas)
	if PrisonService.blocksAttack(player.Character) then
		return
	end
	local participant = Participants.fromPlayer(player)
	local shot = { origin = origin, direction = direction, hitPos = hitPos, shotTime = shotTime }
	local damage, isHeadshot, linkedShotTime =
		Validator.authorizeHitscan(participant, targetCharacter, hitPart, os.clock(), shot)
	-- Le son du tir chez les autres (#156) ne part pas d'ici : chaque tir, touché ou manqué, arrive d'abord par ShotFired
	-- Statistiques de visée (#178), après coup et sans effet sur la touche : seulement une touche qui a fait des dégâts
	-- (pas un corps déjà mort), rattachée à son tir par le Validator (#216), flick mesuré sur sa direction validée
	if onHitVerdict(player, hitscanRmt, targetCharacter, damage, isHeadshot) then
		local flick = AimStats.noteHit(aimStats, participant, isHeadshot, os.clock(), direction, linkedShotTime)
		-- Notation du clip de la partie (#499) : le kill que donne cette touche compte le flick
		HighlightService.noteFlick(participant, flick)
		-- Taux de touches orphelines (#246) : un client qui n'envoie jamais ShotFired, violation moyenne (journal seul)
		local orphanDetail = AimStats.orphanAlert(aimStats, participant)
		if orphanDetail then
			CheatLog.report(
				participant,
				CheatLog.Category.HITSCAN,
				CheatLog.Severity.MEDIUM,
				orphanDetail,
				"orphanRate"
			)
		end
	end
end)

-- ── Bots (#133) : personnages serveur, sans client ────────────────────────

-- Pas de bots sur un serveur d'entraînement (#345) : BotManager n'est pas démarré (aucun bot, ni population automatique,
-- ni plan de navigation)
if not training then
	BotManager.init({
		onCharacter = onParticipantCharacter,
		-- Personnage préparé hors du jeu (#607) : modèle 3P de l'arme de départ construit d'avance dans sa réserve
		prepareWeapon = function(char: Model, tool: Tool)
			Weapon3PStash.prepare(char, gunSpecOf(char, tool))
		end,
		place = SpawnManager.place,
		relay = CharacterSync.relayBot,
		flushRelay = CharacterSync.flushBots,
		-- Touches d'un bot (#143) : même validation (arme en main, portée, cadence) et mêmes dégâts qu'un joueur
		hitscan = function(bot, targetCharacter, hitPart)
			-- En prison (#743) : pas de touche
			if PrisonService.blocksAttack(Participants.characterOf(bot)) then
				return nil
			end
			local damage, isHeadshot = Validator.authorizeHitscan(bot, targetCharacter, hitPart, os.clock())
			return if damage then applyHit(bot, targetCharacter, damage, isHeadshot) else nil
		end,
		melee = function(bot, targetCharacter)
			if PrisonService.blocksAttack(Participants.characterOf(bot)) then
				return nil
			end
			-- Geste du clip de la partie (#499), sans visée
			local botChar = Participants.characterOf(bot)
			local botRoot = botChar and botChar:FindFirstChild("HumanoidRootPart")
			if botRoot and botRoot:IsA("BasePart") then
				HighlightService.noteShot(bot, botRoot.CFrame.LookVector, nil, false)
			end
			local damage = Validator.authorizeMelee(bot, targetCharacter, "primary", os.clock())
			return if damage then applyHit(bot, targetCharacter, damage, false) else nil
		end,
		-- Tirs d'un bot entendus par les joueurs (#156), touchés ou manqués : même relais que ceux d'un joueur
		shotFired = function(bot, origin, direction)
			return relayShot(bot, origin, direction)
		end,
		forget = forgetCombatState,
		roundManager = RoundManager,
	})
end

-- ── Helper de playtest debug (#30) : Studio uniquement ─────────────────────

if RunService:IsStudio() then
	DebugPlaytest.init({
		roundManager = RoundManager,
		validator = Validator,
		-- Bots retirés pendant un run, pour un test déterministe (#144) ; entraînement (#345) : aucun bot à retirer, et la
		-- reprise de la population en ajouterait
		setBotsPaused = if training then function(_paused: boolean) end else BotManager.setPaused,
	})
end

-- ── Lifecycle joueurs ─────────────────────────────────────────────────────

local function setupPlayer(player: Player)
	-- Analytics (#527) : visite ouverte en premier (étape Arrivée), ancienneté connue une fois les stats chargées
	Analytics.playerAdded(player)
	Roles.setup(player)
	-- Préréglages de mouvement (#643) : seul un joueur autorisé (Studio, créateur du jeu publié) peut basculer ; son
	-- seau de distance couvre alors tous les préréglages (CharacterSync). Posé avant sa première position.
	local ownedByUser = game.CreatorType == Enum.CreatorType.User
	local canSwitch = MovementPresets.canSwitch(RunService:IsStudio(), player.UserId, game.CreatorId, ownedByUser)
	player:SetAttribute(MovementPresets.SWITCH_ATTRIBUTE, canSwitch)
	-- Après les rôles : l'inventaire d'un admin en dépend (#267)
	InventoryStore.setup(player)
	task.spawn(function()
		InventoryStore.load(player)
		-- Missions finies un jour passé et jamais récupérées (#731) : versées dès que l'inventaire est lu
		MissionService.settle(player)
	end)
	task.spawn(function()
		StatsStore.load(player)
		Analytics.setNewcomer(player, StatsStore.isNewcomer(player))
	end)
	if RunService:IsStudio() then
		for _, attribute in WalletStore.DEBUG_ATTRIBUTES do
			player:GetAttributeChangedSignal(attribute):Connect(function()
				WalletStore.applyDebug(player)
			end)
		end
		-- Niveau de compte (#728) : XP de debug créditée par la vraie transaction
		player:GetAttributeChangedSignal(LevelService.DEBUG_ATTRIBUTE):Connect(function()
			LevelService.applyDebug(player)
		end)
		player:GetAttributeChangedSignal(LevelService.DEBUG_FRAGMENTS_ATTRIBUTE):Connect(function()
			LevelService.applyDebugFragments(player)
		end)
		-- Missions du jour (#731) : remise à zéro, avancée ou récupération par la vraie transaction
		player:GetAttributeChangedSignal(MissionService.DEBUG_ATTRIBUTE):Connect(function()
			MissionService.applyDebug(player)
		end)
	end
	task.spawn(SettingsStore.load, player)
	RoundManager.addParticipant(Participants.fromPlayer(player))
	player.CharacterAdded:Connect(function(char)
		onCharacterAdded(player, char)
	end)
	if player.Character then
		onCharacterAdded(player, player.Character)
	end
end

-- Relevés mémoire du serveur : toujours actifs, la console serveur (F9) n'est lisible que par les développeurs du jeu.
MemoryTracker.enable()
MemoryTracker.snapshot("démarrage")
-- Sonde de coût du serveur (attribut Workspace PerfServer, #145) : inactive tant que l'attribut n'est pas posé
ServerPerf.init(function()
	return BotManager.count(), BotManager.aliveCount(), Validator.trackedCount()
end)

Players.PlayerAdded:Connect(setupPlayer)
Players.PlayerRemoving:Connect(function(player)
	-- Analytics (#527) : en premier, l'endroit où était le joueur est encore connu
	Analytics.playerRemoving(player)
	lastWeaponAction[player] = nil
	SpawnManager.forget(player)
	MapVote.forget(player)
	local participant = Participants.fromPlayer(player)
	forgetCombatState(participant)
	RoundManager.removeParticipant(participant)
	Participants.remove(participant)
	DollarGains.forget(player)
	-- départ d'un joueur : ses Instances et connexions doivent avoir disparu au relevé (cf. docs/performance.md)
	task.delay(5, MemoryTracker.snapshot, "départ de " .. player.Name)
end)

for _, player in Players:GetPlayers() do
	setupPlayer(player)
end
