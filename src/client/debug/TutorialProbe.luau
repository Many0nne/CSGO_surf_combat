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
local KICKOFF = 0.4 -- s de course (Z) avant d'air strafer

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

-- Cette méthode permet de calculer le cap (degrés) d'une vitesse horizontale lorsqu'un geste aligne la caméra dessus
-- (cap 0 = -Z, positif vers +X).
local function headingOf(v: Vector3): number
	return math.deg(math.atan2(v.X, -v.Z))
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
		local right = math.floor((v.t - KICKOFF) / period) % 2 == 0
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
	["strafe-sync"] = { stage = "strafe", duration = 8, play = alternating(120, 0.6, 1, true, false) },
	["strafe-sync-fast"] = { stage = "strafe", duration = 8, play = alternating(200, 0.5, 1, true, false) },
	["strafe-opposite"] = { stage = "strafe", duration = 8, play = alternating(120, 0.6, -1, true, false) },
	["strafe-w"] = { stage = "strafe", duration = 8, play = alternating(120, 0.6, 1, true, true) },
	["strafe-mouse"] = { stage = "strafe", duration = 8, play = alternating(120, 0.6, 1, false, false) },
	["strafe-bhop"] = {
		stage = "strafe",
		duration = 8,
		play = function()
			return { held = { forward = true, jump = true }, presses = {}, yaw = 0, pitch = 0 }
		end,
	},
	-- Surf : Z jusqu'à la rampe, puis D tenu (vers la rampe), regard le long de la rampe (correct) ; aucune touche sur la
	-- rampe ; Q (côté opposé) ; saut au bord sans la rampe, Z tenu ; bhop Z + Espace ; saut au bord puis air strafe
	-- synchrone pour tenter d'atteindre l'arrivée sans surfer
	["surf-ok"] = {
		stage = "surf",
		duration = 12,
		play = function(v: View, memo: any)
			memo.surfed = memo.surfed or v.surfing
			if memo.surfed then
				return { held = { right = true }, presses = {}, yaw = 0, pitch = 0 }
			end
			return { held = { forward = true }, presses = {}, yaw = 0, pitch = 0 }
		end,
	},
	["surf-none"] = {
		stage = "surf",
		duration = 12,
		play = function(v: View, memo: any)
			memo.surfed = memo.surfed or v.surfing
			return { held = { forward = not memo.surfed }, presses = {}, yaw = 0, pitch = 0 }
		end,
	},
	["surf-wrong"] = {
		stage = "surf",
		duration = 12,
		play = function(v: View, memo: any)
			memo.surfed = memo.surfed or v.surfing
			if memo.surfed then
				return { held = { left = true }, presses = {}, yaw = 0, pitch = 0 }
			end
			return { held = { forward = true }, presses = {}, yaw = 0, pitch = 0 }
		end,
	},
	["surf-jump"] = {
		stage = "surf",
		duration = 12,
		play = function(v: View, memo: any)
			local press = not memo.jumped and v.onGround and v.pos.Z <= -17
			memo.jumped = memo.jumped or press
			return { held = { forward = true }, presses = { jump = press }, yaw = 0, pitch = 0 }
		end,
	},
	["surf-bhop"] = {
		stage = "surf",
		duration = 12,
		play = function()
			return { held = { forward = true, jump = true }, presses = {}, yaw = 0, pitch = 0 }
		end,
	},
	["surf-airstrafe"] = {
		stage = "surf",
		duration = 12,
		play = function(v: View, memo: any)
			if not memo.jumped then
				local press = v.onGround and v.pos.Z <= -17
				memo.jumped = press
				return { held = { forward = true }, presses = { jump = press }, yaw = 0, pitch = 0 }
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
local function run(deps: Deps, name: string)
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
	-- Départ : replacé par le serveur, puis posé SETTLE secondes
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

	local origin = TutorialLayout.stageOrigin(pattern.stage)
	local progress = TutorialRules.newProgress(pattern.stage)
	local memo = {}
	local t, groundTime = 0, 0
	local successAt: number? = nil
	local outcome = "durée écoulée"
	local finished = false
	local trace = {}
	local nextTrace = 0
	local minY = math.huge

	-- Cette méthode permet de jouer un tick du geste lorsque le mouvement simule un pas : lecture de l'état du pas
	-- précédent, règle de réussite, puis touches et caméra de ce pas.
	local function onTick(hrp: BasePart)
		if finished then
			return
		end
		local velocity = deps.movement.getVelocity()
		local onGround = deps.movement.isGrounded()
		local surfing = deps.movement.isSurfing()
		groundTime = if onGround then groundTime + TICK else 0
		local pos = hrp.Position
		local localPos = pos - origin
		minY = math.min(minY, localPos.Y)
		local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
		local ok = TutorialRules.tick(progress, {
			dt = TICK,
			onGround = onGround,
			surfing = surfing,
			speed = speed,
			inGoal = TutorialLayout.inGoal(pos),
		})
		if ok and not successAt then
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
		local view: View = {
			t = t,
			velocity = velocity,
			onGround = onGround,
			surfing = surfing,
			pos = localPos,
			groundTime = groundTime,
		}
		local gesture = pattern.play(view, memo)
		deps.fpsCamera.setAngles(gesture.yaw, gesture.pitch)
		deps.input.applyVirtual(gesture.held, gesture.presses)
		t += TICK
	end

	if not deps.movement.setTickHook(onTick) then
		print("[TutorialProbe] refusé : un autre outil tient déjà le mouvement")
		return
	end
	deps.input.setVirtual(true)
	deps.fpsCamera.setScripted(true)
	local startedAt = os.clock()
	while not finished and os.clock() - startedAt < pattern.duration + 10 do
		task.wait()
	end
	deps.movement.setTickHook(nil)
	deps.input.setVirtual(false)
	deps.fpsCamera.setScripted(false)

	print(
		string.format(
			"[TutorialProbe] %s : %s après %.2f s ; réussite %s ; vitesse max %.1f studs/s (course %d) ; série bhop %d ; "
				.. "surf vu %s ; y min %.1f",
			name,
			outcome,
			t,
			if successAt then string.format("à %.2f s", successAt) else "NON",
			progress.maxSpeed,
			MovementConfig.RUN_SPEED,
			progress.chain,
			tostring(progress.surfed),
			minY
		)
	)
	print("[TutorialProbe] " .. name .. " vitesse (t:studs/s) " .. table.concat(trace, " "))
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
		end
		busy = false
		deps.player:SetAttribute(ATTRIBUTE, nil)
	end)
end

return TutorialProbe
