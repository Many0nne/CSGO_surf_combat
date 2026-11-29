local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AnimationSoundSystem = require(script.Parent.AnimationSoundSystem)
local CasingEjection = require(script.Parent.CasingEjection)
local TrackStop = require(script.Parent.TrackStop)
local SoundChannels = require(script.Parent.Parent.settings.SoundChannels)
local LocalInventory = require(script.Parent.Parent.inventory.LocalInventory)
local CharacterAppearance = require(ReplicatedStorage.Shared.CharacterAppearance)
local InventoryRules = require(ReplicatedStorage.Shared.InventoryRules)
local WeaponConfig = require(ReplicatedStorage.Shared.WeaponConfig)
local WeaponSkins = require(ReplicatedStorage.Shared.WeaponSkins)
local PerfMarkers = require(ReplicatedStorage.Shared.PerfMarkers)
local SpringRules = require(ReplicatedStorage.Shared.SpringRules)

-- Tenue dont les bras d'un viewmodel gardé en cache portent les cartes (#521) ; "" : bras d'origine
local ARMS_OUTFIT_ATTRIBUTE = "ArmsOutfit"

local ViewmodelSystem = {}

local activeViewmodel = nil :: Model?
local currentAnimSounds = nil :: { [string]: { string } }?
local preloadedTracks = {} :: { [string]: AnimationTrack }
local markerConns = {} :: { RBXScriptConnection }
local boundStepName = "ViewmodelUpdate"
local idleTrack = nil :: AnimationTrack?
local equipTrack = nil :: AnimationTrack?
local shootTrack = nil :: AnimationTrack?
local actionTrack = nil :: AnimationTrack?
local lastCamCFrame = nil :: CFrame?
local swayPos = Vector3.zero
local swayVel = Vector3.zero
local currentOffset = CFrame.new()

-- Pre-built caches: cloned models (always in camera, invisible until equip) + loaded tracks
local viewmodelCache = {} :: { [string]: Model }
local tracksCache = {} :: { [string]: { [string]: AnimationTrack } }
local partsCache = {} :: { [string]: { BasePart } }
-- Guard: prevents double-hooking when a tool moves Backpack → Character. Clés faibles (#606) : un Tool détruit au
-- respawn n'y reste pas (ses connexions Equipped/Unequipped, qui le référencent, le gardent tant qu'il existe)
local hookedTools: { [Tool]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local SWAY_STRENGTH = 3.5
local SWAY_MAX = math.rad(6)
local SWAY_SPEED = 18
local SWAY_DAMPING = 1
local IDLE_ANIMATION = "Idle"

local stopTrack = TrackStop.stop

local function setModelVisibility(viewmodelName: string, visible: boolean)
	local parts = partsCache[viewmodelName]
	if not parts then
		return
	end
	local modifier = visible and 0 or 1
	for _, part in parts do
		part.LocalTransparencyModifier = modifier
	end
end

local activeViewmodelName = "" -- tracks which cache key is active for fast visibility toggle

local function clearViewmodel()
	stopTrack(idleTrack)
	idleTrack = nil
	stopTrack(equipTrack)
	equipTrack = nil
	stopTrack(shootTrack)
	shootTrack = nil
	stopTrack(actionTrack)
	actionTrack = nil
	if activeViewmodel then
		setModelVisibility(activeViewmodelName, false)
		activeViewmodel = nil
		activeViewmodelName = ""
	end
	lastCamCFrame = nil
	swayPos = Vector3.zero
	swayVel = Vector3.zero
	currentAnimSounds = nil
	preloadedTracks = {}
	currentOffset = CFrame.new()
	for _, c in markerConns do
		c:Disconnect()
	end
	markerConns = {}
end

local function getViewmodelTemplate(name: string): Model?
	local container = ReplicatedStorage:FindFirstChild("ViewModels")
	if not container then
		return nil
	end
	local template = container:FindFirstChild(name)
	if template and template:IsA("Model") then
		return template
	end
	return nil
end

-- Cette méthode permet de garantir la pièce de référence du viewmodel lorsque sa PrimaryPart manque (synchro Rojo) :
-- la racine ancrée du rig d'abord, car c'est elle que PivotTo doit déplacer pour que tout le modèle suive la caméra.
local function ensurePrimaryPart(model: Model)
	if model.PrimaryPart then
		return
	end
	local root = model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		model.PrimaryPart = root
		return
	end
	local firstPart = model:FindFirstChildWhichIsA("BasePart", true)
	if firstPart then
		model.PrimaryPart = firstPart
	end
end

-- Clones the viewmodel and pre-loads all animations ahead of equip time.
-- The clone stays parented to the camera (invisible) so no re-registration overhead at equip.
local function prewarmViewmodel(tool: Instance)
	if not tool:IsA("Tool") then
		return
	end
	local viewmodelName = tool:GetAttribute("ViewmodelName")
	if type(viewmodelName) ~= "string" or viewmodelName == "" then
		return
	end
	if viewmodelCache[viewmodelName] then
		return
	end

	local template = getViewmodelTemplate(viewmodelName)
	if not template then
		return
	end

	local cam = workspace.CurrentCamera
	if not cam then
		return
	end

	local model = template:Clone()
	model.Parent = cam
	ensurePrimaryPart(model)

	-- Disable Humanoid state machine — viewmodels don't need character AI/physics simulation
	local humanoid = model:FindFirstChildWhichIsA("Humanoid")
	if humanoid then
		humanoid.EvaluateStateMachine = false
		humanoid.HealthDisplayDistance = 0
		humanoid.NameDisplayDistance = 0
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end

	-- Pre-cache BaseParts list so visibility toggle never calls GetDescendants()
	local parts: { BasePart } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			-- ombre invisible (arme collée à la caméra) mais coûteuse : ~100 000 triangles dans la passe d'ombres (#88)
			d.CastShadow = false
			table.insert(parts, d :: BasePart)
		end
	end
	partsCache[viewmodelName] = parts

	-- Hide before storing
	local modifier = 1
	for _, part in parts do
		part.LocalTransparencyModifier = modifier
	end

	local tracks = {}
	local animator = AnimationSoundSystem.getAnimator(model)
	if animator then
		local folder = model:FindFirstChild("Animations") or model:FindFirstChild("AnimSaves")
		if folder and folder:IsA("Folder") then
			for _, obj in folder:GetChildren() do
				if obj:IsA("Animation") then
					local t = animator:LoadAnimation(obj)
					-- "Idle" = pose de tenue en boucle, jouée sous les actions (Equip/Shoot/Reload)
					local isIdle = obj.Name == IDLE_ANIMATION
					t.Looped = isIdle
					if isIdle then
						t.Priority = Enum.AnimationPriority.Idle
					end
					tracks[obj.Name] = t
				end
			end
		end
	end

	viewmodelCache[viewmodelName] = model
	tracksCache[viewmodelName] = tracks
end

-- Cette méthode permet de lancer la boucle Idle du viewmodel (si l'arme en a une) dès l'équipement,
-- pour que la tenue reste vivante entre deux actions au lieu de revenir à la pose de repos du rig.
local function playIdleAnimation()
	local track = preloadedTracks[IDLE_ANIMATION]
	if not track then
		return
	end
	idleTrack = track
	track:Play(0)
end

local function playEquipAnimation(model: Model)
	local track = preloadedTracks["Equip"]
	if not track then
		return
	end

	equipTrack = track
	-- Sans fondu (la piste démarre hors champ), à sa vitesse : le verrou d'equip (EquipTime) ne dépend pas d'elle (#404)
	equipTrack:Play(0)

	local sounds = currentAnimSounds and currentAnimSounds["Equip"] or {}
	local newConns = AnimationSoundSystem.connectSoundMarkers(equipTrack, model, sounds)
	for _, c in newConns do
		table.insert(markerConns, c)
	end
end

local function equipTool(tool: Tool)
	local viewmodelName = tool:GetAttribute("ViewmodelName")
	if type(viewmodelName) ~= "string" or viewmodelName == "" then
		return
	end

	clearViewmodel()

	local weaponName = tool:GetAttribute("WeaponName") or tool.Name
	local cfg = WeaponConfig.Weapons and WeaponConfig.Weapons[weaponName]
	currentAnimSounds = cfg and cfg.AnimationSounds or nil

	if not viewmodelCache[viewmodelName] then
		prewarmViewmodel(tool)
	end

	activeViewmodel = viewmodelCache[viewmodelName]
	if not activeViewmodel or not activeViewmodel.PrimaryPart then
		activeViewmodel = nil
		return
	end

	-- Skin équipé (#268) : le clone gardé en cache garde ses pièces, seules leurs SurfaceAppearance changent
	local skinId = InventoryRules.skinOfTool(LocalInventory.equipped(), tool.Name)
	if not WeaponSkins.isApplied(activeViewmodel, viewmodelName, skinId) then
		WeaponSkins.apply(activeViewmodel, viewmodelName, skinId)
	end
	-- Tenue équipée (#521) : les bras prennent les cartes du corps (mêmes pièces, mêmes meshs que le rig)
	local outfitId = InventoryRules.outfitOf(LocalInventory.equipped())
	if activeViewmodel:GetAttribute(ARMS_OUTFIT_ATTRIBUTE) ~= (outfitId or "") then
		CharacterAppearance.dressArms(activeViewmodel, outfitId)
		activeViewmodel:SetAttribute(ARMS_OUTFIT_ATTRIBUTE, outfitId or "")
	end

	local offset = tool:GetAttribute("ViewmodelOffset")
	currentOffset = (typeof(offset) == "CFrame") and offset or CFrame.new()

	preloadedTracks = tracksCache[viewmodelName] or {}
	activeViewmodelName = viewmodelName

	-- Pre-position before revealing to avoid a 1-frame pop at world origin
	local cam = workspace.CurrentCamera
	if cam then
		activeViewmodel:PivotTo(cam.CFrame * currentOffset)
	end
	setModelVisibility(viewmodelName, true)

	playIdleAnimation()
	playEquipAnimation(activeViewmodel)
end

local function hookTool(tool: Instance)
	if not tool:IsA("Tool") then
		return
	end
	-- Guard: a tool moves Backpack → Character on equip, which fires ChildAdded again.
	-- Without this, Equipped/Unequipped get double-connected causing two equipTool calls.
	if hookedTools[tool :: Tool] then
		return
	end
	hookedTools[tool :: Tool] = true

	prewarmViewmodel(tool)

	tool.Equipped:Connect(function()
		PerfMarkers.run("spawn : viewmodel équipé", equipTool, tool :: Tool)
	end)
	tool.Unequipped:Connect(function()
		clearViewmodel()
	end)
end

local function onCharacter(char: Model)
	clearViewmodel()
	for _, child in char:GetChildren() do
		hookTool(child)
	end
	char.ChildAdded:Connect(function(child)
		hookTool(child)
	end)
end

-- Cette méthode permet de jouer une animation d'action de l'arme active ; fadeTime règle le fondu avec la piste
-- précédente (défaut Roblox si absent), pour qu'un coup de couteau parte sans transition.
function ViewmodelSystem.playAnimation(
	name: string,
	markerOverrides: { [string]: string | () -> string }?,
	fadeTime: number?
)
	if not activeViewmodel then
		return
	end
	local animations = activeViewmodel:FindFirstChild("Animations") or activeViewmodel:FindFirstChild("AnimSaves")
	if not animations then
		return
	end
	local anim = animations:FindFirstChild(name)
	if not anim or not anim:IsA("Animation") then
		return
	end
	local animator = AnimationSoundSystem.getAnimator(activeViewmodel)
	if not animator then
		return
	end

	stopTrack(equipTrack, fadeTime)
	equipTrack = nil
	stopTrack(actionTrack, fadeTime)
	actionTrack = nil

	local track = preloadedTracks[name] or animator:LoadAnimation(anim)
	track.Looped = false
	track:Play(fadeTime)
	actionTrack = track
	for _, c in markerConns do
		c:Disconnect()
	end
	markerConns = {}
	if markerOverrides then
		for markerName, value in markerOverrides do
			local c
			if type(value) == "function" then
				c = AnimationSoundSystem.connectDynamicMarker(track, activeViewmodel, markerName, value)
			else
				c = AnimationSoundSystem.connectSoundMarker(track, activeViewmodel, markerName, value)
			end
			if c then
				table.insert(markerConns, c)
			end
		end
	else
		local sounds = currentAnimSounds and currentAnimSounds[name] or {}
		local newConns = AnimationSoundSystem.connectSoundMarkers(track, activeViewmodel, sounds)
		for _, c in newConns do
			table.insert(markerConns, c)
		end
	end
	-- Douille éjectée au marqueur d'ouverture de culasse, si la piste en a un (#237)
	local ejectConn = CasingEjection.connectMarker(track, activeViewmodel)
	if ejectConn then
		table.insert(markerConns, ejectConn)
	end
end

function ViewmodelSystem.setVisible(visible: boolean)
	if not activeViewmodel then
		return
	end
	setModelVisibility(activeViewmodelName, visible)
end

function ViewmodelSystem.playSound(name: string)
	if not activeViewmodel then
		return
	end
	local sounds = activeViewmodel:FindFirstChild("Sounds")
	if not sounds then
		return
	end
	local s = sounds:FindFirstChild(name)
	if s and s:IsA("Sound") then
		SoundChannels.weapon(s):Play()
	end
end

-- Cette méthode permet de précharger le viewmodel d'un outil (clone sous la caméra + pistes) lorsqu'un module
-- doit s'y brancher avant le premier équipement (helper de playtest Studio, #30) ; sans effet s'il existe déjà.
function ViewmodelSystem.prewarm(tool: Tool)
	prewarmViewmodel(tool)
end

function ViewmodelSystem.getActiveViewmodel()
	return activeViewmodel
end

-- Cette méthode permet de couper net la fin de la piste Equip lorsqu'une action sans piste propre (lunette) commence
-- après le verrou d'equip (#404) ; sans effet si l'Equip est déjà fini ou coupé.
function ViewmodelSystem.cutEquip()
	stopTrack(equipTrack, 0)
	equipTrack = nil
end

-- Cette méthode permet de savoir si une animation préchargée de l'arme active est en cours, pour ne pas la relancer.
function ViewmodelSystem.isAnimationPlaying(name: string): boolean
	local t = preloadedTracks[name]
	return t ~= nil and t.IsPlaying
end

function ViewmodelSystem.playReload(model: Model?)
	local m = model or activeViewmodel
	if not m then
		return
	end
	local animations = m:FindFirstChild("Animations") or m:FindFirstChild("AnimSaves")
	if not animations then
		return
	end
	local reloadAnim = animations:FindFirstChild("Reload")
	if not reloadAnim or not reloadAnim:IsA("Animation") then
		return
	end
	local animator = AnimationSoundSystem.getAnimator(m)
	if not animator then
		return
	end
	stopTrack(equipTrack)
	equipTrack = nil
	stopTrack(actionTrack)
	actionTrack = nil
	local track = preloadedTracks["Reload"] or animator:LoadAnimation(reloadAnim)
	track.Looped = false
	track:Play()
	actionTrack = track
	local sounds = currentAnimSounds and currentAnimSounds["Reload"] or {}
	local newConns = AnimationSoundSystem.connectSoundMarkers(track, m, sounds)
	for _, c in newConns do
		table.insert(markerConns, c)
	end
end

function ViewmodelSystem.init(player: Player?)
	local localPlayer = player or Players.LocalPlayer
	if not localPlayer then
		return
	end

	-- Single RenderStep for the session lifetime — no bind/unbind per equip
	RunService:BindToRenderStep(
		boundStepName,
		Enum.RenderPriority.Camera.Value + 1,
		PerfMarkers.wrap("viewmodel", function(dt)
			if not activeViewmodel then
				lastCamCFrame = nil
				swayPos = Vector3.zero
				swayVel = Vector3.zero
				return
			end
			local cam = workspace.CurrentCamera
			if not cam then
				return
			end
			dt = dt or (1 / 60)
			if not lastCamCFrame then
				lastCamCFrame = cam.CFrame
			end
			local delta = lastCamCFrame:ToObjectSpace(cam.CFrame)
			local dx, dy = delta:ToOrientation()
			lastCamCFrame = cam.CFrame

			local targetVec = Vector3.new(-dx, -dy, 0) * SWAY_STRENGTH
			local clamped = Vector3.new(
				math.clamp(targetVec.X, -SWAY_MAX, SWAY_MAX),
				math.clamp(targetVec.Y, -SWAY_MAX, SWAY_MAX),
				math.clamp(targetVec.Z, -SWAY_MAX, SWAY_MAX)
			)
			swayPos, swayVel = SpringRules.step(swayPos, swayVel, clamped, SWAY_SPEED, SWAY_DAMPING, dt)
			local sway = CFrame.Angles(swayPos.X, swayPos.Y, swayPos.Z)
			activeViewmodel:PivotTo(cam.CFrame * currentOffset * sway)
		end)
	)

	local backpack = localPlayer:WaitForChild("Backpack", 5)
	if backpack then
		for _, child in backpack:GetChildren() do
			hookTool(child)
		end
		backpack.ChildAdded:Connect(function(child)
			hookTool(child)
		end)
	end

	if localPlayer.Character then
		onCharacter(localPlayer.Character)
	end
	localPlayer.CharacterAdded:Connect(function(char)
		PerfMarkers.run("spawn : viewmodel", onCharacter, char)
	end)
end

return ViewmodelSystem
