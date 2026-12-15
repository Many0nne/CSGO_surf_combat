-- KillEffect.luau
-- Effet de kill vu du seul tueur (#727) : quand le serveur confirme un kill (HIT_CONFIRM, victime et position de la
-- mort dans le payload), un contour bref du corps (Highlight local, remplissage rouge d'impact, contour os, caché par le
-- décor comme le corps : les éclats devant lui restent visibles) et une gerbe d'éclats en volume (WedgeParts néon os et rouge d'impact) au point de la mort. Rien
-- n'est répliqué : tout est créé par ce client, que seul le tueur reçoit. Le ragdoll (DeathRagdoll), vu de tous, ne
-- change pas ; le contour passe sur lui dès qu'il existe, la gerbe reste où la victime est morte.
-- Réserves de taille fixe (KillEffectRules.OUTLINE_MAX contours, BURST_MAX gerbes), remplies au démarrage en tâche de
-- fond (#606) : un kill ne crée aucune Instance, il pose et allume. Pièces et réglages dans KillEffectRules ; variante
-- choisie par l'attribut de debug `KillEffect` du joueur local (Studio seulement).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local NetworkProtocol = require(ReplicatedStorage.Shared.NetworkProtocol)
local PerfMarkers = require(ReplicatedStorage.Shared.PerfMarkers)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local AssetPreload = require(script.Parent.AssetPreload)
local DeathRagdoll = require(script.Parent.DeathRagdoll)
local EffectClock = require(script.Parent.EffectClock)
local KillEffectRules = require(script.Parent.KillEffectRules)

local KillEffect = {}

-- Nom du dossier local et des Instances (repérables en Studio)
KillEffect.INSTANCE_NAME = "KillEffect"

-- Contour de la réserve : son Highlight et la victime suivie (le contour passe sur son corps dès qu'il existe)
type Outline = { highlight: Highlight, victim: Model? }
-- Éclat d'une gerbe : sa pièce, sa direction, sa part de vitesse, sa part de longueur, sa rotation sur son axe
type Shard = { part: BasePart, direction: Vector3, speed: number, stretch: number, roll: number }
-- Gerbe de la réserve : ses éclats, son point de départ (mort) et son échelle (distance)
type Burst = { shards: { Shard }, origin: Vector3, scale: number }

local outlines: { Outline } = {}
local bursts: { Burst } = {}
-- Instant de départ (EffectClock) de chaque place des réserves, nil si libre
local outlineBorn: { number? } = {}
local burstBorn: { number? } = {}
local folder: Folder? = nil
local stepConn: RBXScriptConnection? = nil
local prewarmed = false
local rng = Random.new()
-- Rangée hors de vue des éclats au repos (studs) : pas de pièce qui traîne devant une caméra
local PARKED = CFrame.new(0, -10000, 0)
local BONE = UITheme.Colors.Bone
local RED = UITheme.Colors.HitRed

-- Cette méthode permet de tirer un nombre au hasard dans [min, max] lorsqu'une gerbe jaillit.
local function rand(min: number, max: number): number
	return rng:NextNumber(min, max)
end

-- Cette méthode permet de retrouver (ou créer) le dossier local des effets lorsque les réserves se remplissent.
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

-- Cette méthode permet de créer un contour éteint de la réserve lorsqu'elle se remplit.
local function newOutline(): Outline
	local highlight = Instance.new("Highlight")
	highlight.Name = KillEffect.INSTANCE_NAME
	highlight.FillColor = RED
	highlight.OutlineColor = BONE
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.Enabled = false
	highlight.Parent = effectFolder()
	return { highlight = highlight, victim = nil }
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

-- Cette méthode permet de remplir les réserves lorsque le client démarre (tâche de fond, `paced` : une frame cédée par
-- lot, AssetPreload.created) ou, à défaut, au premier kill.
local function fill(paced: boolean)
	while #outlines < KillEffectRules.OUTLINE_MAX do
		table.insert(outlines, newOutline())
		if paced then
			AssetPreload.created(1)
		end
	end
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

-- Cette méthode permet d'éteindre un contour lorsque sa vie est finie ou que sa place est reprise.
local function releaseOutline(index: number)
	outlineBorn[index] = nil
	local outline = outlines[index]
	outline.highlight.Enabled = false
	outline.highlight.Adornee = nil
	outline.victim = nil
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

-- Cette méthode permet d'animer contours et gerbes en cours lorsqu'une frame passe, de ranger ce qui a fini, et
-- d'arrêter la boucle quand plus rien ne vit.
local function step()
	local now = EffectClock.now()
	local active = 0
	for i, outline in outlines do
		local born = outlineBorn[i]
		if born then
			local elapsed = now - born
			if elapsed >= KillEffectRules.outlineLifetime() then
				releaseOutline(i)
			else
				active += 1
				local victim = outline.victim
				local corpse = victim and DeathRagdoll.corpseOf(victim)
				if corpse and outline.highlight.Adornee ~= corpse then
					outline.highlight.Adornee = corpse
				end
				local alpha = KillEffectRules.outlineAlpha(elapsed)
				outline.highlight.FillTransparency = 1 - (1 - KillEffectRules.OUTLINE_FILL) * alpha
				outline.highlight.OutlineTransparency = 1 - alpha
			end
		end
	end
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

-- Cette méthode permet d'allumer un contour sur le corps de la victime lorsqu'un kill est montré (place libre, sinon la
-- plus ancienne).
local function startOutline(victim: Model, now: number)
	local index = KillEffectRules.pick(outlineBorn, #outlines, now, KillEffectRules.outlineLifetime())
	releaseOutline(index)
	local outline = outlines[index]
	outline.victim = victim
	outline.highlight.Adornee = DeathRagdoll.corpseOf(victim) or victim
	outline.highlight.FillTransparency = 1 - (1 - KillEffectRules.OUTLINE_FILL)
	outline.highlight.OutlineTransparency = 0
	outline.highlight.Enabled = true
	outlineBorn[index] = now
end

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

-- Cette méthode permet de montrer l'effet de kill choisi (variante) lorsque le serveur confirme un kill du joueur local.
local function show(victim: Model?, headshot: boolean, position: Vector3?)
	fill(false)
	local debugValue = if RunService:IsStudio()
		then Players.LocalPlayer:GetAttribute(KillEffectRules.DEBUG_ATTRIBUTE)
		else nil
	local variant = KillEffectRules.variant(debugValue)
	local now = EffectClock.now()
	local started = false
	if variant.outline and victim then
		startOutline(victim, now)
		started = true
	end
	local camera = workspace.CurrentCamera
	local origin = deathPoint(victim, headshot, position)
	if variant.burst and origin and camera then
		startBurst(origin, camera.CFrame.Position, now)
		started = true
	end
	if started and not stepConn then
		stepConn = RunService.Heartbeat:Connect(timedStep)
	end
end

local timedShow = PerfMarkers.wrap("kill : effet", show)

-- Cette méthode permet de remplir les réserves en tâche de fond et d'écouter la confirmation des kills lorsque le
-- client démarre.
function KillEffect.init()
	if prewarmed then
		return
	end
	prewarmed = true
	task.spawn(fill, true)
	task.spawn(function()
		NetworkProtocol.getRemote(NetworkProtocol.Names.HIT_CONFIRM).OnClientEvent
			:Connect(function(isKill: boolean, isHeadshot: boolean, victim: Instance?, position: Vector3?)
				if isKill ~= true then
					return
				end
				local model = if typeof(victim) == "Instance" and victim:IsA("Model") then victim else nil
				local point = if typeof(position) == "Vector3" then position else nil
				local t0 = os.clock()
				timedShow(model, isHeadshot == true, point)
				-- Mesure de la comparaison des variantes (étape 1 de #727, Studio seulement) : coût de la frame du kill
				if RunService:IsStudio() and Players.LocalPlayer:GetAttribute(KillEffectRules.DEBUG_ATTRIBUTE) then
					print(string.format("[KillEffect] kill montré en %.3f ms", (os.clock() - t0) * 1000))
				end
			end)
	end)
end

return KillEffect
