-- Choix du son de retour de touche (#726) : touche, tête sans kill, ou kill (le kill remplace le tick, tête comprise).
local HitSoundRules = {}

HitSoundRules.Kind = {
	HIT = "Hit",
	HEAD = "Head",
	KILL = "Kill",
}

-- Cette méthode permet de choisir le type de son lorsqu'une touche est confirmée : le kill prime sur la tête, qui
-- prime sur la touche simple.
function HitSoundRules.kindFor(isKill: boolean?, isHeadshot: boolean?): string
	if isKill == true then
		return HitSoundRules.Kind.KILL
	end
	if isHeadshot == true then
		return HitSoundRules.Kind.HEAD
	end
	return HitSoundRules.Kind.HIT
end

return HitSoundRules
