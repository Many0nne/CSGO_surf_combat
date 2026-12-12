-- Règles de réussite du tutoriel (#702), pures et testées (tests/specs/TutorialRules.spec.luau). Le client les
-- applique à chaque tick du mouvement (64 Hz) : état sol ou air du tick (avant le saut de ce tick), surf, vitesse
-- horizontale, position sur le but du surf (TutorialLayout.inGoal). Seuils mesurés en Studio, geste correct contre
-- geste raté : docs/ui.md « Tutoriel ».

local TutorialRules = {}

-- Attribut posé par le serveur sur un personnage du tutoriel : ni classement, ni relais aux autres, ni cible des bots
TutorialRules.ATTRIBUTE = "InTutorial"
-- Messages du remote Tutorial, toujours suivis d'une étape ("" si aucune).
-- Client → serveur : READY (client prêt, le serveur le fait entrer s'il doit voir le tutoriel), RESET (repartir du
-- départ de l'étape), DONE (étape réussie), REPLAY (rejouer depuis APPRENDRE), DECLINE (START refusé : client hors du
-- menu, le serveur annule l'entrée). Serveur → client : START (entrée dans le tutoriel), STAGE (placé au départ d'une
-- étape ; aussi la réponse à un DONE refusé), FINISH (tutoriel fini, le client entre dans la manche), FAILED
-- (personnage impossible à charger ou perdu, retour au menu), LEAVE (sortie par le debug, retour au menu sans message).
TutorialRules.READY = "ready"
TutorialRules.RESET = "reset"
TutorialRules.DONE = "done"
TutorialRules.REPLAY = "replay"
TutorialRules.DECLINE = "decline"
TutorialRules.START = "start"
TutorialRules.STAGE = "stage"
TutorialRules.FINISH = "finish"
TutorialRules.FAILED = "failed"
TutorialRules.LEAVE = "leave"
TutorialRules.CLIENT_MESSAGES = {
	TutorialRules.READY,
	TutorialRules.RESET,
	TutorialRules.DONE,
	TutorialRules.REPLAY,
	TutorialRules.DECLINE,
}

-- État d'un joueur au moment de le faire entrer dans le tutoriel
export type StartState = {
	ready: boolean, -- dépendances branchées
	loading: boolean, -- chargement du tutoriel déjà en vol
	inTutorial: boolean,
	hasCharacter: boolean, -- personnage présent dans le Workspace (vivant ou non)
	spawning: boolean, -- chargement de SpawnManager en vol (apparition dans la manche)
}

-- Cette méthode permet de dire pourquoi un joueur ne peut pas entrer dans le tutoriel lorsque le serveur l'y ferait
-- entrer (nil : il peut) ; un chargement de la manche en vol bloquait sinon JOUER pour la session (revue #711).
function TutorialRules.startRefusal(s: StartState): string?
	if not s.ready then
		return "not-ready"
	elseif s.loading or s.inTutorial then
		return "in-tutorial"
	elseif s.hasCharacter then
		return "has-character"
	elseif s.spawning then
		return "spawning"
	end
	return nil
end
TutorialRules.STAGE_ARGS = { "", "bhop", "strafe", "surf" }

-- Première visite : enregistrement du tutoriel (TutorialStore) lu "done" (fait), "none" (jamais écrit) ou "unknown"
-- (lecture en échec, Studio sans accès aux API compris) ; statsFresh = StatsStore.isNewcomer (true : aucune stat
-- enregistrée, false : joueur existant, nil : chargement en échec).
export type Record = "done" | "none" | "unknown"

-- Cette méthode permet de décider si un joueur qui arrive doit passer par le tutoriel lorsque ses données sont lues :
-- seulement un compte neuf (ni tutoriel fait, ni statistiques) ; au moindre doute, non.
function TutorialRules.needsTutorial(record: Record, statsFresh: boolean?): boolean
	return record == "none" and statsFresh == true
end

-- Bhop : sauts enchaînés à la suite, chacun repartant du sol en moins de BHOP_GROUND_MAX (fenêtre du bhop,
-- MovementConfig.BHOP_LAND_WINDOW) et à au moins BHOP_MIN_SPEED (on avance : un bhop sur place ne compte pas). Seuil
-- bas : Z + Espace tenus dès l'arrêt ne prennent que 6 studs/s au premier saut (8 au deuxième), mesuré (#702) ; à 20,
-- ce geste correct ne réussissait qu'après 7,2 s
TutorialRules.BHOP_CHAIN = 5
TutorialRules.BHOP_GROUND_MAX = 0.1
TutorialRules.BHOP_MIN_SPEED = 4
-- Air strafe : vitesse horizontale en l'air à tenir STRAFE_HOLD secondes (pas un pic d'un tick). 100 (3,3 × la course,
-- demande de l'utilisateur, #702) : le geste lent (Q/D et souris du même côté, 120 °/s) l'atteint en 10,9 s et ~580 studs,
-- le rapide (200 °/s) en 8,1 s ; « Z gardé » plafonne à 46, le bhop seul à 30 (mesures : docs/ui.md « Tutoriel »)
TutorialRules.STRAFE_SPEED = 100
TutorialRules.STRAFE_HOLD = 0.1
-- Surf : temps minimal passé sur la rampe avant de se poser sur l'arrivée : un frôlement d'un tick ne compte pas. Bas
-- (#702, mesuré) : sur la rampe courte, le surf correct n'y compte que 0,5 s ; un saut puis un air strafe atterrit sur
-- la face (très large sous le départ) et y compte autant, il passe donc par la rampe
TutorialRules.SURF_MIN_TIME = 0.3
TutorialRules.SURF_GRACE = 0.25

export type Stage = "bhop" | "strafe" | "surf"

-- État d'un tick du mouvement vu par les règles
export type Sample = {
	dt: number,
	onGround: boolean, -- au sol au début du tick (avant le saut de ce tick)
	surfing: boolean, -- sur une face de surf
	speed: number, -- vitesse horizontale (studs/s)
	inGoal: boolean, -- sur la plateforme d'arrivée du surf
}

export type Progress = {
	stage: Stage,
	chain: number, -- sauts enchaînés (bhop)
	groundTime: number, -- temps au sol depuis l'atterrissage
	wasOnGround: boolean,
	fastTime: number, -- temps en l'air au-dessus du seuil (strafe)
	surfed: boolean, -- passé par une face de surf depuis le départ (surf)
	surfTime: number, -- temps passé sur la rampe depuis le départ (surf)
	sinceSurf: number, -- temps depuis le dernier contact de surf (surf)
	maxSpeed: number, -- vitesse horizontale la plus haute depuis le départ
	done: boolean,
}

-- Cette méthode permet de créer le suivi d'une étape lorsque le joueur part (ou repart après une chute) de son départ.
function TutorialRules.newProgress(stage: Stage): Progress
	return {
		stage = stage,
		chain = 0,
		groundTime = 0,
		wasOnGround = true,
		fastTime = 0,
		surfed = false,
		surfTime = 0,
		sinceSurf = math.huge,
		maxSpeed = 0,
		done = false,
	}
end

-- Cette méthode permet de compter les sauts enchaînés lorsque le joueur quitte le sol ou y reste : un décollage après
-- moins de BHOP_GROUND_MAX au sol prolonge la série, un séjour plus long la remet à zéro.
local function tickBhop(p: Progress, s: Sample)
	if s.onGround then
		p.groundTime = if p.wasOnGround then p.groundTime + s.dt else s.dt
		if p.groundTime > TutorialRules.BHOP_GROUND_MAX then
			p.chain = 0
		end
	elseif p.wasOnGround then
		-- Décollage : premier saut d'une série, ou rebond dans la fenêtre
		if s.speed < TutorialRules.BHOP_MIN_SPEED then
			p.chain = 0
		elseif p.groundTime <= TutorialRules.BHOP_GROUND_MAX then
			p.chain += 1
		else
			p.chain = 1
		end
	end
	return p.chain >= TutorialRules.BHOP_CHAIN
end

-- Cette méthode permet de juger l'air strafe lorsque le joueur est en l'air : seuil de vitesse tenu STRAFE_HOLD.
local function tickStrafe(p: Progress, s: Sample)
	if not s.onGround and s.speed >= TutorialRules.STRAFE_SPEED then
		p.fastTime += s.dt
	else
		p.fastTime = 0
	end
	return p.fastTime >= TutorialRules.STRAFE_HOLD
end

-- Cette méthode permet de juger le surf lorsque le joueur se pose sur l'arrivée après SURF_MIN_TIME sur la rampe (tout
-- tick à moins de SURF_GRACE du dernier contact compte : le contact n'est vu que par instants).
local function tickSurf(p: Progress, s: Sample)
	p.surfed = p.surfed or s.surfing
	if s.surfing then
		p.sinceSurf = 0
	else
		p.sinceSurf += s.dt
	end
	if p.surfed and p.sinceSurf <= TutorialRules.SURF_GRACE then
		p.surfTime += s.dt
	end
	return p.surfTime >= TutorialRules.SURF_MIN_TIME and s.onGround and s.inGoal
end

-- Cette méthode permet d'avancer le suivi d'une étape d'un tick du mouvement lorsque le client le simule ; renvoie
-- true au tick où l'étape est réussie (puis toujours true).
function TutorialRules.tick(p: Progress, s: Sample): boolean
	p.maxSpeed = math.max(p.maxSpeed, s.speed)
	if p.done then
		return true
	end
	local ok
	if p.stage == "bhop" then
		ok = tickBhop(p, s)
	elseif p.stage == "strafe" then
		ok = tickStrafe(p, s)
	else
		ok = tickSurf(p, s)
	end
	p.wasOnGround = s.onGround
	p.done = ok
	return ok
end

-- Cette méthode permet de donner l'étape qui suit lorsque l'une est réussie ; nil après le surf (fin du tutoriel).
function TutorialRules.nextStage(stage: Stage): Stage?
	if stage == "bhop" then
		return "strafe"
	elseif stage == "strafe" then
		return "surf"
	end
	return nil
end

return TutorialRules
