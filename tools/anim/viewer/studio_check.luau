-- studio_check.luau
-- Contrôle de fidélité de la visionneuse : à coller dans `execute_luau` (mode Edit). L'Animator de Studio joue les mêmes
-- pistes .rbxm sur le même viewmodel, à des instants donnés (entre deux clés compris) ; chaque instant est capturé et les
-- CFrames des pièces (espace caméra) sont gardées. fidelity.py compare ensuite avec la visionneuse.
-- Avant : Studio réservé ; viewmodel (`Rig.rbxm`) et pistes copiés dans `src/shared/__T1/` (À SUPPRIMER avant le commit,
-- Studio libéré d'abord) ; `CAPTURE_PORT=34990 uv run tools/anim/capture_server.py <dossier> <json vide>` lancé.
-- Après : lire le résultat par un second appel, `return workspace:GetAttribute("StudioCheck")`, et l'enregistrer.

local BASE = "http://localhost:34990"
local SHOTS = {
	{ "Bal_Equip", 0.1037 },
	{ "Bal_Equip", 0.25 },
	{ "Bal_Equip", 0.4213 },
	{ "Bal_Inspect", 0.4481 },
	{ "Bal_Inspect", 0.7713 },
	{ "Bal_Inspect", 1.9037 },
	{ "Bal_Inspect", 2.6119 },
	{ "M9_Shoot2", 0.0537 },
	{ "M9_Stab", 0.1537 },
	{ "M9_Idle", 1.05 },
}

local Http = game:GetService("HttpService")
local cam = workspace.CurrentCamera
local source = game:GetService("ReplicatedStorage").Shared:FindFirstChild("__T1")
assert(source and source:FindFirstChild("Rig"), "src/shared/__T1 absent")

-- Cette méthode permet de masquer ou de remettre les éléments d'interface de Studio qui se dessinent sur la vue.
local function setOverlays(visible)
	for _, c in game:GetService("CoreGui"):GetChildren() do
		if c.Name == "RojoNotifications" or c.Name == "ViewSelectorScreenGui" then
			c.Enabled = visible
		end
	end
end

-- Cette méthode permet de jouer chaque instant par l'Animator, de le capturer, puis de tout remettre en place.
local function run()
	local savedCF, savedFov, savedType = cam.CFrame, cam.FieldOfView, cam.CameraType
	local folder = Instance.new("Folder")
	folder.Name = "__StudioCheck"
	folder.Archivable = false
	folder.Parent = workspace
	local camCF = CFrame.new(0, 3000, 0)
	local result = { shots = {} }
	local ok, err = pcall(function()
		local panel = Instance.new("Part")
		panel.Anchored, panel.CanCollide, panel.CastShadow = true, false, false
		panel.Size = Vector3.new(400, 400, 1)
		panel.Color = Color3.fromRGB(118, 118, 124)
		panel.Material = Enum.Material.SmoothPlastic
		panel.CFrame = camCF * CFrame.new(0, 0, -30)
		panel.Parent = folder
		local rig = source.Rig:Clone()
		for _, d in rig:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored, d.CanCollide = d == rig.PrimaryPart, false
			end
		end
		rig:PivotTo(camCF)
		rig.Parent = folder
		local animator = rig:FindFirstChildWhichIsA("Animator", true)
		if not animator then
			animator = Instance.new("Animator")
			animator.Parent = rig:FindFirstChildWhichIsA("AnimationController", true)
				or rig:FindFirstChildWhichIsA("Humanoid", true)
				or Instance.new("AnimationController", rig)
		end
		local tracks = {}
		for i, shot in SHOTS do
			local name, t = shot[1], shot[2]
			if not tracks[name] then
				local animation = Instance.new("Animation")
				animation.AnimationId =
					game:GetService("KeyframeSequenceProvider"):RegisterKeyframeSequence(source[name])
				tracks[name] = animator:LoadAnimation(animation)
			end
			local track, waited = tracks[name], 0
			while track.Length == 0 and waited < 3 do
				waited += task.wait()
			end
			for _, other in animator:GetPlayingAnimationTracks() do
				other:Stop(0)
			end
			track:Play(0)
			track:AdjustSpeed(0)
			track.TimePosition = t
			animator:StepAnimations(0.001)
			cam.CameraType, cam.CFrame, cam.FieldOfView = Enum.CameraType.Scriptable, camCF, 90
			task.wait(if i == 1 then 2 else 0.3)
			cam.CFrame = camCF
			local frame = { name = name, t = track.TimePosition, length = track.Length, parts = {} }
			for _, d in rig:GetDescendants() do
				if d:IsA("BasePart") then
					frame.parts[d.Name] = { camCF:ToObjectSpace(d.CFrame):GetComponents() }
				end
			end
			local id = string.format("%s_%.4f", name, t)
			result.shots[id] = frame
			frame.reply = Http:GetAsync(BASE .. "/shot?name=" .. Http:UrlEncode(id))
		end
	end)
	result.err = if ok then nil else tostring(err)
	result.viewport = { cam.ViewportSize.X, cam.ViewportSize.Y }
	cam.CFrame, cam.FieldOfView, cam.CameraType = savedCF, savedFov, savedType
	folder:Destroy()
	setOverlays(true)
	workspace:SetAttribute("StudioCheck", Http:JSONEncode(result))
end

setOverlays(false)
workspace:SetAttribute("StudioCheck", "en cours")
task.spawn(run)
return "contrôle lancé"
