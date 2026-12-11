-- Plan de la zone du tutoriel (#702) : trois espaces côte à côte, loin des maps jouées et au-dessus de leur hauteur de
-- mort, construits par le serveur au démarrage (TutorialZone) dans Workspace.Tutorial. Règle pure : pièces (boîtes et
-- coins), départ de chaque étape, sortie de zone (retour au départ) et but du surf, testés
-- (tests/specs/TutorialLayout.spec.luau). Repère de chaque étape : origine au bord de départ, on avance vers -Z (cap 0).
--
-- 1. bhop : piste droite, murets de chaque côté, quelques sauts enchaînés Espace tenu.
-- 2. strafe : piste large et plate (sans pente ni boost : seul l'air strafe fait gagner de la vitesse).
-- 3. surf : plateforme de départ, rampe au milieu, plateforme d'arrivée en face, vide entre les trois. La rampe est un
--    coin incliné (face de surf à 57° vers la gauche, mur vertical à droite), qui descend sur sa longueur : un joueur
--    qui reste dessus en tenant D (vers la rampe) arrive au bout assez vite pour franchir le trou ; un saut, un bhop ou
--    une glissade sans tenir la rampe tombe dans le vide (mesures : docs/ui.md « Tutoriel »).

local TutorialLayout = {}

-- Nom du modèle construit dans Workspace
TutorialLayout.FOLDER = "Tutorial"
-- Origine de la zone : loin de toute map (Ski2, la plus grande, tient dans ±2 500 studs), au-dessus des hauteurs de
-- mort, et hors de vue des joueurs en partie (brume du crépuscule)
TutorialLayout.ORIGIN = Vector3.new(0, 600, 30000)
-- Racine posée au-dessus du sol au départ : pieds du rig à 4,765 studs sous la racine (SpawnCheck), 0,24 de marge
TutorialLayout.ROOT_ABOVE_FLOOR = 5

export type Stage = "bhop" | "strafe" | "surf"
TutorialLayout.STAGES = { "bhop", "strafe", "surf" } :: { Stage }

-- Rôle d'une pièce : sol et murs (matière grise), rampe de surf, but (repère lumineux, sans collision ni requête),
-- arête (décor ambré sans collision ni requête)
export type Role = "floor" | "wall" | "ramp" | "goal" | "edge"
export type PartSpec = {
	name: string,
	shape: "block" | "wedge",
	cframe: CFrame, -- dans le repère du monde
	size: Vector3,
	role: Role,
}

-- Cotes (studs). Course au sol 30 studs/s (couteau ou mains vides), un saut dure 0,75 s (≈ 23 studs).
local BHOP = { offsetX = 0, width = 48, length = 520, wall = 12 }
local STRAFE = { offsetX = 320, width = 240, length = 900, wall = 16 }
local SURF = {
	offsetX = 760,
	start = { x = -10, z = 0, size = Vector3.new(40, 4, 40) }, -- dessus à y = 0
	ramp = {
		zStart = -24, -- début de la rampe (bord de la plateforme de départ à z = -20)
		run = 260, -- longueur à l'horizontale
		ridgeStart = -10, -- crête au début, sous le dessus de la plateforme de départ
		drop = 60, -- descente de la crête sur la longueur
		height = 30, -- hauteur de la face sous la crête
		halfWidth = 19.5, -- largeur de la face à l'horizontale (pente atan(30 / 19,5) = 57°)
	},
	gap = 30, -- vide entre le bout de la rampe et la plateforme d'arrivée
	goal = { x = -10, length = 100, width = 100, below = 35, wall = 30 }, -- dessus 35 studs sous la crête de fin
}
-- Marge de chute sous le sol d'une étape avant le retour au départ
local FALL_MARGIN = 30

-- Cette méthode permet de placer un point du repère d'une étape dans le monde lorsqu'on construit ou teste la zone.
local function stageOrigin(stage: Stage): Vector3
	local x = if stage == "bhop" then BHOP.offsetX elseif stage == "strafe" then STRAFE.offsetX else SURF.offsetX
	return TutorialLayout.ORIGIN + Vector3.new(x, 0, 0)
end

-- Cette méthode permet de donner une pièce en boîte alignée sur les axes (centre dans le repère de l'étape) lorsque le
-- plan est décrit.
local function box(stage: Stage, name: string, center: Vector3, size: Vector3, role: Role): PartSpec
	return { name = name, shape = "block", cframe = CFrame.new(stageOrigin(stage) + center), size = size, role = role }
end

-- Cette méthode permet d'ajouter le sol et les murets d'une piste rectangulaire (bhop, strafe) lorsque le plan est
-- décrit : sol de dessus y = 0, du bord de départ (z = 10) jusqu'à z = -length, murets sur les quatre côtés.
local function track(parts: { PartSpec }, stage: Stage, dims: { width: number, length: number, wall: number })
	local w, l, h = dims.width, dims.length, dims.wall
	local zMid = (10 - l) / 2
	local span = l + 10
	table.insert(parts, box(stage, "Floor", Vector3.new(0, -2, zMid), Vector3.new(w, 4, span), "floor"))
	table.insert(parts, box(stage, "WallLeft", Vector3.new(-w / 2 - 1, h / 2, zMid), Vector3.new(2, h, span), "wall"))
	table.insert(parts, box(stage, "WallRight", Vector3.new(w / 2 + 1, h / 2, zMid), Vector3.new(2, h, span), "wall"))
	table.insert(parts, box(stage, "WallBack", Vector3.new(0, h / 2, 11), Vector3.new(w + 4, h, 2), "wall"))
	table.insert(parts, box(stage, "WallEnd", Vector3.new(0, h / 2, -l - 1), Vector3.new(w + 4, h, 2), "wall"))
end

-- Cette méthode permet de calculer le repère de la rampe de surf lorsque le plan est décrit : CFrame et taille du coin
-- (X local = longueur vers -Z, Z local = vers la crête, à droite), et l'angle de descente sur la longueur.
local function rampFrame(): (CFrame, Vector3, number)
	local r = SURF.ramp
	local descent = math.atan2(r.drop, r.run)
	local length = math.sqrt(r.run * r.run + r.drop * r.drop)
	local axes = CFrame.fromMatrix(Vector3.zero, Vector3.new(0, 0, -1), Vector3.new(0, 1, 0))
		* CFrame.Angles(0, 0, -descent)
	local ridgeMid = Vector3.new(0, r.ridgeStart - r.drop / 2, r.zStart - r.run / 2)
	-- Crête = arête haute du coin (Y local +, Z local +) ; LookVector = -Z local
	local center = ridgeMid - axes.UpVector * (r.height / 2) + axes.LookVector * (r.halfWidth / 2)
	return CFrame.new(stageOrigin("surf") + center) * axes, Vector3.new(length, r.height, r.halfWidth), descent
end

-- Cette méthode permet de lister les pièces de la zone lorsque le serveur la construit (TutorialZone).
function TutorialLayout.parts(): { PartSpec }
	local parts: { PartSpec } = {}
	track(parts, "bhop", BHOP)
	track(parts, "strafe", STRAFE)

	local s = SURF
	local startCenter = Vector3.new(s.start.x, -s.start.size.Y / 2, s.start.z)
	table.insert(parts, box("surf", "Start", startCenter, s.start.size, "floor"))
	local rampCf, rampSize = rampFrame()
	table.insert(parts, { name = "Ramp", shape = "wedge", cframe = rampCf, size = rampSize, role = "ramp" })
	-- Arête ambrée le long de la crête, posée juste au-dessus (décor)
	local ridgeCf = rampCf * CFrame.new(0, rampSize.Y / 2, -rampSize.Z / 2)
	table.insert(parts, {
		name = "RampEdge",
		shape = "block",
		cframe = ridgeCf * CFrame.new(0, 0.05, 0),
		size = Vector3.new(rampSize.X, 0.3, 0.6),
		role = "edge",
	})
	local g = s.goal
	local top = TutorialLayout.goalTop()
	local zNear = s.ramp.zStart - s.ramp.run - s.gap
	local zMid = zNear - g.length / 2
	table.insert(
		parts,
		box("surf", "Goal", Vector3.new(g.x, top - 2, zMid), Vector3.new(g.width, 4, g.length), "floor")
	)
	table.insert(
		parts,
		box(
			"surf",
			"GoalWall",
			Vector3.new(g.x, top + g.wall / 2, zNear - g.length - 1),
			Vector3.new(g.width, g.wall, 2),
			"wall"
		)
	)
	table.insert(
		parts,
		box("surf", "GoalPad", Vector3.new(g.x, top + 0.1, zMid), Vector3.new(g.width - 8, 0.2, g.length - 8), "goal")
	)
	return parts
end

-- Cette méthode permet de lire la hauteur du dessus de la plateforme d'arrivée (repère de l'étape surf) lorsque le plan
-- ou le but la demande.
function TutorialLayout.goalTop(): number
	local r = SURF.ramp
	return r.ridgeStart - r.drop - SURF.goal.below
end

-- Cette méthode permet de donner le CFrame de la racine au départ d'une étape lorsque le joueur y est placé (arrivée,
-- chute, étape suivante) : posée au-dessus du sol, regard vers -Z.
function TutorialLayout.startCFrame(stage: Stage): CFrame
	local local_ = if stage == "surf"
		then Vector3.new(SURF.start.x, TutorialLayout.ROOT_ABOVE_FLOOR, SURF.start.z + 10)
		else Vector3.new(0, TutorialLayout.ROOT_ABOVE_FLOOR, 0)
	return CFrame.new(stageOrigin(stage) + local_)
end

-- Cette méthode permet de savoir si une position (racine, monde) est sortie de l'étape lorsque le serveur juge une
-- position acceptée : chute sous le sol de l'étape, ou bout de piste atteint sans réussir (bhop, strafe) ; le joueur
-- repart alors du départ.
function TutorialLayout.isOut(stage: Stage, pos: Vector3): boolean
	local p = pos - stageOrigin(stage)
	if stage == "surf" then
		return p.Y < TutorialLayout.goalTop() - FALL_MARGIN
	end
	local dims = if stage == "bhop" then BHOP else STRAFE
	-- Bout de piste : à moins d'un saut du mur du fond
	return p.Y < -FALL_MARGIN or p.Z < -dims.length + 25
end

-- Cette méthode permet de savoir si une position (racine, monde) est sur la plateforme d'arrivée du surf lorsque la
-- règle de réussite le demande : au-dessus de son dessus (racine à hauteur de corps), dans son emprise.
function TutorialLayout.inGoal(pos: Vector3): boolean
	local p = pos - stageOrigin("surf")
	local g = SURF.goal
	local zNear = SURF.ramp.zStart - SURF.ramp.run - SURF.gap
	local top = TutorialLayout.goalTop()
	return math.abs(p.X - g.x) <= g.width / 2
		and p.Z <= zNear
		and p.Z >= zNear - g.length
		and p.Y >= top
		and p.Y <= top + 8
end

-- Cette méthode permet de retrouver l'étape dont une position (monde) est la plus proche lorsque le serveur juge une
-- position sans savoir encore où est le joueur (debug) ; nil hors de la zone.
function TutorialLayout.stageAt(pos: Vector3): Stage?
	local p = pos - TutorialLayout.ORIGIN
	if math.abs(p.Z + 400) > 700 or p.Y > 200 or p.Y < -300 then
		return nil
	end
	if p.X < (BHOP.offsetX + STRAFE.offsetX) / 2 then
		return "bhop"
	elseif p.X < (STRAFE.offsetX + SURF.offsetX) / 2 then
		return "strafe"
	end
	return "surf"
end

-- Cotes exposées aux tests et aux sondes de mesure
TutorialLayout.SURF = SURF
TutorialLayout.BHOP = BHOP
TutorialLayout.STRAFE = STRAFE
TutorialLayout.rampFrame = rampFrame
TutorialLayout.stageOrigin = stageOrigin

return TutorialLayout
