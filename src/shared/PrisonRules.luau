-- Règles pures de la prison d'une map (#743, Ski2) : qui tombe y est envoyé au lieu de mourir. Le premier prisonnier
-- d'une prison fermée lance un décompte (COUNTDOWN) ; ceux qui arrivent pendant le décompte sortent avec lui. Au bout du
-- décompte, les cinq faces s'escamotent (OPEN_TIME) puis se referment ; s'il reste quelqu'un dedans, un nouveau décompte
-- part. Un prisonnier (personnage dans la cellule) ne tire ni ne frappe ; on lui tire dessus à travers les barreaux.
-- Données posées par le générateur de la map (tools/map/Ski2Prison.luau, mêmes noms) ; serveur : PrisonService ;
-- client : PrisonClient (barreaux animés, décompte, tir refusé).

local PrisonRules = {}

PrisonRules.COUNTDOWN = 10 -- s : du premier prisonnier à l'ouverture (choix de l'utilisateur)
PrisonRules.OPEN_TIME = 4 -- s : barreaux escamotés, puis refermés
PrisonRules.ANIM_TIME = 0.5 -- s : course d'un barreau (escamotage ou retour)
PrisonRules.ANIM_STAGGER = 0.3 -- s : décalage du dernier barreau d'une face sur le premier (vague le long de la face)
PrisonRules.TICK = 0.1 -- s : période de la boucle du serveur (occupants, décompte)

-- Arborescence dans la map (Geometry.Prison) et attributs du générateur
PrisonRules.FOLDER = "Prison"
PrisonRules.CELL = "Cell" -- volume intérieur
PrisonRules.ARRIVALS = "Arrivals" -- points d'arrivée au sol
PrisonRules.WALLS = "Walls" -- faces (Model), attribut OPENS
PrisonRules.BLOCKER = "Blocker" -- panneau invisible d'une face (arrête les corps)
PrisonRules.OPENS = "Opens"
PrisonRules.OPEN_SIZE = "OpenSize" -- taille ouverte d'une pièce de face
PrisonRules.OPEN_OFFSET = "OpenOffset" -- déplacement ouvert d'une pièce de face
PrisonRules.BOT_EXIT = "BotExit" -- direction de sortie des bots (Vector3)

-- Attributs posés par le serveur : état de la prison (dossier Prison), et personnage dans la cellule
PrisonRules.STATE_ATTRIBUTE = "State"
PrisonRules.OPEN_AT_ATTRIBUTE = "OpenAt" -- heure serveur (GetServerTimeNow) de l'ouverture, pendant le décompte
PrisonRules.CLOSE_AT_ATTRIBUTE = "CloseAt" -- heure serveur de la fermeture, prison ouverte
PrisonRules.JAILED_ATTRIBUTE = "Jailed"

PrisonRules.State = {
	IDLE = "idle", -- fermée, vide
	COUNTING = "counting", -- fermée, décompte en cours
	OPEN = "open", -- faces escamotées
}

-- Événements rendus par step
PrisonRules.Event = {
	COUNT = "count", -- premier prisonnier : décompte lancé
	CANCEL = "cancel", -- plus personne pendant le décompte (prisonnier tué, parti) : prison vide
	OPEN = "open", -- décompte écoulé : faces escamotées
	CLOSE = "close", -- refermée, vide
	RECOUNT = "recount", -- refermée avec quelqu'un dedans : nouveau décompte
}

export type Machine = { state: string, openAt: number?, closeAt: number? }

-- Cette méthode permet de créer l'état d'une prison lorsqu'une map en a une : fermée et vide.
function PrisonRules.new(): Machine
	return { state = PrisonRules.State.IDLE, openAt = nil, closeAt = nil }
end

-- Cette méthode permet d'avancer la prison lorsque le serveur compte ses occupants (`now` : horloge serveur) ; renvoie
-- l'événement survenu (PrisonRules.Event) ou nil. Une entrée pendant le décompte ne le relance pas.
function PrisonRules.step(machine: Machine, now: number, occupants: number): string?
	local State, Event = PrisonRules.State, PrisonRules.Event
	if machine.state == State.IDLE then
		if occupants > 0 then
			machine.state, machine.openAt = State.COUNTING, now + PrisonRules.COUNTDOWN
			return Event.COUNT
		end
	elseif machine.state == State.COUNTING then
		if occupants == 0 then
			machine.state, machine.openAt = State.IDLE, nil
			return Event.CANCEL
		end
		if now >= (machine.openAt :: number) then
			machine.state, machine.openAt, machine.closeAt = State.OPEN, nil, now + PrisonRules.OPEN_TIME
			return Event.OPEN
		end
	elseif machine.state == State.OPEN then
		if now >= (machine.closeAt :: number) then
			machine.closeAt = nil
			if occupants > 0 then
				machine.state, machine.openAt = State.COUNTING, now + PrisonRules.COUNTDOWN
				return Event.RECOUNT
			end
			machine.state = State.IDLE
			return Event.CLOSE
		end
	end
	return nil
end

-- Cette méthode permet de savoir si les faces sont escamotées (panneaux coupés) lorsqu'on règle la collision.
function PrisonRules.isOpen(state: any): boolean
	return state == PrisonRules.State.OPEN
end

-- Cette méthode permet de lire le nombre de secondes affiché par le décompte lorsqu'il tourne (arrondi au-dessus, 0 au
-- plus bas).
function PrisonRules.secondsLeft(openAt: number, now: number): number
	return math.max(0, math.ceil(openAt - now - 1e-6))
end

-- Cette méthode permet de savoir si un point est dans la cellule (boîte orientée `cf`, `size`) lorsqu'on compte les
-- prisonniers.
function PrisonRules.inCell(cf: CFrame, size: Vector3, pos: Vector3): boolean
	local p = cf:PointToObjectSpace(pos)
	return math.abs(p.X) <= size.X / 2 and math.abs(p.Y) <= size.Y / 2 and math.abs(p.Z) <= size.Z / 2
end

-- Cette méthode permet de choisir le point d'arrivée d'un nouveau prisonnier lorsqu'il tombe : le plus loin de tout
-- prisonnier déjà là (à l'horizontale), le premier à égalité ; nil sans point.
function PrisonRules.pickArrival(points: { Vector3 }, occupied: { Vector3 }): number?
	local best, bestDistance = nil, -1
	for i, point in points do
		local nearest = math.huge
		for _, other in occupied do
			local d = Vector3.new(point.X - other.X, 0, point.Z - other.Z).Magnitude
			nearest = math.min(nearest, d)
		end
		if nearest > bestDistance + 1e-6 then
			best, bestDistance = i, nearest
		end
	end
	return best
end

-- Cette méthode permet de calculer le retard d'une pièce dans la vague d'escamotage lorsque la face s'ouvre ou se
-- ferme : `along` sa place le long de la face (0 à 1).
function PrisonRules.animDelay(along: number): number
	return math.clamp(along, 0, 1) * PrisonRules.ANIM_STAGGER
end

-- Cette méthode permet de trouver le dossier de la prison d'une map lorsqu'un système en a besoin ; nil si la map n'a
-- pas de prison (elle garde alors la mort par chute).
function PrisonRules.find(map: Instance?): Instance?
	local geometry = map and map:FindFirstChild("Geometry")
	return geometry and geometry:FindFirstChild(PrisonRules.FOLDER)
end

return PrisonRules
