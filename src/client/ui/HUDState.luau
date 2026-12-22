-- État central du HUD (#223) : état client (GameStateController : MENU, IN_ROUND, DEAD…, d'où « HUD de jeu actif » et
-- « mort »), menu en partie ouvert (InGameMenu, Réglages compris) et lunette affichée (ScopeOverlay). Les écrans poussent
-- leur part par un setter, les éléments du HUD s'abonnent (onChanged) et appliquent leur règle de HUDRules
-- (crosshairVisible, keyDisplayVisible…). Rejeu d'une partie en vue du joueur (#586, debug/MatchReplay) : HUD de jeu
-- montré au menu, tant que le joueur enregistré est en vie. Une nouvelle condition de masquage = un champ ici et la règle des éléments
-- concernés, sans setter de plus dans chaque élément. Sans Instance ni service : testé sous Lune
-- (tests/specs/HUDState.spec.luau).
local HUDState = {}

-- Même forme que HUDRules.HUDSnapshot (HUDRules ne peut pas être requis ici : les tests Lune ne simulent pas `script`)
export type Snapshot = {
	gameState: string,
	menuOpen: boolean,
	-- Vue du menu en partie (« closed », « main », « settings ») ; nil tant qu'il ne s'est jamais ouvert
	menuView: string?,
	scoped: boolean,
	replay: boolean,
	-- HUD masqué par le joueur (touche `hudKey`, HudToggle) : état de session, remis à false au retour au menu
	hidden: boolean,
}

type Listener = (hud: Snapshot, previous: Snapshot) -> ()

-- Instantané courant, remplacé (jamais modifié) à chaque changement : un abonné peut garder `previous`
local current: Snapshot =
	table.freeze({ gameState = "MENU", menuOpen = false, scoped = false, replay = false, hidden = false })
local listeners: { Listener } = {}

-- Cette méthode permet de prévenir les abonnés lorsqu'un ou plusieurs champs changent vraiment, en un seul instantané ;
-- l'erreur d'un abonné est relancée à part (console), les autres abonnés et l'écran qui pousse l'état continuent.
local function setFields(patch: { [string]: any })
	local changed = false
	for field, value in patch do
		if (current :: any)[field] ~= value then
			changed = true
		end
	end
	if not changed then
		return
	end
	local previous = current
	local nextState = table.clone(current) :: any
	for field, value in patch do
		nextState[field] = value
	end
	current = table.freeze(nextState)
	for _, listener in table.clone(listeners) do
		local ok, err = xpcall(listener, debug.traceback, current, previous)
		if not ok then
			task.spawn(error, err, 0)
		end
	end
end

-- Cette méthode permet de changer un seul champ de l'état lorsqu'un écran pousse sa part.
local function set(field: string, value: any)
	setFields({ [field] = value })
end

-- Cette méthode permet de lire l'état du HUD lorsqu'un élément se construit ou applique sa règle de visibilité.
function HUDState.get(): Snapshot
	return current
end

-- Cette méthode permet de poser l'état client lorsque GameStateController change d'état ; au retour au menu, le HUD
-- masqué redevient affiché (même instantané) ; les manches qui s'enchaînent sans passer par le menu le gardent masqué.
function HUDState.setGameState(gameState: string)
	if gameState == "MENU" then
		setFields({ gameState = gameState, hidden = false })
	else
		set("gameState", gameState)
	end
end

-- Cette méthode permet de masquer ou montrer le HUD de partie lorsque le joueur appuie sur sa touche (HudToggle) ; la
-- règle HUDRules.hudHidden décide où ce masquage s'applique.
function HUDState.setHidden(hidden: boolean)
	set("hidden", hidden)
end

-- Cette méthode permet de signaler l'ouverture ou la fermeture du menu en partie (Réglages compris) lorsque InGameMenu
-- pose ou retire sa surcouche.
function HUDState.setMenuOpen(isOpen: boolean)
	set("menuOpen", isOpen)
end

-- Cette méthode permet de signaler la vue du menu en partie (« closed », accueil « main », Réglages « settings ») et
-- son ouverture en un seul instantané lorsque InGameMenu change de vue.
function HUDState.setMenuView(view: string)
	setFields({ menuOpen = view ~= "closed", menuView = view })
end

-- Cette méthode permet de signaler la lunette affichée ou refermée lorsque ScopeOverlay change de visibilité.
function HUDState.setScoped(isScoped: boolean)
	set("scoped", isScoped)
end

-- Cette méthode permet de signaler le HUD de jeu d'un rejeu (#586) lorsque le joueur rejoué apparaît ou meurt, ou que le
-- rejeu se termine (false).
function HUDState.setReplay(active: boolean)
	set("replay", active)
end

-- Cette méthode permet à un élément d'être prévenu de chaque changement d'état (nouvel et ancien instantanés) lorsqu'il
-- s'initialise ; renvoie la fonction qui le désabonne.
function HUDState.onChanged(listener: Listener): () -> ()
	table.insert(listeners, listener)
	return function()
		local index = table.find(listeners, listener)
		if index then
			table.remove(listeners, index)
		end
	end
end

return HUDState
