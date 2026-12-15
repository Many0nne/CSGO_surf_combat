-- sonde_sortie.luau (#694, Idle et Equip E2b) : à coller dans execute_luau, contexte Client, pendant un playtest. Relève
-- à chaque image, juste avant le rendu (BindToRenderStep après le pas du viewmodel), chaque viewmodel visible sous la
-- caméra : sa position à l'écran (centre du manche) et ses pistes (nom, temps, poids). Le pas d'animation qui suit est
-- marqué par une ligne « A » (PostSimulation : temps des pistes après le pas). Sert à prouver ce que l'écran montre
-- au changement d'arme. MODE « start » installe, « read » renvoie les relevés, « stop » coupe.
-- Ligne R : R;image;clock;arme:x,y,visible,pistes… ; ligne A : A;image;clock;pistes de l'arme active

local MODE = "start" -- start, read, stop

local RunService = game:GetService("RunService")
local cam = workspace.CurrentCamera
local S = _G.SondeSortie

if MODE == "read" then
	return table.concat(S.lines, "\n")
end
if S then
	RunService:UnbindFromRenderStep("SondeSortie")
	if S.conn then
		S.conn:Disconnect()
	end
end
if MODE == "stop" then
	return "sonde arrêtée, " .. (S and #S.lines or 0) .. " lignes"
end

S = { lines = {}, frame = 0 }
_G.SondeSortie = S

-- Cette méthode permet de décrire les pistes jouées d'un viewmodel (nom d'animation, temps, poids) lorsqu'on relève.
local function tracksOf(vm: Model): string
	local animator = vm:FindFirstChild("Animator", true)
	local out = {}
	if animator then
		local names = {}
		local folder = vm:FindFirstChild("Animations")
		if folder then
			for _, a in folder:GetChildren() do
				names[a.AnimationId] = names[a.AnimationId] or a.Name
			end
		end
		for _, tr in animator:GetPlayingAnimationTracks() do
			local id = tr.Animation and tr.Animation.AnimationId or ""
			table.insert(out, string.format("%s:%.3f:%.2f", names[id] or "?", tr.TimePosition, tr.WeightCurrent))
		end
	end
	return table.concat(out, " ")
end

RunService:BindToRenderStep("SondeSortie", Enum.RenderPriority.Camera.Value + 2, function()
	S.frame += 1
	local parts = {}
	for _, vm in cam:GetChildren() do
		if vm:IsA("Model") then
			local handle = vm:FindFirstChild("Handle", true) or vm.PrimaryPart
			if handle and handle:IsA("BasePart") and handle.LocalTransparencyModifier < 1 then
				local p, onScreen = cam:WorldToViewportPoint(handle.Position)
				table.insert(
					parts,
					string.format("%s:%.0f,%.0f,%s,[%s]", vm.Name, p.X, p.Y, tostring(onScreen), tracksOf(vm))
				)
			end
		end
	end
	table.insert(S.lines, string.format("R;%d;%.4f;%s", S.frame, os.clock(), table.concat(parts, ";")))
end)
S.conn = RunService.PostSimulation:Connect(function()
	local parts = {}
	for _, vm in cam:GetChildren() do
		if vm:IsA("Model") then
			local t = tracksOf(vm)
			if t ~= "" then
				table.insert(parts, vm.Name .. "[" .. t .. "]")
			end
		end
	end
	table.insert(S.lines, string.format("A;%d;%.4f;%s", S.frame, os.clock(), table.concat(parts, ";")))
end)
return "sonde de sortie installée"
