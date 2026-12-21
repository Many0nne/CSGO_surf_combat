-- chain_render.luau
-- Rendu de jugement des pistes du karambit (#695) : à coller dans `execute_luau` (mode Edit), pendant que
-- tools/anim/capture_server.py tourne sur le port 34990 avec le JSON de chain_fit.py (pièces par image, repère caméra).
-- Sans skin (couteau gris foncé uni, bras gris ardoise, poing provisoire brun), fond gris clair, Atmosphere et effets coupés le temps du rendu.
-- Les images qui portent une pièce `Poing` montrent le poing provisoire (bloc à l'échelle du gant) ; les autres non.
-- Scène retournée de 180° autour de l'axe de visée (pas la caméra : Studio ignore son roulis en mode Edit) : la
-- notification du plugin Rojo (coin bas droit du viewport) tombe dans un coin vide après redressement des captures
-- (`tools/anim/redresser.py`).
-- Le rendu tourne dans un task.spawn : l'appel MCP rend la main tout de suite ; lire « [chain_render] » dans la console.

local VIEWMODEL = "Karambit"
local GAME_FOV = 90
local BASE = "http://localhost:34990"
local SETTLE = 0.12
local FIRST_SETTLE = 1.5
local FIST_SIZE = Vector3.new(0.9, 1.0, 1.0)
-- true : garder les textures du modèle (SurfaceAppearance du couteau, couleur des bras) pour juger le plat de la lame
local KEEP_SKIN = false
-- Éclairage neutre le temps du rendu (la map est au crépuscule) ; les valeurs d'origine sont remises à la fin.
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

-- Cette méthode permet de retirer les skins et de peindre le clone en aplats : couteau gris foncé, bras gris moyen.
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
			d.Color = if arm then Color3.fromRGB(78, 82, 96) else Color3.fromRGB(28, 28, 32)
			if d:IsA("MeshPart") then
				d.TextureID = ""
			end
		end
	end
end

-- Cette méthode permet de rendre et capturer toutes les images servies par capture_server.py, puis de tout remettre en
-- place (caméra, éclairage), même si une image échoue.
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
		if not KEEP_SKIN then
			paintPlain(clone)
		end
		clone.Parent = folder
		for _, d in clone:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored = true
				d.CanCollide = false
				d.CastShadow = false
			end
		end
		local fist = Instance.new("Part")
		fist.Name = "Poing"
		fist.Size = FIST_SIZE
		fist.Anchored = true
		fist.CanCollide = false
		fist.CastShadow = false
		fist.Material = Enum.Material.SmoothPlastic
		fist.Color = Color3.fromRGB(150, 108, 84) -- teinte distincte du bras : le poing provisoire se lit d'un coup d'œil
		fist.Parent = clone
		local camCF = CFrame.new(0, 3000, 0)
		local back = Instance.new("Part")
		back.Name = "Fond"
		back.Size = Vector3.new(2048, 2048, 1) -- taille maximale d'une Part : à 200 studs, elle couvre tout le champ
		back.Anchored = true
		back.CanCollide = false
		back.CastShadow = false
		back.Material = Enum.Material.SmoothPlastic
		back.Color = Color3.fromRGB(205, 205, 208)
		back.CFrame = camCF * CFrame.new(0, 0, -200)
		back.Parent = folder
		folder.Parent = workspace

		cam.CameraType = Enum.CameraType.Scriptable
		cam.CFrame = camCF -- Studio ignore le roulis en mode Edit : c'est la scène qu'on retourne (flip), pas la caméra
		cam.FieldOfView = GAME_FOV
		local flip = CFrame.Angles(0, 0, math.pi)

		local welded = weldedToHandle(template)
		local frames = Http:JSONDecode(Http:GetAsync(BASE .. "/frames"))
		local ids = {}
		for id in frames do
			table.insert(ids, id)
		end
		table.sort(ids)
		for index, id in ids do
			fist.Transparency = if frames[id].Poing then 0 else 1
			for name, values in frames[id] do
				clone:FindFirstChild(name, true).CFrame = camCF * flip * CFrame.new(table.unpack(values))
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
		"[chain_render] captures="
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
