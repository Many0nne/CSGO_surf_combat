-- Tutoriel jouable (#702), côté client. Le serveur décide de l'entrée et des placements (TutorialService, remote
-- Tutorial) ; le client juge le geste et guide :
-- - START : quitte le menu et attend le personnage (GameStateController.enterTutorial) ; STAGE : placé au départ d'une
--   étape (arrivée, chute, étape suivante), regard vers la piste, consigne affichée (TutorialHUD).
-- - À chaque pas du mouvement : règle de réussite (TutorialRules) ; réussie, « RÉUSSI » puis DONE au serveur, qui place
--   à l'étape suivante ou finit (FINISH → entrée dans la manche, GameStateController.finishTutorial).
-- - À chaque image : indice en direct (TutorialHints). Variante A : bande d'indice seule. Variante B : une erreur faite
--   en l'air fige le mouvement (MovementController.setFrozen) jusqu'au bon geste, puis RESUME au serveur (anti-vol).
-- Studio : attribut joueur `DebugTutorialHint` = "A" | "B" choisit la variante (défaut VARIANT).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))
local TutorialHints = require(Shared:WaitForChild("TutorialHints"))
local TutorialLayout = require(Shared:WaitForChild("TutorialLayout"))
local TutorialRules = require(Shared:WaitForChild("TutorialRules"))
local TutorialGlyphs = require(script.Parent.Parent.Parent.ui.TutorialGlyphs)
local TutorialHUD = require(script.Parent.Parent.Parent.ui.TutorialHUD)

local TutorialClient = {}

-- Variante de l'indice par défaut ("A" : en direct ; "B" : figé en l'air)
TutorialClient.VARIANT = "A"
local DEBUG_HINT_ATTRIBUTE = "DebugTutorialHint"
local DEBUG_SHOW_HINT_ATTRIBUTE = "DebugTutorialShowHint"
local SUCCESS_PAUSE = 1.2 -- s de « RÉUSSI » avant de passer à l'étape suivante
local YAW_SMOOTHING = 0.12 -- s : constante de temps du lissage de la rotation de la caméra
local RESUME_DELAY = 0.1 -- s entre RESUME (anti-vol remis à zéro) et la reprise du mouvement
-- s sans indice après le départ d'une étape : le temps de lire la consigne (sinon « AVANCE AVEC Z » la doublait dès
-- l'arrivée, constaté en Studio)
local HINT_GRACE = 2.5
local FAILED_NOTICE = "TUTORIEL IMPOSSIBLE À CHARGER, RÉESSAIE"

type Deps = {
	gameState: any, -- GameStateController (enterTutorial, finishTutorial, failTutorial)
	fpsCamera: any, -- FPSCamera (setAngles, getCameraYaw)
	movement: any, -- MovementController (onStep, getVelocity, isGrounded, isSurfing, setFrozen)
	input: any, -- InputModule (isHeld)
}

-- Consigne de chaque étape, en pictogrammes (TutorialGlyphs) et deux à quatre mots au plus (retour de l'utilisateur :
-- des images plutôt que des phrases)
type Instruction = { name: string, glyphs: { TutorialGlyphs.Item }, caption: string? }
local INSTRUCTIONS: { [string]: Instruction } = {
	bhop = {
		name = "BHOP",
		glyphs = {
			{ kind = "key", action = "forward", state = "hold" },
			{ kind = "plus" },
			{ kind = "key", action = "jump", state = "hold" },
		},
		caption = "GARDE ENFONCÉ",
	},
	-- En l'air : Z lâché, Espace tenu | Q + souris à gauche | D + souris à droite, les deux côtés dans la même image
	-- (la symétrie se comprend d'un coup, retour du relecteur)
	strafe = {
		name = "AIR STRAFE",
		glyphs = {
			{ kind = "key", action = "forward", state = "release" },
			{ kind = "key", action = "jump", state = "hold" },
			{ kind = "separator" },
			{ kind = "key", action = "left", state = "hold" },
			{ kind = "plus" },
			{ kind = "mouse", turn = "left" },
			{ kind = "separator" },
			{ kind = "key", action = "right", state = "hold" },
			{ kind = "plus" },
			{ kind = "mouse", turn = "right" },
		},
		caption = "EN L'AIR",
	},
	-- Z lâché (tenu, il fait glisser hors de la rampe), D tenu, regard dans l'axe (les chevrons ambrés de la crête)
	surf = {
		name = "SURF",
		glyphs = {
			{ kind = "key", action = "forward", state = "release" },
			{ kind = "key", action = "right", state = "hold" },
			{ kind = "arrow", dir = "up" },
		},
		caption = "SUIS L'ARÊTE",
	},
}

-- Cette méthode permet de donner l'indice d'une erreur en pictogrammes (clé de l'affichage, pictogrammes, mots) lorsque
-- le suivi le montre ; le côté (touche tenue, sens de la souris) vient du geste.
local function hintGlyphs(
	hint: TutorialHints.Hint,
	g: TutorialHints.Gesture
): (string, { TutorialGlyphs.Item }, string?)
	local keySide = if g.left and not g.right then "left" else "right"
	local mouseSide: "left" | "right" = if keySide == "left" then "left" else "right"
	local wrongSide: "left" | "right" = if mouseSide == "left" then "right" else "left"
	if hint == "HOLD_SPACE" then
		return hint, { { kind = "key", action = "jump", state = "press" } }, "GARDE ENFONCÉ"
	elseif hint == "FORWARD" then
		return hint, { { kind = "key", action = "forward", state = "press" } }, nil
	elseif hint == "RELEASE_FORWARD" or hint == "RELEASE_FORWARD_RAMP" then
		return hint, { { kind = "key", action = "forward", state = "release" } }, "LÂCHE"
	elseif hint == "PRESS_SIDE" then
		-- Souris qui tourne d'un côté : la touche de ce côté, pulsée
		local turn: "left" | "right" = if g.yawRate < 0 then "left" else "right"
		return hint .. turn,
			{
				{ kind = "key", action = turn, state = "press" },
				{ kind = "plus" },
				{ kind = "mouse", turn = turn },
			},
			nil
	elseif hint == "SAME_SIDE" then
		-- La touche tenue, la souris du mauvais côté barrée, puis la bonne
		return hint .. keySide,
			{
				{ kind = "key", action = keySide, state = "hold" },
				{ kind = "mouse", turn = wrongSide, crossed = true },
				{ kind = "arrow", dir = "right" },
				{ kind = "mouse", turn = mouseSide },
			},
			nil
	elseif hint == "TURN_MOUSE" then
		return hint .. keySide,
			{
				{ kind = "key", action = keySide, state = "hold" },
				{ kind = "plus" },
				{ kind = "mouse", turn = mouseSide },
			},
			nil
	elseif hint == "HOLD_RIGHT" then
		return hint, { { kind = "key", action = "right", state = "press" } }, nil
	end
	-- ALONG_RAMP : dans l'axe, le long de l'arête
	return hint, { { kind = "arrow", dir = "up" } }, "SUIS L'ARÊTE"
end

local deps: Deps? = nil
local remote: RemoteEvent? = nil
local active = false
local currentStage: TutorialLayout.Stage? = nil
local progress: TutorialRules.Progress? = nil
local tracker = TutorialHints.newTracker()
local groundTime = 0
local yawRate, lastYaw = 0, nil :: number?
local succeeded = false
local frozenHint: TutorialHints.Hint? = nil
local resuming = false
local lastUnfreeze = -math.huge
local shownProgress = ""
local measuring = false -- sonde de mesure en cours (Studio) : pas de DONE
local placedAt = 0 -- os.clock du dernier départ d'étape (HINT_GRACE)
-- Appelés à chaque placement au départ d'une étape (sonde de mesure)
local placedListeners: { (TutorialLayout.Stage) -> () } = {}

-- Cette méthode permet d'envoyer un message au serveur lorsque le client prévient, demande ou recommence.
local function send(message: string, stage: string?)
	if remote then
		remote:FireServer(message, stage or "")
	end
end

-- Cette méthode permet de lire la variante d'indice en vigueur lorsque l'erreur en l'air pourrait figer le mouvement.
local function variant(): string
	local value = Players.LocalPlayer:GetAttribute(DEBUG_HINT_ATTRIBUTE)
	if RunService:IsStudio() and (value == "A" or value == "B") then
		return value
	end
	return TutorialClient.VARIANT
end

-- Cette méthode permet de lever le gel lorsque le geste est corrigé ou que le joueur est replacé.
local function unfreeze(sendResume: boolean)
	local d = deps
	if not frozenHint or not d then
		return
	end
	frozenHint = nil
	lastUnfreeze = os.clock()
	if sendResume then
		resuming = true
		send(TutorialRules.RESUME)
		task.delay(RESUME_DELAY, function()
			resuming = false
			d.movement.setFrozen(false)
		end)
	else
		d.movement.setFrozen(false)
	end
end

-- Cette méthode permet de lire l'étape en cours lorsque l'écran ou la sonde en a besoin ; nil hors tutoriel.
function TutorialClient.stage(): TutorialLayout.Stage?
	return currentStage
end

-- Cette méthode permet de savoir si le joueur est dans le tutoriel lorsqu'un outil en dépend.
function TutorialClient.isActive(): boolean
	return active
end

-- Cette méthode permet de demander au serveur de repartir du départ de l'étape lorsque le joueur recommence (ou que la
-- sonde de mesure lance un essai).
function TutorialClient.reset()
	send(TutorialRules.RESET, currentStage)
end

-- Cette méthode permet de garder le joueur dans l'étape (pas de DONE au serveur) lorsque la sonde de mesure joue un
-- geste (Studio).
function TutorialClient.setMeasuring(on: boolean)
	measuring = on
end

-- Cette méthode permet de relancer le tutoriel depuis APPRENDRE (REJOUER LE TUTORIEL) lorsque le joueur le choisit.
function TutorialClient.replay()
	send(TutorialRules.REPLAY)
end

-- Cette méthode permet d'être prévenu de chaque placement au départ d'une étape lorsque la sonde de mesure attend le
-- début de son essai.
function TutorialClient.onPlaced(listener: (TutorialLayout.Stage) -> ()): () -> ()
	table.insert(placedListeners, listener)
	return function()
		local index = table.find(placedListeners, listener)
		if index then
			table.remove(placedListeners, index)
		end
	end
end

-- Cette méthode permet de repartir du départ d'une étape lorsque le serveur y place le joueur : suivi, indices et gel
-- remis à zéro, regard vers la piste, consigne.
local function placed(stage: TutorialLayout.Stage)
	local d = deps :: Deps
	currentStage = stage
	progress = TutorialRules.newProgress(stage)
	tracker = TutorialHints.newTracker()
	groundTime, yawRate, lastYaw = 0, 0, nil
	succeeded = false
	shownProgress = ""
	placedAt = os.clock()
	unfreeze(false)
	local yaw, pitch = TutorialLayout.startAngles(stage)
	d.fpsCamera.setAngles(yaw, pitch)
	local text = INSTRUCTIONS[stage]
	local index = table.find(TutorialLayout.STAGES, stage) or 1
	TutorialHUD.show("ÉTAPE {n}/3 · {name}", { n = index, name = text.name }, text.glyphs, text.caption)
	for _, listener in table.clone(placedListeners) do
		task.spawn(listener, stage)
	end
end

-- Cette méthode permet de réécrire la progression de l'étape lorsque son compte change (sans réécrire à chaque image).
local function showProgress(p: TutorialRules.Progress, speed: number)
	local fr, args, key
	if p.stage == "bhop" then
		fr, args = "SAUTS {n}/{total}", { n = p.chain, total = TutorialRules.BHOP_CHAIN }
		key = "b" .. p.chain
	elseif p.stage == "strafe" then
		local shown = math.floor(speed + 0.5)
		fr, args = "VITESSE {v} / {target}", { v = shown, target = TutorialRules.STRAFE_SPEED }
		key = "s" .. shown
	else
		-- Surf : la vitesse, qu'il faut garder pour remonter jusqu'à l'arrivée
		local shown = math.floor(speed + 0.5)
		fr, args, key = "VITESSE {v}", { v = shown }, "v" .. shown
	end
	if key ~= shownProgress then
		shownProgress = key
		TutorialHUD.setProgress(fr, args)
	end
end

-- Cette méthode permet de juger un pas du mouvement lorsqu'il est simulé : temps au sol, règle de réussite, puis
-- annonce et DONE au serveur après la pause de réussite.
local function onStep(hrp: BasePart, dt: number)
	local d = deps
	local p = progress
	if not d or not active or not p or succeeded then
		return
	end
	local onGround = d.movement.isGrounded()
	groundTime = if onGround then groundTime + dt else 0
	local velocity = d.movement.getVelocity()
	local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	local ok = TutorialRules.tick(p, {
		dt = dt,
		onGround = onGround,
		surfing = d.movement.isSurfing(),
		speed = speed,
		inGoal = TutorialLayout.inGoal(hrp.Position),
	})
	showProgress(p, speed)
	if ok then
		succeeded = true
		local stage = p.stage
		TutorialHUD.flash(if stage == "surf" then "TUTORIEL TERMINÉ" else "RÉUSSI")
		task.delay(SUCCESS_PAUSE, function()
			if active and currentStage == stage and not measuring then
				send(TutorialRules.DONE, stage)
			end
		end)
	end
end

-- Cette méthode permet de suivre le geste à chaque image lorsque le joueur est dans une étape : rotation lissée de la
-- caméra, indice à montrer, gel et reprise (variante B).
local function onRender(dt: number)
	local d = deps
	local p = progress
	if not d or not active or not p or succeeded or dt <= 0 then
		return
	end
	local yaw = d.fpsCamera.getCameraYaw()
	if lastYaw then
		local delta = (yaw - lastYaw + 180) % 360 - 180
		local alpha = math.clamp(dt / YAW_SMOOTHING, 0, 1)
		yawRate += (delta / dt - yawRate) * alpha
	end
	lastYaw = yaw
	local raw = d.movement.getVelocity()
	local velocity = Vector3.new(raw.X, 0, raw.Z)
	local gesture: TutorialHints.Gesture = {
		stage = p.stage,
		onGround = d.movement.isGrounded(),
		groundTime = groundTime,
		surfing = d.movement.isSurfing(),
		speed = velocity.Magnitude,
		forward = d.input.isHeld("forward"),
		left = d.input.isHeld("left"),
		right = d.input.isHeld("right"),
		jumpHeld = d.input.isHeld("jump"),
		yawRate = yawRate,
		aim = (yaw - TutorialLayout.YAW + 180) % 360 - 180,
		-- Avant de la caméra : cap 0 = -Z, positif vers +X (InputModule.getWishDir). Vraie marche arrière seulement :
		-- plus de 120° entre la vitesse et le regard, au-delà de 15 studs/s (à basse vitesse, la vitesse surtout latérale
		-- d'un strafe passait pour une marche arrière et masquait l'indice, constaté en Studio)
		backward = velocity.Magnitude > 15
			and velocity.Unit:Dot(Vector3.new(math.sin(math.rad(yaw)), 0, -math.cos(math.rad(yaw)))) < -0.5,
	}
	-- Studio : un indice forcé (attribut joueur DebugTutorialShowHint = nom de l'indice) reste affiché, D tenu et souris
	-- vers la gauche, pour le juger à l'œil et le capturer
	local forced = if RunService:IsStudio() then Players.LocalPlayer:GetAttribute(DEBUG_SHOW_HINT_ATTRIBUTE) else nil
	if type(forced) == "string" then
		local fake = table.clone(gesture)
		fake.right, fake.left, fake.yawRate = true, false, -90
		local key, glyphs, caption = hintGlyphs(forced :: any, fake)
		TutorialHUD.setHint("debug" .. key, glyphs, caption, false)
		return
	end
	if frozenHint then
		if not resuming and TutorialHints.fixes(frozenHint, gesture) then
			TutorialHUD.setHint(nil)
			unfreeze(true)
		end
		return
	end
	local seen = if os.clock() - placedAt < HINT_GRACE then nil else TutorialHints.classify(gesture)
	local shown = TutorialHints.update(tracker, seen, dt)
	local canFreeze = variant() == "B"
		and shown ~= nil
		and TutorialHints.FREEZING[shown] == true
		and not gesture.onGround
		and os.clock() - lastUnfreeze >= TutorialHints.FREEZE_COOLDOWN
	if canFreeze then
		frozenHint = shown
		d.movement.setFrozen(true)
		-- Immobile en l'air : l'anti-vol du serveur est suspendu jusqu'à RESUME
		send(TutorialRules.FREEZE)
	end
	if shown then
		local key, glyphs, caption = hintGlyphs(shown, gesture)
		TutorialHUD.setHint(key, glyphs, caption, canFreeze or frozenHint ~= nil)
	else
		TutorialHUD.setHint(nil)
	end
end

-- Cette méthode permet de sortir du tutoriel côté client lorsque le serveur le finit ou que le chargement échoue.
local function stop()
	active = false
	currentStage = nil
	progress = nil
	unfreeze(false)
	TutorialHUD.hide()
end

-- Cette méthode permet de traiter un message du serveur lorsqu'il arrive.
local function onMessage(message: any, stage: any)
	local d = deps
	if not d then
		return
	end
	if message == TutorialRules.FINISH then
		stop()
		d.gameState.finishTutorial()
		return
	elseif message == TutorialRules.FAILED then
		stop()
		d.gameState.failTutorial(FAILED_NOTICE)
		return
	end
	if not table.find(TutorialLayout.STAGES, stage) then
		return
	end
	if message == TutorialRules.START then
		if not d.gameState.enterTutorial() then
			return
		end
		active = true
		placed(stage)
	elseif message == TutorialRules.STAGE and active then
		placed(stage)
	end
end

-- Cette méthode permet de brancher le remote Tutorial, le jugement par pas et le suivi par image lorsque le client
-- démarre, puis de prévenir le serveur que le client est prêt (première visite).
function TutorialClient.init(newDeps: Deps)
	deps = newDeps
	-- Studio : mêmes cotes du surf que le serveur quand elles sont réglées à chaud (TutorialService)
	if RunService:IsStudio() then
		workspace:GetAttributeChangedSignal("DebugTutorialSurf"):Connect(function()
			local text = workspace:GetAttribute("DebugTutorialSurf")
			if type(text) == "string" then
				TutorialLayout.setSurf(TutorialLayout.parseSurf(text))
			end
		end)
	end
	newDeps.movement.onStep(onStep)
	RunService.RenderStepped:Connect(onRender)
	task.spawn(function()
		local found = ReplicatedStorage:WaitForChild(NetworkProtocol.Names.TUTORIAL, 30)
		if not found or not found:IsA("RemoteEvent") then
			return
		end
		remote = found
		found.OnClientEvent:Connect(onMessage)
		send(TutorialRules.READY)
	end)
end

return TutorialClient
