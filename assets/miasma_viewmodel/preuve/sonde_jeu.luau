-- sonde_jeu.luau (#694, Idle et Equip E2) : à coller dans execute_luau, contexte Client, pendant un playtest. Relève
-- à chaque image (PostSimulation : animations de l'image appliquées) la pose du viewmodel MIASMA dans le repère de sa
-- racine (manche, iris, avant-bras), la pointe de la lame à l'écran et les pistes jouées (nom, temps, poids). Aucune
-- attente dans l'appel : MODE « start » installe l'enregistreur et rend la main, « stop » le coupe, « read » renvoie
-- une tranche des relevés (FROM, COUNT) en texte, analysée par preuve/sonde_analyse.py.
-- Une ligne : clock;piste:temps:poids,…;handle(12);iris(12);avant-bras droit(12);avant-bras gauche(12);pointe x,y;vue x,y

local MODE = "start" -- start, stop, read
local FROM, COUNT = 1, 150
local BANDE_CENTRE = Vector3.new(-0.0016, 0.7155, 0.0065)

local RunService = game:GetService("RunService")
local cam = workspace.CurrentCamera

-- Cette méthode permet d'écrire les 12 composantes d'un CFrame en texte compact lorsqu'on relève une pièce.
local function comps(cf: CFrame): string
	local t = { cf:GetComponents() }
	for i, v in t do
		t[i] = string.format("%.6f", v)
	end
	return table.concat(t, ",")
end

local S = _G.MiasmaSonde
if MODE == "read" then
	assert(S, "sonde non installée")
	local out = {}
	for i = FROM, math.min(FROM + COUNT - 1, #S.samples) do
		table.insert(out, S.samples[i])
	end
	return string.format("total=%d\n", #S.samples) .. table.concat(out, "\n")
end
if S and S.conn then
	S.conn:Disconnect()
	S.conn = nil
end
if MODE == "stop" then
	return string.format("sonde arrêtée, %d relevés", S and #S.samples or 0)
end

S = { samples = {}, names = {} }
_G.MiasmaSonde = S
S.conn = RunService.PostSimulation:Connect(function()
	local vm = cam:FindFirstChild("Miasma")
	local root = vm and vm.PrimaryPart
	if not root then
		return
	end
	local animator = vm:FindFirstChild("Animator", true)
	local folder = vm:FindFirstChild("Animations")
	if folder and next(S.names) == nil then
		for _, a in folder:GetChildren() do
			S.names[a.AnimationId] = S.names[a.AnimationId] or a.Name -- Shoot et Shoot2 ont le même id
		end
	end
	local tracks = {}
	if animator then
		for _, tr in animator:GetPlayingAnimationTracks() do
			if tr.WeightCurrent > 1e-4 then
				local name = S.names[tr.Animation and tr.Animation.AnimationId or ""] or "?"
				table.insert(tracks, string.format("%s:%.4f:%.4f", name, tr.TimePosition, tr.WeightCurrent))
			end
		end
	end
	local handle = vm:FindFirstChild("Handle")
	local s = vm:GetAttribute("EchelleArme") or 1
	local pointe = vm:GetAttribute("Pointe") or Vector3.zero
	local tip = (handle.CFrame * CFrame.new(-BANDE_CENTRE * s) * (pointe * s))
	local px = cam:WorldToViewportPoint(tip)
	table.insert(
		S.samples,
		table.concat({
			string.format("%.4f", os.clock()),
			table.concat(tracks, ","),
			comps(root.CFrame:ToObjectSpace(handle.CFrame)),
			comps(root.CFrame:ToObjectSpace(vm:FindFirstChild("OeilIris").CFrame)),
			comps(root.CFrame:ToObjectSpace(vm:FindFirstChild("RightLowerArm", true).CFrame)),
			comps(root.CFrame:ToObjectSpace(vm:FindFirstChild("LeftLowerArm", true).CFrame)),
			string.format("%.2f,%.2f", px.X, px.Y),
			string.format("%.0f,%.0f", cam.ViewportSize.X, cam.ViewportSize.Y),
		}, ";")
	)
end)
return "sonde installée"
