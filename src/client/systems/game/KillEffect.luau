-- KillEffect.luau
-- Effet de kill vu du seul tueur (#727) : quand le serveur confirme un kill (HIT_CONFIRM, victime et position de la
-- mort dans le payload), une gerbe d'éclats en volume (WedgeParts néon os et rouge d'impact) jaillit au point de la
-- mort et y reste (elle ne suit pas le corps projeté). Rien n'est répliqué : tout est créé par ce client, que seul le
-- tueur reçoit ; le ragdoll (DeathRagdoll), vu de tous, ne change pas.
-- Réserve de taille fixe (KillEffectRules.BURST_MAX gerbes), remplie au démarrage en tâche de fond (#606) : un kill ne
-- crée aucune Instance, il pose et allume. Réglages dans KillEffectRules.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local NetworkProtocol = require(ReplicatedStorage.Shared.NetworkProtocol)
local PerfMarkers = require(ReplicatedStorage.Shared.PerfMarkers)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local AssetPreload = require(script.Parent.AssetPreload)
local EffectClock = require(script.Parent.EffectClock)
local KillEffectRules = require(script.Parent.KillEffectRules)

local KillEffect = {}

-- Nom du dossier local et des Instances (repérables en Studio)
KillEffect.INSTANCE_NAME = "KillEffect"

-- Éclat d'une gerbe : sa pièce, sa direction, sa part de vitesse, sa part de longueur, sa rotation sur son axe
type Shard = { part: BasePart, direction: Vector3, speed: number, stretch: number, roll: number }
-- Gerbe de la réserve : ses éclats, son point de départ (devant le corps) et son échelle (distance)
type Burst = { shards: { Shard }, origin: Vector3, scale: number }

local bursts: { Burst } = {}
-- Instant de départ (EffectClock) de chaque gerbe de la réserve, nil si libre
local burstBorn: { number? } = {}
local folder: Folder? = nil
local stepConn: RBXScriptConnection? = nil
local started = false
local rng = Random.new()
-- Rangée hors de vue des éclats au repos (studs) : pas de pièce qui traîne devant une caméra
local PARKED = CFrame.new(0, -10000, 0)
local BONE = UITheme.Colors.Bone
local RED = UITheme.Colors.HitRed

-- Cette méthode permet de tirer un nombre au hasard dans [min, max] lorsqu'une gerbe jaillit.
local function rand(min: number, max: number): number
	return rng:NextNumber(min, max)
end

-- Cette méthode permet de retrouver (ou créer) le dossier local des effets lorsque la réserve se remplit.
local function effectFolder(): Folder
	if folder and folder.Parent then
		return folder
	end
	local created = Instance.new("Folder")
	created.Name = KillEffect.INSTANCE_NAME
	created.Parent = workspace
	folder = created
	return created
end

-- Cette méthode permet de créer une gerbe cachée de la réserve (SHARDS éclats, les premiers en rouge d'impact) lorsque
-- la réserve se remplit.
local function newBurst(): Burst
	local shards: { Shard } = {}
	for i = 1, KillEffectRules.SHARDS do
		local part = Instance.new("WedgePart")
		part.Name = KillEffect.INSTANCE_NAME
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Material = Enum.Material.Neon
		part.Color = if i <= KillEffectRules.RED_SHARDS then RED else BONE
		part.Transparency = 1
		part.CFrame = PARKED
		part.Parent = effectFolder()
		table.insert(shards, { part = part, direction = Vector3.yAxis, speed = 1, stretch = 1, roll = 0 })
	end
	return { shards = shards, origin = Vector3.zero, scale = 1 }
end

-- Cette méthode permet de remplir la réserve lorsque le client démarre (tâche de fond, `paced` : une frame cédée par
-- lot, AssetPreload.created) ou, à défaut, au premier kill.
local function fill(paced: boolean)
	while #bursts < KillEffectRules.BURST_MAX do
		table.insert(bursts, newBurst())
		if paced then
			AssetPreload.created(KillEffectRules.SHARDS)
		end
	end
end

-- Cette méthode permet de cacher une gerbe (éclats rangés hors de vue) lorsque sa vie est finie.
local function parkBurst(index: number)
	burstBorn[index] = nil
	for _, shard in bursts[index].shards do
		shard.part.Transparency = 1
		shard.part.CFrame = PARKED
	end
end

-- Cette méthode permet de poser les éclats d'une gerbe à un instant de sa vie (`elapsed`, s) lorsqu'une frame passe :
-- chaque éclat file depuis le point de la mort, pointe vers lui, grandit puis se réduit et s'efface.
local function poseBurst(burst: Burst, elapsed: number)
	local travel, size, transparency, drop = KillEffectRules.shardFrame(elapsed / KillEffectRules.BURST_LIFETIME)
	local s = burst.scale
	local width = math.max(KillEffectRules.SHARD_WIDTH * s * size, 0.01)
	local fall = Vector3.yAxis * (KillEffectRules.SHARD_DROP * s * drop)
	for _, shard in burst.shards do
		local direction = shard.direction
		local position = burst.origin + direction * (KillEffectRules.BURST_RADIUS * s * shard.speed * travel) - fall
		local part = shard.part
		part.Size =
			Vector3.new(width, width * 2, math.max(KillEffectRules.SHARD_LENGTH * s * shard.stretch * size, 0.01))
		-- lookAt : -Z (arête effilée du coin) vers le point de la mort, comme la pointe des éclats du hitmarker
		part.CFrame = CFrame.lookAt(position, position - direction) * CFrame.Angles(0, 0, shard.roll)
		part.Transparency = transparency
	end
end

-- Cette méthode permet d'animer les gerbes en cours lorsqu'une frame passe, de ranger celles qui ont fini, et d'arrêter
-- la boucle quand plus aucune ne vit.
local function step()
	local now = EffectClock.now()
	local active = 0
	for i, burst in bursts do
		local born = burstBorn[i]
		if born then
			local elapsed = now - born
			if elapsed >= KillEffectRules.BURST_LIFETIME then
				parkBurst(i)
			else
				active += 1
				poseBurst(burst, elapsed)
			end
		end
	end
	if active == 0 and stepConn then
		stepConn:Disconnect()
		stepConn = nil
	end
end

local timedStep = PerfMarkers.wrap("effets de kill", step)

-- Cette méthode permet de faire jaillir une gerbe au point de la mort lorsqu'un kill est montré : étoile dans le plan
-- de l'écran du tueur (`eye`), échelle selon la distance (place libre, sinon la plus ancienne).
local function startBurst(origin: Vector3, eye: Vector3, now: number)
	local index = KillEffectRules.pick(burstBorn, #bursts, now, KillEffectRules.BURST_LIFETIME)
	local burst = bursts[index]
	local away = origin - eye
	burst.origin = KillEffectRules.burstOrigin(origin, eye)
	burst.scale = KillEffectRules.burstScale(away.Magnitude)
	local count = #burst.shards
	-- Éclats rouges et os mêlés sur l'étoile : place de l'éclat i tirée d'un décalage au hasard
	local offset = rng:NextInteger(0, count - 1)
	for i, shard in burst.shards do
		local slot = (i - 1 + offset) % count + 1
		shard.direction = KillEffectRules.shardDirection(away, slot, count, rand)
		shard.speed = rand(KillEffectRules.SHARD_SPEED[1], KillEffectRules.SHARD_SPEED[2])
		shard.stretch = rand(KillEffectRules.SHARD_STRETCH[1], KillEffectRules.SHARD_STRETCH[2])
		shard.roll = rand(0, 2 * math.pi)
	end
	burstBorn[index] = now
	poseBurst(burst, 0)
end

-- Cette méthode permet de trouver le point de la mort tel que le tueur le voit lorsqu'un kill est confirmé : la tête
-- pour un tir à la tête, sinon le torse ; à défaut la position envoyée par le serveur.
local function deathPoint(victim: Model?, headshot: boolean, fallback: Vector3?): Vector3?
	if victim then
		local part = (headshot and victim:FindFirstChild("Head"))
			or victim:FindFirstChild("UpperTorso")
			or victim:FindFirstChild("Torso")
			or victim:FindFirstChild("HumanoidRootPart")
		if part and part:IsA("BasePart") then
			return part.Position
		end
	end
	return fallback
end

-- Cette méthode permet de montrer la gerbe lorsque le serveur confirme un kill du joueur local.
local function show(victim: Model?, headshot: boolean, position: Vector3?)
	fill(false)
	local camera = workspace.CurrentCamera
	local origin = deathPoint(victim, headshot, position)
	if not (origin and camera) then
		return
	end
	startBurst(origin, camera.CFrame.Position, EffectClock.now())
	if not stepConn then
		stepConn = RunService.Heartbeat:Connect(timedStep)
	end
end

local timedShow = PerfMarkers.wrap("kill : effet", show)

-- Cette méthode permet de remplir la réserve en tâche de fond et d'écouter la confirmation des kills lorsque le client
-- démarre.
function KillEffect.init()
	if started then
		return
	end
	started = true
	task.spawn(fill, true)
	task.spawn(function()
		NetworkProtocol.getRemote(NetworkProtocol.Names.HIT_CONFIRM).OnClientEvent
			:Connect(function(isKill: boolean, isHeadshot: boolean, victim: Instance?, position: Vector3?)
				if isKill ~= true then
					return
				end
				local model = if typeof(victim) == "Instance" and victim:IsA("Model") then victim else nil
				local point = if typeof(position) == "Vector3" then position else nil
				timedShow(model, isHeadshot == true, point)
			end)
	end)
end

return KillEffect
