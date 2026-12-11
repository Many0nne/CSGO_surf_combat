-- Sonde de mesure du tutoriel (#702, Studio seulement) : joue un geste par entrées virtuelles (touches et caméra posées
-- à chaque tick du mouvement, comme le rejeu de parcours #379) dans l'étape où se trouve le joueur, et écrit ce que les
-- règles de réussite (TutorialRules) en pensent : vitesse atteinte, sauts enchaînés, but du surf atteint ou chute.
-- Sert à régler les seuils, geste correct contre geste raté (docs/ui.md « Tutoriel »).
-- Usage (playtest, contexte Server) : `DebugTutorial` = étape, puis attribut joueur `DebugTutorialProbe` = un geste de
-- PATTERNS ci-dessous, posé en contexte Client (remis à nil par le client à la fin). Le joueur repart du départ de l'étape (remote Tutorial), le
-- geste se joue, puis des lignes `[TutorialProbe]` le résument ; l'attribut revient à nil.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MovementConfig = require(Shared:WaitForChild("MovementConfig"))
local TutorialLayout = require(Shared:WaitForChild("TutorialLayout"))
local TutorialRules = require(Shared:WaitForChild("TutorialRules"))

local ATTRIBUTE = "DebugTutorialProbe"
local TICK = 1 / 64
local START_WAIT = 3 -- s au plus pour être replacé au départ
local SETTLE = 0.4 -- s posé au départ avant de jouer (correction appliquée, au sol)
local FREEZE_HOLD = 8 -- s figé par « geste@t » avant de rendre le mouvement
local KICKOFF = 0.4 -- s de course (Z) avant d'air strafer
-- Saut « au bord » de la plateforme de départ du surf (repère de l'étape), 3 studs avant son bord
local EDGE_Z = TutorialLayout.SURF.start.z - TutorialLayout.SURF.start.size.Z / 2 + 3

type Deps = {
	player: Player,
	fpsCamera: any, -- FPSCamera (setAngles, setScripted)
	movement: any, -- MovementController (setTickHook, getVelocity, isGrounded, isSurfing)
	input: any, -- InputModule (setVirtual, applyVirtual)
	tutorial: any, -- TutorialClient (stage, reset, onPlaced)
}

-- État d'un tick vu par un geste : temps depuis le départ, vitesse, sol, surf, position dans le repère de l'étape
type View = { t: number, velocity: Vector3, onGround: boolean, surfing: boolean, pos: Vector3, groundTime: number }
-- Un geste : touches tenues et appuis de ce tick, cap et tangage de la caméra (degrés)
type Gesture = { held: { [string]: boolean }, presses: { [string]: boolean }, yaw: number, pitch: number }
type Pattern = { stage: TutorialLayout.Stage, duration: number, play: (View, any) -> Gesture }

-- Cette méthode permet de calculer le cap (degrés) d'une vitesse horizontale du monde, relatif à l'avant des pistes,
-- lorsqu'un geste aligne la caméra dessus (les gestes donnent des caps relatifs, 0 = avant de la piste).
local function headingOf(v: Vector3): number
	return math.deg(math.atan2(v.X, -v.Z)) - TutorialLayout.YAW
end

-- Cette méthode permet de fabriquer un geste de surf lorsqu'une variante le joue : Z jusqu'à la rampe, puis `onRamp`
-- donne touches et cap (relatif) une fois la rampe touchée.
local function surfGesture(onRamp: (View, any) -> ({ [string]: boolean }, number))
	return function(v: View, memo: any): Gesture
		memo.surfed = memo.surfed or v.surfing
		if memo.surfed then
			local held, yaw = onRamp(v, memo)
			return { held = held, presses = {}, yaw = yaw, pitch = -10 }
		end
		return { held = { forward = true }, presses = {}, yaw = 0, pitch = -38 }
	end
end

-- Cette méthode permet de donner le centre de la plateforme d'arrivée du surf (repère de l'étape) lorsqu'un geste
-- regarde « vers l'arrivée » ; relu à chaque appel (cotes réglables à chaud dans Studio).
local function goalCenter(): Vector3
	local s = TutorialLayout.SURF
	return Vector3.new(s.goal.x, 0, TutorialLayout.goalNearZ() - s.goal.length / 2)
end

-- Cette méthode permet de fabriquer un geste d'air strafe alterné lorsqu'une variante le joue : touche D puis Q tous les
-- `period` secondes, caméra tournée à `rate` degrés/s du côté `side` (1 = même côté que la touche, -1 = opposé),
-- Espace tenu ; w = Z gardé en l'air.
local function alternating(rate: number, period: number, side: number, keys: boolean, w: boolean)
	return function(v: View, memo: any): Gesture
		memo.yaw = memo.yaw or 0
		if v.t < KICKOFF then
			return { held = { forward = true, jump = true }, presses = {}, yaw = 0, pitch = 0 }
		end
		-- Premier virage d'une demi-période : le cap oscille autour de l'axe de la piste (comme un joueur qui vise devant
		-- lui) au lieu de dériver d'un côté
		local right = math.floor((v.t - KICKOFF + period / 2) / period) % 2 == 0
		memo.yaw += (if right then 1 else -1) * side * rate * TICK
		local held = { jump = true, forward = w }
		if keys then
			held.right = right
			held.left = not right
		end
		return { held = held, presses = {}, yaw = memo.yaw, pitch = 0 }
	end
end

-- Gestes mesurés, par étape. Bornes : *-opt est le geste parfait (borne haute), les autres imitent un joueur.
local PATTERNS: { [string]: Pattern } = {
	-- Bhop : Z + Espace tenu (correct) ; Espace tapé à chaque atterrissage, mais 0,2 s trop tard ; course seule
	["bhop-hold"] = {
		stage = "bhop",
		duration = 8,
		play = function()
			return { held = { forward = true, jump = true }, presses = {}, yaw = 0, pitch = 0 }
		end,
	},
	["bhop-run-hold"] = {
		stage = "bhop",
		duration = 8,
		play = function(v: View)
			return { held = { forward = true, jump = v.t >= 0.5 }, presses = {}, yaw = 0, pitch = 0 }
		end,
	},
	["bhop-late"] = {
		stage = "bhop",
		duration = 8,
		play = function(v: View)
			local press = v.onGround and v.groundTime >= 0.2 and v.groundTime < 0.2 + TICK
			return { held = { forward = true }, presses = { jump = press }, yaw = 0, pitch = 0 }
		end,
	},
	["bhop-run"] = {
		stage = "bhop",
		duration = 8,
		play = function()
			return { held = { forward = true }, presses = {}, yaw = 0, pitch = 0 }
		end,
	},
	-- Air strafe (Espace tenu partout) : parfait (souris alignée sur la vitesse, D tenu) ; humain synchrone (Q/D alternés,
	-- souris du même côté, 120 °/s puis 200 °/s) ; souris du côté opposé ; Z gardé ; souris sans Q/D ; bhop sans strafe
	["strafe-opt"] = {
		stage = "strafe",
		duration = 6,
		play = function(v: View)
			if v.t < KICKOFF then
				return { held = { forward = true, jump = true }, presses = {}, yaw = 0, pitch = 0 }
			end
			return { held = { right = true, jump = true }, presses = {}, yaw = headingOf(v.velocity), pitch = 0 }
		end,
	},
	["strafe-sync"] = { stage = "strafe", duration = 20, play = alternating(120, 0.6, 1, true, false) },
	["strafe-sync-fast"] = { stage = "strafe", duration = 20, play = alternating(200, 0.5, 1, true, false) },
	["strafe-opposite"] = { stage = "strafe", duration = 8, play = alternating(120, 0.6, -1, true, false) },
	["strafe-w"] = { stage = "strafe", duration = 20, play = alternating(120, 0.6, 1, true, true) },
	["strafe-mouse"] = { stage = "strafe", duration = 8, play = alternating(120, 0.6, 1, false, false) },
	["strafe-bhop"] = {
		stage = "strafe",
		duration = 20,
		play = function()
			return { held = { forward = true, jump = true }, presses = {}, yaw = 0, pitch = 0 }
		end,
	},
	["strafe-w-long"] = { stage = "strafe", duration = 20, play = alternating(120, 0.6, 1, true, true) },
	-- Gestes ratés tenus 40 s, pour capturer l'indice qu'ils déclenchent (souris du côté opposé, Z gardé)
	["cap-opposite"] = { stage = "strafe", duration = 40, play = alternating(120, 0.6, -1, true, false) },
	["cap-forward"] = { stage = "strafe", duration = 40, play = alternating(120, 0.6, 1, true, true) },
	-- Surf (regard baissé de 18° au départ, comme le joueur) : Z jusqu'à la rampe, puis sur la rampe :
	-- surf-ok : D, regard le long de la rampe ; surf-goal : D, regard vers le centre de l'arrivée (débutant qui lit
	-- « jusqu'au bout ») ; surf-dw : D + Z ; surf-release : D lâché à mi-rampe ; surf-in / surf-out : D, regard tourné
	-- de 20° vers la rampe / vers le vide ; surf-none : aucune touche ; surf-wrong : Q ; surf-jump : saut au bord ;
	-- surf-bhop : Z + Espace ; surf-airstrafe : saut au bord puis air strafe synchrone (raccourci tenté)
	["surf-ok"] = {
		stage = "surf",
		duration = 12,
		play = surfGesture(function()
			return { right = true }, 0
		end),
	},
	["surf-goal"] = {
		stage = "surf",
		duration = 12,
		play = surfGesture(function(v: View)
			local to = goalCenter() - Vector3.new(v.pos.X, 0, v.pos.Z)
			return { right = true }, math.deg(math.atan2(to.X, -to.Z))
		end),
	},
	["surf-dw"] = {
		stage = "surf",
		duration = 12,
		play = surfGesture(function()
			return { right = true, forward = true }, 0
		end),
	},
	["surf-release"] = {
		stage = "surf",
		duration = 12,
		play = surfGesture(function(v: View)
			local mid = TutorialLayout.lowestRidge().Z
			return { right = v.pos.Z > mid }, 0
		end),
	},
	["surf-in"] = {
		stage = "surf",
		duration = 12,
		play = surfGesture(function()
			return { right = true }, 20
		end),
	},
	["surf-out"] = {
		stage = "surf",
		duration = 12,
		play = surfGesture(function()
			return { right = true }, -20
		end),
	},
	["surf-in4"] = {
		stage = "surf",
		duration = 12,
		play = surfGesture(function()
			return { right = true }, 4
		end),
	},
	["surf-out4"] = {
		stage = "surf",
		duration = 12,
		play = surfGesture(function()
			return { right = true }, -4
		end),
	},
	["surf-in8"] = {
		stage = "surf",
		duration = 12,
		play = surfGesture(function()
			return { right = true }, 8
		end),
	},
	["surf-out8"] = {
		stage = "surf",
		duration = 12,
		play = surfGesture(function()
			return { right = true }, -8
		end),
	},
	["surf-in12"] = {
		stage = "surf",
		duration = 12,
		play = surfGesture(function()
			return { right = true }, 12
		end),
	},
	["surf-out12"] = {
		stage = "surf",
		duration = 12,
		play = surfGesture(function()
			return { right = true }, -12
		end),
	},
	["surf-in10"] = {
		stage = "surf",
		duration = 12,
		play = surfGesture(function()
			return { right = true }, 10
		end),
	},
	["surf-out10"] = {
		stage = "surf",
		duration = 12,
		play = surfGesture(function()
			return { right = true }, -10
		end),
	},
	["surf-none"] = {
		stage = "surf",
		duration = 12,
		play = surfGesture(function()
			return {}, 0
		end),
	},
	["surf-wrong"] = {
		stage = "surf",
		duration = 12,
		play = surfGesture(function()
			return { left = true }, 0
		end),
	},
	["surf-jump"] = {
		stage = "surf",
		duration = 12,
		play = function(v: View, memo: any)
			local press = not memo.jumped and v.onGround and v.pos.Z <= EDGE_Z
			memo.jumped = memo.jumped or press
			return { held = { forward = true }, presses = { jump = press }, yaw = 0, pitch = -38 }
		end,
	},
	["surf-bhop"] = {
		stage = "surf",
		duration = 12,
		play = function()
			return { held = { forward = true, jump = true }, presses = {}, yaw = 0, pitch = -38 }
		end,
	},
	["surf-airstrafe"] = {
		stage = "surf",
		duration = 12,
		play = function(v: View, memo: any)
			if not memo.jumped then
				local press = v.onGround and v.pos.Z <= EDGE_Z
				memo.jumped = press
				return { held = { forward = true }, presses = { jump = press }, yaw = 0, pitch = -38 }
			end
			memo.airT = (memo.airT or 0) + TICK
			memo.yaw = memo.yaw or 0
			local right = math.floor(memo.airT / 0.4) % 2 == 0
			memo.yaw += (if right then 1 else -1) * 150 * TICK
			return { held = { right = right, left = not right }, presses = {}, yaw = memo.yaw, pitch = 0 }
		end,
	},
}

local TutorialProbe = {}

-- Cette méthode permet de jouer un geste depuis le départ de son étape lorsque l'attribut est posé, puis d'écrire son
-- bilan ; rend clavier, souris et mouvement au joueur dans tous les cas.
-- Un nom précédé de « + » joue le geste dans le vrai parcours : pas de retour au départ, le tutoriel passe à l'étape
-- suivante à la réussite (déroulé chronométré), le geste s'arrête au changement d'étape.
local function run(deps: Deps, rawName: string)
	-- « geste@1.8 » fige le joueur 1,8 s après le départ, le temps d'une capture vue joueur (FREEZE_HOLD s)
	local base, freezeText = string.match(rawName, "^(.-)@([%d%.]+)$")
	local freezeAt = if freezeText then tonumber(freezeText) else nil
	rawName = base or rawName
	local advance = string.sub(rawName, 1, 1) == "+"
	local name = if advance then string.sub(rawName, 2) else rawName
	local pattern = PATTERNS[name]
	if not pattern then
		local names = {}
		for key in PATTERNS do
			table.insert(names, key)
		end
		table.sort(names)
		print("[TutorialProbe] geste inconnu : " .. name .. " ; gestes : " .. table.concat(names, ", "))
		return
	end
	if deps.tutorial.stage() ~= pattern.stage then
		print("[TutorialProbe] refusé : poser d'abord DebugTutorial = " .. pattern.stage .. " (contexte Server)")
		return
	end
	local char = deps.player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		print("[TutorialProbe] refusé : pas de personnage")
		return
	end
	-- Départ : replacé par le serveur, puis posé SETTLE secondes (parcours réel : déjà au départ, sans attente)
	if not advance then
		local placed = false
		local stopListening = deps.tutorial.onPlaced(function()
			placed = true
		end)
		deps.tutorial.reset()
		local waitedAt = os.clock()
		while not placed and os.clock() - waitedAt < START_WAIT do
			task.wait()
		end
		stopListening()
		if not placed then
			print("[TutorialProbe] refusé : pas replacé au départ")
			return
		end
		task.wait(SETTLE)
	end
	local startedClock = workspace:GetServerTimeNow()

	local airAt: { [number]: number } = {} -- premier instant en l'air à 45 et à 50 studs/s (strafe)
	local progress = TutorialRules.newProgress(pattern.stage)
	local memo = {}
	local t, groundTime = 0, 0
	local successAt: number? = nil
	local outcome = "durée écoulée"
	local finished = false
	local trace = {}
	local nextTrace = 0
	local minY = math.huge
	local speedAtLow, speedAtSuccess = 0, 0
	local travelled, minX, maxX, minZ = 0, math.huge, -math.huge, math.huge -- trajet (studs), emprise (repère de l'étape)

	-- Cette méthode permet de jouer un tick du geste lorsque le mouvement simule un pas : lecture de l'état du pas
	-- précédent, règle de réussite, puis touches et caméra de ce pas.
	local function onTick(hrp: BasePart)
		if finished then
			return
		end
		if advance and deps.tutorial.stage() ~= pattern.stage then
			outcome = "étape suivante"
			finished = true
			return
		end
		local velocity = deps.movement.getVelocity()
		local onGround = deps.movement.isGrounded()
		local surfing = deps.movement.isSurfing()
		groundTime = if onGround then groundTime + TICK else 0
		local pos = hrp.Position
		local localPos = TutorialLayout.toLocal(pattern.stage, pos)
		minY = math.min(minY, localPos.Y)
		-- Surf : vitesse au passage du creux de la crête (bas de la descente)
		if pattern.stage == "surf" and speedAtLow == 0 and localPos.Z <= TutorialLayout.lowestRidge().Z then
			speedAtLow = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
		end
		local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
		travelled += speed * TICK
		minX, maxX, minZ = math.min(minX, localPos.X), math.max(maxX, localPos.X), math.min(minZ, localPos.Z)
		if not onGround then
			for _, threshold in { 45, 50, 100 } do
				if speed >= threshold and not airAt[threshold] then
					airAt[threshold] = t
				end
			end
		end
		local ok = TutorialRules.tick(progress, {
			dt = TICK,
			onGround = onGround,
			surfing = surfing,
			speed = speed,
			inGoal = TutorialLayout.inGoal(pos),
		})
		if ok and not successAt then
			speedAtSuccess = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
			successAt = t
		end
		if t >= nextTrace then
			table.insert(trace, string.format("%.1f:%.0f", t, speed))
			nextTrace += 0.5
		end
		if TutorialLayout.isOut(pattern.stage, pos) then
			outcome = "sorti (chute ou bout de piste)"
			finished = true
			return
		end
		if pattern.stage == "surf" and successAt then
			outcome = "but atteint"
			finished = true
			return
		end
		if t >= pattern.duration then
			finished = true
			return
		end
		if freezeAt and t >= freezeAt then
			outcome = "figé pour une capture"
			finished = true
			deps.movement.setFrozen(true)
			task.delay(FREEZE_HOLD, function()
				deps.movement.setFrozen(false)
			end)
			return
		end
		local view: View = {
			t = t,
			velocity = velocity,
			onGround = onGround,
			surfing = surfing,
			pos = localPos,
			groundTime = groundTime,
		}
		local gesture = pattern.play(view, memo)
		deps.fpsCamera.setAngles(gesture.yaw + TutorialLayout.YAW, gesture.pitch)
		deps.input.applyVirtual(gesture.held, gesture.presses)
		t += TICK
	end

	if not deps.movement.setTickHook(onTick) then
		print("[TutorialProbe] refusé : un autre outil tient déjà le mouvement")
		return
	end
	deps.input.setVirtual(true)
	deps.fpsCamera.setScripted(true)
	-- Le tutoriel ne passe pas à l'étape suivante pendant la mesure
	deps.tutorial.setMeasuring(not advance)
	local startedAt = os.clock()
	while not finished and os.clock() - startedAt < pattern.duration + 10 do
		task.wait()
	end
	deps.movement.setTickHook(nil)
	deps.input.setVirtual(false)
	deps.fpsCamera.setScripted(false)
	deps.tutorial.setMeasuring(false)

	-- Cette méthode permet d'écrire l'instant où un seuil a été atteint en l'air lorsque le bilan est composé.
	local function at(threshold: number): string
		local value = airAt[threshold]
		return if value then string.format("%.2f s", value) else "jamais"
	end
	print(
		string.format(
			"[TutorialProbe] %s : %s après %.2f s ; réussite %s ; vitesse max %.1f studs/s (course %d) ; série bhop %d ; "
				.. "sur la face %.2f s ; y min %.1f ; en l'air 45 : %s, 50 : %s ; au creux %.0f, à l'arrivée %.0f studs/s",
			name,
			outcome,
			t,
			if successAt then string.format("à %.2f s", successAt) else "NON",
			progress.maxSpeed,
			MovementConfig.RUN_SPEED,
			progress.chain,
			progress.surfTime,
			minY,
			at(45),
			at(50),
			speedAtLow,
			speedAtSuccess
		)
	)
	print(
		string.format(
			"[TutorialProbe] %s horloge serveur %.2f → %.2f",
			rawName,
			startedClock,
			workspace:GetServerTimeNow()
		)
	)
	print("[TutorialProbe] " .. name .. " vitesse (t:studs/s) " .. table.concat(trace, " "))
	print(
		string.format(
			"[TutorialProbe] %s 100 studs/s en l'air : %s ; trajet %.0f studs ; x de %.0f à %.0f ; z jusqu'à %.0f",
			name,
			at(100),
			travelled,
			minX,
			maxX,
			minZ
		)
	)
end

-- Cette méthode permet de brancher la sonde lorsque le client démarre (Studio seulement) : un geste par valeur de
-- l'attribut, l'attribut remis à nil à la fin.
function TutorialProbe.init(deps: Deps)
	if not RunService:IsStudio() then
		return
	end
	local busy = false
	deps.player:GetAttributeChangedSignal(ATTRIBUTE):Connect(function()
		local value = deps.player:GetAttribute(ATTRIBUTE)
		if type(value) ~= "string" or busy then
			return
		end
		busy = true
		local ok, err = pcall(run, deps, value)
		if not ok then
			warn("[TutorialProbe] erreur : " .. tostring(err))
			deps.movement.setTickHook(nil)
			deps.input.setVirtual(false)
			deps.fpsCamera.setScripted(false)
			deps.tutorial.setMeasuring(false)
		end
		busy = false
		deps.player:SetAttribute(ATTRIBUTE, nil)
	end)
end

return TutorialProbe
