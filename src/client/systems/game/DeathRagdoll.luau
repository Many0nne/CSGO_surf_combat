-- Corps d'un joueur tué (#102) : chaque client clone le personnage mort, remplace ses articulations par des rotules et
-- le laisse tomber avec la vitesse du joueur plus une poussée dans le sens du tir. Le serveur ne détruit le personnage
-- qu'après CORPSE_HANDOFF_DELAY (init.server) pour laisser le temps au clone. Physique purement locale : les positions
-- des joueurs sont pilotées par les clients (CharacterSync), le serveur n'a rien à simuler.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CollisionGroups = require(ReplicatedStorage.Shared.CollisionGroups)
local PerfMarkers = require(ReplicatedStorage.Shared.PerfMarkers)
local WeaponThirdPerson = require(ReplicatedStorage.Shared.WeaponThirdPerson)

local DeathRules = require(script.Parent.DeathRules)
local CharacterSync = require(script.Parent.Parent.network.CharacterSync)
local MovementController = require(script.Parent.Parent.movement.MovementController)

local DeathRagdoll = {}

-- Limites des rotules (degrés) : assez souples pour s'affaisser, assez fermes pour ne pas se désarticuler
local JOINT_CONE = 55
local JOINT_TWIST = 40

-- source : personnage tué dont le corps est la copie (effet de kill du tueur, #727)
type Corpse = { model: Model, source: Model, bornAt: number, parts: { BasePart }, decals: { Decal } }

local corpses: { Corpse } = {}
local folder: Folder? = nil
local fadeConn: RBXScriptConnection? = nil

-- Cette méthode permet de retrouver (ou créer) le dossier local des corps lorsqu'un ragdoll est créé.
local function corpseFolder(): Folder
	if folder and folder.Parent then
		return folder
	end
	local created = Instance.new("Folder")
	created.Name = "Ragdolls"
	created.Parent = workspace
	folder = created
	return created
end

-- Cette méthode permet de remplacer une articulation Motor6D par une rotule limitée lorsque le clone devient un
-- ragdoll ; les deux pièces ne se cognent plus entre elles (sinon le corps tremble).
local function toBallSocket(motor: Motor6D, p0: BasePart, p1: BasePart)
	local a0 = Instance.new("Attachment")
	a0.Name = "RagdollA0"
	a0.CFrame = motor.C0
	a0.Parent = p0
	local a1 = Instance.new("Attachment")
	a1.Name = "RagdollA1"
	a1.CFrame = motor.C1
	a1.Parent = p1
	local socket = Instance.new("BallSocketConstraint")
	socket.Attachment0 = a0
	socket.Attachment1 = a1
	socket.LimitsEnabled = true
	socket.UpperAngle = JOINT_CONE
	socket.TwistLimitsEnabled = true
	socket.TwistLowerAngle = -JOINT_TWIST
	socket.TwistUpperAngle = JOINT_TWIST
	socket.Parent = p0
	local noCollide = Instance.new("NoCollisionConstraint")
	noCollide.Part0 = p0
	noCollide.Part1 = p1
	noCollide.Parent = p0
end

-- Cette méthode permet de copier le personnage mort tel qu'il est affiché lorsque sa mort arrive : les personnages
-- joueurs ne sont pas Archivable, on lève le drapeau le temps du clonage.
local function cloneCharacter(char: Model): Model?
	local wasArchivable = char.Archivable
	char.Archivable = true
	local ok, clone = pcall(function()
		return char:Clone()
	end)
	char.Archivable = wasArchivable
	return if ok then clone else nil
end

-- Cette méthode permet de convertir une articulation Motor6D du clone lorsque le corps est préparé : rotule entre deux
-- membres du rig, soudure rigide pour l'arme 3P ou un accessoire, rien si elle touche la racine (détruite ensuite).
local function convertMotor(clone: Model, motor: Motor6D)
	local p0, p1 = motor.Part0, motor.Part1
	local bodyJoint = p0
		and p1
		and p0.Parent == clone
		and p1.Parent == clone
		and p0.Name ~= "HumanoidRootPart"
		and p1.Name ~= "HumanoidRootPart"
	if bodyJoint then
		toBallSocket(motor, p0 :: BasePart, p1 :: BasePart)
	elseif p0 and p1 and p0.Name ~= "HumanoidRootPart" and p1.Name ~= "HumanoidRootPart" then
		-- Arme 3P ou accessoire monté sur Motor6D : soudure rigide
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = p0
		weld.Part1 = p1
		weld.Parent = p0
	end
	motor:Destroy()
end

-- Cette méthode permet de transformer le clone en corps inerte et articulé, en un seul parcours (#606), lorsqu'il vient
-- d'être copié ; arme sans tag Weapon3P et hors du fondu, comme rendue avant (cf. docs/performance.md, #610).
local function rigClone(clone: Model): ({ BasePart }, { Decal })
	local gun = clone:FindFirstChild(WeaponThirdPerson.MODEL_NAME)
	if gun then
		gun:RemoveTag(WeaponThirdPerson.TAG)
	end
	local root = clone:FindFirstChild("HumanoidRootPart")
	local parts, decals = {}, {}
	for _, inst in clone:GetDescendants() do
		if inst:IsA("BasePart") then
			if inst ~= root then
				inst.Anchored = false
				-- Ni raycast (mouvement, tirs) ni contact : le corps est un décor local
				inst.CanQuery = false
				inst.CanTouch = false
				-- Groupe des corps (#452) : heurte la map et ses propres membres, pas les vivants ni leur mouvement
				inst.CollisionGroup = CollisionGroups.CORPSES
				local isBody = inst.Parent == clone
				inst.CanCollide = isBody
				inst.Massless = not isBody
				inst.LocalTransparencyModifier = 0
				if not (gun and inst:IsDescendantOf(gun)) then
					table.insert(parts, inst)
				end
			end
		elseif inst:IsA("Motor6D") then
			convertMotor(clone, inst)
		elseif inst:IsA("Decal") then
			table.insert(decals, inst)
		elseif inst:IsA("LuaSourceContainer") or inst:IsA("ForceField") or inst:IsA("BillboardGui") then
			inst:Destroy()
		end
	end
	if root then
		root:Destroy()
	end
	local humanoid = clone:FindFirstChildOfClass("Humanoid")
	if humanoid then
		-- Gardé pour l'apparence (vêtements), mais inerte
		humanoid.EvaluateStateMachine = false
		humanoid.BreakJointsOnDeath = false
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		local animator = humanoid:FindFirstChildOfClass("Animator")
		if animator then
			animator:Destroy()
		end
	end
	return parts, decals
end

-- Cette méthode permet de lire la vitesse d'un personnage au moment de sa mort lorsque son corps est créé : simulée
-- pour le joueur local, estimée d'après les positions relayées pour les autres (joueurs et bots).
local function velocityAtDeath(char: Model): Vector3
	local localPlayer = Players.LocalPlayer
	if localPlayer and char == localPlayer.Character then
		return MovementController.getVelocity()
	end
	return CharacterSync.velocityOf(char)
end

-- Cette méthode permet de retirer un corps et ses pièces lorsqu'il a fini de s'effacer ou qu'il faut faire de la place.
local function removeCorpse(index: number)
	local corpse = table.remove(corpses, index)
	if corpse then
		corpse.model:Destroy()
	end
end

-- Cette méthode permet d'estomper puis de retirer les corps lorsqu'ils vieillissent ; la boucle s'arrête quand il n'y
-- a plus de corps.
local function stepFade()
	local now = os.clock()
	for i = #corpses, 1, -1 do
		local corpse = corpses[i]
		local fade = DeathRules.ragdollFade(now - corpse.bornAt)
		if fade >= 1 then
			removeCorpse(i)
		elseif fade > 0 then
			for _, part in corpse.parts do
				part.LocalTransparencyModifier = fade
			end
			for _, decal in corpse.decals do
				decal.Transparency = fade
			end
		end
	end
	if #corpses == 0 and fadeConn then
		fadeConn:Disconnect()
		fadeConn = nil
	end
end

local timedFade = PerfMarkers.wrap("corps", stepFade)

-- Cette méthode permet de remplacer le personnage tué (joueur ou bot) par son ragdoll lorsque PlayerDied arrive ;
-- direction = du tueur vers la victime (nil pour une chute) ; velocity : vitesse de la victime si l'appelant la connaît
-- (figurant du clip de la partie, #499), sinon lue sur le personnage. Sans personnage encore présent, rien n'est créé.
local function spawnRagdoll(char: Model?, direction: Vector3?, weapon: string?, headshot: boolean, velocity: Vector3?)
	if not char or not char.Parent then
		return
	end
	local clone = cloneCharacter(char)
	if not clone then
		return
	end
	local parts, decals = rigClone(clone)
	if #parts == 0 then
		clone:Destroy()
		return
	end

	-- L'original reste en place jusqu'à sa destruction par le serveur : on le masque
	for _, inst in char:GetDescendants() do
		if inst:IsA("BasePart") then
			inst.LocalTransparencyModifier = 1
		end
	end

	while #corpses >= DeathRules.MAX_RAGDOLLS do
		removeCorpse(1)
	end
	clone.Name = char.Name .. "_Ragdoll"
	clone.Parent = corpseFolder()
	local start = DeathRules.ragdollVelocity(velocity or velocityAtDeath(char), direction, weapon, headshot)
	for _, part in parts do
		part.AssemblyLinearVelocity = start
	end
	table.insert(corpses, { model = clone, source = char, bornAt = os.clock(), parts = parts, decals = decals })
	if not fadeConn then
		fadeConn = RunService.Heartbeat:Connect(timedFade)
	end
end

local timedSpawn = PerfMarkers.wrap("kill : corps", spawnRagdoll)

-- Cette méthode permet de créer le corps d'un personnage tué lorsque sa mort est montrée (spawnRagdoll), sous le repère
-- « kill : corps » (#606) : coût de la frame du kill, visible dans l'overlay et le MicroProfiler.
function DeathRagdoll.spawn(char: Model?, direction: Vector3?, weapon: string?, headshot: boolean, velocity: Vector3?)
	timedSpawn(char, direction, weapon, headshot, velocity)
end

-- Cette méthode permet de retrouver le corps (ragdoll local) d'un personnage tué lorsque l'effet de kill du tueur le
-- souligne (#727) ; nil tant qu'il n'est pas créé ou une fois effacé.
function DeathRagdoll.corpseOf(char: Model): Model?
	for i = #corpses, 1, -1 do
		if corpses[i].source == char then
			return corpses[i].model
		end
	end
	return nil
end

-- Cette méthode permet de retirer tous les corps lorsque le joueur quitte la partie (menu, fin de round).
function DeathRagdoll.clear()
	for i = #corpses, 1, -1 do
		removeCorpse(i)
	end
end

return DeathRagdoll
