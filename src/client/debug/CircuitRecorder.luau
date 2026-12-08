-- CircuitRecorder.luau (client)
-- Enregistreur des circuits des bots (#696), actif uniquement dans Studio. L'attribut joueur `DebugCircuit` (nom du
-- circuit, ex. "spawn-tour") l'arme ; F7 lance la prise, F7 l'arrête. À chaque tick du mouvement (64 Hz,
-- MovementController.setTickHook), il note les pieds et l'état (sol, air, surf) du dernier tick, sans toucher au
-- mouvement. À l'arrêt, le run part au serveur (remote CircuitRecord), qui le rogne, le vérifie contre le plan des bots
-- de la map jouée et le range dans ServerStorage.BotCircuitRecords s'il est accepté ; le bandeau affiche la réponse
-- (ACCEPTÉ en vert, REFUSÉ et sa raison en rouge). Procédure : docs/bots.md, « Circuits enregistrés ».

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local BotConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("BotConfig"))
local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))

local ATTRIBUTE = "DebugCircuit"
local TOGGLE_KEY = Enum.KeyCode.F7
local REMOTE_NAME = "CircuitRecord"
local RESULT_SECONDS = 8 -- réponse du serveur affichée tant de secondes
local ACCEPTED_COLOR = Color3.fromRGB(90, 230, 110)

type Deps = {
	player: Player,
	movement: any, -- MovementController (setTickHook, getTickState)
}

local CircuitRecorder = {}

local deps: Deps
local armedName: string?
local recording = false
local coords: { number } = {} -- x, y, z des pieds, un triplet par tick
local states: { string } = {} -- état de chaque tick : "0" sol, "1" air, "2" surf (RampRules)
local status: TextLabel?
local resultUntil = 0

-- Cette méthode permet d'écrire une ligne préfixée lorsque l'enregistreur change d'état.
local function log(text: string)
	print("[CircuitRecorder] " .. text)
end

-- Cette méthode permet d'afficher le bandeau de l'enregistreur en haut de l'écran (nil : masqué) ; color : couleur du
-- texte (blanc par défaut).
local function showStatus(text: string?, color: Color3?)
	if not status then
		if not text then
			return
		end
		local gui = Instance.new("ScreenGui")
		gui.Name = "CircuitRecorder"
		gui.ResetOnSpawn = false
		gui.DisplayOrder = 50
		gui.Parent = deps.player:WaitForChild("PlayerGui")
		local label = Instance.new("TextLabel")
		label.AnchorPoint = Vector2.new(0.5, 0)
		label.Position = UDim2.new(0.5, 0, 0, 130)
		label.Size = UDim2.fromOffset(720, 28)
		label.BackgroundColor3 = UITheme.Colors.Black
		label.BackgroundTransparency = 0.3
		label.FontFace = UITheme.Fonts.Display
		label.TextSize = 18
		label.TextWrapped = true
		label.Parent = gui
		status = label
	end
	local label = status :: TextLabel
	label.Visible = text ~= nil
	label.Text = text or ""
	label.TextColor3 = color or UITheme.Colors.Bone
end

-- Cette méthode permet de composer le bandeau de l'enregistreur armé lorsqu'il attend une prise.
local function readyText(): string?
	return if armedName then string.format("CIRCUIT %s PRÊT · F7 ENREGISTRER", armedName) else nil
end

-- Cette méthode permet de noter l'état du dernier tick lorsque la boucle de mouvement commence un tick pendant la prise
-- (tick hook) ; arrête la prise au-delà de CIRCUIT_MAX_TIME.
local function onTick(_hrp: BasePart)
	local s = deps.movement.getTickState()
	local foot: Vector3 = s.foot
	table.insert(coords, foot.X)
	table.insert(coords, foot.Y)
	table.insert(coords, foot.Z)
	table.insert(states, if s.grounded then "0" elseif s.surfing then "2" else "1")
end

-- Cette méthode permet d'envoyer le run au serveur lorsque la prise s'arrête (F7, durée maximale).
local function stop()
	if not recording then
		return
	end
	recording = false
	deps.movement.setTickHook(nil)
	local name = armedName or "circuit"
	local remote = ReplicatedStorage:FindFirstChild(REMOTE_NAME) :: RemoteEvent?
	if not remote then
		log("STOP " .. name .. " : remote CircuitRecord absente (serveur hors Studio ?), run perdu")
		showStatus("REFUSÉ : serveur sans enregistreur", UITheme.Colors.HitRed)
	else
		log(string.format("STOP %s : %d ticks envoyés au serveur", name, #states))
		remote:FireServer(name, coords, table.concat(states))
		showStatus(string.format("CIRCUIT %s : VÉRIFICATION…", name))
	end
	coords, states = {}, {}
end

-- Cette méthode permet de lancer une prise lorsque F7 est pressé avec l'enregistreur armé.
local function start()
	if recording or not armedName then
		return
	end
	if not deps.movement.setTickHook(onTick) then
		showStatus("REFUSÉ : un autre enregistreur de parcours tourne déjà", UITheme.Colors.HitRed)
		return
	end
	recording = true
	coords, states = {}, {}
	resultUntil = 0
	log("REC " .. (armedName :: string))
end

-- Cette méthode permet d'armer ou de désarmer l'enregistreur lorsque l'attribut DebugCircuit change.
local function onAttribute()
	local value = deps.player:GetAttribute(ATTRIBUTE)
	stop()
	armedName = if type(value) == "string" and value ~= "" then value else nil
	showStatus(readyText())
end

-- Cette méthode permet d'afficher la réponse du serveur lorsqu'il a vérifié un run.
local function onResult(accepted: boolean, message: string)
	log(message)
	showStatus(message, if accepted then ACCEPTED_COLOR else UITheme.Colors.HitRed)
	resultUntil = os.clock() + RESULT_SECONDS
end

-- Cette méthode permet de brancher l'enregistreur lorsque le client démarre ; ne fait rien hors Studio.
function CircuitRecorder.init(dependencies: Deps)
	if not RunService:IsStudio() then
		return
	end
	deps = dependencies
	deps.player:GetAttributeChangedSignal(ATTRIBUTE):Connect(onAttribute)
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or not armedName or input.KeyCode ~= TOGGLE_KEY then
			return
		end
		if recording then
			stop()
		else
			start()
		end
	end)
	task.spawn(function()
		local remote = ReplicatedStorage:WaitForChild(REMOTE_NAME, 30) :: RemoteEvent?
		if remote then
			remote.OnClientEvent:Connect(onResult)
		end
	end)
	-- Bandeau : chrono pendant la prise, réponse du serveur quelques secondes, puis « prêt »
	RunService.Heartbeat:Connect(function()
		if recording then
			local seconds = #states / 64
			showStatus(
				string.format("● REC %s  %.1f s · F7 POUR ARRÊTER", armedName or "circuit", seconds),
				UITheme.Colors.HitRed
			)
			if seconds >= BotConfig.CIRCUIT_MAX_TIME then
				stop()
			end
		elseif resultUntil > 0 and os.clock() >= resultUntil then
			resultUntil = 0
			showStatus(readyText())
		end
	end)
	onAttribute()
end

return CircuitRecorder
