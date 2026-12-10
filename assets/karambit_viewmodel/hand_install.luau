-- hand_install.luau
-- Installe la main gantée dans le viewmodel du Karambit (#695, S4) : pièces de la main (MeshParts publiées) dans le
-- modèle RightArm, avant-bras raccourci de la coupe de la manchette, bras reposé dans l'axe de l'avant-bras, Motor6D de
-- la main (couteau porté par la première phalange de l'index), et animations publiées dans le dossier Animations.
-- Usage (Studio déconnecté de ce serveur Rojo pendant l'écriture) :
--   rojo build <projet ne contenant que assets/rbx/ViewModels/Karambit.rbxm> -o <ancien>.rbxmx
--   lune run assets/karambit_viewmodel/hand_install.luau <ancien>.rbxmx assets/karambit_viewmodel/rig_main.json \
--     <ids.json> <sortie.rbxm>
-- ids.json : { "meshes": { "<Pièce>": { "id": "rbxassetid://…", "size": [x, y, z] } }, "animations": { "<Piste>": "<id>" } }
--   (size = taille native du mesh publié, InitialSize). rig_main.json : hand_export.py rig (repère de la caméra).

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local Instance = roblox.Instance
local CFrame = roblox.CFrame
local Vector3 = roblox.Vector3
local Color3 = roblox.Color3
local Enum = roblox.Enum

-- Couleur du gant : seul endroit à changer (C1 = peau des bras fins, CharacterConfig.SKIN_COLOR ; C2 = anthracite,
-- provisoire tant que l'utilisateur n'a pas choisi). Relancer ensuite ce script (Studio déconnecté).
local GLOVE_COLORS = { C1 = Color3.fromRGB(204, 142, 105), C2 = Color3.fromRGB(62, 64, 70) }
local GLOVE = "C2"

local GLOVE_PIECES = { "Main", "Doigts", "DoigtsBout", "IndexBase", "IndexBout", "Pouce", "Manchette" }
local TRACKS = { "Equip", "Shoot", "Shoot2", "Stab", "Inspect" }

local args = process.args
local oldPath, rigPath, idsPath, outPath = args[1], args[2], args[3], args[4]
assert(
	oldPath and rigPath and idsPath and outPath,
	"usage : hand_install.luau <ancien.rbxmx> <rig_main.json> <ids.json> <sortie.rbxm>"
)

-- Cette méthode permet de convertir les 12 composantes d'un CFrame (position puis matrice par lignes) en CFrame.
local function cf(list)
	return CFrame.new(table.unpack(list))
end

-- Cette méthode permet de convertir une liste de 3 nombres en Vector3.
local function vec(list)
	return Vector3.new(list[1], list[2], list[3])
end

local rig = serde.decode("json", fs.readFile(rigPath))
local ids = serde.decode("json", fs.readFile(idsPath))
local model = roblox.deserializeModel(fs.readFile(oldPath))[1]
-- (le nom de la racine est celui du projet Rojo ; Rojo renomme d'après le fichier à la relecture du .rbxm)
assert(
	model and model:FindFirstChild("Blade") and model:FindFirstChild("RightArm"),
	"le fichier ne contient pas le viewmodel Karambit"
)
model.Name = "Karambit"
assert(not model:FindFirstChild("Main", true), "la main est déjà installée dans ce viewmodel")

local root = model:FindFirstChild("HumanoidRootPart")
-- repère caméra du rig → monde du fichier (la HumanoidRootPart est la caméra)
local toWorld = root.CFrame * cf(rig.parts.HumanoidRootPart.cf):Inverse()
local rightArm = model:FindFirstChild("RightArm")
local template = rightArm:FindFirstChild("RightLowerArm")

-- Cette méthode permet de trouver une pièce du viewmodel par son nom, où qu'elle soit (bras ou arme).
local function part(name: string)
	local p = model:FindFirstChild(name, true)
	assert(p and p:IsA("BasePart"), "pièce introuvable : " .. name)
	return p
end

-- avant-bras raccourci, bras reposé : nouvelles tailles et positions de repos
for _, name in { "RightLowerArm", "RightUpperArm" } do
	local p = part(name)
	p.Size = vec(rig.parts[name].size)
	p.CFrame = toWorld * cf(rig.parts[name].cf)
end

-- pièces de la main : mêmes réglages que l'avant-bras (sans collision, sans ombre, sans masse), couleur du gant
for _, name in GLOVE_PIECES do
	local mesh = ids.meshes[name]
	assert(mesh and mesh.id and mesh.size, "id ou taille du mesh manquant : " .. name)
	local p = Instance.new("MeshPart")
	p.Name = name
	p.MeshId = mesh.id
	p.InitialSize = vec(mesh.size)
	p.Size = vec(rig.parts[name].size)
	p.CFrame = toWorld * cf(rig.parts[name].cf)
	p.Color = GLOVE_COLORS[GLOVE]
	p.Material = Enum.Material.SmoothPlastic
	p.Transparency = 0
	p.Anchored = template.Anchored
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.Parent = rightArm
end

-- Motor6D : ceux de l'avant-bras recalés, ceux de la main créés (dans leur Part1, comme les autres)
for _, m in rig.motors do
	local isChanged = table.find(rig.changed_motors, m.name) ~= nil
	if isChanged then
		local p1 = part(m.p1)
		local motor = p1:FindFirstChild(m.name)
		if not (motor and motor:IsA("Motor6D")) then
			motor = Instance.new("Motor6D")
			motor.Name = m.name
			motor.Parent = p1
		end
		motor.Part0 = part(m.p0)
		motor.Part1 = p1
		motor.C0 = cf(m.c0)
		motor.C1 = cf(m.c1)
	end
end

-- animations publiées
local folder = model:FindFirstChild("Animations")
if not folder then
	folder = Instance.new("Folder")
	folder.Name = "Animations"
	folder.Parent = model
end
for _, name in TRACKS do
	local id = ids.animations and ids.animations[name]
	assert(id, "id d'animation manquant : " .. name)
	local anim = folder:FindFirstChild(name) or Instance.new("Animation")
	anim.Name = name
	anim.AnimationId = "rbxassetid://" .. tostring(id)
	anim.Parent = folder
end

fs.writeFile(outPath, roblox.serializeModel({ model }))
print(string.format("écrit : %s (main %s, %d pièces, %d pistes)", outPath, GLOVE, #GLOVE_PIECES, #TRACKS))
