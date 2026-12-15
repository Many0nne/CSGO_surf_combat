--!strict
-- Règle pure de l'apparition du viewmodel à la sortie d'une arme (#694, E2b). Rendu visible dans `equipTool`, en même
-- temps que `Play` de l'Equip, le viewmodel était dessiné une image avec la pose restée dans ses joints (pose de repos) :
-- Roblox rend l'image avant le pas d'animation qui applique la piste. À la première sortie d'une session, la piste n'est
-- pas encore chargée (temps bloqué à 0) et la pose de repos restait affichée plus longtemps (AWP : 14 images, 0,3 s).
-- Le viewmodel n'apparaît donc qu'une fois la première pose de sa piste appliquée.

local ViewmodelReveal = {}

-- Délai (s) au-delà duquel le viewmodel apparaît même si sa piste n'a pas avancé (asset qui ne se charge pas) : l'arme
-- ne doit jamais rester invisible.
ViewmodelReveal.TIMEOUT = 1

export type TrackState = { Length: number, TimePosition: number, IsPlaying: boolean }

-- Cette méthode permet de savoir si le viewmodel peut apparaître lorsqu'on attend la première pose de sa piste de
-- sortie : pas de piste, piste chargée et avancée d'un pas, piste déjà finie, ou délai de secours écoulé.
function ViewmodelReveal.ready(track: TrackState?, waited: number): boolean
	if track == nil or waited >= ViewmodelReveal.TIMEOUT then
		return true
	end
	if not track.IsPlaying then
		return true
	end
	return track.Length > 0 and track.TimePosition > 0
end

return ViewmodelReveal
