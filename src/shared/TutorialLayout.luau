-- Plan de la zone du tutoriel (#702) : trois îlots, un par étape, loin des maps jouées et au-dessus de leur hauteur de
-- mort, construits par le serveur au démarrage (TutorialService) dans Workspace.Tutorial. Règle pure : pièces (boîtes
-- et coins), départ de chaque étape, sortie de zone (retour au départ) et but du surf, testés
-- (tests/specs/TutorialLayout.spec.luau).
-- Repère d'une étape (stageFrame) : origine au bord de départ, on avance vers -Z local. Les îlots sont espacés de
-- ISLAND_SPACING (aucun ne se voit depuis un autre, brume du crépuscule) et tournés le dos au soleil couchant : sa
-- lueur (Atmosphere.Glare, soleil à 1,4° au-dessus de l'horizon) éblouissait le joueur sur la gauche (#702, étape 1).
--
-- 1. bhop : piste droite, murets de chaque côté, quelques sauts enchaînés Espace tenu.
-- 2. strafe : piste large et plate (sans pente ni boost : seul l'air strafe fait gagner de la vitesse).
-- 3. surf : plateforme de départ qui avance au-dessus du début de la rampe, rampe au milieu, plateforme d'arrivée en
--    face, vide entre les trois. La rampe est un coin incliné (face de surf à 58° vers la gauche, mur vertical à
--    droite), qui descend sur sa longueur : un joueur qui reste dessus en tenant D (vers la rampe) arrive au bout assez
--    vite pour franchir le trou ; un saut, un bhop ou une glissade sans tenir la rampe tombe dans le vide (mesures :
--    docs/ui.md « Tutoriel »).

local TutorialLayout = {}

-- Nom du modèle construit dans Workspace
TutorialLayout.FOLDER = "Tutorial"
-- Origine du premier îlot : loin de toute map (Ski2, la plus loin, s'arrête vers z = 4 070), au-dessus des hauteurs de
-- mort, et hors de vue des joueurs en partie (brume du crépuscule)
TutorialLayout.ORIGIN = Vector3.new(0, 600, 30000)
-- Cap caméra (degrés, 0 = -Z du monde, positif vers +X) de l'avant de chaque piste : à l'opposé du soleil de 17,9 h
-- (MapBuild.SUN, horizontal -0,917 / -0,399), soleil dans le dos
TutorialLayout.YAW = 113.5
-- Écart entre deux îlots (studs), sur le côté des pistes
TutorialLayout.ISLAND_SPACING = 4000
-- Racine posée au-dessus du sol au départ : pieds du rig à 4,765 studs sous la racine (SpawnCheck), 0,24 de marge
TutorialLayout.ROOT_ABOVE_FLOOR = 5

export type Stage = "bhop" | "strafe" | "surf"
TutorialLayout.STAGES = { "bhop", "strafe", "surf" } :: { Stage }

-- Rôle d'une pièce : sol et murs (matière grise), rampe de surf, but (repère lumineux, sans collision ni requête),
-- arête (décor ambré sans collision ni requête) ; glass : sol translucide (départ du surf : la rampe, en contrebas, se voit
-- à travers)
export type Role = "floor" | "glass" | "wall" | "ramp" | "goal" | "edge"
export type PartSpec = {
	name: string,
	shape: "block" | "wedge",
	cframe: CFrame, -- dans le repère du monde
	size: Vector3,
	role: Role,
}

-- Cotes (studs). Course au sol 30 studs/s (mains vides), un saut dure 0,75 s (≈ 23 studs).
local BHOP = { index = 0, width = 48, length = 520, wall = 12 }
local STRAFE = { index = 1, width = 300, length = 900, wall = 16 }
local SURF = {
	index = 2,
	-- Plateforme de départ : dessus à y = 0, de z = +20 à z = -44, son bord avance de 20 studs au-dessus du début de la
	-- rampe (crête 6 studs sous son dessous) : la rampe se voit depuis le départ
	-- Départ au-dessus du milieu de la face (x = -halfWidth / 2) : de la marge pour dériver vers le haut comme vers le bas
	start = { x = -36, z = -12, size = Vector3.new(40, 4, 64) },
	-- Tolérance du regard (#702) : le joueur dérive sur la face d'environ tan(écart) × longueur parcourue (vers la crête
	-- si son regard part vers la rampe, vers le bas sinon). Rampe courte et pentue dans l'axe (moins de longueur à
	-- dériver, et la descente paie la montée), face très haute (de la place des deux côtés) : D tenu réussit avec un
	-- regard écarté de ±12° (et +20°). Avant : 260 de long, 60 de descente, face de 30 : ±4° vers la rampe ratait.
	ramp = {
		zStart = -24, -- début de la rampe, sous la plateforme de départ
		run = 120, -- longueur à l'horizontale
		ridgeStart = -10, -- crête au début, sous le dessus de la plateforme de départ
		drop = 80, -- descente de la crête sur la longueur (34°)
		height = 110, -- hauteur de la face sous la crête
		halfWidth = 71, -- largeur de la face à l'horizontale (pente atan(110 / 71) = 57°)
	},
	-- Vide entre le bout de la rampe et la plateforme d'arrivée
	gap = 15,
	-- Dessus sous le bas de la face de fin ; large, profonde et décalée vers le bas de la face, mur haut : rattrape une
	-- sortie basse (regard vers le vide) comme une sortie rapide
	goal = { x = -50, length = 240, width = 280, below = 115, wall = 60 },
}
-- Tangage de la caméra au départ (degrés) : surf regard baissé vers la rampe et l'arrivée, sinon à l'horizontale
local START_PITCH = { bhop = 0, strafe = 0, surf = -30 }
-- Départ du surf : distance (studs) au bord de la plateforme
local START_FROM_EDGE = 10
-- Marge de chute sous le sol d'une étape avant le retour au départ
local FALL_MARGIN = 30

local SIDE = Vector3.new(-0.399, 0, 0.917) -- à angle droit de l'avant des pistes : les îlots s'alignent de ce côté

-- Cette méthode permet de donner le repère d'une étape (origine au bord de départ, avant vers -Z local) lorsqu'on
-- construit, place ou juge dans la zone.
local function stageFrame(stage: Stage): CFrame
	local index = if stage == "bhop" then BHOP.index elseif stage == "strafe" then STRAFE.index else SURF.index
	local origin = TutorialLayout.ORIGIN + SIDE * (TutorialLayout.ISLAND_SPACING * index)
	return CFrame.new(origin) * CFrame.Angles(0, -math.rad(TutorialLayout.YAW), 0)
end

-- Cette méthode permet de ramener une position du monde dans le repère d'une étape lorsqu'une règle la compare au plan.
local function toLocal(stage: Stage, pos: Vector3): Vector3
	return stageFrame(stage):PointToObjectSpace(pos)
end

-- Cette méthode permet de donner une pièce en boîte (centre dans le repère de l'étape) lorsque le plan est décrit.
local function box(stage: Stage, name: string, center: Vector3, size: Vector3, role: Role): PartSpec
	return { name = name, shape = "block", cframe = stageFrame(stage) * CFrame.new(center), size = size, role = role }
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
-- (X local = longueur vers l'avant, Z local = vers la crête, à droite), et l'angle de descente sur la longueur.
local function rampFrame(): (CFrame, Vector3, number)
	local r = SURF.ramp
	local descent = math.atan2(r.drop, r.run)
	local length = math.sqrt(r.run * r.run + r.drop * r.drop)
	local axes = CFrame.fromMatrix(Vector3.zero, Vector3.new(0, 0, -1), Vector3.new(0, 1, 0))
		* CFrame.Angles(0, 0, -descent)
	local ridgeMid = Vector3.new(0, r.ridgeStart - r.drop / 2, r.zStart - r.run / 2)
	-- Crête = arête haute du coin (Y local +, Z local +) ; LookVector = -Z local
	local center = ridgeMid - axes.UpVector * (r.height / 2) + axes.LookVector * (r.halfWidth / 2)
	return stageFrame("surf") * CFrame.new(center) * axes, Vector3.new(length, r.height, r.halfWidth), descent
end

-- Cette méthode permet de lister les pièces de la zone lorsque le serveur la construit (TutorialService).
function TutorialLayout.parts(): { PartSpec }
	local parts: { PartSpec } = {}
	track(parts, "bhop", BHOP)
	track(parts, "strafe", STRAFE)

	local s = SURF
	local startCenter = Vector3.new(s.start.x, -s.start.size.Y / 2, s.start.z)
	table.insert(parts, box("surf", "Start", startCenter, s.start.size, "glass"))
	local rampCf, rampSize = rampFrame()
	table.insert(parts, { name = "Ramp", shape = "wedge", cframe = rampCf, size = rampSize, role = "ramp" })
	-- Arête ambrée le long de la crête, posée juste au-dessus (décor, repère du regard). Piste rejetée (#702) : un
	-- rebord vertical sur la crête pour retenir un regard tourné vers la rampe ; le joueur restait coincé dans l'angle
	-- face/rebord, vitesse affichée qui monte sans avancer.
	local ridgeCf = rampCf * CFrame.new(0, rampSize.Y / 2, rampSize.Z / 2)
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
-- chute, étape suivante) : posée au-dessus du sol, tournée vers l'avant de la piste.
function TutorialLayout.startCFrame(stage: Stage): CFrame
	-- Surf : départ à START_FROM_EDGE du bord de la plateforme, sinon elle cache la rampe et l'arrivée (en contrebas,
	-- sous la ligne de son bord vue de plus loin ; constaté à 54 studs du bord)
	local local_ = if stage == "surf"
		then Vector3.new(
			SURF.start.x,
			TutorialLayout.ROOT_ABOVE_FLOOR,
			SURF.start.z - SURF.start.size.Z / 2 + START_FROM_EDGE
		)
		else Vector3.new(0, TutorialLayout.ROOT_ABOVE_FLOOR, 0)
	return stageFrame(stage) * CFrame.new(local_)
end

-- Cette méthode permet de donner l'orientation de la caméra au départ d'une étape (cap et tangage en degrés) lorsque
-- le client y est placé.
function TutorialLayout.startAngles(stage: Stage): (number, number)
	return TutorialLayout.YAW, START_PITCH[stage]
end

-- Cette méthode permet de savoir si une position (racine, monde) est sortie de l'étape lorsque le serveur juge une
-- position acceptée : chute sous le sol de l'étape, ou bout de piste atteint sans réussir (bhop, strafe) ; le joueur
-- repart alors du départ.
function TutorialLayout.isOut(stage: Stage, pos: Vector3): boolean
	local p = toLocal(stage, pos)
	if stage == "surf" then
		return p.Y < TutorialLayout.goalTop() - FALL_MARGIN
	end
	local dims = if stage == "bhop" then BHOP else STRAFE
	-- Bout de piste : à moins d'un saut du mur du fond
	return p.Y < -FALL_MARGIN or p.Z < -dims.length + 25
end

-- Cette méthode permet de savoir si une position (racine, monde) est sur la plateforme d'arrivée du surf lorsque la
-- règle de réussite le demande : au-dessus de son dessus (racine à hauteur de corps), dans son emprise ; margin élargit
-- l'emprise (le serveur juge une position un peu en retard).
function TutorialLayout.inGoal(pos: Vector3, margin: number?): boolean
	local m = margin or 0
	local p = toLocal("surf", pos)
	local g = SURF.goal
	local zNear = SURF.ramp.zStart - SURF.ramp.run - SURF.gap
	local top = TutorialLayout.goalTop()
	return math.abs(p.X - g.x) <= g.width / 2 + m
		and p.Z <= zNear + m
		and p.Z >= zNear - g.length - m
		and p.Y >= top - m
		and p.Y <= top + 8 + m
end

-- Cette méthode permet de retrouver l'étape dont une position (monde) est sur l'îlot lorsque le serveur ou un outil
-- juge une position sans savoir où est le joueur ; nil hors de la zone.
function TutorialLayout.stageAt(pos: Vector3): Stage?
	for _, stage in TutorialLayout.STAGES do
		local p = toLocal(stage, pos)
		if math.abs(p.X) < 400 and p.Z < 100 and p.Z > -1100 and p.Y < 200 and p.Y > -300 then
			return stage
		end
	end
	return nil
end

-- Cotes du surf réglables par setSurf : nom de la clé → table et champ de SURF
local SURF_KEYS = {
	height = { "ramp", "height" },
	halfWidth = { "ramp", "halfWidth" },
	run = { "ramp", "run" },
	drop = { "ramp", "drop" },
	gap = { "", "gap" },
	below = { "goal", "below" },
	goalWidth = { "goal", "width" },
	goalLength = { "goal", "length" },
	goalX = { "goal", "x" },
	startX = { "start", "x" },
}

-- Cette méthode permet de lire des cotes du surf écrites « clé=valeur,clé=valeur » lorsque Studio les règle à chaud
-- (attribut Workspace DebugTutorialSurf, réglage de la rampe par mesure) ; clés inconnues et valeurs non numériques
-- ignorées.
function TutorialLayout.parseSurf(text: string): { [string]: number }
	local result = {}
	for key, value in string.gmatch(text, "([%a]+)%s*=%s*([%-%d%.]+)") do
		local number = tonumber(value)
		if SURF_KEYS[key] and number then
			result[key] = number
		end
	end
	return result
end

-- Cette méthode permet de changer des cotes du surf lorsque Studio règle la rampe à chaud (serveur et client
-- appliquent les mêmes valeurs ; parts() et les règles suivent).
function TutorialLayout.setSurf(values: { [string]: number })
	for key, value in values do
		local path = SURF_KEYS[key]
		if path then
			local target = if path[1] == "" then SURF else (SURF :: any)[path[1]]
			target[path[2]] = value
		end
	end
end

-- Cotes exposées aux tests et aux sondes de mesure
TutorialLayout.SURF = SURF
TutorialLayout.BHOP = BHOP
TutorialLayout.STRAFE = STRAFE
TutorialLayout.rampFrame = rampFrame
TutorialLayout.stageFrame = stageFrame
TutorialLayout.toLocal = toLocal

return TutorialLayout
