local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BountyRules = require(ReplicatedStorage.Shared.BountyRules)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local HighlightClipRules = require(ReplicatedStorage.Shared.HighlightClipRules)
local MemoryTracker = require(ReplicatedStorage.Shared.MemoryTracker)
local PerfMarkers = require(ReplicatedStorage.Shared.PerfMarkers)
local ScoreRules = require(ReplicatedStorage.Shared.ScoreRules)
local LeaveRules = require(ServerScriptService.Server.LeaveRules)
local Participants = require(ServerScriptService.Server.Participants)

type Participant = Participants.Participant
-- Score d'un participant (joueur ou bot), envoyé tel quel aux clients (classement, préfixe BOT, écran de fin par id)
type Score = { id: number, name: string, isBot: boolean, kills: number, deaths: number }
-- Dernier coup reçu par une victime : tueur crédité, arme et tir à la tête affichés à la mort (#102), instant du coup
-- (os.clock) qui fait compter comme une mort un départ par MENU PRINCIPAL juste après (#217), nil si le coup n'a retiré
-- aucun PV (protection d'apparition)
-- `life` : morts de l'attaquant au moment du coup, pour savoir si sa vie est la même quand la victime tombe (#825)
type LastHit = { attackerId: number, weapon: string?, headshot: boolean, at: number?, life: number }

local RoundManager = {}

local state = "idle" -- "idle" | "active" | "result"
local timeLeft = 0
local scores: { [number]: Score } = {} -- par id de participant
local lastAttacker: { [number]: LastHit } = {} -- id de la victime → dernier coup reçu
-- Joueurs revenus au menu pendant le round (#157), par id : leur personnage retiré ne compte pas comme une mort
local withdrawn: { [number]: boolean } = {}

local roundStateRmt: RemoteEvent
local scoreUpdateRmt: RemoteEvent
local roundResultRmt: RemoteEvent
local playerDiedRmt: RemoteEvent

local timerConn: RBXScriptConnection?
-- Appelé à chaque fin de manche avec les participants en jeu et le vainqueur (nil sans vainqueur : aucun kill, égalité
-- parfaite en tête ou aucun participant) et leurs scores (classement, place des gains en dollars #736), branché par init
local roundEndHandler: ((participants: { Participant }, winner: Participant?, scores: { Score }) -> ())? = nil
-- Kill compté (tueur crédité), avec le dernier coup de la victime et la série du tueur sans mourir, celui-ci compris (0 :
-- kill arrivé après sa mort) : clip de la partie (#499), missions du jour (#731), branché par init
local killHandler: ((victim: Participant, killer: Participant, hit: LastHit, streak: number) -> ())? = nil
-- Appelé à la fin du résultat (bandeau puis clip de la partie, joué dans la map de la manche), juste avant le retour à
-- idle qui autorise les apparitions : rotation des maps (#594)
local beforeIdleHandler: (() -> ())? = nil
-- Marge (s) du filet de fin de vote : au-delà, la manche repasse idle même si le vote ne l'a pas rendue (#721)
local VOTE_FALLBACK_SLACK = 3
-- Clip de la partie (#499) : clip retenu pris à la fin de la manche (nil sans kill valide), oubli au retour à idle
export type Highlight = { take: () -> any, reset: () -> () }
local highlight: Highlight? = nil
-- Vote de la map suivante sur le bandeau de fin (#721), branché par init : `open` reçoit les participants en jeu et
-- renvoie l'ouverture jointe au résultat (nil sans vote) ; `run` appelle `done` une fois le vote fermé et la map
-- gagnante montrée. Sans vote, le bandeau dure GameConfig.RESULT_DURATION.
export type MapVote = { open: (participants: { Participant }) -> any?, run: (done: () -> ()) -> () }
local mapVote: MapVote? = nil
-- Mise à prix (#825), branchée par init : `changed` à chaque changement de marqué (nil : plus personne) avec sa série,
-- `broken` à la mort du marqué, avant `changed`, avec la série perdue et le tueur crédité (nil : chute, tueur parti)
export type Bounty = {
	changed: (marked: Participant?, streak: number) -> (),
	broken: (victim: Participant, streak: number, killer: Participant?) -> (),
}
local bounty: Bounty? = nil
local streaks = BountyRules.new() -- séries de kills sans mourir de la manche
local publishedMark: number? = nil -- dernier marqué annoncé par `changed`

-- ── helpers ────────────────────────────────────────────────────────────────

local function broadcastState()
	roundStateRmt:FireAllClients({ state = state, timeLeft = math.ceil(timeLeft) })
end

local function broadcastScores()
	scoreUpdateRmt:FireAllClients(scores)
end

local function ensureScore(participant: Participant): Score
	local id = participant.id
	if not scores[id] then
		scores[id] = { id = id, name = participant.name, isBot = participant.isBot, kills = 0, deaths = 0 }
		broadcastScores()
	end
	return scores[id]
end

-- Cette méthode permet de lister les participants en jeu et leurs scores lorsqu'une manche se termine : personnage sur la
-- map ou déjà mort dans la manche (pas un joueur resté au menu) ; non triés, l'issue ne dépend pas de leur ordre.
local function inPlay(): ({ Participant }, { Score })
	local participants: { Participant } = {}
	local inPlayScores: { Score } = {}
	for id, score in scores do
		local participant = Participants.get(id)
		if participant and (score.deaths > 0 or Participants.characterOf(participant) ~= nil) then
			table.insert(participants, participant)
			table.insert(inPlayScores, score)
		end
	end
	return participants, inPlayScores
end

-- Cette méthode permet d'annoncer le marqué lorsqu'il a changé depuis la dernière annonce (nouveau, dépassé, mort,
-- parti) ; à part : une erreur de l'annonce ne bloque pas la manche.
local function publishMark()
	local id = streaks.marked
	if id == publishedMark then
		return
	end
	publishedMark = id
	if bounty then
		local marked = if id then Participants.get(id) else nil
		task.spawn(bounty.changed, marked, if id then BountyRules.streakOf(streaks, id) else 0)
	end
end

-- Cette méthode permet d'oublier toutes les séries et le marqué lorsqu'une manche commence ou se termine.
local function resetStreaks()
	streaks = BountyRules.new()
	publishMark()
end

-- Cette méthode permet de savoir si un participant est en vie lorsqu'un kill lui est crédité : un kill qui arrive après
-- sa mort (victime touchée avant, tombée ensuite) n'entre pas dans sa série suivante.
local function isAlive(participant: Participant): boolean
	local character = Participants.characterOf(participant)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

-- ── round lifecycle ────────────────────────────────────────────────────────

local function endRound()
	if timerConn then
		timerConn:Disconnect()
		timerConn = nil
	end
	state = "result"
	-- Mise à prix (#825) : plus de marqué pendant le bandeau de fin, sans annonce de chute
	resetStreaks()

	-- Joueurs restés au menu exclus du podium comme du vainqueur (#295) ; le client résout le nom du vainqueur dans
	-- `scores`. Avant la destruction des personnages, qui sortirait les vivants de `inPlay`.
	local participants, inPlayScores = inPlay()
	local outcome, winnerId = ScoreRules.outcome(inPlayScores)
	-- Clip de la partie (#499), diffusé une fois avec le résultat ; une erreur ne bloque pas la fin de manche
	local clip = nil
	if highlight then
		local ok, taken = pcall(highlight.take)
		if ok then
			clip = taken
		else
			warn("[RoundManager] clip de la partie indisponible : " .. tostring(taken))
		end
	end
	-- Vote de la map suivante (#721), ouvert avec le bandeau ; une erreur le saute (bandeau de durée fixe)
	local vote = nil
	if mapVote then
		local ok, opened = pcall(mapVote.open, participants)
		if ok then
			vote = opened
		else
			warn("[RoundManager] vote de map indisponible : " .. tostring(opened))
		end
	end
	roundResultRmt:FireAllClients({
		outcome = outcome,
		winnerId = winnerId,
		scores = inPlayScores,
		clip = clip,
		vote = vote,
	})
	-- Stats persistantes (#296)
	if roundEndHandler then
		-- À part : une erreur du handler ne bloque pas la fin de manche (personnages détruits, retour à idle)
		task.spawn(roundEndHandler, participants, if winnerId then Participants.get(winnerId) else nil, inPlayScores)
	end

	-- Personnages détruits (joueurs et bots) : les clients en jeu enchaînent après la bannière (#300), par une demande
	-- d'apparition répondue "result" jusqu'au retour à idle, puis acceptée (beforeSpawn démarre la manche suivante)
	for _, participant in Participants.all() do
		local character = Participants.characterOf(participant)
		if character then
			character:Destroy()
		end
	end

	-- Cette méthode permet de remettre la manche à idle (map suivante en place) lorsque le résultat est fini ; une seule
	-- fois, même si la fin du vote et le filet de sécurité l'appellent tous les deux.
	local finished = false
	local function finish()
		if finished then
			return
		end
		finished = true
		-- Map suivante en place avant toute apparition (#594) ; une erreur ne bloque pas le retour à idle
		if beforeIdleHandler then
			local ok, err = pcall(beforeIdleHandler :: () -> ())
			if not ok then
				warn("[RoundManager] changement de map impossible : " .. tostring(err))
			end
		end
		state = "idle"
		scores = {}
		lastAttacker = {}
		withdrawn = {}
		if highlight then
			highlight.reset()
		end
		broadcastState()
		-- personnages détruits depuis RESULT_DURATION : ce qui reste d'un round à l'autre est candidat à une fuite
		MemoryTracker.snapshot("fin de round")
	end

	-- Même durée que la bannière et le clip des clients : une seule source, HighlightClipRules. Avec un vote (#721), le
	-- bandeau dure jusqu'à sa fermeture (annoncée aux clients par le remote MapVote), puis le clip seul est attendu.
	local clipPhase = HighlightClipRules.clipPhase(clip and clip.duration)
	if vote and mapVote then
		local ok, err = pcall(mapVote.run, function()
			task.delay(clipPhase, finish)
		end)
		if ok then
			-- Filet : si la fermeture du vote échoue plus tard (erreur dans son thread), la manche repasse quand même idle
			task.delay(
				GameConfig.MAP_VOTE_DURATION + GameConfig.MAP_VOTE_REVEAL + VOTE_FALLBACK_SLACK + clipPhase,
				finish
			)
			return
		end
		warn("[RoundManager] vote de map interrompu : " .. tostring(err))
	end
	task.delay(HighlightClipRules.resultDuration(clip and clip.duration), finish)
end

-- Cette méthode permet de démarrer une manche lorsque le premier joueur demande à apparaître ; sans durée, la manche ne
-- finit jamais (serveur d'entraînement, #345) : pas de timer, de bannière de fin ni de stats de manche.
function RoundManager.startRound(duration: number?)
	if state == "active" then
		return
	end
	state = "active"
	timeLeft = duration or 0
	resetStreaks()
	-- base de comparaison du round, avant l'apparition de son premier personnage (cf. docs/performance.md)
	MemoryTracker.snapshot(
		if duration then string.format("début de round (%d s)", duration) else "début de manche sans fin"
	)
	broadcastState()
	broadcastScores()
	if not duration then
		return
	end

	local lastBroadcastSecond = math.ceil(timeLeft)

	timerConn = RunService.Heartbeat:Connect(PerfMarkers.wrap("srv round", function(dt)
		if state ~= "active" then
			if timerConn then
				timerConn:Disconnect()
				timerConn = nil
			end
			return
		end
		timeLeft = timeLeft - dt
		if timeLeft <= 0 then
			timeLeft = 0
			endRound()
			return
		end
		local currentSecond = math.ceil(timeLeft)
		if currentSecond ~= lastBroadcastSecond then
			lastBroadcastSecond = currentSecond
			broadcastState()
		end
	end))
end

-- ── combat recording ───────────────────────────────────────────────────────

-- Cette méthode permet de retenir le dernier coup porté à une victime (tireur, arme, tir à la tête) lorsqu'une touche
-- est validée ; c'est lui qui désigne le tueur à la mort.
function RoundManager.recordDamage(
	attacker: Participant,
	victim: Participant,
	weapon: string?,
	headshot: boolean?,
	shielded: boolean?
)
	if victim and attacker ~= victim then
		-- Coup absorbé par la protection d'apparition : tueur désigné quand même, mais pas un coup reçu (#217)
		local at = if shielded then nil else os.clock()
		local score = scores[attacker.id]
		lastAttacker[victim.id] = {
			attackerId = attacker.id,
			weapon = weapon,
			headshot = headshot == true,
			at = at,
			life = if score then score.deaths else 0,
		}
	end
end

-- Cette méthode permet de lire la position de la racine d'un participant lorsqu'on décrit sa mort (nil sans personnage).
local function rootPosition(participant: Participant?): Vector3?
	local char = participant and Participants.characterOf(participant)
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	return root and root.Position
end

-- Cette méthode permet d'annoncer une mort à tous les clients (écran du tué, kill feed, corps) lorsqu'elle est comptée ;
-- noms et drapeaux bot inclus, le client ne trouvant pas de Player pour un bot ; direction = du tueur vers la victime.
local function announceDeath(victim: Participant, hit: LastHit?, killer: Participant?)
	local position = rootPosition(victim)
	local killerPos = rootPosition(killer)
	local direction = nil
	if position and killerPos and (position - killerPos).Magnitude > 0.01 then
		direction = (position - killerPos).Unit
	end
	playerDiedRmt:FireAllClients({
		victimId = victim.id,
		victimName = victim.name,
		victimIsBot = victim.isBot,
		killerId = killer and killer.id,
		killerName = killer and killer.name,
		killerIsBot = killer ~= nil and killer.isBot,
		weapon = hit and hit.weapon,
		headshot = hit ~= nil and hit.headshot,
		position = position,
		direction = direction,
	})
end

-- Cette méthode permet de compter la mort d'un participant et le kill de son dernier attaquant lorsqu'un round est
-- actif ; elle renvoie le tueur crédité (nil pour une chute, ou un tueur parti depuis).
local function recordDeath(victim: Participant): Participant?
	if state ~= "active" then
		return nil
	end

	local victimId = victim.id
	local victimScore = scores[victimId]
	if not victimScore then
		return nil
	end
	victimScore.deaths += 1

	local hit = lastAttacker[victimId]
	lastAttacker[victimId] = nil
	local brokenStreak = BountyRules.endStreak(streaks, victimId)
	local killer = if hit and hit.attackerId ~= victimId then Participants.get(hit.attackerId) else nil
	local killerStreak = 0

	if killer and hit then
		local as = scores[killer.id]
		if as then
			as.kills += 1
			-- Coup porté avant sa propre mort : le kill compte, pas dans la série de sa vie suivante
			if hit.life == as.deaths and isAlive(killer) then
				BountyRules.onKill(streaks, killer.id)
				killerStreak = BountyRules.streakOf(streaks, killer.id)
			end
		end
	end

	broadcastScores()
	announceDeath(victim, hit, killer)
	-- Mise à prix (#825) : chute du marqué annoncée avant le marqué suivant
	if brokenStreak and bounty then
		task.spawn(bounty.broken, victim, brokenStreak, killer)
	end
	publishMark()
	-- Après l'annonce : une erreur de la notation ne prive pas les clients du kill feed
	if killer and hit and killHandler then
		task.spawn(killHandler, victim, killer, hit, killerStreak)
	end
	return killer
end

-- Cette méthode permet de compter la mort d'un participant et de programmer sa réapparition lorsqu'il meurt ; elle
-- renvoie le tueur crédité, pour décider si la mort compte dans les stats persistantes (ParticipantRules.countsInStats).
function RoundManager.onCharacterDied(victim: Participant, respawn: () -> ()): Participant?
	-- Personnage d'un joueur revenu au menu : ni mort, ni score recréé, ni réapparition
	if withdrawn[victim.id] then
		return nil
	end
	ensureScore(victim)
	local killer = recordDeath(victim)

	task.delay(GameConfig.RESPAWN_DELAY, function()
		if state == "active" and Participants.isRegistered(victim) then
			respawn()
		end
	end)
	return killer
end

-- ── participant lifecycle ──────────────────────────────────────────────────

-- Cette méthode permet d'inscrire un participant (joueur ou bot) au classement lorsqu'il entre dans le jeu ou qu'un
-- joueur relance une partie depuis le menu (ses kills comptent dès son apparition).
function RoundManager.addParticipant(participant: Participant)
	withdrawn[participant.id] = nil
	ensureScore(participant)
	broadcastScores()
end

-- Cette méthode permet de retirer un participant du classement lorsqu'il quitte le jeu ; le round s'arrête quand il
-- ne reste plus aucun joueur (des bots seuls ne le font pas durer).
function RoundManager.removeParticipant(participant: Participant)
	scores[participant.id] = nil
	lastAttacker[participant.id] = nil
	withdrawn[participant.id] = nil
	BountyRules.endStreak(streaks, participant.id)
	publishMark()
	broadcastScores()
	if state == "active" and #Players:GetPlayers() == 0 then
		if timerConn then
			timerConn:Disconnect()
			timerConn = nil
		end
		state = "idle"
		scores = {}
		resetStreaks()
		if highlight then
			highlight.reset()
		end
	end
end

-- Cette méthode permet de retirer du round un joueur revenu au menu (#157) comme un départ (score effacé, coups oubliés,
-- disparition non comptée) ; touché juste avant (#217, LeaveRules) : mort comptée d'abord, renvoie true et le tueur.
function RoundManager.withdraw(participant: Participant): (boolean, Participant?)
	local id = participant.id
	local died, killer = false, nil
	local ownHit = lastAttacker[id]
	if
		state == "active"
		and not withdrawn[id]
		and ownHit
		and LeaveRules.countsAsDeath(
			ownHit.at,
			os.clock(),
			GameConfig.LEAVE_DEATH_WINDOW,
			Participants.get(ownHit.attackerId) ~= nil
		)
	then
		ensureScore(participant)
		killer = recordDeath(participant)
		died = true
	end
	withdrawn[id] = true
	scores[id] = nil
	lastAttacker[id] = nil
	BountyRules.endStreak(streaks, id)
	publishMark()
	for victimId, hit in lastAttacker do
		if hit.attackerId == id then
			lastAttacker[victimId] = nil
		end
	end
	broadcastScores()
	return died, killer
end

-- ── accessors ──────────────────────────────────────────────────────────────

function RoundManager.getState(): string
	return state
end

function RoundManager.isActive(): boolean
	return state == "active"
end

-- Cette méthode permet de lire le temps restant de la manche (s, non arrondi) lorsque l'enregistreur de partie relève
-- le timer (#586).
function RoundManager.getTimeLeft(): number
	return timeLeft
end

-- Cette méthode permet de lire le classement de la manche (par id de participant, en lecture seule) lorsque
-- l'enregistreur de partie le relève (#586).
function RoundManager.getScores(): { [number]: Score }
	return scores
end

-- ── init ───────────────────────────────────────────────────────────────────

function RoundManager.init(remotes: {
	roundState: RemoteEvent,
	scoreUpdate: RemoteEvent,
	roundResult: RemoteEvent,
	playerDied: RemoteEvent,
	onRoundEnd: ((participants: { Participant }, winner: Participant?, scores: { Score }) -> ())?,
	onKill: ((victim: Participant, killer: Participant, hit: LastHit, streak: number) -> ())?,
	highlight: Highlight?,
	beforeIdle: (() -> ())?,
	mapVote: MapVote?,
	bounty: Bounty?,
})
	roundStateRmt = remotes.roundState
	scoreUpdateRmt = remotes.scoreUpdate
	roundResultRmt = remotes.roundResult
	playerDiedRmt = remotes.playerDied
	roundEndHandler = remotes.onRoundEnd
	killHandler = remotes.onKill
	highlight = remotes.highlight
	beforeIdleHandler = remotes.beforeIdle
	mapVote = remotes.mapVote
	bounty = remotes.bounty
end

return RoundManager
