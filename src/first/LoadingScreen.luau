-- Écran de chargement (#480), charte Podium (#792, maquette V-Chargement) : page de LoadingPage, la même que les volets
-- « DÉPLOIEMENT » (ui/Transition), avec la pastille du moment (CHARGEMENT, ENTRAÎNEMENT…). Trois usages :
--   - lancement du jeu (script Loading, première image) : levé quand le client le dit prêt (setReadiness) ;
--   - téléportation vers l'entraînement et retour (TrainingClient) : affiché quand le serveur l'annonce, copié en gui de
--     téléportation (affiché par Roblox pendant le transfert), puis remontré à l'arrivée sans animation ;
--   - arrivée sur l'entraînement : les volets de Transition, fermés par l'apparition demandée, prennent le relais.
-- Map, infos et conseil viennent du client une fois démarré (setDetails) ; avant, le nom du jeu.
-- Dans ReplicatedFirst : il ne dépend que de LoadingRules et LoadingPage (ReplicatedStorage n'est pas encore là).
local LocalizationService = game:GetService("LocalizationService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local LoadingRules = require(script.Parent:WaitForChild("LoadingRules"))
local LoadingPage = require(script.Parent:WaitForChild("LoadingPage"))

local LoadingScreen = {}

-- Ce que le client sait dire de l'écran une fois démarré : map jouée, ligne d'infos et conseil, déjà traduits
export type Details = { map: string?, info: string?, tip: string? }

-- Au-dessus des volets de Transition (50) qu'il recouvre au relais, sous l'overlay de performance (1000)
local DISPLAY_ORDER = 60

local page: LoadingPage.Page? = nil
local covering = false
local generation = 0
local label = LoadingRules.INITIAL_LABEL
local details: (() -> Details)? = nil
-- Lancement : instant d'affichage et prédicats donnés par le client (setReadiness)
local shownAt = 0
local isReady: (() -> boolean)? = nil
local isHandedOver: (() -> boolean)? = nil

-- Cette méthode permet de traduire un libellé français de l'écran lorsqu'il s'affiche, dans la langue du compte Roblox
-- (les réglages du joueur ne sont pas encore connus, cf. LoadingRules.translate).
local function localized(text: string): string
	local ok, localeId = pcall(function()
		return LocalizationService.RobloxLocaleId
	end)
	return LoadingRules.translate(text, if ok then localeId else nil)
end

-- Cette méthode permet de composer le contenu de la page pour la pastille `text` lorsqu'elle s'affiche : map, infos et
-- conseil du client s'il les donne déjà, sinon le nom du jeu et « FREE FOR ALL ».
local function content(text: string): LoadingPage.Content
	local known: Details = {}
	if details then
		local ok, value = pcall(details :: () -> Details)
		if ok and type(value) == "table" then
			known = value
		end
	end
	local title, isGameName = LoadingRules.title(known.map)
	return {
		pill = localized(text),
		title = if isGameName then localized(title) else title,
		info = known.info or localized(LoadingRules.GAME_INFO),
		map = known.map,
		tipTitle = localized(LoadingRules.TIP_TITLE),
		tip = known.tip,
	}
end

-- Cette méthode permet d'obtenir la page du joueur (construite au premier appel, dans son PlayerGui) lorsqu'elle s'affiche.
local function ensure(): LoadingPage.Page
	if not page then
		local built = LoadingPage.build("LoadingScreen", DISPLAY_ORDER)
		built.gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
		page = built
	end
	return page :: LoadingPage.Page
end

-- Cette méthode permet d'afficher l'écran d'un coup lorsque rien ne doit apparaître avant lui : lancement, arrivée
-- d'une téléportation, relais d'un autre écran qui couvrait déjà tout.
function LoadingScreen.showNow(text: string)
	local p = ensure()
	generation += 1
	covering = true
	label = text
	p.setContent(content(text))
	p.show(true)
end

-- Cette méthode permet d'afficher l'écran en fondu sur ce qui est affiché lorsqu'une attente commence (téléportation) ;
-- déjà affiché, seule la pastille change. Passé `timeout` s sans être retiré, l'écran se retire seul.
function LoadingScreen.cover(text: string, timeout: number?)
	local p = ensure()
	label = text
	p.setContent(content(text))
	if covering then
		return
	end
	generation += 1
	local myGeneration = generation
	covering = true
	p.show(false)
	if timeout then
		task.delay(timeout, function()
			if myGeneration == generation and covering then
				LoadingScreen.uncover()
			end
		end)
	end
end

-- Cette méthode permet de retirer l'écran sur le jeu lorsque l'attente est finie ; `instant` le retire d'un coup, quand
-- un autre écran identique couvre déjà tout (volets de Transition).
function LoadingScreen.uncover(instant: boolean?)
	local p = page
	if not (p and covering) then
		return
	end
	covering = false
	generation += 1
	p.hide(instant)
end

-- Cette méthode permet de savoir si l'écran couvre tout lorsqu'un autre écran plein (Transition) doit s'y raccorder sans
-- animation.
function LoadingScreen.isCovering(): boolean
	return covering
end

-- Cette méthode permet de donner à l'écran ce que le client sait de la partie (map, infos, conseil) lorsqu'il a démarré ;
-- l'écran affiché se met à jour aussitôt.
function LoadingScreen.setDetails(provider: () -> Details)
	details = provider
	if covering and page then
		page.setContent(content(label))
	end
end

-- Cette méthode permet de confier à Roblox une copie de l'écran affiché, montrée pendant le transfert, lorsque le
-- joueur demande une téléportation ; sans effet si Roblox la refuse.
function LoadingScreen.setTeleportGui(text: string)
	local copy = LoadingPage.build("LoadingScreen", DISPLAY_ORDER)
	copy.setContent(content(text))
	copy.show(true)
	copy.stopSweep()
	local ok, err = pcall(TeleportService.SetTeleportGui, TeleportService, copy.gui)
	if not ok then
		warn("[LoadingScreen] écran de téléportation refusé :", err)
	end
end

-- Cette méthode permet de donner au lancement ce qu'il attend du client lorsque celui-ci a tout démarré : `ready` dit si
-- le menu est prêt, `handedOver` si un autre écran plein (Transition) couvre déjà tout et doit prendre le relais.
function LoadingScreen.setReadiness(ready: () -> boolean, handedOver: () -> boolean)
	isReady = ready
	isHandedOver = handedOver
end

-- Cette méthode permet de lever l'écran du lancement lorsque le jeu est chargé et le client prêt (LoadingRules), en
-- vérifiant chaque dixième de seconde ; un autre écran affiché entre-temps (téléportation) n'est pas levé.
local function watchRelease(myGeneration: number)
	while myGeneration == generation and covering do
		local ready = isReady ~= nil and isReady()
		if LoadingRules.shouldRelease(os.clock() - shownAt, game:IsLoaded(), ready) then
			-- Repère de mesure du temps avant jeu (docs/ui.md « Écran de chargement »), dans Studio seulement
			if RunService:IsStudio() then
				print(string.format("[Loading] écran du lancement levé après %.2f s", os.clock() - shownAt))
			end
			LoadingScreen.uncover(isHandedOver ~= nil and isHandedOver())
			return
		end
		task.wait(0.1)
	end
end

-- Cette méthode permet d'afficher l'écran dès la première image du client lorsqu'il démarre (script Loading), avec le
-- libellé de l'arrivée (lancement ou téléportation) à la place du gui de téléportation de Roblox, puis de le lever
-- quand le client est prêt.
function LoadingScreen.arrive()
	local okData, data = pcall(TeleportService.GetLocalPlayerTeleportData, TeleportService)
	LoadingScreen.showNow(LoadingRules.arrivalLabel(if okData then data else nil))
	local okGui, arriving = pcall(TeleportService.GetArrivingTeleportGui, TeleportService)
	if okGui and arriving then
		arriving:Destroy()
	end
	shownAt = os.clock()
	task.spawn(watchRelease, generation)
end

return LoadingScreen
