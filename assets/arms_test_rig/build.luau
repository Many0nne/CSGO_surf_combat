--!nolint
-- Viewmodel de test des bras fins (#664) : ArmsTestRig, un fusil à lunette provisoire en blocs tenu par le rig de
-- tools/anim/ThinArms.luau. Jamais donné aux joueurs : pas de Tool, absent du catalogue. Il sert de patron au futur
-- sniper (#658) et de banc d'essai du rig.
--
-- Usage, depuis la racine du worktree (Studio non connecté à ce serveur Rojo : le .rbxm est réécrit) :
--   lune run assets/arms_test_rig/build.luau           (--check : contrôle des poses seul, rien n'est écrit)
-- Écrit assets/rbx/ViewModels/ArmsTestRig.rbxm, assets/arms_test_rig/rig.json (C0/C1, format des rig.json d'arme) et
-- assets/arms_test_rig/poses.json (pour chaque pose : CFrame de chaque pièce dans l'espace caméra, au format de
-- tools/anim/studio_render.luau, et Transform de chaque Motor6D). Échoue si une pose tend un bras ou montre le coude.

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local ThinArms = require("../../tools/anim/ThinArms")

local CFrame = roblox.CFrame
local Color3 = roblox.Color3
local Enum = roblox.Enum
local Instance = roblox.Instance
local Vector3 = roblox.Vector3

local OUT_RBXM = "assets/rbx/ViewModels/ArmsTestRig.rbxm"
local OUT_RIG = "assets/arms_test_rig/rig.json"
local OUT_POSES = "assets/arms_test_rig/poses.json"

local GUN_COLOR = Color3.fromRGB(62, 64, 68)
local SCOPE_COLOR = Color3.fromRGB(32, 33, 36)

-- Fusil provisoire, dans le repère de l'arme (origine au centre du boîtier, -Z vers la bouche du canon) : nom, taille,
-- position, forme, couleur. Le boîtier est la Handle.
-- stylua: ignore
local GUN = {
	{ "Handle",      Vector3.new(0.2, 0.28, 1.4),  Vector3.new(0, 0, 0),        "Block",    GUN_COLOR },
	{ "Barrel",      Vector3.new(2.4, 0.1, 0.1),   Vector3.new(0, 0.04, -1.9),  "Cylinder", GUN_COLOR },
	{ "Forend",      Vector3.new(0.2, 0.2, 1.1),   Vector3.new(0, -0.06, -1.25), "Block",   GUN_COLOR },
	{ "Stock",       Vector3.new(0.16, 0.42, 1.2), Vector3.new(0, -0.14, 1.25), "Block",    GUN_COLOR },
	{ "Grip",        Vector3.new(0.15, 0.36, 0.18), Vector3.new(0, -0.3, 0.42), "Block",    GUN_COLOR },
	{ "Scope",       Vector3.new(1.5, 0.24, 0.24), Vector3.new(0, 0.32, -0.1),  "Cylinder", SCOPE_COLOR },
	{ "ScopeMountA", Vector3.new(0.08, 0.16, 0.12), Vector3.new(0, 0.18, -0.5), "Block",    SCOPE_COLOR },
	{ "ScopeMountB", Vector3.new(0.08, 0.16, 0.12), Vector3.new(0, 0.18, 0.3),  "Block",    SCOPE_COLOR },
}
-- Prises, dans le repère de l'arme : point de contact sous l'arme (boîtier au-dessus de la poignée pour la droite,
-- garde-main pour la gauche). La pièce Hand, invisible, y est centrée : l'avant-bras s'arrête juste dessous.
local GRIP_RIGHT = Vector3.new(0, -0.14, 0.44)
local GRIP_LEFT = Vector3.new(0, -0.16, -1.35)

-- Point visé : le canon converge vers le centre de l'écran (réticule), à cette distance devant la caméra
local AIM_DISTANCE = 40

-- Cette méthode permet de poser l'arme (centre du boîtier en `position`, espace caméra) canon dirigé vers le réticule.
-- Pas de CFrame.lookAt : celui de Lune 0.9 rend un LookVector opposé à la cible.
local function aimed(position)
	local look = (Vector3.new(0, 0, -AIM_DISTANCE) - position).Unit
	local right = look:Cross(Vector3.yAxis).Unit
	return CFrame.fromMatrix(position, right, right:Cross(look), -look)
end

-- Poses de l'arme dans l'espace caméra. « Repos » est la pose du rig (Transform identité) ; « Epaule » relève le fusil
-- et le rapproche du centre, comme un fusil à lunette qu'on épaule, mains aux mêmes prises.
local POSES = {
	{ name = "Repos", gun = aimed(Vector3.new(1.2, -0.95, -1.9)) },
	{ name = "Epaule", gun = aimed(Vector3.new(0.8, -0.7, -2.2)) },
}

-- Cette méthode permet de résoudre les deux bras d'une pose lorsque la CFrame de l'arme (espace caméra) est donnée.
local function solvePose(gun)
	return {
		ThinArms.solve("Right", gun * GRIP_RIGHT),
		ThinArms.solve("Left", gun * GRIP_LEFT),
	}
end

-- Cette méthode permet d'écrire une CFrame en 12 nombres (format des rig.json et de studio_render).
local function components(cf)
	return { cf:GetComponents() }
end

-- Cette méthode permet de créer une pièce de l'arme provisoire lorsqu'on construit le viewmodel.
local function gunPart(spec, gunCFrame, parent)
	local name, size, offset, shape, color = table.unpack(spec)
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Shape = Enum.PartType[shape]
	-- un cylindre Roblox est allongé suivant X : on le couche le long du canon (-Z)
	local turn = if shape == "Cylinder" then CFrame.Angles(0, math.rad(90), 0) else CFrame.identity
	part.CFrame = gunCFrame * CFrame.new(offset) * turn
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Massless = true
	part.Parent = parent
	return part
end

-- Cette méthode permet de créer une pièce invisible du rig (racine, caméra, articulation de l'arme).
local function hiddenPart(name, cf, parent)
	local part = Instance.new("Part")
	part.Name = name
	part.Size = Vector3.new(0.2, 0.2, 0.2)
	part.CFrame = cf
	part.Transparency = 1
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Parent = parent
	return part
end

-- Contrôle des poses avant toute construction
local report = {}
local failed = false
local solved = {}
for _, pose in POSES do
	local arms = solvePose(pose.gun)
	solved[pose.name] = arms
	for _, arm in arms do
		local defects = ThinArms.check(arm)
		local width, mu, mv = ThinArms.apparentWidth(arm)
		local wu, wv, wristVisible = ThinArms.project(arm.wrist)
		table.insert(
			report,
			string.format(
				"%-6s %-5s allonge=%.2f poignet=%s largeur=%s",
				pose.name,
				arm.side,
				arm.reach,
				if wristVisible then string.format("(%.2f, %.2f)", wu, wv) else "hors écran",
				if width then string.format("%.3f (coupe en %.2f, %.2f)", width, mu, mv) else "-"
			)
		)
		for _, d in defects do
			table.insert(report, "  DEFAUT " .. pose.name .. " : " .. d)
			failed = true
		end
	end
end
print(table.concat(report, "\n"))
if failed then
	print("échec : poses à corriger, rien n'est écrit")
	process.exit(1)
end
if table.find(process.args, "--check") then
	process.exit(0)
end

-- Construction dans la pose de repos (la caméra du modèle est à l'origine)
local origin = CFrame.identity
local rest = POSES[1]
local model = Instance.new("Model")
model.Name = "ArmsTestRig"

local root = hiddenPart("HumanoidRootPart", origin, model)
root.Anchored = true
local fake = hiddenPart("FakeCamera", origin, model)
model.PrimaryPart = fake
local humanoid = Instance.new("Humanoid")
humanoid.Parent = model
Instance.new("Animator").Parent = humanoid
local animations = Instance.new("Folder")
animations.Name = "Animations"
animations.Parent = model
ThinArms.motor("FakeCamera", root, fake, origin)

local joint = hiddenPart("Joint", origin * rest.gun, model)
ThinArms.motor("Joint", fake, joint, joint.CFrame)
local handle
for _, spec in GUN do
	local part = gunPart(spec, origin * rest.gun, model)
	if spec[1] == "Handle" then
		handle = part
		ThinArms.motor("Handle", joint, part, joint.CFrame)
	end
end
for _, spec in GUN do
	if spec[1] ~= "Handle" then
		local part = model:FindFirstChild(spec[1])
		ThinArms.motor(spec[1], handle, part, part.CFrame)
	end
end
ThinArms.build(model, fake, origin, solved[rest.name])

-- Motor6D par nom, et repère de chaque pièce dans l'espace caméra pour une pose donnée
local motors = {}
for _, d in model:GetDescendants() do
	if d:IsA("Motor6D") then
		motors[d.Name] = d
	end
end

-- Cette méthode permet de calculer la CFrame (espace caméra) de chaque pièce d'une pose, à partir de l'arme et des
-- bras résolus : les pièces de l'arme gardent leur place relative à la Handle.
local function posedParts(pose)
	local parts = { FakeCamera = CFrame.identity, HumanoidRootPart = CFrame.identity, Joint = pose.gun }
	for _, spec in GUN do
		local part = model:FindFirstChild(spec[1])
		parts[spec[1]] = pose.gun * (origin * rest.gun):Inverse() * part.CFrame
	end
	for _, arm in solved[pose.name] do
		parts[arm.side .. "UpperArm"] = arm.upper
		parts[arm.side .. "LowerArm"] = arm.lower
		parts[arm.side .. "Hand"] = arm.hand
	end
	return parts
end

local posesOut = {}
for _, pose in POSES do
	local parts = posedParts(pose)
	local partsOut, transforms = {}, {}
	for name, cf in parts do
		if name ~= "HumanoidRootPart" and name ~= "FakeCamera" and name ~= "Joint" then
			partsOut[name] = components(cf)
		end
	end
	for name, m in motors do
		local t = ThinArms.transform(m, parts[m.Part0.Name], parts[m.Part1.Name])
		transforms[name] = components(t)
	end
	posesOut[pose.name] = { parts = partsOut, transforms = transforms }
end

-- Contrôle : la pose de repos ne doit demander aucune Transform
for name, values in posesOut[rest.name].transforms do
	for i, v in { CFrame.identity:GetComponents() } do
		if math.abs(values[i] - v) > 1e-4 then
			error("Transform non nulle au repos : " .. name)
		end
	end
end

local rigOut = { source = "ReplicatedStorage.ViewModels.ArmsTestRig", scale = 1, motors = {}, parts = {} }
for name, m in motors do
	table.insert(rigOut.motors, {
		name = name,
		c0 = components(m.C0),
		c1 = components(m.C1),
		p0 = m.Part0.Name,
		p1 = m.Part1.Name,
	})
end
table.sort(rigOut.motors, function(a, b)
	return a.name < b.name
end)
for _, d in model:GetDescendants() do
	if d:IsA("BasePart") then
		rigOut.parts[d.Name] = { d.Size.X, d.Size.Y, d.Size.Z }
	end
end

fs.writeFile(OUT_RBXM, roblox.serializeModel({ model }))
fs.writeFile(OUT_RIG, serde.encode("json", rigOut, true))
fs.writeFile(OUT_POSES, serde.encode("json", posesOut, true))
print("écrit : " .. OUT_RBXM .. ", " .. OUT_RIG .. ", " .. OUT_POSES)
