-- File des annonces de mise à prix (#825) : règles pures de BountyBanner, testées sous Lune
-- (tests/specs/BountyBannerRules.spec.luau). Une annonce à la fois, dans l'ordre d'arrivée du serveur : « série brisée »
-- puis « X est mis à prix » quand la marque change de tête. En lunette ou HUD masqué, l'annonce attend au lieu de
-- passer sans être vue ; trop vieille, elle est oubliée.
local BountyBannerRules = {}

export type Item = { message: any, at: number }
export type State = { pending: { Item }, shown: Item?, elapsed: number }

-- Temps à l'écran d'une annonce (s), fondus non compris
BountyBannerRules.HOLD = 2.6
-- Âge (s) au-delà duquel une annonce pas encore lue ne dit plus la situation
BountyBannerRules.MAX_AGE = 8
-- Annonces en attente au plus : les plus anciennes partent
BountyBannerRules.MAX_PENDING = 3

-- Cette méthode permet de créer une file vide lorsque le HUD démarre ou que le joueur sort de la partie.
function BountyBannerRules.new(): State
	return { pending = {}, shown = nil, elapsed = 0 }
end

-- Cette méthode permet de mettre une annonce dans la file lorsqu'elle arrive du serveur.
function BountyBannerRules.push(state: State, message: any, now: number)
	table.insert(state.pending, { message = message, at = now })
	while #state.pending > BountyBannerRules.MAX_PENDING do
		table.remove(state.pending, 1)
	end
end

-- Cette méthode permet de faire avancer la file de `dt` s lorsque l'affichage se contrôle : annonce à montrer (nil :
-- aucune). `visible` faux : rien ne s'affiche, le temps à l'écran s'arrête.
function BountyBannerRules.step(state: State, now: number, dt: number, visible: boolean): Item?
	local shown = state.shown
	if shown then
		if visible then
			state.elapsed += dt
		end
		if state.elapsed >= BountyBannerRules.HOLD or (not visible and now - shown.at > BountyBannerRules.MAX_AGE) then
			state.shown = nil
		end
	end
	while state.pending[1] and now - state.pending[1].at > BountyBannerRules.MAX_AGE do
		table.remove(state.pending, 1)
	end
	if not state.shown and visible and state.pending[1] then
		state.shown = table.remove(state.pending, 1)
		state.elapsed = 0
	end
	return if visible then state.shown else nil
end

-- Cette méthode permet de savoir s'il reste une annonce à montrer lorsque l'affichage décide de continuer ses contrôles.
function BountyBannerRules.isEmpty(state: State): boolean
	return state.shown == nil and #state.pending == 0
end

return BountyBannerRules
