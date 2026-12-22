-- install_anims.luau
-- Branche les pistes publiées du Balisong (#725) dans son viewmodel : repères des Motor6D et poses de repos du rig sur
-- lequel les pistes sont calculées, puis une Animation par piste. Rien d'autre du viewmodel ne change (pièces, sons, skin).
-- Usage (racine du worktree, Studio déconnecté de ce serveur Rojo pendant l'écriture) :
--   rojo build <projet ne contenant que assets/rbx/ViewModels/Balisong.rbxm> -o <ancien>.rbxmx
--   lune run tools/anim/balisong/install_anims.luau <ancien>.rbxmx <rig.rbxm> assets/balisong_viewmodel/export/ids.json \
--     assets/rbx/ViewModels/Balisong.rbxm
-- rig.rbxm : viewmodel passé à write_track.luau. ids.json : { "<Piste>": "<id publié>" } (tools/anim/publish.sh).

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local TRACKS = { "Idle", "Equip", "Shoot", "Shoot2", "Stab", "Inspect" }

local oldPath, rigPath, idsPath, outPath = table.unpack(process.args)
assert(outPath, "usage : install_anims.luau <ancien.rbxmx> <rig.rbxm> <ids.json> <sortie.rbxm>")

local model = roblox.deserializeModel(fs.readFile(oldPath))[1]
local rig = roblox.deserializeModel(fs.readFile(rigPath))[1]
local ids = serde.decode("json", fs.readFile(idsPath))
assert(model:FindFirstChild("KnifeJoints"), "le fichier ne contient pas le viewmodel Balisong")
model.Name = "Balisong"

-- Cette méthode permet de lister les pièces et les Motor6D d'un viewmodel par « classe:Part0>nom » lorsqu'on compare
-- deux rigs (Handle nomme à la fois une pièce et son joint).
local function index(root)
	local found = {}
	for _, d in root:GetDescendants() do
		local key = nil
		if d:IsA("Motor6D") then
			key = "joint:" .. d.Part0.Name .. ">" .. d.Part1.Name
		elseif d:IsA("BasePart") then
			key = "part:" .. d.Name
		end
		if key then
			assert(found[key] == nil, "doublon : " .. key)
			found[key] = d
		end
	end
	return found
end

local mine, theirs = index(model), index(rig)
local joints, parts = 0, 0
for key, source in theirs do
	local target = mine[key]
	assert(target, "absent du viewmodel : " .. key)
	if source:IsA("Motor6D") then
		target.C0, target.C1 = source.C0, source.C1
		joints += 1
	else
		assert((target.Size - source.Size).Magnitude < 1e-3, "taille différente : " .. key)
		target.CFrame = source.CFrame
		parts += 1
	end
end
for key in mine do
	assert(theirs[key], "absent du rig des pistes : " .. key)
end

local folder = model:FindFirstChild("Animations")
for _, name in TRACKS do
	local id = assert(ids[name], "id manquant : " .. name)
	-- une Animation relue garde son id sous AnimationContent (que Lune 0.9 n'expose pas) : la remplacer, pas la modifier
	folder:FindFirstChild(name):Destroy()
	local animation = roblox.Instance.new("Animation")
	animation.Name = name
	animation.AnimationId = "rbxassetid://" .. tostring(id)
	animation.Parent = folder
end

fs.writeFile(outPath, roblox.serializeModel({ model }))
print(string.format("écrit : %s (%d Motor6D, %d pièces, %d pistes)", outPath, joints, parts, #TRACKS))
