-- Marque du joueur mis à prix (#825) : règles pures du rendu client (BountyMark), testées sous Lune
-- (tests/specs/BountyMarkRules.spec.luau). Une couronne au-dessus de la tête, une légère aura et une traînée.
local BountyMarkRules = {}

-- Rendu d'une variante : forme de la couronne (BountyCrown), sa largeur en studs (de près) et son plancher de loin (px
-- d'un écran de REFERENCE_HEIGHT px, même part de l'écran partout), sa rotation (radians/s), l'aura du marqué :
-- « outline » liseré autour du corps, « dust » paillettes qui montent, « rays » rayons derrière lui
export type Variant = {
	crown: "royal" | "imperial" | "solar",
	studs: number,
	pixels: number,
	spin: number,
	aura: "outline" | "dust" | "rays",
}

BountyMarkRules.VARIANTS = {
	A = { crown = "royal", studs = 2.5, pixels = 38, spin = 0.8, aura = "outline" },
	B = { crown = "imperial", studs = 2.5, pixels = 38, spin = 0.8, aura = "dust" },
	C = { crown = "solar", studs = 2.5, pixels = 38, spin = 0.8, aura = "rays" },
} :: { [string]: Variant }
BountyMarkRules.DEFAULT = "A"
-- Attributs de Workspace, Studio seulement : variante montrée (« A », « B », « C ») et couleur de la traînée
-- (« or », « rouge »)
BountyMarkRules.DEBUG_ATTRIBUTE = "DebugBountyMark"
BountyMarkRules.DEBUG_TRAIL_ATTRIBUTE = "DebugBountyTrail"

BountyMarkRules.TRAIL_COLORS = {
	["or"] = Color3.fromRGB(255, 190, 50),
	rouge = Color3.fromRGB(226, 58, 40), -- UITheme.Colors.HitRed
} :: { [string]: Color3 }
BountyMarkRules.TRAIL_DEFAULT = "or"
-- Traînée (choix de l'utilisateur, 22/12/2026) : largeur au personnage (studs), plancher de loin (px), durée d'un point
-- (s : sa longueur suit la vitesse), transparence au départ
BountyMarkRules.TRAIL_WIDTH = 1.6
BountyMarkRules.TRAIL_PIXELS = 6
BountyMarkRules.TRAIL_LIFETIME = 0.7
BountyMarkRules.TRAIL_TRANSPARENCY = 0.1

BountyMarkRules.REFERENCE_HEIGHT = 1080
-- Écart entre le haut de la tête et le dessous de la couronne, en part de sa largeur : agrandie de loin, elle s'élève
-- d'autant et ne couvre pas le joueur, même vu d'en haut (jusqu'à ~30°)
BountyMarkRules.CROWN_GAP = 0.24
-- Suivi de la tête (1/s) : la couronne monte plus vite qu'elle ne redescend ; les sauts de
-- l'animation (2 studs en une frame) ne la font pas trembler
BountyMarkRules.HEAD_RISE = 2.5
BountyMarkRules.HEAD_FALL = 0.8
BountyMarkRules.HEAD_SIDE = 2
-- Écart de taille à partir duquel la couronne est remise à l'échelle (part de sa taille : moins d'un px de loin)
BountyMarkRules.SCALE_STEP = 0.03
-- Contrôle de la ligne de vue et du personnage marqué : 10 fois par seconde, pas à chaque frame
BountyMarkRules.CHECK_INTERVAL = 0.1
-- Élargissement maximal de la traînée (borne de Trail.WidthScale : 10)
BountyMarkRules.TRAIL_SCALE_MAX = 10
-- Longueur de la traînée au plus, en part de la distance à l'observateur : elle s'efface avant d'atteindre la caméra
-- d'un poursuivant (sinon elle couvrait jusqu'à la moitié de son écran), et ne change pas de loin
BountyMarkRules.TRAIL_REACH = 0.6
BountyMarkRules.TRAIL_LIFETIME_MIN = 0.1
-- Vitesse (studs/s) au-delà de laquelle un déplacement est un téléport (prison, #743) : le jeu plafonne à 594
BountyMarkRules.TELEPORT_SPEED = 900

-- Cette méthode permet de choisir la variante à montrer lorsque la marque se pose : celle demandée si elle existe,
-- sinon celle par défaut.
function BountyMarkRules.variant(name: any): Variant
	return (type(name) == "string" and BountyMarkRules.VARIANTS[name])
		or BountyMarkRules.VARIANTS[BountyMarkRules.DEFAULT]
end

-- Cette méthode permet de savoir si la marque se montre lorsque l'écran du joueur change : en partie seulement.
function BountyMarkRules.shownIn(state: string?): boolean
	return state == "IN_ROUND" or state == "DEAD"
end

-- Cette méthode permet de choisir la couleur de la traînée lorsque la marque se pose : celle demandée si elle existe,
-- sinon celle par défaut.
function BountyMarkRules.trailColor(name: any): Color3
	return (type(name) == "string" and BountyMarkRules.TRAIL_COLORS[name])
		or BountyMarkRules.TRAIL_COLORS[BountyMarkRules.TRAIL_DEFAULT]
end

-- Cette méthode permet de calculer la taille (studs) que couvrent `pixels` px d'un écran de REFERENCE_HEIGHT px à
-- `distance` studs, au FOV du jeu (90° vertical) : la lunette grossit donc encore la marque.
local function studsFor(pixels: number, distance: number): number
	return pixels * 2 * distance / BountyMarkRules.REFERENCE_HEIGHT
end

-- Cette méthode permet de calculer la largeur de la couronne (studs) lorsque le marqué est à `distance` studs : à
-- l'échelle du joueur de près, puis plus grande de loin pour garder `pixels` px à l'écran.
function BountyMarkRules.crownWidth(variant: Variant, distance: number): number
	return math.max(variant.studs, studsFor(variant.pixels, distance))
end

-- Cette méthode permet de rapprocher la position suivie (`offset`) du dessus de la tête (`goal`) lorsqu'une frame de
-- `dt` s passe : montée rapide, descente lente, côtés à part.
function BountyMarkRules.followHead(offset: Vector3, goal: Vector3, dt: number): Vector3
	local side = 1 - math.exp(-BountyMarkRules.HEAD_SIDE * dt)
	local rate = if goal.Y > offset.Y then BountyMarkRules.HEAD_RISE else BountyMarkRules.HEAD_FALL
	local up = 1 - math.exp(-rate * dt)
	return Vector3.new(
		offset.X + (goal.X - offset.X) * side,
		offset.Y + (goal.Y - offset.Y) * up,
		offset.Z + (goal.Z - offset.Z) * side
	)
end

-- Cette méthode permet de calculer l'élargissement de la traînée lorsque le marqué est à `distance` studs : 1 de près,
-- plus de loin pour garder TRAIL_PIXELS px.
function BountyMarkRules.trailScale(distance: number): number
	local floor = studsFor(BountyMarkRules.TRAIL_PIXELS, distance)
	return math.clamp(floor / BountyMarkRules.TRAIL_WIDTH, 1, BountyMarkRules.TRAIL_SCALE_MAX)
end

-- Cette méthode permet de calculer la durée de la traînée lorsque le marqué va à `speed` studs/s à `distance` studs de
-- l'observateur : TRAIL_LIFETIME, raccourcie pour ne pas dépasser TRAIL_REACH de cette distance.
function BountyMarkRules.trailLifetime(distance: number, speed: number): number
	if speed <= 0 then
		return BountyMarkRules.TRAIL_LIFETIME
	end
	local reach = BountyMarkRules.TRAIL_REACH * distance / speed
	return math.clamp(reach, BountyMarkRules.TRAIL_LIFETIME_MIN, BountyMarkRules.TRAIL_LIFETIME)
end

-- Cette méthode permet de reconnaître un téléport lorsque le marqué a bougé de `distance` studs en `dt` s : la traînée
-- est alors effacée au lieu de barrer la map.
function BountyMarkRules.isTeleport(distance: number, dt: number): boolean
	return distance > BountyMarkRules.TELEPORT_SPEED * math.max(dt, BountyMarkRules.CHECK_INTERVAL)
end

return BountyMarkRules
