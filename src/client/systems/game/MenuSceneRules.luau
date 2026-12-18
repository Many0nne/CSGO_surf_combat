-- Règles pures des scènes 3D du menu (#253, sans Instance ni service) : FOV selon le format de l'écran, choix des pièces
-- de la map copiées (champ de la caméra, MapCopy), respiration du personnage, cadrage des personnages de Jouer (#772).
-- Testées sous Lune (tests/specs/MenuSceneRules.spec.luau).
local MenuSceneRules = {}

-- Respiration du personnage en pose : amplitude (rad) de la rotation de la taille et période (s)
MenuSceneRules.BREATH_ANGLE = math.rad(0.8)
MenuSceneRules.BREATH_PERIOD = 4.2

-- Vecteur lu par composantes : un Vector3 en jeu, une table sous Lune (pas de Vector3 hors Roblox)
type Vec = Vector3 | { X: number, Y: number, Z: number }

-- Cette méthode permet de donner le FOV vertical (degrés) lorsque l'écran n'est pas au format de référence : plus
-- étroit, on ouvre le FOV pour garder la largeur de référence (sinon le personnage et l'arme sortent du cadre) ; plus
-- large, on le garde.
function MenuSceneRules.fitFov(verticalFov: number, aspectRef: number, aspect: number): number
	if aspect >= aspectRef then
		return verticalFov
	end
	local halfWidth = math.tan(math.rad(verticalFov) / 2) * aspectRef
	return math.deg(2 * math.atan(halfWidth / aspect))
end

-- Cadrage du personnage sur Jouer (#772, étape 3), en px du bloc de 1280 x 720 (ecrans/Lobby.png) :
-- haut de la tête de ton personnage au centre x = 848, y = 90, tête de 80 px ; chaque membre du groupe présent dans le
-- lobby, derrière toi, décalé comme le second personnage de la maquette (tête 60 px plus à gauche, 29 px plus bas,
-- 0,92 fois plus petite), le suivant d'autant encore (au plus 3 en plus de toi)
-- stylua: ignore
MenuSceneRules.LOBBY_FRAME = {
	HeadX      = 848,
	HeadY      = 90,
	HeadPx     = 80,
	PartyDx    = -60,
	PartyDy    = 29,
	PartyScale = 0.92,
	PartyMax   = 3,
	BlockWidth = 1280,
	BlockHeight = 720,
}

-- Placement du bloc de 1280 x 720 d'un menu refait dans la fenêtre (UIKitRules.MenuLayout, px écran)
export type BlockLayout = { scale: number, x: number, y: number }

-- Cette méthode permet de donner le FOV vertical (degrés) de la caméra de Jouer lorsque la fenêtre ou le bloc changent :
-- le bloc (720 px de haut à l'échelle `scale`) voit `verticalFov`, la fenêtre de `height` px voit plus autour de lui
-- (le personnage garde sa place et sa taille dans le bloc, quel que soit le format).
function MenuSceneRules.blockFov(verticalFov: number, height: number, scale: number): number
	local blockHeight = MenuSceneRules.LOBBY_FRAME.BlockHeight * scale
	if blockHeight <= 0 then
		return verticalFov
	end
	local half = math.tan(math.rad(verticalFov) / 2) * height / blockHeight
	return math.deg(2 * math.atan(half))
end

-- Cette méthode permet de convertir un point du bloc (px de maquette) en direction de la caméra (tangentes, x vers la
-- droite, y vers le haut) lorsque le personnage de Jouer se place : la caméra regarde le centre de la fenêtre, le bloc
-- peut en être décalé (descendu sous les boutons Roblox).
function MenuSceneRules.blockDirection(
	px: number,
	py: number,
	layout: BlockLayout,
	width: number,
	height: number,
	verticalFov: number
): (number, number)
	local frame = MenuSceneRules.LOBBY_FRAME
	local focal = (frame.BlockHeight / 2) / math.tan(math.rad(verticalFov) / 2) * layout.scale
	local screenX = layout.x + px * layout.scale - width / 2
	local screenY = layout.y + py * layout.scale - height / 2
	return screenX / focal, -screenY / focal
end

-- Cette méthode permet de donner la distance (studs) à laquelle une tête de `headStuds` de haut mesure `headPx` px du
-- bloc lorsque le personnage de Jouer se place.
function MenuSceneRules.blockDepth(headStuds: number, headPx: number, verticalFov: number): number
	local focal = (MenuSceneRules.LOBBY_FRAME.BlockHeight / 2) / math.tan(math.rad(verticalFov) / 2)
	return focal * headStuds / headPx
end

-- Cette méthode permet de donner la place du haut de la tête (px du bloc) et la taille de la tête (px) du personnage de
-- rang `rank` sur Jouer (0 : toi ; 1 à 3 : membres du groupe derrière toi) lorsque la scène se cadre.
function MenuSceneRules.lobbySlot(rank: number): (number, number, number)
	local frame = MenuSceneRules.LOBBY_FRAME
	local shrink = frame.PartyScale ^ rank
	return frame.HeadX + frame.PartyDx * rank, frame.HeadY + frame.PartyDy * rank, frame.HeadPx * shrink
end

-- Cette méthode permet de décider si une pièce de la map (sphère englobante `center`, `radius`) doit être copiée pour
-- la scène lorsque le menu construit sa copie : dans le cône de la caméra (`eye`, `forward` unitaire, demi-angle de
-- tangente `tanHalf`) jusqu'à `maxDistance`, ou à moins de `nearRadius` de la caméra (ombres et bords du cadre).
function MenuSceneRules.inView(
	center: Vec,
	radius: number,
	eye: Vec,
	forward: Vec,
	tanHalf: number,
	maxDistance: number,
	nearRadius: number
): boolean
	local dx, dy, dz = center.X - eye.X, center.Y - eye.Y, center.Z - eye.Z
	local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
	if distance <= nearRadius + radius then
		return true
	end
	local along = dx * forward.X + dy * forward.Y + dz * forward.Z
	if along < -radius or along > maxDistance + radius then
		return false
	end
	local lateral = math.sqrt(math.max(0, distance * distance - along * along))
	return lateral <= math.max(along, 0) * tanHalf + radius
end

-- Cette méthode permet de donner la rotation (rad) de la taille du personnage à l'instant `t` (s) lorsqu'il respire
-- en pose : une oscillation lente et faible, nulle à t = 0.
function MenuSceneRules.breathAngle(t: number): number
	return MenuSceneRules.BREATH_ANGLE * math.sin(2 * math.pi * t / MenuSceneRules.BREATH_PERIOD)
end

return MenuSceneRules
