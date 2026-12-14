-- Vote des joueurs pour la map du round suivant (#721), côté serveur. Ouvert par RoundManager avec le bandeau de fin de
-- manche (toutes les maps du jeu, dans l'ordre de GameConfig.MAP_ROTATION), il dure au plus GameConfig.MAP_VOTE_DURATION
-- secondes et se ferme plus tôt quand chaque joueur humain en jeu a voté (ou est parti). Les votes arrivent par le
-- remote MapVote (nom de la map), contrôlés par CheatLog.admit (RemoteGuard : type et débit), puis par
-- MapVoteRules.cast (vote ouvert, joueur attendu, map proposée). La gagnante devient la map suivante
-- (MapRotation.setNext), montrée GameConfig.MAP_VOTE_REVEAL secondes sur le bandeau avant la suite (clip, échange).
-- Pas de vote sans joueur humain en jeu, avec une seule map, ou avec DebugMap dans Studio. Sortie [MapVote] : ouverture,
-- fermeture (durée mesurée, raison), map gagnante.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local MapSelection = require(ReplicatedStorage.Shared.MapSelection)
local MapVoteRules = require(ReplicatedStorage.Shared.MapVoteRules)
local CheatLog = require(ServerScriptService.Server.CheatLog)
local Participants = require(ServerScriptService.Server.Participants)

type Participant = Participants.Participant

local MapVote = {}

local remote: RemoteEvent
-- Map forcée (DebugMap, Studio) et map retenue sans vote, branchées par init (MapRotation)
local forced: () -> string? = function()
	return nil
end
local onWinner: (string) -> () = function(_name: string) end

local current: MapVoteRules.Vote? = nil
local openedAt = 0
-- Fin du vote attendue par RoundManager, et fermeture programmée au bout du temps
local pendingDone: (() -> ())? = nil
local deadline: thread? = nil

-- Cette méthode permet d'envoyer les compteurs à tous les clients lorsqu'un vote est compté.
local function broadcastCounts(vote: MapVoteRules.Vote)
	remote:FireAllClients({ phase = MapVoteRules.UPDATE, counts = MapVoteRules.counts(vote) })
end

-- Cette méthode permet de fermer le vote lorsque le temps est écoulé ou que tous ont voté : map gagnante annoncée
-- (attribut NextMap et message aux clients), puis fin du bandeau rendue à RoundManager après MAP_VOTE_REVEAL secondes.
local function close(reason: string)
	local vote = current
	if not vote or not vote.open then
		return
	end
	if deadline and coroutine.running() ~= deadline then
		task.cancel(deadline)
	end
	deadline = nil
	local winner = MapVoteRules.close(vote)
	local counts = MapVoteRules.counts(vote)
	if winner then
		onWinner(winner)
	end
	remote:FireAllClients({ phase = MapVoteRules.CLOSED, counts = counts, winner = winner })
	local parts = {}
	for _, name in vote.options do
		table.insert(parts, string.format("%s %d", name, counts[name] or 0))
	end
	print(
		string.format(
			"[MapVote] fermé après %.2f s (%s) : %s → %s",
			os.clock() - openedAt,
			reason,
			table.concat(parts, ", "),
			tostring(winner)
		)
	)
	current = nil
	local done = pendingDone
	pendingDone = nil
	if done then
		task.delay(GameConfig.MAP_VOTE_REVEAL, done)
	end
end

-- Cette méthode permet de fermer le vote avant la fin du temps lorsque plus aucun joueur attendu n'a à voter.
local function closeIfComplete()
	local vote = current
	if vote and vote.open and pendingDone and MapVoteRules.allVoted(vote) then
		close("tous ont voté")
	end
end

-- Cette méthode permet de compter le vote d'un joueur lorsqu'il clique une vignette du bandeau : contrôlé par la garde
-- des remotes puis par les règles du vote ; un vote refusé (hors fenêtre, map inconnue) est ignoré sans sanction.
local function onVote(player: Player, name: any)
	if not CheatLog.admit(player, remote.Name, name) then
		return
	end
	local vote = current
	if not vote then
		return
	end
	local ok = MapVoteRules.cast(vote, player.UserId, name)
	if not ok then
		return
	end
	broadcastCounts(vote)
	closeIfComplete()
end

-- Cette méthode permet d'ouvrir le vote lorsque la manche se termine (RoundManager) : renvoie l'ouverture jointe au
-- résultat ({ options, counts, duration }), nil sans vote (aucun joueur humain en jeu, une seule map, DebugMap).
function MapVote.open(participants: { Participant }): any?
	if current then
		-- Vote précédent jamais lancé (fin de manche sans run) : oublié
		current = nil
	end
	local voterIds = {}
	for _, participant in participants do
		local player = participant.player
		if player and not participant.isBot then
			table.insert(voterIds, player.UserId)
		end
	end
	local options = MapSelection.order(GameConfig.MAP_ROTATION, MapSelection.names())
	if not MapVoteRules.shouldOpen(#options, #voterIds, forced()) then
		return nil
	end
	local vote = MapVoteRules.new(options, voterIds, MapSelection.nextName())
	current = vote
	openedAt = os.clock()
	print(string.format("[MapVote] ouvert : %d joueur(s), maps %s", #voterIds, table.concat(options, ", ")))
	return { options = options, counts = MapVoteRules.counts(vote), duration = GameConfig.MAP_VOTE_DURATION }
end

-- Cette méthode permet de lancer le décompte du vote ouvert lorsque RoundManager attend la fin du bandeau : `done` est
-- appelé une fois, MAP_VOTE_REVEAL secondes après la fermeture (temps écoulé ou tous ont voté).
function MapVote.run(done: () -> ())
	if not current then
		task.spawn(done)
		return
	end
	pendingDone = done
	deadline = task.delay(GameConfig.MAP_VOTE_DURATION, close, "temps écoulé")
	closeIfComplete()
end

-- Cette méthode permet de retirer un joueur du vote en cours lorsqu'il quitte le serveur ou revient au menu : le vote
-- se ferme alors s'il était le dernier attendu.
function MapVote.forget(player: Player)
	local vote = current
	if not vote or not vote.open then
		return
	end
	MapVoteRules.removeVoter(vote, player.UserId)
	broadcastCounts(vote)
	closeIfComplete()
end

-- Cette méthode permet de brancher le remote du vote et la rotation des maps lorsque le serveur démarre.
function MapVote.init(deps: { remote: RemoteEvent, forced: () -> string?, onWinner: (string) -> () })
	remote = deps.remote
	forced = deps.forced
	onWinner = deps.onWinner
	remote.OnServerEvent:Connect(onVote)
end

return MapVote
