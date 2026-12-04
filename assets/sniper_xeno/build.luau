--!nolint
-- Viewmodel de test du sniper légendaire « créature » (#658) : XenoTestRig, le modèle de build_xeno.py tenu par les bras
-- fins (tools/anim/ThinArms.luau). Banc d'essai : pas de Tool, absent du catalogue, jamais donné aux joueurs.
--
-- Usage, depuis la racine du worktree (Studio non connecté à ce serveur Rojo : le .rbxm est réécrit) :
--   lune run assets/sniper_xeno/build.luau           (--check : contrôle des poses seul, rien n'est écrit)
-- Lit assets/sniper_xeno/contract.json (repères, prises, poses de l'arme). Écrit toujours poses.json (pour chaque pose :
-- CFrame de l'arme et de chaque pièce dans l'espace caméra, Transform de chaque Motor6D), lu par build_xeno.py pour
-- modeler la gaine et la queue autour du vrai avant-bras. Si parts.json (écrit par build_xeno.py) et mesh_ids.json
-- (meshes publiés) existent, écrit aussi assets/rbx/ViewModels/XenoTestRig.rbxm et rig.json.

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

local DIR = "assets/sniper_xeno/"
local OUT_RBXM = "assets/rbx/ViewModels/XenoTestRig.rbxm"

-- Pose de construction : Transform identité. Le modèle (gaine, queue autour de l'avant-bras) est fait pour elle.
local BUILD_POSE = "Epaule"

-- Aspect de chaque matière (champ `look` de parts.json) : couleur, matériau, réflexion, transparence.
-- stylua: ignore
local LOOKS = {
	Carapace = { Color3.fromRGB(14, 14, 17),    "SmoothPlastic", 0.18, 0 },
	Bone     = { Color3.fromRGB(150, 136, 108), "SmoothPlastic", 0.05, 0 },
	Metal    = { Color3.fromRGB(46, 48, 52),    "Metal",         0.1,  0 },
	Gum      = { Color3.fromRGB(62, 22, 26),    "SmoothPlastic", 0.1,  0 },
	Glow     = { Color3.fromRGB(96, 255, 110),  "Neon",          0,    0 },
	Eye      = { Color3.fromRGB(150, 255, 120), "Neon",          0,    0 },
	Membrane = { Color3.fromRGB(28, 34, 30),    "SmoothPlastic", 0.2,  0.15 },
	Drool    = { Color3.fromRGB(170, 235, 150), "Glass",         0.1,  0.35 },
}

local contract = serde.decode("json", fs.readFile(DIR .. "contract.json"))

-- Cette méthode permet de lire un triplet JSON en Vector3 lorsqu'on charge le contrat ou les pièces.
local function vec(t)
	return Vector3.new(t[1], t[2], t[3])
end

local GRIP_RIGHT = vec(contract.grip_right)
local GRIP_LEFT = vec(contract.grip_left)

-- Cette méthode permet de poser l'arme (centre du corps en `position`, espace caméra) gueule dirigée vers le réticule.
-- Pas de CFrame.lookAt : celui de Lune 0.9 rend un LookVector opposé à la cible.
local function aimed(position)
	local look = (Vector3.new(0, 0, -contract.aim_distance) - position).Unit
	local right = look:Cross(Vector3.yAxis).Unit
	return CFrame.fromMatrix(position, right, right:Cross(look), -look)
end

local POSE_NAMES = { "Epaule", "Repos" }
local POSES = {}
for _, name in POSE_NAMES do
	table.insert(POSES, { name = name, gun = aimed(vec(contract.poses[name])) })
end

-- Cette méthode permet d'écrire une CFrame en 12 nombres (format des rig.json et de studio_render).
local function components(cf)
	return { cf:GetComponents() }
end

-- Contrôle des poses avant toute écriture
local report, failed, solved = {}, false, {}
for _, pose in POSES do
	local arms = { ThinArms.solve("Right", pose.gun * GRIP_RIGHT), ThinArms.solve("Left", pose.gun * GRIP_LEFT) }
	solved[pose.name] = arms
	for _, arm in arms do
		local width = ThinArms.apparentWidth(arm)
		local wu, wv, wristVisible = ThinArms.project(arm.wrist)
		-- direction de l'avant-bras (poignet → coude) dans le repère de l'arme : la gaine et la queue la suivent
		local dir = pose.gun:VectorToObjectSpace(arm.lower.UpVector)
		table.insert(
			report,
			string.format(
				"%-6s %-5s allonge=%.2f poignet=%s largeur=%s avant-bras(arme)=(%.3f, %.3f, %.3f)",
				pose.name,
				arm.side,
				arm.reach,
				if wristVisible then string.format("(%.2f, %.2f)", wu, wv) else "hors écran",
				if width then string.format("%.3f", width) else "-",
				dir.X,
				dir.Y,
				dir.Z
			)
		)
		for _, d in ThinArms.check(arm) do
			table.insert(report, "  DEFAUT " .. pose.name .. " : " .. d)
			failed = true
		end
	end
end
-- écart d'angle de l'avant-bras droit entre les poses, dans le repère de l'arme (la gaine est rigide)
local function forearmIn(poseName)
	for _, pose in POSES do
		if pose.name == poseName then
			return pose.gun:VectorToObjectSpace(solved[poseName][1].lower.UpVector)
		end
	end
end
local spread = math.deg(math.acos(math.clamp(forearmIn("Epaule"):Dot(forearmIn("Repos")), -1, 1)))
table.insert(report, string.format("avant-bras droit dans l'arme : %.1f° entre Epaule et Repos", spread))
print(table.concat(report, "\n"))
if failed then
	print("échec : poses à corriger, rien n'est écrit")
	process.exit(1)
end
if table.find(process.args, "--check") then
	process.exit(0)
end

-- poses.json : arme et bras de chaque pose (espace caméra)
local posesOut = {}
for _, pose in POSES do
	local parts = { Joint = components(pose.gun) }
	for _, arm in solved[pose.name] do
		parts[arm.side .. "UpperArm"] = components(arm.upper)
		parts[arm.side .. "LowerArm"] = components(arm.lower)
		parts[arm.side .. "Hand"] = components(arm.hand)
		parts[arm.side .. "Shoulder"] = components(CFrame.new(arm.shoulder))
		parts[arm.side .. "Elbow"] = components(CFrame.new(arm.elbow))
		parts[arm.side .. "Wrist"] = components(CFrame.new(arm.wrist))
	end
	posesOut[pose.name] = { parts = parts, buildPose = pose.name == BUILD_POSE }
end

local partsPath, idsPath = DIR .. "parts.json", DIR .. "mesh_ids.json"
if not (fs.isFile(partsPath) and fs.isFile(idsPath)) then
	fs.writeFile(DIR .. "poses.json", serde.encode("json", posesOut, true))
	print("écrit : " .. DIR .. "poses.json (parts.json ou mesh_ids.json absent : pas de viewmodel)")
	process.exit(0)
end

local partsSpec = serde.decode("json", fs.readFile(partsPath))
local meshIds = serde.decode("json", fs.readFile(idsPath))

-- Cette méthode permet de créer une pièce invisible du rig (racine, caméra, articulation de l'arme, repère).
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
	part.Massless = true
	part.Parent = parent
	return part
end

-- Cette méthode permet de créer une MeshPart du modèle lorsque son mesh publié (id, taille native) est connu.
local function meshPart(spec, cf, parent)
	local mesh = meshIds[spec.name]
	assert(mesh, "mesh_ids.json : pas d'id pour " .. spec.name .. " (republier, cf. docs/assets.md)")
	local look = assert(LOOKS[spec.look], "aspect inconnu : " .. tostring(spec.look))
	local part = Instance.new("MeshPart")
	part.Name = spec.name
	part.MeshId = mesh.id
	part.InitialSize = vec(mesh.size)
	part.Size = vec(spec.size)
	part.CFrame = cf
	part.Color = look[1]
	part.Material = Enum.Material[look[2]]
	part.Reflectance = look[3]
	part.Transparency = look[4]
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Massless = true
	part.Parent = parent
	return part
end

local buildPose
for _, pose in POSES do
	if pose.name == BUILD_POSE then
		buildPose = pose
	end
end
local gun = buildPose.gun
local arms = solved[BUILD_POSE]

local model = Instance.new("Model")
model.Name = "XenoTestRig"
local root = hiddenPart("HumanoidRootPart", CFrame.identity, model)
root.Anchored = true
local fake = hiddenPart("FakeCamera", CFrame.identity, model)
model.PrimaryPart = fake
local humanoid = Instance.new("Humanoid")
humanoid.Parent = model
Instance.new("Animator").Parent = humanoid
local animations = Instance.new("Folder")
animations.Name = "Animations"
animations.Parent = model
ThinArms.motor("FakeCamera", root, fake, CFrame.identity)

local joint = hiddenPart("Joint", gun, model)
ThinArms.motor("Joint", fake, joint, gun)
local handle = hiddenPart("Handle", gun, model)
ThinArms.motor("Handle", joint, handle, gun)
ThinArms.build(model, fake, CFrame.identity, arms)

-- Pièces du modèle : boîte centrée sur le mesh (pas de rotation, le FBX est dans le repère de l'arme), reliées à leur
-- parent (Handle, autre pièce ou avant-bras droit) par un Motor6D dont le repère est le pivot de la pièce.
local byName = { Handle = handle, RightLowerArm = model.RightArm.RightLowerArm }
for _, spec in partsSpec.parts do
	byName[spec.name] = meshPart(spec, gun * CFrame.new(vec(spec.center)), model)
end
for _, spec in partsSpec.parts do
	local part0 = assert(byName[spec.parent], spec.name .. " : parent inconnu " .. tostring(spec.parent))
	ThinArms.motor(spec.name, part0, byName[spec.name], gun * CFrame.new(vec(spec.pivot)))
end

-- Repères du contrat : Attachments sur la Handle (ShootPart à la gueule comme Barrel.ShootPart, œil de visée, prises)
for name, key in { ShootPart = "muzzle", SightEye = "sight_eye", GripLeft = "grip_left", GripRight = "grip_right" } do
	local att = Instance.new("Attachment")
	att.Name = name
	att.Position = vec(contract[key])
	att.Parent = handle
end

local motors = {}
for _, d in model:GetDescendants() do
	if d:IsA("Motor6D") then
		motors[d.Name] = d
	end
end

-- Transform de chaque Motor6D par pose : arme et bras posés, pièces du modèle à leur place relative à leur parent
for _, pose in POSES do
	local cfs = { FakeCamera = CFrame.identity, HumanoidRootPart = CFrame.identity, Joint = pose.gun, Handle = pose.gun }
	for _, arm in solved[pose.name] do
		cfs[arm.side .. "UpperArm"] = arm.upper
		cfs[arm.side .. "LowerArm"] = arm.lower
		cfs[arm.side .. "Hand"] = arm.hand
	end
	for _, spec in partsSpec.parts do
		local parentNow, parentBuild = cfs[spec.parent], byName[spec.parent].CFrame
		cfs[spec.name] = parentNow * parentBuild:Inverse() * byName[spec.name].CFrame
	end
	local transforms = {}
	for name, m in motors do
		transforms[name] = components(ThinArms.transform(m, cfs[m.Part0.Name], cfs[m.Part1.Name]))
	end
	posesOut[pose.name].transforms = transforms
	if pose.name == BUILD_POSE then
		for name, values in transforms do
			for i, v in { CFrame.identity:GetComponents() } do
				if math.abs(values[i] - v) > 1e-4 then
					error("Transform non nulle dans la pose de construction : " .. name)
				end
			end
		end
	end
end

local rigOut = { source = "ReplicatedStorage.ViewModels.XenoTestRig", scale = 1, motors = {}, parts = {} }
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
fs.writeFile(DIR .. "rig.json", serde.encode("json", rigOut, true))
fs.writeFile(DIR .. "poses.json", serde.encode("json", posesOut, true))
print("écrit : " .. OUT_RBXM .. ", " .. DIR .. "rig.json, " .. DIR .. "poses.json")
