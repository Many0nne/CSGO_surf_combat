-- Menu en partie (#157, touche PlayerSettings.MENU_KEY) : REPRENDRE, RÉGLAGES (l'écran SettingsMenu, ouvert par-dessus en
-- présentation « modal ») et MENU PRINCIPAL. La partie ne se met pas en pause (FFA multijoueur) : le menu est une
-- surcouche sur un voile d'encre qui retient les clics ; tant qu'il est ouvert, la souris est libre, les touches de jeu
-- sont coupées (InputModule), le crosshair et l'affichage des touches sont masqués. Il route aussi la touche du menu et
-- Échap pour tout le client : saisie de touche des Réglages d'abord, menu en partie, puis Réglages du menu principal.
-- Habillage en charte « Podium » (maquette L-Pause, docs/ui.md « Menu en partie et ses Réglages (charte Podium) ») :
-- colonne d'encre inclinée à gauche et filet jaune, « PAUSE · MAP », titre MENU, choix en blocs inclinés, rappel de
-- la touche en bas ; la partie se voit à droite. Vues et règles : InGameMenuRules (testées).
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Locale = require(ReplicatedStorage.Shared.Locale)
local MapSelection = require(ReplicatedStorage.Shared.MapSelection)
local PlayerSettings = require(ReplicatedStorage.Shared.PlayerSettings)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local GamepadCursor = require(script.Parent.Parent.input.GamepadCursor)
local InputModule = require(script.Parent.Parent.input.InputModule)
local KeyBindings = require(ReplicatedStorage.Shared.KeyBindings)
local LocalSettings = require(script.Parent.Parent.systems.settings.LocalSettings)
local HUDState = require(script.Parent.HUDState)
local InGameMenuRules = require(script.Parent.InGameMenuRules)
local PodiumPage = require(script.Parent.PodiumPage)
local SettingsMenu = require(script.Parent.SettingsMenu)
local UIKit = require(script.Parent.UIKit)

local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts
local Motion = UITheme.Motion

type View = InGameMenuRules.View

local InGameMenu = {}

local MENU_KEY = Enum.KeyCode[PlayerSettings.MENU_KEY]
-- Manette (#276) : bouton du menu (croix haut, Start est pris par Roblox) et retour (B, comme Échap)
local PAD_MENU = (Enum.KeyCode :: any)[KeyBindings.GAMEPAD_BUTTONS.menu]
local PAD_BACK = (Enum.KeyCode :: any)[KeyBindings.GAMEPAD_BUTTONS.back]
local BACKDROP_ORDER = 2 -- sous la page (3, comme SettingsMenu), au-dessus du HUD (0)
local PAGE_ORDER = 3
-- Cotes de la maquette (px à 1080p, L-Pause.html). Colonne d'encre à 92 % et filet jaune, inclinés de 8° depuis leur
-- pied (skewX(-8deg), origine en bas à gauche) : ils suivent toute la hauteur de l'écran
local COLUMN_LEFT = -90
local COLUMN_WIDTH = 780
local COLUMN_TRANSPARENCY = 0.08
local STRIPE_LEFT = 678
local STRIPE_WIDTH = 12
local TILT = 8
-- Colonne des choix : x 60, y 255, 510 px ; « PAUSE · MAP » (Oswald 600 21), 18 px, MENU (Oswald 700 96, interligne
-- 0,9), 27 + 18 px, puis les choix de 96 px tous les 114 (18 d'écart)
local NAV_LEFT = 60
local NAV_TOP = 255
local NAV_WIDTH = 510
local KICKER_CSS = 21
local KICKER_HEIGHT = 31 -- interligne normal d'Oswald à 21 px
local NAV_GAP = 18
local TITLE_CSS = 96
local TITLE_HEIGHT = 86.4 -- 96 x 0,9
local TITLE_TOP = NAV_TOP + KICKER_HEIGHT + NAV_GAP
local CHOICES_TOP = TITLE_TOP + TITLE_HEIGHT + 27 + NAV_GAP
local CHOICE_HEIGHT = 96
local CHOICE_PITCH = CHOICE_HEIGHT + NAV_GAP
local CHOICE_PAD = 39
local CHOICE_CSS = 45
local CHOICE_HOVER = Color3.fromRGB(34, 37, 46) -- #22252E, survol des lignes Podium
-- Rappel de la touche : x 60, bas à 180 px ; keycap de 42 px (Oswald 20, 14 px de marge), textes Roboto 700 20 à 15 px
local HINT_LEFT = 60
local HINT_BOTTOM = 180
local HINT_HEIGHT = 42
local HINT_GAP = 15
local HINT_CSS = 20
local KEY_PAD = 14
-- Studio seulement : la touche P ne passe pas par l'input simulé du MCP en partie, cet attribut joueur ouvre (true) ou
-- ferme (false) le menu à sa place (cf. docs/ui.md « Touche P au MCP »)
local DEBUG_ATTRIBUTE = "DebugInGameMenu"

export type Deps = {
	getState: () -> string, -- état client (GameStateController)
	onLeave: () -> (), -- MENU PRINCIPAL : retrait du round et retour au menu
	onMainMenuKey: () -> (), -- touche du menu au menu principal (Réglages de l'accueil)
	leaveLabel: string?, -- libellé de l'action qui quitte la partie (défaut MENU PRINCIPAL ; entraînement, #345)
	-- Choix de plus sous RÉGLAGES, à libellé changeant (entraînement, #345 : MASQUER / AFFICHER LA DÉMO) ; le menu reste
	-- ouvert après le clic
	toggle: { label: () -> string, action: () -> () }?,
}

type Choice = { frame: Frame, label: TextLabel }

local deps: Deps?
local page: PodiumPage.Surface?
local backdropGui: ScreenGui
local backdrop: Frame
local kicker: TextLabel
local view: View = "closed"
local refreshToggle: () -> () = function() end -- relit le libellé du choix de plus (Deps.toggle)
-- Action qui quitte la partie, masquée pendant le tutoriel (#702)
local leaveChoice: Choice? = nil
local leaveVisible = true
-- Souris voulue par le jeu (FPSCamera, mort, réapparition) pendant que le menu la tient libre, rendue à la fermeture
local wantedBehavior = Enum.MouseBehavior.LockCenter
local wantedIcon = false
local mouseConns: { RBXScriptConnection } = {}

-- Cette méthode permet de garder la souris libre tant que le menu est ouvert, même si le jeu la reprend (réapparition :
-- FPSCamera la verrouille) ; la valeur demandée par le jeu est retenue pour la fermeture.
local function holdMouse()
	wantedBehavior = UserInputService.MouseBehavior
	wantedIcon = UserInputService.MouseIconEnabled
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true
	-- Cette méthode permet de retenir puis annuler un changement de souris lorsque le jeu la reprend menu ouvert.
	local function enforce()
		if UserInputService.MouseBehavior ~= Enum.MouseBehavior.Default then
			wantedBehavior = UserInputService.MouseBehavior
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
		if not UserInputService.MouseIconEnabled then
			wantedIcon = false
			UserInputService.MouseIconEnabled = true
		end
	end
	mouseConns = {
		UserInputService:GetPropertyChangedSignal("MouseBehavior"):Connect(enforce),
		UserInputService:GetPropertyChangedSignal("MouseIconEnabled"):Connect(enforce),
	}
end

-- Cette méthode permet de rendre au jeu la souris qu'il a demandée lorsque le menu se ferme.
local function releaseMouse()
	for _, conn in mouseConns do
		conn:Disconnect()
	end
	mouseConns = {}
	UserInputService.MouseBehavior = wantedBehavior
	UserInputService.MouseIconEnabled = wantedIcon
end

-- Cette méthode permet de poser ou retirer tout ce qui couvre la partie (voile, souris, touches de jeu) lorsque le menu
-- s'ouvre ou se ferme ; crosshair et affichage des touches suivent HUDState (setView).
local function applyOverlay(isOpen: boolean)
	InputModule.setSuspended(isOpen)
	GamepadCursor.request("inGameMenu", isOpen)
	backdropGui.Enabled = isOpen
	if isOpen then
		holdMouse()
		backdrop.BackgroundTransparency = 1
	else
		releaseMouse()
	end
end

-- Cette méthode permet d'écrire « PAUSE · MAP » avec la map jouée lorsque le menu s'ouvre (la map change d'une manche à
-- l'autre).
local function refreshKicker()
	local template, args = InGameMenuRules.kicker(MapSelection.currentName())
	Locale.apply(kicker, template, args)
end

-- Cette méthode permet de passer à une vue (fermé, accueil du menu, Réglages) lorsque le joueur agit ou que l'état du
-- jeu change ; la vue est posée avant de fermer les Réglages, dont le rappel de fermeture la relit.
local function setView(newView: View)
	local built = page
	if not built or newView == view then
		return
	end
	local previous = view
	view = newView
	local isOpen = InGameMenuRules.isOpen(newView)
	if isOpen ~= InGameMenuRules.isOpen(previous) then
		applyOverlay(isOpen)
	end
	-- Menu ouvert et sa vue (le compteur de vitesse passe au-dessus de l'accueil seulement) en un instantané
	HUDState.setMenuView(newView)
	if isOpen then
		UIKit.tween(backdrop, Motion.Enter, { BackgroundTransparency = InGameMenuRules.backdropTransparency(newView) })
	end
	if newView == "main" then
		refreshToggle()
		refreshKicker()
		built.show()
	else
		built.hide()
	end
	if newView == "settings" then
		-- Une ouverture restée en cours (présentation « page ») ignorerait la nouvelle
		SettingsMenu.close()
		SettingsMenu.open("modal", function()
			-- RETOUR des Réglages : retour à l'accueil du menu (rien si le menu s'est fermé entre-temps)
			if view == "settings" then
				setView(InGameMenuRules.onChoice(view, "back"))
			end
		end)
	elseif previous == "settings" then
		SettingsMenu.close()
	end
end

-- Cette méthode permet d'appliquer un choix du menu (REPRENDRE, RÉGLAGES, MENU PRINCIPAL) lorsque le joueur clique.
local function choose(choice: InGameMenuRules.Choice)
	setView(InGameMenuRules.onChoice(view, choice))
	if choice == "leave" and deps then
		deps.onLeave()
	end
end

-- Cette méthode permet de router une entrée lorsque le joueur appuie : saisie de touche des Réglages d'abord, puis Échap
-- (ferme le menu en partie, ou les Réglages du menu principal), puis la touche du menu selon l'état du jeu.
local function onInputBegan(inp: InputObject, gameProcessed: boolean)
	if SettingsMenu.handleCaptureInput(inp) then
		return
	end
	-- Échap ferme, même si Roblox traite aussi la touche (son menu s'ouvre par-dessus) ; B de la manette aussi, mais
	-- seulement menu ouvert (en partie, B sert à s'accroupir)
	local back = inp.KeyCode == PAD_BACK and (InGameMenuRules.isOpen(view) or SettingsMenu.isOpen())
	if inp.KeyCode == Enum.KeyCode.Escape or back then
		if InGameMenuRules.isOpen(view) then
			setView("closed")
		else
			SettingsMenu.close()
		end
		-- Le B du curseur virtuel l'éteint aussi : le rallumer si un menu reste ouvert
		task.defer(GamepadCursor.refresh)
		return
	end
	if gameProcessed or (inp.KeyCode ~= MENU_KEY and inp.KeyCode ~= PAD_MENU) then
		return
	end
	InGameMenu.pressMenuKey()
end

-- Cette méthode permet d'appliquer la touche du menu (P, croix haut de la manette, bouton MENU tactile) selon l'état du
-- jeu : ouvre ou ferme le menu en partie, ou les Réglages au menu principal.
function InGameMenu.pressMenuKey()
	if not deps then
		return
	end
	local gameState = deps.getState()
	local target = InGameMenuRules.keyTarget(gameState, view)
	if target == "inGame" then
		setView(InGameMenuRules.onMenuKey(view, gameState))
	elseif target == "mainMenu" then
		deps.onMainMenuKey()
	end
end

-- Cette méthode permet de poser un choix du menu (bloc incliné de 510 x 96, libellé Oswald 45 à 39 px du bord) au rang
-- `index` (0 en tête) lorsque le menu se construit : REPRENDRE en jaune (action principale), les autres sur `Card2`
-- (survol `#22252E`).
local function addChoice(
	surface: PodiumPage.Surface,
	index: number,
	text: string,
	primary: boolean,
	action: () -> ()
): Choice
	local box, fill = UIKit.slant({
		Name = text,
		Color = if primary then PC.Signal else PC.Card2,
		Position = UDim2.fromOffset(NAV_LEFT, CHOICES_TOP + index * CHOICE_PITCH),
		Size = UDim2.fromOffset(NAV_WIDTH, CHOICE_HEIGHT),
		ZIndex = 3,
		Parent = surface.root,
	})
	local label = UIKit.podiumText({
		Name = "Label",
		Text = text,
		css = CHOICE_CSS,
		kind = "display",
		TextColor3 = if primary then PC.Ink else PC.Text,
		Position = UDim2.fromOffset(CHOICE_PAD, 0),
		Size = UDim2.fromOffset(NAV_WIDTH - 2 * CHOICE_PAD, CHOICE_HEIGHT),
		ZIndex = 2,
		Parent = box,
	})
	-- Cette méthode permet de peindre le choix au repos ou survolé lorsque la souris entre, sort, ou que le menu se ferme.
	local function paint(hovered: boolean)
		fill.BackgroundColor3 = if primary
			then (if hovered then PC.SignalHover else PC.Signal)
			else (if hovered then CHOICE_HOVER else PC.Card2)
	end
	local hit = PodiumPage.hitButton(box)
	hit.MouseEnter:Connect(function()
		paint(true)
	end)
	hit.MouseLeave:Connect(function()
		paint(false)
	end)
	hit.Activated:Connect(action)
	surface.onHide(function()
		paint(false)
	end)
	return { frame = box, label = label }
end

-- Cette méthode permet de construire la colonne du menu (bande d'encre et filet inclinés, « PAUSE · MAP », MENU, choix,
-- rappel de la touche) lorsque l'écran est construit.
local function buildPage(
	surface: PodiumPage.Surface,
	leaveLabel: string,
	toggle: { label: () -> string, action: () -> () }?
)
	local root = surface.root
	local column = UIKit.tiltedBand(root, {
		name = "Column",
		left = COLUMN_LEFT,
		width = COLUMN_WIDTH,
		angle = TILT,
		color = PC.Ink,
	})
	column.BackgroundTransparency = COLUMN_TRANSPARENCY
	UIKit.tiltedBand(root, {
		name = "Stripe",
		left = STRIPE_LEFT,
		width = STRIPE_WIDTH,
		angle = TILT,
		color = PC.Signal,
		zIndex = 1,
	})
	kicker = UIKit.podiumText({
		Name = "Kicker",
		Text = "PAUSE",
		css = KICKER_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		TextColor3 = PC.Text2,
		Position = UDim2.fromOffset(NAV_LEFT, NAV_TOP),
		Size = UDim2.fromOffset(NAV_WIDTH, KICKER_HEIGHT),
		ZIndex = 3,
		Parent = root,
	})
	UIKit.podiumTitle({
		Name = "Title",
		Text = "MENU",
		css = TITLE_CSS,
		kind = "display",
		Position = UDim2.fromOffset(NAV_LEFT, TITLE_TOP),
		Size = UDim2.fromOffset(NAV_WIDTH, TITLE_HEIGHT),
		ZIndex = 3,
		Parent = root,
	})

	local index = 0
	addChoice(surface, index, "REPRENDRE", true, function()
		choose("resume")
	end)
	index += 1
	addChoice(surface, index, "RÉGLAGES", false, function()
		choose("settings")
	end)
	if toggle then
		index += 1
		local toggleChoice = addChoice(surface, index, toggle.label(), false, function()
			toggle.action()
			refreshToggle()
		end)
		-- Cette méthode permet de réécrire le libellé du choix de plus lorsque le menu s'ouvre ou qu'il vient d'être cliqué.
		refreshToggle = function()
			Locale.apply(toggleChoice.label, toggle.label())
		end
	end
	index += 1
	leaveChoice = addChoice(surface, index, leaveLabel, false, function()
		choose("leave")
	end)

	-- Rappel de la touche en bas de la colonne ; la partie n'est pas en pause : le joueur reste exposé menu ouvert
	local hint = UIKit.frame({
		Name = "Hint",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, HINT_LEFT, 1, -HINT_BOTTOM),
		Size = UDim2.fromOffset(NAV_WIDTH, HINT_HEIGHT),
		ZIndex = 3,
		Parent = root,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, HINT_GAP),
		Parent = hint,
	})
	local _, cap = PodiumPage.keycap(hint, {
		css = HINT_CSS,
		height = HINT_HEIGHT,
		pad = KEY_PAD,
		min = 0,
		layoutOrder = 1,
	})
	cap.Text = LocalSettings.keyText(PlayerSettings.MENU_KEY)
	for order, part in
		{
			{ text = "REPRENDRE", color = PC.SubText },
			{ text = "·", color = PC.Faint },
			{ text = "LA PARTIE CONTINUE", color = PC.SubText },
		}
	do
		UIKit.podiumText({
			Name = "Hint" .. order,
			Text = part.text,
			css = HINT_CSS,
			FontFace = PF.BodyBold,
			TextColor3 = part.color,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, HINT_HEIGHT),
			LayoutOrder = order + 1,
			Parent = hint,
		})
	end
end

-- Cette méthode permet de construire le menu et de brancher la touche du menu et Échap lorsque le client démarre.
function InGameMenu.init(newDeps: Deps)
	if page then
		return
	end
	deps = newDeps
	-- Voile à part, sous la page : il reste posé quand les Réglages remplacent l'accueil du menu, sans clignoter
	backdropGui = UIKit.create("ScreenGui", {
		Name = "InGameMenuBackdrop",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = BACKDROP_ORDER,
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	-- Actif : les clics ne partent pas en tirs dans la partie
	backdrop = UIKit.frame({
		Name = "Backdrop",
		Active = true,
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = PC.Ink,
		BackgroundTransparency = InGameMenuRules.BACKDROP_MAIN,
		Parent = backdropGui,
	})
	local surface = PodiumPage.overlay("InGameMenu", PAGE_ORDER)
	page = surface
	buildPage(surface, newDeps.leaveLabel or "MENU PRINCIPAL", newDeps.toggle)
	InGameMenu.setLeaveVisible(leaveVisible)

	UserInputService.InputBegan:Connect(onInputBegan)
	if RunService:IsStudio() then
		local player = Players.LocalPlayer
		player:GetAttributeChangedSignal(DEBUG_ATTRIBUTE):Connect(function()
			local wanted = player:GetAttribute(DEBUG_ATTRIBUTE)
			if wanted == true and view == "closed" then
				setView(InGameMenuRules.onMenuKey(view, newDeps.getState()))
			elseif wanted == false then
				setView("closed")
			end
		end)
	end
	-- Échap ouvre le menu Roblox, qui peut capturer la touche avant nous : tout se ferme aussi à son ouverture
	GuiService.MenuOpened:Connect(function()
		setView("closed")
		SettingsMenu.close()
	end)
end

-- Cette méthode permet d'adapter le menu à l'état du jeu lorsqu'il change (GameStateController) : fermé hors partie,
-- gardé entre la mort et la réapparition.
function InGameMenu.onGameState(gameState: string)
	setView(InGameMenuRules.onGameState(view, gameState))
end

-- Cette méthode permet de montrer ou de retirer l'action qui quitte la partie (MENU PRINCIPAL) lorsque le tutoriel
-- (#702) commence ou finit : pas de sortie avant la fin, Réglages gardés.
function InGameMenu.setLeaveVisible(visible: boolean)
	leaveVisible = visible
	if leaveChoice then
		leaveChoice.frame.Visible = visible
	end
end

-- Cette méthode permet de savoir si le menu en partie couvre le jeu lorsqu'un module doit ignorer ses entrées (barre
-- d'armes).
function InGameMenu.isOpen(): boolean
	return InGameMenuRules.isOpen(view)
end

return InGameMenu
