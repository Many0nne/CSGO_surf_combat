-- thin_arms_studio_render.luau
-- À coller dans `execute_luau` (mode Edit), pendant que tools/anim/capture_server.py sert le JSON de
-- tools/anim/thin_arms_shots.py (CAPTURE_PORT=34990, seul port local autorisé pour le MCP). Pour chaque prise, pose des
-- clones figés des modèles sources (« jeu:<Nom> » = ReplicatedStorage.ViewModels.<Nom> : arme et anciens bras ;
-- « rig:ArmsTestRig » = ReplicatedStorage.ViewModels.ArmsTestRig : bras fins) devant une caméra au FOV du jeu, puis
-- capture la fenêtre : même cadrage pour l'avant et l'après (#680). Le dossier des captures doit exister.
-- Tourne dans un task.spawn ; le bilan s'écrit dans l'attribut ThinArmsRender de Workspace (get_console_output peut
-- expirer sur une longue sortie). Les prises de `FIRST` à `LAST` (ordre alphabétique) seulement, pour découper un long
-- rendu en appels courts.

local GAME_FOV = 90 -- CameraConfig.DEFAULT_FOV
local BASE = "http://localhost:34990"
local FIRST, LAST = 1, math.huge
-- Skin posé sur l'arme (« jeu:<Nom> ») : nom d'un dossier de ReplicatedStorage.Skins.<Nom>, ou nil pour le modèle nu
-- (#712 : skin `zone`, manche clair, celui de la capture de l'utilisateur)
local SKIN = nil

local Http = game:GetService("HttpService")
local cam = workspace.CurrentCamera

-- Cette méthode permet de retrouver le modèle source d'une clé de prise (« jeu:AWP », « rig:ArmsTestRig »).
local function source(key)
	local _, name = string.match(key, "^(%a+):(.+)$")
	return game:GetService("ReplicatedStorage").ViewModels[name]
end

-- Cette méthode permet de cloner un viewmodel en pièces ancrées, sans joints ni effets (l'émetteur de la flamme du
-- canon émettrait des points en mode Edit), prêtes à être posées.
local function frozenClone(template, parent)
	local clone = template:Clone()
	for _, d in clone:GetDescendants() do
		if
			d:IsA("JointInstance")
			or d:IsA("WeldConstraint")
			or d:IsA("Animation")
			or d:IsA("Sound")
			or d:IsA("PackageLink")
			or d:IsA("ParticleEmitter")
		then
			d:Destroy()
		end
	end
	for _, d in clone:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
		end
	end
	clone.Parent = parent
	return clone
end

-- Cette méthode permet de poser les SurfaceAppearance d'un skin sur le clone d'une arme lorsque SKIN est donné (une par
-- pièce couverte, comme WeaponSkins.apply ; les autres pièces gardent celle d'origine).
local function applySkin(clone, viewmodelName)
	local skins = game:GetService("ReplicatedStorage"):FindFirstChild("Skins")
	local folder = SKIN and skins and skins:FindFirstChild(viewmodelName) and skins[viewmodelName]:FindFirstChild(SKIN)
	assert(not SKIN or folder, "skin introuvable : " .. tostring(SKIN))
	if not folder then
		return
	end
	for _, appearance in folder:GetChildren() do
		local part = clone:FindFirstChild(appearance.Name, true)
		if part then
			for _, c in part:GetChildren() do
				if c:IsA("SurfaceAppearance") then
					c:Destroy()
				end
			end
			appearance:Clone().Parent = part
		end
	end
end

-- Cette méthode permet de rendre et capturer les prises, puis de remettre la caméra et de tout supprimer.
local function render()
	local savedCF, savedFov, savedType = cam.CFrame, cam.FieldOfView, cam.CameraType
	local folder = Instance.new("Folder")
	folder.Name = "__ThinArmsPreview"
	folder.Archivable = false
	folder.Parent = workspace
	local camCF = CFrame.new(0, 3000, 0) -- loin de la map : fond uni
	cam.CameraType = Enum.CameraType.Scriptable
	cam.CFrame = camCF
	cam.FieldOfView = GAME_FOV
	local captured, failure = 0, nil
	local ok, err = pcall(function()
		local shots = Http:JSONDecode(Http:GetAsync(BASE .. "/frames"))
		local ids = {}
		for id in shots do
			table.insert(ids, id)
		end
		table.sort(ids)
		local clones = {}
		for index, id in ids do
			if index >= FIRST and index <= LAST then
				for key in shots[id].sources do
					if not clones[key] then
						clones[key] = frozenClone(source(key), folder)
						local kind, name = string.match(key, "^(%a+):(.+)$")
						if kind == "jeu" then
							applySkin(clones[key], name)
						end
					end
				end
			end
		end
		local first = true
		for index, id in ids do
			if index < FIRST or index > LAST then
				continue
			end
			local shot = shots[id]
			for key, clone in clones do
				local pieces = shot.sources[key]
				for _, d in clone:GetDescendants() do
					if d:IsA("BasePart") then
						-- pièce non posée (autre clone, racine, articulation, main invisible) : hors champ
						local values = pieces and pieces[d.Name]
						d.CFrame = if values then camCF * CFrame.new(table.unpack(values)) else CFrame.new(0, -10000, 0)
					end
				end
			end
			task.wait(if first then 2 else 0.25)
			first = false
			local reply = Http:GetAsync(BASE .. "/shot?name=" .. Http:UrlEncode(id))
			if not string.find(reply, '"ok": 1') then
				failure = id
				break
			end
			captured += 1
		end
	end)
	cam.CFrame, cam.FieldOfView, cam.CameraType = savedCF, savedFov, savedType
	folder:Destroy()
	workspace:SetAttribute(
		"ThinArmsRender",
		string.format(
			"captures=%d echec=%s err=%s viewport=%s",
			captured,
			tostring(failure),
			tostring(err),
			tostring(cam.ViewportSize)
		)
	)
end

workspace:SetAttribute("ThinArmsRender", "en cours")
task.spawn(render)
return "rendu lancé"
