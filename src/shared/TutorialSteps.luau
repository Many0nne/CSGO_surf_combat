-- Sous-gestes du tutoriel (#702), règle pure et testée (tests/specs/TutorialSteps.spec.luau). Retour de l'utilisateur :
-- « affiche les étapes une par une, pas toutes d'un coup : quand il l'a fait, il l'a compris ». Chaque étape est découpée
-- en sous-gestes, montrés seuls, dans l'ordre, jusqu'à ce que le joueur les ait faits :
-- - bhop : [Z] avance, puis [ESPACE] garde enfoncé (compteur de sauts) ;
-- - air strafe : [Z barrée] lâche Z en l'air (un saut fait sans Z), puis [Q] + souris | [D] + souris (vitesse) ;
-- - surf : [D] + arête.
-- Un sous-geste acquis l'est pour tout le tutoriel (une chute qui relance l'étape ne le remontre pas) ; il ne revient
-- qu'en indice d'erreur s'il est refait de travers. Un indice qui parle d'un sous-geste pas encore montré se tait.

local TutorialSteps = {}

export type Step = "bhop.forward" | "bhop.jump" | "strafe.release" | "strafe.turn" | "surf.ride"
export type Stage = "bhop" | "strafe" | "surf"

-- Ordre des sous-gestes dans tout le tutoriel, puis par étape
TutorialSteps.ORDER = { "bhop.forward", "bhop.jump", "strafe.release", "strafe.turn", "surf.ride" } :: { Step }
TutorialSteps.BY_STAGE = {
	bhop = { "bhop.forward", "bhop.jump" },
	strafe = { "strafe.release", "strafe.turn" },
	surf = { "surf.ride" },
} :: { [Stage]: { Step } }

-- Acquis : Z tenu à au moins MOVING_SPEED (studs/s) ; Z lâché RELEASE_AIR s d'affilée en l'air (un saut sans Z)
TutorialSteps.MOVING_SPEED = 8
TutorialSteps.RELEASE_AIR = 0.3

-- Sous-geste dont parle chaque indice (TutorialHints)
local HINT_STEP: { [string]: Step } = {
	FORWARD = "bhop.forward",
	HOLD_SPACE = "bhop.jump",
	RELEASE_FORWARD = "strafe.release",
	PRESS_SIDE = "strafe.turn",
	SAME_SIDE = "strafe.turn",
	TURN_MOUSE = "strafe.turn",
	HOLD_RIGHT = "surf.ride",
	RELEASE_FORWARD_RAMP = "surf.ride",
	ALONG_RAMP = "surf.ride",
}
-- Indices qui redisent la consigne du sous-geste affiché : tus tant que ce sous-geste est la consigne
local REPEATS_INSTRUCTION = { FORWARD = true, HOLD_SPACE = true, RELEASE_FORWARD = true, HOLD_RIGHT = true }

export type State = {
	acquired: { [Step]: boolean },
	airFree: number, -- temps en l'air d'affilée sans Z (s)
}

export type Sample = {
	dt: number,
	onGround: boolean,
	forward: boolean,
	speed: number, -- vitesse horizontale (studs/s)
}

-- Cette méthode permet de créer la progression des sous-gestes lorsque le joueur entre dans le tutoriel (et non à chaque
-- départ d'étape : un sous-geste acquis le reste).
function TutorialSteps.newState(): State
	return { acquired = {}, airFree = 0 }
end

-- Cette méthode permet de donner le sous-geste à montrer dans une étape lorsque la consigne est affichée : le premier
-- pas encore acquis, ou le dernier de l'étape si tous le sont.
function TutorialSteps.current(state: State, stage: Stage): Step
	local steps = TutorialSteps.BY_STAGE[stage]
	for _, step in steps do
		if not state.acquired[step] then
			return step
		end
	end
	return steps[#steps]
end

-- Cette méthode permet de faire avancer les sous-gestes d'un pas du mouvement lorsque le client le juge ; renvoie le
-- sous-geste acquis à ce pas (nil sinon). Les derniers sous-gestes d'une étape s'acquièrent par sa réussite
-- (completeStage).
function TutorialSteps.observe(state: State, stage: Stage, s: Sample): Step?
	local step = TutorialSteps.current(state, stage)
	if state.acquired[step] then
		return nil
	end
	if step == "bhop.forward" then
		if s.forward and s.speed >= TutorialSteps.MOVING_SPEED then
			state.acquired[step] = true
			return step
		end
	elseif step == "strafe.release" then
		state.airFree = if not s.onGround and not s.forward then state.airFree + s.dt else 0
		if state.airFree >= TutorialSteps.RELEASE_AIR then
			state.acquired[step] = true
			return step
		end
	end
	return nil
end

-- Cette méthode permet de noter acquis tous les sous-gestes d'une étape lorsqu'elle est réussie.
function TutorialSteps.completeStage(state: State, stage: Stage)
	for _, step in TutorialSteps.BY_STAGE[stage] do
		state.acquired[step] = true
	end
end

-- Cette méthode permet de savoir si un indice peut s'afficher lorsque le suivi en montre un : il parle d'un sous-geste
-- déjà montré (acquis, ou consigne en cours), et ne redit pas la consigne affichée.
function TutorialSteps.allowsHint(state: State, stage: Stage, hint: string): boolean
	local step = HINT_STEP[hint]
	if not step then
		return false
	end
	local current = TutorialSteps.current(state, stage)
	if step == current then
		return not REPEATS_INSTRUCTION[hint] or state.acquired[step] == true
	end
	return state.acquired[step] == true
end

return TutorialSteps
