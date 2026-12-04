--!nolint
-- Rig de bras fins des viewmodels (#664), pour Lune : deux bras R15 (épaule, coude, poignet en Motor6D) réduits à une
-- section carrée constante, la main à un petit cube, couleur peau, une pièce par segment (manche future = couleur ou
-- matière par pièce). Le coude reste une articulation, mais il est placé hors de l'écran dans les poses de tenue :
-- seul l'avant-bras se voit, droit, du bord de l'écran à la main. Cotes et méthode : docs/animations.md, « Bras fins ».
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
	WIDTH        = 0.7,                                 -- section carrée des bras (studs)
	UPPER_LENGTH = 1.5,                                 -- épaule → coude
	LOWER_LENGTH = 2.9,                                 -- coude → poignet
	HAND_SIZE    = 0.7,                                 -- arête du cube de la main
	COLOR        = Color3.fromRGB(204, 142, 105),       -- CharacterConfig.SKIN_COLOR
	SHOULDER     = {                                    -- pivots d'épaule, hors de l'écran (derrière et sous la caméra)
		Right = Vector3.new(1.0, -1.5, 0.9),
		Left  = Vector3.new(-0.5, -1.5, -0.2),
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
function ThinArms.solve(side, handTarget)
	local s = ThinArms.SPEC
	local shoulder = s.SHOULDER[side]
	local pole = s.POLE[side]
	local wrist, elbow = handTarget, nil
	for _ = 1, 12 do
		elbow = elbowOf(shoulder, wrist, pole, s.UPPER_LENGTH, s.LOWER_LENGTH)
		wrist = handTarget + (elbow - wrist).Unit * (s.HAND_SIZE / 2)
	end
	elbow = elbowOf(shoulder, wrist, pole, s.UPPER_LENGTH, s.LOWER_LENGTH)
	local reach = (wrist - shoulder).Magnitude / (s.UPPER_LENGTH + s.LOWER_LENGTH)
	local bend = (elbow - shoulder):Cross(wrist - elbow)
	if bend.Magnitude < 1e-4 then
		bend = pole:Cross(wrist - shoulder)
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
-- au coude hors de l'écran, aucune valeur NaN) lorsqu'on construit un rig ou une piste ; renvoie la liste des défauts.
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
	if boxOnScreen(arm.upper, half, arm.upperLength / 2, half) then
		table.insert(defects, string.format("%s : bras (épaule → coude) visible à l'écran", arm.side))
	end
	-- bout de l'avant-bras au coude : une section de part et d'autre du coude, le long de l'avant-bras
	local cap = arm.lower - arm.lower.Position + arm.elbow
	if boxOnScreen(cap, half, half, half) then
		table.insert(defects, string.format("%s : coude visible à l'écran", arm.side))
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
	local half = s.WIDTH / 2
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local corner = mid + arm.lower.RightVector * (sx * half) + arm.lower.LookVector * (sz * half)
			local k = px(corner):Dot(normal)
			lo, hi = math.min(lo, k), math.max(hi, k)
		end
	end
	local mu, mv = ThinArms.project(mid)
	return (hi - lo) / SCREEN_WIDTH_PX, mu, mv
end

-- Cette méthode permet de créer une pièce de bras (Part couleur peau, sans collision ni ombre) lorsqu'on construit le rig.
local function armPart(name, size, cf, parent)
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cf
	part.Color = ThinArms.SPEC.COLOR
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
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
	for _, arm in arms do
		local prefix = arm.side
		local group = Instance.new("Model")
		group.Name = prefix .. "Arm"
		group.Parent = model
		local upper =
			armPart(prefix .. "UpperArm", Vector3.new(s.WIDTH, arm.upperLength, s.WIDTH), origin * arm.upper, group)
		local lower =
			armPart(prefix .. "LowerArm", Vector3.new(s.WIDTH, arm.lowerLength, s.WIDTH), origin * arm.lower, group)
		local hand =
			armPart(prefix .. "Hand", Vector3.new(s.HAND_SIZE, s.HAND_SIZE, s.HAND_SIZE), origin * arm.hand, group)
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
