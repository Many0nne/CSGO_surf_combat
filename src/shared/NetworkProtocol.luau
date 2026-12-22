local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Protocol = {}

Protocol.Names = {
	-- Combat (créés par init.server)
	MELEE_DAMAGE = "MeleeDamage",
	HITSCAN_DAMAGE = "HitscanDamage",
	-- Hitmarker (#44) : serveur → tireur, touche confirmée (arguments : cible morte, tir à la tête) ; pour un kill, aussi
	-- le personnage de la victime et la position de sa mort (effet de kill du seul tireur, #727, KillEffect)
	HIT_CONFIRM = "HitConfirm",
	-- Tir entendu par les autres (#156) : client → serveur à chaque tir à distance, touché ou manqué (origine,
	-- direction, instant du tir : la touche s'y rattache, #216), compté dans le chargeur serveur (#215), puis serveur →
	-- autres clients (personnage du tireur, nom de l'arme, origine, direction), tirs de bots compris ; le client joue
	-- le son de l'arme en 3D sur l'arme 3P du tireur (RemoteShotSounds), le serveur pose le recul 3P
	SHOT_FIRED = "ShotFired",
	-- Jeu
	REQUEST_SPAWN = "RequestSpawn",
	ROUND_STATE = "RoundState",
	SCORE_UPDATE = "ScoreUpdate",
	-- Fin de manche (#295) : serveur → tous, { outcome = "winner" | "tie" | "none", winnerId, scores } ; `scores` liste les
	-- participants en jeu (pas ceux restés au menu), chacun avec son id ; le client y résout le nom du vainqueur ; `clip` :
	-- meilleure action de la partie (#499, HighlightClipRules.Clip), absente sans kill valide ; `vote` : ouverture du vote de
	-- la map suivante (#721, MapVoteRules.readOpening), absente sans vote
	ROUND_RESULT = "RoundResult",
	-- Vote de la map suivante (#721), cf. server/MapVote : client → serveur (nom de la map choisie, changeable tant que le
	-- vote est ouvert), puis serveur → tous (MapVoteRules.readMessage : compteurs à jour, map gagnante à la fermeture)
	MAP_VOTE = "MapVote",
	-- Clip de la partie (#499), cf. server/HighlightService : serveur → tireur d'un kill record (numéro de la demande,
	-- début et fin de chaque fenêtre voulue à plat, horloge serveur), puis client → serveur (même numéro, tampon caméra
	-- de ces fenêtres en série HighlightClipRules.CAMERA_SCALES) ; le clip retenu part ensuite à tous dans RoundResult (`clip`)
	HIGHLIGHT_POV = "HighlightPov",
	PLAYER_DIED = "PlayerDied",
	-- Mise à prix (#825) : serveur → tous, annonce (BountyRules.Message) au marquage et à la mort du marqué ; le marqué
	-- en cours est publié à part, dans l'attribut BountyRules.ATTRIBUTE de ReplicatedStorage
	BOUNTY = "Bounty",
	-- Retour au menu principal depuis le menu en partie (#157) : client → serveur, sans argument ; le serveur retire le
	-- joueur du round (score de la manche, personnage, réapparition), cf. server/init.server
	LEAVE_ROUND = "LeaveRound",
	-- Position des personnages (#75), UnreliableRemoteEvent : client → serveur (position, cap, numéro de la dernière
	-- correction appliquée) à NET_SYNC_RATE, puis serveur → autres clients (joueur, position, cap, horodatage
	-- serveur), cf. server/CharacterSync
	CHARACTER_SYNC = "CharacterSync",
	-- Correction de position (#172), RemoteEvent fiable serveur → client (personnage, dernière position acceptée,
	-- numéro) : le client s'y replace, vitesse nulle, et joint le numéro à ses paquets CharacterSync suivants
	MOVEMENT_CORRECTION = "MovementCorrection",
	-- Bruits de pas (#146), UnreliableRemoteEvent serveur → clients sauf l'auteur (personnage, position des pieds,
	-- "step" | "land") : pas détectés sur les positions acceptées des joueurs et des bots, cf. server/FootstepService
	FOOTSTEP = "Footstep",
	-- Arme 3e personne (#5) : client → serveur, action visuelle ("Shoot") ; "Shoot" n'est plus suivi que
	-- pour le couteau (le tir d'une arme à distance passe par ShotFired, #215)
	WEAPON_ACTION = "WeaponAction",
	-- Feedback
	SEND_FEEDBACK = "SendFeedback",
	FEEDBACK_ACK = "FeedbackAck",
	-- Réglages du joueur (#100), cf. server/SettingsStore : RemoteFunction client → serveur (réglages sauvegardés),
	-- puis RemoteEvent client → serveur à chaque changement (réglages complets, validés par le serveur)
	GET_SETTINGS = "GetSettings",
	SAVE_SETTINGS = "SaveSettings",
	-- Équipement (#280), cf. server/InventoryStore : client → serveur depuis l'accueil (emplacement, id de l'arme, id du
	-- skin ou "" pour d'origine) ; le serveur valide, applique et publie l'attribut `EquippedItems` du Player
	EQUIP_ITEM = "EquipItem",
	-- Ouverture d'une caisse du shop (#332), cf. server/CrateService : RemoteFunction client → serveur (id de la caisse),
	-- réponse { ok, reason?, skinId?, rarity?, added? } ; ouverture de test gratuite, réservée à l'admin et à Studio
	OPEN_CRATE = "OpenCrate",
	-- Achat d'une caisse du shop (#393), cf. server/CrateService : RemoteFunction client → serveur (id de la caisse),
	-- réponse après l'écriture { ok, reason?, skinId?, rarity?, added?, refund? } ; prix et tirage décidés par le serveur
	BUY_CRATE = "BuyCrate",
	-- Ouverture d'une caisse de palier du niveau de compte (#728), cf. server/LevelService : RemoteFunction client →
	-- serveur (id de la caisse affichée au shop), réponse après l'écriture comme BuyCrate, ou { ok = false, reason =
	-- "none" } sans caisse de cette gamme à ouvrir ; gratuite, tirage décidé par le serveur
	OPEN_TIER_CRATE = "OpenTierCrate",
	-- Achat d'une tenue de personnage au portant du shop (#543), cf. server/OutfitService : RemoteFunction client →
	-- serveur (id de la tenue), réponse après l'écriture { ok, reason?, outfitId?, rarity?, price? } ; prix lu par le serveur
	BUY_OUTFIT = "BuyOutfit",
	-- Achat d'un pack de crédits en Robux (#395), cf. server/ReceiptService : RemoteFunction client → serveur (id du pack),
	-- réponse { ok, reason? } ; le serveur ouvre le prompt Roblox (refusé à un joueur restreint), les crédits arrivent
	-- par ProcessReceipt (attribut `Credits`)
	BUY_CREDIT_PACK = "BuyCreditPack",
	-- Missions du jour (#731), cf. server/MissionService : RemoteFunction client → serveur (id de la mission finie à
	-- récupérer), réponse après l'écriture { ok, reason?, dollars?, xp?, crates? } ; avancée, jour et montants décidés par
	-- le serveur, une fois par mission et par jour UTC
	CLAIM_MISSION = "ClaimMission",
	-- Helper de playtest debug (#30) : créé uniquement dans Studio (RunService:IsStudio()), jamais en jeu publié
	DEBUG_PLAYTEST = "DebugPlaytest",
	-- Rejeu d'un parcours de mesure (#379) : client → serveur (position du point de contrôle) ; le serveur y replace le
	-- personnage par une correction (CharacterSync.teleport). Refusé sauf dans Studio ou pour le créateur du jeu publié
	PERF_ROUTE_TELEPORT = "PerfRouteTeleport",
	-- Enregistreur de partie (#582), cf. server/MatchRecorder : client → serveur ("start", "stop"), puis serveur → client
	-- qui enregistre ("started", "chunk" avec un morceau JSON, "stopped", "refused"). Refusé sauf dans Studio ou pour le
	-- créateur du jeu publié (PerfRules.canUse)
	MATCH_RECORD = "MatchRecord",
	-- Mode entraînement (#345), cf. server/TrainingService : client → serveur ("join" depuis APPRENDRE, "leave" depuis le
	-- serveur d'entraînement), puis serveur → client (réponse, TrainingRules.Status) ; le serveur téléporte le joueur
	TRAINING = "Training",
	-- Tutoriel jouable (#702), cf. server/TutorialService : client → serveur (TutorialRules.RESET : repartir du départ de
	-- l'étape), serveur → client (TutorialRules.START : entrée dans le tutoriel ; TutorialRules.STAGE : placé au départ
	-- d'une étape), avec l'étape
	TUTORIAL = "Tutorial",
	-- Analytics (#527), cf. server/analytics/Analytics : client → serveur, écran courant du joueur (une valeur de
	-- AnalyticsRules.SCREENS) envoyé à chaque changement ; le serveur en tire les funnels et l'endroit d'un départ
	ANALYTICS_SCREEN = "AnalyticsScreen",
	-- Lobby entre amis (#523), cf. server/PartyService : client → serveur (PartyRules.REQUESTS : lobby ouvert ou quitté,
	-- LANCER, QUITTER LE GROUPE, REJOINDRE un ami, avec l'id de l'ami ou 0), puis serveur → client (PartyRules.GO : l'hôte a
	-- lancé ; PartyRules.JOINED : entré dans le groupe d'un ami ; ou un statut de REJOINDRE). Le groupe de chaque joueur
	-- est publié dans les attributs du Player (PartyRules.*_ATTRIBUTE)
	PARTY = "Party",
	-- Chat (#541), cf. server/ChatService : les messages passent par TextChatService ; une commande admin (/mute,
	-- /unmute, /kick) part par CHAT_COMMAND, client → serveur (texte de la ligne), jamais comme message, puis le retour
	-- revient par CHAT_NOTICE, serveur → admin (gabarit français de ChatRules.Notice, table d'arguments)
	CHAT_COMMAND = "ChatCommand",
	CHAT_NOTICE = "ChatNotice",
}

function Protocol.getRemote(name: string): RemoteEvent
	return ReplicatedStorage:WaitForChild(name, 15) :: RemoteEvent
end

return Protocol
