--!nolint
-- Rig de bras fins des viewmodels (#664), pour Lune : deux bras R15 (épaule, coude, poignet en Motor6D) réduits à une
-- section carrée constante aux arêtes arrondies, couleur peau, une pièce par segment (manche future = couleur ou matière
-- par pièce). Pas de main visible : la pièce Hand reste (point de prise, noms R15) mais elle est invisible, et
-- l'avant-bras s'arrête contre l'arme. Le coude reste une articulation, placée hors de l'écran dans les poses de tenue :
-- seul l'avant-bras se voit, droit, du bord de l'écran à l'arme. Cotes et méthode : docs/animations.md, « Bras fins ».
--
-- Espace caméra (celui de FakeCamera) : X à droite, Y en haut, -Z devant. FOV 90° vertical, écran 16:9.

local roblox = require("@lune/roblox")

local CFrame = roblox.CFrame
local Color3 = roblox.Color3
local Enum = roblox.Enum
local Instance = roblox.Instance
local Vector3 = roblox.Vector3

local ThinArms = {}

-- stylua: ignore
ThinArms.SPEC = {
	WIDTH        = 0.85,                                -- section carrée des bras (studs)
	ROUND_RADIUS = 0.08,                                -- rayon d'arrondi des arêtes (mesh)
	UPPER_LENGTH = 1.5,                                 -- épaule → coude
	LOWER_LENGTH = 2.9,                                 -- coude → poignet
	HAND_SIZE    = 0.2,                                 -- pièce Hand invisible : point de prise au bout de l'avant-bras
	COLOR        = Color3.fromRGB(204, 142, 105),       -- CharacterConfig.SKIN_COLOR
	-- bloc aux arêtes arrondies, tools/anim/thin_arms_mesh.py : taille native = WIDTH × (LOWER_LENGTH + WIDTH / 2) ×
	-- WIDTH, rayon ROUND_RADIUS ; changer ces cotes = republier le mesh (docs/animations.md, « Bras fins »)
	MESH_SEGMENT = { id = "rbxassetid://88633203844413", size = Vector3.new(0.85, 3.325, 0.85) }, -- Model 116463897961356
	SHOULDER     = {                                    -- pivots d'épaule, hors de l'écran (derrière et sous la caméra)
		Right = Vector3.new(1.0, -1.5, 0.9),
		Left  = Vector3.new(-0.5, -1.7, -0.2),
	},
	POLE         = {                                    -- côté vers lequel plie le coude (vers le bas, en dehors)
		Right = Vector3.new(0.7, -1, 0.3),
		Left  = Vector3.new(-0.7, -1, 0.3),
	},
	MAX_REACH    = 0.9,                                 -- allonge max (épaule → poignet / longueur du bras)
	MIN_REACH    = 0.35,                                -- en dessous, l'avant-bras se replie sur le bras
}

local ASPECT = 16 / 9
local TAN_HALF_FOV = 1 -- tan(90° / 2)
local NEAR = 0.1
local SCREEN_WIDTH_PX = 1280

-- Cette méthode permet de projeter un point de l'espace caméra sur l'écran 16:9 lorsqu'on vérifie un cadrage ;
-- renvoie u, v (0..1, origine en haut à gauche) et vrai si le point est devant la caméra et dans l'image.
function ThinArms.project(p)
	local depth = -p.Z
	if depth < NEAR then
		return 0, 0, false
	end
	local nx = p.X / (depth * TAN_HALF_FOV * ASPECT)
	local ny = p.Y / (depth * TAN_HALF_FOV)
	return (nx + 1) / 2, (1 - ny) / 2, math.abs(nx) <= 1 and math.abs(ny) <= 1
end

-- Cette méthode permet de placer le coude d'un bras à deux os lorsque l'épaule, le poignet et le côté du pli sont
-- connus ; la cible doit être à portée (vérifié par l'appelant).
local function elbowOf(shoulder, wrist, pole, upper, lower)
	local toWrist = wrist - shoulder
	local d = toWrist.Magnitude
	local dir = toWrist.Unit
	local a = (upper * upper - lower * lower + d * d) / (2 * d)
	local h = math.sqrt(math.max(upper * upper - a * a, 0))
	local side = pole - dir * pole:Dot(dir)
	if side.Magnitude < 1e-4 then
		-- poignet dans l'axe du pli : n'importe quelle perpendiculaire, plutôt qu'un coude NaN
		side = dir:Cross(if math.abs(dir.Y) < 0.9 then Vector3.yAxis else Vector3.xAxis)
	end
	return shoulder + dir * a + side.Unit * h
end

-- Cette méthode permet de construire le repère d'un segment (Y vers l'articulation proche du corps, X = axe du pli)
-- lorsque ses deux extrémités sont connues.
local function frameOf(center, towardBody, bendAxis)
	local y = towardBody.Unit
	local x = (bendAxis - y * bendAxis:Dot(y)).Unit
	local z = x:Cross(y)
	return CFrame.fromMatrix(center, x, y, z)
end

-- Cette méthode permet de résoudre un bras dont la main (centre du cube) doit être en `handTarget` (espace caméra) :
-- renvoie les CFrames des trois pièces, les points d'articulation et l'allonge. La main prolonge l'avant-bras.
-- `shoulder` et `pole` (espace caméra) remplacent le pivot d'épaule et le côté du pli de SPEC (cf. thin_arms_redraw).
function ThinArms.solve(side, handTarget, shoulder, pole)
	local s = ThinArms.SPEC
	shoulder = shoulder or s.SHOULDER[side]
	pole = pole or s.POLE[side]
	local wrist, elbow = handTarget, nil
	for _ = 1, 12 do
		elbow = elbowOf(shoulder, wrist, pole, s.UPPER_LENGTH, s.LOWER_LENGTH)
		wrist = handTarget + (elbow - wrist).Unit * (s.HAND_SIZE / 2)
	end
	elbow = elbowOf(shoulder, wrist, pole, s.UPPER_LENGTH, s.LOWER_LENGTH)
	return ThinArms.fromJoints(side, shoulder, elbow, wrist)
end

-- Cette méthode permet de construire les pièces d'un bras lorsque ses trois articulations (espace caméra) sont déjà
-- choisies (IK de solve, ou avant-bras posé dans l'axe d'un manche) : CFrames des pièces, allonge, main au bout.
-- `bend` (facultatif) fixe l'axe de pli, donc le roulis de la section carrée : sans lui, il suit le pli du coude, et un
-- bras qui passe de tendu à plié tourne sur lui-même.
function ThinArms.fromJoints(side, shoulder, elbow, wrist, bend)
	local s = ThinArms.SPEC
	local reach = (wrist - shoulder).Magnitude / (s.UPPER_LENGTH + s.LOWER_LENGTH)
	bend = bend or (elbow - shoulder):Cross(wrist - elbow)
	if bend.Magnitude < 1e-4 then
		bend = s.POLE[side]:Cross(wrist - shoulder)
	end
	local w = s.WIDTH
	local upperDir = (shoulder - elbow).Unit
	local lowerDir = (elbow - wrist).Unit
	-- chaque segment déborde d'une demi-section au-delà du coude : pas de jour quand le bras plie
	local upperBottom = elbow - upperDir * (w / 2)
	local lowerTop = elbow + lowerDir * (w / 2)
	return {
		side = side,
		shoulder = shoulder,
		elbow = elbow,
		wrist = wrist,
		reach = reach,
		upper = frameOf((shoulder + upperBottom) / 2, upperDir, bend),
		upperLength = (shoulder - upperBottom).Magnitude,
		lower = frameOf((wrist + lowerTop) / 2, lowerDir, bend),
		lowerLength = (lowerTop - wrist).Magnitude,
		hand = frameOf(wrist - lowerDir * (s.HAND_SIZE / 2), lowerDir, bend),
	}
end

-- Cette méthode permet de mesurer la plus petite distance entre la caméra (origine) et un segment, lorsqu'on vérifie
-- qu'un bras ne la traverse pas.
local function cameraDistance(a, b)
	local ab = b - a
	local t = math.clamp(-a:Dot(ab) / math.max(ab:Dot(ab), 1e-9), 0, 1)
	return (a + ab * t).Magnitude
end

-- Cette méthode permet de dire si une boîte (CFrame, demi-tailles) a un point à l'écran lorsqu'on contrôle le coude :
-- points pris le long des 12 arêtes, ceux derrière la caméra sont ignorés (une arête qui la traverse est testée devant).
local function boxOnScreen(cf, hx, hy, hz)
	local corners = {}
	for _, sx in { -1, 1 } do
		for _, sy in { -1, 1 } do
			for _, sz in { -1, 1 } do
				table.insert(corners, cf * Vector3.new(sx * hx, sy * hy, sz * hz))
			end
		end
	end
	for i = 1, 8 do
		for j = i + 1, 8 do
			-- deux coins forment une arête s'ils ne diffèrent que sur un axe (indices 1..8 = bits sx, sy, sz)
			local diff = bit32.bxor(i - 1, j - 1)
			if diff == 1 or diff == 2 or diff == 4 then
				for k = 0, 24 do
					local _, _, visible = ThinArms.project(corners[i]:Lerp(corners[j], k / 24))
					if visible then
						return true
					end
				end
			end
		end
	end
	return false
end

-- Cette méthode permet de vérifier une pose résolue (allonge dans [MIN_REACH ; MAX_REACH], bras et bout de l'avant-bras
-- au coude hors de l'écran, bras loin de la caméra, aucune valeur NaN) lorsqu'on construit un rig ou une piste ; renvoie la liste des défauts.
function ThinArms.check(arm)
	local s = ThinArms.SPEC
	local defects = {}
	for _, p in { arm.shoulder, arm.elbow, arm.wrist, arm.upper.Position, arm.lower.Position, arm.hand.Position } do
		if p.X ~= p.X or p.Y ~= p.Y or p.Z ~= p.Z then
			table.insert(defects, arm.side .. " : pose dégénérée (NaN)")
			return defects
		end
	end
	if arm.reach > s.MAX_REACH then
		table.insert(defects, string.format("%s : bras tendu (allonge %.2f > %.2f)", arm.side, arm.reach, s.MAX_REACH))
	end
	if arm.reach < s.MIN_REACH then
		table.insert(defects, string.format("%s : bras replié (allonge %.2f)", arm.side, arm.reach))
	end
	local half = s.WIDTH / 2
	-- bras tendu dans l'axe de l'avant-bras : une seule barre droite, sans coude marqué ; seul son bout (à l'épaule) ne
	-- doit pas se voir
	local straight = (arm.shoulder - arm.elbow).Unit:Dot((arm.elbow - arm.wrist).Unit) > 0.995
	if straight then
		local tip = arm.upper - arm.upper.Position + arm.shoulder
		if boxOnScreen(tip, half, half, half) then
			table.insert(defects, string.format("%s : bout du bras visible à l'écran", arm.side))
		end
	else
		if boxOnScreen(arm.upper, half, arm.upperLength / 2, half) then
			table.insert(defects, string.format("%s : bras (épaule → coude) visible à l'écran", arm.side))
		end
		-- bout de l'avant-bras au coude : une section de part et d'autre du coude, le long de l'avant-bras
		local cap = arm.lower - arm.lower.Position + arm.elbow
		if boxOnScreen(cap, half, half, half) then
			table.insert(defects, string.format("%s : coude visible à l'écran", arm.side))
		end
	end
	-- caméra dans le bras ou contre lui (demi-diagonale de la section + plan proche) : le bras emplirait l'écran
	local clearance = math.min(cameraDistance(arm.wrist, arm.elbow), cameraDistance(arm.elbow, arm.shoulder))
	if clearance < half * math.sqrt(2) + NEAR then
		table.insert(defects, string.format("%s : bras contre la caméra (%.2f stud)", arm.side, clearance))
	end
	return defects
end

-- Cette méthode permet de mesurer la largeur apparente de l'avant-bras (fraction de l'écran, point de coupe u, v) comme
-- tools/anim/arm_width.py lorsqu'on règle la section ; nil si le poignet est hors de l'écran (rien à mesurer).
function ThinArms.apparentWidth(arm)
	local s = ThinArms.SPEC
	local _, _, wristVisible = ThinArms.project(arm.wrist)
	if not wristVisible then
		return nil
	end
	local lastVisible = 0
	for i = 0, 200 do
		local t = i / 200
		local p = arm.wrist:Lerp(arm.elbow, t)
		local _, _, visible = ThinArms.project(p)
		if not visible then
			break
		end
		lastVisible = t
	end
	local mid = arm.wrist:Lerp(arm.elbow, lastVisible / 2)
	local px = function(p)
		local u, v = ThinArms.project(p)
		return Vector3.new(u * SCREEN_WIDTH_PX, v * SCREEN_WIDTH_PX / ASPECT, 0)
	end
	local axis = (px(mid + arm.lower.UpVector * 0.01) - px(mid)).Unit
	local normal = Vector3.new(-axis.Y, axis.X, 0)
	local lo, hi = math.huge, -math.huge
	-- section carrée aux coins arrondis : chaque coin est un quart de cercle de rayon ROUND_RADIUS
	local inner = s.WIDTH / 2 - s.ROUND_RADIUS
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			for k = 0, 8 do
				local a = k / 8 * math.pi / 2
				local ox = sx * (inner + s.ROUND_RADIUS * math.cos(a))
				local oz = sz * (inner + s.ROUND_RADIUS * math.sin(a))
				local p = px(mid + arm.lower.RightVector * ox + arm.lower.LookVector * oz):Dot(normal)
				lo, hi = math.min(lo, p), math.max(hi, p)
			end
		end
	end
	local mu, mv = ThinArms.project(mid)
	return (hi - lo) / SCREEN_WIDTH_PX, mu, mv
end

-- Cette méthode permet de créer une pièce de bras (couleur peau, sans collision ni ombre) lorsqu'on construit le rig :
-- MeshPart arrondie étirée à `size` si `mesh` est donné, sinon Part invisible (la main).
local function armPart(name, size, cf, parent, mesh)
	local part
	if mesh then
		part = Instance.new("MeshPart")
		part.MeshId = mesh.id
		part.InitialSize = mesh.size
	else
		part = Instance.new("Part")
		part.Transparency = 1
	end
	part.Name = name
	part.Size = size
	part.CFrame = cf
	part.Color = ThinArms.SPEC.COLOR
	part.Material = Enum.Material.SmoothPlastic
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Massless = true
	part.Parent = parent
	return part
end

-- Cette méthode permet de relier deux pièces par un Motor6D lorsque `pivot` (CFrame monde) est le repère de
-- l'articulation au repos : C0 et C1 sont pris pour que la Transform soit l'identité dans la pose de construction.
function ThinArms.motor(name, part0, part1, pivot)
	local m = Instance.new("Motor6D")
	m.Name = name
	m.Part0 = part0
	m.Part1 = part1
	m.C0 = part0.CFrame:Inverse() * pivot
	m.C1 = part1.CFrame:Inverse() * pivot
	m.Parent = part1
	return m
end

-- Cette méthode permet d'ajouter les bras fins (LeftArm/RightArm, pièces et Motor6D R15) à un viewmodel lorsque les bras
-- de la pose de repos sont résolus ; `origin` = CFrame monde de la caméra (celle de `fakeCamera`) dans le modèle.
function ThinArms.build(model, fakeCamera, origin, arms)
	local s = ThinArms.SPEC
	local lowerSize = Vector3.new(s.WIDTH, s.LOWER_LENGTH + s.WIDTH / 2, s.WIDTH)
	local handSize = Vector3.new(s.HAND_SIZE, s.HAND_SIZE, s.HAND_SIZE)
	assert(
		(lowerSize - s.MESH_SEGMENT.size).Magnitude < 1e-3,
		"cotes différentes du mesh publié : relancer tools/anim/thin_arms_mesh.py, publier, mettre à jour MESH_SEGMENT"
	)
	for _, arm in arms do
		local prefix = arm.side
		local group = Instance.new("Model")
		group.Name = prefix .. "Arm"
		group.Parent = model
		local upperSize = Vector3.new(s.WIDTH, arm.upperLength, s.WIDTH)
		local upper = armPart(prefix .. "UpperArm", upperSize, origin * arm.upper, group, s.MESH_SEGMENT)
		local lower = armPart(prefix .. "LowerArm", lowerSize, origin * arm.lower, group, s.MESH_SEGMENT)
		local hand = armPart(prefix .. "Hand", handSize, origin * arm.hand, group, nil)
		group.PrimaryPart = upper
		local lowerRot = arm.lower - arm.lower.Position
		ThinArms.motor(prefix .. "Shoulder", fakeCamera, upper, origin * CFrame.new(arm.shoulder))
		ThinArms.motor(prefix .. "Elbow", upper, lower, origin * CFrame.new(arm.elbow) * lowerRot)
		ThinArms.motor(prefix .. "Wrist", lower, hand, origin * CFrame.new(arm.wrist) * lowerRot)
	end
end

-- Cette méthode permet de calculer la Transform d'un Motor6D qui amène ses pièces dans une autre pose (CFrames des
-- deux pièces, même repère) : Transform = C0⁻¹ · Part0⁻¹ · Part1 · C1.
function ThinArms.transform(motor, part0CFrame, part1CFrame)
	return motor.C0:Inverse() * part0CFrame:Inverse() * part1CFrame * motor.C1
end

return ThinArms
