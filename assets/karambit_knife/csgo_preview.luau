--!nocheck
-- csgo_preview.luau
-- Aperçu Studio du karambit CS:GO sans rien publier (#695) : lancé par `execute_luau` (mode Edit, commande dans
-- csgo_preview.py), pendant que tools/anim/capture_server.py sert le JSON de csgo_preview.py (port 34990). Meshs en EditableMesh et cartes en
-- EditableImage, posés à la place du couteau d'un clone du viewmodel, caméra du jeu (FOV 90) dos au soleil.
-- Tourne dans un task.spawn : lire « [csgo_preview] » dans la console. Le dossier d'aperçu et la caméra sont rétablis.

local BASE = "http://localhost:34990"
local AssetService = game:GetService("AssetService")
local Encoding = game:GetService("EncodingService")
local Http = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local cam = workspace.CurrentCamera
local template = game:GetService("ReplicatedStorage").ViewModels.Karambit

-- Cette méthode permet de décompresser un bloc servi (base64 puis zstd) en buffer.
local function unpackData(text)
	return Encoding:DecompressBuffer(Encoding:Base64Decode(buffer.fromstring(text)), Enum.CompressionAlgorithm.Zstd)
end

-- Cette méthode permet de construire une MeshPart depuis 8 flottants par coin (position, normale, uv), en rendant la main
-- à Studio toutes les 1 500 faces.
local function buildPart(name, mesh)
	local b, em = unpackData(mesh.data), AssetService:CreateEditableMesh()
	for t = 0, mesh.tris - 1 do
		local v, n, u = {}, {}, {}
		for k = 0, 2 do
			local o = (t * 3 + k) * 32
			local f = function(i)
				return buffer.readf32(b, o + 4 * i)
			end
			v[k + 1] = em:AddVertex(Vector3.new(f(0), f(1), f(2)))
			n[k + 1] = em:AddNormal(Vector3.new(f(3), f(4), f(5)))
			u[k + 1] = em:AddUV(Vector2.new(f(6), f(7)))
		end
		local face = em:AddTriangle(v[1], v[2], v[3])
		em:SetFaceNormals(face, n)
		em:SetFaceUVs(face, u)
		if t % 1500 == 1499 then
			task.wait()
		end
	end
	local part = AssetService:CreateMeshPartAsync(Content.fromObject(em))
	part.Name = name
	return part
end

local images = {}

-- Cette méthode permet de créer la SurfaceAppearance d'une matière depuis ses quatre cartes servies.
local function buildLook(maps, mat)
	local content = {}
	for key, kind in { ColorMap = "Color", NormalMap = "Normal", RoughnessMap = "Rough", MetalnessMap = "Metal" } do
		local m = maps[mat .. "_" .. kind]
		local image = AssetService:CreateEditableImage({ Size = Vector2.new(m.size, m.size) })
		image:WritePixelsBuffer(Vector2.zero, image.Size, unpackData(m.data))
		table.insert(images, image)
		content[key] = Content.fromObject(image)
		task.wait()
	end
	return AssetService:CreateSurfaceAppearanceAsync(content)
end

-- Cette méthode permet de figer une pièce d'aperçu : ancrée, sans collision ni contour de survol.
local function freeze(part)
	part.Anchored = true
	part.CanCollide = false
	part.CastShadow = false
	part.Locked = true
end

-- Cette méthode permet de construire les deux couteaux, de capturer chaque vue, puis de tout remettre en place.
local function run()
	local saved = { cam.CFrame, cam.FieldOfView, cam.CameraType, Lighting.ClockTime }
	local folder = Instance.new("Folder")
	folder.Name = "__KarambitPreview"
	folder.Archivable = false
	local ok, err = pcall(function()
		local data = Http:JSONDecode(Http:GetAsync(BASE .. "/frames"))
		local clone = template:Clone()
		local root = clone.HumanoidRootPart
		local rel, old = {}, {}
		for _, d in clone:GetDescendants() do
			if d:IsA("BasePart") then
				rel[d] = root.CFrame:ToObjectSpace(d.CFrame)
			end
		end
		for _, d in clone:GetDescendants() do
			if d:IsA("JointInstance") or d:IsA("WeldConstraint") or d:IsA("LuaSourceContainer") then
				d:Destroy()
			elseif d:IsA("BasePart") then
				freeze(d)
			end
		end
		local grip = rel[clone.Handle]
		for _, name in { "Blade", "Frame", "Handle", "HandleStuds" } do
			old[name] = clone:FindFirstChild(name, true)
		end
		local looks, new = {}, {}
		for _, mat in { "BLADE", "GRIP" } do
			looks[mat] = buildLook(data.maps, mat)
		end
		for name, mesh in data.meshes do
			local part = buildPart(name, mesh)
			freeze(part)
			looks[mesh.mat]:Clone().Parent = part
			new[name] = { part = part, at = CFrame.new(table.unpack(mesh.at)) }
			part.Parent = folder
		end
		clone.Parent = folder
		folder.Parent = workspace
		cam.CameraType = Enum.CameraType.Scriptable
		local eye = Vector3.new(16, 4000, 3313) -- au-dessus de tout décor
		local parked = CFrame.new(0, -400, 0)
		-- profil : face A (−x) tournée vers la caméra, pointe à gauche, dos en haut
		local profile = CFrame.fromMatrix(Vector3.new(-0.33, 0.25, -2.6), -Vector3.zAxis, Vector3.yAxis, Vector3.xAxis)
		local views = {
			{ "temoin_debut", 90, grip, true, true },
			{ "jeu_ancien", 90, grip, false, true },
			{ "jeu_nouveau_seul", 90, grip, true, false },
			{ "profil_nouveau", 50, profile, true, false },
			{ "profil_ancien", 50, profile, false, false },
			{ "gros_plan_lame", 22, profile * CFrame.new(0, 0.05, 1.48), true, false },
			{ "gros_plan_manche", 22, profile * CFrame.new(0, -0.25, 0.36), true, false },
			-- lumière : même profil, soleil du jeu de côté (lacet de la vue), puis soleil haut (13 h)
			{ "lumiere_gauche", 50, profile, true, false, 60 },
			{ "lumiere_droite", 50, profile, true, false, -60 },
			{ "lumiere_haute", 50, profile, true, false, 0, 13 },
			{ "jeu_haute", 90, grip, true, true, 0, 13 },
			-- repos : soleil du jeu dans le dos, puis aux points d'apparition des maps, dans leur orientation. En dernier :
			-- les cartes d'une EditableImage peuvent s'afficher plusieurs secondes après la pose (manche en miroir rose sinon)
			{ "jeu_nouveau", 90, grip, true, true },
			{ "jeu_cote", 90, grip, true, true, 90 },
			{ "jeu_face", 90, grip, true, true, 180 },
			{ "jeu_Dizzy", 90, grip, true, true, "FFA01" },
			{ "jeu_Radoub", 90, grip, true, true, "FFA02" },
			{ "jeu_Ski2", 90, grip, true, true, "CT58" },
		}
		for i, view in views do
			local name, fov, knife, isNew, arms, yaw, clock = table.unpack(view)
			local low = Vector3.new(-0.917, 0, -0.399) -- soleil du jeu (17,9 h), ramené à l'horizontale
			local game90 = CFrame.lookAt(eye, eye - low) * CFrame.Angles(0, math.rad(tonumber(yaw) or 0), 0)
			if type(yaw) == "string" then
				local map = workspace.Maps[string.sub(name, 5)]
				game90 = map:FindFirstChild("GroundSpawns", true)[yaw].CFrame + Vector3.new(0, 5, 0)
			end
			Lighting.ClockTime = clock or saved[4]
			cam.FieldOfView = fov
			cam.CFrame = game90
			for part, cf in rel do
				if part.Parent then
					part.CFrame = if arms then game90 * cf else parked
				end
			end
			for _, part in old do
				part.CFrame = if isNew then parked else game90 * knife * grip:ToObjectSpace(rel[part])
			end
			for _, piece in new do
				piece.part.CFrame = if isNew then game90 * knife * piece.at else parked
			end
			task.wait(if i == 1 then 3 elseif clock or type(yaw) == "string" then 1.5 else 0.6)
			Http:GetAsync(BASE .. "/shot?name=" .. name)
		end
	end)
	cam.CFrame, cam.FieldOfView, cam.CameraType, Lighting.ClockTime = table.unpack(saved)
	folder:Destroy()
	for _, image in images do
		image:Destroy() -- budget mémoire des EditableImage de Studio
	end
	_G.KPreview = `fin {ok} {err} viewport {cam.ViewportSize} heure {Lighting.ClockTime}`
	print("[csgo_preview]", _G.KPreview)
end

task.spawn(run)
return "aperçu lancé"
