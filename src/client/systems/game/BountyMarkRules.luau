-- Marque du joueur mis à prix (#825) : règles pures du rendu client (BountyMark), testées sous Lune
-- (tests/specs/BountyMarkRules.spec.luau). Un crâne au-dessus de la tête et une traînée rouge derrière lui.
local BountyMarkRules = {}

-- Rendu d'une variante : crâne en studs (grandit de près) plus un plancher (lisible de loin), largeur de la
-- traînée au personnage (studs) et son plancher de loin, durée d'un point de la traînée (s : sa
-- longueur suit la vitesse), transparence au départ ; `plain` : crâne plein au lieu du crâne hachuré. Planchers en px
-- d'un écran de REFERENCE_HEIGHT px, à l'échelle de l'écran du joueur : même rendu relatif partout
export type Variant = {
	skullStuds: number,
	skullPixels: number,
	trailWidth: number,
	trailPixels: number,
	trailLifetime: number,
	trailTransparency: number,
	plain: boolean?,
}

BountyMarkRules.VARIANTS = {
	A = {
		skullStuds = 2,
		skullPixels = 28,
		trailWidth = 0.9,
		trailPixels = 3,
		trailLifetime = 0.4,
		trailTransparency = 0.25,
	},
	B = {
		skullStuds = 2.6,
		skullPixels = 48,
		trailWidth = 1.6,
		trailPixels = 6,
		trailLifetime = 0.7,
		trailTransparency = 0.1,
	},
	C = {
		skullStuds = 3.4,
		skullPixels = 72,
		trailWidth = 2.6,
		trailPixels = 9,
		trailLifetime = 1.1,
		trailTransparency = 0,
	},
	BP = {
		skullStuds = 2.6,
		skullPixels = 48,
		trailWidth = 1.6,
		trailPixels = 6,
		trailLifetime = 0.7,
		trailTransparency = 0.1,
		plain = true,
	},
} :: { [string]: Variant }
BountyMarkRules.DEFAULT = "B"
-- Attribut de Workspace, Studio seulement : variante montrée (« A », « B », « C », « BP » : B à crâne plein)
BountyMarkRules.DEBUG_ATTRIBUTE = "DebugBountyMark"

BountyMarkRules.REFERENCE_HEIGHT = 1080
-- Contour noir du crâne, en part de sa taille : sans lui, le dessin éclaté ne se reconnaît pas sur un fond clair
BountyMarkRules.OUTLINE = 0.035
-- Écart entre le haut de la tête et le bas du crâne (studs)
BountyMarkRules.SKULL_GAP = 0.6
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

-- Cette méthode permet de calculer le plancher du crâne en px de l'écran du joueur lorsque la marque se pose ou que
-- la fenêtre change de taille.
function BountyMarkRules.skullOffset(variant: Variant, screenHeight: number): number
	return math.floor(variant.skullPixels * screenHeight / BountyMarkRules.REFERENCE_HEIGHT + 0.5)
end

-- Cette méthode permet de calculer la hauteur du crâne à l'écran (px) lorsqu'on juge sa lisibilité à une distance
-- (studs), pour une hauteur d'écran (px) et un FOV vertical (degrés).
function BountyMarkRules.skullHeight(variant: Variant, distance: number, screenHeight: number, fov: number): number
	local visible = 2 * math.max(distance, 0.1) * math.tan(math.rad(fov) / 2)
	return variant.skullStuds * screenHeight / visible + BountyMarkRules.skullOffset(variant, screenHeight)
end

-- Cette méthode permet de calculer l'élargissement de la traînée lorsque le marqué est à `distance` studs : 1 de près,
-- plus de loin pour garder `trailPixels` px (écran de 1080 px, FOV 90° ; la lunette la grossit donc encore).
function BountyMarkRules.trailScale(variant: Variant, distance: number): number
	local floor = variant.trailPixels * 2 * distance / BountyMarkRules.REFERENCE_HEIGHT
	return math.clamp(floor / variant.trailWidth, 1, BountyMarkRules.TRAIL_SCALE_MAX)
end

-- Cette méthode permet de calculer la durée de la traînée lorsque le marqué va à `speed` studs/s à `distance` studs de
-- l'observateur : celle de la variante, raccourcie pour ne pas dépasser TRAIL_REACH de cette distance.
function BountyMarkRules.trailLifetime(variant: Variant, distance: number, speed: number): number
	if speed <= 0 then
		return variant.trailLifetime
	end
	local reach = BountyMarkRules.TRAIL_REACH * distance / speed
	return math.clamp(reach, BountyMarkRules.TRAIL_LIFETIME_MIN, variant.trailLifetime)
end

-- Cette méthode permet de reconnaître un téléport lorsque le marqué a bougé de `distance` studs en `dt` s : la traînée
-- est alors effacée au lieu de barrer la map.
function BountyMarkRules.isTeleport(distance: number, dt: number): boolean
	return distance > BountyMarkRules.TELEPORT_SPEED * math.max(dt, BountyMarkRules.CHECK_INTERVAL)
end

return BountyMarkRules
