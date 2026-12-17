-- Vote des joueurs pour la map du round suivant (#721), règles pures partagées serveur/client, testées sous Lune
-- (tests/specs/MapVoteRules.spec.luau). Le vote s'ouvre sur le bandeau de fin de manche, propose toutes les maps du jeu
-- (celle qu'on vient de jouer comprise), dure au plus GameConfig.MAP_VOTE_DURATION secondes et se ferme plus tôt quand
-- chaque joueur humain en jeu a voté. Un vote se change tant qu'il est ouvert ; les bots ne votent pas. Dépouillement :
-- la map la plus votée, égalité tirée au sort, aucun vote → la map de la rotation (`fallback`).
-- Messages du remote MapVote (serveur → clients) : { phase = "update", counts } à chaque vote compté,
-- { phase = "closed", counts, winner } à la fermeture. Ouverture : champ `vote` de RoundResult
-- ({ options, counts, duration }), lu par MapVoteRules.readOpening.

local MapVoteRules = {}

-- Longueur maximale d'un nom de map reçu d'un client (RemoteGuard) : bien au-delà des noms réels
MapVoteRules.MAX_NAME_LENGTH = 40
MapVoteRules.UPDATE = "update"
MapVoteRules.CLOSED = "closed"

export type Vote = {
	options: { string },
	voters: { [number]: boolean },
	ballots: { [number]: string },
	fallback: string?,
	open: boolean,
}

export type Opening = { options: { string }, counts: { [string]: number }, duration: number }
export type Message = { phase: string, counts: { [string]: number }, winner: string? }

-- Cette méthode permet de savoir si le vote s'ouvre lorsque la manche se termine : au moins deux maps à proposer, au
-- moins un joueur humain pour voter, et aucune map forcée (DebugMap dans Studio, qui prime sur le vote).
function MapVoteRules.shouldOpen(optionCount: number, voterCount: number, forced: string?): boolean
	return optionCount >= 2 and voterCount >= 1 and forced == nil
end

-- Cette méthode permet de créer un vote lorsque le bandeau de fin s'ouvre : maps proposées, ids des joueurs qui
-- peuvent voter, map retenue si personne ne vote.
function MapVoteRules.new(options: { string }, voterIds: { number }, fallback: string?): Vote
	local voters = {}
	for _, id in voterIds do
		voters[id] = true
	end
	return { options = table.clone(options), voters = voters, ballots = {}, fallback = fallback, open = true }
end

-- Cette méthode permet de compter le vote d'un joueur lorsqu'il clique une vignette : remplace son vote précédent.
-- Refusé (false et raison) si le vote est fermé, si le joueur ne vote pas (bot, absent du bandeau) ou si la map
-- n'est pas proposée.
function MapVoteRules.cast(vote: Vote, voterId: number, name: any): (boolean, string?)
	if not vote.open then
		return false, "closed"
	end
	if not vote.voters[voterId] then
		return false, "voter"
	end
	if type(name) ~= "string" or not table.find(vote.options, name) then
		return false, "map"
	end
	vote.ballots[voterId] = name
	return true, nil
end

-- Cette méthode permet de retirer un joueur du vote lorsqu'il quitte le serveur ou revient au menu : son vote ne
-- compte plus et il n'est plus attendu pour fermer le vote plus tôt.
function MapVoteRules.removeVoter(vote: Vote, voterId: number)
	vote.voters[voterId] = nil
	vote.ballots[voterId] = nil
end

-- Cette méthode permet de compter les votes par map lorsque les compteurs sont envoyés : chaque map proposée, à 0 si
-- personne ne l'a choisie.
function MapVoteRules.counts(vote: Vote): { [string]: number }
	local counts = {}
	for _, name in vote.options do
		counts[name] = 0
	end
	for _, name in vote.ballots do
		counts[name] = (counts[name] or 0) + 1
	end
	return counts
end

-- Cette méthode permet de savoir si le vote peut se fermer avant la fin du temps lorsqu'un joueur vote ou part : tous
-- les joueurs attendus ont voté (vrai aussi s'il n'en reste aucun, personne ne regarde plus le bandeau).
function MapVoteRules.allVoted(vote: Vote): boolean
	for id in vote.voters do
		if not vote.ballots[id] then
			return false
		end
	end
	return true
end

-- Cette méthode permet de fermer le vote et de désigner la map gagnante lorsque le temps est écoulé ou que tous ont
-- voté : la plus votée ; égalité tirée au sort par `random(1, n)` (math.random par défaut) parmi les maps à égalité,
-- dans l'ordre des options ; aucun vote : `fallback` s'il est proposé, sinon la première option.
function MapVoteRules.close(vote: Vote, random: ((number, number) -> number)?): string?
	vote.open = false
	local counts = MapVoteRules.counts(vote)
	local best = 0
	for _, name in vote.options do
		best = math.max(best, counts[name])
	end
	if best == 0 then
		if vote.fallback and table.find(vote.options, vote.fallback) then
			return vote.fallback
		end
		return vote.options[1]
	end
	local tied = {}
	for _, name in vote.options do
		if counts[name] == best then
			table.insert(tied, name)
		end
	end
	if #tied == 1 then
		return tied[1]
	end
	local pick = if random then random(1, #tied) else math.random(1, #tied)
	return tied[math.clamp(pick, 1, #tied)]
end

-- Cette méthode permet de relire les compteurs reçus du serveur lorsqu'un message de vote arrive : seuls les noms
-- proposés, en entiers positifs ou nuls.
local function readCounts(raw: any, options: { string }?): { [string]: number }
	local counts = {}
	if type(raw) ~= "table" then
		return counts
	end
	for name, count in raw do
		if type(name) == "string" and type(count) == "number" and count >= 0 then
			if not options or table.find(options, name) then
				counts[name] = math.floor(count)
			end
		end
	end
	return counts
end

-- Cette méthode permet de lire l'ouverture du vote jointe au résultat de la manche lorsque le client la reçoit ; nil
-- sans vote (map forcée, une seule map) ou si le champ est illisible.
function MapVoteRules.readOpening(data: any): Opening?
	if type(data) ~= "table" or type(data.options) ~= "table" or type(data.duration) ~= "number" then
		return nil
	end
	local options = {}
	for _, name in data.options do
		if type(name) == "string" and name ~= "" and not table.find(options, name) then
			table.insert(options, name)
		end
	end
	if #options < 2 or data.duration <= 0 then
		return nil
	end
	return { options = options, counts = readCounts(data.counts, options), duration = data.duration }
end

-- Cette méthode permet de lire un message du remote MapVote lorsque le client le reçoit : compteurs à jour, et map
-- gagnante à la fermeture ; nil s'il est illisible.
function MapVoteRules.readMessage(data: any): Message?
	if type(data) ~= "table" then
		return nil
	end
	if data.phase == MapVoteRules.UPDATE then
		return { phase = data.phase, counts = readCounts(data.counts) }
	end
	if data.phase == MapVoteRules.CLOSED and type(data.winner) == "string" then
		return { phase = data.phase, counts = readCounts(data.counts), winner = data.winner }
	end
	return nil
end

-- Cartes du vote sur l'écran de fin (#772 étape 6, sources/Fin.dc.html) : une rangée sur la largeur du tableau, 12 px
-- d'écart, 296 x 184 pour trois maps
MapVoteRules.ROW_WIDTH = 912
MapVoteRules.CARD_GAP = 12
MapVoteRules.CARD_RATIO = 184 / 296
MapVoteRules.CARD_MAX_WIDTH = 296

-- Cette méthode permet de donner la taille (px de maquette) d'une carte du vote lorsque l'écran de fin s'ouvre avec
-- `count` maps : la largeur de la rangée partagée entre elles, au plus 296 (moins de trois maps : cartes calées à
-- gauche, l'écran de fin ne déborde pas), la hauteur au même rapport que 296 x 184.
function MapVoteRules.cardSize(count: number): (number, number)
	local n = math.max(count, 1)
	local width =
		math.min((MapVoteRules.ROW_WIDTH - MapVoteRules.CARD_GAP * (n - 1)) / n, MapVoteRules.CARD_MAX_WIDTH)
	return width, width * MapVoteRules.CARD_RATIO
end

-- Cette méthode permet de donner les secondes entières restantes du vote lorsque le bandeau affiche le décompte :
-- arrondies au-dessus, jamais négatives.
function MapVoteRules.secondsLeft(closesAt: number, now: number): number
	return math.max(math.ceil(closesAt - now - 1e-6), 0)
end

return MapVoteRules
