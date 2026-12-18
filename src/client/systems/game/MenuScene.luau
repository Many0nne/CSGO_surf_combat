-- Scène 3D du menu (#253, docs/ui.md) : le personnage du jeu, de face et en pose, tient l'arme choisie. Deux modes :
--   - « backdrop » (pages refaites, #772 étape 3 : Jouer, Inventaire) : derrière le personnage, une plaque face à la
--     caméra porte l'image grise du décor des menus (MenuDecor.IMAGE), teintée comme lui (`setBackdropTint`) et cadrée
--     comme l'image d'interface (même recadrage, plein écran) ; la copie de la map est retirée du workspace. Caméra fixe,
--     personnage cadré comme docs/ui/refonte/ecrans/Lobby.png (MenuSceneRules.LOBBY_FRAME), avec derrière lui les membres
--     du groupe présents dans le lobby (`setParty`). Sur l'Inventaire, le décor d'interface couvre tout.
--   - « map » (écrans pas encore refaits : Réglages, Infos, Apprendre, Feedback) : la copie de la map jouée (seules les
--     pièces vues par la caméra, loin de la vraie map), flou léger du fond, caméra qui suit à peine le curseur.
-- Respiration des personnages. Tout est local au client ; l'éclairage reste celui du jeu.
local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CameraConfig = require(Shared:WaitForChild("CameraConfig"))
local CharacterAppearance = require(Shared:WaitForChild("CharacterAppearance"))
local InventoryRules = require(Shared:WaitForChild("InventoryRules"))
local MapSelection = require(Shared:WaitForChild("MapSelection"))
local PerfMarkers = require(Shared:WaitForChild("PerfMarkers"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local WeaponConfig = require(Shared:WaitForChild("WeaponConfig"))
local WeaponThirdPerson = require(Shared:WaitForChild("WeaponThirdPerson"))
local LocalInventory = require(script.Parent.Parent.inventory.LocalInventory)
local EffectStage = require(script.Parent.EffectStage)
local MapCopy = require(script.Parent.MapCopy)
local MenuPoses = require(script.Parent.MenuPoses)
local SceneFigure = require(script.Parent.SceneFigure)
local Rules = require(script.Parent.MenuSceneRules)

local MenuScene = {}

export type Mode = "map" | "backdrop"
-- Membre du groupe montré derrière le personnage sur Jouer : joueur, Tool et skin de son sniper équipé
export type PartyFigure = { id: number, tool: string?, skin: string? }

-- La copie est posée à ce décalage de la vraie map, hors de toute vue de jeu
local OFFSET = Vector3.new(0, 0, 5000)
-- FOV vertical au format de référence (16:9), ouvert sur un écran plus étroit pour garder le personnage entier
local VERTICAL_FOV = 40
local ASPECT_REF = 16 / 9
-- Pièces copiées : cône de la caméra (tangente du demi-angle, large pour le 21:9 et le suivi du curseur), distance
-- maximale, voisinage de la caméra gardé en entier (studs)
local COPY_TAN_HALF = 1.0
local COPY_DISTANCE = 700
local COPY_NEAR = 40
local MAP_WAIT = 15 -- s d'attente de la map jouée
-- Flou du fond (mode map) : netteté autour du personnage (studs), intensité du flou lointain
local FOCUS_RADIUS = 6
local FAR_BLUR = 0.35
-- Lumière de portrait : le soleil couchant (1,4° au-dessus de l'horizon) laisse le personnage dans l'ombre des bords du
-- toit. Projecteur chaud devant lui, du côté du soleil : position dans son repère (droite, haut, avant, studs)
local KEY_OFFSET = Vector3.new(6, 4, 12)
local KEY_AIM_HEIGHT = 1 -- studs au-dessus du centre du personnage
local KEY_ANGLE = 50
local KEY_RANGE = 30
local KEY_BRIGHTNESS = 3
local KEY_COLOR = Color3.fromRGB(255, 214, 170)
-- Plaque du décor (mode backdrop) : distance à la caméra (studs), derrière les personnages (le plus loin, à 3 rangs :
-- moins de 20 studs), assez près pour que l'atmosphère du jeu ne la voile pas ; image et luminosité (SurfaceGui sans
-- lumière : couleurs de l'interface)
local BACKDROP_DISTANCE = 28
local BACKDROP_IMAGE = "rbxassetid://78255567370244" -- MenuDecor.IMAGE (docs/ui/refonte/assets/scene.png)
local BACKDROP_BRIGHTNESS = 1
-- Plan de l'accueil par map (coordonnées de la map telle qu'elle est posée) : pieds du personnage (y relevé au sol,
-- recalé par un rayon), direction de son regard, puis caméra devant lui à `distance`, à `eyeHeight` au-dessus des pieds,
-- visant `lookHeight` ; `shift` décale caméra et visée sur le côté (studs, vers la droite de l'image).
type Shot = {
	feet: Vector3,
	facing: Vector3,
	distance: number,
	eyeHeight: number,
	lookHeight: number,
	shift: number,
}
local SHOTS: { [string]: Shot } = {
	-- Couloir du toit haut entre le grillage et le mur à bande bleue, au-dessus de la rampe ouest ; regard vers le
	-- soleil couchant (le personnage est éclairé de face), le couloir fuit derrière lui.
	Dizzy = {
		feet = Vector3.new(1768, 104.65, -375),
		facing = Vector3.new(-1, 0, 0),
		distance = 17,
		eyeHeight = 3.15,
		lookHeight = 3.95,
		shift = 0,
	},
}

type Weapon = { key: string, viewmodel: string, tool: string }
-- Personnage posé dans la scène : modèle, articulations de la tenue d'arme et leur pose, haut de la tête dans son repère
type Figure = {
	model: Model,
	motors: { [string]: Motor6D },
	baseC0: { [string]: CFrame },
	pose: { [string]: CFrame },
	headTop: Vector3,
	headHeight: number,
	key: string?,
}

local stage: Folder?
local mapCopy: Folder?
local backdrop: Part?
local backdropImage: ImageLabel?
local backdropGui: SurfaceGui?
local keyLight: Part?
local main: Figure?
local party: { [number]: { figure: Figure, signature: string } } = {}
local partyWanted: { PartyFigure } = {}
local weapons: { Weapon }? = nil
local weaponsVersion = -1 -- LocalInventory.version() de la liste retenue
local current: string? = nil
local currentSkin: string? = nil -- skin montré sur l'arme tenue (#268, nil : d'origine)
local running = false
local paused = false -- shop ouvert (#347) : sa propre salle tient la caméra
local building = false
local mode: Mode = "backdrop"
-- Textures et maillages de la scène chargés (#480) : l'écran de chargement du lancement attend ce moment
local preloaded = false
local connection: RBXScriptConnection?
local blur: DepthOfFieldEffect?
local baseCFrame = CFrame.new() -- caméra face au personnage, sans lacet
local mapGround = Vector3.zero -- pieds du personnage sur la copie de la map
local facing = Vector3.xAxis -- regard des personnages (vers la caméra)
local focusDistance = 17
local aimX, aimY = 0, 0
local clock = 0
local tint = UITheme.Colors.NeutralTint
local layout: Rules.BlockLayout? = nil
local framedKey = "" -- placement des personnages et de la plaque déjà fait pour cette fenêtre et ce bloc
local weaponChanged: ((string) -> ())?

-- Cette méthode permet de lister les armes du menu (Tools possédés de ReplicatedStorage.Tools connus de WeaponConfig,
-- par attribut WeaponName ou à défaut par nom, triés par nom de Tool, #267) lorsque la scène ou
-- la fiche en a besoin ; repli sur les armes possédées de WeaponConfig, sans la retenir, si le dossier des Tools n'est pas
-- encore répliqué.
local function listWeapons(): { Weapon }
	-- Liste retenue périmée dès que l'inventaire change, même si onInventoryChanged (différé) n'est pas encore passé
	if weapons and weaponsVersion == LocalInventory.version() then
		return weapons
	end
	weaponsVersion = LocalInventory.version()
	local list: { Weapon } = {}
	local tools = {}
	local folder = ReplicatedStorage:FindFirstChild("Tools")
	for _, tool in if folder then folder:GetChildren() else {} do
		if tool:IsA("Tool") and LocalInventory.ownsTool(tool.Name) then
			table.insert(tools, tool)
		end
	end
	table.sort(tools, function(a, b)
		return a.Name < b.Name
	end)
	for _, tool in tools do
		local key = tool:GetAttribute("WeaponName")
		key = if type(key) == "string" then key else tool.Name
		local viewmodel = tool:GetAttribute("ViewmodelName")
		if WeaponConfig.Weapons[key] then
			table.insert(list, {
				key = key,
				viewmodel = if type(viewmodel) == "string" then viewmodel else tool.Name,
				tool = tool.Name,
			})
		end
	end
	if #list == 0 then
		for key in WeaponConfig.Weapons do
			if LocalInventory.ownsTool(key) then
				table.insert(list, { key = key, viewmodel = key, tool = key })
			end
		end
		table.sort(list, function(a, b)
			return a.key < b.key
		end)
	end
	-- Liste de repli (Tools pas encore répliqués) non retenue : la suivante relira le dossier
	if folder then
		weapons = list
	end
	return list
end

-- Cette méthode permet de lire l'arme d'un Tool (clé de WeaponConfig, viewmodel) sans regarder l'inventaire local
-- lorsqu'un membre du groupe tient son sniper ; nil si le Tool est inconnu.
local function weaponOfTool(toolName: string): Weapon?
	local folder = ReplicatedStorage:FindFirstChild("Tools")
	local tool = folder and folder:FindFirstChild(toolName)
	local key = tool and tool:GetAttribute("WeaponName")
	key = if type(key) == "string" then key else toolName
	if not WeaponConfig.Weapons[key] then
		return nil
	end
	local viewmodel = tool and tool:GetAttribute("ViewmodelName")
	return { key = key, viewmodel = if type(viewmodel) == "string" then viewmodel else toolName, tool = toolName }
end

-- Cette méthode permet de donner le plan de l'accueil d'une map lorsque la scène se construit : celui de SHOTS, sinon
-- devant le premier point d'apparition au sol (map sans plan réglé).
local function shotFor(map: Instance): Shot?
	local shot = SHOTS[map.Name]
	if shot then
		return shot
	end
	local spawns = map:FindFirstChild("GroundSpawns")
	local spawn = spawns and spawns:FindFirstChildWhichIsA("BasePart", true)
	if not spawn then
		return nil
	end
	local look = Vector3.new(spawn.CFrame.LookVector.X, 0, spawn.CFrame.LookVector.Z)
	return {
		feet = spawn.Position,
		facing = if look.Magnitude > 1e-3 then look.Unit else Vector3.xAxis,
		distance = 17,
		eyeHeight = 3.15,
		lookHeight = 3.95,
		shift = 0,
	}
end

-- Tenue montrée en aperçu par l'écran d'équipement (#521) : `previewing` faux, la tenue équipée
local previewing = false
local previewed: string? = nil

-- Cette méthode permet de lire la tenue que porte le personnage de l'accueil (#521) lorsqu'il est construit ou
-- rhabillé : l'aperçu en cours, sinon la tenue équipée (nil : d'origine).
local function shownOutfit(): string?
	return if previewing then previewed else InventoryRules.outfitOf(LocalInventory.equipped())
end

-- Cette méthode permet de créer un personnage du jeu (StarterCharacter, tenue `outfitId`) sans script ni physique,
-- debout sur `ground` et tourné vers la caméra, avec ses articulations de tenue d'arme, lorsque la scène se construit
-- ou qu'un membre du groupe arrive ; nil si la place n'a pas de StarterCharacter.
local function buildFigure(ground: Vector3, parent: Instance, name: string, outfitId: string?): Figure?
	local model = SceneFigure.build(ground, facing, parent, name, outfitId)
	if not model then
		return nil
	end
	local motors: { [string]: Motor6D } = {}
	local baseC0: { [string]: CFrame } = {}
	for _, jointName in WeaponThirdPerson.HOLD_JOINTS do
		local motor = model:FindFirstChild(jointName, true)
		if motor and motor:IsA("Motor6D") then
			motors[jointName] = motor
			baseC0[jointName] = motor.C0
		end
	end
	-- Haut de la tête dans le repère du personnage (avant toute pose : la tête ne suit que la respiration)
	local pivot = model:GetPivot()
	local head = model:FindFirstChild("Head")
	local headTop, headHeight = Vector3.new(0, 2.5, 0), 1
	if head and head:IsA("BasePart") then
		headHeight = head.Size.Y
		headTop = pivot:PointToObjectSpace(head.Position + head.CFrame.UpVector * head.Size.Y / 2)
	end
	return {
		model = model,
		motors = motors,
		baseC0 = baseC0,
		pose = {},
		headTop = headTop,
		headHeight = headHeight,
	}
end

-- Cette méthode permet de poser les articulations d'un personnage (tenue de l'arme montrée, respiration de la taille)
-- lorsque l'arme change ou qu'une image passe.
local function applyPose(figure: Figure)
	for name, motor in figure.motors do
		local joint = figure.pose[name] or CFrame.identity
		if name == "Waist" then
			joint *= CFrame.Angles(Rules.breathAngle(clock), 0, 0)
		end
		motor.C0 = figure.baseC0[name] * joint
	end
end

-- Cette méthode permet de mettre une arme dans les mains d'un personnage, habillée du skin `skinId` (nil : d'origine),
-- dans sa tenue du menu (fusil en travers du torse, couteau le long du corps), lorsqu'elle change.
local function arm(figure: Figure, weapon: Weapon, skinId: string?)
	local model = figure.model
	local settings = WeaponThirdPerson.getSettings(weapon.key)
	local gun = WeaponThirdPerson.attach(model, weapon.key, weapon.viewmodel, skinId)
	-- Hors du rendu des armes 3P (WeaponThirdPersonView) : la tenue et la prise sont celles du menu
	model:SetAttribute(WeaponThirdPerson.ACTION_ATTR, nil)
	model:SetAttribute(WeaponThirdPerson.ACTION_AT_ATTR, nil)
	if gun then
		gun:RemoveTag(WeaponThirdPerson.TAG)
		if not settings.IsMelee then
			local handle = gun.PrimaryPart
			local weld = handle and handle:FindFirstChild(WeaponThirdPerson.WELD_NAME)
			if weld and weld:IsA("Weld") then
				weld.C0 = MenuPoses.Rifle.Grip
			end
		end
	end
	figure.pose = if settings.IsMelee then MenuPoses.Melee.Joints else MenuPoses.Rifle.Joints
	applyPose(figure)
end

-- Cette méthode permet de mettre l'arme `key` dans les mains du personnage, habillée du skin `skinId` (nil : d'origine),
-- lorsque le joueur la choisit ou que la scène se construit.
local function holdWeapon(key: string, skinId: string?)
	local figure = main
	if not figure then
		return
	end
	for _, weapon in listWeapons() do
		if weapon.key == key then
			arm(figure, weapon, skinId)
			return
		end
	end
end

-- Cette méthode permet de placer la lumière de portrait devant le personnage, du côté du soleil, lorsqu'il change de
-- place (mode de la scène).
local function placeKeyLight()
	local figure, holder = main, keyLight
	if not (figure and holder) then
		return
	end
	local frame = figure.model:GetPivot()
	local aim = frame.Position + Vector3.new(0, KEY_AIM_HEIGHT, 0)
	local offset = frame.RightVector * KEY_OFFSET.X + Vector3.yAxis * KEY_OFFSET.Y + frame.LookVector * KEY_OFFSET.Z
	holder.CFrame = CFrame.lookAt(aim + offset, aim)
end

-- Cette méthode permet de créer la lumière de portrait (projecteur chaud) lorsque la scène se construit.
local function buildKeyLight(parent: Instance)
	local holder = Instance.new("Part")
	holder.Name = "KeyLight"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.CastShadow = false
	holder.Transparency = 1
	holder.Size = Vector3.one * 0.2
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Front
	light.Angle = KEY_ANGLE
	light.Range = KEY_RANGE
	light.Brightness = KEY_BRIGHTNESS
	light.Color = KEY_COLOR
	light.Parent = holder
	holder.Parent = parent
	keyLight = holder
end

-- Cette méthode permet de créer la plaque du décor (pièce invisible portant l'image teintée, sans lumière ni ombre)
-- lorsque la scène se construit ; elle se place face à la caméra en mode backdrop.
local function buildBackdrop(parent: Instance)
	local part = Instance.new("Part")
	part.Name = "Backdrop"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(1, 1, 0.05)
	local surface = Instance.new("SurfaceGui")
	surface.Name = "Decor"
	surface.Face = Enum.NormalId.Front
	surface.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	surface.LightInfluence = 0
	surface.Brightness = BACKDROP_BRIGHTNESS
	surface.ClipsDescendants = true
	surface.Parent = part
	local image = Instance.new("ImageLabel")
	image.Name = "Scene"
	image.Image = BACKDROP_IMAGE
	image.ScaleType = Enum.ScaleType.Crop
	image.ImageColor3 = tint
	image.BackgroundColor3 = UITheme.Colors.Night
	image.BorderSizePixel = 0
	image.Size = UDim2.fromScale(1, 1)
	image.Parent = surface
	part.Parent = parent
	backdrop, backdropGui, backdropImage = part, surface, image
end

-- Cette méthode permet de poser un personnage pour que le haut de sa tête tombe au point du bloc (`px`, `py`) avec une
-- tête de `headPx` px, face à la caméra `view` (FOV vertical du bloc `fov`), lorsque Jouer se cadre.
local function frameFigure(
	figure: Figure,
	view: CFrame,
	px: number,
	py: number,
	headPx: number,
	viewport: Vector2,
	fov: number
)
	local frame = layout :: Rules.BlockLayout
	local tx, ty = Rules.blockDirection(px, py, frame, viewport.X, viewport.Y, fov)
	local depth = Rules.blockDepth(figure.headHeight, headPx, fov)
	local top = view:PointToWorldSpace(Vector3.new(tx * depth, ty * depth, -depth))
	local rotation = CFrame.lookAt(Vector3.zero, facing)
	figure.model:PivotTo(rotation + (top - rotation:VectorToWorldSpace(figure.headTop)))
end

-- Cette méthode permet de lister les membres du groupe montrés, dans l'ordre demandé (au plus LOBBY_FRAME.PartyMax),
-- lorsque Jouer se cadre.
local function partyFigures(): { Figure }
	local list = {}
	for _, wanted in partyWanted do
		local entry = party[wanted.id]
		if entry and #list < Rules.LOBBY_FRAME.PartyMax then
			table.insert(list, entry.figure)
		end
	end
	return list
end

-- Cette méthode permet de cadrer la scène de Jouer (personnages au cadrage de Lobby.png, plaque du décor plein écran)
-- lorsque la fenêtre, le bloc ou le groupe changent ; rien si rien n'a changé.
local function frameBackdrop(camera: Camera, fov: number)
	local frame = layout
	local figure = main
	local part, surface = backdrop, backdropGui
	if not (frame and figure and part and surface) then
		return
	end
	local viewport = camera.ViewportSize
	local figures = partyFigures()
	local key = string.format("%d:%d:%.3f:%d:%d:%d", viewport.X, viewport.Y, frame.scale, frame.x, frame.y, #figures)
	if key == framedKey then
		return
	end
	framedKey = key
	local view = baseCFrame
	local x, y, px = Rules.lobbySlot(0)
	frameFigure(figure, view, x, y, px, viewport, fov)
	for rank, other in figures do
		local ox, oy, opx = Rules.lobbySlot(rank)
		frameFigure(other, view, ox, oy, opx, viewport, fov)
	end
	placeKeyLight()
	-- Plaque plein écran à BACKDROP_DISTANCE, face à la caméra (face avant tournée vers elle)
	local halfHeight = math.tan(math.rad(camera.FieldOfView) / 2) * BACKDROP_DISTANCE
	local aspect = if viewport.Y > 0 then viewport.X / viewport.Y else ASPECT_REF
	part.Size = Vector3.new(2 * halfHeight * aspect, 2 * halfHeight, 0.05)
	part.CFrame = view * CFrame.new(0, 0, -BACKDROP_DISTANCE) * CFrame.Angles(0, math.pi, 0)
	surface.CanvasSize = Vector2.new(math.max(1, math.round(viewport.X)), math.max(1, math.round(viewport.Y)))
end

-- Cette méthode permet de construire la scène une seule fois (copie de la map, personnage, arme, plaque du décor)
-- lorsque le menu s'ouvre pour la première fois ; la construction attend la map jouée.
local function build()
	if not game:IsLoaded() then
		game.Loaded:Wait()
	end
	local map = MapSelection.waitForActive(MAP_WAIT)
	local shot = map and shotFor(map)
	if not (map and shot) then
		return
	end
	local side = shot.facing:Cross(Vector3.yAxis).Unit * shot.shift
	local up = Vector3.yAxis
	local eye = shot.feet + shot.facing * shot.distance + up * shot.eyeHeight + side
	local target = shot.feet + up * shot.lookHeight + side
	focusDistance = (target - eye).Magnitude
	facing = shot.facing

	local folder = Instance.new("Folder")
	folder.Name = "MenuStage"
	local copy = Instance.new("Folder")
	copy.Name = "Map"
	MapCopy.copy(
		map,
		{ { eye = eye, forward = CFrame.lookAt(eye, target).LookVector } },
		{ tanHalf = COPY_TAN_HALF, distance = COPY_DISTANCE, near = COPY_NEAR },
		OFFSET,
		copy
	)
	copy.Parent = folder
	folder.Parent = workspace
	stage = folder
	mapCopy = copy

	baseCFrame = CFrame.lookAt(eye, target) + OFFSET
	mapGround = MapCopy.groundUnder(shot.feet + OFFSET, copy)
	main = buildFigure(mapGround, folder, "MenuCharacter", shownOutfit())
	buildKeyLight(folder)
	buildBackdrop(folder)
end

-- Cette méthode permet de mettre la scène dans son mode (copie de la map ou plaque du décor, personnages à leur place,
-- flou du fond) lorsque le mode change ou que la scène vient d'être construite.
local function applyMode()
	if not stage then
		return
	end
	local backdropMode = mode == "backdrop"
	if mapCopy then
		mapCopy.Parent = if backdropMode then nil else stage
	end
	if backdrop then
		backdrop.Parent = if backdropMode then stage else nil
	end
	for _, entry in party do
		entry.figure.model.Parent = if backdropMode then stage else nil
	end
	if blur then
		blur.Enabled = not paused and not backdropMode
	end
	framedKey = ""
	if not backdropMode and main then
		-- Copie de la map : le personnage reprend sa place au sol, au centre de l'image
		local root = main.model:FindFirstChild("HumanoidRootPart")
		local humanoid = main.model:FindFirstChildOfClass("Humanoid")
		if root and root:IsA("BasePart") and humanoid then
			local center = mapGround + Vector3.new(0, humanoid.HipHeight + root.Size.Y / 2, 0)
			main.model:PivotTo(CFrame.lookAt(center, center + facing))
		end
		placeKeyLight()
	end
end

-- Cette méthode permet de placer la caméra (mode map : léger suivi du curseur, FOV adapté au format ; mode backdrop :
-- fixe, FOV du bloc) et de faire respirer les personnages lorsqu'une image est rendue.
local function update(dt: number)
	if paused then
		return
	end
	-- Démonstration d'un effet de tir (#575, onglet EFFET) : elle tient la caméra, sans le flou de l'accueil
	local staged = EffectStage.isShowing()
	if blur then
		blur.Enabled = not staged and mode == "map"
	end
	if staged then
		return
	end
	local camera = workspace.CurrentCamera
	local viewport = camera.ViewportSize
	camera.CameraType = Enum.CameraType.Scriptable
	if mode == "backdrop" then
		local frame = layout
		local fov = VERTICAL_FOV
		camera.CFrame = baseCFrame
		if frame and viewport.Y > 0 then
			camera.FieldOfView = Rules.blockFov(VERTICAL_FOV, viewport.Y, frame.scale)
		end
		frameBackdrop(camera, fov)
	else
		local mouse = UserInputService:GetMouseLocation()
		aimX = Rules.damp(aimX, (mouse.X / viewport.X - 0.5) * 2, dt, 4)
		aimY = Rules.damp(aimY, (mouse.Y / viewport.Y - 0.5) * 2, dt, 4)
		local angles = Rules.aimAngles(aimX, aimY)
		camera.CFrame = baseCFrame * CFrame.Angles(math.rad(angles.camPitch), math.rad(angles.camYaw), 0)
		if viewport.Y > 0 then
			camera.FieldOfView = Rules.fitFov(VERTICAL_FOV, ASPECT_REF, viewport.X / viewport.Y)
		end
	end
	clock += dt
	if main then
		applyPose(main)
	end
	if mode == "backdrop" then
		for _, entry in party do
			applyPose(entry.figure)
		end
	end
end

-- Cette méthode permet de choisir le mode de la scène (« backdrop » : Jouer et Inventaire, plaque du décor derrière le
-- personnage ; « map » : copie de la map des écrans pas encore refaits) lorsque le menu change de page.
function MenuScene.setMode(newMode: Mode)
	if newMode == mode then
		return
	end
	mode = newMode
	applyMode()
end

-- Cette méthode permet de donner à la scène le placement du bloc des menus refaits (UIKitRules.menuLayout) lorsque la
-- fenêtre change : Jouer cadre ses personnages dans ce bloc.
function MenuScene.setLayout(newLayout: Rules.BlockLayout)
	layout = { scale = newLayout.scale, x = newLayout.x, y = newLayout.y }
	framedKey = ""
end

-- Cette méthode permet de teinter l'image de la plaque du décor comme le décor d'interface (MenuDecor.onTint) lorsque
-- la teinte change ; `instant` sans transition (Motion.Tint sinon).
function MenuScene.setBackdropTint(color: Color3, instant: boolean)
	tint = color
	local image = backdropImage
	if not image then
		return
	end
	if instant then
		image.ImageColor3 = color
	else
		TweenService:Create(image, UITheme.Motion.Tint, { ImageColor3 = color }):Play()
	end
end

-- Cette méthode permet de lire le sniper équipé d'un autre joueur (attributs informatifs `OwnedItems` et
-- `EquippedItems`, répliqués à tous les clients) lorsqu'il apparaît derrière le personnage sur Jouer.
function MenuScene.sniperOf(player: Player): (string?, string?)
	local owned = InventoryRules.decode(player:GetAttribute(InventoryRules.ATTRIBUTE))
	local equipped = InventoryRules.decodeEquipped(player:GetAttribute(InventoryRules.EQUIPPED_ATTRIBUTE), owned)
	local loadout = equipped[InventoryRules.SLOTS[1]]
	local item = loadout and InventoryRules.item(loadout.weapon)
	return item and item.tool, loadout and loadout.skin
end

-- Cette méthode permet de construire ou retirer les membres du groupe montrés derrière le personnage lorsque la liste
-- demandée change ou que la scène vient d'être construite.
local function syncParty()
	local folder = stage
	if not folder then
		return
	end
	local keep: { [number]: boolean } = {}
	for index, wanted in partyWanted do
		if index > Rules.LOBBY_FRAME.PartyMax then
			break
		end
		keep[wanted.id] = true
		local signature = string.format("%s:%s", tostring(wanted.tool), tostring(wanted.skin))
		local entry = party[wanted.id]
		if entry and entry.signature ~= signature then
			entry.figure.model:Destroy()
			party[wanted.id] = nil
			entry = nil
		end
		if not entry then
			local figure = buildFigure(mapGround, folder, "PartyMember", nil)
			if figure then
				local weapon = wanted.tool and weaponOfTool(wanted.tool)
				if weapon then
					arm(figure, weapon, wanted.skin)
				end
				figure.model.Parent = if mode == "backdrop" then folder else nil
				party[wanted.id] = { figure = figure, signature = signature }
			end
		end
	end
	for id, entry in party do
		if not keep[id] then
			entry.figure.model:Destroy()
			party[id] = nil
		end
	end
	framedKey = ""
end

-- Cette méthode permet de montrer derrière le personnage, sur Jouer, les membres du groupe présents dans le lobby (au
-- plus LOBBY_FRAME.PartyMax, dans l'ordre donné), chacun avec son sniper équipé, lorsque le groupe change ; liste vide
-- en quittant Jouer.
function MenuScene.setParty(list: { PartyFigure })
	partyWanted = list
	syncParty()
end

-- Cette méthode permet de laisser la caméra à une autre scène du menu (salle du shop, #347 : plus de caméra ni de flou
-- de l'accueil) lorsque le shop s'ouvre, puis de la reprendre lorsqu'il se ferme.
function MenuScene.setPaused(value: boolean)
	paused = value
	if blur then
		blur.Enabled = not value and mode == "map"
	end
end

-- Cette méthode permet de lire le skin équipé (#268) de l'arme `key` lorsque la scène la montre sans skin imposé.
local function equippedSkin(key: string): string?
	for _, weapon in listWeapons() do
		if weapon.key == key then
			return InventoryRules.skinOfTool(LocalInventory.equipped(), weapon.tool)
		end
	end
	return nil
end

-- Cette méthode permet de montrer l'arme `key` habillée du skin `skinId` (nil : d'origine) lorsque l'arme ou le skin
-- montré change ; sans effet si l'arme n'est pas possédée ou si rien ne change.
local function show(key: string, skinId: string?)
	if key == current and skinId == currentSkin then
		return
	end
	local known = false
	for _, weapon in listWeapons() do
		known = known or weapon.key == key
	end
	if not known then
		return
	end
	local changed = key ~= current
	current = key
	currentSkin = skinId
	holdWeapon(key, skinId)
	if changed and weaponChanged then
		weaponChanged(key)
	end
end

-- Cette méthode permet de changer l'arme tenue (clé de WeaponConfig), avec son skin équipé, lorsque l'accueil montre une
-- autre arme.
function MenuScene.setWeapon(key: string)
	show(key, equippedSkin(key))
end

-- Cette méthode permet de mettre dans les mains du personnage l'arme dont le Tool porte ce nom, habillée du skin montré
-- (nil : d'origine), lorsque l'Inventaire (#772) montre le sniper équipé ; sans effet si elle n'est pas possédée.
function MenuScene.holdTool(toolName: string, skinId: string?)
	for _, weapon in listWeapons() do
		if weapon.tool == toolName then
			show(weapon.key, skinId)
			return
		end
	end
end

-- Cette méthode permet de lire l'arme tenue (clé de WeaponConfig) lorsque l'interface affiche sa fiche.
function MenuScene.getWeapon(): string
	if not current then
		local first = listWeapons()[1]
		current = if first then first.key else ""
	end
	return current :: string
end

-- Cette méthode permet de lire les armes possédées du menu (clés de WeaponConfig) lorsque la fiche rapporte ses stats
-- à la meilleure d'entre elles.
function MenuScene.getWeapons(): { string }
	local keys = {}
	for _, weapon in listWeapons() do
		table.insert(keys, weapon.key)
	end
	return keys
end

-- Cette méthode permet d'enregistrer le rappel appelé à chaque changement d'arme lorsque la fiche doit suivre la scène.
function MenuScene.onWeaponChanged(callback: (string) -> ())
	weaponChanged = callback
end

-- Cette méthode permet de faire porter au personnage de l'accueil une tenue (#521, nil : d'origine) lorsque l'écran
-- d'équipement la montre (survol, sélection) ; `MenuScene.endOutfitPreview` revient à la tenue équipée.
function MenuScene.previewOutfit(outfitId: string?)
	previewing = true
	previewed = outfitId
	if main then
		CharacterAppearance.dress(main.model, outfitId)
	end
end

-- Cette méthode permet de rhabiller le personnage de l'accueil de la tenue équipée (#521) lorsque l'aperçu se termine.
function MenuScene.endOutfitPreview()
	previewing = false
	previewed = nil
	if main then
		CharacterAppearance.dress(main.model, shownOutfit())
	end
end

-- Cette méthode permet de suivre l'inventaire lorsqu'il change (#267, chargement ou debug Studio) : liste refaite, arme
-- tenue remplacée par la première possédée si elle ne l'est plus, fiche remise à jour (rang et nombre d'armes), tenue
-- équipée remise (#521) hors aperçu.
local function onInventoryChanged()
	weapons = nil
	if main then
		CharacterAppearance.dress(main.model, shownOutfit())
	end
	if current == nil then
		return -- rien d'affiché encore : la liste sera lue à la première demande
	end
	local list = listWeapons()
	local kept = false
	for _, weapon in list do
		kept = kept or weapon.key == current
	end
	if not kept then
		local first = list[1]
		current = if first then first.key else ""
		currentSkin = if first then equippedSkin(first.key) else nil
		if first then
			holdWeapon(first.key, currentSkin)
		end
	end
	if weaponChanged then
		weaponChanged(current :: string)
	end
end
LocalInventory.onChanged(onInventoryChanged)

-- Cette méthode permet de lancer la scène (construction au premier appel, flou du fond, caméra, boucle) lorsque le
-- menu s'affiche.
function MenuScene.start()
	if running then
		return
	end
	running = true
	if not stage and not building then
		building = true
		build()
		building = false
		if main then
			local key = MenuScene.getWeapon()
			currentSkin = equippedSkin(key)
			holdWeapon(key, currentSkin)
		end
		syncParty()
	end
	if not running or not stage then -- menu refermé pendant la construction, ou map introuvable
		return
	end
	stage.Parent = workspace
	if not preloaded then
		-- Chargé sous l'écran du lancement (#480) : la scène (personnage, copie de la map, image du décor) n'apparaît pas
		-- texture par texture
		local targets: { Instance } = { stage }
		if mapCopy then
			table.insert(targets, mapCopy)
		end
		task.spawn(function()
			pcall(ContentProvider.PreloadAsync, ContentProvider, targets)
			preloaded = true
		end)
	end
	local effect = Instance.new("DepthOfFieldEffect")
	effect.Name = "MenuBlur"
	effect.FocusDistance = focusDistance
	effect.InFocusRadius = FOCUS_RADIUS
	effect.FarIntensity = FAR_BLUR
	effect.NearIntensity = 0
	effect.Parent = workspace.CurrentCamera
	blur = effect
	applyMode()
	connection = RunService.RenderStepped:Connect(PerfMarkers.wrap("menu 3D", update))
end

-- Cette méthode permet de savoir si la scène tourne lorsqu'un autre système prend l'écran (rejeu de partie, #582).
function MenuScene.isRunning(): boolean
	return running
end

-- Cette méthode permet de savoir si la scène est construite et ses textures chargées lorsque l'écran de chargement du
-- lancement (#480) décide de se lever.
function MenuScene.isReady(): boolean
	return stage ~= nil and preloaded
end

-- Cette méthode permet d'arrêter la scène et de rendre le FOV du jeu (CameraConfig.DEFAULT_FOV) lorsque le menu se
-- ferme ; la scène est gardée hors du workspace pour le prochain retour au menu.
function MenuScene.stop()
	if not running then
		return
	end
	running = false
	if connection then
		connection:Disconnect()
		connection = nil
	end
	if blur then
		blur:Destroy()
		blur = nil
	end
	if stage then
		stage.Parent = nil
	end
	-- Pas de FOV capturé à l'ouverture (#352) : au premier menu, la caméra n'a pas encore été prise par FPSCamera et vaut
	-- 70 (défaut Roblox). Quand le personnage arrive complet, FPSCamera.init (DEFAULT_FOV) tourne avant cet arrêt, qui
	-- remettait alors 70. La lunette est déjà remise à zéro en quittant la partie (GameStateController.applyGameHud).
	workspace.CurrentCamera.FieldOfView = CameraConfig.DEFAULT_FOV
end

return MenuScene
