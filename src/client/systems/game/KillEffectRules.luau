-- Effet de kill vu du seul tueur (#727) : règles pures du rendu client (KillEffect), testées sous Lune
-- (tests/specs/KillEffectRules.spec.luau).
-- Deux pièces, commutables pour la comparaison (attribut de debug `KillEffect`, Studio seulement) : un contour bref du
-- corps (Highlight local) et une gerbe d'éclats en volume (Parts néon os et rouge d'impact) au point de la mort. La
-- gerbe s'étale dans le plan de l'écran du tueur, comme les éclats du hitmarker, et grandit avec la distance pour
-- rester lisible de loin sans couvrir l'écran de près. Réserves de taille fixe, prises à tour de rôle : trois kills
-- rapprochés ne font jamais plus de MAX effets à la fois.

local KillEffectRules = {}

-- Tirage au hasard fourni par l'appelant : nombre réel dans [min, max] (Random:NextNumber en jeu, suite fixe en test)
export type Rand = (min: number, max: number) -> number
-- Pièces montrées par une variante
export type Variant = { outline: boolean, burst: boolean }

-- Variantes à comparer (étape 1 de #727) : V1 contour seul, V2 gerbe seule, V3 les deux
KillEffectRules.VARIANTS = {
	V1 = { outline = true, burst = false },
	V2 = { outline = false, burst = true },
	V3 = { outline = true, burst = true },
} :: { [string]: Variant }
KillEffectRules.DEFAULT_VARIANT = "V3"
-- Attribut du joueur local (Studio seulement) qui choisit la variante sans redéploiement : "V1", "V2" ou "V3"
KillEffectRules.DEBUG_ATTRIBUTE = "KillEffect"

-- Contour : tenu OUTLINE_HOLD s puis effacé en OUTLINE_FADE s ; transparence du remplissage au plus fort (le contour
-- lui-même est opaque) ; au plus OUTLINE_MAX contours à la fois.
KillEffectRules.OUTLINE_HOLD = 0.3
KillEffectRules.OUTLINE_FADE = 0.25
KillEffectRules.OUTLINE_FILL = 0.45
KillEffectRules.OUTLINE_MAX = 3

-- Gerbe : SHARDS éclats dont RED_SHARDS en rouge d'impact (le reste en os), vie de BURST_LIFETIME s, au plus BURST_MAX
-- gerbes à la fois. Tailles en studs à l'échelle 1 : distance parcourue par l'éclat le plus rapide, longueur et
-- épaisseur d'un éclat, chute en fin de vie. Au FOV du jeu (90° vertical, hauteur visible = 2 × distance), un rayon
-- de 7 studs à 30 studs couvre ~12 % de la hauteur de l'écran : la gerbe déborde nettement du hitmarker (~5 %).
KillEffectRules.SHARDS = 10
KillEffectRules.RED_SHARDS = 4
KillEffectRules.BURST_LIFETIME = 0.45
KillEffectRules.BURST_MAX = 3
KillEffectRules.BURST_RADIUS = 7
KillEffectRules.SHARD_LENGTH = 2.4
KillEffectRules.SHARD_WIDTH = 0.45
KillEffectRules.SHARD_DROP = 1.6
-- Part de vitesse d'un éclat (au hasard), de longueur (au hasard), écart d'angle autour de sa place régulière (radians)
KillEffectRules.SHARD_SPEED = { 0.65, 1 }
KillEffectRules.SHARD_STRETCH = { 0.7, 1.3 }
KillEffectRules.SHARD_JITTER = 0.3
-- Direction d'un éclat : étoile dans le plan de l'écran, un peu tournée vers le tueur et vers le haut. La gerbe part
-- devant le corps (ORIGIN_FORWARD studs vers le tueur) : derrière lui, le corps la cacherait de près.
KillEffectRules.TOWARD_BIAS = 0.2
KillEffectRules.LIFT = 0.25
KillEffectRules.ORIGIN_FORWARD = 1.2
-- Échelle selon la distance tueur → victime : 1 à SCALE_REFERENCE studs, proportionnelle au-delà (taille à l'écran
-- constante), bornée par SCALE_MIN (couteau collé : pas d'éclats dans la figure) et SCALE_MAX
KillEffectRules.SCALE_REFERENCE = 30
KillEffectRules.SCALE_MIN = 0.15
KillEffectRules.SCALE_MAX = 10

-- Cette méthode permet de lire la variante demandée par l'attribut de debug lorsqu'un kill est confirmé ; une valeur
-- absente ou inconnue donne la variante par défaut.
function KillEffectRules.variant(value: any): Variant
	local key = if type(value) == "number" then "V" .. tostring(value) else value
	return KillEffectRules.VARIANTS[if type(key) == "string" then string.upper(key) else ""]
		or KillEffectRules.VARIANTS[KillEffectRules.DEFAULT_VARIANT]
end

-- Cette méthode permet de calculer l'opacité du contour (1 plein, 0 effacé) lorsqu'une frame passe ; elle vaut 0 une
-- fois la vie du contour finie.
function KillEffectRules.outlineAlpha(elapsed: number): number
	if elapsed < KillEffectRules.OUTLINE_HOLD then
		return 1
	end
	return math.clamp(1 - (elapsed - KillEffectRules.OUTLINE_HOLD) / KillEffectRules.OUTLINE_FADE, 0, 1)
end

-- Cette méthode permet de donner la durée de vie totale du contour lorsqu'on vérifie s'il est fini.
function KillEffectRules.outlineLifetime(): number
	return KillEffectRules.OUTLINE_HOLD + KillEffectRules.OUTLINE_FADE
end

-- Cette méthode permet de calculer l'échelle de la gerbe selon la distance du tueur à la victime lorsqu'elle jaillit :
-- taille à l'écran constante au-delà de SCALE_REFERENCE, bornée des deux côtés.
function KillEffectRules.burstScale(distance: number): number
	if distance ~= distance then
		return 1
	end
	return math.clamp(distance / KillEffectRules.SCALE_REFERENCE, KillEffectRules.SCALE_MIN, KillEffectRules.SCALE_MAX)
end

-- Cette méthode permet de choisir la place de la réserve à réutiliser lorsqu'un effet démarre : la première libre ou
-- finie, sinon la plus ancienne (rotation). `born` : instant de départ de chaque place, nil si libre.
function KillEffectRules.pick(born: { number? }, count: number, now: number, lifetime: number): number
	local oldest, oldestAt = 1, math.huge
	for i = 1, count do
		local at = born[i]
		if at == nil or now - at >= lifetime then
			return i
		end
		if at < oldestAt then
			oldest, oldestAt = i, at
		end
	end
	return oldest
end

-- Cette méthode permet de calculer, pour un instant de la vie d'un éclat (`t` de 0 à 1), sa course (part de son
-- trajet), sa taille (part de sa taille pleine), sa transparence et sa chute (part de SHARD_DROP) lorsqu'une frame passe.
function KillEffectRules.shardFrame(t: number): (number, number, number, number)
	t = math.clamp(t, 0, 1)
	local travel = 1 - (1 - t) ^ 3
	local grow = math.min(1, t / 0.08)
	local shrink = if t < 0.45 then 1 else 1 - (t - 0.45) / 0.55
	local transparency = if t < 0.6 then 0 else (t - 0.6) / 0.4
	return travel, grow * shrink, transparency, t * t
end

-- Cette méthode permet de tirer la direction d'un éclat lorsqu'une gerbe jaillit : `away` va du tueur vers la victime,
-- l'éclat `index` sur `count` prend sa place sur une étoile dans le plan de l'écran, décalée au hasard, puis penche
-- vers le tueur et vers le haut. Vecteur unitaire.
function KillEffectRules.shardDirection(away: Vector3, index: number, count: number, rand: Rand): Vector3
	local forward = if away.Magnitude > 1e-6 then away.Unit else Vector3.zAxis
	local right = forward:Cross(Vector3.yAxis)
	if right.Magnitude < 1e-3 then
		right = Vector3.xAxis
	end
	right = right.Unit
	local up = right:Cross(forward).Unit
	local jitter = KillEffectRules.SHARD_JITTER
	local angle = (index - 1) / count * 2 * math.pi + rand(-jitter, jitter)
	local planar = right * math.cos(angle) + up * math.sin(angle)
	return (planar - forward * KillEffectRules.TOWARD_BIAS + Vector3.yAxis * KillEffectRules.LIFT).Unit
end

-- Cette méthode permet de placer le départ de la gerbe devant le corps, côté tueur (`eye`), lorsqu'elle jaillit au
-- point de la mort ; jamais au-delà de la moitié de la distance.
function KillEffectRules.burstOrigin(death: Vector3, eye: Vector3): Vector3
	local toward = eye - death
	local distance = toward.Magnitude
	if distance < 1e-6 then
		return death
	end
	return death + toward.Unit * math.min(KillEffectRules.ORIGIN_FORWARD, distance / 2)
end

return KillEffectRules
