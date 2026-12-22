-- Notation des kills pour le clip de la partie (#499), règles pures sans Instance ni service (testées sous Lune,
-- tests/specs/HighlightRules.spec.luau). L'efficacité d'abord (FFA) : multi-kill, tir à la tête, série sans mourir ;
-- distance et flick pèsent moyennement ; vitesse, saut et arme difficile ne font que départager.
local HighlightRules = {}

-- Fenêtre (s) entre deux kills du même tireur pour qu'ils comptent dans un même multi-kill (et un même clip).
HighlightRules.MULTI_WINDOW = 4
-- Clip : secondes gardées avant le premier kill et après le dernier.
HighlightRules.PRE_ROLL = 3
HighlightRules.POST_ROLL = 1
-- Entre deux kills de la chaîne, le temps mort est coupé : on garde CUT_TAIL après le kill (la victime tombe) et CUT_LEAD
-- avant le suivant (l'approche). Moins de MIN_CUT s à retirer : pas de coupe, le plan continue (un saut si court se lirait
-- comme une saccade).
HighlightRules.CUT_LEAD = 1.1
HighlightRules.CUT_TAIL = 0.7
HighlightRules.MIN_CUT = 0.4
-- Longue chaîne : le temps gardé par kill se resserre pour viser TARGET_DURATION (s), jamais sous CUT_SCALE_MIN de
-- CUT_LEAD et CUT_TAIL (en dessous, l'approche ne se lit plus).
HighlightRules.TARGET_DURATION = 20
HighlightRules.CUT_SCALE_MIN = 2 / 3
-- Kills montrés au plus, les derniers de la chaîne : borne la durée du clip et l'historique à garder. Le clip (et donc
-- sa légende) ne compte que ceux-là.
HighlightRules.MAX_KILLS = 20
-- Durée maximale d'un clip (s) : MAX_KILLS kills au plus serré, chaque écart juste trop court pour être coupé.
HighlightRules.MAX_DURATION = 35

-- Poids. Efficacité (forts) : multi-kill par kill supplémentaire, tir à la tête, série (par kill, plafonnée).
HighlightRules.W_MULTI = 60
HighlightRules.W_HEADSHOT = 25
HighlightRules.W_STREAK = 5
HighlightRules.STREAK_CAP = 25
-- Moyens : distance (points pour 100 studs, plafonnés) et flick.
HighlightRules.W_DISTANCE = 6
HighlightRules.DISTANCE_CAP = 15
HighlightRules.W_FLICK = 10
-- Départage (faibles) : vitesse du tireur (points à la vitesse SPEED_FULL), en l'air (tireur, victime), arme difficile.
HighlightRules.W_SPEED = 8
HighlightRules.SPEED_FULL = 100
HighlightRules.W_AIR = 4
HighlightRules.W_HARD_WEAPON = 4

export type Kill = {
	killerId: number,
	victimId: number,
	t: number, -- instant du kill (s, horloge serveur)
	headshot: boolean,
	distance: number, -- studs, tireur-victime
	flick: boolean, -- tir après un grand mouvement de la visée (AimStats)
	speed: number, -- vitesse horizontale du tireur (studs/s)
	killerAirborne: boolean,
	victimAirborne: boolean,
	hardWeapon: boolean, -- AWP sans lunette, couteau
	streak: number, -- kills du tireur depuis sa dernière mort, celui-ci compris
	fall: boolean, -- mort par chute provoquée : exclue
}

-- Cette méthode permet de compter les kills du même tireur enchaînés jusqu'à `kill` lorsqu'on note un multi-kill : chaque
-- kill précédent doit tomber dans MULTI_WINDOW du suivant. `recent` contient les kills du tireur avant celui-ci.
function HighlightRules.chain(recent: { Kill }, kill: Kill): { Kill }
	local chain = { kill }
	local next = kill.t
	for i = #recent, 1, -1 do
		local each = recent[i]
		if
			each.killerId == kill.killerId
			and not each.fall
			and each.t <= next
			and next - each.t <= HighlightRules.MULTI_WINDOW
		then
			table.insert(chain, 1, each)
			next = each.t
		end
	end
	return chain
end

-- Cette méthode permet de noter un kill lorsqu'il vient d'être compté ; nil s'il est exclu (chute provoquée). Le multi-kill
-- rapporte W_MULTI par kill de la chaîne au-delà du premier ; les autres critères sont ceux du kill lui-même.
function HighlightRules.score(kill: Kill, recent: { Kill }): number?
	if kill.fall then
		return nil
	end
	local score = (#HighlightRules.chain(recent, kill) - 1) * HighlightRules.W_MULTI
	if kill.headshot then
		score += HighlightRules.W_HEADSHOT
	end
	score += math.min(math.max(kill.streak - 1, 0) * HighlightRules.W_STREAK, HighlightRules.STREAK_CAP)
	score += math.min(kill.distance / 100 * HighlightRules.W_DISTANCE, HighlightRules.DISTANCE_CAP)
	if kill.flick then
		score += HighlightRules.W_FLICK
	end
	score += math.clamp(kill.speed / HighlightRules.SPEED_FULL, 0, 1) * HighlightRules.W_SPEED
	if kill.killerAirborne then
		score += HighlightRules.W_AIR
	end
	if kill.victimAirborne then
		score += HighlightRules.W_AIR
	end
	if kill.hardWeapon then
		score += HighlightRules.W_HARD_WEAPON
	end
	return score
end

-- Cette méthode permet de savoir si un kill devient le clip retenu lorsqu'on le compare au meilleur de la partie : strictement
-- meilleur (à égalité, le plus ancien reste) ; `best` nil = aucun clip encore.
function HighlightRules.beats(score: number?, best: number?): boolean
	if score == nil then
		return false
	end
	return best == nil or score > best
end

-- Cette méthode permet de garder les kills rejoués d'une chaîne (les MAX_KILLS derniers) lorsque le clip est figé, seuls
-- montrés et annoncés ; renvoie aussi le dernier kill écarté (nil : aucun).
function HighlightRules.shown(chain: { Kill }): ({ Kill }, Kill?)
	local dropped = math.max(#chain - HighlightRules.MAX_KILLS, 0)
	return table.move(chain, dropped + 1, #chain, 1, {}), chain[dropped]
end

-- Plan du clip : fenêtre rejouée d'un seul tenant (début et fin, s, horloge serveur)
export type Span = { start: number, stop: number }

-- Cette méthode permet de découper le clip en plans, un temps mort coupé entre deux kills, lorsqu'un kill bat le record ;
-- `dropped` : kill écarté juste avant la chaîne (shown), que le clip ne doit pas montrer.
function HighlightRules.spans(chain: { Kill }, dropped: Kill?): { Span }
	local gaps = #chain - 1
	local room = HighlightRules.TARGET_DURATION - HighlightRules.PRE_ROLL - HighlightRules.POST_ROLL
	local full = HighlightRules.CUT_LEAD + HighlightRules.CUT_TAIL
	local scale = if gaps > 0 then math.clamp(room / (gaps * full), HighlightRules.CUT_SCALE_MIN, 1) else 1
	local lead, tail = HighlightRules.CUT_LEAD * scale, HighlightRules.CUT_TAIL * scale
	local spans: { Span } = {}
	local start = chain[1].t - HighlightRules.PRE_ROLL
	if dropped then
		-- Après la chute de la victime écartée (au plus tard à mi-chemin du premier kill montré)
		start = math.max(start, dropped.t + math.min(HighlightRules.CUT_TAIL, (chain[1].t - dropped.t) / 2))
	end
	for i = 1, gaps do
		local stop, resume = chain[i].t + tail, chain[i + 1].t - lead
		if resume - stop >= HighlightRules.MIN_CUT then
			table.insert(spans, { start = start, stop = stop })
			start = resume
		end
	end
	table.insert(spans, { start = start, stop = chain[#chain].t + HighlightRules.POST_ROLL })
	return spans
end

return HighlightRules
