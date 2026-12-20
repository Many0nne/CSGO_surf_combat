-- Volets « DÉPLOIEMENT » entre le menu (ou la fin de manche) et le jeu, charte Podium (#792, maquette V-Chargement) :
-- la page de LoadingPage (même dessin que l'écran de chargement) apparaît en fondu à l'entrée en partie et se retire
-- quand le personnage apparaît (ou après un délai de sécurité). Sous l'écran de chargement (#480, arrivée sur
-- l'entraînement), elle s'affiche d'un coup : l'écran, identique, lui passe le relais sans rien montrer.
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Locale = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Locale"))
local LoadingScreen = require(ReplicatedFirst:WaitForChild("LoadingScreen"))
local LoadingPage = require(ReplicatedFirst:WaitForChild("LoadingPage"))
local LoadingRules = require(ReplicatedFirst:WaitForChild("LoadingRules"))

-- Délai maximal page affichée si le spawn n'arrive pas (évite un écran bloqué)
local SAFETY_OPEN_DELAY = 6
-- Sous l'écran de chargement (60), au-dessus des menus
local DISPLAY_ORDER = 50

local Transition = {}

local page: LoadingPage.Page? = nil
local closed = false
local closedAt = 0 -- instant de la dernière fermeture (repère de mesure)
local generation = 0

function Transition.init()
	local built = LoadingPage.build("Transition", DISPLAY_ORDER)
	built.gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	page = built
end

-- Cette méthode permet d'afficher la page puis d'appeler `onClosed` lorsque le joueur entre en partie (JOUER, manche
-- suivante) ; `details` donne la map, la ligne d'infos et le conseil (textes traduits, nil : nom du jeu, sans conseil).
function Transition.close(onClosed: (() -> ())?, details: LoadingScreen.Details?)
	local p = page
	if not p then
		if onClosed then
			onClosed()
		end
		return
	end
	generation += 1
	local myGeneration = generation
	closed = true
	closedAt = os.clock()
	local known = details or {}
	local title, isGameName = LoadingRules.title(known.map)
	p.setContent({
		pill = Locale.t(LoadingRules.DEPLOY_LABEL),
		title = if isGameName then Locale.t(title) else title,
		info = known.info or Locale.t(LoadingRules.GAME_INFO),
		map = known.map,
		tipTitle = Locale.t(LoadingRules.TIP_TITLE),
		tip = known.tip,
	})
	-- Cachée par l'écran de chargement : affichée d'un coup, prête quand il se retire (LoadingScreen.uncover instantané)
	p.show(LoadingScreen.isCovering(), function()
		if myGeneration == generation and onClosed then
			onClosed()
		end
	end)

	task.delay(SAFETY_OPEN_DELAY, function()
		if myGeneration == generation and closed then
			Transition.open()
		end
	end)
end

-- Cette méthode permet de retirer la page sur le jeu lorsque le personnage local est prêt.
function Transition.open()
	local p = page
	if not p or not closed then
		return
	end
	-- Repère de mesure du temps avant jeu (docs/ui.md « Écran de chargement »), dans Studio seulement
	if RunService:IsStudio() then
		print(string.format("[Loading] volets : %.2f s de la fermeture à l'ouverture", os.clock() - closedAt))
	end
	closed = false
	generation += 1
	p.hide(false)
end

-- Cette méthode permet de savoir si la page couvre l'écran lorsque l'orchestrateur décide de la retirer.
function Transition.isClosed(): boolean
	return closed
end

return Transition
