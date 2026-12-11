-- Règles de réussite du tutoriel (#702), pures et testées (tests/specs/TutorialRules.spec.luau). Le client les
-- applique à chaque tick du mouvement (64 Hz) : état sol ou air du tick (avant le saut de ce tick), surf, vitesse
-- horizontale, position sur le but du surf (TutorialLayout.inGoal). Seuils mesurés en Studio, geste correct contre
-- geste raté : docs/ui.md « Tutoriel ».

local TutorialRules = {}

-- Attribut posé par le serveur sur un personnage du tutoriel : ni classement, ni relais aux autres, ni cible des bots
TutorialRules.ATTRIBUTE = "InTutorial"
-- Messages du remote Tutorial. Client → serveur : RESET (repartir du départ de l'étape). Serveur → client : START
-- (entrée dans le tutoriel, avec l'étape), STAGE (placé au départ d'une étape : chute, étape suivante, recommencer).
TutorialRules.RESET = "reset"
TutorialRules.START = "start"
TutorialRules.STAGE = "stage"

-- Bhop : sauts enchaînés à la suite, chacun repartant du sol en moins de BHOP_GROUND_MAX (fenêtre du bhop,
-- MovementConfig.BHOP_LAND_WINDOW) et à au moins BHOP_MIN_SPEED (on avance : un bhop sur place ne compte pas). Seuil
-- bas : Z + Espace tenus dès l'arrêt ne prennent que 6 studs/s au premier saut (8 au deuxième), mesuré (#702) ; à 20,
-- ce geste correct ne réussissait qu'après 7,2 s
TutorialRules.BHOP_CHAIN = 5
TutorialRules.BHOP_GROUND_MAX = 0.1
TutorialRules.BHOP_MIN_SPEED = 4
-- Air strafe : vitesse horizontale en l'air à tenir STRAFE_HOLD secondes (pas un pic d'un tick)
TutorialRules.STRAFE_SPEED = 45
TutorialRules.STRAFE_HOLD = 0.1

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

-- Cette méthode permet de juger le surf lorsque le joueur se pose : sur la plateforme d'arrivée, après être passé par
-- une face de surf (filet si un raccourci existait sans la rampe).
local function tickSurf(p: Progress, s: Sample)
	p.surfed = p.surfed or s.surfing
	return p.surfed and s.onGround and s.inGoal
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
