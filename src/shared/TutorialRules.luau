-- Règles de réussite du tutoriel (#702), pures et testées (tests/specs/TutorialRules.spec.luau). Le client les
-- applique à chaque tick du mouvement (64 Hz) : état sol ou air du tick (avant le saut de ce tick), surf, vitesse
-- horizontale, position sur le but du surf (TutorialLayout.inGoal). Seuils mesurés en Studio, geste correct contre
-- geste raté : docs/ui.md « Tutoriel ».

local TutorialRules = {}

-- Attribut posé par le serveur sur un personnage du tutoriel : ni classement, ni relais aux autres, ni cible des bots
TutorialRules.ATTRIBUTE = "InTutorial"
-- Messages du remote Tutorial, toujours suivis d'une étape ("" si aucune).
-- Client → serveur : READY (client prêt, le serveur le fait entrer s'il doit voir le tutoriel), RESET (repartir du
-- départ de l'étape), DONE (étape réussie), REPLAY (rejouer depuis APPRENDRE), RESUME (reprise après un indice figé :
-- l'anti-vol repart de là). Serveur → client : START (entrée dans le tutoriel), STAGE (placé au départ d'une étape),
-- FINISH (tutoriel fini, le client entre dans la manche), FAILED (personnage impossible à charger, retour au menu).
TutorialRules.READY = "ready"
TutorialRules.RESET = "reset"
TutorialRules.DONE = "done"
TutorialRules.REPLAY = "replay"
TutorialRules.RESUME = "resume"
TutorialRules.FREEZE = "freeze" -- client → serveur : figé en l'air (variante B), anti-vol suspendu jusqu'à RESUME
TutorialRules.START = "start"
TutorialRules.STAGE = "stage"
TutorialRules.FINISH = "finish"
TutorialRules.FAILED = "failed"
TutorialRules.CLIENT_MESSAGES = {
	TutorialRules.READY,
	TutorialRules.RESET,
	TutorialRules.DONE,
	TutorialRules.REPLAY,
	TutorialRules.RESUME,
	TutorialRules.FREEZE,
}
TutorialRules.STAGE_ARGS = { "", "bhop", "strafe", "surf" }

-- Première visite : enregistrement du tutoriel (TutorialStore) lu "done" (fait), "none" (jamais écrit) ou "unknown"
-- (lecture en échec, Studio sans accès aux API compris) ; statsFresh = StatsStore.isNewcomer (true : aucune stat
-- enregistrée, false : joueur existant, nil : chargement en échec).
export type Record = "done" | "none" | "unknown"

-- Cette méthode permet de décider si un joueur qui arrive doit passer par le tutoriel lorsque ses données sont lues :
-- seulement un compte neuf (ni tutoriel fait, ni statistiques) ; au moindre doute, pas de tutoriel (un ancien joueur
-- ne doit jamais s'y retrouver à cause d'une lecture en échec).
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
-- Air strafe : vitesse horizontale en l'air à tenir STRAFE_HOLD secondes (pas un pic d'un tick). 50 (1,67 × la course,
-- #702) : le geste humain lent (Q/D et souris du même côté, 120 °/s) l'atteint en 4,8 s, « Z gardé » ne l'atteint pas
-- en 20 s (mesures : docs/ui.md « Tutoriel »)
TutorialRules.STRAFE_SPEED = 50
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

-- Cette méthode permet de juger le surf lorsque le joueur se pose : sur la plateforme d'arrivée, après être resté
-- SURF_MIN_TIME sur la rampe. Le contact de surf n'est vu que par instants pendant une glissade (0,23 à 0,36 s comptés
-- sur une descente de 2 s, mesuré) : est « sur la rampe » tout tick à moins de SURF_GRACE du dernier contact.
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
