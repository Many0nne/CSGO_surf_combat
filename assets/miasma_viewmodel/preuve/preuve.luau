-- preuve.luau (#694, branchement E1) : à coller dans execute_luau (mode Edit) pendant que preuve/serveur.py tourne.
-- Pour chaque image d'une piste, rend deux fois la même scène (décor, éclairage et caméra de studio_poses.luau) :
--   A : le rendu validé, pièces du modèle publié posées d'après poses.json (même calcul que studio_poses.luau) ;
--   B : le viewmodel exporté qui joue la KeyframeSequence exportée (Animator en mode Edit, piste arrêtée à l'image,
--       StepAnimations), caméra tournée par la table de vue exportée (CFrame.fromEulerAnglesYXZ), viewmodel posé sur la
--       caméra comme en jeu (PivotTo).
-- Mesure à chaque image l'écart B - A : pointe de la lame (stud), orientation de l'arme (°), pupille (°), avant-bras
-- (stud, °), vue (°), envoyé au serveur (mesures.jsonl). Rien n'est laissé dans la place (dossier supprimé, caméra et
-- éclairage rendus). Lire la ligne « [miasma_preuve] » avec get_console_output.

local BASE = "http://localhost:34990"
local TRACK = "Shoot" -- Idle, Equip, Shoot, Shoot2, Stab, Inspect
local FROM, TO = 1, math.huge -- images (index 1 = t 0)
local CAPTURE = true -- false : mesures seules
local SETTLE = 0.2
local BANDE_CENTRE = Vector3.new(-0.0016, 0.7155, 0.0065)
local PIVOT_OEIL = Vector3.new(-0.066, -1.365, 0.02)
local POINTE = Vector3.new(0.2106, -5.7588, 0)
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
local KSP = game:GetService("KeyframeSequenceProvider")
local cam = workspace.CurrentCamera
local savedCF, savedFov, savedType = cam.CFrame, cam.FieldOfView, cam.CameraType
local savedLight, hidden = {}, {}

-- Cette méthode permet de décoder l'hexadécimal du serveur en buffer lorsqu'on relit un .rbxm.
local function fromHex(hex: string): buffer
	local n = #hex // 2
	local b = buffer.create(n)
	for i = 0, n - 1 do
		buffer.writeu8(b, i, tonumber(string.sub(hex, 2 * i + 1, 2 * i + 2), 16) :: number)
	end
	return b
end

-- Cette méthode permet de relire un .rbxm servi par le serveur lorsqu'on charge une source.
local function load(key: string)
	return Serial:DeserializeInstancesAsync(fromHex(Http:GetAsync(BASE .. "/hex?f=" .. key)))[1]
end

-- Cette méthode permet de convertir une matrice 4x4 (lignes) en CFrame et échelle lorsqu'on lit une pose.
local function m2cf(m)
	local s = Vector3.new(m[1][1], m[2][1], m[3][1]).Magnitude
	local x = Vector3.new(m[1][1], m[2][1], m[3][1]) / s
	local y = Vector3.new(m[1][2], m[2][2], m[3][2]) / s
	local z = Vector3.new(m[1][3], m[2][3], m[3][3]) / s
	return CFrame.fromMatrix(Vector3.new(m[1][4], m[2][4], m[3][4]), x, y, z), s
end

-- Cette méthode permet de mesurer l'angle (degrés) entre deux orientations par la partie antisymétrique de la rotation
-- relative (l'acos de la trace donne ≈ 0,03° de bruit sur des matrices float32).
local function angle(a: CFrame, b: CFrame): number
	local _, _, _, r00, r01, r02, r10, r11, r12, r20, r21, r22 = a:ToObjectSpace(b):GetComponents()
	local v = Vector3.new(r21 - r12, r02 - r20, r10 - r01) / 2
	return math.deg(math.atan2(v.Magnitude, (r00 + r11 + r22 - 1) / 2))
end

-- Cette méthode permet de remettre la caméra, l'éclairage et la place dans leur état d'avant, même après une erreur.
local function restore()
	cam.CFrame, cam.FieldOfView, cam.CameraType = savedCF, savedFov, savedType
	for name, value in savedLight do
		Lighting[name] = value
	end
	for _, d in hidden do
		d.Parent = Lighting
	end
	local f = workspace:FindFirstChild("__MiasmaPreuve")
	if f then
		f:Destroy()
	end
end

-- Cette méthode permet de montrer ou cacher un ensemble de pièces en gardant leur transparence d'origine.
local function show(parts, visible: boolean)
	for p, t in parts do
		p.Transparency = if visible then t else 1
	end
end

-- Cette méthode permet de rendre et mesurer les images de la piste, puis de tout remettre en place.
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
	folder.Name = "__MiasmaPreuve"
	folder.Archivable = false

	-- A : modèle publié, pièces ancrées posées à la main (studio_poses.luau)
	local src = load("src")
	src.Parent = folder
	local origin = src:FindFirstChild("Bande", true).CFrame * CFrame.new(-BANDE_CENTRE)
	local pieces, partsA = {}, {}
	for _, d in src:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.Locked = true
			pieces[d] = { local_ = origin:ToObjectSpace(d.CFrame), size = d.Size }
			partsA[d] = d.Transparency
		elseif d:IsA("JointInstance") or d:IsA("WeldConstraint") then
			d:Destroy()
		end
	end
	local template = game:GetService("ReplicatedStorage").ViewModels.ArmsTestRig:FindFirstChild("RightLowerArm", true)
	local armsA = {}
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
		p.Color = Color3.fromRGB(204, 142, 105)
		p.Parent = folder
		armsA[key] = p
		partsA[p] = 0
	end

	-- B : viewmodel exporté et sa KeyframeSequence
	local vm = load("vm")
	local partsB = {}
	for _, d in vm:GetDescendants() do
		if d:IsA("BasePart") then
			partsB[d] = d.Transparency
			d.Locked = true
		end
	end
	vm.Parent = folder

	local camCF = CFrame.new(0, 3000, 0)
	-- décor de studio_poses.luau (DECOR = true)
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
	block(Vector3.new(600, 1, 600), CFrame.new(0, -5.5, -150), Enum.Material.Concrete, Color3.fromRGB(125, 125, 120))
	block(Vector3.new(600, 80, 2), CFrame.new(0, 35, -40), Enum.Material.Brick, Color3.fromRGB(150, 135, 120))
	block(Vector3.new(4, 4, 4), CFrame.new(-9, -3, -18), Enum.Material.WoodPlanks, Color3.fromRGB(140, 105, 70))
	block(Vector3.new(4, 4, 4), CFrame.new(11, -3, -26), Enum.Material.WoodPlanks, Color3.fromRGB(140, 105, 70))
	block(Vector3.new(4, 8, 4), CFrame.new(3, -1, -34), Enum.Material.WoodPlanks, Color3.fromRGB(140, 105, 70))
	for x = -60, 60, 6 do
		block(
			Vector3.new(1.2, 80, 0.4),
			CFrame.new(x, 35, -38.9),
			Enum.Material.SmoothPlastic,
			Color3.fromRGB(70, 60, 55)
		)
		block(
			Vector3.new(0.5, 0.05, 40),
			CFrame.new(x, -4.97, -20),
			Enum.Material.SmoothPlastic,
			Color3.fromRGB(85, 85, 80)
		)
	end
	folder.Parent = workspace
	-- la piste ne se charge que si l'Animator est dans la place ; lue avant son chargement, Play est sans effet et les
	-- Transform restent à l'identité
	local ks = load("ks_" .. TRACK)
	local anim = Instance.new("Animation")
	anim.AnimationId = KSP:RegisterKeyframeSequence(ks)
	local animator = vm.Humanoid.Animator
	local track = animator:LoadAnimation(anim)
	local loadStart = os.clock()
	while track.Length == 0 and os.clock() - loadStart < 10 do
		task.wait(0.1)
	end
	assert(track.Length > 0, "KeyframeSequence non chargée")
	cam.CameraType = Enum.CameraType.Scriptable
	cam.FieldOfView = 90
	track:Play(0, 1, 0)

	local poses =
		Http:JSONDecode(Http:GetAsync(BASE .. "/json?f=poses_" .. (if TRACK == "Shoot2" then "Shoot" else TRACK)))
	local vue = nil
	if TRACK ~= "Equip" and TRACK ~= "Idle" then -- l'Idle et l'Equip ne tournent pas la vue
		vue = Http:JSONDecode(Http:GetAsync(BASE .. "/json?f=vue_" .. TRACK)).rxryrz
	end
	local bande = src:FindFirstChild("Bande", true)
	local iris = src:FindFirstChild("OeilIris", true)
	local lameA = src:FindFirstChild("LameFace", true)
	local globeA = src:FindFirstChild("OeilGlobe", true)
	local corneeA = src:FindFirstChild("OeilCornee", true)
	local captured, failure = 0, nil
	local worst = { pointe = 0, arme = 0, pupille = 0, soudure = 0, bras_pos = 0, bras_ang = 0, vue = 0 }
	for index, pose in poses do
		if index < FROM or index > TO then
			continue
		end
		local t = (index - 1) / 30
		-- A
		local baseA = camCF
		if pose.vue then
			baseA = camCF * m2cf(pose.vue)
		end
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
			part.CFrame = baseA * W * l
		end
		for _, side in { "Right", "Left" } do
			local a = pose.arms[side]
			for _, seg in { "upper", "lower" } do
				local p = armsA[side .. seg]
				p.Size = Vector3.new(0.85, a[seg .. "_len"], 0.85)
				p.CFrame = baseA * m2cf(a[seg])
			end
		end
		-- B
		local v = if vue then vue[index] else { 0, 0, 0 }
		local baseB = camCF * CFrame.fromEulerAnglesYXZ(v[1], v[2], v[3])
		vm:PivotTo(baseB)
		track.TimePosition = t
		animator:StepAnimations(0)
		task.wait(SETTLE)
		-- mesures (après l'attente : les pièces du viewmodel suivent leurs joints)
		local lh = pieces[bande].local_ -- repère de la Bande dans l'arme, relevé avant tout déplacement
		local tipLocal = POINTE * s
		local expectTip = baseA * W * tipLocal
		local actualTip = vm.Handle.CFrame * (CFrame.new(lh.Position * s) * lh.Rotation):Inverse() * tipLocal
		local m = {
			piste = TRACK,
			image = index - 1,
			pointe = (expectTip - actualTip).Magnitude,
			arme = angle(bande.CFrame, vm.Handle.CFrame),
			pupille = angle(iris.CFrame, vm.OeilIris.CFrame),
			-- pièces soudées au manche (rendu réel de la lame, pas seulement le joint mesuré)
			soudure = math.max(
				(lameA.Position - vm.LameFace.Position).Magnitude,
				(globeA.Position - vm.OeilGlobe.Position).Magnitude,
				(corneeA.Position - vm.OeilCornee.Position).Magnitude
			),
			vue = angle(baseA, baseB),
			bras_pos = 0,
			bras_ang = 0,
		}
		for _, side in { "Right", "Left" } do
			for seg, name in { upper = "UpperArm", lower = "LowerArm" } do
				local want, got = armsA[side .. seg].CFrame, vm:FindFirstChild(side .. name, true).CFrame
				m.bras_pos = math.max(m.bras_pos, (want.Position - got.Position).Magnitude)
				m.bras_ang = math.max(m.bras_ang, angle(want, got))
			end
		end
		for k in worst do
			worst[k] = math.max(worst[k], m[k])
		end
		Http:GetAsync(BASE .. "/mesure?d=" .. Http:UrlEncode(Http:JSONEncode(m)))
		if CAPTURE then
			local name = string.format("%s_%%s_%04d", TRACK, index - 1)
			show(partsB, false)
			show(partsA, true)
			cam.CFrame = baseA * CFrame.Angles(0, 0, math.pi)
			task.wait(captured == 0 and 4 or SETTLE)
			local okA = Http:GetAsync(BASE .. "/shot?name=" .. string.format(name, "A"))
			show(partsA, false)
			show(partsB, true)
			cam.CFrame = baseB * CFrame.Angles(0, 0, math.pi)
			task.wait(SETTLE)
			local okB = Http:GetAsync(BASE .. "/shot?name=" .. string.format(name, "B"))
			if not (string.find(okA, '"ok": 1') and string.find(okB, '"ok": 1')) then
				failure = index - 1
				break
			end
		end
		captured += 1
	end
	track:Stop(0)
	restore()
	print(
		string.format(
			"[miasma_preuve] %s images=%d echec=%s pointe=%.4f arme=%.3f pupille=%.3f soudure=%.4f bras_pos=%.4f bras_ang=%.3f vue=%.4f viewport=%s",
			TRACK,
			captured,
			tostring(failure),
			worst.pointe,
			worst.arme,
			worst.pupille,
			worst.soudure,
			worst.bras_pos,
			worst.bras_ang,
			worst.vue,
			tostring(cam.ViewportSize)
		)
	)
end

task.spawn(function()
	local ok, err = pcall(render)
	if not ok then
		print("[miasma_preuve] erreur " .. tostring(err))
		restore()
	end
end)
return "preuve lancée : " .. TRACK
