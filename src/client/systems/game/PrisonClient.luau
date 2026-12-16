-- Prison de la map jouée, côté client (#743) : chaque client anime les barreaux d'après l'état publié par le serveur
-- (PrisonService, attribut State du dossier Prison) : à l'ouverture, une vague le long de chaque face les escamote dans
-- leur traverse (pose ouverte des attributs OpenSize et OpenOffset), à la fermeture ils ressortent. Le serveur ne touche
-- jamais aux barreaux (décor), seulement aux panneaux qui arrêtent les corps. Décompte du prisonnier local (PrisonHUD) et
-- refus de tirer en prison (WeaponSystem → isLocalJailed, denyAttack).
-- Sons (#746) : claquement métallique au début de la vague d'ouverture, cliquetis et choc quand les barreaux reviennent
-- en butée, joués en 3D au centre de la cellule (pleins dans la cage, entendus jusqu'aux rampes voisines).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local MapSelection = require(ReplicatedStorage.Shared.MapSelection)
local PrisonRules = require(ReplicatedStorage.Shared.PrisonRules)
local SoundChannels = require(script.Parent.Parent.settings.SoundChannels)
local PrisonHUD = require(script.Parent.Parent.Parent.ui.PrisonHUD)

local PrisonClient = {}

-- « Jail Cell Door 1 (SFX) », Pro Sound Effects (Creator Store, 2,86 s), découpé en deux. Enveloppe relevée au volume 1
-- (AudioAnalyzer, 16/12/2026) : claquement à 0,27 s (crête 0,77, RMS 0,32), résonance éteinte vers 0,75 s ; cliquetis à
-- 1,34 et 1,56 s, choc à 1,60 s (crête 0,42, RMS 0,10), silence après 1,72 s.
local SOUND_ID = "rbxassetid://9114884923"
local OPEN_REGION = NumberRange.new(0.25, 1.0) -- claquement : entendu 0,02 s après le début de la vague
local CLOSE_REGION = NumberRange.new(1.3, 2.2)
local CLOSE_HIT = 0.3 -- s : choc dans CLOSE_REGION
local OPEN_VOLUME = 0.6
local CLOSE_VOLUME = 1.0 -- choc moins fort que le claquement dans le fichier
-- Pleins dans la cellule (80 × 38,6 studs), puis en 1/distance ; coupés au-delà des rampes qui voient la cage
-- (130 à 250 studs, cf. docs/maps.md « Prison »)
local ROLLOFF_MIN = 45
local ROLLOFF_MAX = 300
-- Choc calé sur le milieu de l'arrivée en butée des barreaux (premier à ANIM_TIME, dernier ANIM_STAGGER plus tard)
local CLOSE_DELAY = math.max(PrisonRules.ANIM_TIME + PrisonRules.ANIM_STAGGER / 2 - CLOSE_HIT, 0)

type Sounds = { anchor: Attachment, open: Sound, close: Sound }
local sounds: Sounds? = nil
-- Incrémenté à chaque changement de pose : un choc de fermeture en attente ne part pas si la prison s'est rouverte
local poseSerial = 0

type Piece = { part: BasePart, delay: number, size: Vector3, cf: CFrame, openSize: Vector3, openCf: CFrame }

local folder: Instance? = nil
local pieces: { Piece } = {}
local stateConn: RBXScriptConnection? = nil
local shownOpen: boolean? = nil
local tweens: { Tween } = {}
-- Pose fermée de chaque barreau, relevée à la première vue (le serveur ne les déplace jamais) : une map rangée puis
-- rejouée garde les mêmes pièces, peut-être laissées ouvertes
local closedPose: { [BasePart]: { size: Vector3, cf: CFrame } } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de relever les pièces mobiles d'une face (barreaux, plats) lorsqu'une prison est trouvée : pose
-- fermée et ouverte, retard dans la vague selon la place de la pièce le long de la face.
local function collectFace(face: Instance)
	local list: { BasePart } = {}
	for _, inst in face:GetDescendants() do
		if inst:IsA("BasePart") and typeof(inst:GetAttribute(PrisonRules.OPEN_SIZE)) == "Vector3" then
			table.insert(list, inst)
			if not closedPose[inst] then
				closedPose[inst] = { size = inst.Size, cf = inst.CFrame }
			end
		end
	end
	if #list == 0 then
		return
	end
	-- axe horizontal le plus long de la face : la vague le parcourt
	local lo, hi = Vector3.one * math.huge, -Vector3.one * math.huge
	for _, part in list do
		local p = closedPose[part].cf.Position
		lo, hi = lo:Min(p), hi:Max(p)
	end
	local span = hi - lo
	local useX = span.X >= span.Z
	local length = math.max(if useX then span.X else span.Z, 1e-3)
	for _, part in list do
		local closed = closedPose[part]
		local p = closed.cf.Position
		local along = (if useX then p.X - lo.X else p.Z - lo.Z) / length
		local offset = part:GetAttribute(PrisonRules.OPEN_OFFSET)
		table.insert(pieces, {
			part = part,
			delay = PrisonRules.animDelay(along),
			size = closed.size,
			cf = closed.cf,
			openSize = part:GetAttribute(PrisonRules.OPEN_SIZE) :: Vector3,
			openCf = closed.cf + (if typeof(offset) == "Vector3" then offset else Vector3.zero),
		})
	end
end

-- Cette méthode permet d'arrêter les animations en cours lorsqu'une nouvelle commence ou que la map change.
local function stopTweens()
	for _, tween in tweens do
		tween:Cancel()
	end
	table.clear(tweens)
end

-- Cette méthode permet de créer les sons de la prison au centre de sa cellule lorsqu'une map avec prison devient la
-- map jouée.
local function makeSound(anchor: Attachment, name: string, region: NumberRange, volume: number): Sound
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = SOUND_ID
	sound.PlaybackRegionsEnabled = true
	sound.PlaybackRegion = region
	sound.Volume = volume
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = ROLLOFF_MIN
	sound.RollOffMaxDistance = ROLLOFF_MAX
	SoundChannels.general(sound)
	sound.Parent = anchor
	return sound
end

-- Cette méthode permet de poser les sons dans la cellule d'une prison lorsqu'elle est trouvée (nil sans cellule), et
-- de retirer ceux de la prison précédente.
local function setSounds(f: Instance?)
	if sounds then
		sounds.anchor:Destroy()
		sounds = nil
	end
	local cell = f and f:FindFirstChild(PrisonRules.CELL)
	if not (cell and cell:IsA("BasePart")) then
		return
	end
	local anchor = Instance.new("Attachment")
	anchor.Name = "PrisonSounds"
	anchor.Parent = cell
	sounds = {
		anchor = anchor,
		open = makeSound(anchor, "Open", OPEN_REGION, OPEN_VOLUME),
		close = makeSound(anchor, "Close", CLOSE_REGION, CLOSE_VOLUME),
	}
end

-- Cette méthode permet de jouer le claquement de l'ouverture tout de suite, ou le choc de la fermeture quand les
-- barreaux arrivent en butée, lorsque les barreaux partent en vague (pas à une pose d'un coup).
local function playPoseSound(open: boolean)
	local s = sounds
	if not s then
		return
	end
	s.close:Stop()
	if open then
		s.open.TimePosition = OPEN_REGION.Min
		s.open:Play()
		return
	end
	local serial = poseSerial
	task.delay(CLOSE_DELAY, function()
		if serial == poseSerial and sounds == s then
			s.close.TimePosition = CLOSE_REGION.Min
			s.close:Play()
		end
	end)
end

-- Cette méthode permet de poser les barreaux ouverts ou fermés lorsque l'état publié change : en vague animée, ou
-- d'un coup (`instant` : prison trouvée, map changée).
local function applyPose(open: boolean, instant: boolean)
	if shownOpen == open then
		return
	end
	shownOpen = open
	poseSerial += 1
	stopTweens()
	if not instant then
		playPoseSound(open)
	end
	for _, piece in pieces do
		local size = if open then piece.openSize else piece.size
		local cf = if open then piece.openCf else piece.cf
		if instant then
			piece.part.Size = size
			piece.part.CFrame = cf
		else
			local info = TweenInfo.new(
				PrisonRules.ANIM_TIME,
				Enum.EasingStyle.Quad,
				if open then Enum.EasingDirection.In else Enum.EasingDirection.Out,
				0,
				false,
				piece.delay
			)
			local tween = TweenService:Create(piece.part, info, { Size = size, CFrame = cf })
			tween:Play()
			table.insert(tweens, tween)
		end
	end
end

-- Cette méthode permet de lire l'état publié de la prison et de poser les barreaux en conséquence lorsqu'il change.
local function onState(instant: boolean)
	local f = folder
	if not f then
		return
	end
	applyPose(PrisonRules.isOpen(f:GetAttribute(PrisonRules.STATE_ATTRIBUTE)), instant)
end

-- Cette méthode permet de suivre la prison d'une map lorsqu'elle devient la map jouée : barreaux de l'ancienne remis
-- fermés, ceux de la nouvelle posés selon l'état publié.
local function setMap(map: Instance)
	if stateConn then
		stateConn:Disconnect()
		stateConn = nil
	end
	stopTweens()
	for _, piece in pieces do
		piece.part.Size = piece.size
		piece.part.CFrame = piece.cf
	end
	table.clear(pieces)
	shownOpen = nil
	poseSerial += 1
	folder = PrisonRules.find(map)
	setSounds(folder)
	local f = folder
	if not f then
		return
	end
	local walls = f:FindFirstChild(PrisonRules.WALLS)
	for _, face in if walls then walls:GetChildren() else {} do
		if face:GetAttribute(PrisonRules.OPENS) == true then
			collectFace(face)
		end
	end
	stateConn = f:GetAttributeChangedSignal(PrisonRules.STATE_ATTRIBUTE):Connect(function()
		onState(false)
	end)
	onState(true)
end

-- Cette méthode permet de savoir si le personnage local est en prison (attribut posé par le serveur) lorsqu'une arme
-- veut tirer ou frapper.
function PrisonClient.isLocalJailed(): boolean
	local char = Players.LocalPlayer.Character
	return char ~= nil and char:GetAttribute(PrisonRules.JAILED_ATTRIBUTE) == true
end

-- Cette méthode permet de signaler au joueur qu'il ne peut pas tirer en prison lorsqu'il essaie (sens interdit).
function PrisonClient.denyAttack()
	PrisonHUD.denyAttack()
end

-- Vue passée au HUD à chaque image (réutilisée : pas de table neuve par image)
local view: PrisonHUD.View = { visible = false, open = false, seconds = nil, fraction = 0 }

-- Cette méthode permet de mettre à jour le décompte du prisonnier local lorsque l'image est rendue.
local function renderHud()
	local f = folder
	view.visible = f ~= nil and PrisonClient.isLocalJailed()
	if f and view.visible then
		local state = f:GetAttribute(PrisonRules.STATE_ATTRIBUTE)
		local openAt = f:GetAttribute(PrisonRules.OPEN_AT_ATTRIBUTE)
		local now = workspace:GetServerTimeNow()
		local counting = state == PrisonRules.State.COUNTING and type(openAt) == "number"
		view.open = PrisonRules.isOpen(state)
		view.seconds = if counting then PrisonRules.secondsLeft(openAt, now) else nil
		view.fraction = if counting then (openAt - now) / PrisonRules.COUNTDOWN else 1
	end
	PrisonHUD.render(view)
end

-- Cette méthode permet de démarrer la prison côté client lorsque le client démarre : HUD construit, prison suivie à
-- chaque changement de map, décompte mis à jour à chaque image.
function PrisonClient.init()
	PrisonHUD.init()
	MapSelection.observe(60, setMap)
	RunService.RenderStepped:Connect(renderHud)
end

return PrisonClient
