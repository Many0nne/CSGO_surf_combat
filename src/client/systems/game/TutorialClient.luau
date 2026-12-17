-- Tutoriel jouable (#702), côté client. Le serveur décide de l'entrée et des placements (TutorialService, remote
-- Tutorial) ; le client juge le geste et guide :
-- - START : quitte le menu et attend le personnage (GameStateController.enterTutorial) ; STAGE : placé au départ d'une
--   étape (arrivée, chute, étape suivante), regard vers la piste, consigne affichée (TutorialHUD).
-- - À chaque pas du mouvement : règle de réussite (TutorialRules) ; réussie, « RÉUSSI » puis DONE au serveur, qui place
--   à l'étape suivante ou finit (FINISH → entrée dans la manche, GameStateController.finishTutorial).
-- - Consigne : un sous-geste à la fois (TutorialSteps), remplacé par le suivant dès que le joueur l'a fait, jamais
--   réaffiché ensuite, même après une chute (progression gardée pour tout le tutoriel).
-- - À chaque image : indice en direct (TutorialHints), dans une bande, sans jamais figer le jeu ; seulement sur un
--   sous-geste déjà montré, et jamais pour redire la consigne affichée (TutorialSteps.allowsHint).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))
local TutorialHints = require(Shared:WaitForChild("TutorialHints"))
local TutorialLayout = require(Shared:WaitForChild("TutorialLayout"))
local TutorialRules = require(Shared:WaitForChild("TutorialRules"))
local TutorialSteps = require(Shared:WaitForChild("TutorialSteps"))
local TutorialGlyphs = require(script.Parent.Parent.Parent.ui.TutorialGlyphs)
local TutorialHUD = require(script.Parent.Parent.Parent.ui.TutorialHUD)

local TutorialClient = {}

local DEBUG_SHOW_HINT_ATTRIBUTE = "DebugTutorialShowHint"
local SUCCESS_PAUSE = 1.2 -- s de « RÉUSSI » avant de passer à l'étape suivante
-- Voile noir (s) : fondu au noir avant une téléportation, levée au départ d'une étape, levée sur la manche
local VEIL_IN = 0.35
local VEIL_OUT = 0.4
local VEIL_FINISH = 0.7
local VEIL_FALL = 0.2 -- chute : le serveur replace vite, le noir doit le précéder
local FALL_VEIL_MAX = 1.5 -- s au plus de noir après une chute sans replacement
local VEIL_AHEAD = 25 -- studs avant le seuil de sortie : le noir précède le replacement (toujours sous la rampe, sous le sol)
local SPAWN_WAIT = 5 -- s au plus d'attente du personnage de la manche, noir tenu
local SPAWN_SETTLE = 0.15 -- s après son arrivée (caméra et HUD posés) avant de lever le noir
local DONE_WAIT = 3 -- s d'attente d'une réponse au DONE (STAGE, FINISH) avant de lever le noir quoi qu'il arrive
local YAW_SMOOTHING = 0.12 -- s : constante de temps du lissage de la rotation de la caméra
-- s sans indice après le départ d'une étape ou une nouvelle consigne : le temps de la lire (sinon « AVANCE AVEC Z » la
-- doublait dès l'arrivée, constaté en Studio)
local HINT_GRACE = 2.5
local FAILED_NOTICE = "Tutoriel impossible à charger, réessaie"

type Deps = {
	gameState: any, -- GameStateController (enterTutorial, finishTutorial, failTutorial)
	fpsCamera: any, -- FPSCamera (setAngles, getCameraYaw)
	movement: any, -- MovementController (onStep, getVelocity, isGrounded, isSurfing)
	input: any, -- InputModule (isHeld)
}

-- Nom de chaque étape, au-dessus de la consigne (texte français : TutorialHUD le traduit, clés de Locale/en/Tutorial
-- et Infos)
local STAGE_NAMES = { bhop = "Bhop", strafe = "Air strafe", surf = "Surf" }

-- Consigne de chaque sous-geste (TutorialSteps), en pictogrammes (TutorialGlyphs) et deux à quatre mots au plus (retour
-- de l'utilisateur : des images plutôt que des phrases, un geste à la fois)
type Instruction = { glyphs: { TutorialGlyphs.Item }, caption: string? }
local INSTRUCTIONS: { [TutorialSteps.Step]: Instruction } = {
	["bhop.forward"] = { glyphs = { { kind = "key", action = "forward", state = "hold" } }, caption = "Avance" },
	["bhop.jump"] = { glyphs = { { kind = "key", action = "jump", state = "hold" } }, caption = "Garde enfoncé" },
	["strafe.release"] = {
		glyphs = { { kind = "key", action = "forward", state = "release" } },
		caption = "Lâche en l'air",
	},
	-- Q + souris à gauche | D + souris à droite, les deux côtés dans la même image (la symétrie se comprend d'un coup)
	["strafe.turn"] = {
		glyphs = {
			{ kind = "key", action = "left", state = "hold" },
			{ kind = "plus" },
			{ kind = "mouse", turn = "left" },
			{ kind = "separator" },
			{ kind = "key", action = "right", state = "hold" },
			{ kind = "plus" },
			{ kind = "mouse", turn = "right" },
		},
	},
	-- D tenu, regard dans l'axe (les chevrons ambrés de la crête) ; Z tenue n'est montrée qu'en indice
	["surf.ride"] = {
		glyphs = { { kind = "key", action = "right", state = "hold" }, { kind = "arrow", dir = "up" } },
		caption = "Suis l'arête",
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
		return hint, { { kind = "key", action = "jump", state = "press" } }, "Garde enfoncé"
	elseif hint == "FORWARD" then
		return hint, { { kind = "key", action = "forward", state = "press" } }, nil
	elseif hint == "RELEASE_FORWARD" or hint == "RELEASE_FORWARD_RAMP" then
		return hint, { { kind = "key", action = "forward", state = "release" } }, "Lâche"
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
	return hint, { { kind = "arrow", dir = "up" } }, "Suis l'arête"
end

local deps: Deps? = nil
local remote: RemoteEvent? = nil
local active = false
local currentStage: TutorialLayout.Stage? = nil
local progress: TutorialRules.Progress? = nil
local tracker = TutorialHints.newTracker()
local groundTime = 0
local jumped = false -- le joueur a quitté le sol depuis le départ de l'étape (rappel d'Espace au strafe)
local fellOut = false -- sortie de piste vue : voile noir lancé jusqu'au replacement
local placedCount = 0 -- génération : un placement par le serveur (départ, chute, étape suivante) l'incrémente
local yawRate, lastYaw = 0, nil :: number?
local succeeded = false
local steps = TutorialSteps.newState() -- sous-gestes acquis, pour tout le tutoriel (remis à zéro à START)
local shownStep: TutorialSteps.Step? = nil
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

-- Cette méthode permet d'afficher la consigne du sous-geste en cours lorsque l'étape démarre ou qu'un sous-geste vient
-- d'être acquis (le suivant le remplace) ; rien si c'est déjà lui.
local function showStep(stage: TutorialLayout.Stage)
	local step = TutorialSteps.current(steps, stage)
	if step == shownStep then
		return
	end
	shownStep = step
	shownProgress = ""
	placedAt = os.clock()
	tracker = TutorialHints.newTracker()
	TutorialHUD.setHint(nil)
	local text = INSTRUCTIONS[step]
	local index = table.find(TutorialLayout.STAGES, stage) or 1
	TutorialHUD.show("Étape {n}/3 · {name}", { n = index, name = STAGE_NAMES[stage] }, text.glyphs, text.caption)
end

-- Cette méthode permet de repartir du départ d'une étape lorsque le serveur y place le joueur : suivi et indices remis
-- à zéro (pas les sous-gestes acquis), regard vers la piste, consigne.
local function placed(stage: TutorialLayout.Stage)
	local d = deps :: Deps
	placedCount += 1
	currentStage = stage
	progress = TutorialRules.newProgress(stage)
	groundTime, yawRate, lastYaw = 0, 0, nil
	jumped = false
	fellOut = false
	succeeded = false
	steps.airFree = 0
	local yaw, pitch = TutorialLayout.startAngles(stage)
	d.fpsCamera.setAngles(yaw, pitch)
	shownStep = nil
	showStep(stage)
	for _, listener in table.clone(placedListeners) do
		task.spawn(listener, stage)
	end
end

-- Cette méthode permet de réécrire la progression de l'étape lorsque son compte change (sans réécrire à chaque image) ;
-- seulement sous le dernier sous-geste de l'étape (le compteur de sauts n'a pas de sens tant qu'on apprend Z).
local function showProgress(p: TutorialRules.Progress, speed: number)
	local stageSteps = TutorialSteps.BY_STAGE[p.stage]
	if shownStep ~= stageSteps[#stageSteps] then
		return
	end
	local fr, args, key
	if p.stage == "bhop" then
		fr, args = "Sauts {n}/{total}", { n = p.chain, total = TutorialRules.BHOP_CHAIN }
		key = "b" .. p.chain
	elseif p.stage == "strafe" then
		local shown = math.floor(speed + 0.5)
		fr, args = "Vitesse {v} / {target}", { v = shown, target = TutorialRules.STRAFE_SPEED }
		key = "s" .. shown
	else
		-- Surf : la vitesse, qu'il faut garder pour remonter jusqu'à l'arrivée
		local shown = math.floor(speed + 0.5)
		fr, args, key = "Vitesse {v}", { v = shown }, "v" .. shown
	end
	if key ~= shownProgress then
		shownProgress = key
		-- Un saut de plus : petit pop (la vitesse, elle, roule d'elle-même)
		TutorialHUD.setProgress(fr, args, p.stage == "bhop")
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
	jumped = jumped or not onGround
	-- Sortie de piste (chute, bout de piste) : fondu au noir pendant que le serveur replace au départ (STAGE le lève)
	if not fellOut and TutorialLayout.isOut(p.stage, hrp.Position, VEIL_AHEAD) then
		fellOut = true
		task.spawn(TutorialHUD.fadeToBlack, VEIL_FALL)
		-- Filet : sans replacement du serveur (position jugée autrement), le noir ne reste pas
		task.delay(FALL_VEIL_MAX, function()
			if fellOut then
				fellOut = false
				TutorialHUD.fadeFromBlack(VEIL_OUT)
			end
		end)
	end
	local velocity = d.movement.getVelocity()
	local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	local ok = TutorialRules.tick(p, {
		dt = dt,
		onGround = onGround,
		surfing = d.movement.isSurfing(),
		speed = speed,
		inGoal = TutorialLayout.inGoal(hrp.Position),
	})
	-- Sous-geste fait : le suivant remplace la consigne
	if
		TutorialSteps.observe(steps, p.stage, {
			dt = dt,
			onGround = onGround,
			forward = d.input.isHeld("forward"),
			speed = speed,
		})
	then
		showStep(p.stage)
	end
	showProgress(p, speed)
	if ok then
		succeeded = true
		local stage = p.stage
		TutorialSteps.completeStage(steps, stage)
		TutorialHUD.flash(if stage == "surf" then "TUTORIEL TERMINÉ" else "RÉUSSI")
		-- Génération du départ : une chute puis un retour sur la même étape ne doit pas envoyer un DONE périmé
		local placedAt_ = placedCount
		task.delay(SUCCESS_PAUSE, function()
			if active and placedCount == placedAt_ and not measuring then
				-- Fondu au noir, puis le serveur téléporte (étape suivante) ou fait entrer dans la manche pendant le noir
				TutorialHUD.fadeToBlack(VEIL_IN)
				if active and placedCount == placedAt_ then
					send(TutorialRules.DONE, stage)
					-- Filet : sans réponse du serveur (STAGE ou FINISH), le noir se lève et le joueur repart du départ
					task.delay(DONE_WAIT, function()
						if active and placedCount == placedAt_ then
							send(TutorialRules.RESET, stage)
							TutorialHUD.fadeFromBlack(VEIL_OUT)
						end
					end)
				else
					TutorialHUD.fadeFromBlack(VEIL_OUT)
				end
			end
		end)
	end
end

-- Cette méthode permet de suivre le geste à chaque image lorsque le joueur est dans une étape : rotation lissée de la
-- caméra, indice à montrer.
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
		jumped = jumped,
	}
	-- Studio : un indice forcé (attribut joueur DebugTutorialShowHint = nom de l'indice) reste affiché, D tenu et souris
	-- vers la gauche, pour le juger à l'œil et le capturer
	local forced = if RunService:IsStudio() then Players.LocalPlayer:GetAttribute(DEBUG_SHOW_HINT_ATTRIBUTE) else nil
	if type(forced) == "string" then
		local fake = table.clone(gesture)
		fake.right, fake.left, fake.yawRate = true, false, -90
		local key, glyphs, caption = hintGlyphs(forced :: any, fake)
		TutorialHUD.setHint("debug" .. key, glyphs, caption)
		return
	end
	local seen = if os.clock() - placedAt < HINT_GRACE then nil else TutorialHints.classify(gesture)
	if seen and not TutorialSteps.allowsHint(steps, p.stage, seen) then
		seen = nil
	end
	local shown = TutorialHints.update(tracker, seen, dt)
	if shown then
		local key, glyphs, caption = hintGlyphs(shown, gesture)
		TutorialHUD.setHint(key, glyphs, caption)
	else
		TutorialHUD.setHint(nil)
	end
end

-- Cette méthode permet de couper (ou rendre) le bouton Réinitialiser du menu Échap lorsque le joueur entre dans le
-- tutoriel (ou en sort) : une mort y recharge le personnage, inutile de l'inviter.
local function allowReset(on: boolean)
	pcall(StarterGui.SetCore, StarterGui, "ResetButtonCallback", on)
end

-- Cette méthode permet de sortir du tutoriel côté client lorsque le serveur le finit ou que le chargement échoue.
local function stop()
	active = false
	currentStage = nil
	progress = nil
	TutorialHUD.hide()
	allowReset(true)
end

-- Cette méthode permet de traiter un message du serveur lorsqu'il arrive.
local function onMessage(message: any, stage: any)
	local d = deps
	if not d then
		return
	end
	if message == TutorialRules.FINISH then
		stop()
		-- Entrée dans la manche pendant le noir, puis retour progressif sur la partie (HUD de manche compris) dès que le
		-- nouveau personnage est là
		local player = Players.LocalPlayer
		local before = player.Character
		d.gameState.finishTutorial()
		task.spawn(function()
			local waitedAt = os.clock()
			while player.Character == before and os.clock() - waitedAt < SPAWN_WAIT do
				task.wait(0.05)
			end
			task.wait(SPAWN_SETTLE)
			TutorialHUD.fadeFromBlack(VEIL_FINISH)
		end)
		return
	elseif message == TutorialRules.FAILED or message == TutorialRules.LEAVE then
		stop()
		TutorialHUD.fadeFromBlack(VEIL_OUT)
		-- LEAVE (sortie par le debug) : retour au menu sans message
		d.gameState.failTutorial(if message == TutorialRules.FAILED then FAILED_NOTICE else nil)
		return
	end
	if not table.find(TutorialLayout.STAGES, stage) then
		return
	end
	if message == TutorialRules.START then
		if not d.gameState.enterTutorial() then
			-- Pas au menu (apparition, mort, fin de manche) : le serveur annule l'entrée, sinon JOUER restait bloqué
			send(TutorialRules.DECLINE)
			return
		end
		active = true
		allowReset(false)
		-- Nouveau passage (première visite ou REJOUER) : tous les sous-gestes sont remontrés
		steps = TutorialSteps.newState()
		placed(stage)
		TutorialHUD.fadeFromBlack(VEIL_OUT)
	elseif message == TutorialRules.STAGE and active then
		placed(stage)
		-- Changement d'étape : le noir posé avant DONE se lève ; chute ou retour au départ : rien à lever
		TutorialHUD.fadeFromBlack(VEIL_OUT)
	end
end

-- Cette méthode permet de brancher le remote Tutorial, le jugement par pas et le suivi par image lorsque le client
-- démarre, puis de prévenir le serveur que le client est prêt (première visite).
function TutorialClient.init(newDeps: Deps)
	deps = newDeps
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
