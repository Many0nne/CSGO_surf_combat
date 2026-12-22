-- install_anims.luau
-- Branche les pistes publiées du Karambit (#695) dans son viewmodel : une Animation par piste dans le dossier
-- Animations. Le Motor6D Handle n'est pas touché : son C1 porte le recalage du mesh posé par
-- assets/karambit_knife/csgo_install.luau, que rig_knife.json ne contient pas.
-- Usage (Studio déconnecté de ce serveur Rojo pendant l'écriture) :
--   rojo build <projet ne contenant que assets/rbx/ViewModels/Karambit.rbxm> -o <ancien>.rbxmx
--   lune run assets/karambit_viewmodel/install_anims.luau <ancien>.rbxmx <ids.json> assets/rbx/ViewModels/Karambit.rbxm
-- ids.json : { "<Piste>": "<id publié>" } (sortie de tools/anim/publish.sh, Nom=id).

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local Instance = roblox.Instance

-- Idle : repos E centrée tenu en boucle sous les actions (le rig garde l'ancien repos, que le jeu montrerait sinon)
local TRACKS = { "Idle", "Equip", "Shoot", "Shoot2", "Stab", "Inspect" }

local args = process.args
local oldPath, idsPath, outPath = args[1], args[2], args[3]
assert(oldPath and idsPath and outPath, "usage : install_anims.luau <ancien.rbxmx> <ids.json> <sortie.rbxm>")

local ids = serde.decode("json", fs.readFile(idsPath))
local model = roblox.deserializeModel(fs.readFile(oldPath))[1]
-- (le nom de la racine est celui du projet Rojo ; Rojo renomme d'après le fichier à la relecture du .rbxm)
assert(
	model and model:FindFirstChild("Blade") and model:FindFirstChild("RightArm"),
	"le fichier ne contient pas le viewmodel Karambit"
)
model.Name = "Karambit"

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
print(string.format("écrit : %s (%d pistes)", outPath, #TRACKS))
