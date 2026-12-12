-- studio_poses.luau (#694, animations A2) : à coller dans execute_luau (mode Edit) pendant que studio_server.py tourne.
-- Relit Miasma.rbxm servi en hexadécimal, pose l'arme, la pupille et deux avant-bras fins pour chaque pose de
-- poses.json (espace caméra Roblox, FOV 90°), capture la fenêtre, puis supprime tout et rend la caméra : rien n'est
-- laissé dans la place. Le rendu tourne dans un task.spawn ; lire la ligne « [miasma_poses] » avec get_console_output.

local BASE = "http://localhost:34990"
local GAME_FOV = 90
local FIRST_SETTLE = 4 -- textures des SurfaceAppearance
local SETTLE = 0.35
local BANDE_CENTRE = Vector3.new(-0.0016, 0.7155, 0.0065) -- origine_roblox de la Bande (miasma.json)
local PIVOT_OEIL = Vector3.new(-0.066, -1.365, 0.02)
local PUPILLE = { OeilIris = true, OeilCornee = true }

local Http = game:GetService("HttpService")
local Serial = game:GetService("SerializationService")
local cam = workspace.CurrentCamera
local savedCF, savedFov, savedType = cam.CFrame, cam.FieldOfView, cam.CameraType

-- Cette méthode permet de décoder l'hexadécimal du serveur en buffer lorsqu'on relit le .rbxm.
local function fromHex(hex: string): buffer
	local n = #hex // 2
	local b = buffer.create(n)
	for i = 0, n - 1 do
		buffer.writeu8(b, i, tonumber(string.sub(hex, 2 * i + 1, 2 * i + 2), 16) :: number)
	end
	return b
end

-- Cette méthode permet de convertir une matrice 4x4 (lignes) en CFrame et échelle lorsqu'on lit une pose.
local function matrixToCFrame(m)
	local s = Vector3.new(m[1][1], m[2][1], m[3][1]).Magnitude
	local x = Vector3.new(m[1][1], m[2][1], m[3][1]) / s
	local y = Vector3.new(m[1][2], m[2][2], m[3][2]) / s
	local z = Vector3.new(m[1][3], m[2][3], m[3][3]) / s
	return CFrame.fromMatrix(Vector3.new(m[1][4], m[2][4], m[3][4]), x, y, z), s
end

-- Cette méthode permet de rendre toutes les poses servies, puis de tout remettre en place.
local function render()

	local folder = Instance.new("Folder")
	folder.Name = "__MiasmaPoses"
	folder.Archivable = false
	local loaded = Serial:DeserializeInstancesAsync(fromHex(Http:GetAsync(BASE .. "/rbxm")))
	local model = loaded[1]
	model.Parent = folder
	local bande = model:FindFirstChild("Bande", true)
	local origin = bande.CFrame * CFrame.new(-BANDE_CENTRE)
	local pieces = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.Locked = true
			pieces[d] = { local_ = origin:ToObjectSpace(d.CFrame), size = d.Size }
		elseif d:IsA("JointInstance") or d:IsA("WeldConstraint") then
			d:Destroy()
		end
	end
	-- avant-bras : mesh arrondi des bras fins s'il est dans la place, sinon bloc
	local template = nil
	local vms = game:GetService("ReplicatedStorage"):FindFirstChild("ViewModels")
	local rig = vms and vms:FindFirstChild("ArmsTestRig")
	if rig then
		template = rig:FindFirstChild("RightLowerArm", true)
	end
	local arms = {}
	for _, key in { "Rightupper", "Rightlower", "Leftupper", "Leftlower" } do
		local p = if template then template:Clone() else Instance.new("Part")
		for _, c in p:GetChildren() do
			c:Destroy()
		end
		p.Name = key
		p.Anchored = true
		p.CanCollide = false
		p.Locked = true
		p.Material = Enum.Material.SmoothPlastic
		p.Color = Color3.fromRGB(204, 142, 105)
		p.Parent = folder
		arms[key] = p
	end
	local camCF = CFrame.new(0, 3000, 0)
	local back = Instance.new("Part")
	back.Anchored = true
	back.Locked = true
	back.Size = Vector3.new(2000, 2000, 1)
	back.Color = Color3.fromRGB(150, 160, 170)
	back.Material = Enum.Material.SmoothPlastic
	back.CFrame = camCF * CFrame.new(0, 0, -200)
	back.Parent = folder
	folder.Parent = workspace
	cam.CameraType = Enum.CameraType.Scriptable
	cam.CFrame = camCF
	cam.FieldOfView = GAME_FOV

	local poses = Http:JSONDecode(Http:GetAsync(BASE .. "/poses"))
	local captured, failure = 0, nil
	for index, pose in poses do
		if pose.cam then
			continue
		end
		local W, s = matrixToCFrame(pose.M)
		local P = pose.pupil
		local prot = CFrame.fromMatrix(
			Vector3.zero,
			Vector3.new(P[1][1], P[2][1], P[3][1]),
			Vector3.new(P[1][2], P[2][2], P[3][2]),
			Vector3.new(P[1][3], P[2][3], P[3][3])
		)
		local piv = PIVOT_OEIL * s
		for part, info in pieces do
			local l = CFrame.new(info.local_.Position * s) * info.local_.Rotation
			if PUPILLE[part.Name] then
				l = CFrame.new(piv) * prot * CFrame.new(-piv) * l
			end
			part.Size = info.size * s
			part.CFrame = camCF * W * l
		end
		for _, side in { "Right", "Left" } do
			local a = pose.arms[side]
			for _, seg in { "upper", "lower" } do
				local p = arms[side .. seg]
				if a then
					local cf = matrixToCFrame(a[seg])
					p.Size = Vector3.new(0.85, a[seg .. "_len"], 0.85)
					p.CFrame = camCF * cf
					p.Transparency = 0
				else
					p.Transparency = 1
				end
			end
		end
		task.wait(index == 1 and FIRST_SETTLE or SETTLE)
		local reply = Http:GetAsync(BASE .. "/shot?name=" .. pose.name)
		if not string.find(reply, '"ok": 1') then
			failure = pose.name
			break
		end
		captured += 1
	end
	cam.CFrame, cam.FieldOfView, cam.CameraType = savedCF, savedFov, savedType
	folder:Destroy()
	print(
		"[miasma_poses] captures="
			.. captured
			.. " echec="
			.. tostring(failure)
			.. " viewport="
			.. tostring(cam.ViewportSize)
			.. " bras="
			.. (if template then "mesh" else "bloc")
	)
end

task.spawn(function()
	local ok, err = pcall(render)
	if not ok then
		print("[miasma_poses] erreur " .. tostring(err))
		cam.CFrame, cam.FieldOfView, cam.CameraType = savedCF, savedFov, savedType
		local f = workspace:FindFirstChild("__MiasmaPoses")
		if f then
			f:Destroy()
		end
	end
end)
return "rendu lancé"
