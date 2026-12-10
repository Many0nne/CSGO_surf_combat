-- dump_rig.luau
-- Écrit le rig d'un viewmodel (Karambit par défaut) (CFrames des pièces dans le repère de la HumanoidRootPart = caméra du jeu, C0/C1
-- des Motor6D) en JSON, pour build_poses.py.
-- Usage : rojo build default.project.json -o <place.rbxlx>
--         lune run assets/karambit_viewmodel/dump_rig.luau <place.rbxlx> <sortie.json> [viewmodel=Karambit]
-- (Lune ne relit pas le .rbxm écrit par Studio : propriété Tags au format récent ; la place XML de Rojo passe.)

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local game = roblox.deserializePlace(fs.readFile(process.args[1]))
local model = game:GetService("ReplicatedStorage"):FindFirstChild("ViewModels"):FindFirstChild(process.args[3] or "Karambit")
local root = model:FindFirstChild("HumanoidRootPart")

-- Cette méthode permet de convertir un CFrame en ses 12 composantes (position puis matrice ligne par ligne).
local function comps(cf)
	return { cf:GetComponents() }
end

local out = { parts = {}, motors = {} }
for _, d in model:GetDescendants() do
	if d:IsA("BasePart") then
		out.parts[d.Name] = { cf = comps(root.CFrame:ToObjectSpace(d.CFrame)), size = { d.Size.X, d.Size.Y, d.Size.Z } }
	elseif d.ClassName == "Motor6D" then
		table.insert(out.motors, {
			name = d.Name,
			p0 = d.Part0 and d.Part0.Name,
			p1 = d.Part1 and d.Part1.Name,
			c0 = comps(d.C0),
			c1 = comps(d.C1),
		})
	end
end
fs.writeFile(process.args[2], serde.encode("json", out, true))
print("rig écrit : " .. process.args[2])
