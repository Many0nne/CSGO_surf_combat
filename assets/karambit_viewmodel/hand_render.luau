-- hand_render.luau
-- Rendu de jugement de la main gantée du karambit (#695, M1) : à coller dans `execute_luau` (mode Edit), pendant que
-- tools/anim/capture_server.py tourne sur le port 34990 avec le JSON de `hand_rig.py studio`.
-- La main n'est publiée nulle part : ses pièces sont des EditableMesh construites ici à partir des triangles servis
-- (`__mesh_<variante>`), puis converties en MeshPart le temps du rendu.
-- Sans skin (couteau gris foncé uni), bras et main de la couleur des bras fins, fond gris clair, éclairage neutre.
-- Caméra retournée de 180° autour de l'axe de visée (notification Rojo dans un coin vide) : redresser les captures.
-- Le rendu tourne dans un task.spawn : l'appel MCP rend la main tout de suite ; lire « [hand_render] » dans la console.

local VIEWMODEL = "Karambit"
local GAME_FOV = 90
local BASE = "http://localhost:34990"
local SETTLE = 0.15
local FIRST_SETTLE = 1.5
local SKIN = Color3.fromRGB(204, 142, 105) -- CharacterConfig.SKIN_COLOR, couleur des bras fins
local KNIFE = Color3.fromRGB(28, 28, 32)
local NEUTRAL_LIGHT = {
	ClockTime = 13,
	Brightness = 2,
	Ambient = Color3.fromRGB(150, 150, 150),
	OutdoorAmbient = Color3.fromRGB(150, 150, 150),
	ColorShift_Top = Color3.new(0, 0, 0),
	ColorShift_Bottom = Color3.new(0, 0, 0),
	ExposureCompensation = 0,
}

local AssetService = game:GetService("AssetService")
local Http = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local cam = workspace.CurrentCamera
local template = game:GetService("ReplicatedStorage").ViewModels[VIEWMODEL]

-- Cette méthode permet de lister les pièces soudées à la Handle avec leur décalage, lorsque le JSON ne pose que la Handle.
local function weldedToHandle(model)
	local parts = {}
	for _, d in model:GetDescendants() do
		if d:IsA("WeldConstraint") or d:IsA("Weld") then
			local other = if d.Part0 == model.Handle then d.Part1 elseif d.Part1 == model.Handle then d.Part0 else nil
			if other then
				parts[other.Name] = model.Handle.CFrame:ToObjectSpace(other.CFrame)
			end
		end
	end
	return parts
end

-- Cette méthode permet de construire une MeshPart depuis une soupe de triangles (sommets non partagés : faces planes).
local function buildPiece(name, flat)
	local mesh = AssetService:CreateEditableMesh()
	for i = 1, #flat, 9 do
		local a = mesh:AddVertex(Vector3.new(flat[i], flat[i + 1], flat[i + 2]))
		local b = mesh:AddVertex(Vector3.new(flat[i + 3], flat[i + 4], flat[i + 5]))
		local c = mesh:AddVertex(Vector3.new(flat[i + 6], flat[i + 7], flat[i + 8]))
		mesh:AddTriangle(a, b, c)
	end
	local part = AssetService:CreateMeshPartAsync(Content.fromObject(mesh))
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = SKIN
	return part
end

-- Cette méthode permet de retirer les skins et de peindre le clone en aplats : couteau gris foncé, bras couleur peau.
local function paintPlain(clone)
	for _, d in clone:GetDescendants() do
		if d:IsA("SurfaceAppearance") or d:IsA("Decal") or d:IsA("Texture") then
			d:Destroy()
		end
	end
	for _, d in clone:GetDescendants() do
		if d:IsA("BasePart") then
			local arm = string.sub(d.Name, 1, 5) == "Right" or string.sub(d.Name, 1, 4) == "Left"
			d.Material = Enum.Material.SmoothPlastic
			d.Color = if arm then SKIN else KNIFE
			if d:IsA("MeshPart") then
				d.TextureID = ""
			end
		end
	end
end

-- Cette méthode permet de rendre et capturer toutes les vues servies, puis de tout remettre en place (caméra,
-- éclairage), même si une vue échoue.
local function render()
	local savedCF, savedFov, savedType = cam.CFrame, cam.FieldOfView, cam.CameraType
	local hidden = {}
	for _, d in Lighting:GetChildren() do
		if d:IsA("Atmosphere") or d:IsA("PostEffect") or d:IsA("Sky") or d:IsA("Clouds") then
			table.insert(hidden, d)
			d.Parent = nil
		end
	end
	local savedLight = {}
	for name, value in NEUTRAL_LIGHT do
		savedLight[name] = Lighting[name]
		Lighting[name] = value
	end
	local folder = Instance.new("Folder")
	folder.Name = "__AnimPreview"
	folder.Archivable = false
	local captured, failure = 0, nil
	local ok, err = pcall(function()
		local frames = Http:JSONDecode(Http:GetAsync(BASE .. "/frames"))
		local clone = template:Clone()
		for _, d in clone:GetDescendants() do
			if
				d:IsA("Motor6D")
				or d:IsA("WeldConstraint")
				or d:IsA("Weld")
				or d:IsA("LuaSourceContainer")
				or d:IsA("Animation")
				or d:IsA("Sound")
			then
				d:Destroy()
			end
		end
		paintPlain(clone)
		clone.Parent = folder
		for _, d in clone:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored = true
				d.CanCollide = false
				d.CastShadow = false
			end
		end
		local forearm = clone:FindFirstChild("RightLowerArm", true)
		local forearmSize = forearm.Size
		-- pièces de la main, par variante, rangées hors champ quand la vue ne les montre pas
		local pieces = {}
		for key, meshes in frames do
			local variant = string.match(key, "^__mesh_(%w+)$")
			if variant then
				pieces[variant] = {}
				for name, mesh in meshes do
					local part = buildPiece(name, mesh.v)
					part.Parent = folder
					pieces[variant][name] = part
				end
			end
		end
		local camCF = CFrame.new(0, 3000, 0)
		local back = Instance.new("Part")
		back.Name = "Fond"
		back.Size = Vector3.new(2048, 2048, 1)
		back.Anchored = true
		back.CanCollide = false
		back.CastShadow = false
		back.Material = Enum.Material.SmoothPlastic
		back.Color = Color3.fromRGB(205, 205, 208)
		back.Parent = folder
		folder.Parent = workspace

		cam.CameraType = Enum.CameraType.Scriptable
		cam.FieldOfView = GAME_FOV

		local welded = weldedToHandle(template)
		local ids = {}
		for id in frames do
			if string.sub(id, 1, 2) ~= "__" then
				table.insert(ids, id)
			end
		end
		table.sort(ids)
		local parked = CFrame.new(0, -5000, 0)
		for index, id in ids do
			local frame = frames[id]
			local view = if frame.__view then camCF * CFrame.new(table.unpack(frame.__view)) else camCF
			cam.CFrame = view * CFrame.Angles(0, 0, math.pi)
			back.CFrame = view * CFrame.new(0, 0, -200)
			for _, set in pieces do
				for _, part in set do
					part.CFrame = parked
				end
			end
			forearm.Size = forearmSize - Vector3.new(0, frame.__cut or 0, 0)
			for name, values in frame do
				if string.sub(name, 1, 2) ~= "__" then
					local target = (pieces[frame.__v] and pieces[frame.__v][name]) or clone:FindFirstChild(name, true)
					target.CFrame = camCF * CFrame.new(table.unpack(values))
				end
			end
			for name, offset in welded do
				clone:FindFirstChild(name, true).CFrame = clone.Handle.CFrame * offset
			end
			task.wait(index == 1 and FIRST_SETTLE or SETTLE)
			local reply = Http:GetAsync(BASE .. "/shot?name=" .. id)
			if not string.find(reply, '"ok": 1') then
				failure = id
				break
			end
			captured += 1
		end
	end)
	cam.CFrame, cam.FieldOfView, cam.CameraType = savedCF, savedFov, savedType
	folder:Destroy()
	for _, d in hidden do
		d.Parent = Lighting
	end
	for name, value in savedLight do
		Lighting[name] = value
	end
	print(
		"[hand_render] captures="
			.. captured
			.. " echec="
			.. tostring(failure)
			.. " erreur="
			.. tostring(not ok and err or nil)
			.. " viewport="
			.. tostring(cam.ViewportSize)
	)
end

task.spawn(render)
return "rendu lancé"
