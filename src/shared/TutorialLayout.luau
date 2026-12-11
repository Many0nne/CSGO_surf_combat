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
-- 3. surf : plateforme de départ (caillebotis ajouré, la rampe se voit à travers), rampe en creux (une descente pour prendre de
--    l'élan, puis une remontée), plateforme d'arrivée au bout de la remontée, plus haute que le creux, vide partout
--    ailleurs. La rampe est une suite de coins (face de surf vers la gauche, mur vertical à droite) : seul un joueur qui
--    tient la rampe en gardant sa vitesse (D tenu, regard dans l'axe) remonte jusqu'à l'arrivée ; se laisser glisser
--    vers le bas de la face fait tomber dans le vide (mesures : docs/ui.md « Tutoriel »).
-- Décor : murets bas couronnés, marquages au sol sans collision ni requête ; façades et bornes reprises du quai nord de
-- Radoub (TutorialDressing) derrière les murets ; les lignes droites restent libres.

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

-- Rôle d'une pièce, que l'habillage (TutorialService) traduit en matière et couleur :
-- floor, wall, ramp (solides) ; collider : sol solide invisible (départ du surf, sous son caillebotis) ; goal : repère
-- de l'arrivée, edge : arête de la crête, stripe : marquage au sol, coping : couronnement des murets, grating : lames du
-- caillebotis, trim : bandeau d'acier du bord de l'arrivée (ces six-là sans collision ni requête). Les façades et les
-- bornes du quai sont des pièces de Radoub clonées par le serveur (TutorialDressing), pas des pièces du plan.
export type Role = "floor" | "collider" | "wall" | "ramp" | "goal" | "edge" | "stripe" | "coping" | "grating" | "trim"
export type PartSpec = {
	name: string,
	shape: "block" | "wedge",
	cframe: CFrame, -- dans le repère du monde
	size: Vector3,
	role: Role,
}
TutorialLayout.DECOR_ROLES = { goal = true, edge = true, stripe = true, coping = true, grating = true, trim = true }

-- Cotes (studs). Course au sol 30 studs/s (mains vides), un saut dure 0,75 s (≈ 23 studs). Largeur du bhop = celle du
-- quai nord de Radoub entre la façade et les bornes (TutorialDressing) ; murets bas, à hauteur de parapet.
local BHOP = { index = 0, width = 54, length = 520, wall = 4 }
local STRAFE = { index = 1, width = 300, length = 1200, wall = 4 }
-- Couronnement des murets : déborde de chaque côté, épaisseur
local COPING_OVERHANG = 0.4
local COPING_HEIGHT = 0.5
-- Longueur maximale (studs) d'un tronçon de sol ou de muret (pièces Roblox limitées à 2048)
local SEGMENT_MAX = 1000
local SURF = {
	index = 2,
	-- Plateforme de départ : dessus à y = 0, de z = +20 à z = -44, son bord avance de 20 studs au-dessus du début de la
	-- rampe ; départ au-dessus du milieu de la face (x = -halfWidth / 2) : de la marge pour dériver des deux côtés
	start = { x = -36, z = -12, size = Vector3.new(40, 4, 64) },
	ramp = {
		zStart = -24, -- début de la rampe, sous la plateforme de départ
		ridgeStart = -10, -- crête au début, sous le dessus de la plateforme de départ
		height = 110, -- hauteur de la face sous la crête
		halfWidth = 71, -- largeur de la face à l'horizontale (pente atan(110 / 71) = 57° en coupe)
		-- Profil de la crête, segment par segment : pente dans l'axe (degrés, négatif = descend) et longueur à
		-- l'horizontale. Descente pour l'élan, raccord en plusieurs segments (chaque pli coûte ~1 - cos de son angle), puis
		-- remontée douce jusqu'à l'arrivée : D tenu dans l'axe passe le creux à 109 studs/s et arrive à 83 (mesuré, #702).
		-- Plus de remontée (18° sur 80) : le joueur cale et oscille dans le creux. Limite physique : à grande vitesse, un
		-- regard tourné de θ vers le vide n'appuie plus sur la face dès v > AIR_SPEED_CAP / sin θ (3° à 100 studs/s) ;
		-- tolérance mesurée 0 à +4°, cf. docs/ui.md « Tutoriel »
		profile = {
			{ pitch = -30, run = 100 },
			{ pitch = -15, run = 20 },
			{ pitch = 0, run = 20 },
			{ pitch = 8, run = 20 },
			{ pitch = 12, run = 60 },
		},
	},
	-- Vide entre le bout de la rampe et la plateforme d'arrivée
	gap = 12,
	-- Arrivée : dessus `drop` studs sous la crête de fin, centrée en x sur la face
	goal = { x = -35, length = 160, width = 220, drop = 50, wall = 4 },
}
-- Recouvrement (studs) de deux segments de rampe à leur pli : comble le jour en V qu'y laissent deux coins inclinés
local RAMP_OVERLAP = 12
-- Tangage de la caméra au départ (degrés) : surf regard baissé vers la rampe et l'arrivée, sinon à l'horizontale
local START_PITCH = { bhop = 0, strafe = 0, surf = -30 }
-- Départ du surf : distance (studs) au bord de la plateforme
local START_FROM_EDGE = 10
-- Marge de chute sous le sol d'une étape avant le retour au départ
local FALL_MARGIN = 30
-- Caillebotis du départ du surf : grille fine en croix (une barre de GRATING_BAR de large tous les GRATING_PITCH studs en
-- travers, tous les GRATING_COLUMN_PITCH dans la longueur), cadre de GRATING_FRAME : la rampe en contrebas domine la vue
local GRATING_PITCH = 0.6
local GRATING_BAR = 0.2
local GRATING_HEIGHT = 0.12 -- barres basses : vues en rasant, elles masquent moins la rampe
local GRATING_COLUMN_PITCH = 2.4 -- barres dans le sens de la marche, plus espacées (porteuses)
local GRATING_FRAME = 0.8
-- Arrivée du surf : épaisseur de la dalle, hauteur du bandeau d'acier de son bord
local GOAL_THICKNESS = 10
local GOAL_TRIM = 1.2
-- Surf : un chevron le long de la crête tous les CHEVRON_SPACING studs
local CHEVRON_SPACING = 18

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

-- Cette méthode permet d'ajouter un muret et sa ligne de couronnement (boîte centrée, repère de l'étape) lorsque le plan
-- décrit le bord d'une piste ou de l'arrivée.
local function wall(parts: { PartSpec }, stage: Stage, name: string, center: Vector3, size: Vector3)
	table.insert(parts, box(stage, name, center, size, "wall"))
	local o = COPING_OVERHANG * 2
	table.insert(
		parts,
		box(
			stage,
			name .. "Coping",
			center + Vector3.new(0, size.Y / 2 + COPING_HEIGHT / 2, 0),
			Vector3.new(size.X + o, COPING_HEIGHT, size.Z + o),
			"coping"
		)
	)
end

-- Cette méthode permet d'ajouter le sol, les murets et les marquages d'une piste rectangulaire (bhop, strafe) lorsque le
-- plan est décrit : sol de dessus y = 0, du bord de départ (z = 10) jusqu'à z = -length, murets bas couronnés sur les
-- quatre côtés, bandes au sol le long des murets. Le décor (façades, bornes) vient de Radoub (TutorialDressing).
local function track(parts: { PartSpec }, stage: Stage, dims: { width: number, length: number, wall: number })
	local w, l, h = dims.width, dims.length, dims.wall
	-- Tronçons d'au plus SEGMENT_MAX studs : une pièce Roblox ne dépasse pas 2048 (au-delà, elle est tronquée)
	local span = l + 10
	local count = math.ceil(span / SEGMENT_MAX)
	local piece = span / count
	for i = 0, count - 1 do
		local zMid = 10 - piece * (i + 0.5)
		table.insert(parts, box(stage, "Floor", Vector3.new(0, -2, zMid), Vector3.new(w, 4, piece), "floor"))
		wall(parts, stage, "WallLeft", Vector3.new(-w / 2 - 1, h / 2, zMid), Vector3.new(2, h, piece))
		wall(parts, stage, "WallRight", Vector3.new(w / 2 + 1, h / 2, zMid), Vector3.new(2, h, piece))
		-- Bandes au sol à 3 studs des murets
		for _, side in { -1, 1 } do
			table.insert(
				parts,
				box(
					stage,
					"Stripe",
					Vector3.new(side * (w / 2 - 3), 0.05, zMid),
					Vector3.new(1.2, 0.1, piece),
					"stripe"
				)
			)
		end
	end
	wall(parts, stage, "WallBack", Vector3.new(0, h / 2, 11), Vector3.new(w + 4, h, 2))
	wall(parts, stage, "WallEnd", Vector3.new(0, h / 2, -l - 1), Vector3.new(w + 4, h, 2))
	-- Lignes en travers tous les 100 studs (repères de distance)
	for z = -100, -l + 50, -100 do
		table.insert(parts, box(stage, "Mark", Vector3.new(0, 0.05, z), Vector3.new(w - 12, 0.1, 0.8), "stripe"))
	end
end

-- Cette méthode permet d'ajouter la plateforme de départ du surf lorsque le plan est décrit : un sol solide invisible
-- (le mouvement ne doit pas passer entre deux barres) sous une grille fine en croix et son cadre, ajourée pour laisser
-- voir la rampe en contrebas.
local function grating(parts: { PartSpec }, center: Vector3, size: Vector3)
	table.insert(parts, box("surf", "Start", center, size, "collider"))
	local top = center.Y + size.Y / 2
	local inner = size - Vector3.new(GRATING_FRAME * 2, 0, GRATING_FRAME * 2)
	for _, side in { -1, 1 } do
		table.insert(
			parts,
			box(
				"surf",
				"StartFrame",
				Vector3.new(center.X + side * (size.X / 2 - GRATING_FRAME / 2), top - 0.3, center.Z),
				Vector3.new(GRATING_FRAME, 0.6, size.Z),
				"grating"
			)
		)
		table.insert(
			parts,
			box(
				"surf",
				"StartFrame",
				Vector3.new(center.X, top - 0.3, center.Z + side * (size.Z / 2 - GRATING_FRAME / 2)),
				Vector3.new(inner.X, 0.6, GRATING_FRAME),
				"grating"
			)
		)
	end
	-- Barres en travers (le long de X), puis dans le sens de la marche (le long de Z), un peu plus bas
	local rows = math.floor(inner.Z / GRATING_PITCH)
	local firstZ = center.Z - (rows - 1) * GRATING_PITCH / 2
	for i = 0, rows - 1 do
		table.insert(
			parts,
			box(
				"surf",
				"StartBar",
				Vector3.new(center.X, top - GRATING_HEIGHT / 2, firstZ + i * GRATING_PITCH),
				Vector3.new(inner.X, GRATING_HEIGHT, GRATING_BAR),
				"grating"
			)
		)
	end
	local columns = math.floor(inner.X / GRATING_COLUMN_PITCH)
	local firstX = center.X - (columns - 1) * GRATING_COLUMN_PITCH / 2
	for i = 0, columns - 1 do
		table.insert(
			parts,
			box(
				"surf",
				"StartBar",
				Vector3.new(firstX + i * GRATING_COLUMN_PITCH, top - GRATING_HEIGHT * 1.5, center.Z),
				Vector3.new(GRATING_BAR, GRATING_HEIGHT, inner.Z),
				"grating"
			)
		)
	end
end

-- Cette méthode permet de calculer les points de la crête de la rampe de surf (repère de l'étape), du début au bout,
-- lorsque le plan ou une règle les demande.
local function ridgePoints(): { Vector3 }
	local r = SURF.ramp
	local points = { Vector3.new(0, r.ridgeStart, r.zStart) }
	for _, segment in r.profile do
		local last = points[#points]
		local rise = segment.run * math.tan(math.rad(segment.pitch))
		table.insert(points, last + Vector3.new(0, rise, -segment.run))
	end
	return points
end

-- Cette méthode permet de calculer le coin d'un segment de rampe entre deux points de crête lorsque le plan est décrit :
-- CFrame et taille (X local = longueur vers l'avant, Z local = vers la crête, à droite), prolongé de RAMP_OVERLAP aux
-- plis intérieurs.
local function segmentFrame(a: Vector3, b: Vector3, extendStart: boolean, extendEnd: boolean): (CFrame, Vector3)
	local r = SURF.ramp
	local dir = (b - a).Unit
	local pitch = math.asin(dir.Y)
	local startPoint = if extendStart then a - dir * RAMP_OVERLAP else a
	local endPoint = if extendEnd then b + dir * RAMP_OVERLAP else b
	local length = (endPoint - startPoint).Magnitude
	local axes = CFrame.fromMatrix(Vector3.zero, Vector3.new(0, 0, -1), Vector3.new(0, 1, 0))
		* CFrame.Angles(0, 0, pitch)
	local ridgeMid = (startPoint + endPoint) / 2
	-- Crête = arête haute du coin (Y local +, Z local +) ; LookVector = -Z local
	local center = ridgeMid - axes.UpVector * (r.height / 2) + axes.LookVector * (r.halfWidth / 2)
	return stageFrame("surf") * CFrame.new(center) * axes, Vector3.new(length, r.height, r.halfWidth)
end

-- Cette méthode permet de donner le premier segment de rampe (CFrame, taille) lorsque les tests vérifient la face.
local function rampFrame(): (CFrame, Vector3)
	local points = ridgePoints()
	return segmentFrame(points[1], points[2], false, #points > 2)
end

-- Cette méthode permet de lire le point le plus bas de la crête (repère de l'étape) lorsque le plan ou les tests le
-- comparent à l'arrivée.
function TutorialLayout.lowestRidge(): Vector3
	local lowest = nil
	for _, point in ridgePoints() do
		if not lowest or point.Y < lowest.Y then
			lowest = point
		end
	end
	return lowest :: Vector3
end

-- Cette méthode permet de lire le bout de la crête (repère de l'étape) lorsque le plan place l'arrivée.
local function ridgeEnd(): Vector3
	local points = ridgePoints()
	return points[#points]
end

-- Cette méthode permet de lire le bord proche de la plateforme d'arrivée (z, repère de l'étape) lorsque le plan ou une
-- règle la placent.
function TutorialLayout.goalNearZ(): number
	return ridgeEnd().Z - SURF.gap
end

-- Cette méthode permet de lire la hauteur du dessus de la plateforme d'arrivée (repère de l'étape surf) lorsque le plan
-- ou le but la demande.
function TutorialLayout.goalTop(): number
	return ridgeEnd().Y - SURF.goal.drop
end

-- Cette méthode permet de lister les pièces de la zone lorsque le serveur la construit (TutorialService).
function TutorialLayout.parts(): { PartSpec }
	local parts: { PartSpec } = {}
	track(parts, "bhop", BHOP)
	track(parts, "strafe", STRAFE)

	local s = SURF
	local startCenter = Vector3.new(s.start.x, -s.start.size.Y / 2, s.start.z)
	grating(parts, startCenter, s.start.size)
	local points = ridgePoints()
	for i = 1, #points - 1 do
		local cf, size = segmentFrame(points[i], points[i + 1], i > 1, i < #points - 1)
		table.insert(parts, { name = "Ramp", shape = "wedge", cframe = cf, size = size, role = "ramp" })
		-- Arête sur la crête de ce segment (repère du regard), sans le recouvrement
		local bare, bareSize = segmentFrame(points[i], points[i + 1], false, false)
		table.insert(parts, {
			name = "RampEdge",
			shape = "block",
			cframe = bare * CFrame.new(0, bareSize.Y / 2 + 0.05, bareSize.Z / 2),
			size = Vector3.new(bareSize.X, 0.3, 0.8),
			role = "edge",
		})
		-- Chevrons pointés vers l'avant, posés sur la face juste sous la crête : le repère du regard dans l'axe
		for d = CHEVRON_SPACING / 2, bareSize.X - 4, CHEVRON_SPACING do
			local tip = bare * CFrame.new(-bareSize.X / 2 + d, bareSize.Y / 2 + 0.4, bareSize.Z / 2 - 2.5)
			for _, sign in { -1, 1 } do
				table.insert(parts, {
					name = "Chevron",
					shape = "block",
					cframe = tip * CFrame.Angles(0, sign * math.rad(35), 0) * CFrame.new(-2.5, 0, 0),
					size = Vector3.new(5, 0.3, 0.7),
					role = "edge",
				})
			end
		end
	end
	local g = s.goal
	local top = TutorialLayout.goalTop()
	local zNear = TutorialLayout.goalNearZ()
	local zMid = zNear - g.length / 2
	-- Vraie plateforme : dalle épaisse, bandeau d'acier sur ses quatre chants, muret couronné au fond
	table.insert(
		parts,
		box(
			"surf",
			"Goal",
			Vector3.new(g.x, top - GOAL_THICKNESS / 2, zMid),
			Vector3.new(g.width, GOAL_THICKNESS, g.length),
			"floor"
		)
	)
	local trimY = top - GOAL_TRIM / 2 + 0.05
	for _, side in { -1, 1 } do
		table.insert(
			parts,
			box(
				"surf",
				"GoalTrim",
				Vector3.new(g.x + side * (g.width / 2 + 0.3), trimY, zMid),
				Vector3.new(0.6, GOAL_TRIM, g.length + 1.2),
				"trim"
			)
		)
		table.insert(
			parts,
			box(
				"surf",
				"GoalTrim",
				Vector3.new(g.x, trimY, zMid + side * (g.length / 2 + 0.3)),
				Vector3.new(g.width + 1.2, GOAL_TRIM, 0.6),
				"trim"
			)
		)
	end
	wall(
		parts,
		"surf",
		"GoalWall",
		Vector3.new(g.x, top + g.wall / 2, zNear - g.length - 1),
		Vector3.new(g.width, g.wall, 2)
	)
	-- Repère de l'arrivée : un cadre au sol, à 8 studs du bord (le jaune plein était trop fort)
	local innerX, innerZ = g.width - 16, g.length - 16
	for _, side in { -1, 1 } do
		table.insert(
			parts,
			box(
				"surf",
				"GoalMark",
				Vector3.new(g.x + side * innerX / 2, top + 0.05, zMid),
				Vector3.new(2, 0.1, innerZ),
				"goal"
			)
		)
		table.insert(
			parts,
			box(
				"surf",
				"GoalMark",
				Vector3.new(g.x, top + 0.05, zMid + side * innerZ / 2),
				Vector3.new(innerX, 0.1, 2),
				"goal"
			)
		)
	end
	return parts
end

-- Cette méthode permet de donner le CFrame de la racine au départ d'une étape lorsque le joueur y est placé (arrivée,
-- chute, étape suivante) : posée au-dessus du sol, tournée vers l'avant de la piste.
function TutorialLayout.startCFrame(stage: Stage): CFrame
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
-- position acceptée : chute sous la rampe et l'arrivée (surf), sous le sol ou au bout de la piste (bhop, strafe) ; le
-- joueur repart alors du départ. ahead (studs) avance les seuils : le client lance le fondu au noir avant que le
-- serveur ne replace (sans quoi le replacement tombait avant le noir).
function TutorialLayout.isOut(stage: Stage, pos: Vector3, ahead: number?): boolean
	local a = ahead or 0
	local p = toLocal(stage, pos)
	if stage == "surf" then
		local floor = math.min(TutorialLayout.goalTop(), TutorialLayout.lowestRidge().Y - SURF.ramp.height)
		return p.Y < floor - FALL_MARGIN + a
	end
	local dims = if stage == "bhop" then BHOP else STRAFE
	-- Bout de piste : à moins d'un saut du mur du fond
	return p.Y < -FALL_MARGIN + a or p.Z < -dims.length + 25 + a
end

-- Cette méthode permet de savoir si une position (racine, monde) est sur la plateforme d'arrivée du surf lorsque la
-- règle de réussite le demande : au-dessus de son dessus (racine à hauteur de corps), dans son emprise ; margin élargit
-- l'emprise (le serveur juge une position un peu en retard).
function TutorialLayout.inGoal(pos: Vector3, margin: number?): boolean
	local m = margin or 0
	local p = toLocal("surf", pos)
	local g = SURF.goal
	local zNear = TutorialLayout.goalNearZ()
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
		if math.abs(p.X) < 400 and p.Z < 100 and p.Z > -STRAFE.length - 200 and p.Y < 200 and p.Y > -400 then
			return stage
		end
	end
	return nil
end

-- Cotes du surf réglables par setSurf : nom de la clé → table et champ de SURF
local SURF_KEYS = {
	height = { "ramp", "height" },
	halfWidth = { "ramp", "halfWidth" },
	gap = { "", "gap" },
	goalDrop = { "goal", "drop" },
	goalWidth = { "goal", "width" },
	goalLength = { "goal", "length" },
	goalX = { "goal", "x" },
	startX = { "start", "x" },
}

-- Cette méthode permet de lire des cotes du surf écrites « clé=valeur,clé=valeur » lorsque Studio les règle à chaud
-- (attribut Workspace DebugTutorialSurf, réglage de la rampe par mesure) ; clés inconnues et valeurs non numériques
-- ignorées. Le profil s'écrit « profile=pente:longueur/pente:longueur/… ».
function TutorialLayout.parseSurf(text: string): { [string]: any }
	local result: { [string]: any } = {}
	for key, value in string.gmatch(text, "([%a]+)%s*=%s*([%-%d%.]+)") do
		local number = tonumber(value)
		if SURF_KEYS[key] and number then
			result[key] = number
		end
	end
	local profileText = string.match(text, "profile%s*=%s*([%-%d%.:/]+)")
	if profileText then
		local profile = {}
		for pitch, run in string.gmatch(profileText, "([%-%d%.]+):([%d%.]+)") do
			local p, r = tonumber(pitch), tonumber(run)
			if p and r and r > 0 then
				table.insert(profile, { pitch = p, run = r })
			end
		end
		if #profile > 0 then
			result.profile = profile
		end
	end
	return result
end

-- Cette méthode permet de changer des cotes du surf lorsque Studio règle la rampe à chaud (serveur et client
-- appliquent les mêmes valeurs ; parts() et les règles suivent).
function TutorialLayout.setSurf(values: { [string]: any })
	for key, value in values do
		if key == "profile" then
			SURF.ramp.profile = value
		else
			local path = SURF_KEYS[key]
			if path then
				local target = if path[1] == "" then SURF else (SURF :: any)[path[1]]
				target[path[2]] = value
			end
		end
	end
end

-- Cotes exposées aux tests et aux sondes de mesure
TutorialLayout.SURF = SURF
TutorialLayout.BHOP = BHOP
TutorialLayout.STRAFE = STRAFE
TutorialLayout.rampFrame = rampFrame
TutorialLayout.ridgePoints = ridgePoints
TutorialLayout.stageFrame = stageFrame
TutorialLayout.toLocal = toLocal

return TutorialLayout
