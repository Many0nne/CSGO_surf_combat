-- install_anims.luau
-- Branche les pistes publiées du Karambit (#695, S4b) dans son viewmodel, sans rien ajouter de visible : repère du
-- Motor6D Handle placé à l'anneau (export_anims.py rig), une Animation par piste dans le dossier Animations.
-- Usage (Studio déconnecté de ce serveur Rojo pendant l'écriture) :
--   rojo build <projet ne contenant que assets/rbx/ViewModels/Karambit.rbxm> -o <ancien>.rbxmx
--   lune run assets/karambit_viewmodel/install_anims.luau <ancien>.rbxmx assets/karambit_viewmodel/rig_knife.json \
--     <ids.json> assets/rbx/ViewModels/Karambit.rbxm
-- ids.json : { "<Piste>": "<id publié>" } (sortie de tools/anim/publish.sh, Nom=id).

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local Instance = roblox.Instance
local CFrame = roblox.CFrame

-- Idle : repos E centrée tenu en boucle sous les actions (le rig garde l'ancien repos, que le jeu montrerait sinon)
local TRACKS = { "Idle", "Equip", "Shoot", "Shoot2", "Stab", "Inspect" }

local args = process.args
local oldPath, rigPath, idsPath, outPath = args[1], args[2], args[3], args[4]
assert(
	oldPath and rigPath and idsPath and outPath,
	"usage : install_anims.luau <ancien.rbxmx> <rig_knife.json> <ids.json> <sortie.rbxm>"
)

-- Cette méthode permet de convertir les 12 composantes d'un CFrame (position puis matrice par lignes) en CFrame.
local function cf(list)
	return CFrame.new(table.unpack(list))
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

-- Motor6D modifiés (Handle) : mêmes pièces, repère d'articulation à l'anneau
for _, m in rig.motors do
	if table.find(rig.changed_motors, m.name) then
		local p1 = model:FindFirstChild(m.p1, true)
		local motor = p1 and p1:FindFirstChild(m.name)
		assert(motor and motor:IsA("Motor6D"), "Motor6D introuvable : " .. m.name)
		assert(motor.Part0 and motor.Part0.Name == m.p0, "Part0 inattendu pour " .. m.name)
		motor.C0 = cf(m.c0)
		motor.C1 = cf(m.c1)
	end
end

local folder = model:FindFirstChild("Animations")
if not folder then
	folder = Instance.new("Folder")
	folder.Name = "Animations"
	folder.Parent = model
end
for _, name in TRACKS do
	local id = ids[name]
	assert(id, "id d'animation manquant : " .. name)
	-- une Animation relue garde son id sous AnimationContent (que Lune 0.9 n'expose pas) : la remplacer, pas la modifier
	local old = folder:FindFirstChild(name)
	if old then
		old:Destroy()
	end
	local anim = Instance.new("Animation")
	anim.Name = name
	anim.AnimationId = "rbxassetid://" .. tostring(id)
	anim.Parent = folder
end

fs.writeFile(outPath, roblox.serializeModel({ model }))
print(string.format("écrit : %s (%d pistes, Motor6D %s)", outPath, #TRACKS, table.concat(rig.changed_motors, ", ")))
