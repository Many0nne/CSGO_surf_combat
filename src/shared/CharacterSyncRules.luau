-- Règles pures de la synchro de position des personnages (#75) : le mouvement est fait par le client sur une racine
-- ancrée, il envoie sa position au serveur (CharacterSync), qui la valide, la pose sur la racine et la relaie aux
-- autres clients ; ceux-ci l'affichent avec un léger retard, interpolée entre deux paquets.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MathRules = require(ReplicatedStorage.Shared.MathRules)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
-- Limites des préréglages de mouvement (#643) : globales par défaut, élargies pour un joueur qui peut basculer
local MovementPresets = require(ReplicatedStorage.Shared.MovementPresets)

local CharacterSyncRules = {}

-- Intervalle entre deux envois du client (s).
CharacterSyncRules.SEND_INTERVAL = 1 / MovementConfig.NET_SYNC_RATE
-- Retard d'affichage des autres joueurs (s) : deux paquets d'avance pour interpoler malgré la gigue.
CharacterSyncRules.INTERP_DELAY = 2 * CharacterSyncRules.SEND_INTERVAL
-- Paquets gardés par joueur pour l'interpolation (une demi-seconde à 20 Hz).
CharacterSyncRules.BUFFER_SIZE = 10
-- Au-delà de cette coordonnée (studs), une position est rejetée (valeur absurde ou forgée).
CharacterSyncRules.MAX_COORD = 1e5
-- Seau de distance (#172) : true = un déplacement refusé est corrigé (client renvoyé à sa dernière position acceptée) ;
-- false = journal seul (violation comptée, déplacement appliqué), à remettre si des joueurs honnêtes sont corrigés.
CharacterSyncRules.ENFORCE_MOVEMENT = true
-- Positions de bots au plus par paquet groupé (#607) : 8 × (personnage, Vector3, cap) reste loin des 900 octets d'un
-- UnreliableRemoteEvent.
CharacterSyncRules.BOT_BATCH_MAX = 8

export type Snapshot = { t: number, pos: Vector3, yaw: number }

-- Cette méthode permet de vérifier la forme d'un paquet client lorsqu'il arrive : un Vector3 et un angle finis, de
-- valeur absolue au plus MAX_COORD.
function CharacterSyncRules.isWellFormed(pos: any, yaw: any): boolean
	return MathRules.isBoundedVector3(pos, CharacterSyncRules.MAX_COORD)
		and MathRules.isBounded(yaw, CharacterSyncRules.MAX_COORD)
end

-- Seau de distance d'un joueur (#172, docs/anticheat.md « D1 ») : `stored` = studs mis de côté (au plus MAX_DELTA_POS),
-- `lastAt` = heure serveur du dernier paquet jugé (accepté ou refusé), `maxSpeed` / `cap` = MAX_SPEED_SERVER et
-- MAX_DELTA_POS du joueur (préréglages de mouvement qu'il peut jouer, #643).
export type MoveBudget = { stored: number, lastAt: number, maxSpeed: number, cap: number }

-- Cette méthode permet de créer le seau de distance d'un personnage lorsque le serveur commence à suivre sa position
-- (apparition) : plein, pour qu'un premier paquet tardif ne soit pas refusé ; limites globales sauf `limits` donné.
function CharacterSyncRules.newBudget(now: number, limits: MovementPresets.Limits?): MoveBudget
	local l = limits or MovementPresets.GUARD
	return { stored = l.MAX_DELTA_POS, lastAt = now, maxSpeed = l.MAX_SPEED_SERVER, cap = l.MAX_DELTA_POS }
end

-- Cette méthode permet de décider si un déplacement annoncé est possible lorsque le serveur reçoit une position : le
-- budget du paquet est le seau plus MAX_SPEED_SERVER × durée depuis le paquet précédent, durée plafonnée à
-- MAX_SILENCE ; un déplacement accepté le consomme, le reste (au plus MAX_DELTA_POS) est gardé pour les paquets
-- suivants. Un refus ne consomme rien, mais le temps écoulé est compté : se taire ou se faire refuser n'accumule pas.
function CharacterSyncRules.tryMove(budget: MoveBudget, lastPos: Vector3, newPos: Vector3, now: number): boolean
	local elapsed = math.clamp(now - budget.lastAt, 0, MovementConfig.MAX_SILENCE)
	local allowance = budget.stored + budget.maxSpeed * elapsed
	budget.lastAt = math.max(budget.lastAt, now)
	local distance = (newPos - lastPos).Magnitude
	local accepted = distance <= allowance
	if accepted then
		allowance -= distance
	end
	budget.stored = math.min(allowance, budget.cap)
	return accepted
end

-- Cette méthode permet de savoir si un paquet a été envoyé avant que le client n'applique la dernière correction
-- lorsqu'il arrive (ack = numéro de la dernière correction appliquée, joint à chaque paquet) : un tel paquet part
-- d'une position que le serveur a déjà refusée, il est ignoré sans être jugé, ce qui évite une boucle de corrections.
-- requiredAck reste en place après l'accusé : un paquet plus ancien arrivé en retard (non fiable) est aussi ignoré.
function CharacterSyncRules.awaitsAck(requiredAck: number, ack: number): boolean
	return ack < requiredAck
end

-- Changement de personnage : fenêtre (s) et distance (studs) au-delà desquelles un paquet est jugé parti de l'ancien
CharacterSyncRules.SPAWN_GRACE = 2
CharacterSyncRules.SPAWN_STALE_DISTANCE = 100

-- Cette méthode permet de savoir si un paquet est parti de l'ancien personnage lorsqu'il arrive juste après un
-- changement de personnage (sortie du tutoriel #702, réapparition) : aucun paquet encore accepté pour le nouveau,
-- arrivé moins de SPAWN_GRACE s après sa création et à plus de SPAWN_STALE_DISTANCE de son point d'apparition. Un tel
-- paquet est ignoré sans être jugé ; passé la fenêtre, tout paquet est jugé normalement (pas de blocage sans fin).
function CharacterSyncRules.isFromPreviousCharacter(
	accepted: boolean,
	age: number,
	spawnPos: Vector3,
	pos: Vector3
): boolean
	return not accepted
		and age < CharacterSyncRules.SPAWN_GRACE
		and (pos - spawnPos).Magnitude > CharacterSyncRules.SPAWN_STALE_DISTANCE
end

-- Cette méthode permet au client de décider s'il applique une correction du serveur lorsqu'elle arrive : position
-- valide, numéro plus récent que la dernière correction appliquée (ack), et pour le personnage local actuel (target).
function CharacterSyncRules.acceptsCorrection(char: any, pos: any, seq: any, target: Model?, ack: number): boolean
	return typeof(pos) == "Vector3" and type(seq) == "number" and seq > ack and target ~= nil and char == target
end

-- Cette méthode permet de lire la taille d'un paquet groupé de positions de bots lorsqu'il arrive au client (#607) ;
-- 0 si sa forme est fausse. Un personnage pas encore répliqué arrive nil : seule son entrée sera ignorée.
function CharacterSyncRules.batchSize(chars: any, positions: any, yaws: any, stamp: any): number
	if type(chars) ~= "table" or type(positions) ~= "table" or type(yaws) ~= "table" or type(stamp) ~= "number" then
		return 0
	end
	local count = #positions
	if count > CharacterSyncRules.BOT_BATCH_MAX or #yaws ~= count then
		return 0
	end
	return count
end

-- Cette méthode permet de lire le cap horizontal (rad, autour de Y) d'une orientation lorsque le client l'envoie.
function CharacterSyncRules.yawOf(look: Vector3): number
	return math.atan2(-look.X, -look.Z)
end

-- Cette méthode permet de ranger un paquet dans le tampon d'un joueur lorsqu'il arrive : les paquets en retard
-- (horodatage antérieur au dernier, possible en non fiable) sont ignorés, et le tampon garde les BUFFER_SIZE derniers.
function CharacterSyncRules.push(buffer: { Snapshot }, snap: Snapshot)
	local last = buffer[#buffer]
	if last and snap.t <= last.t then
		return
	end
	table.insert(buffer, snap)
	while #buffer > CharacterSyncRules.BUFFER_SIZE do
		table.remove(buffer, 1)
	end
end

-- Cette méthode permet de calculer la position et le cap affichés d'un autre joueur à l'instant renderTime lorsque le
-- client dessine une frame : interpolation entre les deux paquets qui l'encadrent, le plus ancien avant le tampon,
-- le dernier reçu après (sans extrapoler). nil si le tampon est vide.
function CharacterSyncRules.sample(buffer: { Snapshot }, renderTime: number): (Vector3?, number?)
	local count = #buffer
	if count == 0 then
		return nil, nil
	end
	if renderTime <= buffer[1].t then
		return buffer[1].pos, buffer[1].yaw
	end
	for i = 1, count - 1 do
		local a, b = buffer[i], buffer[i + 1]
		if renderTime <= b.t then
			local alpha = (renderTime - a.t) / (b.t - a.t)
			return a.pos + (b.pos - a.pos) * alpha, a.yaw + MathRules.angleDelta(a.yaw, b.yaw) * alpha
		end
	end
	return buffer[count].pos, buffer[count].yaw
end

return CharacterSyncRules
