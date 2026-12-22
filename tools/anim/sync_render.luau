-- sync_render.luau
-- Rendu de jugement sans HTTP (#714), côté Studio du mode de secours de tools/anim/sync_capture.py : à coller dans
-- `execute_luau` (mode Edit) quand le port 34990 est pris par une autre tâche. Les poses viennent de Rojo : copier le JSON
-- de poses (même format que celui de capture_server.py : { id = { Piece = {x, y, z, r00..r22} } }, repère caméra) dans
-- `src/shared/__Poses.json` du worktree (devenu ModuleScript `ReplicatedStorage.Shared.__Poses`), puis le SUPPRIMER avant
-- le commit. Même scène que chain_render.luau (scène retournée de 180°, fond gris, sans skin).
-- Chaque pose est tenue HOLD secondes, avec un cadre `CoreGui` dont la couleur code l'index de l'image i (0 = première
-- id dans l'ordre alphabétique) : R = 20 + 3 * (i % 72), G = 0, B = 60 + 6 * (i // 72). Cadre en (MARK_X, MARK_Y) dans le
-- viewport (à MARK_X, MARK_Y du coin bas droit, donc recouvert par redresser.py) : donner à sync_capture.py un pixel
-- de ce cadre, en coordonnées de la fenêtre Studio (mesuré le 21/12 : fenêtre 1938 x 1038 -> cadre centré en 1574,890).
-- Le rendu tourne dans un task.spawn : lire « [sync_render] » dans la console.

local VIEWMODEL = "Karambit"
local GAME_FOV = 90
local HOLD = 0.45
local START_DELAY = 2
local MARK_X, MARK_Y, MARK_SIZE = 20, 20, 40
local FIST_SIZE = Vector3.new(0.9, 1.0, 1.0)
local NEUTRAL_LIGHT = {
	ClockTime = 13,
	Brightness = 2,
	Ambient = Color3.fromRGB(150, 150, 150),
	OutdoorAmbient = Color3.fromRGB(150, 150, 150),
	ColorShift_Top = Color3.new(0, 0, 0),
	ColorShift_Bottom = Color3.new(0, 0, 0),
	ExposureCompensation = 0,
}

local Lighting = game:GetService("Lighting")
local CoreGui = game:GetService("CoreGui")
local cam = workspace.CurrentCamera
local template = game:GetService("ReplicatedStorage").ViewModels[VIEWMODEL]

-- Cette fonction permet de lister les pièces soudées à la Handle avec leur décalage, lorsque les poses ne posent que la Handle.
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

-- Cette fonction permet de peindre le clone en aplats sans skin : couteau gris foncé, bras gris moyen.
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

-- Cette fonction permet de rendre la couleur qui code l'index d'une image dans le cadre repère.
local function markColor(index)
	return Color3.fromRGB(20 + 3 * (index % 72), 0, 60 + 6 * (index // 72))
end

-- Cette fonction permet de tenir chaque pose HOLD secondes avec son repère, puis de tout remettre en place (caméra,
-- éclairage, repère), même si une pose échoue.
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
	local gui = Instance.new("ScreenGui")
	gui.Name = "__SyncMark"
	gui.IgnoreGuiInset = true
	local mark = Instance.new("Frame")
	mark.Size = UDim2.fromOffset(MARK_SIZE, MARK_SIZE)
	mark.AnchorPoint = Vector2.new(1, 1) -- coin bas droit du viewport : après redressement, il tombe sous le recouvrement
	mark.Position = UDim2.new(1, -MARK_X, 1, -MARK_Y)
	mark.BorderSizePixel = 0
	mark.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	mark.Parent = gui
	local shown, total = 0, 0
	local ok, err = pcall(function()
		gui.Parent = CoreGui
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
		local fist = Instance.new("Part")
		fist.Name = "Poing"
		fist.Size = FIST_SIZE
		fist.Anchored = true
		fist.CanCollide = false
		fist.CastShadow = false
		fist.Material = Enum.Material.SmoothPlastic
		fist.Color = Color3.fromRGB(150, 108, 84)
		fist.Parent = clone
		local camCF = CFrame.new(0, 3000, 0)
		local back = Instance.new("Part")
		back.Name = "Fond"
		back.Size = Vector3.new(2048, 2048, 1)
		back.Anchored = true
		back.CanCollide = false
		back.CastShadow = false
		back.Material = Enum.Material.SmoothPlastic
		back.Color = Color3.fromRGB(205, 205, 208)
		back.CFrame = camCF * CFrame.new(0, 0, -200)
		back.Parent = folder
		folder.Parent = workspace

		cam.CameraType = Enum.CameraType.Scriptable
		cam.CFrame = camCF -- Studio ignore le roulis en mode Edit : on retourne la scène, pas la caméra
		cam.FieldOfView = GAME_FOV
		local flip = CFrame.Angles(0, 0, math.pi)

		local welded = weldedToHandle(template)
		local frames = require(game:GetService("ReplicatedStorage").Shared.__Poses:Clone()) -- clone : require met le module en cache
		local ids = {}
		for id in frames do
			table.insert(ids, id)
		end
		-- ids numériques triés comme des nombres (« 2 » avant « 10 »), sinon par ordre alphabétique
		table.sort(ids, function(a, b)
			local na, nb = tonumber(a), tonumber(b)
			if na and nb then
				return na < nb
			end
			return a < b
		end)
		total = #ids
		print("[sync_render] ordre : " .. table.concat(ids, ","))
		task.wait(START_DELAY)
		for index, id in ids do
			fist.Transparency = if frames[id].Poing then 0 else 1
			for name, values in frames[id] do
				clone:FindFirstChild(name, true).CFrame = camCF * flip * CFrame.new(table.unpack(values))
			end
			for name, offset in welded do
				clone:FindFirstChild(name, true).CFrame = clone.Handle.CFrame * offset
			end
			mark.BackgroundColor3 = markColor(index - 1)
			task.wait(HOLD)
			shown += 1
		end
	end)
	gui:Destroy()
	cam.CFrame, cam.FieldOfView, cam.CameraType = savedCF, savedFov, savedType
	folder:Destroy()
	for _, d in hidden do
		d.Parent = Lighting
	end
	for name, value in savedLight do
		Lighting[name] = value
	end
	print("[sync_render] poses=" .. shown .. "/" .. total .. " erreur=" .. tostring(not ok and err or nil))
end

task.spawn(render)
return "rendu lancé"
