-- Gains en dollars en jouant (#394, barème de #736), branchés par init.server : kill crédité tout de suite (`onKill`,
-- appelé par `onDeathCounted`, seul point commun de la mort normale et du départ par MENU PRINCIPAL), à la valeur de son
-- rang dans la manche ; manche jouée, victoire et place parmi les humains en fin de manche (`onRoundEnd`). Barème et
-- plafond de la manche dans EconomyRules, plafond tenu ici ; pas de plafond par jour (#736).
-- Pas de gain : gains coupés (EconomyRules.EARNING_ENABLED), serveur d'entraînement, kill hors manche active, solde qui
-- ne peut pas changer (pas chargé, sauvegarde coupée : Studio sans accès aux API). Temps en vie : compté de
-- l'apparition dans une manche active jusqu'à la mort, au retour au menu ou à la fin de la manche (`onSpawn`,
-- `onDespawn`). Activité réelle (#401, manche sans kill) : portée (`onMove` : plus grand écart horizontal au point
-- d'apparition, en cumulant les seuls pas acceptés sans signalement par CharacterSync) et touches qui ont fait des
-- dégâts (`onHit`), comptées seulement pendant une vie.
-- Attribut informatif `RoundDollars` du Player (gains de la manche, posé en fin de manche, effacé à chaque apparition),
-- lu par le bandeau de fin de manche (RoundHUD). Aucun remote.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EconomyRules = require(ReplicatedStorage.Shared.EconomyRules)
local LevelRules = require(ReplicatedStorage.Shared.LevelRules)
local ScoreRules = require(ReplicatedStorage.Shared.ScoreRules)

-- Participant vu par ce module (Participants.Participant) : seuls ces champs sont lus
type Participant = { id: number, isBot: boolean, player: Player? }
-- Dépendances, injectées par init (testables sans DataStore) : mode entraînement, manche active, crédit d'un gain en
-- dollars (montant crédité, nil si le solde ne peut pas changer), horloge (os.clock), journal de Studio
export type Deps = {
	training: boolean,
	roundActive: () -> boolean,
	credit: (player: Player, amount: number) -> number?,
	clock: () -> number,
	log: ((string) -> ())?,
}
-- Manche d'un joueur : kills (comptés même au plafond, pour « manche jouée »), dont kills de joueurs et de bots (rang du
-- kill suivant, #736), dollars gagnés, secondes en vie cumulées, début de la vie en cours (nil : pas en vie dans la
-- manche) et son personnage, activité réelle (#401 : écart horizontal au point d'apparition de la vie en cours, somme
-- des seuls pas propres, et sa plus grande longueur dans cette vie ; portée des vies terminées de la manche,
-- additionnées ; touches qui ont fait des dégâts), joueurs et bots mis à prix abattus (#825, XP seulement)
type RoundState = {
	kills: number,
	playerKills: number,
	botKills: number,
	earned: number,
	alive: number,
	aliveSince: number?,
	character: Instance?,
	offsetX: number,
	offsetZ: number,
	lifeReach: number,
	reach: number,
	hits: number,
	bounties: number, -- primes touchées (#825), rang de la suivante
	bountyXp: number,
}

local DollarGains = {}

local deps: Deps? = nil
-- Manches de la manche en cours par UserId : un joueur qui quitte puis revient dans la même manche reprend la sienne
local rounds: { [number]: RoundState } = {}

-- Cette méthode permet de brancher les dépendances lorsque le serveur démarre (ou qu'un test monte le module) ; les
-- manches en cours sont oubliées.
function DollarGains.init(dependencies: Deps)
	deps = dependencies
	rounds = {}
end

-- Cette méthode permet de créer une manche vide lorsqu'un joueur y gagne ou y apparaît pour la première fois.
local function newRound(): RoundState
	return {
		kills = 0,
		playerKills = 0,
		botKills = 0,
		earned = 0,
		alive = 0,
		aliveSince = nil,
		character = nil,
		offsetX = 0,
		offsetZ = 0,
		lifeReach = 0,
		reach = 0,
		hits = 0,
		bounties = 0,
		bountyXp = 0,
	}
end

-- Cette méthode permet de lire (ou créer) la manche d'un joueur lorsqu'un gain ou une apparition la touche.
local function roundOf(player: Player): RoundState
	local state = rounds[player.UserId]
	if not state then
		state = newRound()
		rounds[player.UserId] = state
	end
	return state
end

-- Cette méthode permet de créditer un gain sous le plafond de la manche lorsqu'un kill ou une fin de manche rapporte ;
-- renvoie le montant crédité, nil si le solde ne peut pas changer.
local function credit(d: Deps, player: Player, state: RoundState, amount: number): number?
	-- Au plafond de la manche, montant 0 : le portefeuille répond quand même 0 ou nil (solde qui ne peut pas changer)
	local credited = d.credit(player, EconomyRules.capRound(amount, state.earned))
	if credited then
		state.earned += credited
	end
	return credited
end

-- Cette méthode permet de créditer le kill d'un joueur à la valeur de son rang dans la manche (kills de joueurs et de
-- bots comptés à part, EconomyRules.killGain) lorsque `onDeathCounted` compte une mort avec un tueur ; rien en
-- entraînement, hors manche active ou pour un bot tueur. Gains coupés : le kill compte au bilan (XP, #728), sans dollar.
function DollarGains.onKill(killer: Participant?, victim: Participant)
	local d = deps
	if not d or not killer or killer.isBot or not killer.player or killer.id == victim.id then
		return
	end
	if not EconomyRules.canTrack(d.training, d.roundActive()) then
		return
	end
	local player = killer.player :: Player
	local state = roundOf(player)
	state.kills += 1
	local rank
	if victim.isBot then
		state.botKills += 1
		rank = state.botKills
	else
		state.playerKills += 1
		rank = state.playerKills
	end
	if not EconomyRules.EARNING_ENABLED then
		return
	end
	local credited = credit(d, player, state, EconomyRules.killGain(victim.isBot, rank))
	if d.log then
		d.log(string.format("kill %s : +%s (manche %d)", player.Name, tostring(credited), state.earned))
	end
end

-- Cette méthode permet de compter une prime (#825) au bilan de la manche lorsqu'un joueur abat le participant mis à
-- prix : moitié moins à chaque prime du même tueur dans la manche (LevelRules.bountyXp), payée en XP avec la manche,
-- jamais en dollars ; mêmes exclusions qu'un kill.
function DollarGains.onBounty(killer: Participant?, victim: Participant)
	local d = deps
	if not d or not killer or killer.isBot or not killer.player or killer.id == victim.id then
		return
	end
	if not EconomyRules.canTrack(d.training, d.roundActive()) then
		return
	end
	local player = killer.player :: Player
	local state = roundOf(player)
	state.bounties += 1
	local gain = LevelRules.bountyXp(state.bounties, victim.isBot)
	state.bountyXp += gain
	if d.log then
		d.log(
			string.format(
				"prime %s : +%d XP (%d de la manche, %d XP)",
				player.Name,
				gain,
				state.bounties,
				state.bountyXp
			)
		)
	end
end

-- Cette méthode permet d'arrêter le compte du temps en vie d'une manche lorsque la vie en cours se termine.
local function endLife(d: Deps, state: RoundState)
	if state.aliveSince ~= nil then
		state.alive += math.max(d.clock() - state.aliveSince, 0)
		state.aliveSince = nil
	end
	state.character = nil
	-- Portée de la vie close ajoutée à la manche : un joueur actif tué souvent la cumule sur ses vies
	state.reach += state.lifeReach
	state.offsetX, state.offsetZ, state.lifeReach = 0, 0, 0
end

-- Cette méthode permet de démarrer le temps en vie d'un joueur et d'effacer les gains de sa manche précédente lorsque
-- son personnage apparaît dans une manche active.
function DollarGains.onSpawn(player: Player, character: Instance?)
	local d = deps
	-- Hors manche active (personnage arrivé pendant la bannière de fin, détruit aussitôt) : le bandeau garde ses gains
	if not d or not EconomyRules.canTrack(d.training, d.roundActive()) then
		return
	end
	player:SetAttribute(EconomyRules.ROUND_ATTRIBUTE, nil)
	local state = roundOf(player)
	-- Vie précédente pas encore close (mort manquée) : comptée jusqu'ici, pas en double
	endLife(d, state)
	state.aliveSince = d.clock()
	state.character = character
end

-- Cette méthode permet de savoir si un personnage est celui de la vie en cours lorsqu'un événement le concerne (nil
-- d'un côté ou de l'autre : pas de distinction possible, accepté).
local function isCurrentCharacter(state: RoundState, character: Instance?): boolean
	return character == nil or state.character == nil or character == state.character
end

-- Cette méthode permet d'arrêter le temps en vie d'un joueur lorsque son personnage meurt ou disparaît ; un autre
-- personnage que celui de la vie en cours (corps détruit en retard) est ignoré.
function DollarGains.onDespawn(player: Player, character: Instance?)
	local d = deps
	local state = rounds[player.UserId]
	if not d or not state or not isCurrentCharacter(state, character) then
		return
	end
	endLife(d, state)
end

-- Cette méthode permet de lire la manche d'un joueur lorsque son activité est comptée : nil s'il n'est pas en vie dans
-- une manche active avec ce personnage (bannière de fin, corps d'une vie passée, personnage d'avant un retour au menu).
local function livingRound(d: Deps, player: Player, character: Instance?): RoundState?
	local state = rounds[player.UserId]
	if not state or state.aliveSince == nil or not d.roundActive() or not isCurrentCharacter(state, character) then
		return nil
	end
	return state
end

-- Cette méthode permet d'ajouter un pas à l'écart au point d'apparition, et de relever la portée de la vie, lorsque
-- CharacterSync accepte une position du joueur sans la signaler (`from` = position acceptée précédente). Seuls ces pas
-- sont cumulés : un déplacement refusé, signalé (noclip, vol en journal seul) ou téléporté n'éloigne jamais.
function DollarGains.onMove(player: Player, character: Instance?, from: Vector3, to: Vector3)
	local d = deps
	if not d then
		return
	end
	local state = livingRound(d, player, character)
	if not state then
		return
	end
	state.offsetX += to.X - from.X
	state.offsetZ += to.Z - from.Z
	state.lifeReach = math.max(state.lifeReach, EconomyRules.horizontalLength(state.offsetX, state.offsetZ))
end

-- Cette méthode permet de compter une touche à l'activité de la manche lorsqu'un tir ou un coup de mêlée du joueur,
-- validé par le serveur, a fait des dégâts.
function DollarGains.onHit(player: Player)
	local d = deps
	if not d then
		return
	end
	local state = livingRound(d, player, nil)
	if state then
		state.hits += 1
	end
end

-- Cette méthode permet de calculer le temps en vie et l'activité d'une manche lorsqu'elle se termine (vie en cours
-- comprise, sans la clore).
local function summarize(d: Deps, state: RoundState): (number, EconomyRules.Activity)
	local alive = state.alive + (if state.aliveSince then math.max(d.clock() - state.aliveSince, 0) else 0)
	return alive, { reach = state.reach + state.lifeReach, hits = state.hits }
end

-- Cette méthode permet de situer un joueur parmi les humains de la manche lorsqu'elle se termine : autres humains dont la
-- manche compte comme jouée (un AFK ne fait pas nombre), ceux finis derrière lui au classement (ScoreRules.compare) et
-- sa place parmi eux (`place`, #729 : à égalité parfaite, même place) ; sans score du joueur, ni humain battu, ni place.
local function standingOf(
	d: Deps,
	participant: Participant,
	participants: { Participant },
	scores: { ScoreRules.Score }?,
	finished: { [number]: RoundState }
)
	local counted: { [number]: boolean } = {}
	local humans = 0
	for _, other in participants do
		local otherState = if other.player then finished[other.player.UserId] else nil
		if not other.isBot and other.id ~= participant.id and otherState then
			local alive, activity = summarize(d, otherState)
			if EconomyRules.played(otherState.kills, alive, activity) then
				counted[other.id] = true
				humans += 1
			end
		end
	end
	local list: { ScoreRules.Score } = scores or {}
	local own: ScoreRules.Score? = nil
	for _, score in list do
		if score.id == participant.id then
			own = score
		end
	end
	local beaten = 0
	local place: number? = nil
	if own then
		local ahead = 0
		for _, score in list do
			local diff = if counted[score.id] then ScoreRules.compare(own, score) else 0
			if diff < 0 then
				beaten += 1
			elseif diff > 0 then
				ahead += 1
			end
		end
		place = ahead + 1
	end
	return { humans = humans, beaten = beaten, place = place }
end

-- Cette méthode permet de compter les vrais joueurs d'une manche lorsqu'elle se termine (#729) : manches jouées (#401),
-- celles des joueurs partis avant la fin comprises (un adversaire qui abandonne ne prive pas les autres de leur place).
local function playedCount(d: Deps, finished: { [number]: RoundState }): number
	local count = 0
	for _, state in finished do
		local alive, activity = summarize(d, state)
		if EconomyRules.played(state.kills, alive, activity) then
			count += 1
		end
	end
	return count
end

-- Bilan de la manche d'un joueur rendu par `onRoundEnd` pour le niveau de compte (#728, LevelService) : mesuré ici
-- par le serveur, indépendant des dollars crédités (plafond de manche compris). `rank` : place au classement de la
-- manche, bots compris (missions du jour, #731 ; nil sans score). `place` : place parmi les humains dont la manche est
-- jouée, `players` : leur nombre (fragments de caisse, #729)
export type RoundSummary = {
	player: Player,
	played: boolean,
	playerKills: number,
	botKills: number,
	beaten: number,
	bountyXp: number,
	rank: number?,
	place: number?,
	players: number,
}

-- Cette méthode permet de donner la place d'un participant au classement de la manche, bots compris, lorsqu'elle se
-- termine : 1 + ceux qui passent strictement devant (à égalité parfaite, même place) ; nil sans score.
local function rankOf(participant: Participant, scores: { ScoreRules.Score }): number?
	for _, own in scores do
		if own.id == participant.id then
			local rank = 1
			for _, score in scores do
				if ScoreRules.compare(score, own) < 0 then
					rank += 1
				end
			end
			return rank
		end
	end
	return nil
end

-- Cette méthode permet de créditer manche jouée, victoire et place des joueurs en jeu et de publier leurs gains
-- (`RoundDollars`) lorsque RoundManager termine une manche, avant la destruction des personnages ; toutes les manches
-- repartent de zéro. Rend le bilan de chaque joueur (#728) pour l'XP, même au plafond de dollars ; aucun en
-- entraînement.
function DollarGains.onRoundEnd(
	participants: { Participant },
	winner: Participant?,
	scores: { ScoreRules.Score }?
): { RoundSummary }
	local d = deps
	local summaries: { RoundSummary } = {}
	if not d then
		return summaries
	end
	local finished = rounds
	rounds = {}
	-- Entraînement : ni gain, ni `RoundDollars`, ni XP
	if d.training then
		return summaries
	end
	local players = playedCount(d, finished)
	for _, participant in participants do
		local player = participant.player
		if player and not participant.isBot then
			-- Une erreur pour un joueur ne prive que lui de son bilan, ni les autres, ni les dollars de la manche
			local ok, err = pcall(function()
				local state = finished[player.UserId] or newRound()
				local alive, activity = summarize(d, state)
				local standing = standingOf(d, participant, participants, scores, finished)
				table.insert(summaries, {
					player = player,
					played = EconomyRules.played(state.kills, alive, activity),
					playerKills = state.playerKills,
					botKills = state.botKills,
					beaten = standing.beaten,
					bountyXp = state.bountyXp,
					rank = rankOf(participant, scores or {}),
					place = standing.place,
					players = players,
				})
			end)
			if not ok then
				warn("[DollarGains] bilan de manche en erreur pour", player.Name, ":", err)
			end
		end
	end
	-- Gains coupés : aucun gain ni `RoundDollars` publié (le bilan reste rendu)
	if not EconomyRules.EARNING_ENABLED then
		return summaries
	end
	for _, participant in participants do
		local player = participant.player
		if player and not participant.isBot then
			-- Une erreur pour un joueur ne prive ni les autres de leurs dollars, ni personne de son bilan (XP, #728)
			local ok, err = pcall(function()
				local state = finished[player.UserId] or newRound()
				local alive, activity = summarize(d, state)
				local won = winner ~= nil and winner.id == participant.id
				local standing = standingOf(d, participant, participants, scores, finished)
				-- Même pour 0 : le portefeuille répond nil si le solde ne peut pas changer
				local gain = EconomyRules.roundGain(state.kills, alive, activity, won, standing)
				local credited = credit(d, player, state, gain)
				-- Solde qui ne peut pas changer : rien à montrer (pas de « +0 » trompeur)
				if credited ~= nil then
					player:SetAttribute(EconomyRules.ROUND_ATTRIBUTE, state.earned)
				end
				if d.log then
					d.log(
						string.format(
							"fin de manche %s : kills %d (joueurs %d, bots %d), en vie %.0f s, portée %.0f studs, touches %d, victoire %s, humains %d dont battus %d, +%s, manche %d $",
							player.Name,
							state.kills,
							state.playerKills,
							state.botKills,
							alive,
							activity.reach,
							state.hits,
							tostring(won),
							standing.humans,
							standing.beaten,
							tostring(credited),
							state.earned
						)
					)
				end
			end)
			if not ok then
				warn("[DollarGains] fin de manche en erreur pour", player.Name, ":", err)
			end
		end
	end
	return summaries
end

-- Cette méthode permet de clore la vie en cours d'un joueur lorsqu'il quitte le serveur, en gardant sa manche (rang des
-- kills, gains, plafond) par UserId : s'il revient dans la même manche il la reprend ; elle est oubliée à la fin de la manche.
function DollarGains.forget(player: Player)
	local d = deps
	local state = rounds[player.UserId]
	if d and state then
		endLife(d, state)
	end
end

return DollarGains
