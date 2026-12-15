-- Règles pures de la rotation de vue des pistes d'arme (#694, MIASMA) : la vue tourne avec le coup (et secoue à
-- l'impact) d'après une table image par image (WeaponViewTables), lue au temps de la piste du viewmodel ; à la fin
-- d'une piste ou quand une autre la coupe, ce qui reste de rotation revient à zéro en fondu, sans saut. Sans Instance :
-- testées sous Lune (tests/specs/ViewKickRules.spec.luau), appliquées par client/camera/ViewKick.
local ViewKickRules = {}

-- Durée (s) du retour à zéro de la rotation laissée par une piste finie ou coupée
ViewKickRules.RESIDUAL_FADE = 0.15

export type Table = { fps: number, angles: { number } }

-- Cette méthode permet de trouver la table de vue d'une piste lorsqu'elle démarre : table de l'arme (viewmodel), piste
-- reprise d'une autre par `alias` ; nil si la piste ne tourne pas la vue.
function ViewKickRules.find(tables: { [string]: any }, viewmodelName: string, trackName: string): Table?
	local weapon = tables[viewmodelName]
	if not weapon then
		return nil
	end
	local name = (weapon.alias and weapon.alias[trackName]) or trackName
	local angles = weapon.tracks[name]
	if not angles then
		return nil
	end
	return { fps = weapon.fps, angles = angles }
end

-- Cette méthode permet de lire les angles (rx, ry, rz, radians) d'une table à l'instant t de la piste lorsque la caméra
-- se met à jour : interpolation linéaire entre deux images, bornée à la première et à la dernière.
function ViewKickRules.sample(view: Table, t: number): (number, number, number)
	local angles = view.angles
	local n = #angles // 3
	if n == 0 then
		return 0, 0, 0
	end
	local x = math.clamp(t * view.fps, 0, n - 1)
	local i = math.floor(x)
	local f = x - i
	local j = math.min(i + 1, n - 1)
	local a, b = i * 3, j * 3
	return angles[a + 1] + (angles[b + 1] - angles[a + 1]) * f,
		angles[a + 2] + (angles[b + 2] - angles[a + 2]) * f,
		angles[a + 3] + (angles[b + 3] - angles[a + 3]) * f
end

-- Cette méthode permet de donner la part (1 → 0) de la rotation résiduelle encore appliquée `elapsed` secondes après
-- la fin ou la coupure d'une piste : départ et arrivée à vitesse nulle (smoothstep), 0 au-delà de `duration`.
function ViewKickRules.residualWeight(elapsed: number, duration: number): number
	if duration <= 0 or elapsed >= duration then
		return 0
	end
	if elapsed <= 0 then
		return 1
	end
	local u = elapsed / duration
	return 1 - u * u * (3 - 2 * u)
end

return ViewKickRules
