-- Indices du tutoriel (#702), règles pures et testées (tests/specs/TutorialHints.spec.luau) : à chaque tick, le geste du
-- joueur (touches tenues, sens où tourne la souris, sol ou air) donne l'erreur la plus utile à corriger, ou rien ; un
-- suivi la montre seulement si elle dure (pas de clignotement) et la retire peu après sa correction.
-- Variante B (« figer ») : une erreur faite en l'air fige le mouvement jusqu'à ce que le joueur fasse le bon geste
-- (fixes), le temps de lire la consigne ; le mouvement reprend alors avec sa vitesse.

local TutorialHints = {}

export type Hint =
	"HOLD_SPACE" -- au sol trop longtemps : garder Espace enfoncé
	| "FORWARD" -- bhop à l'arrêt : avancer
	| "RELEASE_FORWARD" -- Z tenu en l'air : il empêche de prendre de la vitesse
	| "PRESS_SIDE" -- souris qui tourne sans Q ni D
	| "SAME_SIDE" -- souris tournée du côté opposé à la touche
	| "TURN_MOUSE" -- Q ou D sans tourner la souris
	| "HOLD_RIGHT" -- sur la rampe sans tenir D
	| "RELEASE_FORWARD_RAMP" -- Z tenu sur la rampe : il fait glisser hors de la rampe (mesuré, #702)
	| "ALONG_RAMP" -- regard tourné vers la rampe ou vers le vide : freine ou fait sortir de la rampe

-- Geste d'un tick, vu par les indices
export type Gesture = {
	stage: "bhop" | "strafe" | "surf",
	onGround: boolean,
	groundTime: number, -- temps passé au sol d'affilée (s)
	surfing: boolean,
	speed: number, -- vitesse horizontale (studs/s)
	forward: boolean,
	left: boolean,
	right: boolean,
	jumpHeld: boolean,
	yawRate: number, -- vitesse de rotation de la caméra (°/s, positif vers la droite), lissée
	aim: number, -- cap de la caméra par rapport à l'avant de la piste (°, -180 à 180, positif vers la droite)
	backward: boolean, -- vitesse horizontale vers l'arrière de la caméra (produit scalaire négatif)
}

-- Seuils : rotation franche ou à l'arrêt (°/s), séjour au sol qui casse le bhop (s), vitesse « à l'arrêt » (studs/s)
TutorialHints.TURNING = 30
TutorialHints.STILL = 12
TutorialHints.GROUND_TOO_LONG = 0.25
TutorialHints.STOPPED_SPEED = 10
-- Suivi : une erreur s'affiche après SHOW_DELAY d'affilée, reste CLEAR_DELAY après sa correction
TutorialHints.SHOW_DELAY = 0.35
TutorialHints.CLEAR_DELAY = 0.6
-- Indices qui figent le mouvement en variante B (erreurs faites en l'air), et temps sans nouveau gel après une reprise
TutorialHints.FREEZING = {
	RELEASE_FORWARD = true,
	PRESS_SIDE = true,
	SAME_SIDE = true,
	HOLD_RIGHT = true,
	RELEASE_FORWARD_RAMP = true,
	ALONG_RAMP = true,
}
-- Surf : écart du regard (°) à l'axe de la rampe au-delà duquel l'indice part, et en deçà duquel la variante figée
-- reprend. La rampe tolère -12° à +20° (mesuré, #702) : l'indice prévient avant la limite, sans parler pour rien.
TutorialHints.AIM_OFF = 10
TutorialHints.AIM_OK = 5
TutorialHints.FREEZE_COOLDOWN = 2

-- Cette méthode permet de trouver l'erreur à montrer au bhop lorsque le joueur est au sol ou à l'arrêt.
local function bhopHint(g: Gesture): Hint?
	if g.onGround and g.groundTime > TutorialHints.GROUND_TOO_LONG then
		if not g.forward and g.speed < TutorialHints.STOPPED_SPEED then
			return "FORWARD"
		end
		return "HOLD_SPACE"
	end
	return nil
end

-- Cette méthode permet de trouver l'erreur à montrer à l'air strafe : en l'air, Z tenu, puis souris sans touche, puis
-- souris du mauvais côté, puis touche sans souris ; au sol trop longtemps, Espace.
local function strafeHint(g: Gesture): Hint?
	if g.onGround then
		if g.groundTime > TutorialHints.GROUND_TOO_LONG then
			return "HOLD_SPACE"
		end
		return nil
	end
	if g.forward then
		return "RELEASE_FORWARD"
	end
	local side = g.left or g.right
	if not side then
		if math.abs(g.yawRate) > TutorialHints.TURNING then
			return "PRESS_SIDE"
		end
		return nil
	end
	-- En marche arrière (rebond sur un mur), la souris du côté opposé à la touche est le bon geste : pas d'indice
	local opposite = (g.right and g.yawRate < -TutorialHints.TURNING) or (g.left and g.yawRate > TutorialHints.TURNING)
	if opposite and not g.backward then
		return "SAME_SIDE"
	end
	if math.abs(g.yawRate) < TutorialHints.STILL then
		return "TURN_MOUSE"
	end
	return nil
end

-- Cette méthode permet de trouver l'erreur à montrer au surf, sur la rampe : Z tenu, puis D pas tenu (ou Q), puis
-- regard écarté de l'axe de la rampe.
local function surfHint(g: Gesture): Hint?
	if not g.surfing then
		return nil
	end
	if g.forward then
		return "RELEASE_FORWARD_RAMP"
	end
	if not g.right or g.left then
		return "HOLD_RIGHT"
	end
	if math.abs(g.aim) > TutorialHints.AIM_OFF then
		return "ALONG_RAMP"
	end
	return nil
end

-- Cette méthode permet de donner l'erreur la plus utile à corriger dans le geste d'un tick lorsque le client le juge ;
-- nil si le geste est bon (ou sans rapport avec l'étape).
function TutorialHints.classify(g: Gesture): Hint?
	if g.stage == "bhop" then
		return bhopHint(g)
	elseif g.stage == "strafe" then
		return strafeHint(g)
	end
	return surfHint(g)
end

-- Cette méthode permet de savoir si le geste corrige un indice figé (variante B) lorsque le mouvement est gelé : la
-- consigne est suivie, le mouvement peut reprendre.
function TutorialHints.fixes(hint: Hint, g: Gesture): boolean
	if hint == "HOLD_RIGHT" or hint == "RELEASE_FORWARD_RAMP" then
		return g.right and not g.left and not g.forward
	elseif hint == "ALONG_RAMP" then
		return math.abs(g.aim) < TutorialHints.AIM_OK
	end
	local turningRight = g.yawRate > TutorialHints.TURNING
	local turningLeft = g.yawRate < -TutorialHints.TURNING
	local sameSide = (g.right and not g.left and turningRight) or (g.left and not g.right and turningLeft)
	if hint == "RELEASE_FORWARD" then
		return not g.forward and (g.left or g.right)
	end
	return not g.forward and sameSide
end

export type Tracker = {
	candidate: Hint?, -- erreur vue, pas encore montrée
	candidateTime: number,
	shown: Hint?, -- erreur montrée
	clearTime: number, -- temps écoulé depuis que l'erreur montrée n'est plus vue
}

-- Cette méthode permet de créer le suivi des indices lorsque le joueur part d'une étape.
function TutorialHints.newTracker(): Tracker
	return { candidate = nil, candidateTime = 0, shown = nil, clearTime = 0 }
end

-- Cette méthode permet d'avancer le suivi d'un tick lorsque le client a classé le geste ; renvoie l'indice à afficher
-- (nil : rien). Une erreur doit durer SHOW_DELAY pour apparaître ; la montrée reste CLEAR_DELAY après sa correction,
-- sauf si une autre erreur la remplace.
function TutorialHints.update(t: Tracker, seen: Hint?, dt: number): Hint?
	if seen and seen == t.shown then
		t.clearTime = 0
		t.candidate = nil
		return t.shown
	end
	if seen ~= t.candidate then
		t.candidate = seen
		t.candidateTime = 0
	end
	if seen then
		t.candidateTime += dt
		if t.candidateTime >= TutorialHints.SHOW_DELAY then
			t.shown = seen
			t.clearTime = 0
			t.candidate = nil
			return t.shown
		end
	end
	if t.shown then
		t.clearTime += dt
		if t.clearTime >= TutorialHints.CLEAR_DELAY then
			t.shown = nil
		end
	end
	return t.shown
end

return TutorialHints
