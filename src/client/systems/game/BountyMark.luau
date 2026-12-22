-- Marque du joueur mis à prix (#825), vue par les autres : traînée rouge derrière lui et crâne hachuré du HUD de série
-- (#364) au-dessus de sa tête. Le marqué vient de l'attribut BountyRules.ATTRIBUTE de ReplicatedStorage, publié par le
-- serveur : un joueur arrivé après l'annonce le lit aussi. Le marqué ne voit pas sa propre marque.
-- Une seule traînée et un seul crâne, construits au démarrage puis déplacés d'un marqué à l'autre ; le moteur les fait
-- suivre, aucun code par frame. Le décor les cache (jamais AlwaysOnTop), et le crâne s'éteint en plus quand ni la tête
-- ni le corps ne sont en vue : il ne dépasse pas d'un muret qui cache le joueur. Réglages dans BountyMarkRules.
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local BotCharacters = require(ReplicatedStorage.Shared.BotCharacters)
local BountyRules = require(ReplicatedStorage.Shared.BountyRules)
local MapGeometry = require(ReplicatedStorage.Shared.MapGeometry)
local MapSelection = require(ReplicatedStorage.Shared.MapSelection)
local ParticipantRules = require(ReplicatedStorage.Shared.ParticipantRules)
local PerfMarkers = require(ReplicatedStorage.Shared.PerfMarkers)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local BountyMarkRules = require(script.Parent.BountyMarkRules)

local BountyMark = {}

-- Nom des Instances locales (repérables en Studio)
BountyMark.INSTANCE_NAME = "BountyMark"

-- assets/ui/hud/crane_serie_hachures.png et crane_serie.png, mêmes images que la série de kills du HUD (RoundHUD)
local SKULL_HATCHED = "rbxassetid://72136449871345"
local SKULL_PLAIN = "rbxassetid://99336092680581"
-- Copies noires du crâne autour de lui : son contour
local OUTLINE_COPIES = 8

local localPlayer = Players.LocalPlayer
local getState: () -> string? = function()
	return nil
end
local trail: Trail
local skullGui: BillboardGui
local skullImages: { ImageLabel } = {}
-- Personnage qui porte la marque, ses deux points d'attache (détruits avec lui, donc recréés à chaque pose), sa
-- position au dernier contrôle
local target: Model? = nil
local shown = BountyMarkRules.variant(nil)
local trailScale = 0 -- élargissement posé sur la traînée
local skullOffset = -1 -- plancher (px) posé sur le crâne
local attachments: { Attachment } = {}
local lastPosition: Vector3? = nil
local lastCheck = 0
local loop: thread? = nil
local started = false

-- Cette méthode permet d'ajouter une copie du crâne, décalée de (x, y) parts de sa taille, lorsque la marque se
-- construit (contour noir dessous, crâne en os dessus).
local function addSkull(name: string, color: Color3, x: number, y: number, zIndex: number)
	local margin = BountyMarkRules.OUTLINE
	local image = Instance.new("ImageLabel")
	image.Name = name
	image.BackgroundTransparency = 1
	image.ImageColor3 = color
	image.ScaleType = Enum.ScaleType.Fit
	image.Position = UDim2.fromScale(margin + x, margin + y)
	image.Size = UDim2.fromScale(1 - 2 * margin, 1 - 2 * margin)
	image.ZIndex = zIndex
	image.Parent = skullGui
	table.insert(skullImages, image)
end

-- Cette méthode permet de construire la traînée et le crâne, éteints, lorsque le client démarre.
local function build()
	trail = Instance.new("Trail")
	trail.Name = BountyMark.INSTANCE_NAME
	trail.Color = ColorSequence.new(UITheme.Colors.HitRed)
	trail.LightInfluence = 0
	trail.LightEmission = 0
	trail.FaceCamera = true
	trail.Enabled = false
	trail.Parent = workspace.Terrain

	skullGui = Instance.new("BillboardGui")
	skullGui.Name = BountyMark.INSTANCE_NAME
	skullGui.AlwaysOnTop = false
	skullGui.LightInfluence = 0
	skullGui.ResetOnSpawn = false
	-- Bas du crâne tenu au-dessus de la tête : il grandit vers le haut quand le plancher en px le grossit de loin
	skullGui.SizeOffset = Vector2.new(0, 0.5)
	skullGui.Enabled = false
	for i = 1, OUTLINE_COPIES do
		local angle = 2 * math.pi * i / OUTLINE_COPIES
		local reach = BountyMarkRules.OUTLINE
		addSkull("Outline", Color3.new(), math.cos(angle) * reach, math.sin(angle) * reach, 1)
	end
	addSkull("Skull", UITheme.Colors.Bone, 0, 0, 2)
	skullGui.Parent = localPlayer:WaitForChild("PlayerGui")
end

-- Cette méthode permet d'appliquer les tailles de la variante montrée lorsque la marque se pose (ou que l'attribut de
-- debug change dans Studio).
local function applyVariant()
	local name = if RunService:IsStudio() then workspace:GetAttribute(BountyMarkRules.DEBUG_ATTRIBUTE) else nil
	local variant = BountyMarkRules.variant(name)
	shown = variant
	for _, image in skullImages do
		image.Image = if variant.plain then SKULL_PLAIN else SKULL_HATCHED
	end
	skullOffset = -1
	trail.Lifetime = variant.trailLifetime
	trail.Transparency = NumberSequence.new(variant.trailTransparency, 1)
	trailScale = 0
	for i, attachment in attachments do
		attachment.Position = Vector3.new(0, variant.trailWidth * (if i == 1 then 0.5 else -0.5), 0)
	end
end

-- Cette méthode permet de poser la taille du crâne lorsqu'un contrôle passe, seulement si la variante ou la hauteur de
-- la fenêtre a changé.
local function fitSkull()
	local camera = workspace.CurrentCamera
	local height = if camera then camera.ViewportSize.Y else BountyMarkRules.REFERENCE_HEIGHT
	local offset = BountyMarkRules.skullOffset(shown, height)
	if offset ~= skullOffset then
		skullOffset = offset
		skullGui.Size = UDim2.new(shown.skullStuds, offset, shown.skullStuds, offset)
	end
end

-- Cette méthode permet d'ajuster la traînée à l'observateur lorsqu'un contrôle passe, seulement si l'écart se voit :
-- plus large de loin, plus courte de près (vitesse du marqué en studs/s).
local function fitTrail(position: Vector3, speed: number)
	local camera = workspace.CurrentCamera
	local distance = if camera then (position - camera.CFrame.Position).Magnitude else 0
	local scale = BountyMarkRules.trailScale(shown, distance)
	if math.abs(scale - trailScale) > 0.05 then
		trailScale = scale
		trail.WidthScale = NumberSequence.new(scale, scale * 0.25)
	end
	local lifetime = BountyMarkRules.trailLifetime(shown, distance, speed)
	if math.abs(lifetime - trail.Lifetime) > 0.02 then
		trail.Lifetime = lifetime
	end
end

-- Cette méthode permet d'effacer la marque tout de suite (crâne et traînée déjà tracée) lorsque le marqué meurt, change
-- ou que le joueur quitte la partie.
local function detach()
	target = nil
	lastPosition = nil
	trail.Enabled = false
	trail:Clear()
	skullGui.Enabled = false
	skullGui.Adornee = nil :: any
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
	target = character
	for i = 1, 2 do
		local attachment = Instance.new("Attachment")
		attachment.Name = BountyMark.INSTANCE_NAME
		attachment.Parent = root
		attachments[i] = attachment
	end
	applyVariant()
	trail.Attachment0, trail.Attachment1 = attachments[1], attachments[2]
	trail:Clear()
	trail.Enabled = true
	skullGui.StudsOffsetWorldSpace = Vector3.new(0, head.Size.Y / 2 + BountyMarkRules.SKULL_GAP, 0)
	skullGui.Adornee = head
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

-- Cette méthode permet de savoir si la tête ou le corps du marqué est en vue lorsque le crâne doit se montrer : rayons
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

-- Cette méthode permet de tenir la marque à jour lorsqu'un contrôle passe : bon personnage, crâne en vue, traînée
-- effacée après un téléport.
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
	fitSkull()
	skullGui.Enabled = inSight(character)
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
	task.spawn(function()
		pcall(ContentProvider.PreloadAsync, ContentProvider, { SKULL_HATCHED, SKULL_PLAIN })
	end)
	ReplicatedStorage:GetAttributeChangedSignal(BountyRules.ATTRIBUTE):Connect(refresh)
	if RunService:IsStudio() then
		workspace:GetAttributeChangedSignal(BountyMarkRules.DEBUG_ATTRIBUTE):Connect(applyVariant)
	end
	refresh()
end

return BountyMark
