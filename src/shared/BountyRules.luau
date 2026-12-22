-- Règles pures de la mise à prix (#825) : séries de kills sans mourir comptées par le serveur (RoundManager), un seul
-- marqué à la fois (la plus longue série en cours, dès THRESHOLD kills), annonces au marquage et à la chute. Partagées
-- client/serveur, testées (tests/specs/BountyRules.spec.luau). Prime du tueur : LevelRules (BOUNTY_PLAYER, BOUNTY_BOT).
local ParticipantRules = require(game:GetService("ReplicatedStorage").Shared.ParticipantRules)

local BountyRules = {}

-- Kills d'affilée sans mourir qui mettent à prix (choix de l'utilisateur, 22/12/2026)
BountyRules.THRESHOLD = 5

-- Attribut de ReplicatedStorage : id du participant marqué (UserId, ou id négatif d'un bot), absent sans marqué ; lu
-- aussi par un joueur arrivé après l'annonce
BountyRules.ATTRIBUTE = "BountyId"

-- Série en cours : kills, et rang du kill qui l'a portée à cette longueur (la première arrivée passe devant à égalité)
type Streak = { count: number, order: number }
export type State = { streaks: { [number]: Streak }, marked: number?, kills: number }

-- Participant nommé dans une annonce (Participants.Participant) : seuls ces champs sont lus
type Named = { id: number, name: string, isBot: boolean }

-- Annonce envoyée à tous (remote `Bounty`)
export type Message = {
	kind: "marked" | "broken",
	id: number,
	name: string,
	isBot: boolean,
	streak: number,
	killerId: number?, -- "broken" seulement ; nil : chute, ou tueur parti
	killerName: string?,
	killerIsBot: boolean?,
}

-- Cette méthode permet de créer un suivi vide lorsqu'une manche commence ou se termine.
function BountyRules.new(): State
	return { streaks = {}, marked = nil, kills = 0 }
end

-- Cette méthode permet de redésigner le marqué lorsqu'une série change : le marqué actuel le reste tant qu'aucune série
-- n'est strictement plus longue ; sinon la plus longue dès THRESHOLD, et à égalité la première arrivée.
local function refresh(state: State)
	local currentId = state.marked
	local current = if currentId then state.streaks[currentId] else nil
	local bestId, best = if current then currentId else nil, current
	for id, streak in state.streaks do
		if streak.count >= BountyRules.THRESHOLD then
			local longer = best == nil or streak.count > best.count
			local earlier = best ~= nil and best ~= current and streak.count == best.count and streak.order < best.order
			if longer or earlier then
				bestId, best = id, streak
			end
		end
	end
	state.marked = bestId
end

-- Cette méthode permet de lire la série en cours d'un participant lorsqu'elle est annoncée (0 sans kill).
function BountyRules.streakOf(state: State, id: number): number
	local streak = state.streaks[id]
	return if streak then streak.count else 0
end

-- Cette méthode permet de compter un kill dans la série d'un participant vivant lorsque le serveur le lui crédite.
function BountyRules.onKill(state: State, killerId: number)
	state.kills += 1
	state.streaks[killerId] = { count = BountyRules.streakOf(state, killerId) + 1, order = state.kills }
	refresh(state)
end

-- Cette méthode permet de remettre une série à zéro lorsqu'un participant meurt (chute comprise), revient au menu ou
-- part ; renvoie la longueur de la série perdue s'il était mis à prix, nil sinon.
function BountyRules.endStreak(state: State, id: number): number?
	local broken = if state.marked == id then BountyRules.streakOf(state, id) else nil
	state.streaks[id] = nil
	refresh(state)
	return broken
end

-- Cette méthode permet de composer l'annonce du marquage lorsqu'un participant devient le marqué.
function BountyRules.markedMessage(marked: Named, streak: number): Message
	return { kind = "marked", id = marked.id, name = marked.name, isBot = marked.isBot, streak = streak }
end

-- Cette méthode permet de composer l'annonce de la chute lorsque le marqué meurt (`killer` nil : mort sans tueur).
function BountyRules.brokenMessage(victim: Named, streak: number, killer: Named?): Message
	return {
		kind = "broken",
		id = victim.id,
		name = victim.name,
		isBot = victim.isBot,
		streak = streak,
		killerId = killer and killer.id,
		killerName = killer and killer.name,
		killerIsBot = killer and killer.isBot,
	}
end

-- Textes des annonces, traduits par Locale (en/HUD)
BountyRules.TEXT_MARKED = "{name} EST MIS À PRIX"
BountyRules.TEXT_MARKED_ME = "TU ES MIS À PRIX"
BountyRules.TEXT_BROKEN_BY = "SÉRIE DE {n} BRISÉE PAR {name}"
BountyRules.TEXT_BROKEN = "SÉRIE DE {n} BRISÉE"

-- Cette méthode permet de donner le texte d'une annonce (gabarit français et ses paramètres) lorsqu'elle arrive du
-- serveur : le marqué est désigné à la 2e personne, un bot par son préfixe ; nil si l'annonce est mal formée.
function BountyRules.describe(data: any, localUserId: number): (string?, { [string]: any }?)
	if type(data) ~= "table" or type(data.id) ~= "number" or type(data.name) ~= "string" then
		return nil, nil
	end
	if data.kind == "marked" then
		if data.id == localUserId then
			return BountyRules.TEXT_MARKED_ME, {}
		end
		return BountyRules.TEXT_MARKED, { name = ParticipantRules.displayName(data.name, data.isBot == true) }
	elseif data.kind == "broken" and type(data.streak) == "number" then
		if type(data.killerName) == "string" then
			local killer = ParticipantRules.displayName(data.killerName, data.killerIsBot == true)
			return BountyRules.TEXT_BROKEN_BY, { n = data.streak, name = killer }
		end
		return BountyRules.TEXT_BROKEN, { n = data.streak }
	end
	return nil, nil
end

return BountyRules
