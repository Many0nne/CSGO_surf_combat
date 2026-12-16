-- build.luau (#694) : viewmodel MIASMA, Tool, et une KeyframeSequence par piste, à partir de l'export de
-- `export_anims.py` (poses image par image dans l'espace caméra) et du modèle publié (`roblox/export/Miasma.rbxm`).
--
-- Rig : `HumanoidRootPart` (PrimaryPart, ancrée, sur la caméra) → `FakeCamera` (identité) → `Handle` (le manche, pièce
-- `Bande` du modèle renommée : le 3P a besoin d'une `Handle`) ; les autres pièces de l'arme sont soudées à `Handle`,
-- sauf la pupille (`OeilIris`, Motor6D `Pupille` autour de `PivotOeil`, et `OeilCornee` soudée à l'iris). Bras fins du
-- jeu (`tools/anim/ThinArms.luau`) : `<Côté>Shoulder` (FakeCamera → bras), `<Côté>Elbow`, `<Côté>Wrist` (main invisible,
-- jamais animée). La pose de construction est la tenue R2 : Transform identité partout au repos.
--
-- Chaque image d'une piste donne les CFrames (espace caméra) de l'arme, de la pupille et des segments de bras ; la Pose
-- de chaque Motor6D est sa Transform, C0⁻¹ · Part0⁻¹ · Part1 · C1 (ThinArms.transform). Un marqueur qui ne tombe pas
-- sur une image reçoit sa propre keyframe, interpolée linéairement comme Roblox le fait entre deux keyframes : la
-- lecture ne change pas et le marqueur part à son instant exact.
--
-- Usage (racine du worktree, Studio déconnecté de ce serveur Rojo si l'on écrit dans assets/rbx) :
--   bash assets/miasma_viewmodel/build.sh            (prépare les sources en XML, puis lance ce script)
--   lune run assets/miasma_viewmodel/build.luau <sources> <export> <viewmodel.rbxm> <tool.rbxm>
-- <sources> : dossier contenant miasma_src.rbxmx (Miasma.rbxm), karambit_vm.rbxmx et karambit_tool.rbxmx.

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local ThinArms = require("../../tools/anim/ThinArms")

local CFrame = roblox.CFrame
local Instance = roblox.Instance
local Vector3 = roblox.Vector3
local Enum = roblox.Enum

local PREFIX = "Miasma_"
local TRACKS = { "Idle", "Equip", "Shoot", "Shoot2", "Stab", "Inspect" }
local BANDE_CENTRE = Vector3.new(-0.0016, 0.7155, 0.0065) -- origine_roblox de la Bande (miasma.json)
local PIVOT_OEIL = Vector3.new(-0.066, -1.365, 0.02) -- repère PivotOeil (miasma.json)
local PUPILLE = { OeilIris = true, OeilCornee = true }
local ORIGIN = CFrame.new(0, 7, 0) -- caméra du modèle (comme les autres viewmodels de couteau)

local srcDir, exportDir, outVm, outTool = process.args[1], process.args[2], process.args[3], process.args[4]
assert(srcDir and exportDir and outVm and outTool, "usage : build.luau <sources> <export> <viewmodel.rbxm> <tool.rbxm>")

-- Transformations rigides en double précision : { x, y, z, r00, r01, r02, r10, …, r22 } (rotation par lignes, comme
-- CFrame:GetComponents). Les CFrame de Lune calculent en float32 : une Transform composée de plusieurs CFrame sortait
-- non orthonormée (diagonale à 1 - 2⁻¹⁶), que Roblox lit comme une rotation parasite de 0,3° près du repos (constaté en
-- E1 sur l'épaule gauche de l'Inspect). Tout le calcul des poses se fait donc en double, réorthonormé à l'écriture.
local D = {}

-- Cette méthode permet de lire les 12 composantes d'un CFrame lorsqu'on passe en double précision.
function D.of(c): { number }
	return { c:GetComponents() }
end

-- Cette méthode permet de construire une translation pure lorsqu'on décale un repère.
function D.trans(x: number, y: number, z: number): { number }
	return { x, y, z, 1, 0, 0, 0, 1, 0, 0, 0, 1 }
end

-- Cette méthode permet de composer deux transformations rigides (a puis b dans le repère de a).
function D.mul(a: { number }, b: { number }): { number }
	local r = table.create(12, 0)
	for i = 0, 2 do
		for j = 0, 2 do
			r[4 + i * 3 + j] = a[4 + i * 3] * b[4 + j] + a[5 + i * 3] * b[7 + j] + a[6 + i * 3] * b[10 + j]
		end
		r[1 + i] = a[1 + i] + a[4 + i * 3] * b[1] + a[5 + i * 3] * b[2] + a[6 + i * 3] * b[3]
	end
	return r
end

-- Cette méthode permet d'inverser une transformation rigide (rotation transposée).
function D.inv(a: { number }): { number }
	local r = table.create(12, 0)
	for i = 0, 2 do
		for j = 0, 2 do
			r[4 + i * 3 + j] = a[4 + j * 3 + i]
		end
	end
	for i = 0, 2 do
		r[1 + i] = -(r[4 + i * 3] * a[1] + r[5 + i * 3] * a[2] + r[6 + i * 3] * a[3])
	end
	return r
end

-- Cette méthode permet d'écrire une transformation en CFrame après réorthonormalisation (Gram-Schmidt sur les axes X
-- et Y, Z = X × Y) lorsqu'on pose une pièce ou une Pose.
function D.cf(a: { number }): any
	local x1, x2, x3 = a[4], a[7], a[10]
	local n = math.sqrt(x1 * x1 + x2 * x2 + x3 * x3)
	x1, x2, x3 = x1 / n, x2 / n, x3 / n
	local y1, y2, y3 = a[5], a[8], a[11]
	local d = x1 * y1 + x2 * y2 + x3 * y3
	y1, y2, y3 = y1 - d * x1, y2 - d * x2, y3 - d * x3
	n = math.sqrt(y1 * y1 + y2 * y2 + y3 * y3)
	y1, y2, y3 = y1 / n, y2 / n, y3 / n
	local z1, z2, z3 = x2 * y3 - x3 * y2, x3 * y1 - x1 * y3, x1 * y2 - x2 * y1
	return CFrame.new(a[1], a[2], a[3], x1, y1, z1, x2, y2, z2, x3, y3, z3)
end

-- Cette méthode permet de convertir 12 composantes (position puis rotation par lignes) en CFrame.
local function cf(list): any
	return D.cf(list)
end

local rig = serde.decode("json", fs.readFile(exportDir .. "/rig_miasma.json"))
local S = rig.scale
local rest = rig.repos

-- Modèle publié : pièces dans le repère de l'arme (origine = haut de la lame au milieu du manche), mises à l'échelle
local src = roblox.deserializeModel(fs.readFile(srcDir .. "/miasma_src.rbxmx"))[1]
local bande = src:FindFirstChild("Bande")
assert(bande, "pièce Bande absente du modèle publié")
local weaponOrigin = D.mul(D.of(bande.CFrame), D.trans(-BANDE_CENTRE.X, -BANDE_CENTRE.Y, -BANDE_CENTRE.Z))
local localOf = {} -- pièce → transformation dans le repère de l'arme, à l'échelle
for _, part in src:GetChildren() do
	if part:IsA("BasePart") then
		local l = D.mul(D.inv(weaponOrigin), D.of(part.CFrame))
		l[1], l[2], l[3] = l[1] * S, l[2] * S, l[3] * S
		localOf[if part.Name == "Bande" then "Handle" else part.Name] = l
	end
end
local PIV = { PIVOT_OEIL.X * S, PIVOT_OEIL.Y * S, PIVOT_OEIL.Z * S }

-- Cette méthode permet de calculer les transformations (espace caméra, double précision) de toutes les pièces d'une
-- image : arme (repère W), pupille tournée de P autour de PivotOeil, segments de bras ; calcul de studio_poses.luau.
local function partsOf(fr)
	local W = fr.W
	local P = { 0, 0, 0, table.unpack(fr.P) }
	local pupil = D.mul(D.mul(D.trans(PIV[1], PIV[2], PIV[3]), P), D.trans(-PIV[1], -PIV[2], -PIV[3]))
	local out = {}
	for name, l in localOf do
		out[name] = if PUPILLE[name] then D.mul(W, D.mul(pupil, l)) else D.mul(W, l)
	end
	for side, a in fr.arms do
		out[side .. "UpperArm"] = a.upper
		out[side .. "LowerArm"] = a.lower
		out[side .. "Hand"] = D.mul(a.lower, D.trans(0, -a.lower_len / 2 - ThinArms.SPEC.HAND_SIZE / 2, 0))
	end
	return out
end

-- Cette méthode permet de créer une pièce invisible du rig (racine, caméra) lorsqu'on construit le modèle.
local function hiddenPart(name: string, at, parent)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = Vector3.new(0.2, 0.2, 0.2)
	p.CFrame = at
	p.Transparency = 1
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Anchored = false
	p.Parent = parent
	return p
end

-- Construction dans la pose de repos (R2)
local model = Instance.new("Model")
model.Name = "Miasma"
local root = hiddenPart("HumanoidRootPart", ORIGIN, model)
root.Anchored = true
local fake = hiddenPart("FakeCamera", ORIGIN, model)
model.PrimaryPart = root
ThinArms.motor("FakeCamera", root, fake, ORIGIN).Parent = root
local humanoid = Instance.new("Humanoid")
humanoid.Parent = model
Instance.new("Animator").Parent = humanoid

-- sons de mêlée du Karambit (sortie, coup dans le vide, sur un joueur, sur un mur), lus par les marqueurs du jeu
local karambit = roblox.deserializeModel(fs.readFile(srcDir .. "/karambit_vm.rbxmx"))[1]
local sounds = karambit:FindFirstChild("Sounds")
assert(sounds, "dossier Sounds absent du viewmodel Karambit")
sounds:Clone().Parent = model

-- pistes publiées (export/ids.json, sortie de tools/anim/publish.sh) : une Animation par piste lue par WeaponConfig.
-- Une piste pas encore publiée (pas d'id) n'a pas d'Animation : build de contrôle avant publication, signalé ici.
local idsPath = exportDir .. "/ids.json"
local unpublished = {}
if fs.isFile(idsPath) then
	local ids = serde.decode("json", fs.readFile(idsPath))
	local animations = Instance.new("Folder")
	animations.Name = "Animations"
	animations.Parent = model
	for _, name in TRACKS do
		if not ids[name] then
			table.insert(unpublished, name)
			continue
		end
		local anim = Instance.new("Animation")
		anim.Name = name
		anim.AnimationId = "rbxassetid://" .. tostring(ids[name])
		anim.Parent = animations
	end
end

local restParts = partsOf(rest)
local pieces = {}
for _, part in src:GetChildren() do
	if part:IsA("BasePart") then
		local p = part:Clone()
		for _, d in p:GetChildren() do
			if not d:IsA("SurfaceAppearance") then
				d:Destroy() -- repères (Attachment) du modèle publié : inutiles en jeu
			end
		end
		local name = if part.Name == "Bande" then "Handle" else part.Name
		p.Name = name
		p.Size = part.Size * S
		p.CFrame = ORIGIN * D.cf(restParts[name])
		p.Anchored = false
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Massless = true
		p.Parent = model
		pieces[name] = p
	end
end
for name in pairs(src:GetAttributes()) do
	model:SetAttribute(name, src:GetAttribute(name)) -- repères de l'arme (PriseBasse, Pointe…), échelle 1
end
model:SetAttribute("EchelleArme", S)

local handle = pieces.Handle
local motors = {}
motors.Handle = ThinArms.motor("Handle", fake, handle, handle.CFrame)
-- pivot de la pupille : PivotOeil, axes de l'arme au repos
local W0 = ORIGIN * cf(rest.W)
motors.Pupille = ThinArms.motor("Pupille", handle, pieces.OeilIris, W0 * CFrame.new(PIV[1], PIV[2], PIV[3]))
-- Cette méthode permet de souder une pièce à une autre dans sa position de construction lorsqu'on assemble l'arme.
-- Weld à C0 explicite, pas WeldConstraint : Lune n'écrit pas le décalage interne d'une WeldConstraint, et Roblox recolle
-- alors la pièce sur le centre de Part0 au chargement (lame ramenée sur le manche, constaté dans Studio en E1).
local function weld(part0, part1)
	local w = Instance.new("Weld")
	w.Name = part1.Name
	w.Part0 = part0
	w.Part1 = part1
	w.C0 = part0.CFrame:Inverse() * part1.CFrame
	w.C1 = CFrame.identity
	w.Parent = part0
	return w
end
weld(pieces.OeilIris, pieces.OeilCornee)
for name, p in pieces do
	if name ~= "Handle" and not PUPILLE[name] then
		weld(handle, p)
	end
end

-- bras fins : articulations déduites des segments de la tenue R2
local arms = {}
for _, side in { "Right", "Left" } do
	local a = rest.arms[side]
	local upper, lower = cf(a.upper), cf(a.lower)
	local w = ThinArms.SPEC.WIDTH
	table.insert(arms, {
		side = side,
		shoulder = (upper * CFrame.new(0, a.upper_len / 2, 0)).Position,
		elbow = (lower * CFrame.new(0, a.lower_len / 2 - w / 2, 0)).Position,
		wrist = (lower * CFrame.new(0, -a.lower_len / 2, 0)).Position,
		upper = upper,
		upperLength = a.upper_len,
		lower = lower,
		hand = D.cf(restParts[side .. "Hand"]),
	})
end
ThinArms.build(model, fake, ORIGIN, arms)
for _, side in { "Right", "Left" } do
	for _, j in { { "Shoulder", "UpperArm" }, { "Elbow", "LowerArm" }, { "Wrist", "Hand" } } do
		local part = model:FindFirstChild(side .. j[2], true)
		motors[side .. j[1]] = part:FindFirstChild(side .. j[1])
	end
end

-- C0/C1 calculés par les CFrame float32 de Lune : réorthonormés, pour que Roblox n'y lise pas de rotation parasite
for _, j in model:GetDescendants() do
	if j:IsA("JointInstance") then
		j.C0 = D.cf(D.of(j.C0))
		j.C1 = D.cf(D.of(j.C1))
	end
end

-- contrôle : la pose de construction redonne la tenue R2 (Transform identité)
local worst = 0
for _, m in motors do
	local back = m.Part0.CFrame * m.C0 * m.C1:Inverse()
	worst = math.max(worst, (back.Position - m.Part1.CFrame.Position).Magnitude)
end

-- Arborescence des Poses : Part0 → Part1 (Pose nommée d'après Part1)
local POSED = {
	{ "FakeCamera", "HumanoidRootPart", nil },
	{ "Handle", "FakeCamera", "Handle" },
	{ "OeilIris", "Handle", "Pupille" },
	{ "RightUpperArm", "FakeCamera", "RightShoulder" },
	{ "RightLowerArm", "RightUpperArm", "RightElbow" },
	{ "LeftUpperArm", "FakeCamera", "LeftShoulder" },
	{ "LeftLowerArm", "LeftUpperArm", "LeftElbow" },
}

-- Cette méthode permet de calculer les Transform de tous les Motor6D animés pour une image (pièces en espace caméra).
local function transformsOf(fr)
	local parts = partsOf(fr)
	parts.FakeCamera = D.trans(0, 0, 0)
	parts.HumanoidRootPart = D.trans(0, 0, 0)
	local out = {}
	for _, d in POSED do
		local name, parent, motorName = d[1], d[2], d[3]
		if motorName then
			local m = motors[motorName]
			-- Transform = C0⁻¹ · Part0⁻¹ · Part1 · C1 (ThinArms.transform), en double ; les C0/C1 relus tels qu'écrits.
			-- Les C0/C1 sont pris dans le monde du modèle (ORIGIN) : la Transform ne dépend pas de l'origine commune.
			local rel = D.mul(D.inv(parts[parent]), parts[name])
			out[name] = D.cf(D.mul(D.mul(D.inv(D.of(m.C0)), rel), D.of(m.C1)))
		else
			out[name] = CFrame.identity
		end
	end
	return out
end

-- Cette méthode permet de construire une keyframe à partir des Transform d'une image.
local function keyframe(t: number, transforms)
	local kf = Instance.new("Keyframe")
	kf.Time = t
	local poses = {}
	local rootPose = Instance.new("Pose")
	rootPose.Name = "HumanoidRootPart"
	rootPose.Weight = 0
	rootPose.Parent = kf
	poses.HumanoidRootPart = rootPose
	for _, d in POSED do
		local p = Instance.new("Pose")
		p.Name = d[1]
		p.EasingStyle = Enum.PoseEasingStyle.Linear
		p.CFrame = transforms[d[1]]
		p.Parent = poses[d[2]]
		poses[d[1]] = p
	end
	return kf
end

-- Cette méthode permet de construire la KeyframeSequence d'une piste : une keyframe par image, plus une keyframe
-- interpolée pour chaque marqueur qui tombe entre deux images.
local function buildSequence(data)
	local ks = Instance.new("KeyframeSequence")
	ks.Name = PREFIX .. data.name
	-- Idle : bouclée, priorité Idle (jouée sous les actions) ; les autres pistes : une fois, priorité Action
	ks.Loop = data.loop == true
	ks.Priority = Enum.AnimationPriority[data.priority or "Action"]
	local times, trs = {}, {}
	for i, fr in data.frames do
		times[i] = fr.t
		trs[i] = transformsOf(fr)
	end
	local frames = {}
	for i in times do
		frames[i] = keyframe(times[i], trs[i])
	end
	local extra = 0
	for _, m in data.markers do
		local host = nil
		for i, t in times do
			if math.abs(t - m.t) < 1e-4 then
				host = frames[i]
			end
		end
		if not host then
			local k = 1
			while times[k + 1] and times[k + 1] < m.t do
				k += 1
			end
			assert(times[k + 1], "marqueur après la fin de la piste : " .. m.name)
			local a = (m.t - times[k]) / (times[k + 1] - times[k])
			local mix = {}
			for name, c in trs[k] do
				mix[name] = D.cf(D.of(c:Lerp(trs[k + 1][name], a)))
			end
			host = keyframe(m.t, mix)
			table.insert(frames, host)
			extra += 1
		end
		local marker = Instance.new("KeyframeMarker")
		marker.Name = m.name
		marker.Parent = host
	end
	table.sort(frames, function(x, y)
		return x.Time < y.Time
	end)
	for _, kf in frames do
		kf.Parent = ks
	end
	return ks, #times, extra
end

local report = {}
for _, name in TRACKS do
	local data = serde.decode("json", fs.readFile(exportDir .. "/anim_" .. name .. ".json"))
	local ks, n, extra = buildSequence(data)
	local path = exportDir .. "/" .. PREFIX .. name .. ".rbxm"
	fs.writeFile(path, roblox.serializeModel({ ks }))
	table.insert(
		report,
		string.format(
			"%s : %d images (%.2f s), %d marqueurs (%d keyframes ajoutées)",
			name,
			n,
			data.duree,
			#data.markers,
			extra
		)
	)
end

-- Tool : celui du Karambit (mêmes propriétés), renommé ; WeaponName = nom du Tool (entrée WeaponConfig « Miasma »)
local tool = roblox.deserializeModel(fs.readFile(srcDir .. "/karambit_tool.rbxmx"))[1]
tool.Name = "Miasma"
tool:SetAttribute("ViewmodelName", "Miasma")

fs.writeFile(outVm, roblox.serializeModel({ model }))
fs.writeFile(outTool, roblox.serializeModel({ tool }))
local count = 0
for _ in motors do
	count += 1
end
print(string.format("rig : %d Motor6D, écart au repos %.2e stud, échelle de l'arme %.3f", count, worst, S))
print(table.concat(report, "\n"))
if #unpublished > 0 then
	print("ATTENTION : pistes sans id dans ids.json, absentes du viewmodel : " .. table.concat(unpublished, ", "))
end
print("écrit : " .. outVm .. ", " .. outTool)
