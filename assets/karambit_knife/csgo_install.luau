--!nocheck
-- csgo_install.luau
-- Pose le karambit CS:GO publié (#695) dans le viewmodel : à coller dans `execute_luau` (Studio, mode Edit), pendant que
-- `lune run <worktree>/tools/rbxm/receive.luau ViewModels` tourne dans un dossier temporaire contenant un
-- default.project.json vide (seul Karambit.rbxm y est écrit). Travaille sur un clone hors des dossiers Rojo ; copier
-- ensuite le fichier dans assets/rbx/ViewModels, Studio déconnecté de ce serveur Rojo.
-- Le manche garde sa place : le repère du Motor6D `Handle` (animations) et les pivots ne bougent pas dans le monde.

local InsertService = game:GetService("InsertService")
local Http = game:GetService("HttpService")
local Serialization = game:GetService("SerializationService")

local MODEL_ID = 88519853502433
local BASE = "http://localhost:34990"
local MAPS = { -- texture_ids_csgo.json
	BLADE = {
		ColorMap = 114357724320957,
		MetalnessMap = 129764341982084,
		NormalMap = 107977680549099,
		RoughnessMap = 115084701700580,
	},
	GRIP = {
		ColorMap = 71053054676971,
		MetalnessMap = 102786261966067,
		NormalMap = 71095163131192,
		RoughnessMap = 116868740558168,
	},
}
-- Centre et taille de chaque pièce dans le repère local de l'ancien `Handle` (sortie de export_csgo.py)
local PIECES = {
	Blade = { "BLADE", Vector3.new(0.001135, -0.340405, -1.153702), Vector3.new(0.100678, 1.130534, 1.158842) },
	Frame = { "BLADE", Vector3.new(0.00793, -0.218567, 0.77093), Vector3.new(0.099965, 0.498096, 0.605055) },
	Handle = { "GRIP", Vector3.new(0.002802, 0.013361, -0.011547), Vector3.new(0.163191, 0.606369, 1.732128) },
	HandleStuds = { "GRIP", Vector3.new(0, 0.029233, -0.12497), Vector3.new(0.180001, 0.385141, 1.132595) },
}

local source = InsertService:LoadAsset(MODEL_ID)
local vm = game:GetService("ReplicatedStorage").ViewModels.Karambit:Clone()
local old = vm.Handle.CFrame
local motor = vm.Handle.Handle
assert(motor:IsA("Motor6D") and motor.Part1 == vm.Handle, "Motor6D de la prise introuvable")
assert((vm.Handle.Size - PIECES.Handle[3]).Magnitude > 0.01, "viewmodel déjà converti")

for _, child in vm.Handle:GetChildren() do
	if child:IsA("WeldConstraint") then
		child:Destroy()
	end
end
local report = {}
for name, piece in PIECES do
	local mesh = source:FindFirstChild(name, true)
	assert(mesh and mesh:IsA("MeshPart"), "pièce absente du modèle publié : " .. name)
	assert((mesh.Size - piece[3]).Magnitude < 0.002, `taille inattendue pour {name} : {mesh.Size}`)
	local part = vm[name]
	local pivot = part.CFrame * part.PivotOffset
	part:ApplyMesh(mesh)
	part.Size = piece[3]
	part.CFrame = old * CFrame.new(piece[2])
	part.PivotOffset = part.CFrame:Inverse() * pivot
	local look = part:FindFirstChildOfClass("SurfaceAppearance")
	for property, id in MAPS[piece[1]] do
		look[property] = "rbxassetid://" .. id
	end
	table.insert(report, `{name} {mesh.MeshId} {part.Size}`)
end
motor.C1 = CFrame.new(PIECES.Handle[2]):Inverse() * motor.C1
for _, name in { "Blade", "Frame", "HandleStuds" } do
	local weld = Instance.new("WeldConstraint")
	weld.Part0, weld.Part1 = vm.Handle, vm[name]
	weld.Parent = vm.Handle
end
source:Destroy()

local bytes = Serialization:SerializeInstancesAsync({ vm })
local hex = table.create(buffer.len(bytes))
for i = 0, buffer.len(bytes) - 1 do
	hex[i + 1] = string.format("%02x", buffer.readu8(bytes, i))
end
Http:PostAsync(BASE .. "/?path=assets/rbx/ViewModels/Karambit.rbxm", table.concat(hex), Enum.HttpContentType.TextPlain)
Http:PostAsync(BASE .. "/done", "partiel", Enum.HttpContentType.TextPlain) -- autre que OK : rien n'est supprimé
vm:Destroy()
return table.concat(report, "\n")
