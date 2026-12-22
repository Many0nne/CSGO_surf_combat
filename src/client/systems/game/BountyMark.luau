-- Marque du joueur mis à prix (#825), vue par les autres : couronne en volume au-dessus de sa tête (BountyCrown), légère
-- aura et traînée. Le marqué vient de l'attribut BountyRules.ATTRIBUTE de ReplicatedStorage, publié par le serveur : un
-- joueur arrivé après l'annonce le lit aussi. Le marqué ne voit pas sa propre marque.
-- Tout est construit une fois, puis déplacé d'un marqué à l'autre. Par frame, deux pièces ancrées suivent le marqué
-- (`follow`) ; le reste (ligne de vue, taille) se contrôle 10 fois par seconde. Le décor cache la marque (rien n'est
-- AlwaysOnTop), et elle s'éteint quand ni la tête ni le corps ne sont en vue : la couronne ne dépasse pas d'un muret et
-- sa lumière ne passe pas un mur. Réglages dans BountyMarkRules.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local BotCharacters = require(ReplicatedStorage.Shared.BotCharacters)
local BountyRules = require(ReplicatedStorage.Shared.BountyRules)
local MapGeometry = require(ReplicatedStorage.Shared.MapGeometry)
local MapSelection = require(ReplicatedStorage.Shared.MapSelection)
local ParticipantRules = require(ReplicatedStorage.Shared.ParticipantRules)
local PerfMarkers = require(ReplicatedStorage.Shared.PerfMarkers)
local BountyCrown = require(script.Parent.BountyCrown)
local BountyMarkRules = require(script.Parent.BountyMarkRules)

local BountyMark = {}

-- Nom des Instances locales (repérables en Studio)
BountyMark.INSTANCE_NAME = "BountyMark"

local BIND_NAME = "BountyMark"
-- Images du moteur : étoile à quatre branches (éclats), rayons
local GLINT_IMAGE = "rbxasset://textures/particles/sparkles_main.dds"
local RAYS_IMAGE = "rbxasset://textures/glow.png"
local GOLD = Color3.fromRGB(255, 196, 64)

local localPlayer = Players.LocalPlayer
local getState: () -> string? = function()
	return nil
end
local trail: Trail
local folder: Folder
-- Couronne montrée et sa pièce ancrée, forme construite ; volume du corps, qui porte l'aura
local crown: Model? = nil
local crownBase: BasePart? = nil
local crownShape: string? = nil
local body: Part
local outline: Highlight
local dust: ParticleEmitter
local rays: ParticleEmitter
-- Éclats de la couronne, reposés sur elle quand elle change de forme
local glints: ParticleEmitter
-- Liseré sombre de la couronne : l'or se détache aussi du ciel orangé de Ski2
local rim: Highlight
-- Personnage qui porte la marque, ses deux points d'attache (détruits avec lui, donc recréés à chaque pose), sa
-- position au dernier contrôle
local target: Model? = nil
local targetRoot: BasePart? = nil
local targetHead: BasePart? = nil
local shown = BountyMarkRules.variant(nil)
local visible = false
local headOffset = Vector3.zero -- dessus de la tête par rapport à la racine, lissé
local spin = 0
local crownWidth = 0 -- largeur posée sur la couronne
local trailScale = 0 -- élargissement posé sur la traînée
local attachments: { Attachment } = {}
local lastPosition: Vector3? = nil
local lastCheck = 0
local loop: thread? = nil
local started = false

-- Cette méthode permet de construire la traînée et l'aura, éteintes, lorsque le client démarre (la couronne l'est à la
-- première pose).
local function build()
	folder = Instance.new("Folder")
	folder.Name = BountyMark.INSTANCE_NAME
	folder.Parent = workspace

	trail = Instance.new("Trail")
	trail.Name = BountyMark.INSTANCE_NAME
	trail.LightInfluence = 0
	trail.LightEmission = 0
	trail.FaceCamera = true
	trail.Lifetime = BountyMarkRules.TRAIL_LIFETIME
	trail.Transparency = NumberSequence.new(BountyMarkRules.TRAIL_TRANSPARENCY, 1)
	trail.Enabled = false
	trail.Parent = folder

	body = Instance.new("Part")
	body.Name = "Body"
	body.Size = Vector3.new(3, 4.5, 3)
	body.Transparency = 1
	body.Anchored = true
	body.CanCollide = false
	body.CanQuery = false
	body.CanTouch = false
	body.CastShadow = false

	outline = Instance.new("Highlight")
	outline.DepthMode = Enum.HighlightDepthMode.Occluded
	outline.OutlineColor = GOLD
	outline.OutlineTransparency = 0.15
	outline.FillColor = GOLD
	outline.FillTransparency = 0.9
	outline.Enabled = false
	outline.Parent = folder

	dust = Instance.new("ParticleEmitter")
	dust.Texture = GLINT_IMAGE
	dust.Color = ColorSequence.new(GOLD)
	dust.LightEmission = 0.8
	dust.LightInfluence = 0
	dust.LockedToPart = true
	dust.EmissionDirection = Enum.NormalId.Top
	dust.Rate = 26
	dust.Lifetime = NumberRange.new(0.8, 1.3)
	dust.Speed = NumberRange.new(1.5, 2.5)
	dust.SpreadAngle = Vector2.new(8, 8)
	dust.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.3, 0.6),
		NumberSequenceKeypoint.new(1, 0),
	})
	dust.Enabled = false
	dust.Parent = body

	-- Rayons derrière le corps (lumière additive : le noir de l'image ne se voit pas) : deux ou trois à la fois, qui se
	-- relaient en tournant lentement
	rays = Instance.new("ParticleEmitter")
	rays.Texture = RAYS_IMAGE
	rays.Color = ColorSequence.new(GOLD)
	rays.LightEmission = 1
	rays.LightInfluence = 0
	rays.LockedToPart = true
	rays.ZOffset = -2.5
	rays.Rate = 1.5
	rays.Lifetime = NumberRange.new(2)
	rays.Speed = NumberRange.new(0)
	rays.Rotation = NumberRange.new(0, 360)
	rays.RotSpeed = NumberRange.new(-20, 20)
	rays.Size = NumberSequence.new(7)
	rays.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.3, 0.3),
		NumberSequenceKeypoint.new(0.7, 0.3),
		NumberSequenceKeypoint.new(1, 1),
	})
	rays.Shape = Enum.ParticleEmitterShape.Sphere
	rays.ShapePartial = 0
	rays.Enabled = false
	rays.Parent = body

	rim = Instance.new("Highlight")
	rim.DepthMode = Enum.HighlightDepthMode.Occluded
	rim.OutlineColor = Color3.fromRGB(56, 26, 4)
	rim.OutlineTransparency = 0
	rim.FillTransparency = 1
	rim.Enabled = false
	rim.Parent = folder

	glints = Instance.new("ParticleEmitter")
	glints.Name = "Glints"
	glints.Texture = GLINT_IMAGE
	glints.Color = ColorSequence.new(Color3.fromRGB(255, 240, 190))
	glints.LightEmission = 1
	glints.LightInfluence = 0
	glints.LockedToPart = true
	glints.ZOffset = 0.5
	glints.Rate = 4
	glints.Lifetime = NumberRange.new(0.35, 0.6)
	glints.Speed = NumberRange.new(0)
	glints.RotSpeed = NumberRange.new(-60, 60)
	glints.Shape = Enum.ParticleEmitterShape.Cylinder
	glints.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
end

-- Cette méthode permet de lire un attribut de Workspace lorsqu'on compare des rendus dans Studio (nil en jeu publié).
local function debugAttribute(name: string): any
	return if RunService:IsStudio() then workspace:GetAttribute(name) else nil
end

-- Cette méthode permet d'allumer ou d'éteindre couronne et aura lorsque le marqué entre en vue ou en sort ; éteintes,
-- les particules déjà émises disparaissent aussi.
local function setVisible(on: boolean)
	visible = on
	local model = crown
	if model then
		model.Parent = if on then folder else nil
	end
	body.Parent = if on then folder else nil
	outline.Enabled = on and shown.aura == "outline"
	dust.Enabled = on and shown.aura == "dust"
	rays.Enabled = on and shown.aura == "rays"
	rim.Enabled = on
	if not on then
		dust:Clear()
		rays:Clear()
		glints:Clear()
	end
end

-- Cette méthode permet d'appliquer la variante montrée (forme, aura, couleur de la traînée) lorsque la marque se pose ou
-- qu'un attribut de debug change dans Studio ; la couronne n'est reconstruite que si sa forme change.
local function applyVariant()
	shown = BountyMarkRules.variant(debugAttribute(BountyMarkRules.DEBUG_ATTRIBUTE))
	trail.Color = ColorSequence.new(BountyMarkRules.trailColor(debugAttribute(BountyMarkRules.DEBUG_TRAIL_ATTRIBUTE)))
	if crownShape ~= shown.crown then
		glints.Parent = nil :: any
		if crown then
			crown:Destroy()
		end
		local model = BountyCrown.build(shown.crown)
		local base = model.PrimaryPart :: BasePart
		crown, crownBase, crownShape = model, base, shown.crown
		crownWidth = 0
		glints.Parent = model:FindFirstChild(BountyCrown.VOLUME)
		rim.Adornee = model
	end
	setVisible(visible)
end

-- Cette méthode permet de mettre la couronne à l'échelle lorsqu'un contrôle passe, seulement si l'écart se voit : à la
-- taille du joueur de près, jamais trop petite de loin.
local function fitCrown(position: Vector3)
	local camera = workspace.CurrentCamera
	local distance = if camera then (position - camera.CFrame.Position).Magnitude else 0
	local width = BountyMarkRules.crownWidth(shown, distance)
	local model = crown
	if not model or math.abs(width - crownWidth) <= BountyMarkRules.SCALE_STEP * crownWidth then
		return
	end
	crownWidth = width
	BountyCrown.fit(model, width)
	glints.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.4, width * 0.4),
		NumberSequenceKeypoint.new(1, 0),
	})
end

-- Cette méthode permet de situer le dessus de la tête du marqué par rapport à sa racine lorsque la marque se pose ou le
-- suit.
local function headTop(root: BasePart, head: BasePart): Vector3
	return head.Position - root.Position + Vector3.new(0, head.Size.Y / 2, 0)
end

-- Cette méthode permet de tenir la couronne et l'aura sur le marqué lorsqu'une frame se dessine : au-dessus de sa tête,
-- lissée (elle saute d'environ 2 studs quand les animations changent), toujours droite, en rotation lente.
local function follow(dt: number)
	local root, head, base = targetRoot, targetHead, crownBase
	if not (visible and root and head and base) then
		return
	end
	headOffset = BountyMarkRules.followHead(headOffset, headTop(root, head), dt)
	spin = (spin + shown.spin * dt) % (2 * math.pi)
	local gap = Vector3.new(0, BountyMarkRules.CROWN_GAP * crownWidth, 0)
	base.CFrame = CFrame.new(root.Position + headOffset + gap) * CFrame.Angles(0, spin, 0)
	body.CFrame = CFrame.new(root.Position)
end

-- Cette méthode permet d'ajuster la traînée à l'observateur lorsqu'un contrôle passe, seulement si l'écart se voit :
-- plus large de loin, plus courte de près (vitesse du marqué en studs/s).
local function fitTrail(position: Vector3, speed: number)
	local camera = workspace.CurrentCamera
	local distance = if camera then (position - camera.CFrame.Position).Magnitude else 0
	local scale = BountyMarkRules.trailScale(distance)
	if math.abs(scale - trailScale) > 0.05 then
		trailScale = scale
		trail.WidthScale = NumberSequence.new(scale, scale * 0.25)
	end
	local lifetime = BountyMarkRules.trailLifetime(distance, speed)
	if math.abs(lifetime - trail.Lifetime) > 0.02 then
		trail.Lifetime = lifetime
	end
end

-- Cette méthode permet d'effacer la marque tout de suite (couronne, aura et traînée déjà tracée) lorsque le marqué meurt,
-- change ou que le joueur quitte la partie.
local function detach()
	if target then
		RunService:UnbindFromRenderStep(BIND_NAME)
	end
	target, targetRoot, targetHead = nil, nil, nil
	lastPosition = nil
	trail.Enabled = false
	trail:Clear()
	setVisible(false)
	outline.Adornee = nil
	for _, attachment in attachments do
		attachment:Destroy()
	end
	table.clear(attachments)
end

-- Cette méthode permet de poser la marque sur un personnage lorsqu'il est mis à prix ; false s'il n'est pas encore
-- complet chez ce client (nouvel essai au contrôle suivant).
local function attach(character: Model): boolean
	local root = character:FindFirstChild("HumanoidRootPart")
	local head = character:FindFirstChild("Head")
	if not (root and root:IsA("BasePart") and head and head:IsA("BasePart")) then
		return false
	end
	target, targetRoot, targetHead = character, root, head
	headOffset = headTop(root, head)
	for i = 1, 2 do
		local attachment = Instance.new("Attachment")
		attachment.Name = BountyMark.INSTANCE_NAME
		attachment.Position = Vector3.new(0, BountyMarkRules.TRAIL_WIDTH * (if i == 1 then 0.5 else -0.5), 0)
		attachment.Parent = root
		attachments[i] = attachment
	end
	applyVariant()
	outline.Adornee = character
	trailScale = 0
	trail.Attachment0, trail.Attachment1 = attachments[1], attachments[2]
	trail:Clear()
	trail.Enabled = true
	-- Après le placement des autres personnages (CharacterSync, Camera - 2) : la couronne n'a jamais une frame de retard
	RunService:BindToRenderStep(
		BIND_NAME,
		Enum.RenderPriority.Camera.Value - 1,
		PerfMarkers.wrap("mise à prix (suivi)", follow)
	)
	return true
end

-- Cette méthode permet de retrouver le personnage à marquer lorsque la marque est contrôlée : nil sans marqué, hors
-- partie, pour le joueur local ou un personnage mort.
local function wanted(): Model?
	local id = ReplicatedStorage:GetAttribute(BountyRules.ATTRIBUTE)
	if type(id) ~= "number" or id == localPlayer.UserId or not BountyMarkRules.shownIn(getState()) then
		return nil
	end
	local character = BotCharacters.characterOf(id, ParticipantRules.isBotId(id))
	local humanoid = character and character.Parent and character:FindFirstChildOfClass("Humanoid")
	return if humanoid and humanoid.Health > 0 then character else nil
end

-- Cette méthode permet de savoir si la tête ou le corps du marqué est en vue lorsque la couronne doit se montrer : rayons
-- arrêtés par la map seule, murs d'air et grillages traversés comme par une balle.
local function inSight(character: Model): boolean
	local map = MapSelection.current()
	local camera = workspace.CurrentCamera
	if not map or not camera then
		return true
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { map }
	local eye = camera.CFrame.Position
	local skip = MapGeometry.seeThrough(map)
	local function cast(from: Vector3, delta: Vector3): RaycastResult?
		return workspace:Raycast(from, delta, params)
	end
	for _, name in { "Head", "HumanoidRootPart" } do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") and not MapGeometry.castThrough(cast, eye, part.Position - eye, skip) then
			return true
		end
	end
	return false
end

-- Cette méthode permet de tenir la marque à jour lorsqu'un contrôle passe : bon personnage, couronne à sa taille et
-- en vue, traînée effacée après un téléport.
local check = PerfMarkers.wrap("mise à prix", function()
	local character = wanted()
	if character ~= target then
		detach()
		if character and not attach(character) then
			return
		end
	end
	if not character then
		return
	end
	local sighted = inSight(character)
	if sighted ~= visible then
		setVisible(sighted)
		follow(0)
	end
	if targetRoot then
		fitCrown(targetRoot.Position)
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local now = os.clock()
	if root and root:IsA("BasePart") then
		local moved = if lastPosition then (root.Position - lastPosition).Magnitude else 0
		if BountyMarkRules.isTeleport(moved, now - lastCheck) then
			trail:Clear()
		else
			fitTrail(root.Position, moved / math.max(now - lastCheck, 0.01))
		end
		lastPosition = root.Position
	end
	lastCheck = now
end)

-- Cette méthode permet de lancer ou d'arrêter les contrôles lorsque le marqué change : aucun coût sans marqué.
local function refresh()
	if ReplicatedStorage:GetAttribute(BountyRules.ATTRIBUTE) == nil then
		if loop then
			task.cancel(loop)
			loop = nil
		end
		detach()
		return
	end
	check()
	if not loop then
		loop = task.spawn(function()
			while true do
				task.wait(BountyMarkRules.CHECK_INTERVAL)
				check()
			end
		end)
	end
end

-- Cette méthode permet de construire la marque et de suivre le marqué lorsque le client démarre (marqué déjà désigné
-- compris) ; stateReader : écran courant du joueur (GameStateController.getState).
function BountyMark.init(stateReader: () -> string?)
	if started then
		return
	end
	started = true
	getState = stateReader
	build()
	ReplicatedStorage:GetAttributeChangedSignal(BountyRules.ATTRIBUTE):Connect(refresh)
	if RunService:IsStudio() then
		workspace:GetAttributeChangedSignal(BountyMarkRules.DEBUG_ATTRIBUTE):Connect(applyVariant)
		workspace:GetAttributeChangedSignal(BountyMarkRules.DEBUG_TRAIL_ATTRIBUTE):Connect(applyVariant)
	end
	refresh()
end

return BountyMark
