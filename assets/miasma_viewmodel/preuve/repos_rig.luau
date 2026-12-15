-- repos_rig.luau (#694, Idle et Equip E2) : relevé, dans le viewmodel construit, des repères au repos (tenue R2) dont
-- l'analyse de la sonde en jeu a besoin : manche, iris et avant-bras dans le repère de la racine.
-- Usage (racine du worktree) : lune run assets/miasma_viewmodel/preuve/repos_rig.luau <viewmodel.rbxmx> <sortie.json>
-- (le .rbxm passe d'abord en XML par `rojo build`, comme dans build.sh).

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local vm = roblox.deserializeModel(fs.readFile(process.args[1]))[1]
local root = vm:FindFirstChild("HumanoidRootPart")
local out = {}
for _, name in { "Handle", "OeilIris", "RightLowerArm", "LeftLowerArm" } do
	local part = vm:FindFirstChild(name, true)
	assert(part, "pièce absente : " .. name)
	out[name] = { root.CFrame:ToObjectSpace(part.CFrame):GetComponents() }
end
out.EchelleArme = vm:GetAttribute("EchelleArme")
fs.writeFile(process.args[2], serde.encode("json", out, true))
print("écrit : " .. process.args[2])
