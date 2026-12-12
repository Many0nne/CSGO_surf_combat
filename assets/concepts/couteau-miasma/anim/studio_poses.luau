-- studio_poses.luau (#694, animations A2) : à coller dans execute_luau (mode Edit) pendant que studio_server.py tourne.
-- Relit Miasma.rbxm servi en hexadécimal, pose l'arme, la pupille et deux avant-bras fins pour chaque pose de
-- poses.json (espace caméra Roblox, FOV 90°), capture la fenêtre, puis remet tout en place (dossier supprimé, caméra et
-- éclairage rendus) : rien n'est laissé dans la place. Éclairage neutre des rendus d'animation du dépôt
-- (assets/karambit_viewmodel/hand_render.luau : ClockTime 13, ambiance grise, Atmosphere, ciel et effets retirés le
-- temps du rendu). Caméra retournée de 180° autour de l'axe de visée : la notification Rojo du coin bas droit tombe dans
-- un coin vide après retournement de l'image (crop_studio.py). ONLY = nom d'une pose pour ne rendre qu'elle (contrôle
-- de la première capture : un dialogue modal de Studio se capture à la place de la scène). FROM / TO : tranche de
-- poses, pour vérifier le verrou Studio entre deux tranches (le nettoyage automatique peut arrêter le Rojo du worktree).
-- Le rendu tourne dans un task.spawn ; lire la ligne « [miasma_poses] » avec get_console_output.

local BASE = "http://localhost:34990"
local ONLY = nil -- ex. "ReposE"
local FROM, TO = 1, math.huge -- tranche de poses à rendre (index dans poses.json), pour revérifier le verrou Studio entre deux tranches
local DECOR = true -- sol et mur de jeu derrière l'arme (A3) ; false = fond uni des planches
local SETTLE = 0.2 -- attente avant chaque capture (la première attend 4 s : textures)
local BANDE_CENTRE = Vector3.new(-0.0016, 0.7155, 0.0065) -- origine_roblox de la Bande (miasma.json)
local PIVOT_OEIL = Vector3.new(-0.066, -1.365, 0.02)
local PUPILLE = { OeilIris = true, OeilCornee = true }
local NEUTRAL_LIGHT = {
	ClockTime = 13,
	Brightness = 2,
	Ambient = Color3.fromRGB(150, 150, 150),
	OutdoorAmbient = Color3.fromRGB(150, 150, 150),
	ColorShift_Top = Color3.new(0, 0, 0),
	ColorShift_Bottom = Color3.new(0, 0, 0),
	ExposureCompensation = 0,
}

local Http = game:GetService("HttpService")
local Serial = game:GetService("SerializationService")
local Lighting = game:GetService("Lighting")
local cam = workspace.CurrentCamera
local savedCF, savedFov, savedType = cam.CFrame, cam.FieldOfView, cam.CameraType
local savedLight, hidden = {}, {}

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
local function m2cf(m)
	local s = Vector3.new(m[1][1], m[2][1], m[3][1]).Magnitude
	local x = Vector3.new(m[1][1], m[2][1], m[3][1]) / s
	local y = Vector3.new(m[1][2], m[2][2], m[3][2]) / s
	local z = Vector3.new(m[1][3], m[2][3], m[3][3]) / s
	return CFrame.fromMatrix(Vector3.new(m[1][4], m[2][4], m[3][4]), x, y, z), s
end

-- Cette méthode permet de remettre la caméra, l'éclairage et la place dans leur état d'avant le rendu, même après une erreur.
local function restore()
	cam.CFrame, cam.FieldOfView, cam.CameraType = savedCF, savedFov, savedType
	for name, value in savedLight do
		Lighting[name] = value
	end
	for _, d in hidden do
		d.Parent = Lighting
	end
	local f = workspace:FindFirstChild("__MiasmaPoses")
	if f then
		f:Destroy()
	end
end

-- Cette méthode permet de rendre toutes les poses servies (ou seulement ONLY), puis de tout remettre en place.
local function render()
	for _, d in Lighting:GetChildren() do
		if d:IsA("Atmosphere") or d:IsA("PostEffect") or d:IsA("Sky") or d:IsA("Clouds") then
			table.insert(hidden, d)
			d.Parent = nil
		end
	end
	for name, value in NEUTRAL_LIGHT do
		savedLight[name] = Lighting[name]
		Lighting[name] = value
	end
	local folder = Instance.new("Folder")
	folder.Name = "__MiasmaPoses"
	folder.Archivable = false
	local model = Serial:DeserializeInstancesAsync(fromHex(Http:GetAsync(BASE .. "/rbxm")))[1]
	model.Parent = folder
	local origin = model:FindFirstChild("Bande", true).CFrame * CFrame.new(-BANDE_CENTRE)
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
	-- avant-bras : mesh arrondi des bras fins (ArmsTestRig, synchronisé par Rojo)
	local template = game:GetService("ReplicatedStorage").ViewModels.ArmsTestRig:FindFirstChild("RightLowerArm", true)
	local arms = {}
	for _, key in { "Rightupper", "Rightlower", "Leftupper", "Leftlower" } do
		local p = template:Clone()
		for _, c in p:GetChildren() do
			c:Destroy()
		end
		p.Name = key
		p.Anchored = true
		p.CanCollide = false
		p.Locked = true
		p.Material = Enum.Material.SmoothPlastic
		p.Color = Color3.fromRGB(204, 142, 105) -- CharacterConfig.SKIN_COLOR
		p.Parent = folder
		arms[key] = p
	end
	local camCF = CFrame.new(0, 3000, 0)
	-- décor de jeu sobre (DECOR = true) : sol en béton à hauteur des pieds, mur de briques à 40 studs, trois caisses pour
	-- lire l'échelle ; sinon fond uni
	local function block(size, cf, material, color)
		local p = Instance.new("Part")
		p.Anchored = true
		p.Locked = true
		p.Size = size
		p.CFrame = camCF * cf
		p.Material = material
		p.Color = color
		p.Parent = folder
	end
	if DECOR then
		block(Vector3.new(600, 1, 600), CFrame.new(0, -5.5, -150), Enum.Material.Concrete, Color3.fromRGB(125, 125, 120))
		block(Vector3.new(600, 80, 2), CFrame.new(0, 35, -40), Enum.Material.Brick, Color3.fromRGB(150, 135, 120))
		block(Vector3.new(4, 4, 4), CFrame.new(-9, -3, -18), Enum.Material.WoodPlanks, Color3.fromRGB(140, 105, 70))
		block(Vector3.new(4, 4, 4), CFrame.new(11, -3, -26), Enum.Material.WoodPlanks, Color3.fromRGB(140, 105, 70))
		block(Vector3.new(4, 8, 4), CFrame.new(3, -1, -34), Enum.Material.WoodPlanks, Color3.fromRGB(140, 105, 70))
		-- repères (A6) : piliers sombres sur le mur et bandes au sol tous les 6 studs, pour voir défiler le décor
		-- quand la vue tourne
		for x = -60, 60, 6 do
			block(Vector3.new(1.2, 80, 0.4), CFrame.new(x, 35, -38.9), Enum.Material.SmoothPlastic, Color3.fromRGB(70, 60, 55))
			block(Vector3.new(0.5, 0.05, 40), CFrame.new(x, -4.97, -20), Enum.Material.SmoothPlastic, Color3.fromRGB(85, 85, 80))
		end
	else
		block(Vector3.new(2000, 2000, 1), CFrame.new(0, 0, -200), Enum.Material.SmoothPlastic, Color3.fromRGB(150, 160, 170))
	end
	folder.Parent = workspace
	cam.CameraType = Enum.CameraType.Scriptable
	cam.CFrame = camCF * CFrame.Angles(0, 0, math.pi)
	cam.FieldOfView = 90

	local poses = Http:JSONDecode(Http:GetAsync(BASE .. "/poses"))
	local captured, failure = 0, nil
	for index, pose in poses do
		if pose.cam or (ONLY and pose.name ~= ONLY) or index < FROM or index > TO then
			continue
		end
		-- vue (A6) : rotation de la caméra de rendu avec le buste ; le viewmodel la suit, le décor reste fixe
		local base = camCF
		if pose.vue then
			base = camCF * m2cf(pose.vue)
		end
		cam.CFrame = base * CFrame.Angles(0, 0, math.pi)
		local W, s = m2cf(pose.M)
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
			part.CFrame = base * W * l
		end
		for _, side in { "Right", "Left" } do
			local a = pose.arms[side]
			for _, seg in { "upper", "lower" } do
				local p = arms[side .. seg]
				if a then
					p.Size = Vector3.new(0.85, a[seg .. "_len"], 0.85)
					p.CFrame = base * m2cf(a[seg])
					p.Transparency = 0
				else
					p.Transparency = 1
				end
			end
		end
		task.wait(captured == 0 and 4 or SETTLE)
		local reply = Http:GetAsync(BASE .. "/shot?name=" .. pose.name)
		if not string.find(reply, '"ok": 1') then
			failure = pose.name
			break
		end
		captured += 1
	end
	restore()
	print("[miasma_poses] captures=" .. captured .. " echec=" .. tostring(failure) .. " viewport=" .. tostring(cam.ViewportSize))
end

task.spawn(function()
	local ok, err = pcall(render)
	if not ok then
		print("[miasma_poses] erreur " .. tostring(err))
		restore()
	end
end)
return "rendu lancé"
